// Colour effects shared by every colour slot (input overlays, performance monitor, session overlay...).
// A slot value is either "#RRGGBB" or an effect spec (one string, safe in settings / profiles / share codes):
//   fx:<flags>:<dir>:<gradientSpeed>:<cycleSpeed>:<stops>:<cycle colours>
//   flags  : any of g (gradient), f (flow), c (cycle), s (full spectrum gradient), "-" = none
//   dir    : 0 horizontal, 1 vertical, 2 diagonal          speeds : 1..10
//   stops  : 2..4 RRGGBB (comma separated)                  cycle  : 2..4 RRGGBB
// GRADIENT = spatial gradient across the element (optionally flowing), CYCLE = the element fades between colours
// over time. Both on = a gradient whose stops each fade through the cycle colours.
// Old value "rainbow" = the Rainbow preset (full spectrum gradient, flowing). Efficiency mode (Th.LowFx): animated
// effects are drawn still with their first colour.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Globalization;
using System.Windows.Forms;

public sealed class ColorFx {
    public const int MaxStops = 4, MaxCycle = 4, MaxLen = 200;
    public bool Gradient, Flow, Cycle, Spectrum;
    public int Dir, GSpeed = 4, CSpeed = 4;
    public Color[] Stops, Cols;

    public static readonly string[] PresetNames = { "Rainbow", "Sunset", "Ocean", "Neon", "Ember", "Mono" };   // i18n: keys#fx
    static readonly string[] PresetSpecs = {
        "fx:gfs:0:4:4:FF2D2D,FFFF2D,2DFF2D,2D2DFF:FF2D2D,2D2DFF",
        "fx:gf:0:4:4:FF8A00,FF2E88:FF8A00,FF2E88",
        "fx:gf:0:4:4:1E6BFF,00E0FF:1E6BFF,00E0FF",
        "fx:gf:0:4:4:FF2BD6,00F0FF:FF2BD6,00F0FF",
        "fx:gf:0:4:4:FF2A00,FFD400:FF2A00,FFD400",
        "fx:g:0:4:4:FFFFFF,8A8A94:FFFFFF,8A8A94" };
    static readonly string DefStops = "FF8A00,FF2E88", DefCycle = "00D9FF,FF3B5C";
    public static string RainbowSpec { get { return PresetSpecs[0]; } }
    public static string PresetSpec(int i) { return PresetSpecs[Math.Max(0, Math.Min(PresetSpecs.Length - 1, i))]; }
    public static int PresetCount { get { return PresetSpecs.Length; } }
    // Old "rainbow" value: same preset, its old speed slider becomes the flow speed.
    public static string LegacyRainbow(int speed) { return "fx:gfs:0:" + Math.Max(1, Math.Min(10, speed)) + ":4:FF2D2D,FFFF2D,2DFF2D,2D2DFF:FF2D2D,2D2DFF"; }

    public static bool IsFx(string s) { return s != null && s.Trim().StartsWith("fx:", StringComparison.OrdinalIgnoreCase); }
    public static bool IsRainbowWord(string s) { return s != null && string.Equals(s.Trim(), "rainbow", StringComparison.OrdinalIgnoreCase); }

