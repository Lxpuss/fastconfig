// Stats overlay: live numbers straight over the game (FPS, 1% low, CPU, GPU, RAM, ping, jitter, packet loss).
// Text only: no panel, no border, no glow. Three columns per row: small dim label, number (right-aligned, tabular
// digits so it never jiggles), small dimmer unit, all on one baseline ("CPU  23 %", "RAM 14.5 GB"). Bundled Inter
// SemiBold drawn as hinted grey-scale anti-aliased text at the real pixel size (CrispText): sharp on a per-pixel alpha
// window. Optional 1 px hard shadow (Shadow, off by default) for bright scenes.
// Colour style (PerfRenderer.Style): Cohesive (default: tinted white, numbers ease to amber / red only around real
// thresholds, one OKLCH lightness for every hue), Mono (white), Gradient (soft aurora across the row), Accent (the picked
// "#RRGGBB" or effect, ColorSlot in InputOverlay.cs). Labels / units are always dim neutral white.
// Borderless, topmost, click-through (except in move mode), never activated.
// The data comes from src\app\PerfPage.ps1 (Update-PerfUi, every 1-2 s).
// Also here: ScreenFit (every overlay window stays inside the working area of its monitor) and CrispText.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Windows.Forms;

// Placement of the overlay windows: per mille of the free room of the primary monitor's WORKING AREA (taskbar
// excluded), always clamped inside it. A box that grows keeps its anchor: at the right edge (x = 1000) it grows to
// the left, at the bottom (y = 1000) it grows upwards, because the position is recomputed from the per mille value.
public static class ScreenFit {
    // Asked from Windows every time. Screen.PrimaryScreen / WorkingArea are cached by .NET and only refreshed once a system
    // event has been delivered: right after Activate changed the resolution they still said 1920 wide, and an overlay at the
    // right edge (the controller) was put off a 1440 wide screen.
    [StructLayout(LayoutKind.Sequential)] struct RC { public int L, T, R, B; }
    [StructLayout(LayoutKind.Sequential)] struct MI { public int Size; public RC Monitor, Work; public int Flags; }
    [DllImport("user32.dll")] static extern IntPtr MonitorFromRect(ref RC r, int flags);
    [DllImport("user32.dll")] static extern bool GetMonitorInfo(IntPtr m, ref MI mi);
    // the monitor that holds most of r (empty r = the primary one): its whole bounds and its work area, live
    public static bool Live(Rectangle r, out Rectangle bounds, out Rectangle work) {
        bounds = Rectangle.Empty; work = Rectangle.Empty;
        try {
            RC q = new RC();
            if (r.Width > 0 && r.Height > 0) { q.L = r.Left; q.T = r.Top; q.R = r.Right; q.B = r.Bottom; } else { q.R = 1; q.B = 1; }
            MI mi = new MI(); mi.Size = Marshal.SizeOf(typeof(MI));
            if (!GetMonitorInfo(MonitorFromRect(ref q, r.Width > 0 ? 2 : 1), ref mi)) return false;
            bounds = Rectangle.FromLTRB(mi.Monitor.L, mi.Monitor.T, mi.Monitor.R, mi.Monitor.B);
            work = Rectangle.FromLTRB(mi.Work.L, mi.Work.T, mi.Work.R, mi.Work.B);
            return work.Width > 0 && work.Height > 0;
        } catch (Exception) { return false; }
    }
    // tests: a fake working area (null = the real primary monitor)
    public static Rectangle? TestArea;
    public static Rectangle Primary {
        get {
            if (TestArea.HasValue) return TestArea.Value;
            Rectangle b, w;
            return Live(Rectangle.Empty, out b, out w) ? w : new Rectangle(0, 0, 1920, 1040);
        }
    }
    // Working area of the monitor that holds most of r (tests: the fake area).
    public static Rectangle AreaOf(Rectangle r) {
        if (TestArea.HasValue) return TestArea.Value;
        Rectangle b, w;
        return Live(r, out b, out w) ? w : Primary;
    }
    static int Perm(int v) { return Math.Max(0, Math.Min(1000, v)); }
    // Top-left of a box of size 'box' at per mille (px, py) of the free room in 'area'.
    public static Point At(Rectangle area, Size box, int px, int py) {
        var p = new Point(area.X + (int)((long)Math.Max(0, area.Width - box.Width) * Perm(px) / 1000),
                          area.Y + (int)((long)Math.Max(0, area.Height - box.Height) * Perm(py) / 1000));
        return Clamp(p, box, area);
    }
    // Keeps the whole box inside 'area'; a box bigger than the area sticks to its left / top edge.
    public static Point Clamp(Point p, Size box, Rectangle area) {
        int x = Math.Max(area.X, Math.Min(area.Right - box.Width, p.X));
        int y = Math.Max(area.Y, Math.Min(area.Bottom - box.Height, p.Y));
        if (box.Width >= area.Width) x = area.X;
        if (box.Height >= area.Height) y = area.Y;
        return new Point(x, y);
    }
    public static void ToPerm(Rectangle area, Size box, Point p, out int px, out int py) {
        int fw = area.Width - box.Width, fh = area.Height - box.Height;
        px = fw > 0 ? Perm((int)Math.Round((p.X - area.X) * 1000.0 / fw)) : 0;
        py = fh > 0 ? Perm((int)Math.Round((p.Y - area.Y) * 1000.0 / fh)) : 0;
    }
    // Is the whole rectangle inside the area?
    public static bool Inside(Rectangle r, Rectangle area) { return area.Contains(r); }
}

// Crisp overlay text: real hinted glyphs (grey-scale anti-aliasing, grid-fitted) drawn at the exact pixel size on a
// transparent bitmap. ClearType is not used on purpose: it needs an opaque background and fringes on a layered window.
// Digits can be tabular (each one centred in a cell as wide as the widest digit). Baselines land on whole pixels.
public static class CrispText {
    // Per thread: the overlay windows draw on the overlay thread, the page previews on the main thread (a GDI+ Graphics and a
    // shared font cache are not safe to use from two threads, and a cache clear used to dispose fonts in use).
    [ThreadStatic] static Graphics probe;
    static Graphics Probe { get { if (probe == null) { probe = Graphics.FromImage(new Bitmap(1, 1)); probe.TextRenderingHint = TextRenderingHint.AntiAliasGridFit; } return probe; } }
    [ThreadStatic] static Dictionary<string, Font> fonts_; [ThreadStatic] static Dictionary<string, float> adv_; [ThreadStatic] static Dictionary<string, bool> installed_;
    static Dictionary<string, Font> fonts { get { if (fonts_ == null) fonts_ = new Dictionary<string, Font>(); return fonts_; } }
    static Dictionary<string, float> adv { get { if (adv_ == null) adv_ = new Dictionary<string, float>(); return adv_; } }
    [ThreadStatic] static StringFormat fmt;
    static StringFormat Fmt { get { if (fmt == null) { fmt = new StringFormat(StringFormat.GenericTypographic); fmt.FormatFlags |= StringFormatFlags.MeasureTrailingSpaces | StringFormatFlags.NoWrap; } return fmt; } }
    // weight 0 Medium, 1 SemiBold, 2 Bold (bundled Inter, else the theme fallback); px = pixel size (rounded to 1/4 px)
    public static Font Get(int weight, float px) { return Get("Inter", weight, px); }
    // Font families offered for overlay numbers (bundled Inter first; the others ship with Windows 10 / 11).
    public static readonly string[] Families = { "Inter", "Bahnschrift", "Segoe UI", "Consolas" };
    static Dictionary<string, bool> installed { get { if (installed_ == null) installed_ = new Dictionary<string, bool>(); return installed_; } }
    static bool Installed(string name) {
        bool ok;
        if (installed.TryGetValue(name, out ok)) return ok;
        try { using (var ff = new FontFamily(name)) ok = true; } catch (Exception) { ok = false; }
        installed[name] = ok;
        return ok;
    }
    public static bool HasFamily(string fam) { return fam == "Inter" || (Array.IndexOf(Families, fam) >= 0 && Installed(fam)); }
    // family: one of Families (anything else = Inter); weight 0 Medium / Regular, 1 SemiBold, 2 Bold
    public static Font Get(string fam, int weight, float px) {
        px = Math.Max(4f, (float)Math.Round(px * 4) / 4f);
        weight = Math.Max(0, Math.Min(2, weight));
        if (!HasFamily(fam ?? "")) fam = "Inter";
        string k = fam + "|" + weight + "|" + px.ToString("0.00", CultureInfo.InvariantCulture);
        Font f;
        if (fonts.TryGetValue(k, out f)) return f;
        if (fonts.Count > 64) { foreach (Font o in fonts.Values) o.Dispose(); fonts.Clear(); adv.Clear(); }
        Font theme;
        if (fam == "Inter") {
            theme = weight == 2 ? Th.Mk("Inter", 10f, FontStyle.Bold) : (weight == 0 ? Th.Mk("Inter Medium", 10f, FontStyle.Regular) : Th.H(10f));
            if (weight != 1 && !theme.Name.StartsWith("Inter")) { theme.Dispose(); theme = Th.H(10f); }
        } else if (fam == "Consolas") {
            theme = new Font("Consolas", 10f, weight == 0 ? FontStyle.Regular : FontStyle.Bold, GraphicsUnit.Point);
        } else {
            string semi = fam == "Segoe UI" ? "Segoe UI Semibold" : "Bahnschrift SemiBold";
            if (weight == 1 && Installed(semi)) theme = new Font(semi, 10f, FontStyle.Regular, GraphicsUnit.Point);
            else theme = new Font(fam, 10f, weight == 0 ? FontStyle.Regular : FontStyle.Bold, GraphicsUnit.Point);
        }
        f = LayeredWin.Px(theme, px);
        fonts[k] = f;
        return f;
    }
    public static float Adv(string s, Font f) {
        if (string.IsNullOrEmpty(s)) return 0;
        string k = f.Name + "|" + (int)f.Style + "|" + f.Size.ToString("0.00", CultureInfo.InvariantCulture) + "|" + s;
        float w;
        if (adv.TryGetValue(k, out w)) return w;
        w = Probe.MeasureString(s, f, 4000, Fmt).Width;
        if (adv.Count > 4000) adv.Clear();
        adv[k] = w;
        return w;
    }
    public static float DigitW(Font f) { float w = 0; for (char c = '0'; c <= '9'; c++) w = Math.Max(w, Adv(c.ToString(), f)); return w; }
    // width with letter spacing 'track' px between characters; tab = tabular digits
    public static float Width(string s, Font f, bool tab, float track) {
        if (string.IsNullOrEmpty(s)) return 0;
        if (!tab && track == 0) return Adv(s, f);
        float w = 0, dw = tab ? DigitW(f) : 0;
        foreach (char c in s) w += (tab && c >= '0' && c <= '9' ? dw : Adv(c.ToString(), f)) + track;
        return w - track;
    }
    // ascent of the font cell (top of the cell -> baseline), px
    public static float Ascent(Font f) { FontFamily ff = f.FontFamily; return f.Size * ff.GetCellAscent(f.Style) / (float)Math.Max(1, ff.GetEmHeight(f.Style)); }
    // height of capitals / figures above the baseline, px
    public static float CapH(Font f) { return TextFx.CapH(f, f.Size); }
    // Draws s with its baseline on 'baseline' (rounded to a whole pixel) from x; returns the advance.
    public static float Draw(Graphics g, string s, Font f, Brush b, float x, float baseline, bool tab, float track) {
        if (string.IsNullOrEmpty(s)) return 0;
        float top = (float)Math.Round(baseline) - Ascent(f);
        if (!tab && track == 0) { g.DrawString(s, f, b, x, top, Fmt); return Adv(s, f); }
        float dw = tab ? DigitW(f) : 0, xx = x;
        foreach (char c in s) {
            string cs = c.ToString(); float aw = Adv(cs, f);
            if (tab && c >= '0' && c <= '9') { g.DrawString(cs, f, b, xx + (dw - aw) / 2f, top, Fmt); xx += dw + track; }
            else { if (c != ' ') g.DrawString(cs, f, b, xx, top, Fmt); xx += aw + track; }
        }
        return xx - track - x;
    }
    public static Graphics Begin(Bitmap b) {
        var g = Graphics.FromImage(b);
        g.Clear(Color.Transparent);
        g.SmoothingMode = SmoothingMode.AntiAlias; g.PixelOffsetMode = PixelOffsetMode.None;
        g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit; g.TextContrast = 2;
        g.CompositingQuality = CompositingQuality.HighQuality;
        return g;
    }
}

