// Real FPS counter without injection: passive read of the DXGI "Present" ETW events (same source as PresentMon).
// Nothing is loaded into the game and nothing is sent to it: Windows itself reports each Present call.
// A real-time ETW session needs admin rights (or the "Performance Log Users" group): this class is run by
// src\app\FpsHelper.ps1, an elevated helper started only when the user turns the FPS counter on.
// C# 5 only (compiled by Add-Type in Windows PowerShell 5.1).
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Security.Principal;
using System.Text;
using System.Threading;

public sealed class FpsStats {
    public int Pid;
    public double Fps = -1, FrameMs = -1, Low1 = -1;
    public int Frames;
}

// Counting logic only (no ETW): fed by the session, or by tests with synthetic events.
// Times are in 100 ns units: eventTime = event timestamp (frame pacing), arrival = when we received it (staleness).
public sealed class FpsCounter {
    public const long Second = 10000000L;
    public long Window = 10 * Second;     // history kept for the 1 % low
    public long Stale = 3 * Second;       // no present received for that long = no FPS shown (ETW flushes every second)
    public int MaxPerPid = 8000;
    public int MaxPids = 256;

    sealed class Track { public readonly Queue<long> Times = new Queue<long>(); public long Arrival; }
    readonly object gate = new object();
    readonly Dictionary<int, Track> map = new Dictionary<int, Track>();

    public void Add(int pid, long eventTime, long arrival) {
        lock (gate) {
            Track t;
            if (!map.TryGetValue(pid, out t)) {
                if (map.Count >= MaxPids) Prune(arrival);
                if (map.Count >= MaxPids) return;
                t = new Track(); map[pid] = t;
            }
            t.Times.Enqueue(eventTime); t.Arrival = arrival;
            while (t.Times.Count > MaxPerPid || (t.Times.Count > 1 && eventTime - t.Times.Peek() > Window)) t.Times.Dequeue();
        }
    }

    public void Clear() { lock (gate) map.Clear(); }

    public void Prune(long now) {
        lock (gate) {
            var dead = new List<int>();
            foreach (var kv in map) if (now - kv.Value.Arrival > Window) dead.Add(kv.Key);
            foreach (int k in dead) map.Remove(k);
        }
    }

    public int[] Pids() { lock (gate) { var a = new int[map.Count]; map.Keys.CopyTo(a, 0); return a; } }

    public FpsStats Get(int pid, long now) {
        var s = new FpsStats(); s.Pid = pid;
        long[] a;
        lock (gate) {
            Track t;
            if (!map.TryGetValue(pid, out t) || t.Times.Count < 2 || now - t.Arrival > Stale) return s;
            a = t.Times.ToArray();
        }
        Array.Sort(a);                       // per-CPU ETW buffers can deliver slightly out of order
        int n = a.Length;
        long last = a[n - 1];
        // FPS = frames over the last second of received presents (already an average: smooth, no jitter)
        int i0 = n - 1;
        while (i0 > 0 && last - a[i0 - 1] <= Second) i0--;
        int frames = n - 1 - i0;
        double fps;
        if (frames >= 1 && last > a[i0]) fps = frames * (double)Second / (last - a[i0]);
        else if (last > a[n - 2]) fps = (double)Second / (last - a[n - 2]);    // under 2 frames per second
        else return s;
        s.Fps = fps; s.FrameMs = 1000.0 / fps; s.Frames = frames;
        // 1 % low = 99th percentile frame time over the history (pauses over 2 s are not frames)
        var d = new List<long>(n);
        for (int i = 1; i < n; i++) { long x = a[i] - a[i - 1]; if (x > 0 && x <= 2 * Second) d.Add(x); }
        if (d.Count >= 20) {
            d.Sort();
            long p99 = d[Math.Min(d.Count - 1, (int)Math.Ceiling(d.Count * 0.99) - 1)];
            s.Low1 = Math.Min(fps, (double)Second / p99);
        }
        return s;
    }
}

public static class FpsEtw {
    public const string SessionName = "FastConfig-FpsEtw"; /*i18n-ok*/
    public static readonly Guid DxgiProvider = new Guid("CA11C036-0102-4A2D-A6AD-F03CFED5D3C9");
    public const int PresentStartId = 42;
    public static readonly FpsCounter Counter = new FpsCounter();

    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate void EventRecordCallback(IntPtr rec);