    // Tolerant, strict parse: null if not an effect / malformed; numbers clamped, bad colours dropped, short lists -> defaults.
    public static ColorFx Parse(string s) {
        if (s == null) return null;
        s = s.Trim();
        if (s.Length > MaxLen) return null;
        if (IsRainbowWord(s)) s = RainbowSpec;
        if (!IsFx(s)) return null;
        string[] f = s.Substring(3).Split(':');
        if (f.Length != 6) return null;
        var fx = new ColorFx();
        string fl = f[0].ToLowerInvariant();
        fx.Gradient = fl.IndexOf('g') >= 0; fx.Flow = fl.IndexOf('f') >= 0; fx.Cycle = fl.IndexOf('c') >= 0; fx.Spectrum = fl.IndexOf('s') >= 0;
        fx.Dir = Int(f[1], 0, 2, 0); fx.GSpeed = Int(f[2], 1, 10, 4); fx.CSpeed = Int(f[3], 1, 10, 4);
        fx.Stops = ColList(f[4], MaxStops, DefStops); fx.Cols = ColList(f[5], MaxCycle, DefCycle);
        return fx;
    }
    public static string Normalize(string s) { ColorFx f = Parse(s); return f == null ? null : f.ToSpec(); }
    static int Int(string s, int min, int max, int def) {
        double d;
        if (!double.TryParse(s, NumberStyles.Float, CultureInfo.InvariantCulture, out d) || double.IsNaN(d) || double.IsInfinity(d)) return def;
        return (int)Math.Max(min, Math.Min(max, Math.Round(d)));
    }
    static Color[] ColList(string s, int max, string def) {
        var l = new List<Color>();
        foreach (string part in s.Split(',')) {
            string h = part.Trim().TrimStart('#');
            if (h.Length != 6 || !IsHex(h)) continue;
            int v;
            if (!int.TryParse(h, NumberStyles.HexNumber, CultureInfo.InvariantCulture, out v)) continue;
            l.Add(Color.FromArgb(255, (v >> 16) & 255, (v >> 8) & 255, v & 255));
            if (l.Count >= max) break;
        }
        if (l.Count < 2) return def == null ? new Color[] { Color.White, Color.Gray } : ColList(def, max, null);
        return l.ToArray();
    }
    static bool IsHex(string h) { foreach (char ch in h) if (!((ch >= '0' && ch <= '9') || (ch >= 'a' && ch <= 'f') || (ch >= 'A' && ch <= 'F'))) return false; return true; }
    public static string Hex(Color c) { return string.Format("{0:X2}{1:X2}{2:X2}", c.R, c.G, c.B); }
    public string ToSpec() {
        string fl = (Gradient ? "g" : "") + (Flow ? "f" : "") + (Cycle ? "c" : "") + (Spectrum ? "s" : "");
        if (fl.Length == 0) fl = "-";
        var a = new List<string>(); foreach (Color c in Stops) a.Add(Hex(c));
        var b = new List<string>(); foreach (Color c in Cols) b.Add(Hex(c));
        return "fx:" + fl + ":" + Dir + ":" + GSpeed + ":" + CSpeed + ":" + string.Join(",", a.ToArray()) + ":" + string.Join(",", b.ToArray());
    }
    public ColorFx Clone() { var c = (ColorFx)MemberwiseClone(); c.Stops = (Color[])Stops.Clone(); c.Cols = (Color[])Cols.Clone(); return c; }

    // ----- state -----
    public bool Animated { get { return (Gradient && Flow) || Cycle; } }
    // Drawn as a spatial gradient right now (a still first colour in efficiency mode).
    public bool Spatial { get { return Gradient && !(Th.LowFx && Animated); } }
    public Color First { get { return Gradient ? (Spectrum ? ColorMode.Hue(0) : Stops[0]) : (Cycle ? Cols[0] : Stops[0]); } }

    // ----- math -----
    public static double Rate(int speed) { return 0.03 + Math.Max(1, Math.Min(10, speed)) * 0.05; }
    public static double Frac(double x) { return x - Math.Floor(x); }
    public static double Tri(double x) { return 1 - Math.Abs(2 * Frac(x) - 1); }   // 0 -> 1 -> 0 over one period
    public static Color Lerp(Color a, Color b, double t) {
        if (t <= 0) return a; if (t >= 1) return b;
        return Color.FromArgb((int)Math.Round(a.A + (b.A - a.A) * t), (int)Math.Round(a.R + (b.R - a.R) * t), (int)Math.Round(a.G + (b.G - a.G) * t), (int)Math.Round(a.B + (b.B - a.B) * t));
    }
    public static Color Fade(Color c, double a) { if (a < 0) a = 0; if (a > 1) a = 1; return Color.FromArgb((int)Math.Round(c.A * a), c.R, c.G, c.B); }
    // Stops evenly spaced over 0..1 (clamped).
    public static Color Lin(Color[] st, double x) {
        if (x <= 0) return st[0]; if (x >= 1) return st[st.Length - 1];
        double seg = x * (st.Length - 1); int i = (int)Math.Floor(seg); if (i >= st.Length - 1) i = st.Length - 2;
        return Lerp(st[i], st[i + 1], seg - i);
    }
    // Endless loop through the colours with an eased fade (holds a little on each colour).
    public static Color Loop(Color[] c, double u) {
        int n = c.Length; double x = Frac(u) * n; int i = (int)Math.Floor(x); if (i >= n) i = n - 1;
        double f = x - i; f = f * f * (3 - 2 * f);
        return Lerp(c[i], c[(i + 1) % n], f);
    }
    // Colour at position p (0..1 along the gradient axis) at time t (s). Ignores efficiency mode (see At).
    public Color Eval(double p, double t) {
        double fo = (Gradient && Flow) ? t * Rate(GSpeed) * 2 : 0, tc = Cycle ? t * Rate(CSpeed) : 0;
        if (!Gradient) return Cycle ? Loop(Cols, tc) : Stops[0];
        // full spectrum: a slow turn (speed 1 = about 25 s, speed 4 = about 9 s, speed 10 = about 4 s), never a strobe
        if (Spectrum) return ColorMode.Hue(p - fo * 0.25 + tc * 0.5);
        double x = Flow ? Tri(p * 0.5 - fo * 0.5) : p;
        if (!Cycle) return Lin(Stops, x);
        int n = Stops.Length;
        if (x <= 0) x = 0; if (x >= 1) x = 1;
        double seg = x * (n - 1); int i = (int)Math.Floor(seg); if (i >= n - 1) i = n - 2;
        return Lerp(Loop(Cols, tc + (double)i / n), Loop(Cols, tc + (double)(i + 1) / n), seg - i);
    }
    public Color At(double p, double t) { return (Th.LowFx && Animated) ? First : Eval(p, t); }
}