public class PerfRenderer {
    // ---------- metrics (default order) ----------
    public static readonly string[] MetricIds = { "fps", "low", "frametime", "cpu", "gpu", "ram", "vram", "gputemp", "ping", "jitter", "loss", "down", "up", "clock", "session" };
    // Labels that are words (the others are the same in every language), translated in Lab().
    static readonly string[] LabWords = { "1% LOW", "FRAME", "GPU TEMP", "PING", "JITTER", "LOSS", "DOWN", "UP", "TIME", "SESSION", "TEMP", "JIT" };   // i18n: keys#stat
    static readonly string[] FullLab = { "FPS", "1% LOW", "FRAME", "CPU", "GPU", "RAM", "VRAM", "GPU TEMP", "PING", "JITTER", "LOSS", "DOWN", "UP", "TIME", "SESSION" }; /*i18n-ok*/
    static readonly string[] ShortLab = { "FPS", "1%", "FT", "CPU", "GPU", "RAM", "VRAM", "TEMP", "PING", "JIT", "LOSS", "\u2193", "\u2191", "", "S" };
    public bool ShowFps = true, ShowLow, ShowCpu = true, ShowGpu = true, ShowRam = true, ShowPing, ShowJitter, ShowLoss;
    public bool ShowFrame, ShowVram, ShowGpuTemp, ShowDown, ShowUp, ShowClock, ShowSession;
    public bool Shown(string id) {
        switch (id) {
            case "fps": return ShowFps; case "low": return ShowLow; case "frametime": return ShowFrame; case "cpu": return ShowCpu;
            case "gpu": return ShowGpu; case "ram": return ShowRam; case "vram": return ShowVram; case "gputemp": return ShowGpuTemp;
            case "ping": return ShowPing; case "jitter": return ShowJitter; case "loss": return ShowLoss; case "down": return ShowDown;
            case "up": return ShowUp; case "clock": return ShowClock; case "session": return ShowSession;
        }
        return false;
    }
    public void SetShown(string id, bool on) {
        switch (id) {
            case "fps": ShowFps = on; break; case "low": ShowLow = on; break; case "frametime": ShowFrame = on; break; case "cpu": ShowCpu = on; break;
            case "gpu": ShowGpu = on; break; case "ram": ShowRam = on; break; case "vram": ShowVram = on; break; case "gputemp": ShowGpuTemp = on; break;
            case "ping": ShowPing = on; break; case "jitter": ShowJitter = on; break; case "loss": ShowLoss = on; break; case "down": ShowDown = on; break;
            case "up": ShowUp = on; break; case "clock": ShowClock = on; break; case "session": ShowSession = on; break;
        }
    }
    public bool NetOn { get { return ShowPing || ShowJitter || ShowLoss; } }
    string[] order = (string[])MetricIds.Clone();
    readonly object gate = new object();   // the window draws on the overlay thread while the page sets thresholds / colours on the main thread
    // Display order: known ids in the given order, the missing ones after them in the default order.
    public void SetOrder(string[] ids) {
        lock (gate) SetOrderCore(ids);
    }
    void SetOrderCore(string[] ids) {
        var l = new List<string>();
        if (ids != null) foreach (string s in ids) { string id = (s ?? "").Trim().ToLowerInvariant(); if (Array.IndexOf(MetricIds, id) >= 0 && !l.Contains(id)) l.Add(id); }
        foreach (string id in MetricIds) if (!l.Contains(id)) l.Add(id);
        order = l.ToArray();
    }
    public string[] Order { get { return (string[])order.Clone(); } }

    // ---------- look ----------
    public int Layout;                           // 0 list, 1 row, 2 compact row, 3 grid (2 columns)
    public bool Horizontal { get { return Layout == 1 || Layout == 2; } set { Layout = value ? 1 : 0; } }
    public int Labels;                           // 0 full, 1 short, 2 icons, 3 none
    public string FontName = "Inter";            // CrispText.Families
    public int Weight = 1;                       // numbers: 0 medium, 1 semibold, 2 bold
    public float Track;                          // extra letter spacing, px at 100 %
    public int AlignMode = -1;                   // -1 auto (Align, from the place on screen), 0 left, 1 centre, 2 right
    public int Sep;                              // between numbers: 0 none, 1 dot, 2 hairline
    public int Units;                            // 0 small and dim, 1 inline (like the number), 2 hidden
    public int Decimals;                         // 0..2 (RAM / VRAM always 1, frame time at least 1)
    public bool Shadow;                          // 1 px hard shadow under the text (off by default)
    public int Align;                            // 0 left, 1 centre, 2 right (follows the position on screen)
    public bool Bg;                              // flat panel behind (off by default): radius, opacity, padding (px at 100 %)
    public int BgRadius = 8, BgAlpha = 60, BgPad = 8;
    public Color BgColor = Color.FromArgb(14, 15, 18);
    // data (-1 = unknown). Hz = refresh rate of the screen (FPS thresholds). Net = bytes per second.
    public string FpsHint = "";   // why there is no FPS number: "needs admin", "off", "no game"... ("" = nothing to say)
    public double Fps = -1, Low = -1, Cpu = -1, Gpu = -1, RamPct = -1, RamGb = -1, Ping = -1, Jitter = -1, Loss = -1, Hz = 60;
    public double Frame = -1, VramGb = -1, GpuTemp = -1, NetDown = -1, NetUp = -1, SessionSecs = -1;
    public string ClockText;                     // tests: fixed clock text (null = now, HH:mm)
    public double Clock = -1;                    // tests: fixed animation clock (-1 = live)