    [StructLayout(LayoutKind.Sequential)] struct EVENT_TRACE_HEADER {
        public ushort Size, FieldTypeFlags; public uint Version, ThreadId, ProcessId; public long TimeStamp; public Guid Guid; public uint KernelTime, UserTime;
    }
    [StructLayout(LayoutKind.Sequential)] struct EVENT_TRACE {
        public EVENT_TRACE_HEADER Header; public uint InstanceId, ParentInstanceId; public Guid ParentGuid; public IntPtr MofData; public uint MofLength, ClientContext;
    }
    [StructLayout(LayoutKind.Sequential)] struct TRACE_LOGFILE_HEADER {
        public uint BufferSize, Version, ProviderVersion, NumberOfProcessors; public long EndTime;
        public uint TimerResolution, MaximumFileSize, LogFileMode, BuffersWritten; public Guid LogInstanceGuid;
        public IntPtr LoggerName, LogFileName;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst = 172)] public byte[] TimeZone;
        public long BootTime, PerfFreq, StartTime; public uint ReservedFlags, BuffersLost;
    }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct EVENT_TRACE_LOGFILE {
        [MarshalAs(UnmanagedType.LPWStr)] public string LogFileName;
        [MarshalAs(UnmanagedType.LPWStr)] public string LoggerName;
        public long CurrentTime; public uint BuffersRead, ProcessTraceMode;
        public EVENT_TRACE CurrentEvent; public TRACE_LOGFILE_HEADER LogfileHeader;
        public IntPtr BufferCallback; public uint BufferSize, Filled, EventsLost;
        public EventRecordCallback EventRecordCallback;
        public uint IsKernelTrace; public IntPtr Context;
    }

    [DllImport("advapi32.dll", CharSet = CharSet.Unicode)] static extern int StartTraceW(out ulong handle, string name, IntPtr props);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode)] static extern int ControlTraceW(ulong handle, string name, IntPtr props, uint code);
    [DllImport("advapi32.dll")] static extern int EnableTraceEx2(ulong handle, ref Guid provider, uint control, byte level, ulong any, ulong all, uint timeout, IntPtr prms);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern ulong OpenTraceW(ref EVENT_TRACE_LOGFILE lf);
    [DllImport("advapi32.dll")] static extern int ProcessTrace(ulong[] handles, uint count, IntPtr start, IntPtr end);
    [DllImport("advapi32.dll")] static extern int CloseTrace(ulong handle);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);

    const uint CONTROL_STOP = 1, ENABLE_PROVIDER = 1;
    const uint REAL_TIME = 0x100, MODE_EVENT_RECORD = 0x10000000;

    static readonly object gate = new object();
    static ulong session, trace;
    static Thread pump;
    static EventRecordCallback callback;     // kept alive while ETW may call it
    static volatile bool running;
    static volatile string error = "";
    static long events;

    static FpsEtw() {
        try { AppDomain.CurrentDomain.ProcessExit += delegate { Stop(); }; } catch { }
    }

    public static bool Running { get { return running; } }
    public static string Error { get { return error; } }
    public static long Events { get { return Interlocked.Read(ref events); } }

    public static bool IsAdmin {
        get { try { return new WindowsPrincipal(WindowsIdentity.GetCurrent()).IsInRole(WindowsBuiltInRole.Administrator); } catch { return false; } }
    }

    public static string Describe(int rc) {
        if (rc == 5) return "needs admin (Windows refused the ETW session)"; /*i18n-ok*/
        string m = "";
        try { m = new Win32Exception(rc).Message; } catch { }
        return "ETW error " + rc + (m.Length > 0 ? ": " + m : ""); /*i18n-ok*/
    }

    static int PropsSize { get { return IntPtr.Size == 8 ? 120 : 116; } }

    // EVENT_TRACE_PROPERTIES + room for the session name, filled by offset (layout from evntrace.h)
    static IntPtr NewProps() {
        int ps = PropsSize, total = ps + 4096;
        IntPtr p = Marshal.AllocHGlobal(total);
        Marshal.Copy(new byte[total], 0, p, total);
        Marshal.WriteInt32(p, 0, total);                  // Wnode.BufferSize
        Marshal.Copy(Guid.NewGuid().ToByteArray(), 0, new IntPtr(p.ToInt64() + 24), 16);   // Wnode.Guid
        Marshal.WriteInt32(p, 40, 1);                     // Wnode.ClientContext = QPC clock
        Marshal.WriteInt32(p, 44, 0x00020000);            // WNODE_FLAG_TRACED_GUID
        Marshal.WriteInt32(p, 48, 64);                    // BufferSize (KB)
        Marshal.WriteInt32(p, 52, 4);                     // MinimumBuffers
        Marshal.WriteInt32(p, 56, 32);                    // MaximumBuffers
        Marshal.WriteInt32(p, 64, (int)REAL_TIME);        // LogFileMode
        Marshal.WriteInt32(p, 68, 1);                     // FlushTimer: 1 s
        Marshal.WriteInt32(p, ps - 4, ps);                // LoggerNameOffset
        return p;
    }

    // Stops a session left over by a crash (same name). Returns the ETW code (0 = stopped, 4201 = none).
    public static int StopSessionByName() {
        IntPtr p = NewProps();
        try { return ControlTraceW(0, SessionName, p, CONTROL_STOP); }
        catch { return -1; }
        finally { Marshal.FreeHGlobal(p); }
    }

    public static bool Start() {
        lock (gate) {
            if (running) return true;
            error = "";
            try {
                Counter.Clear();
                StopSessionByName();
                ulong h = 0; int rc;
                IntPtr p = NewProps();
                try { rc = StartTraceW(out h, SessionName, p); } finally { Marshal.FreeHGlobal(p); }
                if (rc == 183) {                          // ERROR_ALREADY_EXISTS: stale session, retry once
                    StopSessionByName();
                    p = NewProps();
                    try { rc = StartTraceW(out h, SessionName, p); } finally { Marshal.FreeHGlobal(p); }
                }
                if (rc != 0) { error = Describe(rc); return false; }
                session = h;
                Guid g = DxgiProvider;
                rc = EnableTraceEx2(session, ref g, ENABLE_PROVIDER, 4, ulong.MaxValue, 0, 0, IntPtr.Zero);
                if (rc != 0) { error = "DXGI provider: " + Describe(rc); StopLocked(); return false; } /*i18n-ok*/

                var lf = new EVENT_TRACE_LOGFILE();
                lf.LoggerName = SessionName;
                lf.ProcessTraceMode = REAL_TIME | MODE_EVENT_RECORD;
                lf.LogfileHeader.TimeZone = new byte[172];
                callback = new EventRecordCallback(HandleRecord);
                lf.EventRecordCallback = callback;
                ulong t = OpenTraceW(ref lf);
                if (t == ulong.MaxValue || t == 0xFFFFFFFFUL) {
                    int err = Marshal.GetLastWin32Error();
                    error = "OpenTrace: " + Describe(err); StopLocked(); return false; /*i18n-ok*/
                }
                trace = t;
                running = true;
                pump = new Thread(Pump); pump.IsBackground = true; pump.Name = "FpsEtw"; pump.Start();
                return true;
            } catch (Exception ex) {
                error = ex.Message;
                try { StopLocked(); } catch { }
                return false;
            }
        }
    }

    static void Pump() {
        try {
            int rc = ProcessTrace(new ulong[] { trace }, 1, IntPtr.Zero, IntPtr.Zero);
            if (rc != 0 && running) error = "ProcessTrace: " + Describe(rc); /*i18n-ok*/
        } catch (Exception ex) { error = ex.Message; }
        running = false;
    }

    public static void Stop() { lock (gate) { StopLocked(); } }

    static void StopLocked() {
        bool had = session != 0 || trace != 0;
        running = false;
        if (session != 0) {
            IntPtr p = NewProps();
            try { ControlTraceW(session, null, p, CONTROL_STOP); } catch { } finally { Marshal.FreeHGlobal(p); }
            session = 0;
        }
        if (trace != 0) { try { CloseTrace(trace); } catch { } trace = 0; }
        if (pump != null && pump.IsAlive && Thread.CurrentThread != pump) { try { pump.Join(2000); } catch { } }
        pump = null;
        if (had) StopSessionByName();
    }

    // ETW callback (also called by tests with a hand-made EVENT_RECORD). Must never throw.
    // EVENT_HEADER offsets: ProcessId 12, TimeStamp 16, ProviderId 24, EventDescriptor.Id 40.
    public static void HandleRecord(IntPtr rec) {
        try {
            if (rec == IntPtr.Zero) return;
            if ((ushort)Marshal.ReadInt16(rec, 40) != PresentStartId) return;
            byte[] g = new byte[16];
            Marshal.Copy(new IntPtr(rec.ToInt64() + 24), g, 0, 16);
            if (new Guid(g) != DxgiProvider) return;
            int pid = Marshal.ReadInt32(rec, 12);
            long ts = Marshal.ReadInt64(rec, 16);
            Interlocked.Increment(ref events);
            Counter.Add(pid, ts, DateTime.UtcNow.Ticks);
        } catch { }
    }

    // Synthetic feed (tests / helper -Synthetic): one present of pid at eventTime (100 ns units).
    public static void Feed(int pid, long eventTime) { Interlocked.Increment(ref events); Counter.Add(pid, eventTime, DateTime.UtcNow.Ticks); }

    public static int ForegroundPid() {
        try { uint pid; GetWindowThreadProcessId(GetForegroundWindow(), out pid); return (int)pid; } catch { return 0; }
    }

    // Text exchanged with the main app (the helper writes it to a small file every 500 ms).
    public static string Snapshot() { return Format(Counter, DateTime.UtcNow.Ticks, running ? "ok" : ("error " + (error.Length > 0 ? error : "stopped"))); }

    public static string Format(FpsCounter c, long now, string status) {
        var ci = CultureInfo.InvariantCulture;
        var sb = new StringBuilder();
        sb.Append("FPSHELPER 1\n"); /*i18n-ok*/
        sb.Append("time ").Append(DateTime.UtcNow.ToFileTimeUtc().ToString(ci)).Append('\n');
        sb.Append("status ").Append((status ?? "").Replace('\r', ' ').Replace('\n', ' ')).Append('\n');
        sb.Append("events ").Append(Events.ToString(ci)).Append('\n');
        c.Prune(now);
        foreach (int pid in c.Pids()) {
            FpsStats s = c.Get(pid, now);
            if (s.Fps < 0) continue;
            sb.Append("p ").Append(pid.ToString(ci)).Append(' ').Append(s.Fps.ToString("0.0", ci)).Append(' ')
              .Append(s.FrameMs.ToString("0.00", ci)).Append(' ').Append(s.Low1.ToString("0.0", ci)).Append('\n');
        }
        return sb.ToString();
    }
}