// ---------- Brushes: gradients across a frame (whole overlay or a text box), sampled for one element ----------
public static class FxPaint {
    // Position (0..1) of point (x, y) along the axis of 'dir' over the frame.
    public static double Proj(int dir, RectangleF fr, double x, double y) {
        double w = Math.Max(1.0, fr.Width), h = Math.Max(1.0, fr.Height);
        if (dir == 1) return (y - fr.Y) / h;
        if (dir == 2) return ((x - fr.X) * w + (y - fr.Y) * h) / (w * w + h * h);
        return (x - fr.X) / w;
    }
    static PointF Pt(int dir, RectangleF fr, double p) {
        double w = Math.Max(1.0, fr.Width), h = Math.Max(1.0, fr.Height);
        if (dir == 1) return new PointF(fr.X, (float)(fr.Y + p * h));
        if (dir == 2) return new PointF((float)(fr.X + p * w), (float)(fr.Y + p * h));
        return new PointF((float)(fr.X + p * w), fr.Y);
    }
    // Brush for 'span' (element bounds) whose colours come from sample(p), p measured over 'frame'.
    public static Brush Make(RectangleF frame, RectangleF span, int dir, bool spatial, Func<double, Color> sample, float alpha) {
        double cx = span.X + span.Width / 2.0, cy = span.Y + span.Height / 2.0;
        if (!spatial) return new SolidBrush(ColorFx.Fade(sample(Proj(dir, frame, cx, cy)), alpha));
        double x0 = span.X - 1, y0 = span.Y - 1, x1 = span.Right + 1, y1 = span.Bottom + 1;
        double a = Proj(dir, frame, x0, y0), b = Proj(dir, frame, x1, y0), c = Proj(dir, frame, x0, y1), d = Proj(dir, frame, x1, y1);
        double pmin = Math.Min(Math.Min(a, b), Math.Min(c, d)), pmax = Math.Max(Math.Max(a, b), Math.Max(c, d));
        if (pmax - pmin < 1e-5) return new SolidBrush(ColorFx.Fade(sample(Proj(dir, frame, cx, cy)), alpha));
        int n = Math.Max(2, Math.Min(16, (int)Math.Ceiling((pmax - pmin) * 24) + 1));
        var cols = new Color[n]; var pos = new float[n];
        for (int k = 0; k < n; k++) { double p = pmin + (pmax - pmin) * k / (n - 1); cols[k] = ColorFx.Fade(sample(p), alpha); pos[k] = k / (float)(n - 1); }
        pos[0] = 0f; pos[n - 1] = 1f;
        PointF p1 = Pt(dir, frame, pmin), p2 = Pt(dir, frame, pmax);
        if (Math.Abs(p1.X - p2.X) < 0.01f && Math.Abs(p1.Y - p2.Y) < 0.01f) return new SolidBrush(cols[0]);
        var br = new LinearGradientBrush(p1, p2, cols[0], cols[n - 1]);
        var cb = new ColorBlend(n); cb.Colors = cols; cb.Positions = pos;
        br.InterpolationColors = cb; br.WrapMode = WrapMode.TileFlipX;
        return br;
    }
    // One slot over a frame (gradient across the frame, element = span).
    public static Brush SlotBrush(ColorSlot s, RectangleF frame, RectangleF span, double clock, float alpha) {
        return Make(frame, span, s.Dir, s.Spatial, delegate(double p) { return s.Sample(p, clock); }, alpha);
    }
    // Two slots mixed (t = 0 -> a, 1 -> b), e.g. a key fading to its pressed colour.
    public static Brush MixBrush(ColorSlot a, ColorSlot b, float t, RectangleF frame, RectangleF span, double clock, float alpha) {
        if (t <= 0.001f) return SlotBrush(a, frame, span, clock, alpha);
        if (t >= 0.999f) return SlotBrush(b, frame, span, clock, alpha);
        ColorSlot dom = t < 0.5f ? a : b, oth = t < 0.5f ? b : a;
        int dir = dom.Spatial ? dom.Dir : oth.Dir; double tt = t;
        return Make(frame, span, dir, a.Spatial || b.Spatial, delegate(double p) { return ColorFx.Lerp(a.Sample(p, clock), b.Sample(p, clock), tt); }, alpha);
    }
    // Tight box of a drawn string (use it as the frame so a single text shows the whole gradient).
    public static RectangleF MeasureText(Graphics g, string text, Font f, RectangleF layout, StringFormat sf) {
        if (string.IsNullOrEmpty(text)) return layout;
        using (var fmt = sf != null ? (StringFormat)sf.Clone() : new StringFormat()) {
            fmt.SetMeasurableCharacterRanges(new CharacterRange[] { new CharacterRange(0, text.Length) });
            Region[] r = g.MeasureCharacterRanges(text, f, layout, fmt);
            if (r.Length == 0) return layout;
            RectangleF b = r[0].GetBounds(g); r[0].Dispose();
            return (b.Width < 1 || b.Height < 1) ? layout : b;
        }
    }
    // Brush for one text: the gradient spans the text itself.
    public static Brush TextBrush(ColorSlot s, Graphics g, string text, Font f, RectangleF layout, StringFormat sf, double clock, float alpha) {
        RectangleF box = MeasureText(g, text, f, layout, sf);
        return SlotBrush(s, box, box, clock, alpha);
    }
}