    // Colour style: 0 Cohesive (calm tinted white, values ease to amber / red only past real thresholds), 1 Mono (white),
    // 2 Gradient (soft aurora across the row, one hue per metric, same lightness / chroma), 3 Accent (one picked colour),
    // 4 Custom (one colour per metric, Cohesive for the others). Labels and units are always a dim neutral white.
    public const int StyleCohesive = 0, StyleMono = 1, StyleGradient = 2, StyleAccent = 3, StyleCustom = 4;
    public static readonly string[] StyleIds = { "cohesive", "mono", "gradient", "accent", "custom" };
    public static readonly string[] StyleNames = { "Cohesive", "Mono", "Gradient", "Accent", "Custom" }; /*i18n-ok*/
    public int Style = StyleCohesive;
    public void SetStyle(string id) {
        int i = Array.IndexOf(StyleIds, (id ?? "").Trim().ToLowerInvariant());
        Style = i < 0 ? StyleCohesive : i;
    }
    readonly Dictionary<string, Color> custom = new Dictionary<string, Color>();
    public void SetMetricColor(string id, string hex) {
        Color c;
        lock (gate) { if (TryHex(hex, out c)) custom[id] = c; else custom.Remove(id); }
    }
    public void ClearMetricColors() { lock (gate) custom.Clear(); }
    public static bool TryHex(string hex, out Color c) {
        c = Color.White; hex = (hex ?? "").Trim().TrimStart('#');
        int v;
        if (hex.Length != 6 || !int.TryParse(hex, NumberStyles.HexNumber, CultureInfo.InvariantCulture, out v)) return false;
        c = Color.FromArgb((v >> 16) & 255, (v >> 8) & 255, v & 255); return true;
    }
    // Thresholds of one metric (where the colour changes): warn = amber from, bad = red from (FPS / 1% low: below).
    readonly Dictionary<string, double[]> thr = new Dictionary<string, double[]>();
    public void SetThreshold(string id, double warn, double bad) {
        lock (gate) { if (double.IsNaN(warn) || double.IsNaN(bad) || double.IsInfinity(warn) || double.IsInfinity(bad)) thr.Remove(id); else thr[id] = new double[] { warn, bad }; }
    }
    public void ClearThresholds() { lock (gate) thr.Clear(); }
    // "Only when worse than": the metric hides until its value passes this (FPS / 1% low: drops below).
    readonly Dictionary<string, double> worse = new Dictionary<string, double>();
    public void SetOnlyWorse(string id, double v) { lock (gate) { if (double.IsNaN(v) || v <= 0) worse.Remove(id); else worse[id] = v; } }
    public void ClearOnlyWorse() { lock (gate) worse.Clear(); }
    public static bool LowerWorse(string id) { return id == "fps" || id == "low"; }

    string look = "auto"; ColorSlot slot; int scale = 100, alpha = 100;
    // sizes in px at 100 %: number, label, unit; spacing
    const float ValPx = 21f, LabPx = 11f, UnitPx = 11.5f, LabTrack = 0.8f, LabGap = 10f, UnitGap = 3f, RowGap = 9f, CellGap = 20f;
    const int Pad = 6;

    public PerfRenderer() {
        slot = ColorSlot.Parse("#FFFFFF", Color.White);
    }
    public void SetLook(string color, int sc, int al) {
        look = string.IsNullOrEmpty(color) ? "auto" : color.Trim();
        slot = ColorSlot.Parse(Auto ? "#FFFFFF" : look, Color.White);
        scale = Math.Max(70, Math.Min(160, sc)); alpha = Math.Max(30, Math.Min(100, al));
    }
    public bool Auto { get { return string.Equals(look, "auto", StringComparison.OrdinalIgnoreCase); } }
    public bool Animated { get { return Style == StyleAccent && !Auto && slot.Animated; } }
    public int Scale { get { return scale; } }

    // ---------- thresholds: 0 unknown, 1 good (green), 2 so-so (amber), 3 bad (red) ----------
    // FPS: green from 90 % of the refresh rate, red under 60 (under 30 on a 60 Hz screen), amber between.
    public static int FpsTone(double fps, double hz) {
        if (fps < 0 || double.IsNaN(fps)) return 0;
        if (double.IsNaN(hz) || hz < 30 || hz > 1000) hz = 60;
        if (fps >= 0.9 * hz) return 1;
        return fps < (hz <= 61 ? 30 : 60) ? 3 : 2;
    }
    // Load (CPU / GPU / RAM %): green under warn, amber under bad, red from bad.
    public static int LoadTone(double v, double warn, double bad) { if (v < 0 || double.IsNaN(v)) return 0; return v >= bad ? 3 : (v >= warn ? 2 : 1); }
    public static int CpuTone(double v) { return LoadTone(v, 70, 90); }
    public static int RamTone(double v) { return LoadTone(v, 75, 90); }
    public static int PingTone(double ms) { if (ms < 0 || double.IsNaN(ms)) return 0; return ms < 40 ? 1 : (ms < 80 ? 2 : 3); }
    public static int JitterTone(double ms) { if (ms < 0 || double.IsNaN(ms)) return 0; return ms < 10 ? 1 : (ms < 25 ? 2 : 3); }
    public static int LossTone(double pct) { if (pct < 0 || double.IsNaN(pct)) return 0; return pct > 0 ? 3 : 1; }
    public static readonly Color Good = Color.FromArgb(96, 232, 150), Warn = Color.FromArgb(255, 196, 64), Bad = Color.FromArgb(255, 92, 92);
    public static Color ToneColor(int tone) { return tone == 1 ? Good : (tone == 2 ? Warn : (tone == 3 ? Bad : Color.White)); }
    static int ToneOf(double sev) { return sev < 0 ? 0 : (sev < 0.5 ? 1 : (sev < 1.5 ? 2 : 3)); }

    // Continuous severity (Cohesive style): 0 good, 1 so-so, 2 bad, -1 unknown. It only moves inside a narrow band
    // centred on each real threshold (smoothstep), so a value far from a threshold keeps its calm colour.
    static double Ramp(double x, double edge, double band) {
        double t = (x - (edge - band / 2)) / band; t = Math.Max(0, Math.Min(1, t)); return t * t * (3 - 2 * t);
    }
    public static double LoadSev(double v, double warn, double bad) { if (v < 0 || double.IsNaN(v)) return -1; return Ramp(v, warn, 6) + Ramp(v, bad, 6); }
    public static double FpsSev(double fps, double hz) {
        if (fps < 0 || double.IsNaN(fps)) return -1;
        if (double.IsNaN(hz) || hz < 30 || hz > 1000) hz = 60;
        double good = 0.9 * hz, bad = hz <= 61 ? 30 : 60;
        return Ramp(-fps, -good, Math.Max(4, hz * 0.06)) + Ramp(-fps, -bad, 4);
    }
    // 1% low runs naturally under the average: calm from 60 % of the refresh rate, bad under 30 % (at least 30 fps).
    public static double LowSev(double fps, double hz) {
        if (fps < 0 || double.IsNaN(fps)) return -1;
        if (double.IsNaN(hz) || hz < 30 || hz > 1000) hz = 60;
        return Ramp(-fps, -0.6 * hz, Math.Max(4, hz * 0.06)) + Ramp(-fps, -Math.Max(30, 0.3 * hz), 4);
    }
    public static double PingSev(double ms) { if (ms < 0 || double.IsNaN(ms)) return -1; return Ramp(ms, 40, 8) + Ramp(ms, 80, 10); }
    public static double JitterSev(double ms) { if (ms < 0 || double.IsNaN(ms)) return -1; return Ramp(ms, 10, 3) + Ramp(ms, 25, 4); }
    public static double LossSev(double pct) { if (pct < 0 || double.IsNaN(pct)) return -1; return pct > 0 ? 2 : 0; }
    // Thresholds picked by the player: the same smooth bands, 12 % wide around each value.
    public static double CustomSev(double v, double warn, double bad, bool lowerWorse) {
        if (v < 0 || double.IsNaN(v)) return -1;
        if (lowerWorse) { v = -v; warn = -warn; bad = -bad; }
        return Ramp(v, warn, Math.Max(1, Math.Abs(warn)) * 0.12) + Ramp(v, bad, Math.Max(1, Math.Abs(bad)) * 0.12);
    }
    // Default thresholds of each metric (what the threshold editor starts from): { warn, bad }, null = none.
    public static double[] DefaultThreshold(string id, double hz) {
        if (double.IsNaN(hz) || hz < 30 || hz > 1000) hz = 60;
        double badFps = hz <= 61 ? 30 : 60;
        switch (id) {
            case "fps": return new double[] { Math.Round(0.9 * hz), badFps };
            case "low": return new double[] { Math.Round(0.6 * hz), Math.Round(Math.Max(30, 0.3 * hz)) };
            case "frametime": return new double[] { Math.Round(1000 / (0.9 * hz), 1), Math.Round(1000 / badFps, 1) };
            case "cpu": case "gpu": return new double[] { 70, 90 };
            case "ram": return new double[] { 75, 90 };
            case "gputemp": return new double[] { 75, 85 };
            case "ping": return new double[] { 40, 80 };
            case "jitter": return new double[] { 10, 25 };
            case "loss": return new double[] { 0.1, 0.1 };
        }
        return null;
    }
    double SevOf(string id, double v) {
        if (v < 0 || double.IsNaN(v)) return -1;
        double[] t;
        if (thr.TryGetValue(id, out t)) return CustomSev(v, t[0], t[1], LowerWorse(id));
        switch (id) {
            case "fps": return FpsSev(v, Hz);
            case "low": return LowSev(v, Hz);
            case "frametime": return v > 0 ? FpsSev(1000 / v, Hz) : -1;
            case "cpu": case "gpu": return LoadSev(v, 70, 90);
            case "ram": return LoadSev(v, 75, 90);
            case "gputemp": return LoadSev(v, 75, 85);
            case "ping": return PingSev(v);
            case "jitter": return JitterSev(v);
            case "loss": return LossSev(v);
        }
        return 0;
    }
    int ToneFor(string id, double v, int legacy) { return thr.ContainsKey(id) ? ToneOf(SevOf(id, v)) : legacy; }
    bool HiddenByWorse(string id, double v) {
        double x;
        if (!worse.TryGetValue(id, out x)) return false;
        if (v < 0 || double.IsNaN(v)) return true;
        return LowerWorse(id) ? v >= x : v <= x;
    }

