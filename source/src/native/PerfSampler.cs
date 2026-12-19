// Echantillonneur leger de charge : CPU, GPU, memoire. Aucune dependance, aucun droit administrateur.
// Le CPU et le GPU sont mesures par un petit thread de fond (1 mesure par seconde) qui s'arrete tout seul
// quand plus personne ne demande de valeurs : Sample() ne bloque donc jamais.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Net.NetworkInformation;
using System.Runtime.InteropServices;
using System.Threading;

public static class PerfSampler {
    [StructLayout(LayoutKind.Sequential)] struct FT { public uint Lo, Hi; }
    [StructLayout(LayoutKind.Sequential)] struct MemStatus {
        public uint Length, Load;
        public ulong TotalPhys, AvailPhys, TotalPage, AvailPage, TotalVirt, AvailVirt, AvailExt;
    }
    [DllImport("kernel32.dll")] static extern bool GetSystemTimes(out FT idle, out FT kernel, out FT user);
    [DllImport("kernel32.dll")] static extern bool GlobalMemoryStatusEx(ref MemStatus m);
    [DllImport("iphlpapi.dll")] static extern int GetBestInterface(uint destAddr, out uint index);
    static int pNetIf = -1;

    static readonly object gate = new object();
    static Thread th, thG;
    static long lastAsk;
    static double cpu = -1, gpu = -1;
    static ulong pIdle, pTotal; static bool havePrev;
    static PerformanceCounterCategory cat;
    static Dictionary<string, CounterSample> prevG;
    static bool gpuDead; static int gpuFails;
    // Refresh of the background loops (stats overlay setting, 250..2000 ms; the GPU counters at most every 500 ms).
    public static int IntervalMs = 1000;
    static int CpuSleep { get { return Math.Max(250, Math.Min(2000, IntervalMs)); } }
    // Extra numbers, measured only while someone asked for them in the last 10 s: VRAM, GPU temperature, network rate.
    static long askVram, askTemp, askNet;
    static double vram = -1, gtemp = -1, down = -1, up = -1;
    static PerformanceCounterCategory catV; static bool vramDead;
    static long pRx, pTx, pNetTicks;
    static bool Asked(long at) { return new TimeSpan(DateTime.UtcNow.Ticks - Interlocked.Read(ref at)).TotalSeconds < 10; }
    // Dedicated video memory in use, GB (all adapters); -1 = unknown.
    public static double VramGb() { Interlocked.Exchange(ref askVram, DateTime.UtcNow.Ticks); Sample(); return vram; }
    // GPU temperature in C (NVIDIA through nvml.dll, no admin rights); -1 = unknown or no NVIDIA GPU.
    public static double GpuTempC() { Interlocked.Exchange(ref askTemp, DateTime.UtcNow.Ticks); Sample(); return gtemp; }
    public static bool GpuTempAvailable() { return Nvml.Ready(); }
    // { download, upload } in bytes per second of the adapter that reaches the internet (all adapters that are up,
    // loopback / tunnels skipped, when Windows cannot say which one that is); -1 = unknown.
    public static double[] NetRate() { Interlocked.Exchange(ref askNet, DateTime.UtcNow.Ticks); Sample(); return new double[] { down, up }; }

    static ulong U(FT f) { return ((ulong)f.Hi << 32) | f.Lo; }

    // Retourne { cpu %, ram %, gpu % } ; -1 = inconnu (pas encore mesure ou indisponible).
    public static double[] Sample() {
        Interlocked.Exchange(ref lastAsk, DateTime.UtcNow.Ticks);
        lock (gate) {
            if (th == null || !th.IsAlive) {
                th = new Thread(Loop); th.IsBackground = true; th.Priority = ThreadPriority.BelowNormal; th.Start();
            }
            // le GPU a son propre thread : la 1re lecture des compteurs Windows peut etre lente
            if (thG == null || !thG.IsAlive) {
                thG = new Thread(LoopGpu); thG.IsBackground = true; thG.Priority = ThreadPriority.BelowNormal; thG.Start();
            }
        }
        return new double[] { cpu, Ram(), gpu };
    }

