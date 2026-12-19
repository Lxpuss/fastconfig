// Home page pieces (src\app\Pages.ps1 Build-HomePage): HomeRow (one line of the "Activate turns on" list) and DropChip (the
// preset chip). The older pieces (preset cards, part rows, setup tiles, tool chips) stay for other pages and tests. Also UiIcons: the small line icons shared by Home and the quick menu (src\ui\QuickMenu.cs).
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;

// Line icons on a 24 px grid (same stroke style as ModuleIcons); unknown kinds fall back to ModuleIcons.
public static class UiIcons {
    static Pen Pn(Color c, float a, float w) { var p = new Pen(Color.FromArgb(Clamp(255 * a), c), w * ModuleIcons.Weight); p.StartCap = p.EndCap = LineCap.Square; p.LineJoin = LineJoin.Bevel; return p; }
    static int Clamp(float v) { return Math.Max(0, Math.Min(255, (int)v)); }
    static void P(Graphics g, string d, Color c, float a, bool fill, float w = 1.7f) {
        using (var gp = SvgPath.Parse(d)) {
            if (fill) using (var b = new SolidBrush(Color.FromArgb(Clamp(255 * a * 0.24f), c))) g.FillPath(b, gp);
            using (var pen = Pn(c, a, w)) g.DrawPath(pen, gp);
        }
    }
    static void Dot(Graphics g, float x, float y, float r, Color c, float a) { using (var b = new SolidBrush(Color.FromArgb(Clamp(255 * a), c))) g.FillEllipse(b, x - r, y - r, 2 * r, 2 * r); }
    static void Ln(Graphics g, float x1, float y1, float x2, float y2, Color c, float a, float w = 1.7f) { using (var pen = Pn(c, a, w)) g.DrawLine(pen, x1, y1, x2, y2); }

    public static void Draw(Graphics g, string kind, RectangleF r, Color c, float alpha) {
        if (g == null) return;
        var st = g.Save();
        g.SmoothingMode = SmoothingMode.AntiAlias; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
        float s = Math.Min(r.Width, r.Height) / 24f;
        g.TranslateTransform(r.X + (r.Width - 24 * s) / 2f, r.Y + (r.Height - 24 * s) / 2f); g.ScaleTransform(s, s);
        bool done = true;
        switch (kind) {
            case "stretch":   // screen with arrows pulling outwards
                P(g, "M4 6.5h16a1.5 1.5 0 0 1 1.5 1.5v8a1.5 1.5 0 0 1-1.5 1.5H4A1.5 1.5 0 0 1 2.5 16V8A1.5 1.5 0 0 1 4 6.5z", c, alpha, true); /*i18n-ok*/
                P(g, "M6.5 12h11M6.5 12l2.2-2.2M6.5 12l2.2 2.2M17.5 12l-2.2-2.2M17.5 12l-2.2 2.2", c, alpha, false, 1.6f); break; /*i18n-ok*/
            case "colours":   // sun
                using (var gp = new GraphicsPath()) { gp.AddEllipse(8f, 8f, 8f, 8f); using (var b = new SolidBrush(Color.FromArgb(Clamp(255 * alpha * 0.14f), c))) g.FillPath(b, gp); using (var pen = Pn(c, alpha, 1.7f)) g.DrawPath(pen, gp); }
                for (int i = 0; i < 8; i++) { double t = i * Math.PI / 4; Ln(g, 12 + (float)Math.Cos(t) * 7f, 12 + (float)Math.Sin(t) * 7f, 12 + (float)Math.Cos(t) * 9.6f, 12 + (float)Math.Sin(t) * 9.6f, c, alpha); }
                break;
            case "graphics":  // sliders
                Ln(g, 4, 7, 20, 7, c, alpha * 0.55f); Ln(g, 4, 12, 20, 12, c, alpha * 0.55f); Ln(g, 4, 17, 20, 17, c, alpha * 0.55f);
                Dot(g, 15, 7, 2.3f, c, alpha); Dot(g, 8, 12, 2.3f, c, alpha); Dot(g, 13, 17, 2.3f, c, alpha); break;
            case "launch":    // play
                P(g, "M8 5.6v12.8a.8.8 0 0 0 1.2.7l10.2-6.4a.8.8 0 0 0 0-1.4L9.2 4.9A.8.8 0 0 0 8 5.6z", c, alpha, true); break; /*i18n-ok*/
            case "account":   // person
                using (var gp = new GraphicsPath()) { gp.AddEllipse(8.4f, 3.8f, 7.2f, 7.2f); using (var pen = Pn(c, alpha, 1.7f)) g.DrawPath(pen, gp); }
                P(g, "M4.6 20.2a7.4 7.4 0 0 1 14.8 0", c, alpha, false); break; /*i18n-ok*/
            case "bolt":      // Tryhard mode
                P(g, "M13.2 2.8L5.6 13.4h5.6l-1 7.8 7.6-10.6h-5.6z", c, alpha, true); break; /*i18n-ok*/
            case "clock":
                using (var gp = new GraphicsPath()) { gp.AddEllipse(3.4f, 3.4f, 17.2f, 17.2f); using (var b = new SolidBrush(Color.FromArgb(Clamp(255 * alpha * 0.14f), c))) g.FillPath(b, gp); using (var pen = Pn(c, alpha, 1.7f)) g.DrawPath(pen, gp); }
                P(g, "M12 7.4V12l3 2", c, alpha, false); break; /*i18n-ok*/
            case "contrast":
                using (var gp = new GraphicsPath()) { gp.AddEllipse(3.6f, 3.6f, 16.8f, 16.8f); using (var pen = Pn(c, alpha, 1.7f)) g.DrawPath(pen, gp); }
                using (var gp = new GraphicsPath()) { gp.AddPie(3.6f, 3.6f, 16.8f, 16.8f, 90, 180); using (var b = new SolidBrush(Color.FromArgb(Clamp(255 * alpha), c))) g.FillPath(b, gp); }
                break;
            case "gamma":     // curve
                P(g, "M4 20C9 20 12 14 13 10S16.5 4 20 4", c, alpha, false); Ln(g, 4, 20, 20, 20, c, alpha * 0.45f, 1.4f); Ln(g, 4, 20, 4, 4, c, alpha * 0.45f, 1.4f); break; /*i18n-ok*/
            case "more":
                Dot(g, 6, 12, 1.8f, c, alpha); Dot(g, 12, 12, 1.8f, c, alpha); Dot(g, 18, 12, 1.8f, c, alpha); break;
            case "back":
                P(g, "M19 12H5.5M11 6l-6 6 6 6", c, alpha, false, 1.8f); break; /*i18n-ok*/
            case "undo":      // counter-clockwise arrow (Back to normal)
                using (var gp = new GraphicsPath()) { gp.AddArc(4.5f, 4.5f, 15f, 15f, 200, 290); using (var pen = Pn(c, alpha, 1.9f)) g.DrawPath(pen, gp); }
                P(g, "M3.6 5.2v4.6h4.6", c, alpha, false, 1.9f); break; /*i18n-ok*/
            case "layers":    // presets
                P(g, "M12 3.6l8.6 4.4L12 12.4 3.4 8z", c, alpha, true); /*i18n-ok*/
                P(g, "M3.4 12.2L12 16.6l8.6-4.4M3.4 16.2L12 20.6l8.6-4.4", c, alpha, false); break; /*i18n-ok*/
            case "fps":       // gauge
                P(g, "M4.2 17.4a8.6 8.6 0 1 1 15.6 0", c, alpha, false); Ln(g, 12, 13.6f, 16, 8.6f, c, alpha, 1.9f); Dot(g, 12, 13.6f, 1.6f, c, alpha); break; /*i18n-ok*/
            case "keys":      // macros
                P(g, "M4.5 6.5h15a1.5 1.5 0 0 1 1.5 1.5v8a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 3 16V8a1.5 1.5 0 0 1 1.5-1.5z", c, alpha, true); /*i18n-ok*/
                Dot(g, 7, 10, 0.95f, c, alpha); Dot(g, 10.3f, 10, 0.95f, c, alpha); Dot(g, 13.7f, 10, 0.95f, c, alpha); Dot(g, 17, 10, 0.95f, c, alpha); Ln(g, 8.5f, 14, 15.5f, 14, c, alpha); break;
            default: done = false; break;
        }
        g.Restore(st);
        if (!done) ModuleIcons.Draw(g, kind, r, c, alpha);
    }
}

// One line of text, the same way as the labels around it (Th.DrawText: grayscale, centred on the cap height).
static class HText {
    public const TextFormatFlags Line = TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.VerticalCenter;
    public static void Draw(Graphics g, string s, Font f, Color c, Rectangle r) {
        if (string.IsNullOrEmpty(s)) return;
        var h = g.TextRenderingHint; int tc = g.TextContrast; g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAlias; g.TextContrast = 0;
        using (var sf = Th.Typo(true)) Th.DrawText(g, s, f, c, r, sf);
        g.TextRenderingHint = h; g.TextContrast = tc;
    }
    public static int Width(string s, Font f) { return string.IsNullOrEmpty(s) ? 0 : (int)Math.Ceiling(Th.TextW(s, f)); }
}

// The small on / off switch drawn inside Home rows and tiles (same look as TToggle).
static class HSwitch {
    // Angular switch (docs\looks\v2.html): a slanted track, a slanted knob that slides; on = lime track, dark knob.
    public static void Draw(Graphics g, RectangleF tr, float pos, bool en, Color bg) {
        Color track = Th.SwitchTrack(Ease.Clamp(pos));
        if (!en) track = Th.Mix(track, bg, 0.5f);
        float s = tr.Height * 0.28f;
        using (var p = new GraphicsPath()) {
            p.AddPolygon(new PointF[] { new PointF(tr.X + s, tr.Y), new PointF(tr.Right, tr.Y), new PointF(tr.Right - s, tr.Bottom), new PointF(tr.X, tr.Bottom) });
            using (var b = new SolidBrush(track)) g.FillPath(b, p);
            if (Th.Gradient && en && pos > 0.01f) using (var gb = Th.AccentBrush(tr, 0f, 0f, (int)(255 * Ease.Clamp(pos)))) g.FillPath(gb, p);
        }
        float kh = tr.Height - 8, kw = kh * 1.25f, ks = kh * 0.28f;
        float kx = tr.X + 4 + s * 0.5f + pos * (tr.Width - kw - 8 - s);
        float ky = tr.Y + 4;
        using (var p = new GraphicsPath()) {
            p.AddPolygon(new PointF[] { new PointF(kx + ks, ky), new PointF(kx + kw, ky), new PointF(kx + kw - ks, ky + kh), new PointF(kx, ky + kh) });
            using (var b = new SolidBrush(en ? Th.SwitchKnob(Ease.Clamp(pos)) : Th.Mix(Th.SwitchKnob(Ease.Clamp(pos)), track, 0.35f))) g.FillPath(b, p);
        }
    }
}
// Which card a "..." button (or a right-click) asked a menu for, and where to open it (client coordinates).
public class CardMenuEventArgs : EventArgs {
    public int Index; public Point Location;
    public CardMenuEventArgs(int index, Point location) { Index = index; Location = location; }
}