    // ---------- rows ----------
    public struct Row { public string Id, L, V, U; public int Tone; public double Sev; public bool Hint; }   // Hint: U says why V is '--'
    static string N(double v, string fmt) { return L.Num(v, fmt); }
    string D(double v, int min) {
        int d = Math.Max(min, Math.Max(0, Math.Min(2, Decimals)));
        return d == 0 ? N(Math.Round(v), "0") : N(v, d == 1 ? "0.0" : "0.00");
    }
    string Lab(string id) {
        int i = Array.IndexOf(MetricIds, id);
        if (i < 0) return id.ToUpperInvariant();
        string s = Labels == 1 ? ShortLab[i] : FullLab[i];
        return Array.IndexOf(LabWords, s) >= 0 ? L.T(s, "stat") : s;
    }
    Row Mk(string id, string v, string u, int tone, double sev) { var r = new Row(); r.Id = id; r.L = Lab(id); r.V = v; r.U = u; r.Tone = tone; r.Sev = sev; return r; }
    Row Unknown(string id) { return Mk(id, "--", "", 0, -1); }
    static string Rate(double bps, out string unit) {
        if (bps >= 1e6) { unit = " " + L.T("MB/s", "unit"); return N(bps / 1e6, bps >= 1e8 ? "0" : "0.0"); }
        unit = " " + L.T("KB/s", "unit"); return N(Math.Round(bps / 1e3), "0");
    }
    public static string Duration(double secs) {
        long s = (long)Math.Max(0, Math.Floor(secs)); long h = s / 3600, m = (s / 60) % 60, ss = s % 60;
        return h > 0 ? string.Format(CultureInfo.InvariantCulture, "{0}:{1:00}:{2:00}", h, m, ss) : string.Format(CultureInfo.InvariantCulture, "{0}:{1:00}", m, ss);
    }
    public List<Row> Rows() {
        var l = new List<Row>();
        foreach (string id in order) {
            if (!Shown(id)) continue;
            switch (id) {
                case "fps":   // never a fake number: the real value, or the reason there is none ("needs admin", "no game"...)
                    if (Fps >= 0) { if (!HiddenByWorse(id, Fps)) l.Add(Mk(id, D(Fps, 0), "", ToneFor(id, Fps, FpsTone(Fps, Hz)), SevOf(id, Fps))); }
                    else if (string.IsNullOrEmpty(FpsHint)) l.Add(Unknown(id));
                    else { Row why = Mk(id, "--", " " + L.T(FpsHint, "fps"), 0, -1); why.Hint = true; l.Add(why); }   // small, after the dashes: a long reason in the number font pushed every label away
                    break;
                case "low":
                    if (Low >= 0 && !HiddenByWorse(id, Low)) l.Add(Mk(id, D(Low, 0), "", ToneFor(id, Low, FpsTone(Low, Hz)), SevOf(id, Low)));
                    break;
                case "frametime": {
                    double ft = Frame > 0 ? Frame : (Fps > 0 ? 1000 / Fps : -1);
                    if (ft > 0 && !HiddenByWorse(id, ft)) l.Add(Mk(id, D(ft, 1), " ms", ToneOf(SevOf(id, ft)), SevOf(id, ft)));
                    break;
                }
                case "cpu":
                case "gpu": {
                    double v = id == "cpu" ? Cpu : Gpu;
                    if (HiddenByWorse(id, v)) break;
                    l.Add(v < 0 ? Unknown(id) : Mk(id, D(v, 0), "%", ToneFor(id, v, CpuTone(v)), SevOf(id, v)));
                    break;
                }
                case "ram":
                    if (HiddenByWorse(id, RamPct)) break;
                    if (RamGb >= 0) l.Add(Mk(id, N(RamGb, RamGb >= 100 ? "0" : "0.0"), " " + L.T("GB", "unit"), ToneFor(id, RamPct, RamTone(RamPct)), SevOf(id, RamPct)));
                    else if (RamPct >= 0) l.Add(Mk(id, D(RamPct, 0), "%", ToneFor(id, RamPct, RamTone(RamPct)), SevOf(id, RamPct)));
                    else l.Add(Unknown(id));
                    break;
                case "vram":
                    if (HiddenByWorse(id, VramGb)) break;
                    l.Add(VramGb < 0 ? Unknown(id) : Mk(id, N(VramGb, VramGb >= 100 ? "0" : "0.0"), " " + L.T("GB", "unit"), ToneOf(SevOf(id, VramGb)), SevOf(id, VramGb)));
                    break;
                case "gputemp":
                    if (HiddenByWorse(id, GpuTemp)) break;
                    l.Add(GpuTemp < 0 ? Unknown(id) : Mk(id, D(GpuTemp, 0), "\u00B0C", ToneOf(SevOf(id, GpuTemp)), SevOf(id, GpuTemp)));
                    break;
                case "ping":
                    if (HiddenByWorse(id, Ping)) break;
                    if (Ping < 0 && !NetGate.Allowed) { Row off = Mk(id, "--", " " + L.T("offline", "net"), 0, -1); off.Hint = true; l.Add(off); break; }   // the internet is off: said, never a number
                    l.Add(Ping < 0 ? Unknown(id) : Mk(id, D(Ping, 0), " ms", ToneFor(id, Ping, PingTone(Ping)), SevOf(id, Ping)));
                    break;
                case "jitter":
                    if (HiddenByWorse(id, Jitter)) break;
                    l.Add(Jitter < 0 ? Unknown(id) : Mk(id, D(Jitter, 0), " ms", ToneFor(id, Jitter, JitterTone(Jitter)), SevOf(id, Jitter)));
                    break;
                case "loss":
                    if (HiddenByWorse(id, Loss)) break;
                    l.Add(Loss < 0 ? Unknown(id) : Mk(id, D(Loss, 0), "%", ToneFor(id, Loss, LossTone(Loss)), SevOf(id, Loss)));
                    break;
                case "down":
                case "up": {
                    double v = id == "down" ? NetDown : NetUp;
                    if (HiddenByWorse(id, v)) break;
                    if (v < 0) { l.Add(Unknown(id)); break; }
                    string u; string s = Rate(v, out u);
                    l.Add(Mk(id, s, u, thr.ContainsKey(id) ? ToneOf(SevOf(id, v / 1e6)) : 0, thr.ContainsKey(id) ? SevOf(id, v / 1e6) : -1));
                    break;
                }
                case "clock":
                    l.Add(Mk(id, ClockText ?? DateTime.Now.ToString("HH:mm", CultureInfo.InvariantCulture), "", 0, -1));
                    break;
                case "session":
                    l.Add(SessionSecs < 0 ? Unknown(id) : Mk(id, Duration(SessionSecs), "", 0, -1));
                    break;
            }
        }
        return l;
    }

