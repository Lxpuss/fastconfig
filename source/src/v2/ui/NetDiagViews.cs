// Network check: measuring (ping / TCP connect / DNS lookups on background threads) and the history chart.
//   INetPinger / RealNetPinger  one probe -> milliseconds (< 0 = no answer). Tests plug a fake one in: no network traffic.
//   NetTargetSpec / NetStat      what to measure / what came out (sent, lost, min, avg, max, jitter).
//   NetRun                       one thread per target; nothing exists until Start, everything stops at Cancel / the end.
//   NetChart                     history chart (ping lines + loss bars) drawn once, no timer.
// The module code (src\core\NetDiag.ps1, page src\app\NetDiagPage.ps1) creates these only while the page is open and a check runs.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Threading;
using System.Windows.Forms;

public interface INetPinger { double Probe(string host, string kind, int timeoutMs); }

public sealed class RealNetPinger : INetPinger {
    static readonly Random rnd = new Random();
    // kind: icmp | tcp:<port> | dns (host is ignored: a random name is asked to the resolver, an "unknown name" answer counts)
    public double Probe(string host, string kind, int timeoutMs) {
        if (!NetGate.Try()) return -1;   // offline (the page never starts a check then)
        try {
            var sw = Stopwatch.StartNew();
            if (kind == "dns") {
                string name; lock (rnd) name = "fc" + rnd.Next(100000000, 999999999) + ".com";
                try { Dns.GetHostAddresses(name); } catch (SocketException e) { if (e.SocketErrorCode != SocketError.HostNotFound && e.SocketErrorCode != SocketError.NoData) return -1; }
                return sw.Elapsed.TotalMilliseconds;
            }
            if (kind != null && kind.StartsWith("tcp:")) {
                int port; if (!int.TryParse(kind.Substring(4), out port) || port < 1 || port > 65535) return -1;
                using (var c = new TcpClient()) {
                    IAsyncResult ar = c.BeginConnect(host, port, null, null);
                    if (!ar.AsyncWaitHandle.WaitOne(timeoutMs)) return -1;
                    c.EndConnect(ar); return sw.Elapsed.TotalMilliseconds;
                }
            }
            using (var p = new Ping()) {
                PingReply r = p.Send(host, timeoutMs);
                if (r == null || r.Status != IPStatus.Success) return -1;
                return Math.Max(0.5, sw.Elapsed.TotalMilliseconds);
            }
        } catch (Exception) { return -1; }
    }
}

public sealed class NetTargetSpec { public string Id = "", Name = "", Host = "", Kind = "icmp"; }

public sealed class NetStat {
    public string Id = "", Name = ""; public int Sent, Lost, Planned; public double Min, Avg, Max, Jitter, Last; public bool Finished;
    public double LossPct { get { return Sent == 0 ? 0 : 100.0 * Lost / Sent; } }
    // rtts: one entry per probe, < 0 = lost.
    public static NetStat Compute(string id, string name, IList<double> rtts) {
        var s = new NetStat(); s.Id = id; s.Name = name; s.Sent = rtts.Count;
        double sum = 0, jit = 0, prev = -1; int ok = 0, jn = 0; s.Min = 0; s.Max = 0;
        foreach (double r in rtts) {
            if (r < 0) { s.Lost++; continue; }
            if (ok == 0 || r < s.Min) s.Min = r; if (r > s.Max) s.Max = r;
            sum += r; ok++; s.Last = r;
            if (prev >= 0) { jit += Math.Abs(r - prev); jn++; }
            prev = r;
        }
        s.Avg = ok > 0 ? sum / ok : 0; s.Jitter = jn > 0 ? jit / jn : 0;
        return s;
    }
}