// A row of preset cards: name + two plain lines saying what it does. Same API as Segmented (Items, SelectedIndex,
// SetSelectedSilently, SelectedChanged). A last "+" card (New preset) and a "..." button on the hovered card raise
// AddRequested / MenuRequested (right-click on a card does the same). More than 4 cards: arrows scroll the row.
// Dimmed cards (SetDimmed): presets that change nothing for the active game, with a short note instead of line 2.
public class PresetCards : Control {
    public List<string> Items = new List<string>();
    public List<string> Details = new List<string>();   // one entry per item, lines split by '\n'
    public const int MaxVisible = 4;
    public bool ShowAdd = true;
    public string AddText = L.T("New preset");
    const int Gap = 12, ArrowW = 30;
    int sel = -1, hover = -1, hoverMenu = -1, first = 0; float[] hv = new float[0]; FrameTimer tm = new FrameTimer();
    HashSet<string> dim = new HashSet<string>(); string dimNote = "";
    Font fName = Th.H(12f), fLine = Th.F(9f, FontStyle.Regular);
    public static Color LineColor { get { return Th.N(170, 170, 182); } }
    public event EventHandler SelectedChanged;
    public event EventHandler<CardMenuEventArgs> MenuRequested;
    public event EventHandler<CardMenuEventArgs> AddRequested;
    public PresetCards() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        SetStyle(ControlStyles.StandardDoubleClick, false);
        Cursor = Cursors.Hand; Size = new Size(760, 76);
        tm.Interval = 15;
        tm.Tick += delegate {
            Sync(); bool a = false;
            for (int i = 0; i < hv.Length; i++) a |= Th.Approach(ref hv[i], (i == hover) ? 1f : 0f, 0.3f);
            Invalidate(); if (!a) tm.Stop();
        };
    }
    int Slots { get { return Items.Count + (ShowAdd ? 1 : 0); } }
    public int AddIndex { get { return ShowAdd ? Items.Count : -1; } }
    void Sync() { if (hv.Length != Slots) { var n = new float[Slots]; Array.Copy(hv, n, Math.Min(hv.Length, n.Length)); hv = n; } }
    public void SetItems(string[] names, string[] details) {
        Items.Clear(); Details.Clear();
        for (int i = 0; i < names.Length; i++) { Items.Add(names[i]); Details.Add(details != null && i < details.Length ? details[i] : ""); }
        if (sel >= Items.Count) sel = -1;
        Sync(); Reveal(); Invalidate();
    }
    // Items stay the preset names (identity); the shipped ones are translated when drawn.
    static string ShownName(string name) { return name == "Performance" || name == "Balanced" ? L.T(name, "name") : name; }
    public void SetDetails(int i, string d) { if (i >= 0 && i < Details.Count) { Details[i] = d; Invalidate(); } }
    // Names drawn dimmed, with 'note' as their second line ("Fortnite only").
    public void SetDimmed(string[] names, string note) {
        dim.Clear(); if (names != null) foreach (string n in names) dim.Add(n);
        dimNote = note ?? ""; Invalidate();
    }
    public bool IsDimmed(int i) { return i >= 0 && i < Items.Count && dim.Contains(Items[i]); }
    public int SelectedIndex {
        get { return sel; }
        set { if (value == sel) return; sel = value; Reveal(); Invalidate(); if (SelectedChanged != null) SelectedChanged(this, EventArgs.Empty); }
    }
    public void SetSelectedSilently(int v) { sel = v; Reveal(); Invalidate(); }
    public bool Paged { get { return Slots > MaxVisible; } }
    public int First { get { return first; } set { first = Math.Max(0, Math.Min(Math.Max(0, Slots - MaxVisible), value)); Invalidate(); } }
    void Reveal() { if (!Paged) { first = 0; return; } if (sel >= 0 && sel < first) first = sel; if (sel >= first + MaxVisible) first = sel - MaxVisible + 1; First = first; }
    int Shown { get { return Math.Min(Slots, MaxVisible); } }
    float CardW { get { int n = Math.Max(1, Shown); float area = Width - (Paged ? 2 * ArrowW + 2 * 8 : 0); return (area - (n - 1) * Gap) / n; } }
    // Card i in client coordinates (empty when scrolled out of view). i == AddIndex is the "+" card. Tests click its centre.
    public Rectangle CardRect(int i) {
        if (i < first || i >= first + Shown) return Rectangle.Empty;
        float x0 = Paged ? ArrowW + 8 : 0;
        float x = x0 + (i - first) * (CardW + Gap);
        return new Rectangle((int)Math.Round(x), 0, (int)Math.Floor(CardW), Height - 1);
    }
    public int XOf(int i) { Rectangle r = CardRect(i); return r.IsEmpty ? -1 : r.X + r.Width / 2; }
    // The "..." button of card i (shown on hover).
    public Rectangle MenuRect(int i) {
        Rectangle r = CardRect(i); if (r.IsEmpty || i >= Items.Count) return Rectangle.Empty;
        int right = r.Right - (i == sel ? 36 : 8);
        return new Rectangle(right - 28, r.Y + 8, 28, 24);
    }
    Rectangle LeftArrow { get { return new Rectangle(0, 0, ArrowW, Height - 1); } }
    Rectangle RightArrow { get { return new Rectangle(Width - ArrowW, 0, ArrowW, Height - 1); } }
    int Hit(Point p) {
        if (Paged && LeftArrow.Contains(p)) return -2;
        if (Paged && RightArrow.Contains(p)) return -3;
        for (int i = first; i < first + Shown; i++) if (CardRect(i).Contains(p)) return i;
        return -1;
    }
    protected override void OnMouseMove(MouseEventArgs e) {
        int h = Hit(e.Location); int hm = (h >= 0 && MenuRect(h).Contains(e.Location)) ? h : -1;
        if (h != hover || hm != hoverMenu) { hover = h; hoverMenu = hm; tm.Start(); Invalidate(); }
        base.OnMouseMove(e);
    }
    protected override void OnMouseLeave(EventArgs e) { hover = -1; hoverMenu = -1; tm.Start(); base.OnMouseLeave(e); }
    protected override void OnMouseUp(MouseEventArgs e) {
        if (Enabled) {
            int h = Hit(e.Location);
            if (e.Button == MouseButtons.Left) {
                if (h == -2) First = first - 1;
                else if (h == -3) First = first + 1;
                else if (h >= 0 && h == AddIndex) { if (AddRequested != null) AddRequested(this, new CardMenuEventArgs(h, new Point(CardRect(h).X, CardRect(h).Bottom + 4))); }
                else if (h >= 0 && MenuRect(h).Contains(e.Location)) RaiseMenu(h);
                else if (h >= 0) SelectedIndex = h;
            } else if (e.Button == MouseButtons.Right && h >= 0 && h < Items.Count) RaiseMenu(h);
        }
        base.OnMouseUp(e);
    }
    void RaiseMenu(int i) { Rectangle m = MenuRect(i); if (m.IsEmpty) m = CardRect(i); if (MenuRequested != null) MenuRequested(this, new CardMenuEventArgs(i, new Point(m.X, m.Bottom + 2))); }
    protected override void Dispose(bool disposing) { if (disposing) tm.Dispose(); base.Dispose(disposing); }

    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Sync();
        Color bg = Th.BgOf(this); Th.Back(g, this);
        for (int i = first; i < first + Shown; i++) {
            Rectangle r = CardRect(i); float h = i < hv.Length ? hv[i] : 0f;
            if (i == AddIndex) { PaintAdd(g, r, h); continue; }
            bool on = i == sel, dimmed = IsDimmed(i);
            Color fill = on ? Th.N(27, 27, 32) : Th.Mix(Th.Card, Th.N(22, 22, 26), h);
            Color rim = on ? Th.N(235, 235, 240) : Th.Mix(Th.Line, Th.N(70, 70, 80), h);
            using (var p = Th.Cut(new RectangleF(r.X + 0.5f, r.Y + 0.5f, r.Width - 1, r.Height - 1), 10)) {
                using (var b = new SolidBrush(fill)) g.FillPath(b, p);
                using (var pen = new Pen(rim, on ? 1.6f : 1f)) g.DrawPath(pen, p);
            }
            int tx = r.X + 16, tw = r.Width - 32;
            if (on) {   // tick in the top right corner
                var cr = new RectangleF(r.Right - 30, r.Y + 11, 18, 18);
                using (var b = new SolidBrush(Th.Text)) g.FillEllipse(b, cr);
                using (var pen = new Pen(Th.N(14, 14, 17), 1.8f)) { pen.StartCap = pen.EndCap = LineCap.Round; pen.LineJoin = LineJoin.Round;
                    g.DrawLines(pen, new PointF[] { new PointF(cr.X + 5f, cr.Y + 9.4f), new PointF(cr.X + 7.8f, cr.Y + 12f), new PointF(cr.X + 13f, cr.Y + 6.4f) }); }
                tw -= 22;
            }
            if (i == hover && MenuRequested != null) {   // "..." on the hovered card
                Rectangle m = MenuRect(i);
                if (i == hoverMenu) using (var p = Th.Cut(new RectangleF(m.X + 0.5f, m.Y + 0.5f, m.Width - 1, m.Height - 1), 6)) using (var b = new SolidBrush(Th.N(40, 40, 47))) g.FillPath(b, p);
                Color dc = i == hoverMenu ? Th.Text : Th.Muted; float cy = m.Y + m.Height / 2f, cx = m.X + m.Width / 2f;
                using (var b = new SolidBrush(dc)) for (int k = -1; k <= 1; k++) g.FillEllipse(b, cx + k * 5.5f - 1.6f, cy - 1.6f, 3.2f, 3.2f);
                tw = Math.Min(tw, m.X - 6 - tx);
            }
            Color nc = !Enabled || dimmed ? Th.Mix(Th.Muted, bg, 0.25f) : Th.Text;
            HText.Draw(g, ShownName(Items[i]), fName, nc, new Rectangle(tx, r.Y + 9, tw, 22));
            string d = i < Details.Count ? Details[i] : "";
            string[] lines = (d ?? "").Split('\n');
            if (dimmed) lines = new string[] { dimNote };
            Color lc = dimmed ? Th.N(120, 120, 132) : (on ? Th.N(196, 196, 206) : LineColor);
            for (int k = 0; k < lines.Length && k < 2; k++)
                HText.Draw(g, lines[k], fLine, lc, new Rectangle(tx, r.Y + 34 + k * 19, r.Width - 30, 18));
        }
        if (Paged) {
            DrawArrow(g, LeftArrow, -1, first > 0, hover == -2);
            DrawArrow(g, RightArrow, 1, first + Shown < Slots, hover == -3);
        }
    }
    void PaintAdd(Graphics g, Rectangle r, float h) {
        var rr = new RectangleF(r.X + 0.5f, r.Y + 0.5f, r.Width - 1, r.Height - 1);
        using (var p = Th.Cut(rr, 10)) {
            if (h > 0.01f) using (var b = new SolidBrush(Color.FromArgb((int)(255 * h), 20, 20, 24))) g.FillPath(b, p);
            using (var pen = new Pen(Th.Mix(Th.Line, Th.N(84, 84, 96), h), 1.2f)) { pen.DashStyle = DashStyle.Dash; pen.DashPattern = new float[] { 4f, 3f }; g.DrawPath(pen, p); }
        }
        Color c = Th.Mix(Th.Muted, Th.Text, h);
        int tw = HText.Width(AddText, fLine);
        float total = 14 + 8 + tw, x = r.X + (r.Width - total) / 2f, cy = r.Y + r.Height / 2f;
        using (var pen = new Pen(c, 1.7f)) { pen.StartCap = pen.EndCap = LineCap.Round; g.DrawLine(pen, x, cy, x + 14, cy); g.DrawLine(pen, x + 7, cy - 7, x + 7, cy + 7); }
        HText.Draw(g, AddText, fLine, c, new Rectangle((int)(x + 22), (int)cy - 10, tw + 4, 20));
    }
    void DrawArrow(Graphics g, Rectangle r, int dir, bool can, bool hot) {
        var rr = new RectangleF(r.X + 0.5f, r.Y + r.Height / 2f - 15, r.Width - 1, 30);
        using (var p = Th.Cut(rr, 9)) {
            using (var b = new SolidBrush(hot && can ? Th.N(28, 28, 33) : Th.Card)) g.FillPath(b, p);
            using (var pen = new Pen(Th.Line)) g.DrawPath(pen, p);
        }
        float cx = r.X + r.Width / 2f, cy = r.Y + r.Height / 2f;
        using (var pen = new Pen(can ? Th.Text : Th.N(70, 70, 80), 1.8f)) { pen.StartCap = pen.EndCap = LineCap.Round; pen.LineJoin = LineJoin.Round;
            g.DrawLines(pen, new PointF[] { new PointF(cx - 2.5f * dir, cy - 5), new PointF(cx + 2.5f * dir, cy), new PointF(cx - 2.5f * dir, cy + 5) }); }
    }
}