// ---------- Effects editor (hosted by ColorFxPopup; opened from the "Effects" chip of ModeSwatches) ----------
public class ColorFxEditor : Control, IOverlayTick {
    public const int W = 372, H = 456;
    ColorFx fx;
    public event EventHandler Changed, CloseRequested;
    public bool Picking;              // a colour dialog is open (the popup must not close)
    public double ClockOverride = -1; // screenshots
    TToggle tgGrad = new TToggle(), tgFlow = new TToggle(), tgCycle = new TToggle();
    Segmented seg = new Segmented();
    TSlider slFlow = new TSlider(), slCycle = new TSlider();
    bool loading, subscribed;
    Point mouse = new Point(-1, -1);
    Font fTitle = Th.Semi(11f), fCap = Th.H(7.5f), fSmall = Th.F(8f, FontStyle.Regular), fPre = Th.F(7.5f, FontStyle.Regular), fVal = Th.Semi(9f), fBig = Th.H(17f), fKey = Th.H(11f);
    static readonly Rectangle RClose = new Rectangle(W - 38, 10, 26, 26), RPrev = new Rectangle(18, 44, W - 36, 58);
    const int PreY = 126, PreW = 54, PreH = 26, StopY = 204, CycY = 352, ChipX = 96, Chip = 22, Step = 28;