    // Memory in use, in GB (total - available); -1 if unknown.
    public static double RamUsedGb() {
        try {
            var m = new MemStatus(); m.Length = 64;
            if (GlobalMemoryStatusEx(ref m)) return Math.Round((m.TotalPhys - m.AvailPhys) / 1073741824.0, 1);
        } catch { }
        return -1;
    }

    public static double Ram() {
        try {
            var m = new MemStatus(); m.Length = 64;
            if (GlobalMemoryStatusEx(ref m)) return m.Load;
        } catch { }
        return -1;
    }

    static void Loop() {
        try {
            havePrev = false;
            while (new TimeSpan(DateTime.UtcNow.Ticks - Interlocked.Read(ref lastAsk)).TotalSeconds < 10) {
                SampleCpu();
                if (Asked(askNet)) SampleNet(); else { down = -1; up = -1; pNetTicks = 0; }
                Thread.Sleep(CpuSleep);
            }
        } catch { }
        cpu = -1; down = -1; up = -1; pNetTicks = 0;
    }

    static void LoopGpu() {
        try {
            while (new TimeSpan(DateTime.UtcNow.Ticks - Interlocked.Read(ref lastAsk)).TotalSeconds < 10) {
                SampleGpu();
                if (Asked(askVram)) SampleVram(); else vram = -1;
                if (Asked(askTemp)) gtemp = Nvml.Read(); else gtemp = -1;
                Thread.Sleep(Math.Max(500, CpuSleep));
            }
        } catch { }
        gpu = -1; prevG = null; vram = -1; gtemp = -1;
    }

    static void SampleVram() {
        if (vramDead) return;
        try {
            if (catV == null) catV = new PerformanceCounterCategory("GPU Adapter Memory"); /*i18n-ok*/
            var all = catV.ReadCategory();
            if (!all.Contains("Dedicated Usage")) { vramDead = true; return; }
            double sum = 0;
            foreach (InstanceData d in all["Dedicated Usage"].Values) sum += d.RawValue; /*i18n-ok*/
            vram = Math.Round(sum / 1073741824.0, 1);
        } catch { vram = -1; vramDead = true; }
    }

    static void SampleNet() {
        try {
            long rx = 0, tx = 0;
            // adding every adapter counts the same bytes twice behind a VPN or a virtual switch: take the one that
            // carries the internet route (1.1.1.1 is the same in either byte order; nothing is sent)
            int best = -1;
            try { uint bi; if (GetBestInterface(0x01010101u, out bi) == 0) best = (int)bi; } catch { }
            NetworkInterface only = null;
            var all = NetworkInterface.GetAllNetworkInterfaces();
            if (best >= 0) foreach (NetworkInterface ni in all) {
                try { var v4 = ni.GetIPProperties().GetIPv4Properties(); if (v4 != null && v4.Index == best) { only = ni; break; } } catch { }
            }
            foreach (NetworkInterface ni in all) {
                if (only != null) { if (ni != only) continue; }
                else {
                    if (ni.OperationalStatus != OperationalStatus.Up) continue;
                    NetworkInterfaceType t = ni.NetworkInterfaceType;
                    if (t == NetworkInterfaceType.Loopback || t == NetworkInterfaceType.Tunnel) continue;
                }
                try { IPInterfaceStatistics s = ni.GetIPStatistics(); rx += s.BytesReceived; tx += s.BytesSent; } catch { }
            }
            int usedIf = only != null ? best : -1;
            if (usedIf != pNetIf) { pNetIf = usedIf; pNetTicks = 0; }   // another adapter: its counters start elsewhere
            long now = DateTime.UtcNow.Ticks;
            if (pNetTicks > 0 && now > pNetTicks) {
                double dt = (now - pNetTicks) / 1e7;
                down = Math.Max(0, (rx - pRx) / dt); up = Math.Max(0, (tx - pTx) / dt);
            }
            pRx = rx; pTx = tx; pNetTicks = now;
        } catch { down = -1; up = -1; }
    }

