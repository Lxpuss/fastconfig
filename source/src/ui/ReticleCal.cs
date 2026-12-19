// "Calibrate from Fortnite" (experimental): measures how Fortnite's own reticle follows the right stick and fits the
// stick-follow values to it. Ordinary GDI only: small copies of the CENTRE of the Fortnite window's client area
// (Graphics.CopyFromScreen = BitBlt from the screen), only while the wizard runs and only while Fortnite is the
// foreground window. No injection, no hooks, no memory reading. Frames stay in memory (grey bytes) and are dropped
// after the analysis; nothing is written to disk.
//   ReticleCal    = the pure maths (template, search, fits): tested with synthetic frames.
//   ReticleWizard = the guided steps (rest, then hold fully LEFT / RIGHT / UP / DOWN for 5 s each with a visible countdown,
//                   then 5 s of slow circling from the centre to the edge), the pad and the captures.
// Fortnite's reticle is white with a black outline: the template keeps those two kinds of pixels (white core, black edge)
// when both are there, so grey world noise cannot pull the match away.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public static class ReticleCal {
    // Grey bytes (0..255 luminance) of a 32-bit bitmap.
    public static byte[] Gray(Bitmap b) {
        int w = b.Width, h = b.Height; var g = new byte[w * h];
        var data = b.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        try {
            var row = new int[w];
            for (int y = 0; y < h; y++) {
                Marshal.Copy(new IntPtr(data.Scan0.ToInt64() + (long)y * data.Stride), row, 0, w);
                for (int x = 0; x < w; x++) { int p = row[x]; g[y * w + x] = (byte)((((p >> 16) & 255) * 77 + ((p >> 8) & 255) * 150 + (p & 255) * 29) >> 8); }
            }
        } finally { b.UnlockBits(data); }
        return g;
    }

    // The reticle as seen at rest: a square patch around the frame centre, and a mask of the pixels that make it
    // (high contrast against the patch's median AND steady over the rest frames: HUD pixels, not the moving world).
    public class Template { public int Size, Count; public byte[] Px; public bool[] Mask; public string Style = ""; }
    public static Template MakeTemplate(IList<byte[]> frames, int w, int h, int size, int contrast) {
        if (frames == null || frames.Count == 0 || size < 5) return null;
        size |= 1; int half = size / 2, cx = w / 2, cy = h / 2;
        if (cx - half < 0 || cy - half < 0 || cx + half >= w || cy + half >= h) return null;
        var t = new Template(); t.Size = size; t.Px = new byte[size * size]; t.Mask = new bool[size * size];
        var steady = new bool[size * size]; var vals = new byte[frames.Count];
        for (int j = 0; j < size; j++) for (int i = 0; i < size; i++) {
            int k = (cy - half + j) * w + (cx - half + i); byte mn = 255, mx = 0;
            for (int f = 0; f < frames.Count; f++) { byte v = frames[f][k]; vals[f] = v; if (v < mn) mn = v; if (v > mx) mx = v; }
            Array.Sort(vals); t.Px[j * size + i] = vals[vals.Length / 2];
            steady[j * size + i] = (mx - mn) <= Math.Max(8, contrast / 2);
        }
        var sorted = (byte[])t.Px.Clone(); Array.Sort(sorted); int med = sorted[sorted.Length / 2];
        int whites = 0, blacks = 0;
        for (int k = 0; k < t.Px.Length; k++) if (steady[k] && Math.Abs(t.Px[k] - med) >= contrast) { t.Mask[k] = true; t.Count++; if (t.Px[k] >= 190) whites++; else if (t.Px[k] <= 60) blacks++; }
        if (whites >= 4 && blacks >= 4) {   // white with a black outline: keep only the white and the black pixels (not the blends)
            int n = 0; var m2 = new bool[t.Mask.Length];
            for (int k = 0; k < t.Mask.Length; k++) if (t.Mask[k] && (t.Px[k] >= 190 || t.Px[k] <= 60)) { m2[k] = true; n++; }
            if (n >= 6) { t.Mask = m2; t.Count = n; t.Style = "white with a black outline"; } // i18n: keys#reticle
        } else if (whites >= 4) t.Style = "white"; // i18n: keys#reticle
        return t.Count >= 6 ? t : null;
    }

    // Where the template is in a frame (offset of the reticle from the frame centre, px, sub-pixel), searching +-radius.
    // Masked mean absolute difference; quality = how much better the best spot is than a typical spot (0..1).
    public static bool Find(Template t, byte[] f, int w, int h, int radius, int contrast, out float dx, out float dy, out float quality) {
        dx = dy = 0; quality = 0;
        if (t == null || f == null || f.Length < w * h) return false;
        int half = t.Size / 2, cx = w / 2, cy = h / 2;
        radius = Math.Max(1, Math.Min(radius, Math.Min(cx - half - 1, cy - half - 1)));
        if (radius < 1) return false;
        int n = 2 * radius + 1; var sad = new float[n * n];
        var idx = new List<int>(); for (int k = 0; k < t.Mask.Length; k++) if (t.Mask[k]) idx.Add(k);
        float best = float.MaxValue; int bx = 0, by = 0;
        for (int oy = -radius; oy <= radius; oy++) for (int ox = -radius; ox <= radius; ox++) {
            int s = 0, x0 = cx - half + ox, y0 = cy - half + oy;
            for (int q = 0; q < idx.Count; q++) { int k = idx[q], i = k % t.Size, j = k / t.Size; s += Math.Abs(f[(y0 + j) * w + x0 + i] - t.Px[k]); }
            float v = s / (float)idx.Count; sad[(oy + radius) * n + ox + radius] = v;
            if (v < best) { best = v; bx = ox; by = oy; }
        }
        var all = (float[])sad.Clone(); Array.Sort(all); float typ = all[all.Length / 2];
        quality = typ <= 0.001f ? 0 : Math.Max(0, (typ - best) / typ);
        if (best > contrast * 0.6f || quality < 0.35f) return false;
        dx = bx + Sub(sad, n, bx + radius, by + radius, true); dy = by + Sub(sad, n, bx + radius, by + radius, false);
        return true;
    }
    // Parabola through the best value and its two neighbours: sub-pixel shift in -0.5..0.5.
    static float Sub(float[] s, int n, int x, int y, bool horiz) {
        int a = horiz ? x - 1 : y - 1, b = horiz ? x + 1 : y + 1;
        if (a < 0 || b >= n) return 0;
        float l = horiz ? s[y * n + a] : s[a * n + x], c = s[y * n + x], r = horiz ? s[y * n + b] : s[b * n + x];
        float d = l - 2 * c + r; if (d <= 1e-4f) return 0;
        return Math.Max(-0.5f, Math.Min(0.5f, 0.5f * (l - r) / d));
    }

    public static float Median(IList<float> v) {
        if (v == null || v.Count == 0) return 0; var a = new List<float>(v); a.Sort();
        return a.Count % 2 == 1 ? a[a.Count / 2] : (a[a.Count / 2 - 1] + a[a.Count / 2]) / 2f;
    }

    // From a slow sweep (stick magnitude, reticle offset in px) and the max offset: the tweak zone (where the offset
    // reaches the max), the ignored drift (where it starts) and the curve exponent (offset = max * t^exp).
    // Model: offset = maxPx * clamp((m - inner) / (zone - inner), 0, 1) ^ exp. Joint least-squares fit on a 1 % grid of
    // zone and inner (exp by log-log regression for each pair), so neither threshold biases the others.
    public static void FitCurve(IList<float> mags, IList<float> offs, float maxPx, out int zonePct, out int innerPct, out double exp) {
        zonePct = -1; innerPct = -1; exp = 1.0;
        if (mags == null || offs == null || mags.Count < 6 || offs.Count < mags.Count || maxPx < 1) return;
        bool any = false; for (int i = 0; i < mags.Count; i++) if (offs[i] >= 0.9f * maxPx) { any = true; break; }
        if (!any) return;   // the edge was never reached: the zone cannot be told
        double bestErr = double.MaxValue;
        for (int z = 5; z <= 100; z++) {
            double zone = z / 100.0;
            for (int n = 0; n <= z - 3; n++) {
                double inner = n / 100.0, span = zone - inner;
                double sxy = 0, sxx = 0; int m = 0;
                for (int i = 0; i < mags.Count; i++) {
                    double t = (mags[i] - inner) / span, r = offs[i] / maxPx;
                    if (t < 0.08 || t > 0.92 || r < 0.02 || r > 0.98) continue;
                    double x = Math.Log(t); sxy += x * Math.Log(r); sxx += x * x; m++;
                }
                double e = (m >= 3 && sxx > 1e-6) ? Math.Max(0.3, Math.Min(4.0, sxy / sxx)) : 1.0;
                double err = 0;
                for (int i = 0; i < mags.Count; i++) {
                    double t = Math.Max(0, Math.Min(1, (mags[i] - inner) / span));
                    double d = offs[i] / maxPx - Math.Pow(t, e); err += d * d;
                }
                if (err < bestErr - 1e-9) { bestErr = err; zonePct = z; innerPct = n; exp = e; }
            }
        }
    }

    // Time constant (ms) of the reticle coming back after the stick is let go: offset(t) = o0 * exp(-t / tau).
    // Samples: time since release (ms) and offset (px). Returns -1 when there is not enough to tell.
    // Ordinary regression of log(offset) on t (with an intercept: the first sample may come a frame after the release).
    public static float FitTau(IList<float> tMs, IList<float> off) {
        if (tMs == null || off == null || tMs.Count < 3 || off.Count < tMs.Count) return -1;
        float o0 = 0; for (int i = 0; i < off.Count; i++) o0 = Math.Max(o0, off[i]);
        if (o0 < 1) return -1;
        double floor = Math.Max(0.5, 0.1 * o0), st = 0, sl = 0, stt = 0, stl = 0; int m = 0;
        for (int i = 0; i < tMs.Count; i++) {
            if (tMs[i] < 0 || off[i] <= floor) continue;
            double t = tMs[i], l = Math.Log(off[i]); st += t; sl += l; stt += t * t; stl += t * l; m++;
        }
        if (m < 2) return 0;   // gone in less than one frame: no smoothing
        double den = m * stt - st * st; if (den <= 1e-6) return 0;
        double slope = (m * stl - st * sl) / den;
        if (slope >= 0) return -1;
        return (float)Math.Max(0, Math.Min(400, -1.0 / slope));
    }
    // CrossFollow.Ease: tau = smoothing x 0.75 ms.
    public static int SmoothFromTau(float tauMs) { return tauMs < 0 ? -1 : Math.Max(0, Math.Min(100, (int)Math.Round(tauMs / 0.75f))); }
}