    // ---------- colours ----------
    // OKLCH (perceptual lightness, chroma, hue in degrees) -> sRGB, clipped. Every hue at the same L looks equally bright,
    // which keeps a row of numbers calm whatever colour each one takes.
    public static Color Oklch(double L, double C, double hDeg) {
        double h = hDeg * Math.PI / 180, a = C * Math.Cos(h), b = C * Math.Sin(h);
        double l_ = L + 0.3963377774 * a + 0.2158037573 * b, m_ = L - 0.1055613458 * a - 0.0638541728 * b, s_ = L - 0.0894841775 * a - 1.2914855480 * b;
        double l3 = l_ * l_ * l_, m3 = m_ * m_ * m_, s3 = s_ * s_ * s_;
        double r = 4.0767416621 * l3 - 3.3077115913 * m3 + 0.2309699292 * s3;
        double g = -1.2684380046 * l3 + 2.6097574011 * m3 - 0.3413193965 * s3;
        double bl = -0.0041960863 * l3 - 0.7034186147 * m3 + 1.7076147010 * s3;
        return Color.FromArgb(Gam(r), Gam(g), Gam(bl));
    }
    static int Gam(double x) {
        x = Math.Max(0, Math.Min(1, x));
        double v = x <= 0.0031308 ? 12.92 * x : 1.055 * Math.Pow(x, 1 / 2.4) - 0.055;
        return (int)Math.Round(Math.Max(0, Math.Min(1, v)) * 255);
    }
    // Cohesive palette: one lightness, chroma rising with the trouble. Good = a whisper of mint on white, so-so = amber,
    // bad = a soft coral red. Hue / chroma are interpolated along the severity (never a jump between unrelated colours).
    public const double CoL = 0.86;
    static readonly double[] CoC = { 0.045, 0.13, 0.165 }, CoH = { 165, 76, 24 };
    public static Color CohesiveColor(double sev) {
        if (sev < 0) return Color.FromArgb(236, 238, 242);
        sev = Math.Min(2, sev);
        int i = sev >= 1 ? 1 : 0; double t = sev - i;
        return Oklch(CoL, CoC[i] + (CoC[i + 1] - CoC[i]) * t, CoH[i] + (CoH[i + 1] - CoH[i]) * t);
    }
    // Gradient: an aurora from mint to violet across the shown numbers, same lightness and chroma for every metric.
    public static Color GradientColor(int i, int n) { double t = n > 1 ? i / (double)(n - 1) : 0; return Oklch(0.85, 0.095, 165 + 135 * t); }
    public static readonly Color DefaultAccent = Oklch(0.84, 0.11, 235);
    // The palette offered for per-metric colours (Custom style): same lightness, eight hues, plus white.
    public static string[] CustomPalette() {
        var l = new List<string>();
        foreach (double h in new double[] { 165, 135, 95, 70, 40, 15, 330, 290, 250, 215 }) { Color c = Oklch(0.84, 0.12, h); l.Add(string.Format("#{0:X2}{1:X2}{2:X2}", c.R, c.G, c.B)); }
        l.Add("#F4F5F7");
        return l.ToArray();
    }
    double Clk { get { return Clock >= 0 ? Clock : ColorMode.Clock; } }
    Color Base(int i, int n) { return Auto ? DefaultAccent : slot.Sample(n > 1 ? i / (double)(n - 1) : 0, Clk); }
    public Color ValueColorOf(int i, int n, Row r) {
        if (r.Sev < 0 && r.V == "--") return Color.FromArgb(150, 154, 160);
        switch (Style) {
            case StyleMono: return Color.White;
            case StyleGradient: return GradientColor(i, n);
            case StyleAccent: return Base(i, n);
            case StyleCustom: { Color c; if (r.Id != null && custom.TryGetValue(r.Id, out c)) return c; return CohesiveColor(r.Sev); }
            default: return CohesiveColor(r.Sev);
        }
    }
    Color ValColor(int i, int n, Row r) { return ColorMode.Fade(ValueColorOf(i, n, r), alpha / 100f); }
    // labels and units: dim neutral white in every style (inline units take the number's colour)
    static readonly Color Neutral = Color.FromArgb(232, 234, 238);
    Color LabColor() { return ColorMode.Fade(Neutral, 0.56f * alpha / 100f); }
    Color IconColor() { return ColorMode.Fade(Neutral, 0.70f * alpha / 100f); }
    Color UnitColor(int i, int n, Row r) { return Units == 1 ? ValColor(i, n, r) : ColorMode.Fade(Neutral, 0.46f * alpha / 100f); }
    Color SepColor() { return ColorMode.Fade(Neutral, 0.30f * alpha / 100f); }

    // ---------- layout (px at the current size) ----------
    float K { get { return scale / 100f; } }
    bool Compact { get { return Layout == 2; } }
    Font FVal { get { return CrispText.Get(FontName, Weight, ValPx * K); } }
    Font FLab { get { return CrispText.Get(FontName, 1, LabPx * K * (Compact ? 0.92f : 1f)); } }
    Font FUnit { get { return Units == 1 ? FVal : CrispText.Get(FontName, 1, UnitPx * K); } }
    float TrackV { get { return Track * K; } }
    float TrackL { get { return (LabTrack + Track) * K; } }
    float IconW { get { return (float)Math.Round(CapH * 1.1f); } }
    float LabW(Row r) {
        if (Labels == 3) return 0;
        if (Labels == 2) return IconW;
        return string.IsNullOrEmpty(r.L) ? 0 : CrispText.Width(r.L, FLab, false, TrackL);
    }
    float LGap { get { return LabGap * K * (Compact ? 0.6f : 1f); } }
    float NumW(Row r) { return CrispText.Width(r.V, FVal, true, TrackV); }
    string UnitS(Row r) { return Units == 2 || r.U == null ? "" : r.U.Trim(); }
    float UGap(Row r) { return Units == 1 && !r.U.StartsWith(" ") ? Math.Max(0, TrackV) : UnitGap * K; }
    Font UnitFontOf(Row r) { return r.Hint ? CrispText.Get(FontName, 1, UnitPx * K) : FUnit; }
    float UnitW(Row r) { string u = UnitS(r); return u.Length > 0 ? UGap(r) + CrispText.Width(u, UnitFontOf(r), false, Units == 1 && !r.Hint ? TrackV : 0) : 0; }
    float CellW(Row r) { float lw = LabW(r); return lw + (lw > 0 ? LGap : 0) + NumW(r) + UnitW(r); }
    float CapH { get { return CrispText.CapH(FVal); } }
    float Room { get { return Bg ? (float)Math.Ceiling(Math.Max(2, BgPad) * K) : (float)Math.Ceiling(Pad * K); } }
    float FlowGap { get { return CellGap * K * (Compact ? 0.55f : 1f); } }
    float ColGap { get { return CellGap * K * 1.3f; } }
    int EA { get { return AlignMode >= 0 && AlignMode <= 2 ? AlignMode : Align; } }
    // a block of rows drawn as columns: label column, numbers right-aligned, units
    struct Cols { public float Lw, Gap, Nw, Uw; public float W { get { return Lw + Gap + Nw + Uw; } } }
    Cols ColsOf(List<Row> rows, int from, int step) {
        var c = new Cols();
        for (int i = from; i < rows.Count; i += step) { Row r = rows[i]; c.Lw = Math.Max(c.Lw, LabW(r)); c.Nw = Math.Max(c.Nw, NumW(r)); c.Uw = Math.Max(c.Uw, UnitW(r)); }
        c.Gap = c.Lw > 0 ? LGap : 0;
        return c;
    }
    float RowH { get { return (float)Math.Round(Math.Round(CapH) + RowGap * K); } }
    SizeF ContentSize(List<Row> rows) {
        int n = rows.Count; float ch = (float)Math.Round(CapH);
        if (Horizontal) {
            float w = 0;
            for (int i = 0; i < n; i++) w += CellW(rows[i]) + (i > 0 ? FlowGap : 0);
            return new SizeF(w, ch);
        }
        if (Layout == 3 && n > 1) {
            Cols a = ColsOf(rows, 0, 2), b = ColsOf(rows, 1, 2);
            return new SizeF(a.W + ColGap + b.W, ch + ((n + 1) / 2 - 1) * RowH);
        }
        Cols c = ColsOf(rows, 0, 1);
        return new SizeF(c.W, ch + (n - 1) * RowH);
    }
    // Size in pixels at 100 % (kept for callers).
    public Size BaseSize { get { int s = scale; scale = 100; try { return PixelSize; } finally { scale = s; } } }
    // Size of the picture at the current size: text + a small margin (room for the 1 px shadow and anti-aliasing),
    // or the panel padding when the background is on.
    public Size PixelSize {
        get {
            var rows = Rows();
            float m = Room;
            if (rows.Count == 0) return new Size((int)(2 * m + 8), (int)(2 * m + 8));
            SizeF cs = ContentSize(rows);
            return new Size((int)Math.Ceiling(cs.Width + 2 * m), (int)Math.Ceiling(cs.Height + 2 * m + 1));
        }
    }