// One thing Activate applies: title, short value, optional before/after colour swatch, its own on/off switch.
// Works with Bind-Switch like TToggle (Checked + CheckedChanged). Click anywhere on the row flips it.
// Locked: the preset has nothing for this part; drawn greyed, a click raises OpenRequested (the editor tab) instead.
// ShowIcon = false (Home): no icon tile, title and value start at the left.
public class PartRow : Control {
    public string Icon = "screen", Title = "", Value = "";
    public bool HasSwitch = true, ShowSwatch, ShowIcon = true;
    bool locked;
    public int Bri, Con = 100, Gam = 100;
    public int Reserve;          // px kept free left of the switch (a combo sits there)
    bool chk, hot; float pos, hv; Knob knob; FrameTimer tm = new FrameTimer();
    Font fTitle = Th.H(11.5f), fValue = Th.F(10.5f, FontStyle.Regular);
    public static Color ValueColor { get { return Th.N(160, 160, 172); } }
    public event EventHandler CheckedChanged;
    public event EventHandler OpenRequested;
    public PartRow() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        SetStyle(ControlStyles.StandardDoubleClick, false);
        Cursor = Cursors.Hand; Size = new Size(440, 52); BackColor = Th.Card;   // a combo inside the row blends in
        tm.Interval = 15;
        tm.Tick += delegate { bool a = knob.Step(ref pos, chk); a |= Th.Approach(ref hv, hot ? 1f : 0f, 0.3f); Invalidate(); if (!a) tm.Stop(); };
    }
    // Home size: 10 pt title, 9 pt value, no icon tile.
    public void Compact() { fTitle = Th.F(10f, FontStyle.Regular); fValue = Th.F(9f, FontStyle.Regular); ShowIcon = false; Invalidate(); }
    public bool Locked { get { return locked; } set { if (locked == value) return; locked = value; Invalidate(); } }
    public bool Checked {
        get { return chk; }
        set {
            if (chk == value) return;
            chk = value;
            if (!IsHandleCreated || !Visible) pos = chk ? 1f : 0f; else tm.Start();
            Invalidate();
            if (CheckedChanged != null) CheckedChanged(this, EventArgs.Empty);
        }
    }
    public void SetText(string title, string value) { Title = title ?? ""; Value = value ?? ""; Invalidate(); }
    public void SetSwatch(bool show, int bri, int con, int gam) { ShowSwatch = show; Bri = bri; Con = con; Gam = gam; Invalidate(); }
    public Rectangle SwitchRect { get { return new Rectangle(Width - 46, Height / 2 - 11, 42, 22); } }
    public Rectangle ReserveRect { get { int r = HasSwitch ? Width - 58 : Width - 4; return new Rectangle(r - Reserve, 0, Reserve, Height); } }
    protected override void OnMouseEnter(EventArgs e) { hot = true; tm.Start(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { hot = false; tm.Start(); base.OnMouseLeave(e); }
    Point downAt = new Point(-1, -1);
    protected override void OnMouseDown(MouseEventArgs e) { downAt = e.Location; base.OnMouseDown(e); }
    protected override void OnClick(EventArgs e) {
        if (Enabled && locked) { if (OpenRequested != null) OpenRequested(this, EventArgs.Empty); }
        else if (Enabled && HasSwitch) {
            bool inReserve = Reserve > 0 && ReserveRect.Contains(downAt);
            if (!inReserve) Checked = !Checked;
        }
        base.OnClick(e);
    }
    protected override void OnEnabledChanged(EventArgs e) { Cursor = Enabled && HasSwitch ? Cursors.Hand : Cursors.Default; Invalidate(); base.OnEnabledChanged(e); }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); if (Visible && !tm.Enabled) pos = chk ? 1f : 0f; }
    protected override void OnHandleCreated(EventArgs e) { pos = chk ? 1f : 0f; base.OnHandleCreated(e); }
    protected override void Dispose(bool disposing) { if (disposing) tm.Dispose(); base.Dispose(disposing); }

    static readonly Color[] Sample = { Color.FromArgb(44, 62, 50), Color.FromArgb(86, 128, 176), Color.FromArgb(206, 184, 146) };
    void Swatch(Graphics g, RectangleF r, bool after) {
        byte[] lut = after ? ImageMath.Lut(Bri / 100.0, Con / 100.0, Gam / 100.0) : null;
        var st = g.Save();
        using (var p = Th.Round(r, 4)) {
            g.SetClip(p, CombineMode.Intersect);
            float w = r.Width / Sample.Length;
            for (int i = 0; i < Sample.Length; i++) {
                Color c = Sample[i];
                if (lut != null) c = Color.FromArgb(lut[c.R], lut[c.G], lut[c.B]);
                using (var b = new SolidBrush(c)) g.FillRectangle(b, r.X + i * w, r.Y, w + 1, r.Height);
            }
            g.Restore(st);
            using (var pen = new Pen(Color.FromArgb(60, 255, 255, 255))) g.DrawPath(pen, p);
        }
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g);
        Color bg = Th.BgOf(this); Th.Back(g, this);
        bool en = Enabled && !locked;
        bool lit = en && (chk || !HasSwitch);
        if (hv > 0.01f && Enabled && (HasSwitch || locked)) using (var p = Th.Cut(new RectangleF(0.5f, 0.5f, Width - 1, Height - 1), 8)) using (var b = new SolidBrush(Color.FromArgb((int)(255 * hv), Th.N(21, 21, 25)))) g.FillPath(b, p);
        int tx = 12;
        if (ShowIcon) {   // icon tile
            var tile = new RectangleF(8, Height / 2f - 17, 34, 34);
            using (var p = Th.Cut(tile, 10)) {
                using (var b = new SolidBrush(lit ? Th.N(30, 30, 36) : Th.N(22, 22, 26))) g.FillPath(b, p);
                using (var pen = new Pen(Color.FromArgb(lit ? 34 : 18, 255, 255, 255))) g.DrawPath(pen, p);
            }
            UiIcons.Draw(g, Icon, new RectangleF(tile.X + 8, tile.Y + 8, 18, 18), lit ? Th.Text : Th.Muted, 1f);
            tx = 56;
        }
        int right = HasSwitch ? Width - 58 : Width - 8;
        if (Reserve > 0) right -= Reserve + 8;
        int swW = ShowSwatch ? 62 : 0;
        Color tc = !en ? Th.N(150, 150, 162) : (lit ? Th.Text : Th.N(206, 206, 214));
        Color vc = !en ? Th.N(112, 112, 124) : (lit ? ValueColor : Th.N(128, 128, 140));
        int th = fTitle.Height + 2, vh = fValue.Height + 2, top = (Height - th - vh - 1) / 2;
        HText.Draw(g, Title, fTitle, tc, new Rectangle(tx, top, right - tx, th));
        int vw = Math.Min(right - tx - (swW > 0 ? swW + 8 : 0), HText.Width(Value, fValue) + 2);
        HText.Draw(g, Value, fValue, vc, new Rectangle(tx, top + th + 1, Math.Max(10, vw), vh));
        if (ShowSwatch) {   // before -> after, right after the value
            float sh = Math.Min(14f, vh - 2f), sw = 24f;
            float sx = tx + vw + 8, sy = top + th + 1 + (vh - sh) / 2f;
            if (sx + swW <= right + 2) {
                Swatch(g, new RectangleF(sx, sy, sw, sh), false);
                float ax = sx + sw + 4, ay = sy + sh / 2f;
                using (var pen = new Pen(Color.FromArgb(lit ? 170 : 90, 160, 160, 172), 1.3f)) { pen.StartCap = pen.EndCap = LineCap.Round;
                    g.DrawLine(pen, ax, ay, ax + 5, ay); g.DrawLines(pen, new PointF[] { new PointF(ax + 3, ay - 2.2f), new PointF(ax + 5.3f, ay), new PointF(ax + 3, ay + 2.2f) }); }
                Swatch(g, new RectangleF(ax + 9, sy, sw, sh), true);
            }
        }
        if (!HasSwitch) return;
        HSwitch.Draw(g, new RectangleF(Width - 46.5f, Height / 2f - 11, 40, 22), pos, en, bg);
    }
}

// Home "Your setup" tile: a module of the menu with its icon, name, live value and switch (top right).
// The switch flips the module (CheckedChanged); a click anywhere else opens its page (OpenRequested).
// Locked: the module needs setup first (Decor with no item): switch greyed, any click opens the page.
// IsAdd: a dashed "Add modules" tile; any click raises OpenRequested.
public class SetupTile : Control {
    public string Icon = "", Title = "", Value = "";
    public bool HasSwitch = true;
    bool locked, isAdd, chk, hot; float pos, hv; Knob knob; FrameTimer tm = new FrameTimer();
    Font fTitle = Th.H(10f), fValue = Th.F(9f, FontStyle.Regular);
    public event EventHandler CheckedChanged;
    public event EventHandler OpenRequested;
    public SetupTile() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        SetStyle(ControlStyles.StandardDoubleClick, false);
        Cursor = Cursors.Hand; Size = new Size(200, 72);
        tm.Interval = 15;
        tm.Tick += delegate { bool a = knob.Step(ref pos, chk); a |= Th.Approach(ref hv, hot ? 1f : 0f, 0.3f); Invalidate(); if (!a) tm.Stop(); };
    }
    public bool Locked { get { return locked; } set { if (locked == value) return; locked = value; Invalidate(); } }
    public bool IsAdd { get { return isAdd; } set { if (isAdd == value) return; isAdd = value; Invalidate(); } }
    public bool Checked {
        get { return chk; }
        set {
            if (chk == value) return;
            chk = value;
            if (!IsHandleCreated || !Visible) pos = chk ? 1f : 0f; else tm.Start();
            Invalidate();
            if (CheckedChanged != null) CheckedChanged(this, EventArgs.Empty);
        }
    }
    // Sets the shown state without raising CheckedChanged (refresh from the module state).
    public void SetCheckedSilently(bool v) { if (chk == v) return; chk = v; if (!IsHandleCreated || !Visible) pos = chk ? 1f : 0f; else tm.Start(); Invalidate(); }
    public void SetText(string title, string value) { Title = title ?? ""; Value = value ?? ""; Invalidate(); }
    // The click zone of the switch (a little larger than the drawn switch).
    int Dy { get { return Math.Max(0, (Height - 72) / 2); } }   // a tall tile keeps its content together, in the middle
    public Rectangle SwitchRect { get { return new Rectangle(Width - 62, 2 + Dy, 60, 36); } }
    protected override void OnMouseEnter(EventArgs e) { hot = true; tm.Start(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { hot = false; tm.Start(); base.OnMouseLeave(e); }
    Point downAt = new Point(-1, -1);
    protected override void OnMouseDown(MouseEventArgs e) { downAt = e.Location; base.OnMouseDown(e); }
    protected override void OnClick(EventArgs e) {
        if (Enabled) {
            if (!isAdd && HasSwitch && !locked && SwitchRect.Contains(downAt)) Checked = !Checked;
            else if (OpenRequested != null) OpenRequested(this, EventArgs.Empty);
        }
        base.OnClick(e);
    }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); if (Visible && !tm.Enabled) pos = chk ? 1f : 0f; }
    protected override void OnHandleCreated(EventArgs e) { pos = chk ? 1f : 0f; base.OnHandleCreated(e); }
    protected override void Dispose(bool disposing) { if (disposing) tm.Dispose(); base.Dispose(disposing); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g);
        Color bg = Th.BgOf(this); Th.Back(g, this);
        var rr = new RectangleF(0.5f, 0.5f, Width - 1, Height - 1);
        if (isAdd) {
            using (var p = Th.Cut(rr, 10)) {
                if (hv > 0.01f) using (var b = new SolidBrush(Color.FromArgb((int)(255 * hv), 20, 20, 24))) g.FillPath(b, p);
                using (var pen = new Pen(Th.Mix(Th.Line, Th.N(84, 84, 96), hv), 1.2f)) { pen.DashStyle = DashStyle.Dash; pen.DashPattern = new float[] { 4f, 3f }; g.DrawPath(pen, p); }
            }
            Color c = Th.Mix(Th.N(150, 150, 162), Th.Text, hv);
            int tw = HText.Width(Title, fValue);
            float total = 14 + 8 + tw, x = (Width - total) / 2f, cy = Height / 2f;
            using (var pen = new Pen(c, 1.7f)) { pen.StartCap = pen.EndCap = LineCap.Round; g.DrawLine(pen, x, cy, x + 14, cy); g.DrawLine(pen, x + 7, cy - 7, x + 7, cy + 7); }
            HText.Draw(g, Title, fValue, c, new Rectangle((int)(x + 22), (int)cy - 10, tw + 4, 20));
            return;
        }
        bool on = chk && !locked;
        Color fill = Th.Mix(on ? Th.N(24, 24, 29) : Th.N(19, 19, 23), Th.N(30, 30, 36), hv);
        using (var p = Th.Cut(rr, 10)) {
            using (var b = new SolidBrush(fill)) g.FillPath(b, p);
            using (var pen = new Pen(Th.Mix(Th.Line, Th.N(64, 64, 74), hv))) g.DrawPath(pen, p);
        }
        Color ic = on ? Th.Text : Th.N(150, 150, 162);
        if (Icon.Length > 0) UiIcons.Draw(g, Icon, new RectangleF(12, 13 + Dy, 20, 20), ic, 1f);
        int right = HasSwitch ? Width - 56 : Width - 12;
        HText.Draw(g, Title, fTitle, on ? Th.Text : Th.Mix(Th.Text, Th.Muted, 0.3f), new Rectangle(36, 12 + Dy, right - 36, 22));
        // one muted note style for every tile, also for "Add an item first" (its greyed switch says the rest)
        Color vc = on ? PartRow.ValueColor : Th.N(120, 120, 132);
        HText.Draw(g, Value, fValue, vc, new Rectangle(14, Height - 30 - Dy, Width - 28, 18));
        if (HasSwitch) HSwitch.Draw(g, new RectangleF(Width - 52.5f, 12 + Dy, 40, 22), locked ? 0f : pos, !locked, bg);
    }
}

