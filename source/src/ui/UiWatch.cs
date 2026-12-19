// Freeze protection and diagnosis.
//  UiWatch   a background thread pings the UI thread every 100 ms. A UI stall over 250 ms is written to app.log with
//            what PowerShell was doing (UiWatch.Where, set by the app's ticks), GC counts and memory; a stall that is
//            still going after 1 s is logged WHILE it lasts (so a permanent freeze leaves its cause in the log).
//            Unhandled exceptions raised on the UI thread (a Tick, an event handler) are logged with their stack and
//            swallowed: no modal "unhandled exception" dialog, no dead timer.
//  ProcCache the process list is read on a background thread every 1.5 s; the UI thread only reads the cached copy
//            (Get-Process on a busy PC takes 70 ms to several hundred ms and used to run on the UI thread every tick).
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;

public static class UiWatch {
    public static volatile string Where = "";        // what the UI thread is doing now (set by PowerShell ticks)
    public static long Stalls;                       // stalls over 250 ms
    public static double LongestStallMs;
    public static int ExceptionsLogged;
    static string logPath; static SynchronizationContext ctx; static Thread th; static volatile bool run;
    static long pong, opong;                         // Stopwatch ticks of the last answer from the UI thread / from the overlay thread
    static readonly Stopwatch sw = Stopwatch.StartNew();
    public static double ThresholdMs = 250;

