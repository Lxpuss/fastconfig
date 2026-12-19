// Mic overlay: the state of the Windows default microphone (open / muted + live level) as a small overlay.
//   MicCom / CoreAudioMic  Windows Core Audio (IMMDeviceEnumerator, IAudioEndpointVolume, IAudioMeterInformation) by COM interop.
//   MicMonitor             a background thread that reads the backend (mute, peak, device name) and answers mute requests.
//                          Slow poll (250 ms) while nobody needs the meter, fast (25 ms) while the overlay draws a meter.
//   MicStyle / MicView     what the overlay looks like / what it shows now. MicRenderer: style + view -> picture.
//   MicWindow              borderless, topmost, click-through (except Move mode), never activated, per-pixel alpha, on the
//                          overlay UI thread (OverlayHost.cs). Its own timer runs only while something moves.
//   MicPreview             the page preview (same renderer, demo level), timer only while visible.
// Nothing here starts by itself: the module's code (src\core\MicState.ps1) creates and closes these objects.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

// ---------------- Core Audio COM ----------------
[ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class MMDeviceEnumeratorCom { }
[ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDeviceEnumerator {
    [PreserveSig] int EnumAudioEndpoints(int dataFlow, int stateMask, out IntPtr devices);
    [PreserveSig] int GetDefaultAudioEndpoint(int dataFlow, int role, out IMMDevice device);
    [PreserveSig] int GetDevice([MarshalAs(UnmanagedType.LPWStr)] string id, out IMMDevice device);
    [PreserveSig] int RegisterEndpointNotificationCallback(IntPtr client);
    [PreserveSig] int UnregisterEndpointNotificationCallback(IntPtr client);
}
[ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDevice {
    [PreserveSig] int Activate(ref Guid iid, int clsCtx, IntPtr activationParams, [MarshalAs(UnmanagedType.IUnknown)] out object iface);
    [PreserveSig] int OpenPropertyStore(int access, out IPropertyStoreCom props);
    [PreserveSig] int GetId([MarshalAs(UnmanagedType.LPWStr)] out string id);
    [PreserveSig] int GetState(out int state);
}
[StructLayout(LayoutKind.Sequential)] struct PropKeyCom { public Guid Fmt; public uint Pid; }
[StructLayout(LayoutKind.Sequential)] struct PropVariantCom { public ushort Vt; public ushort R1, R2, R3; public IntPtr P; public IntPtr P2; }
[ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IPropertyStoreCom {
    [PreserveSig] int GetCount(out uint count);
    [PreserveSig] int GetAt(uint index, out PropKeyCom key);
    [PreserveSig] int GetValue(ref PropKeyCom key, out PropVariantCom value);
    [PreserveSig] int SetValue(ref PropKeyCom key, ref PropVariantCom value);
    [PreserveSig] int Commit();
}
[ComImport, Guid("5CDF2C82-841E-4546-9722-0CF74078229A"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioEndpointVolume {
    [PreserveSig] int RegisterControlChangeNotify(IntPtr p);
    [PreserveSig] int UnregisterControlChangeNotify(IntPtr p);
    [PreserveSig] int GetChannelCount(out uint n);
    [PreserveSig] int SetMasterVolumeLevel(float level, ref Guid ctx);
    [PreserveSig] int SetMasterVolumeLevelScalar(float level, ref Guid ctx);
    [PreserveSig] int GetMasterVolumeLevel(out float level);
    [PreserveSig] int GetMasterVolumeLevelScalar(out float level);
    [PreserveSig] int SetChannelVolumeLevel(uint ch, float level, ref Guid ctx);
    [PreserveSig] int SetChannelVolumeLevelScalar(uint ch, float level, ref Guid ctx);
    [PreserveSig] int GetChannelVolumeLevel(uint ch, out float level);
    [PreserveSig] int GetChannelVolumeLevelScalar(uint ch, out float level);
    [PreserveSig] int SetMute([MarshalAs(UnmanagedType.Bool)] bool mute, ref Guid ctx);
    [PreserveSig] int GetMute([MarshalAs(UnmanagedType.Bool)] out bool mute);
    [PreserveSig] int GetVolumeStepInfo(out uint step, out uint count);
    [PreserveSig] int VolumeStepUp(ref Guid ctx);
    [PreserveSig] int VolumeStepDown(ref Guid ctx);
    [PreserveSig] int QueryHardwareSupport(out uint mask);
    [PreserveSig] int GetVolumeRange(out float min, out float max, out float inc);
}
[ComImport, Guid("C02216F6-8C67-4B5B-9D00-D008E73E0064"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioMeterInformation {
    [PreserveSig] int GetPeakValue(out float peak);
    [PreserveSig] int GetMeteringChannelCount(out uint n);
    [PreserveSig] int GetChannelsPeakValues(uint count, [MarshalAs(UnmanagedType.LPArray)] float[] values);
    [PreserveSig] int QueryHardwareSupport(out uint mask);
}

// What the monitor needs from the audio system (tests plug a fake one in: a test never touches the real microphone).
public interface IMicBackend : IDisposable {
    // false = no capture device (error says why). Follows the Windows default device when it changes.
    bool Read(out string name, out bool muted, out float peak, out string error);
    bool SetMute(bool mute);
}

public sealed class CoreAudioMic : IMicBackend {
    IMMDeviceEnumerator en; IMMDevice dev; IAudioEndpointVolume vol; IAudioMeterInformation meter;
    string id = "", name = ""; int lastCheck;
    [DllImport("ole32.dll")] static extern int PropVariantClear(ref PropVariantCom v);
    static readonly Guid IidVol = new Guid("5CDF2C82-841E-4546-9722-0CF74078229A"), IidMeter = new Guid("C02216F6-8C67-4B5B-9D00-D008E73E0064");

    static void Rel(object o) { try { if (o != null && Marshal.IsComObject(o)) Marshal.ReleaseComObject(o); } catch (Exception) { } }
    void Unbind() { Rel(meter); Rel(vol); Rel(dev); meter = null; vol = null; dev = null; id = ""; name = ""; }
    string DeviceId() {
        IMMDevice d = null;
        try {
            if (en.GetDefaultAudioEndpoint(1, 0, out d) < 0 || d == null) return "";   // eCapture, eConsole
            string s; if (d.GetId(out s) < 0) return ""; return s ?? "";
        } finally { Rel(d); }
    }
    bool Bind() {
        Unbind();
        if (en == null) en = (IMMDeviceEnumerator)new MMDeviceEnumeratorCom();
        IMMDevice d;
        if (en.GetDefaultAudioEndpoint(1, 0, out d) < 0 || d == null) return false;
        dev = d;
        string s; if (d.GetId(out s) < 0) { Unbind(); return false; }
        id = s ?? "";
        object o; Guid g = IidVol;
        if (d.Activate(ref g, 23, IntPtr.Zero, out o) < 0 || o == null) { Unbind(); return false; }
        vol = (IAudioEndpointVolume)o;
        g = IidMeter;
        if (d.Activate(ref g, 23, IntPtr.Zero, out o) < 0 || o == null) { Unbind(); return false; }
        meter = (IAudioMeterInformation)o;
        name = FriendlyName(d);
        return true;
    }
    static string FriendlyName(IMMDevice d) {
        IPropertyStoreCom ps = null;
        try {
            if (d.OpenPropertyStore(0, out ps) < 0 || ps == null) return global::L.T("Microphone");
            PropKeyCom k = new PropKeyCom(); k.Fmt = new Guid("A45C254E-DF1C-4EFD-8020-67D146A850E0"); k.Pid = 14;
            PropVariantCom v;
            if (ps.GetValue(ref k, out v) < 0) return global::L.T("Microphone");
            string r = v.Vt == 31 && v.P != IntPtr.Zero ? Marshal.PtrToStringUni(v.P) : null;
            PropVariantClear(ref v);
            return string.IsNullOrEmpty(r) ? global::L.T("Microphone") : r;
        } catch (Exception) { return global::L.T("Microphone"); } finally { Rel(ps); }
    }
    public bool Read(out string n, out bool muted, out float peak, out string error) {
        n = name; muted = false; peak = 0; error = "";
        try {
            int now = Environment.TickCount;
            if (vol == null || now - lastCheck > 1000 || now - lastCheck < 0) {
                lastCheck = now;
                if (en == null) en = (IMMDeviceEnumerator)new MMDeviceEnumeratorCom();
                string cur = DeviceId();
                if (cur.Length == 0) { Unbind(); error = global::L.T("No microphone found."); n = ""; return false; }
                if (vol == null || cur != id) { if (!Bind()) { error = global::L.T("The microphone could not be opened."); n = ""; return false; } }
            }
            bool m; if (vol.GetMute(out m) < 0) { Unbind(); lastCheck = 0; error = global::L.T("The microphone changed. Reading again."); return false; }
            float p; if (meter.GetPeakValue(out p) < 0) p = 0;
            n = name; muted = m; peak = Math.Max(0f, Math.Min(1f, p));
            return true;
        } catch (Exception e) { Unbind(); lastCheck = 0; error = global::L.F("Windows audio did not answer ({0}).", e.GetType().Name); n = ""; return false; }
    }
    public bool SetMute(bool mute) {
        try {
            if (vol == null) return false;
            Guid ctx = Guid.Empty;
            return vol.SetMute(mute, ref ctx) >= 0;
        } catch (Exception) { return false; }
    }
    public void Dispose() { Unbind(); Rel(en); en = null; }
}

// Reads the backend on a background thread. The UI never waits for audio, except a mute request (at most 1.5 s).
public sealed class MicMonitor : IDisposable {
    readonly IMicBackend be; Thread th; volatile bool stop; readonly AutoResetEvent wake = new AutoResetEvent(false);
    volatile bool avail, muted, fast; volatile float peak; volatile string name = "", error = "";
    long version, polls;
    readonly object reqLock = new object(); int req; readonly ManualResetEventSlim done = new ManualResetEventSlim(false); bool reqResult;
    public int FastMs = 25, SlowMs = 250;
    public event Action Changed;                       // raised on the monitor thread: only post work from it
    public MicMonitor() : this(new CoreAudioMic()) { }
    public MicMonitor(IMicBackend b) { be = b; }
    public bool Available { get { return avail; } }
    public bool Muted { get { return muted; } }
    public float Peak { get { return peak; } }
    public string Name { get { return name; } }
    public string Error { get { return error; } }
    public long Version { get { return Interlocked.Read(ref version); } }
    public long Polls { get { return Interlocked.Read(ref polls); } }
    public bool Running { get { return th != null && th.IsAlive; } }
    public bool Fast { get { return fast; } }
    public void SetFast(bool on) { if (fast == on) return; fast = on; wake.Set(); }

    public void Start() {
        if (Running) return;
        stop = false;
        PollOnce();
        th = new Thread(Loop); th.IsBackground = true; th.Name = "MicMonitor"; th.Priority = ThreadPriority.BelowNormal; th.Start();
    }
    public void Stop() {
        stop = true; wake.Set();
        Thread t = th; th = null;
        if (t != null && t.IsAlive && Thread.CurrentThread != t) t.Join(1500);
    }
    void Loop() {
        while (!stop) {
            try { PollOnce(); } catch (Exception) { }
            wake.WaitOne(fast ? FastMs : SlowMs);
        }
    }
    // One reading (also called directly by tests). Handles a pending mute request first.
    public void PollOnce() {
        int r; lock (reqLock) { r = req; req = 0; }
        if (r != 0) {
            string n0, e0; bool m0; float p0; bool cur = be.Read(out n0, out m0, out p0, out e0) ? m0 : muted;
            bool target = r == 1 ? true : (r == 2 ? false : !cur);
            bool ok = be.SetMute(target);
            reqResult = ok ? target : cur; LastRequestOk = ok;
            done.Set();
        }
        string name2, err; bool m; float p;
        bool a = be.Read(out name2, out m, out p, out err);
        Interlocked.Increment(ref polls);
        bool changed = a != avail || (a && (m != muted || name2 != name));
        avail = a; if (a) { muted = m; peak = p; name = name2; error = ""; } else { peak = 0; error = err ?? ""; name = ""; }
        if (changed) { Interlocked.Increment(ref version); Action h = Changed; if (h != null) { try { h(); } catch (Exception) { } } }
    }
    public bool LastRequestOk;
    // Sets / toggles the Windows mute state. Returns the muted state afterwards (the current one when it failed).
    public bool SetMuted(bool m) { return Request(m ? 1 : 2); }
    public bool Toggle() { return Request(3); }
    bool Request(int kind) {
        if (!Running) { lock (reqLock) req = kind; PollOnce(); return reqResult; }
        lock (reqLock) { req = kind; done.Reset(); }
        wake.Set();
        if (!done.Wait(1500)) return muted;
        return reqResult;
    }
    public void Dispose() { Stop(); try { be.Dispose(); } catch (Exception) { } }
}

// ---------------- Look and state ----------------
public sealed class MicStyle {
    public string Icon = "tile";          // tile | mic | circle | dot | none
    public string Meter = "bar";          // bar | wave | ring | none
    public string Label = "state";        // none | state | device
    public int Scale = 100, Pad = 8, Radius = 14, Opacity = 100, LiveOpacity = 100, PlateAlpha = 90, FadeMs = 250, Seconds = 3;
    public string LiveSpec = "#54DE8E", MutedSpec = "#F05858", IdleSpec = "#8A8A94", TextSpec = "#FFFFFF", PlateSpec = "#121216";
    public string PlateStyle = "solid";   // solid | outline | none
    public bool Rim = true, Hot = true, Discord, HoldMuted = true, GameOk = true;
    public string Mode = "always";        // always | muted | change
    public string Anchor = "tl"; public int OffX = 24, OffY = 24;
    public bool Animated() { return IsFx(LiveSpec) || IsFx(MutedSpec) || IsFx(IdleSpec) || IsFx(TextSpec) || IsFx(PlateSpec); }
    static bool IsFx(string s) { return ColorFx.IsFx(s) || ColorFx.IsRainbowWord(s); }
}

public sealed class MicView {
    public bool Available = true, Muted, DiscordOn, DiscordMuted;
    public float Level;                    // 0..1 display level (already perceptual)
    public string Device = "";
    public bool EffMuted(MicStyle s) { return Muted || (s.Discord && DiscordOn && DiscordMuted); }
    public static MicView Demo(bool muted, double t) {
        var v = new MicView(); v.Muted = muted; v.Device = global::L.T("Headset microphone");
        double w = 0.5 + 0.5 * Math.Sin(t * 5.1) * Math.Sin(t * 1.7 + 1.0); v.Level = muted ? 0f : (float)Math.Max(0, Math.Min(1, 0.12 + 0.8 * w * (0.6 + 0.4 * Math.Sin(t * 11.3))));
        return v;
    }
}

public sealed class MicPlan { public int W, H; public float Sc; public RectangleF IconR, LabelR, MeterR; public string Text = ""; public string Icon = "none", Meter = "none"; }

public static class MicRenderer {
    // Perceptual level: -60 dB..0 dB -> 0..1
    public static float ToDisplay(float peak) {
        if (peak <= 0.001f) return 0f;
        double db = 20 * Math.Log10(peak);
        return (float)Math.Max(0, Math.Min(1, (db + 60) / 60));
    }
    public static string LabelText(MicStyle s, MicView v) {
        if (s.Label == "none") return "";
        if (s.Label == "device") { string d = v.Device ?? ""; return d.Length > 24 ? d.Substring(0, 23) + "…" : d; }
        if (v.Muted) return global::L.T("MUTED");
        if (s.Discord && v.DiscordOn && v.DiscordMuted) return global::L.T("DISCORD MUTED");
        return global::L.T("LIVE");
    }
    public static MicPlan Plan(MicStyle s, MicView v) {
        var p = new MicPlan(); float sc = Math.Max(0.5f, Math.Min(3f, s.Scale / 100f)); p.Sc = sc;
        float pad = Math.Max(2, Math.Min(24, s.Pad)) * sc;
        string icon = s.Icon, meter = s.Meter;
        if (meter == "ring" && (icon == "none" || icon == "dot")) meter = "bar";
        p.Icon = icon; p.Meter = meter; p.Text = LabelText(s, v);
        float ib = icon == "none" ? 0 : (icon == "dot" ? 22 * sc : 40 * sc);
        float gap = 10 * sc, lblH = 15 * sc, tw = 0;
        if (p.Text.Length > 0) { Font f = CrispText.Get(1, 13 * sc); tw = CrispText.Adv(p.Text, f); }
        bool bar = meter == "bar", wave = meter == "wave";
        float mw = bar ? 84 * sc : (wave ? 34 * sc : 0), mh = bar ? 8 * sc : (wave ? 16 * sc : 0);
        float colW = Math.Max(tw, mw), colH = 0;
        if (p.Text.Length > 0 && mh > 0) colH = lblH + 5 * sc + mh; else if (p.Text.Length > 0) colH = lblH; else colH = mh;
        float h = Math.Max(ib, colH), w = ib + (ib > 0 && colW > 0 ? gap : 0) + colW;
        p.W = (int)Math.Ceiling(Math.Max(24 * sc, w + 2 * pad)); p.H = (int)Math.Ceiling(Math.Max(20 * sc, h + 2 * pad));
        float x = pad + (p.W - 2 * pad - w) / 2f;
        p.IconR = new RectangleF(x, (p.H - ib) / 2f, ib, ib);
        float cx = x + ib + (ib > 0 && colW > 0 ? gap : 0), cy = (p.H - colH) / 2f;
        if (p.Text.Length > 0) { p.LabelR = new RectangleF(cx, cy, colW, lblH); p.MeterR = new RectangleF(cx, cy + lblH + 5 * sc, colW, mh); }
        else p.MeterR = new RectangleF(cx, cy, colW, mh);
        return p;
    }
    static ColorSlot Slot(string spec, Color def) { return ColorSlot.Parse(spec, def); }
    public static Bitmap Render(MicStyle s, MicView v, double clock) {
        MicPlan p = Plan(s, v); return Paint(p, s, v, clock);
    }
    public static Bitmap Paint(MicPlan p, MicStyle s, MicView v, double clock) {
        var bmp = new Bitmap(p.W, p.H, PixelFormat.Format32bppPArgb);
        bool muted = v.EffMuted(s), idle = !v.Available && !v.DiscordOn;
        ColorSlot st = Slot(idle ? s.IdleSpec : (muted ? s.MutedSpec : s.LiveSpec), idle ? Color.Gray : (muted ? Color.IndianRed : Color.MediumSeaGreen));
        ColorSlot live = Slot(s.LiveSpec, Color.MediumSeaGreen), tx = Slot(s.TextSpec, Color.White), pl = Slot(s.PlateSpec, Color.Black);
        float W = p.W, sc = p.Sc;
        Func<ColorSlot, float, Color> at = delegate (ColorSlot c, float x) { return c.Sample(Math.Max(0, Math.Min(1, x / W)), clock); };
        using (Graphics g = CrispText.Begin(bmp)) {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            var plate = new RectangleF(0.5f, 0.5f, p.W - 1, p.H - 1);
            using (GraphicsPath path = Th.Round(plate, Math.Max(2, s.Radius * sc))) {
                if (s.PlateStyle == "solid") {
                    Color pc = at(pl, W / 2f);
                    using (var b = new SolidBrush(Color.FromArgb((int)Math.Round(255 * Math.Max(10, Math.Min(100, s.PlateAlpha)) / 100.0), pc))) g.FillPath(b, path);
                    if (s.Rim) using (var pen = new Pen(Color.FromArgb(26, 255, 255, 255), 1f)) g.DrawPath(pen, path);
                } else if (s.PlateStyle == "outline") {
                    using (var pen = new Pen(Color.FromArgb(170, at(st, W / 2f)), Math.Max(1.2f, 1.6f * sc))) g.DrawPath(pen, path);
                }
            }
            Color sc0 = at(st, p.IconR.X + p.IconR.Width / 2f);
            RectangleF ir = p.IconR;
            if (p.Icon != "none") DrawIcon(g, p, s, sc0, muted, idle);
            if (p.Meter == "ring" && p.Icon != "none" && !muted && !idle) {
                float th = Math.Max(2f, 3f * sc); var rr = new RectangleF(ir.X + th / 2f, ir.Y + th / 2f, ir.Width - th, ir.Height - th);
                using (var pen = new Pen(Color.FromArgb(40, 255, 255, 255), th)) g.DrawEllipse(pen, rr);
                if (v.Level > 0.01f) using (var pen = new Pen(at(live, ir.X + ir.Width / 2f), th)) { pen.StartCap = LineCap.Round; pen.EndCap = LineCap.Round; g.DrawArc(pen, rr, -90, Math.Max(4f, 360f * v.Level)); }
            } else if (p.Meter == "ring" && p.Icon != "none") {
                float th = Math.Max(2f, 3f * sc); var rr = new RectangleF(ir.X + th / 2f, ir.Y + th / 2f, ir.Width - th, ir.Height - th);
                using (var pen = new Pen(Color.FromArgb(40, 255, 255, 255), th)) g.DrawEllipse(pen, rr);
            }
            if (p.Text.Length > 0) {
                Font f = CrispText.Get(1, 13 * sc);
                Color tc = (idle || muted || s.Label == "state") ? at(muted ? st : tx, p.LabelR.X) : at(tx, p.LabelR.X);
                if (s.Label == "device") tc = at(tx, p.LabelR.X);
                using (var br = new SolidBrush(tc)) CrispText.Draw(g, p.Text, f, br, p.LabelR.X, p.LabelR.Y + p.LabelR.Height * 0.82f, false, 0.6f * sc);
            }
            if (p.Meter == "bar") DrawBar(g, p, s, v, live, muted || idle, clock, W);
            else if (p.Meter == "wave") DrawWave(g, p, s, v, live, muted || idle, clock, W);
            if (s.Discord && v.DiscordOn && p.Icon != "none") {
                float r = Math.Max(4f, 5.5f * sc);
                var c = new PointF(ir.Right - r * 0.4f, ir.Bottom - r * 0.4f);
                using (var b = new SolidBrush(Color.FromArgb(255, at(pl, W / 2f)))) g.FillEllipse(b, c.X - r - 1.5f * sc, c.Y - r - 1.5f * sc, 2 * r + 3 * sc, 2 * r + 3 * sc);
                using (var b = new SolidBrush(v.DiscordMuted ? at(Slot(s.MutedSpec, Color.IndianRed), c.X) : Color.FromArgb(88, 101, 242))) g.FillEllipse(b, c.X - r, c.Y - r, 2 * r, 2 * r);
            }
        }
        return bmp;
    }
    static void DrawBar(Graphics g, MicPlan p, MicStyle s, MicView v, ColorSlot live, bool off, double clock, float W) {
        RectangleF r = p.MeterR; int n = 10; float gap = Math.Max(1.5f, 2f * p.Sc), sw = (r.Width - gap * (n - 1)) / n;
        int lit = off ? 0 : (int)Math.Round(v.Level * n);
        for (int i = 0; i < n; i++) {
            Color c = Color.FromArgb(46, 255, 255, 255);
            if (i < lit) { c = live.Sample(Math.Max(0, Math.Min(1, (r.X + i * (sw + gap)) / W)), clock); if (s.Hot && i >= 8 && !live.Animated) c = i == 8 ? Color.FromArgb(255, 200, 60) : Color.FromArgb(240, 88, 88); }
            using (var b = new SolidBrush(c)) using (var gp = Th.Round(new RectangleF(r.X + i * (sw + gap), r.Y, sw, r.Height), Math.Min(sw, r.Height) / 2.6f)) g.FillPath(b, gp);
        }
    }
    static void DrawWave(Graphics g, MicPlan p, MicStyle s, MicView v, ColorSlot live, bool off, double clock, float W) {
        RectangleF r = p.MeterR; float bw = 4 * p.Sc, gap = 3 * p.Sc; float[] k = { 0.55f, 0.8f, 1f, 0.8f, 0.55f };
        for (int i = 0; i < 5; i++) {
            float x = r.X + i * (bw + gap), h = off ? bw : Math.Max(bw, r.Height * Math.Min(1f, v.Level * k[i] * (0.85f + 0.15f * (float)Math.Sin(clock * 9 + i * 1.7))));
            Color c = off ? Color.FromArgb(70, 255, 255, 255) : live.Sample(Math.Max(0, Math.Min(1, x / W)), clock);
            using (var b = new SolidBrush(c)) using (var gp = Th.Round(new RectangleF(x, r.Y + (r.Height - h) / 2f, bw, h), bw / 2f)) g.FillPath(b, gp);
        }
    }
    static void DrawIcon(Graphics g, MicPlan p, MicStyle s, Color col, bool muted, bool idle) {
        RectangleF ir = p.IconR; float sc = p.Sc;
        if (p.Icon == "dot") {
            float d = ir.Width * 0.62f; var dr = new RectangleF(ir.X + (ir.Width - d) / 2f, ir.Y + (ir.Height - d) / 2f, d, d);
            if (muted) using (var pen = new Pen(col, Math.Max(2f, 2.6f * sc))) g.DrawEllipse(pen, dr.X + 1, dr.Y + 1, dr.Width - 2, dr.Height - 2);
            else using (var b = new SolidBrush(col)) g.FillEllipse(b, dr);
            return;
        }
        Color glyph = col;
        if (p.Icon == "tile") {
            using (var gp = Th.Round(ir, ir.Width * 0.28f)) using (var b = new SolidBrush(Color.FromArgb(muted ? 54 : 40, col))) g.FillPath(b, gp);
        } else if (p.Icon == "circle") {
            using (var b = new SolidBrush(col)) g.FillEllipse(b, ir);
            glyph = Color.FromArgb(255, 14, 14, 18);
        }
        int px = (int)Math.Ceiling(ir.Width * 0.62f); if (px < 8) px = 8;
        using (Bitmap layer = Glyph(px, glyph, muted, Math.Max(1.4f, px / 24f * 1.9f)))
            g.DrawImage(layer, ir.X + (ir.Width - px) / 2f, ir.Y + (ir.Height - px) / 2f, px, px);
    }
    // Microphone glyph on a 24 grid; muted = a slash with a clear gap around it.
    static Bitmap Glyph(int px, Color c, bool muted, float stroke) {
        var b = new Bitmap(px, px, PixelFormat.Format32bppPArgb);
        using (Graphics g = Graphics.FromImage(b)) {
            g.Clear(Color.Transparent); g.SmoothingMode = SmoothingMode.AntiAlias; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            g.ScaleTransform(px / 24f, px / 24f); float w = stroke * 24f / px;
            using (var pen = new Pen(c, w)) {
                pen.StartCap = pen.EndCap = LineCap.Round; pen.LineJoin = LineJoin.Round;
                using (var cap = Th.Round(new RectangleF(8.5f, 2.6f, 7f, 12.4f), 3.5f)) {
                    using (var f = new SolidBrush(Color.FromArgb(muted ? 40 : 90, c))) g.FillPath(f, cap);
                    g.DrawPath(pen, cap);
                }
                g.DrawArc(pen, 5.3f, 6.3f, 13.4f, 12.6f, 0, 180);
                g.DrawLine(pen, 12, 18.9f, 12, 21.4f); g.DrawLine(pen, 8.6f, 21.4f, 15.4f, 21.4f);
                if (muted) {
                    g.CompositingMode = CompositingMode.SourceCopy;
                    using (var cut = new Pen(Color.Transparent, w + 3.4f)) { cut.StartCap = cut.EndCap = LineCap.Round; g.DrawLine(cut, 4.4f, 3.6f, 19.6f, 20.4f); }
                    g.CompositingMode = CompositingMode.SourceOver;
                    g.DrawLine(pen, 4.4f, 3.6f, 19.6f, 20.4f);
                }
            }
        }
        return b;
    }
}

// ---------------- The window ----------------
public class MicWindow : OverlayForm {
    public MicStyle Style = new MicStyle();
    public int PermX = 20, PermY = 20, Renders;
    public event EventHandler PositionCommitted;
    MicMonitor mon; DiscordRpc disc; Action monHandler, discHandler;
    MicPlan plan; int phase;   // 0 hidden, 1 entering, 2 shown, 3 exiting
    DateTime phaseAt = DateTime.UtcNow, shownAt = DateTime.UtcNow, changeUntil = DateTime.MinValue, demoUntil = DateTime.MinValue, talkUntil = DateTime.MinValue, lastTick = DateTime.UtcNow;
    System.Windows.Forms.Timer tm = new System.Windows.Forms.Timer();
    bool edit, drag, lastMuted, haveLast, demoMuted; Point pos, grab; float disp, dimK = 1f;
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams {
        get { var p = base.CreateParams; p.ExStyle |= 0x80000 | 0x80 | 0x8 | 0x08000000; if (!edit) p.ExStyle |= 0x20; return p; }
    }
    public MicWindow() {
        FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual; TopMost = true; Size = new Size(10, 10);
        tm.Interval = 33; tm.Tick += delegate { Tick(); };
    }
    protected override void WndProc(ref Message m) { if (m.Msg == 0x21) { m.Result = (IntPtr)3; return; } base.WndProc(ref m); }
    static class Native {
        [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int i);
        [DllImport("user32.dll")] public static extern int SetWindowLong(IntPtr h, int i, int v);
    }
    public bool TimerRunning { get { return tm.Enabled; } }
    public int Phase { get { return phase; } }
    public bool IsShown { get { return phase == 1 || phase == 2; } }
    public Point Spot { get { return pos; } }
    public Size CardSize { get { return plan == null ? Size.Empty : new Size(plan.W, plan.H); } }
    public bool EditMode {
        get { return edit; }
        set {
            if (edit == value) return;
            if (OverlayThread.Hop(delegate { EditMode = value; })) return;
            edit = value;
            if (IsHandleCreated) { int ex = Native.GetWindowLong(Handle, -20); ex = value ? (ex & ~0x20) : (ex | 0x20); Native.SetWindowLong(Handle, -20, ex); }
            Cursor = value ? Cursors.SizeAll : Cursors.Default;
            if (!value) drag = false;
            Refresh2();
        }
    }
    // Connects the window to the monitor (and Discord): their changes redraw it. Safe to call again.
    public void Attach(MicMonitor m, DiscordRpc d) {
        if (OverlayThread.Hop(delegate { Attach(m, d); })) return;
        if (mon != null && monHandler != null) mon.Changed -= monHandler;
        if (disc != null && discHandler != null) disc.Changed -= discHandler;
        mon = m; disc = d;
        monHandler = delegate { try { OverlayThread.Post(delegate { if (!IsDisposed) Refresh2(); }); } catch (Exception) { } };
        discHandler = monHandler;
        if (mon != null) mon.Changed += monHandler;
        if (disc != null) disc.Changed += discHandler;
        Refresh2();
    }
    public void Apply(MicStyle s) {
        if (OverlayThread.Hop(delegate { Apply(s); })) return;
        Style = s ?? Style; Refresh2();
    }
    // Shows the demo state (muted or live, moving level) for 'seconds' whatever the rules say.
    public void Demo(double seconds, bool muted) {
        if (OverlayThread.Hop(delegate { Demo(seconds, muted); })) return;
        demoMuted = muted; demoUntil = DateTime.UtcNow.AddSeconds(seconds); Refresh2();
    }
    public void EndDemo() { if (OverlayThread.Hop(delegate { EndDemo(); })) return; demoUntil = DateTime.MinValue; Refresh2(); }
    bool Demoing { get { return DateTime.UtcNow < demoUntil || edit; } }
    public MicView View() {
        var v = new MicView();
        if (Demoing) { v = MicView.Demo(demoMuted && !edit, (DateTime.UtcNow - shownAt).TotalSeconds); v.DiscordOn = Style.Discord; v.DiscordMuted = false; return v; }
        if (mon != null) { v.Available = mon.Available; v.Muted = mon.Muted; v.Device = mon.Name; }
        else v.Available = false;
        if (disc != null && Style.Discord) { v.DiscordOn = disc.Connected; v.DiscordMuted = disc.Muted; }
        v.Level = (v.Muted || !v.Available) ? 0f : disp;
        return v;
    }
    bool Want() {
        if (Demoing) return true;
        MicView v = View();
        if (!v.Available && !v.DiscordOn) return false;
        if (!Style.GameOk) return false;
        bool m = v.EffMuted(Style);
        if (Style.Mode == "muted") return m;
        if (Style.Mode == "change") return (m && Style.HoldMuted) || DateTime.UtcNow < changeUntil;
        return true;
    }
    void Refresh2() {
        if (IsDisposed) return;
        MicView v = View(); bool m = v.EffMuted(Style) && (v.Available || v.DiscordOn);
        if (haveLast && m != lastMuted && !Demoing) changeUntil = DateTime.UtcNow.AddSeconds(Math.Max(1, Style.Seconds));
        lastMuted = m; haveLast = true;
        SetShown(Want());
        if (Visible) { Replan(); if (!drag) Place(); Render(); }
        SyncTimer();
    }
    void Replan() { plan = MicRenderer.Plan(Style, View()); }
    public void Place() {
        if (OverlayThread.Hop(delegate { Place(); })) return;
        if (plan == null) Replan();
        Rectangle a = ScreenFit.Primary; Size b = new Size(plan.W, plan.H); int ox = Style.OffX, oy = Style.OffY; Point p;
        switch (Style.Anchor) {
            case "tl": p = new Point(a.X + ox, a.Y + oy); break;
            case "tr": p = new Point(a.Right - b.Width - ox, a.Y + oy); break;
            case "bl": p = new Point(a.X + ox, a.Bottom - b.Height - oy); break;
            case "br": p = new Point(a.Right - b.Width - ox, a.Bottom - b.Height - oy); break;
            case "tc": p = new Point(a.X + (a.Width - b.Width) / 2, a.Y + oy); break;
            case "bc": p = new Point(a.X + (a.Width - b.Width) / 2, a.Bottom - b.Height - oy); break;
            default: p = ScreenFit.At(a, b, PermX, PermY); break;   // free
        }
        pos = ScreenFit.Clamp(p, b, a);
    }
    void SetShown(bool want) {
        if (want) {
            if (phase == 1 || phase == 2) return;
            if (!Visible) { Replan(); Place(); }
            phaseAt = DateTime.UtcNow; if (phase == 0) shownAt = DateTime.UtcNow;
            phase = (Style.FadeMs <= 0 || edit) ? 2 : 1;
            if (!Visible) Show();
            Render();
        } else {
            if (phase == 0 || phase == 3) return;
            if (Style.FadeMs <= 0 || edit || !Visible) { phase = 0; if (Visible) Hide(); return; }
            phase = 3; phaseAt = DateTime.UtcNow; Render();
        }
    }
    bool NeedFast() { return Visible && !IsDisposed && (Style.Meter != "none" || Style.LiveOpacity < Style.Opacity); }
    bool NeedTimer() {
        if (IsDisposed || !Visible) return false;
        if (phase == 1 || phase == 3 || Demoing) return true;
        if (NeedFast() && View().Available && !View().EffMuted(Style)) return true;
        if (Style.Animated() && !Th.LowFx) return true;
        if (Style.Mode == "change" && DateTime.UtcNow < changeUntil) return true;
        if (Math.Abs(dimK - TargetDim()) > 0.01f) return true;
        return false;
    }
    float TargetDim() {
        if (Style.LiveOpacity >= Style.Opacity) return 1f;
        MicView v = View(); bool talk = DateTime.UtcNow < talkUntil;
        return (v.EffMuted(Style) || talk || Demoing) ? 1f : Math.Max(0.1f, (float)Style.LiveOpacity / Math.Max(1, Style.Opacity));
    }
    void SyncTimer() {
        if (mon != null) mon.SetFast(NeedFast() && !(View().EffMuted(Style)));
        int iv = Th.LowFx ? 66 : 33; if (tm.Interval != iv) tm.Interval = iv;
        bool want = NeedTimer();
        if (want && !tm.Enabled) { lastTick = DateTime.UtcNow; tm.Start(); } else if (!want && tm.Enabled) tm.Stop();
    }
    void Tick() {
        if (IsDisposed) { tm.Stop(); return; }
        DateTime now = DateTime.UtcNow; double dt = Math.Min(0.2, Math.Max(0.001, (now - lastTick).TotalSeconds)); lastTick = now;
        if (mon != null && !Demoing) {
            float nl = MicRenderer.ToDisplay(mon.Peak);
            if (nl > disp) disp = nl; else disp = Math.Max(nl, disp - (float)dt * 2.5f);
            if (nl > 0.15f) talkUntil = now.AddMilliseconds(700);
        }
        float td = TargetDim(); dimK += (td - dimK) * (float)Math.Min(1, dt * 4); if (Math.Abs(dimK - td) < 0.01f) dimK = td;
        double e = (now - phaseAt).TotalMilliseconds, d = Math.Max(60, Style.FadeMs);
        if (phase == 1 && e >= d) phase = 2; else if (phase == 3 && e >= d) { phase = 0; Hide(); SyncTimer(); return; }
        bool w = Want(); if (w != IsShown) SetShown(w);
        Render(); SyncTimer();
    }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); SyncTimer(); if (Visible) Render(); }
    static double Ease(double p) { p = Math.Max(0, Math.Min(1, p)); return 1 - (1 - p) * (1 - p) * (1 - p); }
    public void Render() {
        if (OverlayThread.Hop(delegate { Render(); })) return;
        if (!IsHandleCreated || IsDisposed || !Visible) return;
        MicView v = View(); plan = MicRenderer.Plan(Style, v);
        Renders++; OverlayThread.Frame();
        double clk = Style.Animated() && Th.LowFx ? 0 : ColorMode.Clock;
        using (Bitmap fr = MicRenderer.Paint(plan, Style, v, clk)) {
            double e = 1, d = Math.Max(60, Style.FadeMs), el = (DateTime.UtcNow - phaseAt).TotalMilliseconds;
            if (!edit && phase == 1) e = Ease(el / d); else if (!edit && phase == 3) e = 1 - Ease(el / d);
            double op = Math.Max(20, Math.Min(100, Style.Opacity)) / 100.0 * (edit ? 1.0 : dimK);
            int al = (int)Math.Round(255.0 * op * e);
            LayeredWin.Push(Handle, fr, pos, edit ? 255 : al);
        }
    }
    protected override void OnMouseDown(MouseEventArgs e) {
        if (edit && e.Button == MouseButtons.Left) { drag = true; grab = new Point(Cursor.Position.X - pos.X, Cursor.Position.Y - pos.Y); Capture = true; }
        base.OnMouseDown(e);
    }
    protected override void OnMouseMove(MouseEventArgs e) {
        if (drag && plan != null) { pos = ScreenFit.Clamp(new Point(Cursor.Position.X - grab.X, Cursor.Position.Y - grab.Y), new Size(plan.W, plan.H), ScreenFit.Primary); Render(); }
        base.OnMouseMove(e);
    }
    protected override void OnMouseUp(MouseEventArgs e) {
        if (drag && plan != null) {
            drag = false; Capture = false;
            ScreenFit.ToPerm(ScreenFit.Primary, new Size(plan.W, plan.H), pos, out PermX, out PermY);
            OverlayThread.Raise(PositionCommitted, this);
        }
        base.OnMouseUp(e);
    }
    protected override void Dispose(bool disposing) {
        if (disposing && OverlayThread.Hop(delegate { Dispose(true); })) return;
        if (disposing) {
            tm.Stop(); tm.Dispose();
            if (mon != null && monHandler != null) mon.Changed -= monHandler;
            if (disc != null && discHandler != null) disc.Changed -= discHandler;
        }
        base.Dispose(disposing);
    }
}

// The page preview: the overlay at its real size over a game-like picture, demo level, muted / live on demand.
public class MicPreview : Control {
    public MicStyle Style = new MicStyle(); public bool DemoMuted;
    System.Windows.Forms.Timer tm = new System.Windows.Forms.Timer(); DateTime t0 = DateTime.UtcNow;
    public MicPreview() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        tm.Interval = 33; tm.Tick += delegate { if (!Visible || !IsHandleCreated) { tm.Stop(); return; } Invalidate(); };
    }
    public void Set(MicStyle s, bool muted) { Style = s ?? Style; DemoMuted = muted; Sync(); Invalidate(); }
    void Sync() {
        bool want = IsHandleCreated && Visible && !IsDisposed && (Style.Meter != "none" || Style.Animated()) && !DemoMuted;
        if (want && !tm.Enabled) tm.Start(); else if (!want && tm.Enabled) tm.Stop();
    }
    public bool TimerRunning { get { return tm.Enabled; } }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); Sync(); }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); Sync(); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g);
        var r = new Rectangle(0, 0, Width, Height);
        using (var path = Th.Round(new RectangleF(0, 0, Width - 1, Height - 1), 10))
        using (var lg = new LinearGradientBrush(r, Color.FromArgb(32, 44, 64), Color.FromArgb(12, 14, 20), 60f)) {
            g.FillPath(lg, path);
            var old = g.Save(); g.SetClip(path);
            using (var br = new SolidBrush(Color.FromArgb(18, 255, 255, 255))) { g.FillEllipse(br, Width * 0.1f, Height * 0.15f, Height * 0.9f, Height * 0.9f); g.FillEllipse(br, Width * 0.62f, -Height * 0.3f, Height * 1.1f, Height * 1.1f); }
            g.Restore(old);
        }
        double t = (DateTime.UtcNow - t0).TotalSeconds;
        MicView v = MicView.Demo(DemoMuted, t); v.DiscordOn = Style.Discord;
        MicPlan p = MicRenderer.Plan(Style, v);
        using (Bitmap fr = MicRenderer.Paint(p, Style, v, ColorMode.Clock)) {
            float k = Math.Min(1f, Math.Min((Width - 24f) / fr.Width, (Height - 24f) / fr.Height));
            float w = fr.Width * k, h = fr.Height * k;
            using (var ia = new ImageAttributes()) {
                var cm = new ColorMatrix(); cm.Matrix33 = Math.Max(0.2f, Math.Min(1f, Style.Opacity / 100f)); ia.SetColorMatrix(cm);
                g.DrawImage(fr, new Rectangle((int)((Width - w) / 2f), (int)((Height - h) / 2f), (int)Math.Round(w), (int)Math.Round(h)), 0, 0, fr.Width, fr.Height, GraphicsUnit.Pixel, ia);
            }
        }
    }
    protected override void Dispose(bool disposing) { if (disposing) { tm.Stop(); tm.Dispose(); } base.Dispose(disposing); }
}