    public ColorFxEditor() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        BackColor = Th.Card; Size = new Size(W, H); Cursor = Cursors.Default;
        tgGrad.Text = L.T("Gradient"); tgGrad.SetBounds(10, 168, 170, 28);
        seg.Items.Add(L.T("Horizontal")); seg.Items.Add(L.T("Vertical")); seg.Items.Add(L.T("Diagonal")); seg.SetBounds(18, 236, W - 36, 34);
        tgFlow.Text = L.T("Flow"); tgFlow.SetBounds(10, 278, 110, 28);
        slFlow.Minimum = 1; slFlow.Maximum = 10; slFlow.SetBounds(124, 275, W - 124 - 50, 34);
        tgCycle.Text = L.T("Cycle"); tgCycle.SetBounds(10, 318, 170, 28);
        slCycle.Minimum = 1; slCycle.Maximum = 10; slCycle.SetBounds(124, 383, W - 124 - 50, 34);
        Controls.AddRange(new Control[] { tgGrad, seg, tgFlow, slFlow, tgCycle, slCycle });
        tgGrad.CheckedChanged += delegate { if (!loading) { fx.Gradient = tgGrad.Checked; Commit(); } };
        tgFlow.CheckedChanged += delegate { if (!loading) { fx.Flow = tgFlow.Checked; Commit(); } };
        tgCycle.CheckedChanged += delegate { if (!loading) { fx.Cycle = tgCycle.Checked; Commit(); } };
        seg.SelectedChanged += delegate { if (!loading && seg.SelectedIndex >= 0) { fx.Dir = seg.SelectedIndex; Commit(); } };
        slFlow.ValueChanged += delegate { if (!loading) { fx.GSpeed = slFlow.Value; Commit(); } };
        slCycle.ValueChanged += delegate { if (!loading) { fx.CSpeed = slCycle.Value; Commit(); } };
        Value = ColorFx.PresetSpec(1);
    }
    public string Value {
        get { return fx.ToSpec(); }
        set { fx = ColorFx.Parse(value) ?? ColorFx.Parse(ColorFx.PresetSpec(1)); SyncControls(); Invalidate(); }
    }
    public ColorFx Effect { get { return fx; } }
    void SyncControls() {
        loading = true;
        try {
            tgGrad.Checked = fx.Gradient; tgFlow.Checked = fx.Flow; tgCycle.Checked = fx.Cycle;
            seg.SetSelectedSilently(fx.Dir); slFlow.Value = fx.GSpeed; slCycle.Value = fx.CSpeed;
            seg.Enabled = fx.Gradient; tgFlow.Enabled = fx.Gradient; slFlow.Enabled = fx.Gradient && fx.Flow; slCycle.Enabled = fx.Cycle;
        } finally { loading = false; }
        SyncTick();
    }
    void Commit() { SyncControls(); Invalidate(); if (Changed != null) Changed(this, EventArgs.Empty); }

    // ----- animation of the preview (shared overlay clock, only while visible and animated) -----
    void SyncTick() {
        bool want = IsHandleCreated && Visible && !IsDisposed && fx != null && fx.Animated && !Th.LowFx;
        if (want && !subscribed) { OverlayTicker.Add(this); subscribed = true; }
        else if (!want && subscribed) { OverlayTicker.Remove(this); subscribed = false; }
    }
    public void OverlayTick(double dt) { if (!Visible || IsDisposed) { SyncTick(); return; } Invalidate(RPrev); }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); SyncTick(); }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); SyncTick(); }
    protected override void OnHandleDestroyed(EventArgs e) { if (subscribed) { OverlayTicker.Remove(this); subscribed = false; } base.OnHandleDestroyed(e); }

    // ----- hit areas -----
    Rectangle PreRect(int i) { return new Rectangle(18 + i * (PreW + 3), PreY, PreW, PreH); }
    Rectangle ChipRect(int y, int i) { return new Rectangle(ChipX + i * Step, y, Chip, Chip); }
    Rectangle SpectrumRect { get { return new Rectangle(ChipX, StopY, 120, Chip); } }
    // chips of a row: colours, then "+" (if room) and "-" (if more than 2)
    int PlusIndex(Color[] c, int max) { return c.Length < max ? c.Length : -1; }
    int MinusIndex(Color[] c, int max) { return c.Length > 2 ? (c.Length < max ? c.Length + 1 : c.Length) : -1; }

    protected override void OnMouseMove(MouseEventArgs e) { mouse = e.Location; Invalidate(); base.OnMouseMove(e); }
    protected override void OnMouseLeave(EventArgs e) { mouse = new Point(-1, -1); Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseUp(MouseEventArgs e) {
        base.OnMouseUp(e);
        Point p = e.Location;
        if (RClose.Contains(p)) { if (CloseRequested != null) CloseRequested(this, EventArgs.Empty); return; }
        for (int i = 0; i < ColorFx.PresetCount; i++) if (PreRect(i).Contains(p)) { ApplyPreset(i); return; }
        if (fx.Gradient) {
            if (fx.Spectrum) { if (SpectrumRect.Contains(p)) { fx.Spectrum = false; Commit(); } }
            else if (Row(p, e.Button, StopY, true)) return;
        }
        if (fx.Cycle) Row(p, e.Button, CycY, false);
    }
    bool Row(Point p, MouseButtons btn, int y, bool stops) {
        Color[] c = stops ? fx.Stops : fx.Cols; int max = stops ? ColorFx.MaxStops : ColorFx.MaxCycle;
        int n = c.Length + 2;
        for (int i = 0; i < n; i++) {
            if (!ChipRect(y, i).Contains(p)) continue;
            var l = new List<Color>(c);
            if (i < c.Length) {
                if (btn == MouseButtons.Right) { if (l.Count <= 2) return true; l.RemoveAt(i); }
                else { Color? pick = Pick(c[i]); if (pick == null) return true; l[i] = pick.Value; }
            } else if (i == PlusIndex(c, max)) l.Add(Th.Mix(l[l.Count - 1], l[0], 0.5f));
            else if (i == MinusIndex(c, max)) l.RemoveAt(l.Count - 1);
            else return false;
            if (stops) { fx.Stops = l.ToArray(); fx.Spectrum = false; } else fx.Cols = l.ToArray();
            Commit(); return true;
        }
        return false;
    }
    Color? Pick(Color start) {
        Picking = true;
        try {
            object got = ColorPick.Pick(FindForm(), start, null, false);
            return got == null ? null : (Color?)got;
        } finally { Picking = false; }
    }
    // A preset replaces the colours and switches; direction and speeds stay the user's.
    public void ApplyPreset(int i) {
        ColorFx p = ColorFx.Parse(ColorFx.PresetSpec(i));
        p.Dir = fx.Dir; p.GSpeed = fx.GSpeed; p.CSpeed = fx.CSpeed;
        fx = p; Commit();
    }

    // ----- paint -----
    double Clock { get { return ClockOverride >= 0 ? ClockOverride : ColorMode.Clock; } }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Surface(g, this, Th.Card);
        g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
        using (var pen = new Pen(Th.Line)) g.DrawRectangle(pen, 0, 0, Width - 1, Height - 1);
        if (Th.GlassOn) Glass.Edge(g, new RectangleF(0.5f, 0.5f, Width - 1, Height - 1), 0, 1f);
        using (var b = new SolidBrush(Th.Text)) g.DrawString(L.T("Colour effects"), fTitle, b, 16, 13);
        bool hc = RClose.Contains(mouse);
        if (hc) using (var p = Th.Round(RClose, 7)) using (var b = new SolidBrush(Th.Card2)) g.FillPath(b, p);
        using (var pen = new Pen(hc ? Th.Text : Th.Muted, 1.4f)) { float cx = RClose.X + 13, cy = RClose.Y + 13; g.DrawLine(pen, cx - 4.5f, cy - 4.5f, cx + 4.5f, cy + 4.5f); g.DrawLine(pen, cx - 4.5f, cy + 4.5f, cx + 4.5f, cy - 4.5f); }
        PaintPreview(g);
        Cap(g, L.T("Presets"), 18, PreY - 17);
        for (int i = 0; i < ColorFx.PresetCount; i++) PaintPreset(g, i);
        Sep(g, 162);
        // gradient
        if (fx.Spectrum) {
            Cap(g, L.T("Stops"), 26, StopY + 6, fx.Gradient);
            Rectangle r = SpectrumRect;
            using (var p = Th.Round(r, r.Height / 2f)) {
                var cf = ColorFx.Parse(ColorFx.RainbowSpec); cf.Flow = false;
                using (var b = FxPaint.Make(r, r, 0, true, delegate(double q) { return cf.Eval(q, 0); }, fx.Gradient ? 1f : 0.35f)) g.FillPath(b, p);
                if (r.Contains(mouse) && fx.Gradient) using (var pen = new Pen(Th.Text, 1.5f)) g.DrawPath(pen, p);
            }
            using (var b = new SolidBrush(fx.Gradient ? Th.Muted : Th.Line)) g.DrawString(L.T("Click to edit stops"), fSmall, b, r.Right + 8, r.Y + 4);
        } else ChipRow(g, L.T("Stops"), StopY, fx.Stops, ColorFx.MaxStops, fx.Gradient);
        PaintVal(g, slFlow, fx.Gradient && fx.Flow);
        Sep(g, 312);
        ChipRow(g, L.T("Colours"), CycY, fx.Cols, ColorFx.MaxCycle, fx.Cycle);
        Cap(g, L.T("Speed"), 26, 395, fx.Cycle);
        PaintVal(g, slCycle, fx.Cycle);
        string hint;
        if (Th.LowFx && fx.Animated) hint = L.T("Efficiency mode is on: effects are shown still, with their first colour.");
        else if (fx.Gradient && fx.Cycle) hint = L.T("Gradient + Cycle: each stop fades through the cycle colours.");
        else if (fx.Gradient) hint = L.T("Click a colour to change it, right-click to remove it.");
        else if (fx.Cycle) hint = L.T("The whole element fades between the cycle colours.");
        else hint = L.T("Turn on Gradient, Cycle or both.");
        using (var b = new SolidBrush(Th.Muted)) g.DrawString(hint, fSmall, b, new RectangleF(18, 419, W - 36, 36));
    }
    void Cap(Graphics g, string t, float x, float y) { Cap(g, t, x, y, true); }
    void Cap(Graphics g, string t, float x, float y, bool on) { using (var b = new SolidBrush(on ? Th.Muted : Th.Line)) g.DrawString(t, fCap, b, x, y); }
    void Sep(Graphics g, int y) { using (var pen = new Pen(Th.Line)) g.DrawLine(pen, 18, y, W - 18, y); }
    void PaintVal(Graphics g, TSlider s, bool on) {
        using (var b = new SolidBrush(on ? Th.Text : Th.Muted))
            g.DrawString(s.Value.ToString(CultureInfo.InvariantCulture), fVal, b, new RectangleF(s.Right + 4, s.Top, W - s.Right - 18, s.Height), new StringFormat { Alignment = StringAlignment.Far, LineAlignment = StringAlignment.Center });
    }
    void ChipRow(Graphics g, string cap, int y, Color[] c, int max, bool on) {
        Cap(g, cap, 26, y + 6, on);
        int plus = PlusIndex(c, max), minus = MinusIndex(c, max);
        for (int i = 0; i < c.Length + 2; i++) {
            Rectangle r = ChipRect(y, i); bool hov = on && r.Contains(mouse);
            if (i < c.Length) {
                using (var b = new SolidBrush(on ? c[i] : Th.Mix(c[i], Th.Card, 0.65f))) g.FillEllipse(b, r);
                using (var pen = new Pen(Th.N(70, 72, 84))) g.DrawEllipse(pen, r);
            } else if (i == plus || i == minus) {
                using (var pen = new Pen(on ? (hov ? Th.Text : Th.Muted) : Th.Line, 1.2f)) { pen.DashStyle = DashStyle.Dot; g.DrawEllipse(pen, r); }
                using (var pen = new Pen(on ? (hov ? Th.Text : Th.Muted) : Th.Line, 1.6f)) {
                    float cx = r.X + Chip / 2f, cy = r.Y + Chip / 2f;
                    g.DrawLine(pen, cx - 4.5f, cy, cx + 4.5f, cy);
                    if (i == plus) g.DrawLine(pen, cx, cy - 4.5f, cx, cy + 4.5f);
                }
            } else continue;
            if (hov) using (var pen = new Pen(Th.Text, 1.6f)) g.DrawEllipse(pen, r.X - 3, r.Y - 3, r.Width + 6, r.Height + 6);
        }
    }
    void PaintPreset(Graphics g, int i) {
        Rectangle r = PreRect(i);
        ColorFx p = ColorFx.Parse(ColorFx.PresetSpec(i)); p.Flow = false; p.Cycle = false;
        bool sel = fx.ToSpec() == ColorFx.PresetSpec(i) || (fx.Spectrum == p.Spectrum && SameCols(fx.Stops, p.Stops) && SameCols(fx.Cols, p.Cols) && fx.Gradient == p.Gradient);
        using (var path = Th.Round(r, 8)) {
            using (var b = FxPaint.Make(r, r, 0, true, delegate(double q) { return p.Eval(q, 0); }, 1f)) g.FillPath(b, path);
            if (sel || r.Contains(mouse)) using (var ring = Th.Round(new RectangleF(r.X - 2.5f, r.Y - 2.5f, r.Width + 5, r.Height + 5), 10)) using (var pen = new Pen(sel ? Th.Text : Color.FromArgb(150, Th.Text), sel ? 1.8f : 1.2f)) g.DrawPath(pen, ring);
        }
        Color mid = p.Eval(0.5, 0); double lum = (0.299 * mid.R + 0.587 * mid.G + 0.114 * mid.B) / 255.0;
        using (var b = new SolidBrush(lum > 0.62 ? Color.FromArgb(20, 20, 24) : Color.White))
            g.DrawString(L.T(ColorFx.PresetNames[i], "fx"), fPre, b, r, new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap });
    }
    static bool SameCols(Color[] a, Color[] b) { if (a.Length != b.Length) return false; for (int i = 0; i < a.Length; i++) if (a[i].ToArgb() != b[i].ToArgb()) return false; return true; }
    void PaintPreview(Graphics g) {
        Rectangle r = RPrev; double t = Clock;
        using (var p = Th.Round(r, 10)) {
            using (var b = new SolidBrush(Color.FromArgb(8, 8, 10))) g.FillPath(b, p);
            using (var pen = new Pen(Th.Line)) g.DrawPath(pen, p);
        }
        ColorSlot s = new ColorSlot(); s.Fx = fx; s.Fixed = fx.First;
        RectangleF fr = new RectangleF(r.X + 10, r.Y + 8, r.Width - 20, r.Height - 16);
        string[] keys = { "W", "A", "S", "D" };
        float k = 34, kx = fr.X + 2, ky = r.Y + (r.Height - k) / 2f;
        for (int i = 0; i < 4; i++) {
            var kr = new RectangleF(kx + i * (k + 6), ky, k, k);
            using (var path = Th.Round(kr, 6)) {
                using (var b = new SolidBrush(Color.FromArgb(14, 14, 17))) g.FillPath(b, path);
                using (var br = FxPaint.SlotBrush(s, fr, kr, t, 1f)) using (var pen = new Pen(br, 1.6f)) g.DrawPath(pen, path);
            }
            using (var br = FxPaint.SlotBrush(s, fr, kr, t, 1f))
                g.DrawString(keys[i], fKey, br, kr, new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center });
        }
        var tr = new RectangleF(kx + 4 * (k + 6) + 8, r.Y, r.Right - 12 - (kx + 4 * (k + 6) + 8), r.Height);
        using (var br = FxPaint.SlotBrush(s, fr, tr, t, 1f))
            g.DrawString("240 FPS" /*i18n-ok*/, fBig, br, tr, new StringFormat { Alignment = StringAlignment.Far, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap });
    }
    protected override void Dispose(bool disposing) { if (disposing && subscribed) { OverlayTicker.Remove(this); subscribed = false; } base.Dispose(disposing); }
}