    public static void Log(string level, string msg) {
        try {
            if (string.IsNullOrEmpty(logPath)) return;
            File.AppendAllText(logPath, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + " [" + level + "] " + msg + "\r\n", Encoding.UTF8);
        } catch (Exception) { }
    }
    // Call on the UI thread, before the first form is created.
    public static void Start(string log) {
        logPath = log;
        try { Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException); } catch (Exception) { }
        Application.ThreadException += delegate (object s, ThreadExceptionEventArgs e) {
            ExceptionsLogged++;
            Log("ERROR", "UI thread exception (kept running) in [" + Where + "]: " + e.Exception.GetType().Name + ": " + e.Exception.Message + " | " + FirstFrames(e.Exception));
        };
        if (th != null) return;
        ctx = new WindowsFormsSynchronizationContext();   // always a WinForms one built HERE (the UI thread): PowerShell's own default context would run the ping on a pool thread
        OverlayThread.MainContext = ctx;   // PowerShell callbacks of the overlay windows come back to this thread
        pong = sw.ElapsedTicks; opong = sw.ElapsedTicks; run = true;
        th = new Thread(Loop); th.IsBackground = true; th.Name = "UiWatch"; th.Priority = ThreadPriority.AboveNormal; th.Start();
    }
    public static void Stop() { run = false; }
    // Milliseconds since the last keyboard / mouse input anywhere on the desktop (idle page prebuild waits for a quiet user).
    [System.Runtime.InteropServices.StructLayout(System.Runtime.InteropServices.LayoutKind.Sequential)]
    struct LASTINPUTINFO { public uint cbSize; public uint dwTime; }
    [System.Runtime.InteropServices.DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LASTINPUTINFO plii);
    public static long InputIdleMs() {
        try {
            var li = new LASTINPUTINFO(); li.cbSize = (uint)System.Runtime.InteropServices.Marshal.SizeOf(typeof(LASTINPUTINFO));
            if (!GetLastInputInfo(ref li)) return long.MaxValue;
            return (long)unchecked((uint)Environment.TickCount - li.dwTime);
        } catch (Exception) { return long.MaxValue; }
    }
    static string FirstFrames(Exception e) {
        string s = e.StackTrace ?? ""; string[] l = s.Split('\n'); var b = new StringBuilder();
        for (int i = 0; i < l.Length && i < 3; i++) b.Append(l[i].Trim()).Append(" ; ");
        return b.ToString();
    }
    static string Snapshot() {
        double mb = 0; try { mb = Process.GetCurrentProcess().WorkingSet64 / 1048576.0; } catch (Exception) { }
        return "GC " + GC.CollectionCount(0) + "/" + GC.CollectionCount(1) + "/" + GC.CollectionCount(2) + ", " + mb.ToString("0") + " MB, overlay beats " + OverlayTicker.Beats + " (restarts " + OverlayTicker.Restarts + "), overlay-thread beats " + OverTicker.Beats + " (longest gap " + ((int)(OverTicker.LongestGap * 1000)) + " ms)";   /*i18n-ok*/
    }
    static void Loop() {
        double ms = Stopwatch.Frequency / 1000.0; long lastLogged = 0; double episode = 0; string episodeWhere = ""; double oepisode = 0; string oWhere = "";
        while (run) {
            long sent = sw.ElapsedTicks;
            try { ctx.Post(delegate { Interlocked.Exchange(ref pong, sw.ElapsedTicks); }, null); } catch (Exception) { }
            if (OverlayThread.Running) { try { OverlayThread.Post(delegate { Interlocked.Exchange(ref opong, sw.ElapsedTicks); }); } catch (Exception) { } }
            Thread.Sleep(100);
            if (OverlayThread.Running) {   // the overlay thread has its own stall log (its windows no longer depend on the UI thread)
                double ow = (sw.ElapsedTicks - Interlocked.Read(ref opong)) / ms;
                if (ow > ThresholdMs) { if (ow > oepisode) { oepisode = ow; oWhere = OverlayThread.Where; } }
                else if (oepisode > 0) { Log("WARN", "Overlay thread stall about " + ((int)oepisode) + " ms, in [" + oWhere + "]"); oepisode = 0; }
            }
            else { Interlocked.Exchange(ref opong, sw.ElapsedTicks); }   // no overlay thread: the first answer after it starts is measured from now (a stale 15 - 110 s "stall" was logged each time)
            double wait = (sw.ElapsedTicks - Interlocked.Read(ref pong)) / ms;   // time since the UI thread last answered
            if (wait > ThresholdMs) {
                if (wait > episode) { episode = wait; episodeWhere = Where; }
                // still blocked: say so once per second, with what it is doing
                if (wait >= 1000 && (sw.ElapsedTicks - lastLogged) / ms >= 1000) {
                    lastLogged = sw.ElapsedTicks;
                    Log("WARN", "UI thread BLOCKED for " + ((int)wait) + " ms and counting, in [" + Where + "] (" + Snapshot() + ")");
                }
            } else {
                lastLogged = 0;
                if (episode > 0) {   // the stall ended: one line with its length and what the UI thread was doing
                    Stalls++; if (episode > LongestStallMs) LongestStallMs = episode;
                    Log("WARN", "UI stall about " + ((int)episode) + " ms, in [" + episodeWhere + "] (" + Snapshot() + ")");
                    episode = 0;
                }
            }
        }
    }
    // ---- per-step cost of a tick (UI thread only). Step("name") closes the previous step and opens "name"; Step("") closes.
    //      The step name goes into Where, so a stall names the sub-step it happened in ("Invoke-Tick:Update-Ui").
    public static double SlowTickMs = 50;              // a tick slower than this logs its slowest steps (once per 10 s unless it is a real stall)
    public static long SlowTicks;                      // ticks over SlowTickMs
    static string stepName = ""; static long stepAt, tickAt, lastSlowLog, stepAlloc; static string tickBase = "";
    static readonly List<string> tickNames = new List<string>(); static readonly List<double> tickMs = new List<double>();
    static readonly Dictionary<string, double[]> stepStats = new Dictionary<string, double[]>();   // name -> count, sum, max
    public static void TickBegin(string name) {
        tickBase = name; tickNames.Clear(); tickMs.Clear(); stepName = ""; tickAt = sw.ElapsedTicks; stepAt = tickAt; stepAlloc = GC.GetAllocatedBytesForCurrentThread(); Where = name;
    }
    public static void Step(string name) {
        if (tickBase.Length == 0) return;   // not inside a tick (Update-Ui from a click, tests): nothing to name
        long now = sw.ElapsedTicks; double ms = Stopwatch.Frequency / 1000.0; long al = GC.GetAllocatedBytesForCurrentThread();
        if (stepName.Length > 0) {
            double d = (now - stepAt) / ms; tickNames.Add(stepName); tickMs.Add(d);
            double[] st; if (!stepStats.TryGetValue(stepName, out st)) { st = new double[4]; stepStats[stepName] = st; }
            st[0]++; st[1] += d; if (d > st[2]) st[2] = d; st[3] += (al - stepAlloc);
        }
        stepName = name ?? ""; stepAt = now; stepAlloc = al;
        Where = stepName.Length > 0 ? tickBase + ":" + stepName : tickBase;
    }
    // "step: count, mean ms, max ms" per step, slowest first (harness / diagnostics)
    public static string StepReport() {
        var rows = new List<KeyValuePair<string, double[]>>(stepStats);
        rows.Sort(delegate (KeyValuePair<string, double[]> a, KeyValuePair<string, double[]> b) { return b.Value[2].CompareTo(a.Value[2]); });
        var sb = new StringBuilder();
        foreach (var r in rows) sb.Append(r.Key.PadRight(28)).Append(" n=").Append(((int)r.Value[0]).ToString().PadLeft(4)).Append("  mean ").Append((r.Value[1] / r.Value[0]).ToString("0.00").PadLeft(8)).Append(" ms  max ").Append(r.Value[2].ToString("0.00").PadLeft(8)).Append(" ms  alloc ").Append((r.Value[3] / r.Value[0] / 1024).ToString("0").PadLeft(6)).Append(" KB\r\n");   /*i18n-ok*/
        return sb.ToString();
    }
    public static void ResetStepStats() { stepStats.Clear(); SlowTicks = 0; }
    static string SlowSteps() {
        var idx = new List<int>(); for (int i = 0; i < tickMs.Count; i++) idx.Add(i);
        idx.Sort(delegate (int a, int b) { return tickMs[b].CompareTo(tickMs[a]); });
        var sb = new StringBuilder();
        for (int k = 0; k < idx.Count && k < 4; k++) { if (tickMs[idx[k]] < 5) break; if (sb.Length > 0) sb.Append(", "); sb.Append(tickNames[idx[k]]).Append(' ').Append(((int)tickMs[idx[k]])).Append(" ms"); }
        return sb.ToString();
    }
    // Called by PowerShell around a tick: logs it when the tick itself took long (works even for stalls the pings miss).
    public static void TickDone(string name, double ms) {
        Step(""); tickBase = ""; Where = "";   // after the tick the UI thread is idle: a later stall must not be blamed on the tick

        if (ms >= SlowTickMs) {
            SlowTicks++;
            long now = sw.ElapsedTicks;
            if (ms >= ThresholdMs || (now - lastSlowLog) / (Stopwatch.Frequency / 1000.0) >= 10000) {
                lastSlowLog = now;
                Log("WARN", "Slow tick " + ((int)ms) + " ms in [" + name + "]: " + SlowSteps());
            }
        }
        if (ms < ThresholdMs) return;
        Stalls++; if (ms > LongestStallMs) LongestStallMs = ms;
        Log("WARN", "UI stall " + ((int)ms) + " ms in [" + name + "] (" + Snapshot() + ")");
    }
}