    // ---------- drawing ----------
    // The whole overlay as one transparent picture, PixelSize big: crisp text only (no glow, no blur).
    public Bitmap Picture() { lock (gate) { return PictureCore(); } }
    Bitmap PictureCore() {
        Size ps = PixelSize;
        var bmp = new Bitmap(Math.Max(1, ps.Width), Math.Max(1, ps.Height), PixelFormat.Format32bppPArgb);
        using (Graphics g = CrispText.Begin(bmp)) {
            var rows = Rows(); int n = rows.Count;
            if (n == 0) return bmp;
            if (Bg) PaintPanel(g, ps);
            float m = Room;
            if (Shadow) Paint(g, rows, m + 1, m + 1, true);
            Paint(g, rows, m, m, false);
        }
        return bmp;
    }
    // Flat panel: one solid rounded shape and a faint 1 px rim (no shadow, no blur, no glow).
    void PaintPanel(Graphics g, Size ps) {
        float r = Math.Max(0, Math.Min(24, BgRadius)) * K;
        var rect = new RectangleF(0f, 0f, ps.Width - 1, ps.Height - 1);   // whole pixels (PixelOffsetMode.None): a 1 px rim, not 2 half ones
        int a = (int)Math.Round(255 * Math.Max(0, Math.Min(100, BgAlpha)) / 100.0 * alpha / 100.0);
        using (var p = r < 0.5f ? Rect(rect) : Th.Round(rect, r)) {
            using (var b = new SolidBrush(Color.FromArgb(a, BgColor))) g.FillPath(b, p);
            using (var pen = new Pen(Color.FromArgb((int)(a * 0.22), 255, 255, 255), 1f)) g.DrawPath(pen, p);
        }
    }
    static GraphicsPath Rect(RectangleF r) { var p = new GraphicsPath(); p.AddRectangle(r); return p; }
    // One pass of the text (shadow = the same text in translucent black, 1 px lower right).
    void Paint(Graphics g, List<Row> rows, float x0, float y0, bool shadow) {
        int n = rows.Count;
        float ch = (float)Math.Round(CapH);
        Color sh = Color.FromArgb((int)(150 * alpha / 100f), 0, 0, 0);
        if (Horizontal) {
            float x = x0, baseY = y0 + ch;
            for (int i = 0; i < n; i++) {
                Row r = rows[i];
                if (i > 0 && Sep > 0 && !shadow) SepFlow(g, x - FlowGap / 2, baseY, ch);
                float lw = LabW(r);
                Cell(g, r, i, n, x, baseY, lw, lw > 0 ? LGap : 0, NumW(r), false, shadow, sh);
                x += CellW(r) + FlowGap;
            }
            return;
        }
        float rh = RowH;
        SizeF cs = ContentSize(rows);
        if (Layout == 3 && n > 1) {
            Cols a = ColsOf(rows, 0, 2), b = ColsOf(rows, 1, 2);
            float bx = x0 + a.W + ColGap;
            if (Sep == 2 && !shadow) using (var pen = new Pen(SepColor(), 1f)) { float lx = (float)Math.Round(x0 + a.W + ColGap / 2); /* PixelOffsetMode.None: whole numbers = one sharp pixel */ g.DrawLine(pen, lx, y0, lx, y0 + cs.Height); }
            for (int i = 0; i < n; i++) {
                Cols c = i % 2 == 0 ? a : b; float cx = i % 2 == 0 ? x0 : bx; float baseY = y0 + ch + (i / 2) * rh;
                ColumnCell(g, rows[i], i, n, cx, baseY, c, shadow, sh);
            }
            return;
        }
        Cols cc = ColsOf(rows, 0, 1);
        for (int i = 0; i < n; i++) {
            float baseY = y0 + ch + i * rh;
            if (i > 0 && Sep == 2 && !shadow) using (var pen = new Pen(SepColor(), 1f)) { float ly = (float)Math.Round(baseY - (rh + ch) / 2f); /* halfway between the last baseline and this cap top, on a whole pixel */ g.DrawLine(pen, x0, ly, x0 + cs.Width, ly); }
            if (EA == 1) {   // centred: each row as one unit in the middle
                Row r = rows[i]; float lw = LabW(r);
                Cell(g, r, i, n, x0 + (float)Math.Round((cs.Width - CellW(r)) / 2), baseY, lw, lw > 0 ? LGap : 0, NumW(r), false, shadow, sh);
            } else ColumnCell(g, rows[i], i, n, x0, baseY, cc, shadow, sh);
        }
    }
    // one row in columns: numbers right-aligned in their column (digits stay put while they change), units after;
    // right alignment also pushes the labels against the numbers
    void ColumnCell(Graphics g, Row r, int i, int n, float x, float baseY, Cols c, bool shadow, Color sh) {
        Cell(g, r, i, n, x, baseY, c.Lw, c.Gap, c.Nw, EA == 2, shadow, sh);
    }
    void Cell(Graphics g, Row r, int i, int n, float x, float baseY, float lw, float gap, float nw, bool labRight, bool shadow, Color sh) {
        float own = LabW(r);
        float lx = labRight ? x + lw - own : x;
        if (own > 0) {
            if (Labels == 2) Icon(g, r.Id, lx, baseY, IconW, shadow ? sh : IconColor());
            else Text(g, r.L, FLab, shadow ? sh : LabColor(), lx, baseY, false, TrackL);
        }
        float vx = x + lw + gap;
        Text(g, r.V, FVal, shadow ? sh : ValColor(i, n, r), vx + nw - NumW(r), baseY, true, TrackV);
        string u = UnitS(r);
        if (u.Length > 0) Text(g, u, UnitFontOf(r), shadow ? sh : UnitColor(i, n, r), vx + nw + UGap(r), baseY, false, Units == 1 && !r.Hint ? TrackV : 0);
    }
    void SepFlow(Graphics g, float cx, float baseY, float ch) {
        if (Sep == 1) {
            float rr = Math.Max(1.1f, 1.4f * K);
            using (var b = new SolidBrush(ColorMode.Fade(Neutral, 0.42f * alpha / 100f))) g.FillEllipse(b, cx - rr, baseY - ch / 2f - rr, 2 * rr, 2 * rr);
        } else using (var pen = new Pen(SepColor(), 1f)) { float lx = (float)Math.Round(cx); g.DrawLine(pen, lx, baseY - ch, lx, baseY); }
    }
    static void Text(Graphics g, string s, Font f, Color c, float x, float baseY, bool tab, float track) {
        if (c.A == 0 || string.IsNullOrEmpty(s)) return;
        using (var b = new SolidBrush(c)) CrispText.Draw(g, s, f, b, (float)Math.Round(x), baseY, tab, track);
    }
    // Small line icons (icon labels): drawn in a square 'size' wide whose bottom sits on the baseline.
    public static void Icon(Graphics g, string id, float x, float baseY, float size, Color c) {
        if (c.A == 0) return;
        float s = size, t = (float)Math.Round(baseY) - s, w = Math.Max(1.2f, s * 0.11f);
        var st = g.Save(); g.SmoothingMode = SmoothingMode.AntiAlias;
        using (var pen = new Pen(c, w)) using (var br = new SolidBrush(c)) {
            pen.StartCap = LineCap.Round; pen.EndCap = LineCap.Round; pen.LineJoin = LineJoin.Round;
            Func<float, float, PointF> P = (px, py) => new PointF(x + px * s, t + py * s);
            switch (id) {
                case "cpu":
                    g.DrawRectangle(pen, x + 0.22f * s, t + 0.22f * s, 0.56f * s, 0.56f * s);
                    g.FillRectangle(br, x + 0.40f * s, t + 0.40f * s, 0.20f * s, 0.20f * s);
                    foreach (float k in new float[] { 0.38f, 0.62f }) {
                        g.DrawLine(pen, P(k, 0.04f), P(k, 0.16f)); g.DrawLine(pen, P(k, 0.84f), P(k, 0.96f));
                        g.DrawLine(pen, P(0.04f, k), P(0.16f, k)); g.DrawLine(pen, P(0.84f, k), P(0.96f, k));
                    }
                    break;
                case "gpu":
                case "vram":
                    g.DrawRectangle(pen, x + 0.06f * s, t + 0.24f * s, 0.88f * s, 0.52f * s);
                    if (id == "gpu") g.DrawEllipse(pen, x + 0.20f * s, t + 0.33f * s, 0.34f * s, 0.34f * s);
                    else for (int k = 0; k < 3; k++) g.FillRectangle(br, x + (0.18f + k * 0.24f) * s, t + 0.38f * s, 0.15f * s, 0.24f * s);
                    g.DrawLine(pen, P(0.22f, 0.76f), P(0.22f, 0.9f));
                    break;
                case "ram":
                    g.DrawRectangle(pen, x + 0.06f * s, t + 0.30f * s, 0.88f * s, 0.40f * s);
                    for (int k = 0; k < 4; k++) g.DrawLine(pen, P(0.22f + k * 0.19f, 0.70f), P(0.22f + k * 0.19f, 0.88f));
                    break;
                case "fps":
                    g.DrawArc(pen, x + 0.08f * s, t + 0.18f * s, 0.84f * s, 0.84f * s, 180, 180);
                    g.DrawLine(pen, P(0.5f, 0.6f), P(0.76f, 0.34f));
                    g.FillEllipse(br, x + 0.42f * s, t + 0.52f * s, 0.16f * s, 0.16f * s);
                    break;
                case "low":
                    g.DrawLine(pen, P(0.5f, 0.1f), P(0.5f, 0.66f)); g.DrawLines(pen, new PointF[] { P(0.26f, 0.44f), P(0.5f, 0.68f), P(0.74f, 0.44f) });
                    g.DrawLine(pen, P(0.16f, 0.9f), P(0.84f, 0.9f));
                    break;
                case "frametime":
                case "clock":
                    g.DrawEllipse(pen, x + 0.12f * s, t + (id == "clock" ? 0.1f : 0.18f) * s, 0.76f * s, 0.76f * s);
                    { float cy = id == "clock" ? 0.48f : 0.56f; g.DrawLine(pen, P(0.5f, cy), P(0.5f, cy - 0.24f)); g.DrawLine(pen, P(0.5f, cy), P(0.68f, cy)); }
                    if (id == "frametime") g.DrawLine(pen, P(0.4f, 0.06f), P(0.6f, 0.06f));
                    break;
                case "gputemp":
                    g.DrawLine(pen, P(0.5f, 0.12f), P(0.5f, 0.62f));
                    g.DrawEllipse(pen, x + 0.32f * s, t + 0.6f * s, 0.36f * s, 0.36f * s);
                    g.DrawLine(pen, P(0.64f, 0.24f), P(0.78f, 0.24f)); g.DrawLine(pen, P(0.64f, 0.42f), P(0.78f, 0.42f));
                    break;
                case "ping":
                    for (int k = 0; k < 3; k++) g.FillRectangle(br, x + (0.12f + k * 0.28f) * s, t + (0.62f - k * 0.26f) * s, 0.18f * s, (0.32f + k * 0.26f) * s);
                    break;
                case "jitter":
                    g.DrawLines(pen, new PointF[] { P(0.04f, 0.6f), P(0.22f, 0.3f), P(0.4f, 0.78f), P(0.6f, 0.2f), P(0.78f, 0.7f), P(0.96f, 0.42f) });
                    break;
                case "loss":
                    g.DrawEllipse(pen, x + 0.12f * s, t + 0.12f * s, 0.76f * s, 0.76f * s);
                    g.DrawLine(pen, P(0.24f, 0.76f), P(0.76f, 0.24f));
                    break;
                case "down":
                case "up": {
                    bool dn = id == "down";
                    g.DrawLine(pen, P(0.5f, 0.1f), P(0.5f, 0.9f));
                    if (dn) g.DrawLines(pen, new PointF[] { P(0.22f, 0.62f), P(0.5f, 0.9f), P(0.78f, 0.62f) });
                    else g.DrawLines(pen, new PointF[] { P(0.22f, 0.38f), P(0.5f, 0.1f), P(0.78f, 0.38f) });
                    break;
                }
                case "session":
                    g.DrawLine(pen, P(0.2f, 0.08f), P(0.8f, 0.08f)); g.DrawLine(pen, P(0.2f, 0.92f), P(0.8f, 0.92f));
                    g.DrawLines(pen, new PointF[] { P(0.28f, 0.08f), P(0.72f, 0.92f) }); g.DrawLines(pen, new PointF[] { P(0.72f, 0.08f), P(0.28f, 0.92f) });
                    break;
                default:
                    g.FillEllipse(br, x + 0.35f * s, t + 0.35f * s, 0.3f * s, 0.3f * s);
                    break;
            }
        }
        g.Restore(st);
    }
    public void Draw(Graphics g, float x, float y) { using (var b = Picture()) g.DrawImage(b, x, y, b.Width, b.Height); }
    public string Signature() { lock (gate) { return SignatureCore(); } }
    string SignatureCore() {
        var sb = new System.Text.StringBuilder(); sb.Append(Style); sb.Append(':');
        foreach (Row r in Rows()) { sb.Append(r.L); sb.Append(r.V); sb.Append(r.Tone); sb.Append('|'); }
        return sb.ToString();
    }
}