    static void SampleCpu() {
        try {
            FT i, k, u;
            if (!GetSystemTimes(out i, out k, out u)) return;
            ulong idle = U(i), total = U(k) + U(u);
            if (havePrev && total > pTotal) {
                double dt = total - pTotal, di = idle - pIdle;
                cpu = Math.Max(0, Math.Min(100, 100.0 * (dt - di) / dt));
            }
            pIdle = idle; pTotal = total; havePrev = true;
        } catch { cpu = -1; }
    }

    // One "GPU Engine" instance per process and per engine: "pid_<n>_luid_<a>_<b>_phys_<n>_eng_<n>_engtype_<type>".
    // The GPU number is the busiest single engine (what Task Manager shows): processes are added up per engine, and
    // two engines or two graphics cards are never added together.
    public static double BusiestEngine(IEnumerable<KeyValuePair<string, double>> instances) {
        var sums = new Dictionary<string, double>(StringComparer.OrdinalIgnoreCase);
        foreach (var kv in instances) {
            int ix = kv.Key.IndexOf("luid_", StringComparison.Ordinal);
            string engine = ix >= 0 ? kv.Key.Substring(ix) : kv.Key;
            double old; sums.TryGetValue(engine, out old); sums[engine] = old + kv.Value;
        }
        double best = 0;
        foreach (var v in sums.Values) if (v > best) best = v;
        return Math.Max(0, Math.Min(100, best));
    }

    static void SampleGpu() {
        if (gpuDead) return;
        try {
            if (cat == null) cat = new PerformanceCounterCategory("GPU Engine"); /*i18n-ok*/
            var all = cat.ReadCategory();
            if (!all.Contains("Utilization Percentage")) { gpuDead = true; return; }
            var col = all["Utilization Percentage"]; /*i18n-ok*/
            var cur = new Dictionary<string, CounterSample>();
            var use = new List<KeyValuePair<string, double>>();
            foreach (string name in col.Keys) {
                CounterSample s = col[name].Sample;
                cur[name] = s;
                CounterSample p;
                if (prevG != null && prevG.TryGetValue(name, out p)) use.Add(new KeyValuePair<string, double>(name, CounterSample.Calculate(p, s)));
            }
            if (prevG != null) gpu = BusiestEngine(use);
            prevG = cur; gpuFails = 0;
        } catch {
            gpu = -1; prevG = null;
            if (++gpuFails > 3) gpuDead = true;
        }
    }
}

// NVIDIA GPU temperature through nvml.dll (ships with the NVIDIA driver, readable without admin rights). Loaded once,
// lazily; no NVIDIA GPU / no nvml = unavailable (the metric is then not offered). Nothing for AMD / Intel or the CPU:
// those need a kernel driver or admin rights, so FastConfig does not show them.
static class Nvml {
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr LoadLibrary(string path);
    [DllImport("nvml.dll", EntryPoint = "nvmlInit_v2")] static extern int Init();
    [DllImport("nvml.dll", EntryPoint = "nvmlDeviceGetHandleByIndex_v2")] static extern int Handle(uint index, out IntPtr dev);
    [DllImport("nvml.dll", EntryPoint = "nvmlDeviceGetTemperature")] static extern int Temp(IntPtr dev, int sensor, out uint t);
    static readonly object gate = new object();
    static int state;                            // 0 not tried, 1 ready, -1 unavailable
    static IntPtr dev;
    public static bool Ready() {
        lock (gate) {
            if (state != 0) return state > 0;
            state = -1;
            try {
                string sys = Environment.GetFolderPath(Environment.SpecialFolder.System);
                string pf = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
                IntPtr h = LoadLibrary(System.IO.Path.Combine(sys, "nvml.dll"));
                if (h == IntPtr.Zero) h = LoadLibrary(System.IO.Path.Combine(pf, "NVIDIA Corporation\\NVSMI\\nvml.dll"));
                if (h == IntPtr.Zero) return false;
                if (Init() != 0) return false;
                IntPtr d;
                if (Handle(0, out d) != 0) return false;
                uint t;
                if (Temp(d, 0, out t) != 0) return false;
                dev = d; state = 1;
            } catch { state = -1; }
            return state > 0;
        }
    }
    public static double Read() {
        if (!Ready()) return -1;
        try { uint t; return Temp(dev, 0, out t) == 0 && t > 0 && t < 150 ? (double)t : -1.0; } catch { return -1; }
    }
}