// What the running game's window really looks like. Read-only window calls on the top-level window: no handle to the game's
// process is opened and nothing is sent to it. { minimized, has a title bar or sizing frame, covers its monitor, Windows says
// an exclusive Direct3D application is on screen }.
public static class GameWindow {
    [StructLayout(LayoutKind.Sequential)] struct R { public int L, T, Rg, B; }
    [StructLayout(LayoutKind.Sequential)] struct MI { public int Size; public R Monitor; public R Work; public int Flags; }
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out R r);
    [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int i);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr MonitorFromWindow(IntPtr h, int flags);
    [DllImport("user32.dll")] static extern bool GetMonitorInfo(IntPtr m, ref MI mi);
    [DllImport("shell32.dll")] static extern int SHQueryUserNotificationState(out int state);
    public static bool[] Look(IntPtr h) {
        if (h == IntPtr.Zero) return null;
        bool min = IsIconic(h), frame = false, covers = false, d3d = false;
        int style = GetWindowLong(h, -16);
        frame = (style & 0x00C00000) == 0x00C00000 || (style & 0x00040000) != 0;   // WS_CAPTION, WS_THICKFRAME
        R r; MI mi = new MI(); mi.Size = Marshal.SizeOf(typeof(MI));
        if (!GetWindowRect(h, out r) || !GetMonitorInfo(MonitorFromWindow(h, 2), ref mi)) return null;
        covers = r.L <= mi.Monitor.L && r.T <= mi.Monitor.T && r.Rg >= mi.Monitor.Rg && r.B >= mi.Monitor.B;
        int q; if (SHQueryUserNotificationState(out q) == 0) d3d = q == 3;   // QUNS_RUNNING_D3D_FULL_SCREEN
        return new bool[] { min, frame, covers, d3d };
    }
}