// Live numbers for the stats windows (pulled by PerfOverlay / PerfPreview on their own refresh timer, only while shown):
// load and memory from PerfSampler, network from NetSampler, FPS / frame time pushed here by src\app\PerfPage.ps1.
public static class StatsFeed {
    public static double Fps = -1, Low = -1, FrameMs = -1;
    public static string FpsHint = "";
    public static long SessionStart;             // UTC ticks when the session timer started, 0 = unknown
    public static string Host = "1.1.1.1";
    public static void Fill(PerfRenderer r) {
        double[] v = PerfSampler.Sample(); r.Cpu = v[0]; r.RamPct = v[1]; r.Gpu = v[2];
        r.RamGb = PerfSampler.RamUsedGb();
        if (r.ShowVram) r.VramGb = PerfSampler.VramGb();
        if (r.ShowGpuTemp) r.GpuTemp = PerfSampler.GpuTempC();
        if (r.ShowDown || r.ShowUp) { double[] n = PerfSampler.NetRate(); r.NetDown = n[0]; r.NetUp = n[1]; }
        if (r.NetOn) { double[] p = NetSampler.Sample(Host); r.Ping = p[0]; r.Jitter = p[1]; r.Loss = p[2]; }
        r.FpsHint = FpsHint; r.Fps = Fps; r.Low = Fps >= 0 ? Low : -1; r.Frame = Fps >= 0 ? FrameMs : -1;
        r.SessionSecs = SessionStart > 0 ? Math.Max(0, (DateTime.UtcNow.Ticks - SessionStart) / 1e7) : -1;
    }
}

public class PerfOverlay : OverlayForm, IOverlayTick {
    [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int i);
    [DllImport("user32.dll")] static extern int SetWindowLong(IntPtr h, int i, int v);
    public PerfRenderer R = new PerfRenderer();
    public int PermX = 0, PermY = 0;             // per mille of the free room on the primary screen
    // Corner placement (-1 = free, per mille): 0 top left, 1 top right, 2 bottom left, 3 bottom right, OffX / OffY px
    // from those edges of the working area. A drag ends anchored to the nearest corner.
    public int Corner = -1, OffX = 16, OffY = 16;
    // Live: numbers pulled from StatsFeed every RefreshMs while shown (no timer at all while hidden).
    public bool Live; public int RefreshMs = 1000;
    Timer liveT;
    public event EventHandler PositionCommitted;
    public long Renders;                         // frames pushed (soak test)
    bool edit, drag; Point pos, grab; double lastR; string lastSig = ""; Size lastBox;
    const int M = 2;

    public PerfOverlay() {
        FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual; TopMost = true;
        Size = Box;
    }
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams {
        get { var p = base.CreateParams; p.ExStyle |= 0x80000 | 0x80 | 0x8 | 0x08000000; if (!edit) p.ExStyle |= 0x20; return p; }   // layered, toolwindow, topmost, noactivate (+ click-through)
    }
    public Size Box { get { Size s = R.PixelSize; return new Size(s.Width + 2 * M, s.Height + 2 * M); } }
    Rectangle Scr { get { return ScreenFit.Primary; } }   // working area of the primary monitor
    public static int AlignFor(int permX) { return permX < 334 ? 0 : (permX > 666 ? 2 : 1); }
    public static int AlignForAnchor(int anchor, int permX) { return anchor >= 0 && anchor <= 3 ? ((anchor & 1) == 1 ? 2 : 0) : AlignFor(permX); }
    public static Point AnchorAt(Rectangle area, Size box, int anchor, int ox, int oy) {
        int x = (anchor & 1) == 1 ? area.Right - box.Width - ox : area.X + ox;
        int y = anchor >= 2 ? area.Bottom - box.Height - oy : area.Y + oy;
        return ScreenFit.Clamp(new Point(x, y), box, area);
    }
    // Nearest corner of a box placed at p, and its distance from those two edges.
    public static void ToAnchor(Rectangle area, Size box, Point p, out int anchor, out int ox, out int oy) {
        bool right = p.X + box.Width / 2 > area.X + area.Width / 2, bottom = p.Y + box.Height / 2 > area.Y + area.Height / 2;
        anchor = (bottom ? 2 : 0) + (right ? 1 : 0);
        ox = Math.Max(0, right ? area.Right - box.Width - p.X : p.X - area.X);
        oy = Math.Max(0, bottom ? area.Bottom - box.Height - p.Y : p.Y - area.Y);
    }
    Point Target(Size b) { return Corner >= 0 && Corner <= 3 ? AnchorAt(Scr, b, Corner, OffX, OffY) : ScreenFit.At(Scr, b, PermX, PermY); }
    public void SyncLive() {
        if (OverlayThread.Hop(delegate { SyncLive(); })) return;
        bool on = Live && Visible && !IsDisposed && IsHandleCreated;
        if (on) {
            if (liveT == null) { liveT = new Timer(); liveT.Tick += delegate { LiveTick(); }; }
            int ms = Math.Max(250, Math.Min(2000, RefreshMs));
            PerfSampler.IntervalMs = ms;
            if (liveT.Interval != ms) liveT.Interval = ms;
            if (!liveT.Enabled) liveT.Start();
        } else if (liveT != null && liveT.Enabled) liveT.Stop();
    }
    void LiveTick() {
        if (!Visible || IsDisposed) { SyncLive(); return; }
        StatsFeed.Fill(R);
        if (R.Signature() != lastSig) Render();
    }

    // ---------- older API (kept for callers and tests) ----------
    public void SetValues(double c, double g, double r) { R.Cpu = c; R.Gpu = g; R.RamPct = r; Refresh2(); }   // (Refresh2 hops to the overlay thread)
    // Real FPS (from the ETW helper). f < 0 = unknown: the FPS rows are hidden, never a fake value.
    public void SetFps(double f, double low) {
        if (double.IsNaN(f) || double.IsInfinity(f) || f > 100000) f = -1;
        if (double.IsNaN(low) || double.IsInfinity(low) || f < 0) low = -1;
        if (f == R.Fps && low == R.Low) return;
        R.Fps = f; R.Low = low; Refresh2();   // the numbers are plain values read by the next frame; the redraw hops
    }
    public double Fps { get { return R.Fps; } }
    public int OverlayHeight { get { return R.PixelSize.Height; } }
    public void SetLook(string color, int sc, int al) { R.SetLook(color, sc, al); SyncTick(); Refresh2(); }   // (both hop)
    public Bitmap Snapshot(double clock) { double c = R.Clock; R.Clock = clock; try { return R.Picture(); } finally { R.Clock = c; } }
    void Refresh2() { if (Visible && IsHandleCreated) Render(); }   // Render hops to the overlay thread