// Small floating window holding the editor: changes apply live, closes on click outside / Esc / X.
public class ColorFxPopup : Form {
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); TestShade.Cloak(Handle); }
    static ColorFxPopup cur;
    public ColorFxEditor Editor = new ColorFxEditor();
    Action<string> cb; bool closing;
    public static ColorFxPopup Current { get { return (cur != null && !cur.IsDisposed) ? cur : null; } }
    public ColorFxPopup() {
        FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual;
        BackColor = Th.Card; KeyPreview = true; ClientSize = Editor.Size;
        Editor.Location = Point.Empty; Controls.Add(Editor);
        Editor.Changed += delegate { if (cb != null) cb(Editor.Value); };
        Editor.CloseRequested += delegate { SafeClose(); };
        KeyDown += delegate(object s, KeyEventArgs e) { if (e.KeyCode == Keys.Escape) SafeClose(); };
        Deactivate += delegate { if (!Editor.Picking) SafeClose(); };
    }
    void SafeClose() { if (closing || IsDisposed) return; closing = true; if (IsHandleCreated) BeginInvoke((MethodInvoker)delegate { Close(); }); else Close(); }
    protected override void OnFormClosed(FormClosedEventArgs e) { if (cur == this) cur = null; base.OnFormClosed(e); BeginInvoke((MethodInvoker)delegate { Dispose(); }); }
    // Opens under 'anchor' (above it if there is no room). onChange receives each new spec.
    public static ColorFxPopup Open(Control anchor, string spec, Action<string> onChange) {
        if (Current != null) Current.Close();
        var p = new ColorFxPopup(); p.Editor.Value = spec; p.cb = onChange;
        Form owner = anchor != null ? anchor.FindForm() : null;
        Rectangle wa = anchor != null ? Screen.FromControl(anchor).WorkingArea : Screen.PrimaryScreen.WorkingArea;
        Point sp = anchor != null ? anchor.PointToScreen(new Point(0, anchor.Height + 6)) : new Point(wa.X + 40, wa.Y + 40);
        if (sp.Y + p.Height > wa.Bottom && anchor != null) sp.Y = anchor.PointToScreen(Point.Empty).Y - p.Height - 6;
        sp.X = Math.Max(wa.X + 4, Math.Min(wa.Right - p.Width - 4, sp.X));
        sp.Y = Math.Max(wa.Y + 4, Math.Min(wa.Bottom - p.Height - 4, sp.Y));
        p.Location = sp;
        cur = p;
        if (owner != null) p.Show(owner); else p.Show();
        return p;
    }
}