public static class ProcCache {
    static readonly object gate = new object();
    static string[] names = new string[0]; static Dictionary<string, List<int>> byName = new Dictionary<string, List<int>>(StringComparer.OrdinalIgnoreCase);
    static Thread th; static long lastAsk; static long lastRead;
    public static int Reads;
    public static double LastReadMs;
    static void Read() {
        var sw = Stopwatch.StartNew();
        var d = new Dictionary<string, List<int>>(StringComparer.OrdinalIgnoreCase); var l = new List<string>();
        try {
            foreach (Process p in Process.GetProcesses()) {
                try { string n = p.ProcessName; l.Add(n); List<int> ids; if (!d.TryGetValue(n, out ids)) { ids = new List<int>(); d[n] = ids; } ids.Add(p.Id); } catch (Exception) { }
                finally { p.Dispose(); }
            }
        } catch (Exception) { }
        lock (gate) { names = l.ToArray(); byName = d; }
        Interlocked.Exchange(ref lastRead, DateTime.UtcNow.Ticks); Reads++; LastReadMs = sw.Elapsed.TotalMilliseconds;
    }
    static void Ask() {
        Interlocked.Exchange(ref lastAsk, DateTime.UtcNow.Ticks);
        if (th != null && th.IsAlive) return;
        lock (gate) {
            if (th != null && th.IsAlive) return;
            if (Interlocked.Read(ref lastRead) == 0) Read();   // very first call: one synchronous read so the answer is real
            th = new Thread(Loop); th.IsBackground = true; th.Name = "ProcCache"; th.Priority = ThreadPriority.BelowNormal; th.Start();
        }
    }
    static void Loop() {
        // runs while someone keeps asking (stops 15 s after the last question: zero cost when nothing needs it)
        while (new TimeSpan(DateTime.UtcNow.Ticks - Interlocked.Read(ref lastAsk)).TotalSeconds < 15) {
            Thread.Sleep(1500);
            Read();
        }
    }
    public static string[] Names() { Ask(); lock (gate) return names; }
    public static bool Running(string name) { Ask(); lock (gate) return byName.ContainsKey(name ?? ""); }
    public static int[] Pids(string name) { Ask(); lock (gate) { List<int> l; return byName.TryGetValue(name ?? "", out l) ? l.ToArray() : new int[0]; } }
}