    public bool EditMode {
        get { return edit; }
        set {
            if (OverlayThread.Hop(delegate { EditMode = value; })) return;
            edit = value;
            if (IsHandleCreated) { int ex = GetWindowLong(Handle, -20); ex = value ? (ex & ~0x20) : (ex | 0x20); SetWindowLong(Handle, -20, ex); }
            Cursor = value ? Cursors.SizeAll : Cursors.Default;
            if (!value) drag = false;
            Render();
        }
    }
    protected override void ScreenChanged() { if (!drag) Place(); }
    public void Place() {
        if (OverlayThread.Hop(delegate { Place(); })) return;
        Rectangle scr = Scr;
        PermX = Math.Max(0, Math.Min(1000, PermX)); PermY = Math.Max(0, Math.Min(1000, PermY));
        R.Align = AlignForAnchor(Corner, PermX);
        Size b = Box;
        pos = Target(b); lastBox = b;
        Render();
        SyncLive();
    }
    public void SyncTick() { if (OverlayThread.Hop(delegate { SyncTick(); })) return; if (Visible && !IsDisposed && R.Animated && !Th.LowFx) OverlayTicker.Add(this); else OverlayTicker.Remove(this); }
    public void OverlayTick(double dt) { if (!Visible || IsDisposed) { OverlayTicker.Remove(this); return; } if (ColorMode.Clock - lastR > 1.0 / 30) Render(); }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); SyncTick(); SyncLive(); }

    public void SaveSnapshot(string path) { using (var b = Compose()) b.Save(path, ImageFormat.Png); }
    public Bitmap Composed() { return Compose(); }
    Bitmap Compose() {
        Size b = Box;
        var bmp = new Bitmap(b.Width, b.Height, PixelFormat.Format32bppPArgb);
        using (var g = Graphics.FromImage(bmp)) {
            g.Clear(Color.Transparent); g.SmoothingMode = SmoothingMode.AntiAlias;
            if (edit) {
                // only while moving it: a faint frame so there is something to grab
                using (var p = Th.Round(new RectangleF(1.5f, 1.5f, b.Width - 3, b.Height - 3), 12)) {
                    using (var bb = new SolidBrush(Color.FromArgb(90, 0, 0, 0))) g.FillPath(bb, p);
                    using (var pen = new Pen(Color.FromArgb(220, 255, 255, 255), 1.5f)) { pen.DashStyle = DashStyle.Dash; g.DrawPath(pen, p); }
                }
            }
            R.Draw(g, M, M);
        }
        return bmp;
    }
    public void Render() {
        if (OverlayThread.Hop(delegate { Render(); })) return;
        if (!IsHandleCreated || IsDisposed || !Visible) return;
        lastR = ColorMode.Clock; lastSig = R.Signature();
        Size b = Box;
        RefitCore();
        if (Size != b) Size = b;
        using (var bmp = Compose()) LayeredWin.Push(Handle, bmp, pos, 255);
        Renders++; OverlayThread.Frame();
    }
    // The numbers got wider / taller (FPS appears, RAM 9.9 -> 10.0 GB, size change): keep the anchor and stay on screen.
    public Point Refit() { return OverlayThread.Hop<Point>(delegate { return RefitCore(); }, pos); }
    Point RefitCore() { Size b = Box; if (b != lastBox && !drag) { pos = Target(b); lastBox = b; } return pos; }
    public Point Spot { get { return pos; } }
    public string LastSignature { get { return lastSig; } }
    protected override void OnShown(EventArgs e) { base.OnShown(e); Place(); }
    // (streamer mode: OverlayForm.OnHandleCreated guards the window on the overlay thread)
    protected override void WndProc(ref Message m) { if (m.Msg == 0x21) { m.Result = (IntPtr)3; return; } base.WndProc(ref m); }   // never activated by a click
    protected override void OnMouseDown(MouseEventArgs e) {
        if (edit && e.Button == MouseButtons.Left) { drag = true; grab = new Point(Cursor.Position.X - pos.X, Cursor.Position.Y - pos.Y); Capture = true; }
        base.OnMouseDown(e);
    }
    protected override void OnMouseMove(MouseEventArgs e) {
        if (drag) {
            Rectangle scr = Scr; Size b = Box;
            pos = ScreenFit.Clamp(new Point(Cursor.Position.X - grab.X, Cursor.Position.Y - grab.Y), b, scr);
            Render();
        }
        base.OnMouseMove(e);
    }
    protected override void OnMouseUp(MouseEventArgs e) {
        if (drag) {
            drag = false; Capture = false;
            Rectangle scr = Scr; Size b = Box;
            ScreenFit.ToPerm(scr, b, pos, out PermX, out PermY);
            if (Corner >= 0) ToAnchor(scr, b, pos, out Corner, out OffX, out OffY);
            R.Align = AlignForAnchor(Corner, PermX); Render();
            OverlayThread.Raise(PositionCommitted, this);   // PowerShell handlers run on the main thread
        }
        base.OnMouseUp(e);
    }
    protected override void Dispose(bool disposing) {
        if (disposing && OverlayThread.Hop(delegate { Dispose(true); })) return;   // the timers belong to the overlay thread
        if (disposing) { OverlayTicker.Remove(this); if (liveT != null) { liveT.Stop(); liveT.Dispose(); liveT = null; } }
        base.Dispose(disposing);
    }
}

// Live preview on a page: the numbers over a busy game-like picture, placed like on the screen.
// Plain = no picture: the numbers in a row on the card (live readout).
// MaxScale: biggest drawing scale (1 = the real pixels, crisp). Corner / OffX / OffY: like PerfOverlay (offsets scaled to
// the preview). Live: pulls StatsFeed every RefreshMs while shown on a visible window (no timer otherwise).
public class PerfPreview : Control, IOverlayTick {
    public PerfRenderer R = new PerfRenderer();
    public int PermX = 0, PermY = 0;
    public int Corner = -1, OffX = 16, OffY = 16;
    public float MaxScale = 0.62f;
    public bool Plain;
    public bool Live; public int RefreshMs = 1000;
    bool sub; Timer liveT; string lastSig = "";
    public PerfPreview() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        Size = new Size(328, 160); ShotButton.Attach(this);
    }
    bool OnScreen { get { if (!IsHandleCreated || !Visible || IsDisposed) return false; Form f = FindForm(); return f != null && f.Visible && f.WindowState != FormWindowState.Minimized; } }
    public void SyncTick() {
        bool rb = IsHandleCreated && Visible && !IsDisposed && R.Animated && !Th.LowFx;
        if (rb && !sub) { OverlayTicker.Add(this); sub = true; } else if (!rb && sub) { OverlayTicker.Remove(this); sub = false; }
        SyncLive();
    }
    public void SyncLive() {
        bool on = Live && OnScreen;
        if (on) {
            if (liveT == null) { liveT = new Timer(); liveT.Tick += delegate { LiveTick(); }; }
            int ms = Math.Max(250, Math.Min(2000, RefreshMs));
            if (liveT.Interval != ms) liveT.Interval = ms;
            if (!liveT.Enabled) liveT.Start();
        } else if (liveT != null && liveT.Enabled) liveT.Stop();
    }
    void LiveTick() {
        if (!OnScreen) { SyncLive(); return; }
        StatsFeed.Fill(R);
        string s = R.Signature();
        if (s != lastSig) { lastSig = s; Invalidate(); }
    }
    public void OverlayTick(double dt) { if (!Visible || IsDisposed) { SyncTick(); return; } Invalidate(); }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); SyncTick(); }
    protected override void OnHandleDestroyed(EventArgs e) { if (sub) { OverlayTicker.Remove(this); sub = false; } if (liveT != null) liveT.Stop(); base.OnHandleDestroyed(e); }
    protected override void Dispose(bool disposing) { if (disposing && liveT != null) { liveT.Stop(); liveT.Dispose(); liveT = null; } base.Dispose(disposing); }
    // Where the picture goes in a w x h preview (also used by tests): like on the screen, offsets scaled to the preview.
    public static PointF Spot(int w, int h, SizeF pic, int anchor, int ox, int oy, int permX, int permY) {
        Rectangle scr = ScreenFit.Primary;
        float k = scr.Width > 0 ? (w - 8f) / scr.Width : 0.2f;
        float x, y;
        if (anchor >= 0 && anchor <= 3) {
            x = (anchor & 1) == 1 ? w - 4 - pic.Width - ox * k : 4 + ox * k;
            y = anchor >= 2 ? h - 4 - pic.Height - oy * k : 4 + oy * k;
        } else {
            x = 4 + (w - 8 - pic.Width) * Math.Max(0, Math.Min(1000, permX)) / 1000f;
            y = 4 + (h - 8 - pic.Height) * Math.Max(0, Math.Min(1000, permY)) / 1000f;
        }
        x = Math.Max(4, Math.Min(w - 4 - pic.Width, x)); y = Math.Max(4, Math.Min(h - 4 - pic.Height, y));
        return new PointF(x, y);
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); g.Clear(Th.BgOf(this));
        if (Plain) {
            using (var pic = R.Picture()) {
                float sc = Math.Min(1f, Math.Min((Width + 20f) / pic.Width, (Height + 20f) / pic.Height));
                g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.DrawImage(pic, -6 * sc, (Height - pic.Height * sc) / 2f, pic.Width * sc, pic.Height * sc);
            }
            return;
        }
        R.Align = PerfOverlay.AlignForAnchor(Corner, PermX);
        using (var path = Th.Round(new RectangleF(0.5f, 0.5f, Width - 1, Height - 1), 10)) {
            var old = g.Clip; g.SetClip(path, CombineMode.Replace);
            ScreenPic.PaintScreen(g, new Rectangle(0, 0, Width, Height), InputPreview.Surface);
            using (var pic = R.Picture()) {
                float sc = Math.Min(MaxScale, Math.Min((Width - 12f) / pic.Width, (Height - 12f) / pic.Height));
                float w = pic.Width * sc, h = pic.Height * sc;
                PointF p = Spot(Width, Height, new SizeF(w, h), Corner, OffX, OffY, PermX, PermY);
                if (sc >= 0.999f) {   // real pixels: no resampling, crisp like on the screen
                    g.InterpolationMode = InterpolationMode.NearestNeighbor; g.PixelOffsetMode = PixelOffsetMode.Half;
                    g.DrawImage(pic, new Rectangle((int)Math.Round(p.X), (int)Math.Round(p.Y), pic.Width, pic.Height));
                } else {
                    g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                    g.DrawImage(pic, p.X, p.Y, w, h);
                }
            }
            g.Clip = old;
            Th.Hq(g);
            using (var pen = new Pen(Th.Line)) g.DrawPath(pen, path);
        }
    }
}