// Small pill button with an icon and a name (Home Tools strip). PreferredWidth fits its text.
public class ChipButton : Control {
    public string Icon = "";
    bool hot; float hv; FrameTimer tm = new FrameTimer();
    Font f = Th.F(9.5f, FontStyle.Regular);
    public ChipButton() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        SetStyle(ControlStyles.StandardDoubleClick, false);
        Cursor = Cursors.Hand; Size = new Size(120, 32);
        tm.Interval = 15;
        tm.Tick += delegate { bool a = Th.Approach(ref hv, hot ? 1f : 0f, 0.3f); Invalidate(); if (!a) tm.Stop(); };
    }
    public int PreferredWidth { get { return (Icon.Length > 0 ? 36 : 14) + HText.Width(Text, f) + 14; } }
    protected override void OnTextChanged(EventArgs e) { Invalidate(); base.OnTextChanged(e); }
    protected override void OnMouseEnter(EventArgs e) { hot = true; tm.Start(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { hot = false; tm.Start(); base.OnMouseLeave(e); }
    protected override void Dispose(bool disposing) { if (disposing) tm.Dispose(); base.Dispose(disposing); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g);
        Color bg = Th.BgOf(this); Th.Back(g, this);
        var rr = new RectangleF(0.5f, 0.5f, Width - 1, Height - 1);
        using (var p = Th.Slant(rr)) {
            using (var b = new SolidBrush(Th.Mix(Th.Card2, Th.N(34, 34, 40), hv))) g.FillPath(b, p);
            using (var pen = new Pen(Th.Mix(Th.Line, Th.N(70, 70, 80), hv))) g.DrawPath(pen, p);
        }
        Color c = Th.Mix(Th.N(214, 214, 222), Th.Text, hv);
        int tx = 14;
        if (Icon.Length > 0) { UiIcons.Draw(g, Icon, new RectangleF(12, Height / 2f - 8, 16, 16), c, 1f); tx = 36; }
        HText.Draw(g, Text, f, c, new Rectangle(tx, 0, Width - tx - 10, Height));
    }
}

// Which value chip of a HomeRow was clicked, and where it is (client coordinates: a menu opens under it).
public class ChipEventArgs : EventArgs {
    public int Index; public Rectangle Bounds;
    public ChipEventArgs(int index, Rectangle bounds) { Index = index; Bounds = bounds; }
}