// PC check clean-up: the folder walk (temp files, shader caches; up to 50 000 files) runs on a pool thread, PowerShell
// pumps the window while it waits (Get-BoostCleanFiles, src\core\Boost.ps1). Never follows a link / junction, at most
// maxDepth levels, stops adding at max files.
public static class FileWalk {
    public static System.Threading.Tasks.Task<List<FileInfo>> OlderThan(string root, DateTime before, int maxDepth, int max) {
        return System.Threading.Tasks.Task.Factory.StartNew<List<FileInfo>>(() => {
            var l = new List<FileInfo>();
            try { Walk(new DirectoryInfo(root), before, 0, maxDepth, max, l); } catch (Exception) { }
            return l;
        });
    }
    static void Walk(DirectoryInfo dir, DateTime before, int depth, int maxDepth, int max, List<FileInfo> l) {
        try {
            foreach (FileInfo f in dir.GetFiles()) {
                if (l.Count >= max) return;
                if ((f.Attributes & FileAttributes.ReparsePoint) != 0) continue;
                if (f.LastWriteTime < before) l.Add(f);
            }
            if (depth >= maxDepth) return;
            foreach (DirectoryInfo d in dir.GetDirectories()) { if ((d.Attributes & FileAttributes.ReparsePoint) == 0) Walk(d, before, depth + 1, maxDepth, max, l); }
        } catch (Exception) { }
    }
}

// Colour ramp keeper: SetDeviceGammaRamp goes through the display driver and can block for a long time (stretched resolution,
// a game in front, NVIDIA / AMD control panels). The tick only queues the wanted ramp here; this thread applies the latest
// one (older requests are dropped) and the UI thread never waits for the driver.
public static class GammaWorker {
    static readonly object gate = new object();
    static readonly object writeGate = new object();   // one driver write at a time (worker or settle), in the order asked; never taken by the UI thread
    static Thread th; static bool pending; static int busy; static int gen; static string dev = ""; static double bri, con, gam = 1;
    public static int Applied; public static double LastMs, LongestMs;
    static int settleGen = -1; static string settleDev; static ushort[] settleRamp;   // the one-monitor settle running now (Activate)
    public static void Apply(string device, double b, double c, double g) {
        ushort[] want = Display.Ramp(b, c, g);
        lock (gate) {
            // the same colours a settle is already keeping on that monitor: the settle goes on (the 2 s re-apply of the tick
            // used to stop it, and a late driver reset then left the screen without colours until the next tick)
            if (settleGen == gen && settleRamp != null && string.Equals(settleDev, device ?? "", StringComparison.OrdinalIgnoreCase) && SameRamp(settleRamp, want)) return;
            dev = device ?? ""; bri = b; con = c; gam = g; pending = true; gen++;
            if (th == null || !th.IsAlive) { th = new Thread(Loop); th.IsBackground = true; th.Name = "GammaWorker"; th.Priority = ThreadPriority.BelowNormal; th.Start(); }
            Monitor.PulseAll(gate);
        }
    }
    // Back to normal: a ramp still queued must never land after the reset.
    // A ramp being written right now is waited for (3 s at most), so it cannot land after the reset either.
    public static void Cancel() { lock (gate) { pending = false; gen++; for (int i = 0; busy > 0 && i < 30; i++) Monitor.Wait(gate, 100); } }
    // After a reset: the same colours again a few times (a mode change can bring the old ramp back). null ramp = neutral.
    // Any later Apply or Cancel stops it.
    public static void Settle(string[] devices, ushort[][] ramps) {
        int mine;
        lock (gate) {
            mine = ++gen;
            bool one = devices != null && devices.Length == 1 && ramps != null && ramps.Length == 1 && ramps[0] != null && ramps[0].Length == 768;
            settleGen = one ? mine : -1; settleDev = one ? (devices[0] ?? "") : null; settleRamp = one ? ramps[0] : null;
        }
        Thread t = new Thread(delegate() {
            // the driver can bring the old ramp back several seconds after a mode change, and it can ignore a write equal to
            // the one it believes is current: so, often at first, a ramp one invisible step off and then the right one
            // Measured on a real screen (2026-12-07): the driver puts a neutral ramp back 150-500 ms after a mode change, sometimes
            // twice, and applies a write a little late. So: every 100 ms for the first 1.5 s, then slower; each write is read back.
            int[] waits = new int[] { 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 200, 300, 500, 800, 1200, 2000, 3000, 4000 };
            // The driver write runs OUTSIDE gate (it can block for seconds): Apply / Cancel on the UI thread never wait for it,
            // except Cancel, which waits (bounded) for a write already started, so it cannot land after a reset.
            foreach (int ms in waits) {
                Thread.Sleep(ms);
                lock (writeGate) {
                    lock (gate) { if (mine != gen) return; busy++; }
                    try {
                        for (int i = 0; i < devices.Length; i++) {
                            try {
                                ushort[] target = ramps[i] != null && ramps[i].Length == 768 ? ramps[i] : Display.Ramp(0, 1, 1);
                                ushort[] nudge = (ushort[])target.Clone();
                                for (int c = 0; c < 3; c++) { int k = c * 256 + 128; nudge[k] = (ushort)(nudge[k] >= 64 ? nudge[k] - 64 : nudge[k] + 64); }
                                Display.SetRamp(devices[i], nudge);
                                Display.SetRamp(devices[i], target);
                                // the last write must be the target: read back, written again when the driver still shows another ramp
                                if (!SameRamp(Display.GetRamp(devices[i]), target)) { Thread.Sleep(20); Display.SetRamp(devices[i], target); }
                            } catch (Exception) { }
                        }
                    } finally { lock (gate) { busy--; Monitor.PulseAll(gate); } }
                }
            }
            lock (gate) { if (settleGen == mine) settleGen = -1; }   // done: the tick's re-apply takes over
        });
        t.IsBackground = true; t.Name = "GammaSettle"; t.Start();
    }
    static bool SameRamp(ushort[] a, ushort[] b) {
        if (a == null || b == null || a.Length != b.Length) return false;
        for (int i = 0; i < a.Length; i++) if (a[i] != b[i]) return false;
        return true;
    }
    static void Loop() {
        while (true) {
            string d; double b, c, g;
            lock (gate) {
                while (!pending) { if (!Monitor.Wait(gate, 30000)) { th = null; return; } }   // idle for 30 s: the thread ends, the next Apply starts it again
            }
            var sw = Stopwatch.StartNew();
            lock (writeGate) {
                lock (gate) {
                    if (!pending) continue;   // cancelled while a settle write was running
                    pending = false; busy++; d = dev; b = bri; c = con; g = gam;
                }
                sw.Restart();
                try { Display.Gamma(d, b, c, g); } catch (Exception) { }
                lock (gate) { busy--; Monitor.PulseAll(gate); }
            }
            LastMs = sw.Elapsed.TotalMilliseconds; if (LastMs > LongestMs) LongestMs = LastMs; Applied++;
            if (LastMs > 250) UiWatch.Log("WARN", "Gamma ramp took " + ((int)LastMs) + " ms (applied off the UI thread)");
        }
    }
}