public sealed class NetRun {
    readonly NetTargetSpec[] specs; readonly INetPinger pinger; readonly int count, gapMs, timeoutMs;
    readonly List<double>[] data; readonly bool[] fin; readonly object gate = new object(); Thread[] ths; volatile bool cancel;
    public int Started;
    public NetRun(IList<NetTargetSpec> targets, INetPinger p, int pings, int gap, int timeout) {
        specs = new NetTargetSpec[targets.Count]; targets.CopyTo(specs, 0);
        pinger = p; count = Math.Max(1, Math.Min(100, pings)); gapMs = Math.Max(0, Math.Min(2000, gap)); timeoutMs = Math.Max(200, Math.Min(5000, timeout));
        data = new List<double>[specs.Length]; fin = new bool[specs.Length];
        for (int i = 0; i < specs.Length; i++) data[i] = new List<double>();
    }
    public bool Done { get { lock (gate) { foreach (bool f in fin) if (!f) return false; return true; } } }
    public bool Cancelled { get { return cancel; } }
    public void Start() {
        if (ths != null) return;
        ths = new Thread[specs.Length];
        for (int i = 0; i < specs.Length; i++) {
            int k = i; Started++;
            ths[i] = new Thread(delegate () { Work(k); }); ths[i].IsBackground = true; ths[i].Name = "NetCheck"; ths[i].Priority = ThreadPriority.BelowNormal; ths[i].Start();
        }
    }
    void Work(int k) {
        try {
            for (int n = 0; n < count && !cancel; n++) {
                double r = -1; try { r = pinger.Probe(specs[k].Host, specs[k].Kind, timeoutMs); } catch (Exception) { r = -1; }
                lock (gate) data[k].Add(r);
                for (int w = 0; w < gapMs && !cancel; w += 25) Thread.Sleep(Math.Min(25, gapMs - w));
            }
        } finally { lock (gate) fin[k] = true; }
    }
    public void Cancel() { cancel = true; }
    // Waits for the threads (tests, closing the page). false = still running after the time.
    public bool Wait(int ms) { if (ths == null) return true; int end = Environment.TickCount + ms; foreach (Thread t in ths) { int left = end - Environment.TickCount; if (left <= 0 || !t.Join(left)) return false; } return true; }
    public NetStat[] Snapshot() {
        lock (gate) {
            var r = new NetStat[specs.Length];
            for (int i = 0; i < specs.Length; i++) { r[i] = NetStat.Compute(specs[i].Id, specs[i].Name, data[i]); r[i].Planned = count; r[i].Finished = fin[i]; }
            return r;
        }
    }
}

// History chart: one point per past check. Lines = average ping (internet, router), bars = packet loss. Newest on the right.
public class NetChart : Control {
    double[] net = new double[0], gw = new double[0], loss = new double[0];
    public NetChart() { SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true); }
    public void SetData(double[] internet, double[] router, double[] lossPct) { net = internet ?? new double[0]; gw = router ?? new double[0]; loss = lossPct ?? new double[0]; Invalidate(); }
    public int Points { get { return net.Length; } }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; g.SmoothingMode = SmoothingMode.AntiAlias;
        g.Clear(Th.Card);
        var area = new RectangleF(44, 10, Width - 56, Height - 34);
        using (var pen = new Pen(Th.Line, 1f)) { for (int i = 0; i <= 3; i++) { float y = area.Y + area.Height * i / 3f; g.DrawLine(pen, area.X, y, area.Right, y); } }
        int n = Math.Max(net.Length, Math.Max(gw.Length, loss.Length));
        using (var f = Th.F(8f, FontStyle.Regular)) using (var br = new SolidBrush(Th.Muted)) {
            if (n < 2) { g.DrawString(L.T("Run a few checks to see how your connection changes."), f, br, area.X + 8, area.Y + area.Height / 2 - 8); return; }
            double max = 40; foreach (double v in net) max = Math.Max(max, v); foreach (double v in gw) max = Math.Max(max, v);
            max = Math.Ceiling(max / 20) * 20;
            for (int i = 0; i <= 3; i++) g.DrawString(((int)Math.Round(max * (3 - i) / 3)).ToString() + " ms", f, br, 2, area.Y + area.Height * i / 3f - 7);
            float step = n > 1 ? area.Width / (n - 1) : area.Width;
            using (var lb = new SolidBrush(Color.FromArgb(70, Th.Bad))) for (int i = 0; i < loss.Length; i++) { float h = (float)Math.Min(1, loss[i] / 20.0) * area.Height * 0.5f; if (h > 0.5f) g.FillRectangle(lb, area.X + i * step - 3, area.Bottom - h, 6, h); }
            Line(g, gw, area, step, max, Color.FromArgb(150, Th.Muted));
            Line(g, net, area, step, max, Th.Accent);
            using (var lbl = new SolidBrush(Th.Accent)) g.DrawString(L.T("Internet"), f, lbl, area.X, Height - 18);
            using (var lbl = new SolidBrush(Th.Muted)) g.DrawString(L.T("Router"), f, lbl, area.X + 60, Height - 18);
            using (var lbl = new SolidBrush(Th.Bad)) g.DrawString(L.T("Packet loss"), f, lbl, area.X + 112, Height - 18);
        }
    }
    static void Line(Graphics g, double[] v, RectangleF a, float step, double max, Color c) {
        if (v.Length < 2) return;
        var pts = new List<PointF>();
        for (int i = 0; i < v.Length; i++) pts.Add(new PointF(a.X + i * step, a.Bottom - (float)Math.Min(1, v[i] / max) * a.Height));
        using (var pen = new Pen(c, 2f)) { pen.LineJoin = LineJoin.Round; g.DrawLines(pen, pts.ToArray()); }
        using (var b = new SolidBrush(c)) foreach (PointF p in pts) g.FillEllipse(b, p.X - 2.5f, p.Y - 2.5f, 5, 5);
    }
}