// One line of the Home list "Activate turns on" (src\app\Pages.ps1): icon, name, up to two value chips (the one basic
// setting, changed in place from a small menu), the include switch and a chevron. Every row has the same columns, so
// names, chips and switches line up down the list.
//   switch            CheckedChanged (included in Activate; while Active it also switches the thing on / off)
//   chip i            ChipClicked (the page opens a menu under the chip, or flips a toggle chip)
//   anywhere else     OpenRequested (the thing's own page)
// IsAdd: the last line, "+ Add a module" (any click = OpenRequested). Excluded rows are drawn quieter, never hidden.
public class HomeRow : Control {
    public string Icon = "", Title = "", Note = "";
    public string[] Chips = new string[0];
    public bool[] ChipMenu = new bool[0];   // true = chevron (opens a menu); false = toggle chip (one click flips it)
    public bool HasSwitch = true, Last;
    public bool IsFold, FoldOpen;          // 'On all the time' header: chevron + name, Note on the right
    public int ChipX = 268;                 // the chip column, shared by every row of the list
    // Live preview in place of the icon while the row is included: "aspect" (PV = w, h: the stretched 4:3 inside 16:9),
    // "colours" (PV = brightness, contrast %, gamma %: the curve as a 3-stop swatch), "keys" (a mini W A S D cluster).
    public string Preview = "";
    public float[] PV = new float[0];
    // Active mode (Live): an included row shows a small green "On" tag in place of the chevron, an excluded one dims to 45 %.
    // SetLive(true, delay) staggers the tag in (the Activate sequence); false takes it away at once.
    bool live; float liveA, liveT0 = -1f, liveFrom; int liveDelay;
    bool chk, isAdd, hot; int hotChip = -1, hotZone = 0; float pos, hv; Knob knob; FrameTimer tm = new FrameTimer();
    Font fChip = Th.Reg(9.5f), fTag = Th.Semi(8.5f);
    public event EventHandler CheckedChanged;
    public event EventHandler OpenRequested;
    public event EventHandler<ChipEventArgs> ChipClicked;
    public HomeRow() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        SetStyle(ControlStyles.StandardDoubleClick, false);
        Cursor = Cursors.Hand; Size = new Size(760, 52);
        tm.Interval = 15;
        tm.Tick += delegate {
            bool a = knob.Step(ref pos, chk); a |= Th.Approach(ref hv, hot ? 1f : 0f, 0.3f);
            if (liveT0 >= 0f) {
                float p = MAnim.Clamp((MAnim.Now - liveT0 - liveDelay) / 160f);
                liveA = liveFrom + ((live ? 1f : 0f) - liveFrom) * MAnim.Out(p);
                if (p >= 1f) liveT0 = -1f; else a = true;
            }
            if (popT0 >= 0f) { if (MAnim.Now - popT0 > 340f) popT0 = -1f; else a = true; }
            Invalidate(); if (!a) tm.Stop();
        };
    }
    float popT0 = -1f;
    // SlideIn: the row slides in from the right with a fade (page opened, 'delay' staggers the list); Added: a module just
    // put on Home comes from the left, grows into its line and flashes lime (animations-2.html, 8).
    FrameTimer inT; Tween inW; bool added;
    public void SlideIn(int delayMs) { Come(delayMs, false); }
    public void Added() { Come(120, true); }
    void Come(int delayMs, bool isNew) {
        if (!HeroPanel.AnimationsOn || !IsHandleCreated) return;
        added = isNew;
        if (inT == null) { inT = new FrameTimer(); inT.Interval = 15; inT.Tick += delegate { if (!inW.Running) inT.Stop(); Invalidate(); }; }
        inW.Start(isNew ? 560f : 420f, delayMs); inT.Start(); Invalidate();
    }
    // Locked: cannot change while Active (Fortnite graphics): drawn dimmed with a small lock, the switch and values do nothing
    bool rowLocked; public string LockHint = "";
    public bool RowLocked { get { return rowLocked; } set { if (rowLocked == value) return; rowLocked = value; Cursor = value ? Cursors.Default : Cursors.Hand; Invalidate(); } }
    public bool Live { get { return live; } }
    public void SetLive(bool on, int delayMs, bool animate) {
        if (on == live && liveT0 < 0f) return;
        live = on;
        if (!animate || Th.LowFx || !IsHandleCreated || Th.Idle(this)) { liveA = on ? 1f : 0f; liveT0 = -1f; Invalidate(); return; }
        liveFrom = liveA; liveDelay = Math.Max(0, delayMs); liveT0 = MAnim.Now; tm.Start();
    }
    // "cross": the working crosshair, drawn pixel-exact in a 24 px dark square.
    public CrossDoc PreviewCross;
    public void SetCrossPreview(CrossDoc d) { PreviewCross = d; Preview = d == null ? "" : "cross"; PV = new float[0]; Invalidate(); }
    public void SetPreview(string kind, float[] values) {
        kind = kind ?? ""; values = values ?? new float[0];
        bool same = kind == Preview && values.Length == PV.Length;
        if (same) for (int i = 0; i < values.Length; i++) if (values[i] != PV[i]) { same = false; break; }
        if (same) return;
        Preview = kind; PV = values; Invalidate();
    }
    public bool IsAdd { get { return isAdd; } set { if (isAdd == value) return; isAdd = value; Invalidate(); } }
    public bool Checked {
        get { return chk; }
        set {
            if (chk == value) return;
            chk = value;
            if (!IsHandleCreated || !Visible) pos = chk ? 1f : 0f; else { if (HeroPanel.AnimationsOn) popT0 = MAnim.Now; tm.Start(); }   // the tile pops (animations.html)
            Invalidate();
            if (CheckedChanged != null) CheckedChanged(this, EventArgs.Empty);
        }
    }
    public void SetCheckedSilently(bool v) { if (chk == v) return; chk = v; if (!IsHandleCreated || !Visible) pos = chk ? 1f : 0f; else tm.Start(); Invalidate(); }
    // Title, chips (null = none) and which chips open a menu. Repaints only when something changed.
    public void SetContent(string title, string[] chips, bool[] menus, string note) {
        chips = chips ?? new string[0]; menus = menus ?? new bool[0]; note = note ?? "";
        bool same = title == Title && note == Note && chips.Length == Chips.Length && menus.Length == ChipMenu.Length;
        if (same) for (int i = 0; i < chips.Length; i++) if (chips[i] != Chips[i] || (i < menus.Length && menus[i] != ChipMenu[i])) { same = false; break; }
        if (same) return;
        Title = title ?? ""; Chips = chips; ChipMenu = menus; Note = note;
        Invalidate();
    }
    public Rectangle SwitchRect { get { return new Rectangle(Width - 50, Height / 2 - 14, 50, 28); } }
    // Chip i in client coordinates (tests click its centre).
    public Rectangle ChipRect(int i) {
        if (i < 0 || i >= Chips.Length) return Rectangle.Empty;
        // the value line under the name: plain text, a small arrow after a menu value, 18 px between values
        int x = (int)Math.Ceiling(TileRect.Right + 16f), right = HasSwitch ? Width - 60 : Width - 8;
        if (Compact) x = ValueX(x, right);
        for (int k = 0; k < Chips.Length; k++) {
            int w = HText.Width(Chips[k], fChip) + 8 + ((k < ChipMenu.Length && ChipMenu[k]) ? 16 : 0);
            w = Math.Min(w, Math.Max(40, right - x));
            if (k == i) return new Rectangle(x, Compact ? Height / 2 - 10 : Height / 2 + 1, w, 20);
            x += w + (Compact ? 8 : 18);
        }
        return Rectangle.Empty;
    }
    bool Compact { get { return Height < 56; } }
    // One line: the values have their own column; when they would be cut there, they start earlier (right after the name).
    int ValueX(int tx, int right) {
        int x = Math.Max(tx, Math.Min(ChipX + 20, Width / 2)), need = 0;   // 0.9.2: a bit further right than before (was ChipX - 34, Width * 2 / 5): "High performance power plan" and the other PC boost names were cut at the old column
        for (int k = 0; k < Chips.Length; k++) need += HText.Width(Chips[k], fChip) + 8 + ((k < ChipMenu.Length && ChipMenu[k]) ? 16 : 0) + (k > 0 ? 8 : 0);
        if (Chips.Length == 0 || x + need <= right) return x;
        return Math.Max(Math.Min(x, tx + HText.Width(Title, fName) + 14), right - need);
    }
    int ChipAt(Point p) { for (int i = 0; i < Chips.Length; i++) if (ChipRect(i).Contains(p)) return i; return -1; }
    protected override void OnMouseEnter(EventArgs e) { hot = true; tm.Start(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { hot = false; hotChip = -1; hotZone = 0; tm.Start(); base.OnMouseLeave(e); }
    protected override void OnMouseMove(MouseEventArgs e) {
        int c = (isAdd || IsFold) ? -1 : ChipAt(e.Location), z = (!isAdd && !IsFold && HasSwitch && SwitchRect.Contains(e.Location)) ? 1 : 0;
        if (c != hotChip || z != hotZone) { hotChip = c; hotZone = z; Invalidate(); }
        base.OnMouseMove(e);
    }
    protected override void OnMouseUp(MouseEventArgs e) {
        if (Enabled && e.Button == MouseButtons.Left && ClientRectangle.Contains(e.Location)) Press(e.Location);
        base.OnMouseUp(e);
    }
    // A click at p (tests call it with a point; the mouse comes through OnMouseUp).
    public void Press(Point p) {
        if (isAdd || IsFold) { if (OpenRequested != null) OpenRequested(this, EventArgs.Empty); return; }
        if (rowLocked) return;
        if (HasSwitch && SwitchRect.Contains(p)) { Checked = !Checked; return; }
        int c = ChipAt(p);
        if (c >= 0) { if (ChipClicked != null) ChipClicked(this, new ChipEventArgs(c, ChipRect(c))); return; }
        if (OpenRequested != null) OpenRequested(this, EventArgs.Empty);
    }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); if (Visible && !tm.Enabled) pos = chk ? 1f : 0f; }
    protected override void OnHandleCreated(EventArgs e) { pos = chk ? 1f : 0f; base.OnHandleCreated(e); }
    protected override void Dispose(bool disposing) { if (disposing) tm.Dispose(); base.Dispose(disposing); }

    static void Chevron(Graphics g, float cx, float cy, Color c, bool down) {
        using (var pen = new Pen(c, 1.5f)) {
            pen.StartCap = pen.EndCap = LineCap.Round; pen.LineJoin = LineJoin.Round;
            if (down) g.DrawLines(pen, new PointF[] { new PointF(cx - 3.5f, cy - 1.6f), new PointF(cx, cy + 1.9f), new PointF(cx + 3.5f, cy - 1.6f) });
            else g.DrawLines(pen, new PointF[] { new PointF(cx - 1.8f, cy - 4.5f), new PointF(cx + 2.4f, cy), new PointF(cx - 1.8f, cy + 4.5f) });
        }
    }
    // Flat row (docs\looks\v2.html): a slanted icon tile (lime when included), the name in Bahnschrift, its value under it
    // (plain text + a small arrow; one click opens its menu), the slanted switch on the right, a thin rule under the row.
    Font fName = Th.H(12f), fVal = Th.Reg(9.5f);
    // the icon's box (the text starts after it)
    public RectangleF TileRect { get { float h = Math.Min(26f, Height - 14f); return new RectangleF(0, Height / 2f - h / 2f, h, h); } }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g);
        Color bg = Th.BgOf(this); Th.Back(g, this);
        if (!Last) using (var pen = new Pen(Th.Line)) g.DrawLine(pen, 0, Height - 1, Width, Height - 1);
        float cy = Height / 2f;
        var sf = new StringFormat { LineAlignment = StringAlignment.Center, Trimming = StringTrimming.EllipsisCharacter, FormatFlags = StringFormatFlags.NoWrap };
        if (IsFold) {
            Color ac = Th.Mix(Th.Text, Th.Muted, 0.15f - 0.15f * hv);
            using (var b = new SolidBrush(ac)) g.FillPolygon(b, FoldOpen ? new PointF[] { new PointF(2, cy - 2.5f), new PointF(11, cy - 2.5f), new PointF(6.5f, cy + 3f) }
                                                                        : new PointF[] { new PointF(4, cy - 4.5f), new PointF(9.5f, cy), new PointF(4, cy + 4.5f) });
            Th.DrawText(g, Title, fName, ac, new RectangleF(18, 0, Width - 18, Height), sf);
            var rf = new StringFormat(sf); rf.Alignment = StringAlignment.Far;
            Th.DrawText(g, Note, fVal, Th.Muted, new RectangleF(Width / 2f, 0, Width / 2f, Height), rf);
            return;
        }
        if (isAdd) {
            Color c = Th.Mix(Th.Muted, Th.Text, hv);
            Th.DrawText(g, "+  " + Title, Th.Semi(10f), c, new RectangleF(0, 0, Width, Height), sf);
            return;
        }
        bool on = chk || !HasSwitch;
        var tile = TileRect;
        float ip = inT != null && inT.Enabled ? inW.P : 1f;
        if (ip < 1f) {
            if (added) { float gp = Ease.Bez(0.3f, 1.5f, 0.5f, 1f, ip); g.TranslateTransform(-40f * (1f - gp), 0); g.SetClip(new RectangleF(-60, cy - Height / 2f * Math.Min(1f, ip * 1.6f), Width + 120, Height * Math.Min(1f, ip * 1.6f))); }
            else g.TranslateTransform(26f * (1f - Ease.Out(ip)), 0);
        }
        { float z = 1f + 0.10f * hv; tile = new RectangleF(tile.X - tile.Width * (z - 1f) / 2f, tile.Y - tile.Height * (z - 1f) / 2f, tile.Width * z, tile.Height * z); }
        if (popT0 >= 0f) { float sc = 0.7f + 0.3f * Ease.Pop((MAnim.Now - popT0) / 340f); tile = new RectangleF(tile.X + tile.Width * (1 - sc) / 2f, tile.Y + tile.Height * (1 - sc) / 2f, tile.Width * sc, tile.Height * sc); }
        // the icon alone, no tile: it only takes the accent when the thing is on (one accent fill per row: the switch)
        float isz = 20f * tile.Width / TileRect.Width;
        if (Icon.Length > 0) UiIcons.Draw(g, Icon, new RectangleF(tile.X + tile.Width / 2f - isz / 2f, tile.Y + tile.Height / 2f - isz / 2f, isz, isz), Th.Mix(Th.Muted, Th.AccLine, HasSwitch ? Ease.Clamp(pos) : 1f), 1f);
        float tx = TileRect.Right + 16f;
        int right = HasSwitch ? Width - 60 : Width - 8;
        Color tc = on ? Th.Text : Th.Muted;
        if (hv > 0.01f && hotZone == 0 && hotChip < 0) tc = Th.Mix(tc, Th.Text, hv);
        bool two = !Compact && (Chips.Length > 0 || Note.Length > 0);
        float vx = Compact ? ValueX((int)Math.Ceiling(tx), right) : tx, vy = Compact ? cy - 10 : cy + 1;
        if (added && ip < 1f) tc = Th.Mix(Th.AccLine, tc, Ease.Clamp(ip * 2f - 1f));
        Th.DrawText(g, Title, fName, tc, new RectangleF(tx + 4f * hv, two ? cy - 22 : 0, (Compact && (Chips.Length > 0 || Note.Length > 0) ? vx - 6 : right) - tx, two ? 22 : Height), sf);
        Color vc = on ? Th.Mix(Th.Muted, Th.Text, 0.25f) : Th.Mix(Th.Muted, bg, 0.2f);
        for (int i = 0; i < Chips.Length; i++) {
            Rectangle r = ChipRect(i); if (r.IsEmpty) continue;
            bool menu = i < ChipMenu.Length && ChipMenu[i];
            Color cc = i == hotChip ? Th.Text : vc;
            Th.DrawText(g, Chips[i], fChip, cc, new RectangleF(r.X, r.Y, r.Width - (menu ? 14 : 0), r.Height), sf);
            if (menu) { float ax = r.Right - 8, ay = r.Y + r.Height / 2f; using (var b = new SolidBrush(Th.Mix(cc, bg, 0.2f))) g.FillPolygon(b, new PointF[] { new PointF(ax - 3.5f, ay - 2f), new PointF(ax + 3.5f, ay - 2f), new PointF(ax, ay + 2.5f) }); }
        }
        if (Note.Length > 0 && Chips.Length == 0) Th.DrawText(g, Note, fVal, vc, new RectangleF(vx, vy, right - vx, 20), sf);
        if (HasSwitch) HSwitch.Draw(g, SwitchRectF, pos, true, bg);
        if (rowLocked) {
            using (var b = new SolidBrush(Color.FromArgb(140, bg))) g.FillRectangle(b, 0, 0, Width, Height - (Last ? 0 : 1));
            var sr = SwitchRectF; float lx = sr.X - 22, ly = Height / 2f - 7;
            using (var pen = new Pen(Th.Muted, 1.5f)) g.DrawArc(pen, lx + 2.5f, ly, 7, 8, 180, 180);
            using (var b = new SolidBrush(Th.Muted)) g.FillRectangle(b, lx + 1, ly + 5, 10, 8);
            if (LockHint.Length > 0) { using (var b = Th.BackBrush(this, bg)) g.FillRectangle(b, vx, vy, lx - vx - 4, 20); Th.DrawText(g, LockHint, fChip, Th.Muted, new RectangleF(vx, vy, lx - vx - 8, 20), sf); }
        }
        if (ip < 1f) { g.ResetTransform(); g.ResetClip(); using (var b = new SolidBrush(Color.FromArgb((int)(255 * (1f - Ease.Clamp(added ? ip * 2f : Ease.Out(ip)))), bg))) g.FillRectangle(b, 0, 0, Width, Height - (Last ? 0 : 1)); }
    }
    RectangleF SwitchRectF { get { return new RectangleF(Width - 44f, Height / 2f - 11f, 42f, 22f); } }    void DrawPreview(Graphics g, RectangleF r, Color bg) { HomePreview.Draw(g, Preview, PV, PreviewCross, r, bg); }
}