// Memory give-back for a tray app that sleeps: a full compacting collection (what the garbage of page builds and ticks left), then
// the working set is emptied (psapi EmptyWorkingSet). Windows pages back only what the app touches again, so a hidden FastConfig
// keeps about 25 MB resident instead of 250 MB. Collect = false when something is drawing over a game: a blocking collection
// would also stop the overlay thread for 100 - 200 ms.
public static class MemTrim {
    [System.Runtime.InteropServices.DllImport("psapi.dll")] static extern bool EmptyWorkingSet(IntPtr h);
    public static int Count;
    public static double LastMs;
    public static long WsBeforeMB, WsAfterMB;
    public static void Trim(bool collect) {
        Stopwatch w = Stopwatch.StartNew();
        try {
            Process p = Process.GetCurrentProcess();
            WsBeforeMB = p.WorkingSet64 >> 20;
            if (collect) {
                ScreenPic.Release();
                GC.Collect(2, GCCollectionMode.Forced, true);
                GC.WaitForPendingFinalizers();
                GC.Collect(2, GCCollectionMode.Forced, true);
            }
            EmptyWorkingSet(p.Handle);
            p.Refresh(); WsAfterMB = p.WorkingSet64 >> 20;
        } catch (Exception) { }
        LastMs = w.Elapsed.TotalMilliseconds; Count++;
    }
}