// Network: ICMP round trip to one host, at most 1 ping per second, on a background thread that stops by itself
// 10 s after the last Sample() call. Ping = last answer, jitter = mean change between answers, loss = % unanswered,
// over the last 20 pings. Sample() never blocks (DNS and timeouts happen on the thread).
public static class NetSampler {
    public static int Sent;   // tests: pings sent
    public const int Window = 20;
    static readonly object gate = new object();
    static readonly List<double> win = new List<double>();   // round trip in ms, -1 = lost
    static string host = "1.1.1.1";
    static Thread th;
    static long lastAsk;

    // { ping ms, jitter ms, loss % } ; -1 = unknown (nothing measured yet).
    public static double[] Sample(string h) {
        if (!NetGate.Try()) { lock (gate) win.Clear(); return new double[] { -1, -1, -1 }; }   // offline: no ping at all
        Interlocked.Exchange(ref lastAsk, DateTime.UtcNow.Ticks);
        lock (gate) {
            h = (h ?? "").Trim();
            if (h.Length == 0) h = "1.1.1.1";
            if (!string.Equals(h, host, StringComparison.OrdinalIgnoreCase)) { host = h; win.Clear(); }
            if (th == null || !th.IsAlive) { th = new Thread(Loop); th.IsBackground = true; th.Priority = ThreadPriority.BelowNormal; th.Start(); }
            return Compute(win.ToArray());
        }
    }
    public static string Host { get { lock (gate) return host; } }

    // Pure maths (tests): rtts in ms, -1 = lost.
    public static double[] Compute(double[] rtts) {
        double ping = -1, jitter = -1, loss = -1;
        if (rtts == null || rtts.Length == 0) return new double[] { ping, jitter, loss };
        int lost = 0, ok = 0; double prev = -1, sum = 0; int diffs = 0;
        foreach (double r in rtts) {
            if (r < 0) { lost++; continue; }
            ok++; ping = r;
            if (prev >= 0) { sum += Math.Abs(r - prev); diffs++; }
            prev = r;
        }
        loss = 100.0 * lost / rtts.Length;
        if (diffs > 0) jitter = sum / diffs;
        return new double[] { ping, jitter, loss };
    }

    static void Loop() {
        try {
            using (var p = new Ping()) {
                while (new TimeSpan(DateTime.UtcNow.Ticks - Interlocked.Read(ref lastAsk)).TotalSeconds < 10) {
                    var sw = Stopwatch.StartNew();
                    string h; lock (gate) h = host;
                    double rtt = -1;
                    if (!NetGate.Allowed) break;   // switched off while measuring
                    try {
                        Interlocked.Increment(ref Sent);
                        PingReply r = p.Send(h, 1000);
                        if (r != null && r.Status == IPStatus.Success) rtt = r.RoundtripTime;
                    } catch { rtt = -1; }
                    lock (gate) {
                        if (string.Equals(h, host, StringComparison.OrdinalIgnoreCase)) {
                            win.Add(rtt);
                            while (win.Count > Window) win.RemoveAt(0);
                        }
                    }
                    int rest = 1000 - (int)sw.ElapsedMilliseconds;
                    if (rest > 0) Thread.Sleep(rest);
                }
            }
        } catch { }
        lock (gate) win.Clear();
    }
}