// The Home list as one quiet sentence (src\app\Pages.ps1 Update-HomeSentence). Parts: State 0 = plain text, 1 = on (accent
// underline), 2 = off (muted word, faint rule), 3 = locked on, 4 = locked off (dimmed, a small lock). A click on a word
// raises WordClicked with its key. Wraps to the width; the text gets smaller until it takes three lines at most.
public class HomeSentence : Control {
    class Tok { public string Text; public string Key; public int State; public bool Space; public RectangleF R; }
    List<Tok> toks = new List<Tok>(); string sig = ""; int hot = -1;
    Font fText, fWord; float size = 11.5f;
    public string ClickedKey = "";
    public int LineCount;
    public event EventHandler WordClicked;
    // a word that changes between on and off: the accent underline sweeps in (or out) under it
    FrameTimer wt; Tween sweep; readonly List<string> flipped = new List<string>();
    public HomeSentence() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        SetStyle(ControlStyles.StandardDoubleClick, false);
    }
    public string PlainText {
        get { var s = new System.Text.StringBuilder(); foreach (var t in toks) { if (t.Space && s.Length > 0) s.Append(' '); s.Append(t.Text); } return s.ToString(); }
    }
    public void SetParts(string[] texts, string[] keys, int[] states) {
        string n = string.Join("|", texts) + "#" + string.Join("|", keys) + "#" + string.Join("|", Array.ConvertAll(states, delegate(int v) { return v.ToString(); }));
        if (n == sig) return;
        var was = new Dictionary<string, bool>();
        foreach (var t in toks) if (t.State != 0) was[t.Key] = t.State == 1 || t.State == 3;
        sig = n; toks.Clear(); hot = -1; bool space = false;
        for (int i = 0; i < texts.Length; i++) {
            if (states[i] != 0) { toks.Add(new Tok { Text = texts[i], Key = keys[i], State = states[i], Space = space }); space = false; continue; }
            var w = texts[i].Split(' ');
            for (int k = 0; k < w.Length; k++) {
                if (k > 0) space = true;
                if (w[k].Length == 0) continue;
                toks.Add(new Tok { Text = w[k], Key = "", State = 0, Space = space }); space = false;
            }
        }
        Arrange(Width);
        flipped.Clear();
        foreach (var t in toks) { bool o; if (t.State != 0 && was.TryGetValue(t.Key, out o) && o != (t.State == 1 || t.State == 3)) flipped.Add(t.Key); }
        if (flipped.Count > 0 && HeroPanel.AnimationsOn && IsHandleCreated && Visible) {
            if (wt == null) { wt = new FrameTimer(); wt.Interval = 15; wt.Tick += delegate { if (!sweep.Running) { wt.Stop(); flipped.Clear(); } Invalidate(); }; }
            sweep.Start(380f); wt.Start();
        } else flipped.Clear();
        Invalidate();
    }
    protected override void Dispose(bool disposing) { if (disposing && wt != null) wt.Dispose(); base.Dispose(disposing); }
    static readonly Dictionary<float, Font[]> fontCache = new Dictionary<float, Font[]>();   // Arrange runs often: fonts made once
    static Font[] Fonts(float s) {
        Font[] f;
        if (!fontCache.TryGetValue(s, out f)) { Font w = Th.H(s); f = new Font[] { new Font("Bahnschrift", w.SizeInPoints, FontStyle.Regular), w }; fontCache[s] = f; }
        return f;
    }
    // Lays the words out for width w; returns the height the control needs.
    public int Arrange(int w) {
        float k = DeviceDpi / 96f; if (k <= 0) k = 1;
        float lh = 0; int lines = 1;
        for (size = 11.5f; ; size -= 0.5f) {
            Font[] pair = Fonts(size); fText = pair[0]; fWord = pair[1];
            lh = (float)Math.Ceiling(fWord.GetHeight(DeviceDpi) + 7 * k);
            float gap = Th.TextW("a a" /*i18n-ok*/, fText) - Th.TextW("aa", fText), x = 0; int line = 0;
            for (int i = 0; i < toks.Count; ) {
                int j = i; float cw = 0;
                do {
                    var t = toks[j];
                    float tw = Th.TextW(t.Text, t.State == 0 ? fText : fWord) + (t.State >= 3 ? 14 * k : 0);
                    t.R = new RectangleF(cw, 0, (float)Math.Ceiling(tw), lh); cw += t.R.Width; j++;
                } while (j < toks.Count && !toks[j].Space);
                float sp = x > 0 ? gap : 0;
                if (x > 0 && x + sp + cw > w) { line++; x = 0; sp = 0; }
                for (int m = i; m < j; m++) toks[m].R = new RectangleF(x + sp + toks[m].R.X, line * lh, toks[m].R.Width, lh);
                x += sp + cw; i = j;
            }
            lines = line + 1;
            if (lines <= 3 || size <= 9.5f) break;
        }
        LineCount = lines;
        return (int)(lines * lh);
    }

    public Rectangle WordRect(string key) { foreach (var t in toks) if (t.State != 0 && t.Key == key) return Rectangle.Round(t.R); return Rectangle.Empty; }
    int At(Point p) { for (int i = 0; i < toks.Count; i++) if (toks[i].State != 0 && toks[i].R.Contains(p)) return i; return -1; }
    protected override void OnMouseMove(MouseEventArgs e) { int h = At(e.Location); if (h != hot) { hot = h; Cursor = h >= 0 ? Cursors.Hand : Cursors.Default; Invalidate(); } base.OnMouseMove(e); }
    protected override void OnMouseLeave(EventArgs e) { if (hot >= 0) { hot = -1; Invalidate(); } base.OnMouseLeave(e); }
    protected override void OnMouseUp(MouseEventArgs e) { if (e.Button == MouseButtons.Left) Press(e.Location); base.OnMouseUp(e); }
    public void Press(Point p) {
        int i = At(p); if (i < 0) return;
        ClickedKey = toks[i].Key;
        if (WordClicked != null) WordClicked(this, EventArgs.Empty);
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g);
        Color bg = Th.BgOf(this); Th.Back(g, this);
        if (fText == null) return;
        float k = DeviceDpi / 96f; if (k <= 0) k = 1;
        var sf = new StringFormat(StringFormat.GenericTypographic) { LineAlignment = StringAlignment.Center };
        sf.FormatFlags |= StringFormatFlags.NoWrap;
        for (int i = 0; i < toks.Count; i++) {
            var t = toks[i]; var r = t.R;
            if (t.State == 0) { Th.DrawText(g, t.Text, fText, Th.Muted, new RectangleF(r.X, r.Y, r.Width + 4, r.Height), sf); continue; }
            bool locked = t.State >= 3, on = t.State == 1 || t.State == 3, over = i == hot && !locked;
            Color ink = on ? Th.Text : (over ? Th.Text : Th.Muted);
            float x = r.X;
            if (locked) {
                float ly = r.Y + r.Height / 2f - 5;
                using (var pen = new Pen(Th.Muted, 1.3f)) g.DrawArc(pen, x + 2, ly, 5, 7, 180, 180);
                using (var b = new SolidBrush(Th.Muted)) g.FillRectangle(b, x + 0.5f, ly + 3.5f, 8, 6);
                x += 14 * k;
            }
            // the underline: a faint rule (clickable), the accent over it when on
            float uh = (over ? 3f : 2f) * k, uy = r.Bottom - 4 * k, uw = r.Right - x;
            using (var b = new SolidBrush(over ? Th.Mix(Th.Line, Th.Text, 0.35f) : Th.Line)) g.FillRectangle(b, x, uy, uw, uh);
            float part = on ? 1f : 0f;
            if (flipped.Contains(t.Key) && !locked) { float p = Ease.Sweep(sweep.P); part = on ? p : 1f - p; }
            if (part > 0.01f) {
                var line = new RectangleF(x, uy, uw * part, uh);
                using (var b = Th.Light ? new SolidBrush(Color.FromArgb(locked ? 128 : 255, Th.AccLine)) : Th.AccentBrush(new RectangleF(x, uy, uw, uh), 0f, 0f, locked ? 128 : 255)) g.FillRectangle(b, line);
            }
            Th.DrawText(g, t.Text, fWord, ink, new RectangleF(x, r.Y, r.Right - x + 4, r.Height), sf);
        }
    }
}

// A module's own content in miniature (Home rows, Library cards): "aspect", "colours", "cross", "keys". r is 28 x 20.
// Same 1.5 px line weight as the icons.
public static class HomePreview {
    public static void Draw(Graphics g, string Preview, float[] PV, CrossDoc PreviewCross, RectangleF r, Color bg) {
        PV = PV ?? new float[0]; Preview = Preview ?? "";
        var st = g.Save(); g.SmoothingMode = SmoothingMode.AntiAlias;
        Color ink = Th.Text, faint = Th.Mix(bg, Th.Text, 0.35f);
        if (Preview == "aspect") {
            // the screen (16:9) and the picture the game draws (w:h) stretched across it: the narrower box, filled
            var outer = new RectangleF(r.X + 0.5f, r.Y + 2.5f, 28f, 15.75f);
            float aw = PV.Length >= 2 && PV[1] > 0 ? PV[0] / PV[1] : 4f / 3f;
            float iw = Math.Min(outer.Width, outer.Height * aw);
            var inner = new RectangleF(outer.X + (outer.Width - iw) / 2f, outer.Y, iw, outer.Height);
            using (var b = new SolidBrush(Color.FromArgb(46, ink))) g.FillRectangle(b, inner);
            using (var pen = new Pen(faint, 1.2f)) { g.DrawLine(pen, inner.X, inner.Y + 1, inner.X, inner.Bottom - 1); g.DrawLine(pen, inner.Right, inner.Y + 1, inner.Right, inner.Bottom - 1); }
            using (var p = Th.Round(outer, 2.5f)) using (var pen = new Pen(ink, 1.5f)) g.DrawPath(pen, p);
            // arrows out to the edges: the 4:3 picture fills the screen
            using (var pen = new Pen(ink, 1.3f)) {
                pen.StartCap = pen.EndCap = LineCap.Round; float my = outer.Y + outer.Height / 2f;
                g.DrawLine(pen, inner.X - 0.5f, my, outer.X + 3f, my); g.DrawLine(pen, outer.X + 3f, my, outer.X + 5f, my - 2f); g.DrawLine(pen, outer.X + 3f, my, outer.X + 5f, my + 2f);
                g.DrawLine(pen, inner.Right + 0.5f, my, outer.Right - 3f, my); g.DrawLine(pen, outer.Right - 3f, my, outer.Right - 5f, my - 2f); g.DrawLine(pen, outer.Right - 3f, my, outer.Right - 5f, my + 2f);
            }
        } else if (Preview == "colours") {
            // the colour curve sampled at shadows / mid-tones / highlights as a grey swatch
            float b0 = PV.Length > 0 ? PV[0] : 0f, c0 = PV.Length > 1 ? PV[1] / 100f : 1f, g0 = PV.Length > 2 ? PV[2] / 100f : 1f;
            Func<float, Color> at = delegate(float x) {
                double v = Math.Pow(x, 1.0 / Math.Max(0.3, g0)); v = (v - 0.5) * c0 + 0.5 + b0 / 100.0;
                int k = Math.Max(0, Math.Min(255, (int)(v * 255))); return Color.FromArgb(k, k, k);
            };
            var sw = new RectangleF(r.X + 1f, r.Y + 3f, 26f, 14f);
            using (var lb = new LinearGradientBrush(sw, Color.Black, Color.White, 0f)) {
                var cb = new ColorBlend(5);
                cb.Colors = new Color[] { at(0.02f), at(0.25f), at(0.5f), at(0.75f), at(0.98f) };
                cb.Positions = new float[] { 0f, 0.25f, 0.5f, 0.75f, 1f };
                lb.InterpolationColors = cb;
                using (var p = Th.Round(sw, 4f)) { g.FillPath(lb, p); using (var pen = new Pen(Th.Mix(bg, ink, 0.5f), 1f)) g.DrawPath(pen, p); }
            }
        } else if (Preview == "cross" && PreviewCross != null) {
            CrossBg.Thumb(g, PreviewCross, new Rectangle((int)r.X + 2, (int)(r.Y + r.Height / 2f) - 12, 24, 24), 0, 1, 5f);
            using (var p = Th.Round(new RectangleF(r.X + 2.5f, r.Y + r.Height / 2f - 11.5f, 23, 23), 5f)) using (var pen = new Pen(Th.Mix(bg, ink, 0.18f), 1f)) g.DrawPath(pen, p);
        } else if (Preview == "keys") {
            // W A S D: three keys under one
            float k = 8.5f, gap = 1.6f, x0 = r.X + (r.Width - (3 * k + 2 * gap)) / 2f, y0 = r.Y + 1f;
            var keys = new RectangleF[] { new RectangleF(x0 + k + gap, y0, k, k), new RectangleF(x0, y0 + k + gap, k, k), new RectangleF(x0 + k + gap, y0 + k + gap, k, k), new RectangleF(x0 + 2 * (k + gap), y0 + k + gap, k, k) };
            foreach (var kr in keys) using (var p = Th.Round(kr, 2f)) { using (var b = new SolidBrush(Color.FromArgb(40, ink))) g.FillPath(b, p); using (var pen = new Pen(ink, 1.2f)) g.DrawPath(pen, p); }
        }
        g.Restore(st);
    }
}

// Small pill with a label and a chevron ("Preset  Tryhard"): opens a menu (Click). PreferredWidth fits its text.
public class DropChip : Control {
    public string Label = "";
    bool hot; float hv; FrameTimer tm = new FrameTimer();
    Font fLabel = Th.F(9.5f, FontStyle.Regular), fValue = Th.Semi(9.5f);
    public DropChip() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        SetStyle(ControlStyles.StandardDoubleClick, false);
        Cursor = Cursors.Hand; Size = new Size(160, 30);
        tm.Interval = 15;
        tm.Tick += delegate { bool a = Th.Approach(ref hv, hot ? 1f : 0f, 0.3f); Invalidate(); if (!a) tm.Stop(); };
    }
    public int PreferredWidth { get { int lw = HText.Width(Label, fLabel); return 12 + (lw > 0 ? lw + 8 : 0) + HText.Width(Text, fValue) + 30; } }
    protected override void OnTextChanged(EventArgs e) { Invalidate(); base.OnTextChanged(e); }
    protected override void OnMouseEnter(EventArgs e) { hot = true; tm.Start(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { hot = false; tm.Start(); base.OnMouseLeave(e); }
    protected override void Dispose(bool disposing) { if (disposing) tm.Dispose(); base.Dispose(disposing); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g);
        Color bg = Th.BgOf(this); Th.Back(g, this);
        using (var p = Th.Cut(new RectangleF(0.5f, 0.5f, Width - 1, Height - 1), 8)) {
            if (hv > 0.01f) using (var b = new SolidBrush(Color.FromArgb((int)(255 * hv), 24, 24, 29))) g.FillPath(b, p);
            using (var pen = new Pen(Th.Mix(Th.N(40, 40, 48), Th.N(72, 72, 84), hv))) g.DrawPath(pen, p);
        }
        int x = 12, lw = HText.Width(Label, fLabel);
        if (lw > 0) { HText.Draw(g, Label, fLabel, Th.N(150, 150, 162), new Rectangle(x, 0, lw + 2, Height)); x += lw + 8; }
        HText.Draw(g, Text, fValue, Th.Text, new Rectangle(x, 0, Math.Max(10, Width - x - 28), Height));
        float cx = Width - 15, cy = Height / 2f;
        using (var pen = new Pen(Th.Mix(Th.N(150, 150, 162), Th.Text, hv), 1.5f)) {
            pen.StartCap = pen.EndCap = LineCap.Round; pen.LineJoin = LineJoin.Round;
            g.DrawLines(pen, new PointF[] { new PointF(cx - 3.5f, cy - 1.6f), new PointF(cx, cy + 1.9f), new PointF(cx + 3.5f, cy - 1.6f) });
        }
    }
}