// The result of a calibration (before Accept / Discard).
public class ReticleResult {
    public bool Ok; public string Message = "";
    public float MaxPx; public int MaxPct, Zone = -1, Inner = -1, Exp100, Smooth = -1, AreaW, AreaH;
    public float Symmetry;   // smallest / largest of the four full-stick offsets (1 = round)
    public string Style = "";   // what the reticle looked like ("white with a black outline")
    public int Frames, Lost;
}

public class ReticleWizard : IDisposable {
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr ctx);

    // The order the player is guided through: LEFT, RIGHT, UP, DOWN (5 s each), then circle slowly outward (5 s).
    public enum Step { Rest, Left, Right, Up, Down, Rotate, Done, Failed }
    public const int HoldMs = 5000, RotateMs = 5000;
    public static readonly string[] StepText = {
        "Let go of the right stick", // i18n: keys
        "Hold the right stick fully LEFT for 5 s", // i18n: keys
        "Hold the right stick fully RIGHT for 5 s", // i18n: keys
        "Hold the right stick fully UP for 5 s", // i18n: keys
        "Hold the right stick fully DOWN for 5 s", // i18n: keys
        "Rotate the stick slowly: from the centre out to the edge, 5 s", // i18n: keys
        "Done", "Stopped" }; // i18n: keys
    public static readonly string[] HoldingText = {
        "Keep the stick centred", "Keep holding LEFT", "Keep holding RIGHT", "Keep holding UP", "Keep holding DOWN", "Keep circling, slowly, outward", "Done", "Stopped" }; // i18n: keys
    public static readonly int[] DirIcon = { 0, 1, 2, 3, 4, 5, 0, 0 };   // arrow shown with the banner (CrossOverlay.BannerDir)
    public int CountSec = -1; public float CountFrac = 1f;               // visible countdown of the step now (-1 = none)
    public CrossOverlay Overlay; public string[] GameProcs = new string[0];
    public Step Now = Step.Rest; public string Banner = ""; public ReticleResult Result;
    public event EventHandler Changed, Finished;
    // Tests: feed frames and the stick instead of capturing / reading.
    public bool ManualInput; public Func<byte[]> FakeFrame; public float InX, InY; public bool InFront = true; public int FrameW, FrameH;

    Timer tm = new Timer(); Bitmap shot; int stepStart, holdSince; bool holding;
    readonly List<byte[]> rest = new List<byte[]>();
    ReticleCal.Template tpl; int radius, contrast = 40;
    readonly List<float> hx = new List<float>(), hy = new List<float>();
    readonly float[] full = new float[4];   // full-stick offset per direction, in the order of the steps (left, right, up, down)
    readonly List<float> sweepM = new List<float>(), sweepO = new List<float>(), relT = new List<float>(), relO = new List<float>();
    int releaseAt; bool released; int frames, lost;
    public int Clock = -1; int NowMs { get { return Clock >= 0 ? Clock : Environment.TickCount; } }

    public ReticleWizard(CrossOverlay o) { Overlay = o; tm.Interval = 16; tm.Tick += delegate { try { Tick(); } catch (Exception ex) { Fail(global::L.F("Calibration error: {0}", ex.Message)); } }; }
    public bool Running { get { return tm.Enabled; } }
    public void Start() { Reset(); Set(Step.Rest); if (!ManualInput) tm.Start(); }
    public void Stop() { tm.Stop(); Drop(); if (Overlay != null && !Overlay.IsDisposed) { Overlay.Banner = null; Overlay.BannerCount = -1; Overlay.BannerDir = 0; } }
    public void Cancel() { if (Now != Step.Done && Now != Step.Failed) Fail(global::L.T("Calibration stopped.")); }
    void Reset() { rest.Clear(); tpl = null; hx.Clear(); hy.Clear(); sweepM.Clear(); sweepO.Clear(); relT.Clear(); relO.Clear(); frames = lost = 0; released = false; done5 = false; style = ""; CountSec = -1; CountFrac = 1f; Result = null; }
    void Drop() { rest.Clear(); tpl = null; if (shot != null) { shot.Dispose(); shot = null; } }   // frames are never kept
    void Set(Step s) {
        Now = s; stepStart = NowMs; holding = false; hx.Clear(); hy.Clear(); CountSec = -1; CountFrac = 1f; rotStart = 0;
        Banner = (int)s < StepText.Length ? global::L.T(StepText[(int)s]) : "";
        Show(Banner);
        if (Changed != null) Changed(this, EventArgs.Empty);
    }
    int rotStart, lastRender;
    void Show(string text) { Show(text, CountSec); }
    void Show(string text, int count) {
        if (Overlay != null && !Overlay.IsDisposed) {
            Overlay.Banner = text; Overlay.BannerCount = count; Overlay.BannerFrac = CountFrac; Overlay.BannerDir = DirIcon[(int)Now];
            if (Overlay.Visible) Overlay.Render();
        }
    }
    // The countdown of a hold / rotate step: remaining ms -> number + ring, shown at most every 60 ms (and when the second changes).
    void Countdown(int remainMs, int totalMs, string text) {
        int sec = Math.Max(0, (remainMs + 999) / 1000); CountFrac = Math.Max(0f, Math.Min(1f, remainMs / (float)totalMs));
        int now = NowMs; bool changed = sec != CountSec; CountSec = sec;
        text = global::L.T(text); Banner = text;
        if (changed || unchecked(now - lastRender) >= 60) { lastRender = now; Show(text, sec); }
        if (changed && Changed != null) Changed(this, EventArgs.Empty);
    }
    void Fail(string msg) {
        Result = new ReticleResult(); Result.Ok = false; Result.Message = msg; Result.Frames = frames; Result.Lost = lost;
        Now = Step.Failed; Stop(); if (Finished != null) Finished(this, EventArgs.Empty);
    }

    bool FortniteInFront() {
        if (ManualInput) return InFront;
        try {
            uint pid; GetWindowThreadProcessId(GetForegroundWindow(), out pid); if (pid == 0) return false;
            using (var p = Process.GetProcessById((int)pid)) foreach (var n in GameProcs) if (string.Equals(p.ProcessName, n, StringComparison.OrdinalIgnoreCase)) return true;
        } catch (Exception) { }
        return false;
    }
    // One grey frame of the centre of the game's client area (physical px, per-monitor DPI context), or null.
    byte[] Grab(out int w, out int h) {
        w = h = 0;
        if (ManualInput) { w = FrameW; h = FrameH; return FakeFrame != null ? FakeFrame() : null; }
        if (Overlay == null || Overlay.IsDisposed || Overlay.Source != "game") return null;
        Rectangle a = Overlay.Target; if (a.Width < 64 || a.Height < 64) return null;
        int side = Math.Min(Math.Min(a.Width, a.Height) - 2, Math.Max(96, (int)(a.Height * 0.16))) | 1;
        if (shot == null || shot.Width != side) { if (shot != null) shot.Dispose(); shot = new Bitmap(side, side, PixelFormat.Format32bppArgb); }
        int x = a.X + a.Width / 2 - side / 2, y = a.Y + a.Height / 2 - side / 2;
        IntPtr old = IntPtr.Zero;
        try { old = SetThreadDpiAwarenessContext(new IntPtr(-4)); } catch (Exception) { }
        try { using (var g = Graphics.FromImage(shot)) g.CopyFromScreen(x, y, 0, 0, new Size(side, side), CopyPixelOperation.SourceCopy); }
        finally { if (old != IntPtr.Zero) try { SetThreadDpiAwarenessContext(old); } catch (Exception) { } }
        w = h = side; return ReticleCal.Gray(shot);
    }

    // One step of the wizard (16 ms timer; tests call it directly with ManualInput).
    public void Tick() {
        if (Now == Step.Done || Now == Step.Failed) { tm.Stop(); return; }
        int now = NowMs;
        if (unchecked(now - stepStart) > 40000) { Fail(global::L.T("A step took too long. Use Match on screen instead.")); return; }
        if (!FortniteInFront()) { Show(global::L.T("Switch to Fortnite to go on"), -1); return; }
        float sx, sy;
        if (ManualInput) { sx = InX; sy = InY; }
        else { float lx, ly, lt, rt; if (!PadScan.ReadAll(out lx, out ly, out sx, out sy, out lt, out rt)) { Show(global::L.T("Connect your controller"), -1); return; } }
        int w, h; byte[] f = Grab(out w, out h);
        if (f == null) { Fail(global::L.T("The Fortnite window could not be captured. Use Match on screen instead.")); return; }
        frames++;
        if (radius == 0) { radius = Math.Max(8, Math.Min(w, h) / 2 - 12); }
        float mag = (float)Math.Sqrt(sx * sx + sy * sy);
        float dx = 0, dy = 0, q; bool seen = false;
        if (tpl != null) seen = ReticleCal.Find(tpl, f, w, h, radius, contrast, out dx, out dy, out q);
        float off = (float)Math.Sqrt(dx * dx + dy * dy);

        // after a full-stick step: the way back to the centre (smoothing)
        if (released) {
            float t = unchecked(now - releaseAt);
            if (seen) { relT.Add(t); relO.Add(off); }
            if (t > 700) released = false;
        }
        switch (Now) {
            case Step.Rest:
                if (mag > 0.06f) { rest.Clear(); holding = false; break; }
                if (!holding) { holding = true; holdSince = now; }
                rest.Add(f);
                if (rest.Count >= 14 && unchecked(now - holdSince) >= 500) {
                    int ts = Math.Max(15, Math.Min(61, (int)(Math.Min(w, h) * 0.2)));
                    tpl = ReticleCal.MakeTemplate(rest, w, h, ts, contrast);
                    rest.Clear();
                    if (tpl == null) { Fail(global::L.T("Fortnite's reticle was not found at the centre (hidden, scoped or not capturable). Use Match on screen instead.")); return; }
                    style = tpl.Style;
                    radius = Math.Max(8, Math.Min(w, h) / 2 - tpl.Size / 2 - 2);
                    Set(Step.Left);
                }
                break;
            case Step.Left: case Step.Right: case Step.Up: case Step.Down: {
                bool dir = Now == Step.Right ? sx >= 0.9f : Now == Step.Left ? sx <= -0.9f : Now == Step.Up ? sy >= 0.9f : sy <= -0.9f;
                if (done5) { if (mag < 0.06f) { done5 = false; Next(now); } break; }   // let go: the way back is recorded, then the next step
                if (!dir) {
                    if (holding) { holding = false; hx.Clear(); hy.Clear(); CountSec = -1; CountFrac = 1f; Banner = global::L.T(StepText[(int)Now]); Show(Banner, -1); }   // let go early: start again
                    break;
                }
                if (!holding) { holding = true; holdSince = now; }
                int held = unchecked(now - holdSince);
                if (held >= 250 && hx.Count < 400) {
                    if (!seen) { lost++; if (lost > 40 && lost > frames / 2) { Fail(global::L.T("Fortnite's reticle was lost while the stick was held (scope or hidden reticle?). Use Match on screen instead.")); return; } }
                    else { hx.Add(dx); hy.Add(dy); }
                }
                if (held < HoldMs) { Countdown(HoldMs - held, HoldMs, HoldingText[(int)Now]); break; }
                if (hx.Count < 12) { holding = false; hx.Clear(); hy.Clear(); Banner = global::L.T("The reticle was not seen. Hold again"); Show(Banner, -1); break; }
                CountSec = 0; Banner = global::L.T("Now let go of the right stick"); Show(Banner, -1);
                { int i = Now - Step.Left; full[i] = (float)Math.Sqrt(Math.Pow(ReticleCal.Median(hx), 2) + Math.Pow(ReticleCal.Median(hy), 2)); }
                done5 = true;
                break; }
            case Step.Rotate: {
                if (rotStart == 0) {
                    if (mag > 0.08f) { rotStart = now == 0 ? 1 : now; holding = true; }
                    else break;
                }
                int el = unchecked(now - rotStart);
                if (seen && mag > 0.03f) { sweepM.Add(mag); sweepO.Add(off); }
                if (el >= RotateMs) { Finish(w, h); return; }
                Countdown(RotateMs - el, RotateMs, HoldingText[(int)Now]);
                break; }
        }
    }
    bool done5; string style = "";
    // The release of a hold step: the clock of the way back to the centre starts when the stick is really let go.
    void Next(int now) {
        released = true; releaseAt = now;
        Set(Now == Step.Down ? Step.Rotate : Now + 1);
    }
    void Finish(int w, int h) {
        var r = new ReticleResult(); r.Frames = frames; r.Lost = lost;
        Rectangle a = (Overlay != null && !Overlay.IsDisposed) ? Overlay.Target : Rectangle.Empty;
        r.AreaW = a.Width > 0 ? a.Width : 1920; r.AreaH = a.Height > 0 ? a.Height : 1080;
        if (ManualInput && FrameH > 0 && (Overlay == null)) { r.AreaW = FrameW; r.AreaH = FrameH; }
        Fill(r, full, sweepM, sweepO, relT, relO); r.Style = style;
        if (r.Ok && style.Length > 0) r.Message += " " + global::L.F("Reticle seen: {0}.", global::L.T(style, "reticle"));
        Result = r; Now = r.Ok ? Step.Done : Step.Failed; Stop();
        if (Finished != null) Finished(this, EventArgs.Empty);
    }
    // The fit itself (pure; also used by the tests).
    public static void Fill(ReticleResult r, float[] fullOffsets, IList<float> sweepM, IList<float> sweepO, IList<float> relT, IList<float> relO) {
        var f = new List<float>(fullOffsets); f.Sort();
        r.MaxPx = ReticleCal.Median(fullOffsets);
        r.Symmetry = f[f.Count - 1] > 0 ? f[0] / f[f.Count - 1] : 0;
        if (r.MaxPx < 1) { r.Ok = false; r.Message = global::L.T("Fortnite's reticle did not move with the stick (Tweak Zone off?). Nothing to copy."); return; }
        r.MaxPct = Math.Max(1, Math.Min(2000, (int)Math.Round(r.MaxPx * 10000.0 / Math.Max(1, r.AreaH))));
        int zone, inner; double exp;
        ReticleCal.FitCurve(sweepM, sweepO, r.MaxPx, out zone, out inner, out exp);
        r.Zone = zone; r.Inner = inner; r.Exp100 = zone > 0 ? (int)Math.Round(exp * 100) : 0;
        r.Smooth = ReticleCal.SmoothFromTau(ReticleCal.FitTau(relT, relO));
        r.Ok = true;
        var ci = System.Globalization.CultureInfo.InvariantCulture;
        r.Message = global::L.F("Measured: max offset {0} px ({1} % of {2} px)", global::L.Num(r.MaxPx, "0.0"), global::L.Num(r.MaxPct / 100.0, "0.00"), r.AreaH)
            + (zone > 0 ? global::L.F(", tweak zone {0} %, curve {1}", zone, global::L.Num(exp, "0.00")) : global::L.T(", tweak zone not measured"))
            + (r.Smooth >= 0 ? global::L.F(", smoothing {0} %", r.Smooth) : "") + (r.Symmetry < 0.8f ? global::L.F(". Directions differ ({0} %): try again.", global::L.Num(r.Symmetry * 100, "0")) : ".");
    }
    public void Dispose() { tm.Dispose(); Drop(); }
}