// Shared empty state art (docs\REVIEW-v1-beauty.md 26): the page's line icon in a 72 px soft circle. The title, the one
// line and the button are laid out under it by Add-EmptyState (src\app\UiKit.ps1), centred in the card.
public class EmptyArt : Control {
    public string Icon = "";
    public EmptyArt() { SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true); Size = new Size(72, 72); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Color bg = Th.BgOf(this); Th.Back(g, this);
        float d = Math.Min(Width, Height) - 1f, x = (Width - d) / 2f, y = (Height - d) / 2f;
        using (var b = new SolidBrush(Th.Mix(bg, Th.Text, 0.06f))) g.FillEllipse(b, x, y, d, d);
        using (var pen = new Pen(Th.Mix(bg, Th.Text, 0.12f))) g.DrawEllipse(pen, x, y, d, d);
        float s = d * 0.46f;
        UiIcons.Draw(g, Icon, new RectangleF(Width / 2f - s / 2f, Height / 2f - s / 2f, s, s), Th.Mix(bg, Th.Text, 0.8f), 1f);
    }
}
// Home left column (docs\looks\v2.html): Active = a solid lime block with a slanted right edge and dark text; Normal = no
// fill, a thin rule on the right. Draws its own text (title, since, the resolution on two lines, refresh, preset, reason,
// the quick-menu hint); the Activate / Back to normal button is a child placed by the page.
public class HeroPanel : Panel {
    bool active;
    public string Title = "", Sub = "", Res1 = "", Res2 = "", Detail = "", PresetLabel = "", PresetName = "", Reason = "", Hint = "";
    string target = "";   // the resolution Activate will switch to, said small after the current one ("" = none)
    public string Target { get { return target; } set { value = value ?? ""; if (value != target) { target = value; Invalidate(); } } }
    public int ButtonTop = 0;   // where the child button starts (the hint goes under it)
    public event EventHandler PresetClicked;
    public event EventHandler HintClicked;   // the line "F8 opens the quick menu" is a link
    Rectangle hintRect = Rectangle.Empty; bool hintHot;
    bool presetHot;
    public HeroPanel() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        BackColor = Th.Bg;
    }
    public bool Active { get { return active; } set { if (active == value || animT.Enabled) return; active = value; BackColor = value ? Th.Accent : Th.Bg; Invalidate(true); } }
    // The Activate sweep (docs\looks\animations.html, "1. Balayage"): the lime block sweeps in from the left in 450 ms
    // (cubic-bezier(.7,0,.2,1)), the name slides in from 60 px to the left with a fade at +120 ms, the resolution lines at
    // +240 ms; Back to normal sweeps it out. Paint only (no work waits on it); off when Windows animations are off.
    FrameTimer animT = new FrameTimer(); double animStart, swapStart = -100000; bool animating; string oldName = "";   // start -1 = at the next frame
    double boxStart = -100000; string oldPreset = "";
    void Frames() {
        if (animT.Interval != 15) { animT.Interval = 15; animT.Tick += delegate {
            double now = FrameClock.Now;
            if (animStart == -1) animStart = now; if (swapStart == -1) swapStart = now; if (boxStart == -1) boxStart = now;
            if (now - animStart > 760 && now - swapStart > 460 && now - boxStart > 480) { animT.Stop(); animating = false; }
            Invalidate(); }; }
        animT.Start();
    }
    public static bool AnimationsOn { get { try { return SystemInformation.UIEffectsEnabled && SystemInformation.IsMenuAnimationEnabled && !Th.LowFx; } catch { return true; } } }
    public void SetActive(bool value, bool animate) {
        animate = animate && AnimationsOn && IsHandleCreated && Visible;
        active = value; BackColor = value ? Th.Accent : Th.Bg;
        if (animate) {
            animStart = -1; animating = true; Frames();
        } else { animT.Stop(); animating = false; }
        Invalidate(true);
    }
    float AnimMs { get { return !animating ? 1e6f : (animStart == -1 ? 0f : (float)(FrameClock.Now - animStart)); } }
    static float Bez(float x) {   // cubic-bezier(.7, 0, .2, 1): x -> y
        if (x <= 0) return 0; if (x >= 1) return 1;
        float lo = 0, hi = 1, tt = x;
        for (int i = 0; i < 22; i++) { tt = (lo + hi) / 2; float bx = 3 * (1 - tt) * (1 - tt) * tt * 0.7f + 3 * (1 - tt) * tt * tt * 0.2f + tt * tt * tt; if (bx < x) lo = tt; else hi = tt; }
        return 3 * (1 - tt) * tt * tt + tt * tt * tt;
    }
    static float EaseOut(float x) { x = Math.Max(0, Math.Min(1, x)); return 1 - (1 - x) * (1 - x) * (1 - x); }
    float Cover { get { float p = Bez(AnimMs / 450f); return active ? p : 1 - p; } }
    float Slide(float delay) { return active ? EaseOut((AnimMs - delay) / 450f) : 1f; }
    public float Slant { get { return Math.Min(34f, Width * 0.1f); } }
    Color InkC { get { return active ? Th.Ink : Th.Text; } }
    Color DimC { get { return active ? Color.FromArgb(200, Th.Ink) : Th.Muted; } }
    static Font Px(Font proto, float px) { return new Font(proto.FontFamily, Math.Max(6f, px), proto.Style, GraphicsUnit.Pixel); }
    // the resolution size: as big as the column and the free height allow (86 px at 100 %, never clipped when scaled)
    // the big name: as large as the column allows (shrinks for long names; ellipsis only as a last resort)
    float NamePx(Graphics g, Font proto, float max) {
        float px = max;
        using (var f = Px(proto, 100f)) {
            float w = Th.TextW(Res1, f) / 100f;
            if (w > 0) px = Math.Min(px, (Width - Slant - 52f * g.DpiY / 96f) / (w * 1.04f));
        }
        return Math.Max(20f * g.DpiY / 96f, px);
    }    public RectangleF PresetRect;
    public void SetTexts(string title, string sub, string res1, string res2, string detail, string presetLabel, string presetName, string reason, string hint) {
        if (title == Title && sub == Sub && res1 == Res1 && res2 == Res2 && detail == Detail && presetLabel == PresetLabel && presetName == PresetName && reason == Reason && hint == Hint) return;
        // preset changed (docs\looks\animations-2.html, 10): the old name slides up and out, the new one comes up from below
        if (!string.IsNullOrEmpty(Res1) && (res1 ?? "") != Res1 && title == Title && AnimationsOn && IsHandleCreated && Visible) { oldName = Res1; swapStart = -1; animating = true; animStart = FrameClock.Now - 2000; Frames(); }
        if (!string.IsNullOrEmpty(PresetName) && (presetName ?? "") != PresetName && AnimationsOn && IsHandleCreated && Visible) { oldPreset = PresetName; boxStart = -1; if (!animating) { animating = true; animStart = FrameClock.Now - 2000; } Frames(); }
        Title = title ?? ""; Sub = sub ?? ""; Res1 = res1 ?? ""; Res2 = res2 ?? ""; Detail = detail ?? ""; PresetLabel = presetLabel ?? ""; PresetName = presetName ?? ""; Reason = reason ?? ""; Hint = hint ?? ""; if (Hint.Length == 0) hintRect = Rectangle.Empty;
        AccessibleName = Title + ". " + Sub + ". " + Res1 + ". " + Res2 + " " + Target + ". " + Detail;
        Invalidate();
    }
    static void Italic(Graphics g, string s, Font f, Color c, RectangleF r) {
        var st = g.Save();
        g.TranslateTransform(r.X, r.Bottom); g.MultiplyTransform(new Matrix(1, 0, -0.2f, 1, 0, 0)); g.TranslateTransform(-r.X, -r.Bottom);
        using (var sf = Th.Typo(false)) { sf.LineAlignment = StringAlignment.Near; using (var b = new SolidBrush(c)) g.DrawString(s, f, b, r, sf); }
        g.Restore(st);
    }
    // The big italic name as one path: the theme's text colour (or the Titles colours), dark where the accent sweep has passed.
    void DrawName(Graphics g, string s, Font proto, float px, RectangleF r, float cover, RectangleF limit) {
        if (string.IsNullOrEmpty(s)) return;
        // Winding: the font's glyphs are made of overlapping parts (y, d, T); the default fill would cut holes where they cross
        using (var path = new GraphicsPath(FillMode.Winding)) {
            using (var sf = Th.Typo(false)) {
                sf.LineAlignment = StringAlignment.Near; sf.Trimming = StringTrimming.EllipsisCharacter; sf.FormatFlags |= StringFormatFlags.NoWrap;
                path.AddString(s, proto.FontFamily, (int)proto.Style, px, r, sf);
            }
            float by = r.Y + px;
            using (var m = new Matrix(1, 0, -0.2f, 1, 0.2f * by, 0)) path.Transform(m);
            using (var swept = new GraphicsPath()) {
                float tr = cover * Width;
                swept.AddPolygon(new PointF[] { new PointF(-1, -1), new PointF(tr, -1), new PointF(tr - Slant, Height + 1), new PointF(-1, Height + 1) });
                if (cover < 0.999f) {
                    var st = g.Save();
                    if (!limit.IsEmpty) g.SetClip(limit);
                    if (cover > 0.001f) g.SetClip(swept, CombineMode.Exclude);
                    RectangleF box = path.GetBounds(); if (box.Width < 1f || box.Height < 1f) box = r;
                    using (var b = Th.TitleBrush(box, 255)) g.FillPath(b, path);
                    g.Restore(st);
                }
                if (cover > 0.001f) {
                    var st = g.Save();
                    if (!limit.IsEmpty) g.SetClip(limit);
                    g.SetClip(swept, CombineMode.Intersect);
                    using (var b = new SolidBrush(Th.Ink)) g.FillPath(b, path);
                    g.Restore(st);
                }
            }
        }
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g);
        float s = Slant, k = g.DpiY / 96f;
        float cover = Cover;
        Th.Surface(g, this, Th.Bg);
        if (cover > 0.001f) {
            float tr = cover * Width;
            using (var b = Th.AccentBrush(new RectangleF(0, 0, Width, Height))) g.FillPolygon(b, new PointF[] { new PointF(-1, -1), new PointF(tr, -1), new PointF(tr - s, Height + 1), new PointF(-1, Height + 1) });
        }
        if (cover < 0.999f) using (var pen = new Pen(Th.Line)) g.DrawLine(pen, Width - 1, 0, Width - 1, Height);
        float rA = Slide(240);
        float x = 32 * k, w = Width - s - x - 16 * k, y = 28 * k;
        Font hp = Th.H(10f);
        using (var ft = Px(hp, 24 * k)) { Italic(g, Title, ft, active ? Th.Ink : Th.Muted, new RectangleF(x, y, w + 20, 34 * k)); }
        y += 36 * k;
        Font body = Th.Reg(10.5f), small = Th.Reg(9.5f);
        using (var sf = Th.Typo(true)) {
            sf.LineAlignment = StringAlignment.Near;
            using (var b = new SolidBrush(DimC)) g.DrawString(Sub, body, b, new RectangleF(x, y, w, 22 * k), sf);
            // the preset picker, right under the state: an angular box with the chosen preset (a click opens the list)
            PresetRect = RectangleF.Empty;
            if (PresetName.Length > 0) {
                y += 24 * k;
                float bh = 42 * k, bw = Math.Min(w, 240 * k), sk = 9 * k;
                var pts = new PointF[] { new PointF(x + sk, y), new PointF(x + bw, y), new PointF(x + bw - sk, y + bh), new PointF(x, y + bh) };
                using (var b = active ? new SolidBrush(presetHot ? Th.Mix(Th.Ink, Th.Accent, 0.15f) : Th.Ink) : Th.PanelBrush(new RectangleF(x, y, bw, bh), presetHot ? Th.Mix(Th.Card2, Th.Accent, 0.18f) : Th.Card2)) g.FillPolygon(b, pts);
                if (!active) using (var pen = new Pen(Th.AccLine, 1.6f * k)) g.DrawPolygon(pen, pts);
                Color pc = active ? Th.Accent : Th.Text;
                using (var f = Th.H(12.5f)) using (var nf = Th.Typo(true)) using (var b = new SolidBrush(pc)) {
                    nf.LineAlignment = StringAlignment.Center;
                    float bp = boxStart == -1 ? 0f : Ease.Clamp((float)(FrameClock.Now - boxStart) / 450f);
                    var tr0 = new RectangleF(x + sk + 10 * k, y + 1, bw - sk * 2 - 42 * k, bh);
                    if (bp >= 1f) g.DrawString(PresetName, f, b, tr0, nf);
                    else {
                        var st0 = g.Save(); g.SetClip(new RectangleF(x, y, bw, bh));
                        float e0 = Ease.Sweep(bp);
                        g.DrawString(oldPreset, f, b, new RectangleF(tr0.X, tr0.Y - bh * e0, tr0.Width, bh), nf);
                        g.DrawString(PresetName, f, b, new RectangleF(tr0.X, tr0.Y + bh * (1f - e0), tr0.Width, bh), nf);
                        float x0 = x - bw + 2f * bw * e0;
                        using (var wb = new SolidBrush(Color.FromArgb((int)(150 * (1f - Math.Abs(2f * bp - 1f))), active ? Th.Accent : Th.Accent))) g.FillPolygon(wb, new PointF[] { new PointF(x0 + sk, y), new PointF(x0 + bw, y), new PointF(x0 + bw - sk, y + bh), new PointF(x0, y + bh) });
                        g.Restore(st0);
                    }
                }
                float ax = x + bw - sk - 18 * k, ay = y + bh / 2f;
                using (var b = new SolidBrush(active ? Th.Accent : Th.AccLine)) g.FillPolygon(b, new PointF[] { new PointF(ax - 5 * k, ay - 2.5f * k), new PointF(ax + 5 * k, ay - 2.5f * k), new PointF(ax, ay + 4 * k) });
                PresetRect = new RectangleF(x, y, bw, bh);
                y += bh;
            }
            float bottom = (ButtonTop > 0 ? ButtonTop : Height - 110 * k) - 20 * k;
            // the big name (the preset: solid, turned dark by the Activate sweep), then the resolution, the detail line, the reason
            float infoH = 30 * k + 16 * k + 26 * k + (Reason.Length > 0 ? 40 * k : 0);
            float top = y + Math.Max(24 * k, Math.Min(70 * k, (bottom - y - infoH) * 0.25f));
            float px = NamePx(g, hp, (float)Math.Floor(Math.Max(24 * k, Math.Min(bottom - top - infoH, 80 * k))) * 0.85f);
            {
                float nx = x - px * 0.04f + px * 0.16f, nw = Width - s - x - 4 * k;
                float sp = swapStart == -1 ? 0f : (float)Math.Min(1.0, (FrameClock.Now - swapStart) / 420.0);
                if (sp < 1f) {
                    float e2 = Bez(sp), h2 = px * 1.25f;
                    var cl = new RectangleF(0, top - 2, Width, h2 + 4);
                    DrawName(g, oldName, hp, px, new RectangleF(nx, top - h2 * e2, nw, px * 1.3f), cover, cl);
                    DrawName(g, Res1, hp, px, new RectangleF(nx, top + h2 * (1 - e2), nw, px * 1.3f), cover, cl);
                } else DrawName(g, Res1, hp, px, new RectangleF(nx, top, nw, px * 1.3f), cover, RectangleF.Empty);
                y = top + px * 1.12f + 14 * k;
            }
            {
                // "1920 × 1080 → 1440 × 1080": the target smaller and quieter; both shrink to stay in the column
                float big = (Target.Length > 0 ? 25f : 30f) * k, small2 = 16f * k;
                if (Target.Length > 0) using (var a = Px(hp, big)) using (var c = Px(hp, small2)) {
                    float need = Th.TextW(Res2, a) + 8 * k + Th.TextW(Target, c);
                    if (need > w && need > 0) { big *= w / need; small2 *= w / need; }
                }
                float rx = x - 60 * k * (1 - rA), rw = w;
                using (var fres = Px(hp, big)) {
                    using (var b = new SolidBrush(Color.FromArgb((int)(255 * rA), InkC))) g.DrawString(Res2, fres, b, new RectangleF(rx, y, rw + 20 * k, 40 * k), sf);
                    if (Target.Length > 0) using (var ft2 = Px(hp, small2)) using (var b = new SolidBrush(Color.FromArgb((int)(DimC.A * rA), DimC)))
                        g.DrawString(Target, ft2, b, new RectangleF(rx + Th.TextW(Res2, fres) + 8 * k, y + (big - small2) * 0.85f, rw, 30 * k), sf);
                }
            }
            y += 42 * k;            using (var b = new SolidBrush(Color.FromArgb((int)(DimC.A * rA), DimC))) g.DrawString(Detail, body, b, new RectangleF(x - 60 * k * (1 - rA), y, w, 22 * k), sf);
            y += 26 * k;
            if (Reason.Length > 0) {
                var sw = Th.Typo(false); sw.LineAlignment = StringAlignment.Near; sw.Trimming = StringTrimming.EllipsisWord; sw.FormatFlags &= ~StringFormatFlags.NoWrap;
                using (var b = new SolidBrush(DimC)) g.DrawString(Reason, small, b, new RectangleF(x, y, w, Math.Max(20 * k, bottom - y + 16 * k)), sw);
                sw.Dispose();
            }
            if (Hint.Length > 0 && ButtonTop > 0) {
                sf.Alignment = StringAlignment.Center;
                var hr = new RectangleF(x, Height - 40 * k, Width - s - 30 * k - x, 22 * k);
                var hz = g.MeasureString(Hint, small, (int)hr.Width, sf); int hw = (int)Math.Ceiling(hz.Width), hh = (int)Math.Ceiling(hz.Height);
                hintRect = HintClicked != null ? new Rectangle((int)(hr.X + (hr.Width - hw) / 2) - 4, (int)hr.Y - 2, hw + 8, hh + 4) : Rectangle.Empty;
                using (var b = new SolidBrush(DimC)) g.DrawString(Hint, small, b, hr, sf);
                if (HintClicked != null) using (var p = new Pen(Color.FromArgb(hintHot ? 255 : 130, DimC), 1)) g.DrawLine(p, hintRect.Left + 4, hintRect.Bottom - 2, hintRect.Right - 4, hintRect.Bottom - 2);
            }
        }
    }
    protected override void OnMouseMove(MouseEventArgs e) {
        bool hh2 = hintRect.Contains(e.Location); if (hh2 != hintHot) { hintHot = hh2; Cursor = hh2 ? Cursors.Hand : Cursors.Default; Invalidate(); }
        bool h = PresetRect.Contains(e.Location);
        if (h != presetHot) { presetHot = h; if (!hintHot) Cursor = h ? Cursors.Hand : Cursors.Default; Invalidate(); }
        base.OnMouseMove(e);
    }
    protected override void OnMouseLeave(EventArgs e) { if (presetHot || hintHot) { presetHot = false; hintHot = false; Cursor = Cursors.Default; Invalidate(); } base.OnMouseLeave(e); }
    protected override void OnMouseUp(MouseEventArgs e) {
        if (e.Button == MouseButtons.Left && PresetRect.Contains(e.Location) && PresetClicked != null) PresetClicked(this, EventArgs.Empty);
        if (e.Button == MouseButtons.Left && hintRect.Contains(e.Location) && HintClicked != null) HintClicked(this, EventArgs.Empty);
        base.OnMouseUp(e);
    }
    public void ClickPreset() { if (PresetClicked != null) PresetClicked(this, EventArgs.Empty); }
    public void ClickHint() { if (HintClicked != null) HintClicked(this, EventArgs.Empty); }
}

// A section title (docs\looks\v2.html): italic Bahnschrift title, a quiet count on the right, a 2 px rule under it.
public class SectionHead : Control {
    public string Count = "";
    public SectionHead() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.SupportsTransparentBackColor, true);
        Size = new Size(400, 40);
    }
    protected override void OnTextChanged(EventArgs e) { Invalidate(); base.OnTextChanged(e); }
    public void SetCount(string c) { if (c != Count) { Count = c ?? ""; Invalidate(); } }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        float k = g.DpiY / 96f;
        using (var f = new Font(Th.H(10f).FontFamily, 20f * k, Th.H(10f).Style, GraphicsUnit.Pixel)) {
            var st = g.Save();
            float by = Height - 10 * k;
            g.TranslateTransform(0, by); g.MultiplyTransform(new Matrix(1, 0, -0.2f, 1, 0, 0)); g.TranslateTransform(0, -by);
            using (var sf = Th.Typo(true)) { sf.LineAlignment = StringAlignment.Far; using (var b = Th.TitleBrush(new RectangleF(4, 0, Math.Max(40f, Th.TextW(Text, f)), by + 4 * k), 255)) g.DrawString(Text, f, b, new RectangleF(4, 0, Width - 100, by + 4 * k), sf); }
            g.Restore(st);
        }
        using (var sf = Th.Typo(true)) {
            sf.LineAlignment = StringAlignment.Far; sf.Alignment = StringAlignment.Far;
            using (var b = new SolidBrush(Th.Muted)) g.DrawString(Count, Th.Reg(9.5f), b, new RectangleF(0, 0, Width, Height - 8 * k), sf);
        }
        using (var b = new SolidBrush(Th.Text)) g.FillRectangle(b, 0, Height - 2, Width, 2);
    }
}
// A page title (docs\looks\v2.html): the module icon, the name in big italic Bahnschrift, a 2 px rule under the header.
public class PageTitle : Control {
    public string Icon = ""; public bool Rule = true, AutoWidth;
    // page open (docs\looks\animations-2.html, 5): the title slides in from 30 px to the left with a fade, 350 ms ease-out
    FrameTimer playT; Tween play;
    public void Play() {
        if (!HeroPanel.AnimationsOn || !IsHandleCreated) return;
        if (playT == null) { playT = new FrameTimer(); playT.Interval = 15; playT.Tick += delegate { if (!play.Running) playT.Stop(); Invalidate(); }; }
        play.Start(500f); playT.Start(); Invalidate();
    }
    float PlayMs { get { return playT != null && playT.Enabled ? play.Ms : 1e6f; } }
    public PageTitle() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        Size = new Size(600, 56);
    }
    Font TF { get { return new Font(Th.H(10f).FontFamily, 32f * DeviceDpi / 96f, Th.H(10f).Style, GraphicsUnit.Pixel); } }
    float IconW { get { return Icon.Length > 0 ? 40f * DeviceDpi / 96f : 0f; } }
    // where the title text ends (the page puts its on / off control after it)
    public int TextRight { get { using (var f = TF) return (int)Math.Ceiling(IconW + Th.TextW(Text, f) + 10); } }
    protected override void OnTextChanged(EventArgs e) { if (AutoWidth && IsHandleCreated) Width = TextRight + 4; Invalidate(); base.OnTextChanged(e); }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); if (AutoWidth) Width = TextRight + 4; }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        float k = DeviceDpi / 96f, by = Height - 12 * k, ms = PlayMs, pt = Ease.Out(ms / 350f);
        g.TranslateTransform(-30f * k * (1 - pt), 0);
        if (Icon.Length > 0) UiIcons.Draw(g, Icon, new RectangleF(2, by - 30 * k, 26 * k, 26 * k), Th.Text, 1.3f);
        using (var f = TF) {
            var st = g.Save();
            g.TranslateTransform(0, by); g.MultiplyTransform(new Matrix(1, 0, -0.2f, 1, 0, 0)); g.TranslateTransform(0, -by);
            using (var sf = Th.Typo(true)) { sf.LineAlignment = StringAlignment.Far; using (var b = Th.TitleBrush(new RectangleF(IconW + 6 * k, 0, Math.Max(40f, Th.TextW(Text, f)), by + 7 * k), (int)(255 * pt))) g.DrawString(Text, f, b, new RectangleF(IconW + 6 * k, 0, Width, by + 7 * k), sf); }
            g.Restore(st);
        }
        g.ResetTransform();
        if (Rule) using (var b = new SolidBrush(Th.Text)) g.FillRectangle(b, 0, Height - 2, Width * Ease.Sweep((ms - 50f) / 450f), 2);
    }
}
