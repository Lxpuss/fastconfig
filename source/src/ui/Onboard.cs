// The first run (src\app\Onboarding.ps1): accent side band, slanted progress, selection tiles with our own drawings,
// the warnings list, previews on the player's own screen picture, the key cap, the big Activate button, the card of the
// new preset, the "Let's build your first preset" screen and the wipe between two steps.
// Everything reads Th when it paints, so a theme picked in the first step shows at once. No logo of any game or brand:
// names are plain text (graphics card vendors tinted).
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Windows.Forms;

// Names of the graphics adapters Windows knows (primary first). Read only.
public static class GpuInfo {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct Device {
        public int cb;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceString;
        public int StateFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceID;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceKey;
    }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool EnumDisplayDevices(string dev, int i, ref Device d, int flags);
    public static string[] Names() {
        var list = new List<string>();
        for (int i = 0; i < 16; i++) {
            var d = new Device(); d.cb = Marshal.SizeOf(typeof(Device));
            if (!EnumDisplayDevices(null, i, ref d, 0)) break;
            string n = d.DeviceString ?? "";
            if (n.Length == 0 || (d.StateFlags & 0x8) != 0 || list.Contains(n)) continue;   // mirroring drivers
            if ((d.StateFlags & 0x4) != 0) list.Insert(0, n); else list.Add(n);
        }
        return list.ToArray();
    }
}

// Base of the painted controls: double buffered, one tween for its own entrance / selection.
public abstract class OnbBase : Control {
    protected Tween tw; FrameTimer tm;
    protected OnbBase() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        SetStyle(ControlStyles.StandardDoubleClick, false);
    }
    protected bool CanAnimate { get { return HeroPanel.AnimationsOn && IsHandleCreated && Visible; } }
    protected void Play(float ms) {
        if (!CanAnimate) { tw.Stop(); Invalidate(); return; }
        if (tm == null) { tm = new FrameTimer(); tm.Interval = 15; tm.Tick += delegate { if (!tw.Running) tm.Stop(); Invalidate(); }; }
        tw.Start(ms); tm.Start(); Invalidate();
    }
    protected float Progress { get { return tm != null && tm.Enabled ? Ease.Sweep(tw.P) : 1f; } }
    protected override void Dispose(bool disposing) { if (disposing && tm != null) tm.Dispose(); base.Dispose(disposing); }
    protected static void Text_(Graphics g, string s, Font f, Color c, RectangleF r, StringAlignment h, StringAlignment v, bool wrap) {
        if (string.IsNullOrEmpty(s)) return;
        using (var sf = new StringFormat()) using (var b = new SolidBrush(c)) {
            sf.Alignment = h; sf.LineAlignment = v; sf.Trimming = StringTrimming.EllipsisWord;
            if (!wrap) sf.FormatFlags |= StringFormatFlags.NoWrap;
            g.DrawString(s, f, b, r, sf);
        }
    }
}

// The accent band on the left: logo, "STEP 3 / 12", title, one sentence and the way out.
public class OnbBand : OnbBase {
    string number = "", title = "", desc = "";
    public string Link = "", StepWord = "STEP" /*i18n-ok*/, Total = "";
    public event EventHandler LinkClicked;
    RectangleF linkAt; bool over;
    public string Title { get { return title; } }
    public string Number { get { return number; } }
    public void Set(string n, string t, string d) {
        bool moved = n != number || t != title;
        number = n ?? ""; title = t ?? ""; desc = d ?? "";
        AccessibleName = title; AccessibleDescription = desc;
        if (moved) Play(420f); else Invalidate();
    }
    protected override void OnMouseMove(MouseEventArgs e) {
        bool o = Link.Length > 0 && linkAt.Contains(e.Location);
        if (o != over) { over = o; Cursor = o ? Cursors.Hand : Cursors.Default; Invalidate(); }
        base.OnMouseMove(e);
    }
    protected override void OnMouseLeave(EventArgs e) { over = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) {
        if (e.Button == MouseButtons.Left && Link.Length > 0 && linkAt.Contains(e.Location) && LinkClicked != null) LinkClicked(this, EventArgs.Empty);
        base.OnMouseDown(e);
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g);
        using (var b = Th.AccentBrush(new RectangleF(-1, -1, Width + 2, Height + 2))) g.FillRectangle(b, ClientRectangle);
        Color ink = Th.OnAccent;
        // mark: the slanted F in a tile of the text colour on the accent
        using (var tile = Th.Round(new RectangleF(34, 30, 28, 28), 6)) using (var b = new SolidBrush(ink)) g.FillPath(b, tile);
        var st = g.Save();
        var m = new Matrix(); m.Translate(34, 30 + 14); m.Multiply(new Matrix(1, 0, -0.22f, 1, 0, 0)); m.Translate(0, -14);
        g.MultiplyTransform(m);
        using (var b = new SolidBrush(Th.Accent)) { g.FillRectangle(b, 9.7f, 6.4f, 3.8f, 15.8f); g.FillRectangle(b, 9.7f, 6.4f, 11.4f, 3.8f); g.FillRectangle(b, 9.7f, 13f, 7.9f, 3.3f); }
        g.Restore(st);
        Text_(g, "FastConfig", Th.H(12f), ink, new RectangleF(72, 30, 200, 28), StringAlignment.Near, StringAlignment.Center, false);
        float p = Progress, dx = (1f - p) * -26f;
        int a = (int)(255 * Math.Min(1f, p * 1.3f));
        if (number.Length > 0) using (var step = new Font(Th.H(11f).FontFamily, 12f, FontStyle.Bold | FontStyle.Italic)) {
            string head = StepWord + " " + number;
            Text_(g, head, step, Color.FromArgb(a, ink), new RectangleF(32 + dx, 218, Width - 40, 24), StringAlignment.Near, StringAlignment.Far, false);
            if (Total.Length > 0) Text_(g, "/ " + Total, step, Color.FromArgb(a * 160 / 255, ink), new RectangleF(32 + dx + g.MeasureString(head, step).Width, 218, 80, 24), StringAlignment.Near, StringAlignment.Far, false);
        }
        Text_(g, title, Th.H(23f), Color.FromArgb(a, ink), new RectangleF(32 + dx, 250, Width - 56, 120), StringAlignment.Near, StringAlignment.Near, true);
        SizeF ts; using (var sf = new StringFormat()) ts = g.MeasureString(title, Th.H(23f), Width - 56, sf);
        Text_(g, desc, Th.Reg(11f), Color.FromArgb(a, ink), new RectangleF(32 + dx, 262 + ts.Height, Width - 56, 130), StringAlignment.Near, StringAlignment.Near, true);
        if (Link.Length > 0) {
            var f = Th.F(9.5f, over ? FontStyle.Underline : FontStyle.Bold);
            var s = g.MeasureString(Link, f);
            linkAt = new RectangleF(32, Height - 52, s.Width + 6, 26);
            Text_(g, Link, f, ink, linkAt, StringAlignment.Near, StringAlignment.Center, false);
        }
    }
}

// Slanted progress bars, one per step.
public class OnbProgress : OnbBase {
    int count = 1, index;
    public void Set(int i, int n) { n = Math.Max(1, n); bool moved = i != index || n != count; index = i; count = n; if (moved) Play(320f); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        float gap = 5f, w = (Width - gap * (count - 1) - 4f) / count, p = Progress;
        for (int i = 0; i < count; i++) {
            float x = i * (w + gap);
            using (var path = Th.Slash(x, 0, w, Height, 4f)) using (var b = new SolidBrush(Th.Line)) g.FillPath(b, path);
            float part = i < index ? 1f : (i == index ? p : 0f);
            if (part <= 0.02f) continue;
            using (var path = Th.Slash(x, 0, w * part, Height, 4f)) using (var b = Th.AccentBrush(new RectangleF(0, 0, Width, Height + 1))) g.FillPath(b, path);
        }
    }
}

// A selectable tile in the app's cut shape. Art: 0 text only, 1 keyboard + mouse, 2 controller, 10..13 crosshair styles.
public class OnbTile : OnbBase {
    bool sel, over;
    public string Title = "", Sub = "", Mark = "";
    public Color Tint = Color.Empty, Ink2 = Color.White;
    public int Art; public bool Check, Centre;
    public OnbTile() { SetStyle(ControlStyles.Selectable, true); TabStop = true; Cursor = Cursors.Hand; AccessibleRole = AccessibleRole.CheckButton; }
    public bool Selected {
        get { return sel; }
        set { if (sel == value) return; sel = value; if (value) Play(340f); else Invalidate(); }
    }
    public override string Text { get { return Title; } set { Title = value ?? ""; AccessibleName = Title; Invalidate(); } }
    protected override void OnMouseEnter(EventArgs e) { over = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { over = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
    protected override bool IsInputKey(Keys k) { return k == Keys.Space || base.IsInputKey(k); }
    protected override void OnKeyDown(KeyEventArgs e) { if (e.KeyCode == Keys.Space || e.KeyCode == Keys.Enter) { OnClick(EventArgs.Empty); e.Handled = true; } base.OnKeyDown(e); }
    public void PerformClick() { OnClick(EventArgs.Empty); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        float cut = Math.Min(14f, Height * 0.24f);
        var r = new RectangleF(0.75f, 0.75f, Width - 1.5f, Height - 1.5f);
        using (var path = Th.Cut(r, cut)) {
            using (var b = Th.PanelBrush(r, over ? Th.Mix(Th.Card2, Th.Text, 0.06f) : Th.Card2)) g.FillPath(b, path);
            if (sel) {
                var st = g.Save(); g.SetClip(path);
                float p = Progress, w = (Width + 20f) * p;
                using (var ab = Th.AccentBrush(r)) g.FillPolygon(ab, new PointF[] { new PointF(-10, 0), new PointF(w, 0), new PointF(w - 12, Height), new PointF(-10, Height) });
                g.Restore(st);
            }
            using (var pen = new Pen(sel ? Th.Accent : (Focused && ShowFocusCues ? Th.Text : Th.Line), Focused && ShowFocusCues ? 2f : 1f)) g.DrawPath(pen, path);
        }
        bool on = sel && Progress > 0.5f;
        Color ink = on ? Th.OnAccent : Th.Text, soft = on ? Th.Mix(Th.OnAccent, Th.Accent, 0.18f) : Th.Muted;
        Color name = Tint.IsEmpty || on ? ink : Th.Mix(Th.Text, Tint, 0.78f);   // selected: plain ink, a tint is unreadable on the accent
        if (!Tint.IsEmpty && !on && Th.Contrast(name, Th.Card2) < 3.0) name = Th.Mix(name, Th.Text, 0.55f);
        if (Art >= 10) { DrawCrosshair(g, Art - 10, new PointF(Width / 2f, (Height - 26) / 2f), on ? Th.OnAccent : Ink2, 1.15f); Text_(g, Title, Th.H(9.5f), ink, new RectangleF(4, Height - 30, Width - 8, 24), StringAlignment.Center, StringAlignment.Center, false); return; }
        if (Art == 1 || Art == 2) {
            if (Art == 1) DrawKeyboard(g, ink); else DrawPad(g, ink);
            Text_(g, Title, Th.H(12f), ink, new RectangleF(16, Height - 62, Width - 56, 26), StringAlignment.Near, StringAlignment.Center, false);
            Text_(g, Sub, Th.Reg(9.5f), soft, new RectangleF(16, Height - 36, Width - 24, 26), StringAlignment.Near, StringAlignment.Center, false);
            var box = new RectangleF(Width - 38, Height - 60, 22, 20);
            using (var bp = Th.Slash(box.X, box.Y, box.Width - 5, box.Height, 5f)) {
                using (var pen = new Pen(ink, 1.6f)) g.DrawPath(pen, bp);
                if (on) using (var pen = new Pen(ink, 2.4f)) g.DrawLines(pen, new PointF[] { new PointF(box.X + 6, box.Y + 10), new PointF(box.X + 10, box.Y + 14), new PointF(box.X + 17, box.Y + 6) });
            }
            return;
        }
        float right = Mark.Length > 0 || Check ? 26 : 10;
        if (Sub.Length == 0) {
            Text_(g, Title, Th.H(9.5f), name, new RectangleF(Centre ? 4 : 12, 0, Width - (Centre ? 8 : 12 + right), Height), Centre ? StringAlignment.Center : StringAlignment.Near, StringAlignment.Center, false);
        } else {
            Text_(g, Title, Th.H(11f), name, new RectangleF(14, 9, Width - 14 - right, 24), StringAlignment.Near, StringAlignment.Center, false);
            Text_(g, Sub, Th.Reg(9.5f), soft, new RectangleF(14, 35, Width - 22, Height - 40), StringAlignment.Near, StringAlignment.Near, true);
        }
        if (Mark.Length > 0) {
            var mr = new RectangleF(Width - 24, 6, 15, 15);
            using (var pen = new Pen(ink, 1.3f)) g.DrawEllipse(pen, mr);
            Text_(g, Mark, Th.F(8f, FontStyle.Bold), ink, new RectangleF(mr.X - 3, mr.Y - 2, mr.Width + 6, mr.Height + 5), StringAlignment.Center, StringAlignment.Center, false);
        }
        if (Check && on) using (var pen = new Pen(ink, 2.2f)) g.DrawLines(pen, new PointF[] { new PointF(Width - 24, Height / 2f), new PointF(Width - 19, Height / 2f + 5), new PointF(Width - 11, Height / 2f - 5) });
    }
    void DrawKeyboard(Graphics g, Color ink) {
        float cx = Width / 2f, y = 22;
        using (var pen = new Pen(ink, 2f)) {
            using (var k = Th.Round(new RectangleF(cx - 78, y + 6, 108, 62), 6)) g.DrawPath(pen, k);
            for (int row = 0; row < 3; row++) for (int i = 0; i < 6 - row; i++) g.DrawLine(pen, cx - 68 + row * 6 + i * 16, y + 19 + row * 12, cx - 60 + row * 6 + i * 16, y + 19 + row * 12);
            g.DrawLine(pen, cx - 46, y + 57, cx - 2, y + 57);
            using (var m = Th.Round(new RectangleF(cx + 42, y + 12, 34, 52), 16)) g.DrawPath(pen, m);
            g.DrawLine(pen, cx + 59, y + 20, cx + 59, y + 32);
        }
    }
    void DrawPad(Graphics g, Color ink) {
        float cx = Width / 2f, y = 22;
        using (var pen = new Pen(ink, 2f)) {
            using (var p = new GraphicsPath()) {
                p.AddBezier(cx - 42, y + 12, cx - 66, y + 16, cx - 74, y + 66, cx - 58, y + 70);
                p.AddBezier(cx - 58, y + 70, cx - 46, y + 72, cx - 40, y + 52, cx - 26, y + 52);
                p.AddLine(cx - 26, y + 52, cx + 26, y + 52);
                p.AddBezier(cx + 26, y + 52, cx + 40, y + 52, cx + 46, y + 72, cx + 58, y + 70);
                p.AddBezier(cx + 58, y + 70, cx + 74, y + 66, cx + 66, y + 16, cx + 42, y + 12);
                p.CloseFigure();
                g.DrawPath(pen, p);
            }
            g.DrawLine(pen, cx - 40, y + 30, cx - 26, y + 30); g.DrawLine(pen, cx - 33, y + 23, cx - 33, y + 37);
            foreach (var d in new PointF[] { new PointF(34, 23), new PointF(41, 30), new PointF(34, 37), new PointF(27, 30) }) g.DrawEllipse(pen, cx + d.X - 3, y + d.Y - 3, 6, 6);
            g.DrawEllipse(pen, cx - 19, y + 36, 12, 12); g.DrawEllipse(pen, cx + 7, y + 36, 12, 12);
        }
    }
    // 0 classic, 1 dot, 2 plus with a dot, 3 open top (the same four shapes the first run saves)
    public static void DrawCrosshair(Graphics g, int style, PointF c, Color col, float k) {
        float len = 7f * k, gap = 4f * k, th = 2.2f * k;
        using (var halo = new SolidBrush(Color.FromArgb(170, 0, 0, 0))) using (var b = new SolidBrush(col)) {
            var rects = new List<RectangleF>();
            if (style == 1) rects.Add(new RectangleF(c.X - 2.5f * k, c.Y - 2.5f * k, 5f * k, 5f * k));
            else {
                float l = style == 2 ? 5f * k : len;
                rects.Add(new RectangleF(c.X - gap - l, c.Y - th / 2, l, th)); rects.Add(new RectangleF(c.X + gap, c.Y - th / 2, l, th));
                rects.Add(new RectangleF(c.X - th / 2, c.Y + gap, th, l));
                if (style != 3) rects.Add(new RectangleF(c.X - th / 2, c.Y - gap - l, th, l));
                if (style == 2) rects.Add(new RectangleF(c.X - th / 2, c.Y - th / 2, th, th));
            }
            foreach (var r in rects) g.FillRectangle(halo, RectangleF.Inflate(r, 1, 1));
            foreach (var r in rects) g.FillRectangle(b, r);
        }
    }
}

// A chip of the games step (one picker everywhere: src\app\Onboarding.ps1 Add-GamePicker). Kinds: a toggle (Fortnite: a tick
// when on), a removable chip (a game picked: a cross), a match to add (a plus). Sub = a short mark ("Checked").
// Enter / Space click it, Backspace / Delete click a removable one.
public class OnbChip : OnbBase {
    bool sel, over;
    public string Title = "", Sub = "";
    public bool Removable, Plus, Toggle;
    public OnbChip() { SetStyle(ControlStyles.Selectable, true); TabStop = true; Cursor = Cursors.Hand; AccessibleRole = AccessibleRole.PushButton; Height = 36; }
    public bool Selected {
        get { return sel; }
        set { if (sel == value) return; sel = value; if (value) Play(260f); else Invalidate(); }
    }
    public override string Text { get { return Title; } set { Title = value ?? ""; AccessibleName = Title; Invalidate(); } }
    public int FitWidth() {
        using (var bmp = new Bitmap(1, 1)) using (var g = Graphics.FromImage(bmp)) {
            float w = 14f + g.MeasureString(Title, Th.H(10f)).Width;
            if (Plus) w += 18f;
            if (Sub.Length > 0) w += 10f + g.MeasureString(Sub, Th.Reg(8.5f)).Width;
            w += (Removable || Toggle) ? 30f : 8f;
            return (int)Math.Ceiling(w);
        }
    }
    protected override void OnMouseEnter(EventArgs e) { over = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { over = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
    protected override bool IsInputKey(Keys k) { return k == Keys.Space || k == Keys.Back || base.IsInputKey(k); }
    protected override void OnKeyDown(KeyEventArgs e) {
        if (e.KeyCode == Keys.Space || e.KeyCode == Keys.Enter || (Removable && (e.KeyCode == Keys.Back || e.KeyCode == Keys.Delete))) { OnClick(EventArgs.Empty); e.Handled = true; }
        base.OnKeyDown(e);
    }
    public void PerformClick() { OnClick(EventArgs.Empty); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        float cut = Math.Min(10f, Height * 0.28f);
        var r = new RectangleF(0.75f, 0.75f, Width - 1.5f, Height - 1.5f);
        bool on = sel && Progress > 0.5f;
        using (var path = Th.Cut(r, cut)) {
            using (var b = Th.PanelBrush(r, over ? Th.Mix(Th.Card2, Th.Text, 0.06f) : Th.Card2)) g.FillPath(b, path);
            if (sel) { var st = g.Save(); g.SetClip(path); using (var ab = Th.AccentBrush(r)) g.FillRectangle(ab, 0, 0, (Width + 4f) * Progress, Height); g.Restore(st); }
            bool fc = Focused && ShowFocusCues;
            using (var pen = new Pen(sel ? Th.Accent : (fc ? Th.Text : Th.Line), fc ? 2f : 1f)) g.DrawPath(pen, path);
        }
        Color ink = on ? Th.OnAccent : Th.Text, soft = on ? Th.Mix(Th.OnAccent, Th.Accent, 0.18f) : Th.Muted;
        float x = 12f;
        if (Plus) {
            using (var pen = new Pen(Th.AccLine, 1.8f)) { g.DrawLine(pen, x, Height / 2f, x + 9, Height / 2f); g.DrawLine(pen, x + 4.5f, Height / 2f - 4.5f, x + 4.5f, Height / 2f + 4.5f); }
            x += 18f;
        }
        float tw = g.MeasureString(Title, Th.H(10f)).Width;
        float right = (Removable || Toggle) ? 30f : 8f;
        Text_(g, Title, Th.H(10f), ink, new RectangleF(x, 0, Math.Max(10f, Width - x - right), Height), StringAlignment.Near, StringAlignment.Center, false);
        if (Sub.Length > 0) Text_(g, Sub, Th.Reg(8.5f), soft, new RectangleF(x + tw + 6f, 0, Math.Max(10f, Width - x - tw - 6f - right), Height), StringAlignment.Near, StringAlignment.Center, false);
        float cx = Width - 16f, cy = Height / 2f;
        if (Removable) using (var pen = new Pen(ink, 1.6f)) { g.DrawLine(pen, cx - 4, cy - 4, cx + 4, cy + 4); g.DrawLine(pen, cx - 4, cy + 4, cx + 4, cy - 4); }
        else if (Toggle && on) using (var pen = new Pen(ink, 2f)) g.DrawLines(pen, new PointF[] { new PointF(cx - 5, cy), new PointF(cx - 1, cy + 4), new PointF(cx + 5, cy - 4) });
    }
}

// "Before you play": what each chosen game's rules say. Scrolls with the wheel, the arrows or by dragging the bar.
public class OnbList : OnbBase {
    string header = "", empty = "";
    string[] titles = new string[0], texts = new string[0];
    int scroll, full; bool drag; int dragY, dragFrom;
    public OnbList() { SetStyle(ControlStyles.Selectable, true); TabStop = true; }
    public string Header { get { return header; } }
    public string[] Titles { get { return titles; } }
    public string[] Texts { get { return texts; } }
    public void SetItems(string head, string whenEmpty, string[] t, string[] x) {
        header = head ?? ""; empty = whenEmpty ?? ""; titles = t ?? new string[0]; texts = x ?? new string[0];
        scroll = 0; AccessibleName = header;
        var all = new System.Text.StringBuilder();
        for (int i = 0; i < titles.Length; i++) all.Append(titles[i]).Append(": ").Append(texts[i]).Append(' ');
        AccessibleDescription = titles.Length == 0 ? empty : all.ToString();
        Invalidate();
    }
    const int Head = 34;
    int View { get { return Height - Head - 6; } }
    void To(int v) { v = Math.Max(0, Math.Min(Math.Max(0, full - View), v)); if (v != scroll) { scroll = v; Invalidate(); } }
    protected override void OnMouseEnter(EventArgs e) { if (full > View && FindForm() != null && FindForm().ContainsFocus) Focus(); base.OnMouseEnter(e); }
    protected override void OnMouseWheel(MouseEventArgs e) { To(scroll - e.Delta / 3); base.OnMouseWheel(e); }
    protected override bool IsInputKey(Keys k) { return k == Keys.Up || k == Keys.Down || base.IsInputKey(k); }
    protected override void OnKeyDown(KeyEventArgs e) { if (e.KeyCode == Keys.Up) To(scroll - 30); if (e.KeyCode == Keys.Down) To(scroll + 30); base.OnKeyDown(e); }
    protected override void OnMouseDown(MouseEventArgs e) { Focus(); drag = true; dragY = e.Y; dragFrom = scroll; base.OnMouseDown(e); }
    protected override void OnMouseUp(MouseEventArgs e) { drag = false; base.OnMouseUp(e); }
    protected override void OnMouseMove(MouseEventArgs e) {
        if (drag && full > View) To(dragFrom + (e.X > Width - 16 ? (e.Y - dragY) * full / Math.Max(1, View) : dragY - e.Y));
        base.OnMouseMove(e);
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        using (var path = Th.Cut(new RectangleF(0.5f, 0.5f, Width - 1, Height - 1), 14)) using (var pen = new Pen(Th.Line, 1f)) g.DrawPath(pen, path);
        Text_(g, header, Th.H(9.5f), Th.Text, new RectangleF(14, 6, Width - 24, 24), StringAlignment.Near, StringAlignment.Center, false);
        if (titles.Length == 0) { Text_(g, empty, Th.Reg(10f), Th.Muted, new RectangleF(14, Head, Width - 28, View), StringAlignment.Near, StringAlignment.Near, true); full = 0; return; }
        var st = g.Save();
        g.SetClip(new Rectangle(1, Head, Width - 2, View));
        float y = Head - scroll;
        var nameF = Th.H(9.5f); var textF = Th.Reg(9.5f);
        for (int i = 0; i < titles.Length; i++) {
            int w = Width - 36;
            float th = g.MeasureString(texts[i], textF, w).Height;
            Text_(g, titles[i], nameF, Th.Text, new RectangleF(14, y, w, 18), StringAlignment.Near, StringAlignment.Near, false);
            Text_(g, texts[i], textF, Th.Muted, new RectangleF(14, y + 18, w, th + 4), StringAlignment.Near, StringAlignment.Near, true);
            y += 18 + th + 10;
        }
        full = (int)(y + scroll - Head);
        g.Restore(st);
        if (full > View) {
            float h = Math.Max(24f, View * (float)View / full), at = Head + (View - h) * scroll / Math.Max(1, full - View);
            using (var bar = Th.Slash(Width - 12, at, 4, h, 2f)) using (var b = new SolidBrush(Th.AccLine)) g.FillPath(b, bar);
        }
    }
}

// A picture of the player's screen (or a drawn scene when there is none) with what the step changes on it:
// stretched shape, colour values, a crosshair, the square quick menu in a corner.
public class OnbPreview : OnbBase {
    public bool Stretched, Figure;
    public int Cross = -1, Corner = -1, Bri, Con = 100, Vib;
    public Color CrossColor = Color.White;
    public string Chip = "", MenuTitle = "";
    public string[] MenuRows = new string[0];
    public void Pop() { Play(380f); }
    public void Update_() { Invalidate(); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Back(g, this);
        if (Width < 8 || Height < 8) return;
        using (var scene = new Bitmap(Width, Height, PixelFormat.Format32bppPArgb)) {
            using (var s = Graphics.FromImage(scene)) {
                var r = new Rectangle(0, 0, Width, Height);
                if (ScreenPic.Picture != null) ScreenPic.PaintScreen(s, r, Th.Card2);
                else {   // no picture: a plain horizon
                    using (var sky = new LinearGradientBrush(r, Color.FromArgb(86, 120, 160), Color.FromArgb(190, 168, 140), 90f)) s.FillRectangle(sky, r);
                    using (var far = new SolidBrush(Color.FromArgb(70, 92, 70))) s.FillPolygon(far, new PointF[] { new PointF(0, Height * 0.66f), new PointF(Width * 0.3f, Height * 0.52f), new PointF(Width * 0.62f, Height * 0.68f), new PointF(Width, Height * 0.55f), new PointF(Width, Height), new PointF(0, Height) });
                    using (var near = new SolidBrush(Color.FromArgb(108, 88, 60))) s.FillRectangle(near, 0, Height * 0.74f, Width, Height * 0.26f + 1);
                }
                if (Figure) {
                    s.SmoothingMode = SmoothingMode.AntiAlias;
                    float h = Height * 0.56f, cx = Width * (Stretched ? 0.5f : 0.5f), top = Height * 0.30f;
                    using (var b = new SolidBrush(Color.FromArgb(225, 24, 24, 28))) {
                        s.FillEllipse(b, cx - h * 0.09f, top, h * 0.18f, h * 0.2f);
                        s.FillPolygon(b, new PointF[] { new PointF(cx - h * 0.17f, top + h * 0.23f), new PointF(cx + h * 0.17f, top + h * 0.23f), new PointF(cx + h * 0.11f, top + h * 0.62f), new PointF(cx - h * 0.11f, top + h * 0.62f) });
                        s.FillRectangle(b, cx - h * 0.11f, top + h * 0.6f, h * 0.085f, h * 0.38f); s.FillRectangle(b, cx + h * 0.025f, top + h * 0.6f, h * 0.085f, h * 0.38f);
                    }
                }
            }
            var dst = new Rectangle(0, 0, Width, Height);
            var src = new RectangleF(0, 0, Width, Height);
            if (Stretched) { float w = Width * 0.75f; src = new RectangleF((Width - w) / 2f, 0, w, Height); }   // 4:3 shown on 16:9
            using (var ia = new ImageAttributes()) {
                float c = Con / 100f, o = Bri / 100f + (1f - c) / 2f, sat = Vib >= 50 ? 1f + (Vib - 50) / 50f * 0.9f : 1f;
                float lr = 0.3086f * (1 - sat), lg = 0.6094f * (1 - sat), lb = 0.082f * (1 - sat);
                ia.SetColorMatrix(new ColorMatrix(new float[][] {
                    new float[] { (lr + sat) * c, lr * c, lr * c, 0, 0 },
                    new float[] { lg * c, (lg + sat) * c, lg * c, 0, 0 },
                    new float[] { lb * c, lb * c, (lb + sat) * c, 0, 0 },
                    new float[] { 0, 0, 0, 1, 0 },
                    new float[] { o, o, o, 0, 1 } }));
                g.InterpolationMode = InterpolationMode.HighQualityBilinear; g.PixelOffsetMode = PixelOffsetMode.Half;
                g.DrawImage(scene, dst, src.X, src.Y, src.Width, src.Height, GraphicsUnit.Pixel, ia);
            }
        }
        Th.Hq(g); g.PixelOffsetMode = PixelOffsetMode.Default;
        if (Figure) {   // the same body, measured
            float w = Height * 0.56f * 0.34f * (Stretched ? 1f / 0.75f : 1f), y = Height * 0.27f;
            using (var pen = new Pen(Th.Accent, 2f)) { g.DrawLine(pen, Width / 2f - w / 2, y, Width / 2f + w / 2, y); g.DrawLine(pen, Width / 2f - w / 2, y - 5, Width / 2f - w / 2, y + 5); g.DrawLine(pen, Width / 2f + w / 2, y - 5, Width / 2f + w / 2, y + 5); }
        }
        if (Cross >= 0) OnbTile.DrawCrosshair(g, Cross, new PointF(Width / 2f, Height / 2f), CrossColor, Math.Max(1.4f, Height / 130f));
        if (Corner >= 0) {
            float side = Math.Min(Width * 0.42f, Height * 0.72f), m = 10f, p = Progress;
            float x = Corner % 2 == 0 ? m - (1f - p) * (side + m) : Width - side - m + (1f - p) * (side + m);
            float y = Corner < 2 ? m : Height - side - m;
            using (var path = Th.Cut(new RectangleF(x, y, side, side), 14)) using (var b = new SolidBrush(Th.Card)) using (var pen = new Pen(Th.Line, 1f)) { g.FillPath(b, path); g.DrawPath(pen, path); }
            Text_(g, MenuTitle, Th.H(9f), Th.Text, new RectangleF(x + 10, y + 6, side - 20, 20), StringAlignment.Near, StringAlignment.Center, false);
            float rh = (side - 36) / Math.Max(1, MenuRows.Length);
            for (int i = 0; i < MenuRows.Length; i++) {
                var row = new RectangleF(x + 8, y + 30 + i * rh, side - 16, rh - 4);
                using (var path = Th.Slant(row)) using (var b = new SolidBrush(i == 0 ? Th.Accent : Th.Card2)) g.FillPath(b, path);
                Text_(g, MenuRows[i], Th.F(8f, FontStyle.Bold), i == 0 ? Th.OnAccent : Th.Text, new RectangleF(row.X + 10, row.Y, row.Width - 14, row.Height), StringAlignment.Near, StringAlignment.Center, false);
            }
        }
        if (Chip.Length > 0) {
            var f = Th.H(8.5f); var s = g.MeasureString(Chip, f);
            var at = new RectangleF(8, 8, s.Width + 16, 22);
            using (var path = Th.Slant(at)) using (var b = new SolidBrush(Th.PlateBg)) g.FillPath(b, path);
            Text_(g, Chip, f, Th.PlateInk, at, StringAlignment.Center, StringAlignment.Center, false);
        }
        using (var pen = new Pen(Th.Line, 1f)) g.DrawRectangle(pen, 0, 0, Width - 1, Height - 1);
    }
}

// The key of the quick menu: a big key cap. While listening, the next usable key is taken.
public class OnbKey : OnbBase {
    string value = "F8", error = "";
    public string Prompt = "";
    public bool Listening;
    public string Candidate = "";
    public event EventHandler Captured;
    public OnbKey() { SetStyle(ControlStyles.Selectable, true); TabStop = true; Cursor = Cursors.Hand; }
    public string Value { get { return value; } set { this.value = value ?? ""; AccessibleName = this.value; Play(260f); } }
    public void ShowError(string m) { error = m ?? ""; Invalidate(); if (error.Length > 0) Fx.Shake(this); }
    protected override void OnMouseDown(MouseEventArgs e) { Focus(); Listening = true; error = ""; Invalidate(); base.OnMouseDown(e); }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
    protected override bool IsInputKey(Keys k) { return Listening || base.IsInputKey(k); }
    protected override bool ProcessCmdKey(ref Message msg, Keys keyData) {
        Keys k = keyData & Keys.KeyCode, mods = keyData & Keys.Modifiers;
        if (!Listening || k == Keys.Tab || k == Keys.Escape) return base.ProcessCmdKey(ref msg, keyData);
        if (k == Keys.ControlKey || k == Keys.ShiftKey || k == Keys.Menu || k == Keys.LWin || k == Keys.RWin) return true;
        string name = HotkeyBox.KeyName(k);
        if (name == null) return base.ProcessCmdKey(ref msg, keyData);
        Candidate = HotkeyBox.Combo(mods, false, name);
        if (Captured != null) Captured(this, EventArgs.Empty);
        return true;
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        float drop = (1f - Progress) * 5f;
        var under = new RectangleF(2, 10, Width - 4, Height - 36);
        var top = new RectangleF(2, 2 + drop, Width - 4, Height - 36);
        using (var p = Th.Cut(under, 16)) using (var b = new SolidBrush(Th.Line)) g.FillPath(b, p);
        using (var p = Th.Cut(top, 16)) {
            using (var b = Th.AccentBrush(top)) g.FillPath(b, p);
            if (Focused) using (var pen = new Pen(Th.Text, 2f)) g.DrawPath(pen, p);
        }
        Text_(g, value, Th.H(value.Length > 6 ? 17f : 30f), Th.OnAccent, top, StringAlignment.Center, StringAlignment.Center, false);
        Text_(g, error.Length > 0 ? error : Prompt, Th.Reg(9.5f), error.Length > 0 ? Th.Bad : Th.Muted, new RectangleF(0, Height - 22, Width, 22), StringAlignment.Center, StringAlignment.Center, false);
    }
}

// The big Activate button of the try step: an accent sweep, then the lines light one after the other.
public class OnbActivate : OnbBase {
    public string Label = "";
    public string[] Lines = new string[0];
    bool on;
    float t = 1f; FrameTimer run; Tween sweep;
    public OnbActivate() { SetStyle(ControlStyles.Selectable, true); TabStop = true; Cursor = Cursors.Hand; AccessibleRole = AccessibleRole.PushButton; }
    public bool On { get { return on; } }
    public void SetOn(bool v, string label) {
        on = v; Label = label ?? ""; AccessibleName = Label;
        if (v && CanAnimate) {
            if (run == null) { run = new FrameTimer(); run.Interval = 15; run.Tick += delegate { t = sweep.P; if (!sweep.Running) { t = 1f; run.Stop(); } Invalidate(); }; }
            t = 0f; sweep.Start(1100f); run.Start();
        } else { t = 1f; if (run != null) run.Stop(); }
        Invalidate();
    }
    public void PerformClick() { OnClick(EventArgs.Empty); }
    protected override bool IsInputKey(Keys k) { return k == Keys.Space || base.IsInputKey(k); }
    protected override void OnKeyDown(KeyEventArgs e) { if (e.KeyCode == Keys.Space || e.KeyCode == Keys.Enter) { OnClick(EventArgs.Empty); e.Handled = true; } base.OnKeyDown(e); }
    protected override void OnClick(EventArgs e) { Focus(); base.OnClick(e); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        var btn = new RectangleF(2, 2, Width - 4, 92);
        using (var p = Th.Slant(btn)) {
            using (var b = new SolidBrush(on ? Th.Card2 : Th.Accent)) g.FillPath(b, p);
            if (!on) using (var b = Th.AccentBrush(btn)) g.FillPath(b, p);
            if (on) using (var pen = new Pen(Th.AccLine, 2f)) g.DrawPath(pen, p);
            if (on && t < 0.45f) {
                var st = g.Save(); g.SetClip(p);
                float x = (t / 0.45f) * (Width + 160) - 150;
                using (var b = new SolidBrush(Th.Accent)) g.FillPolygon(b, new PointF[] { new PointF(x + 30, 0), new PointF(x + 150, 0), new PointF(x + 120, 96), new PointF(x, 96) });
                g.Restore(st);
            }
            if (Focused && ShowFocusCues) using (var pen = new Pen(Th.Text, 2f)) g.DrawPath(pen, p);
        }
        Text_(g, Label, Th.H(24f), on ? Th.Text : Th.OnAccent, btn, StringAlignment.Center, StringAlignment.Center, false);
        for (int i = 0; i < Lines.Length; i++) {
            float y = 112 + i * 38;
            bool lit = on && t >= 0.3f + 0.65f * (i + 1) / (Lines.Length + 1);
            using (var p = Th.Slash(4, y + 8, 12, 18, 5f)) using (var b = new SolidBrush(lit ? Th.Accent : Th.Line)) g.FillPath(b, p);
            Text_(g, Lines[i], Th.F(10.5f, lit ? FontStyle.Bold : FontStyle.Regular), lit ? Th.Text : Th.Muted, new RectangleF(32, y, Width - 36, 34), StringAlignment.Near, StringAlignment.Center, false);
        }
    }
    protected override void Dispose(bool disposing) { if (disposing && run != null) run.Dispose(); base.Dispose(disposing); }
}

// The new preset, as an accent card.
public class OnbCard : OnbBase {
    string title = "", sub = "";
    public string Title { get { return title; } set { title = value ?? ""; AccessibleName = title; Invalidate(); } }
    public string Sub { get { return sub; } set { sub = value ?? ""; AccessibleDescription = sub; Invalidate(); } }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        var r = new RectangleF(0, 0, Width, Height);
        using (var p = Th.Cut(r, 18)) using (var b = Th.AccentBrush(r)) g.FillPath(b, p);
        Text_(g, title, Th.H(17f), Th.OnAccent, new RectangleF(20, 10, Width - 36, 32), StringAlignment.Near, StringAlignment.Center, false);
        Text_(g, sub, Th.Reg(9.5f), Th.OnAccent, new RectangleF(20, 44, Width - 36, Height - 48), StringAlignment.Near, StringAlignment.Near, true);
    }
}

// "Let's build your first preset": the accent slides over the whole screen.
public class OnbInter : OnbBase {
    public string Title = "", Body = "", BackText = "", GoText = "";
    public event EventHandler Back, Go;
    Rectangle backAt, goAt; int over;
    public OnbInter() { SetStyle(ControlStyles.Selectable, true); TabStop = true; }
    public void SlideIn() { AccessibleName = Title; AccessibleDescription = Body; Play(520f); }
    protected override bool IsInputKey(Keys k) { return k == Keys.Enter || k == Keys.Escape || base.IsInputKey(k); }
    protected override void OnKeyDown(KeyEventArgs e) {
        if (e.KeyCode == Keys.Enter && Go != null) Go(this, EventArgs.Empty);
        else if (e.KeyCode == Keys.Escape && Back != null) Back(this, EventArgs.Empty);
        base.OnKeyDown(e);
    }
    protected override void OnMouseMove(MouseEventArgs e) {
        int o = goAt.Contains(e.Location) ? 2 : (backAt.Contains(e.Location) ? 1 : 0);
        if (o != over) { over = o; Cursor = o > 0 ? Cursors.Hand : Cursors.Default; Invalidate(); }
        base.OnMouseMove(e);
    }
    protected override void OnMouseDown(MouseEventArgs e) {
        if (e.Button == MouseButtons.Left) {
            if (goAt.Contains(e.Location) && Go != null) Go(this, EventArgs.Empty);
            else if (backAt.Contains(e.Location) && Back != null) Back(this, EventArgs.Empty);
        }
        base.OnMouseDown(e);
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Surface(g, this, Th.Bg);
        float p = Progress, w = (Width + 200) * p;
        using (var b = Th.AccentBrush(new RectangleF(-1, -1, Width + 2, Height + 2)))
            g.FillPolygon(b, new PointF[] { new PointF(-2, 0), new PointF(w, 0), new PointF(w - 160, Height), new PointF(-2, Height) });
        Color ink = Th.OnAccent;
        float dx = (1f - p) * -60f;
        using (var tile = Th.Round(new RectangleF(100 + dx, 130, 66, 66), 14)) using (var b = new SolidBrush(ink)) g.FillPath(b, tile);
        var st = g.Save();
        var m = new Matrix(); m.Translate(100 + dx, 163); m.Multiply(new Matrix(1, 0, -0.22f, 1, 0, 0)); m.Translate(0, -33);
        g.MultiplyTransform(m);
        using (var b = new SolidBrush(Th.Accent)) { g.FillRectangle(b, 22.8f, 15f, 9f, 37.2f); g.FillRectangle(b, 22.8f, 15f, 27f, 9f); g.FillRectangle(b, 22.8f, 30.6f, 18.6f, 7.8f); }
        g.Restore(st);
        using (var h = new Font(Th.H(11f).FontFamily, 34f, FontStyle.Bold))
            Text_(g, Title, h, ink, new RectangleF(94 + dx, 224, 760, 140), StringAlignment.Near, StringAlignment.Near, true);
        Text_(g, Body, Th.Reg(12f), ink, new RectangleF(100 + dx, 368, 600, 70), StringAlignment.Near, StringAlignment.Near, true);
        backAt = new Rectangle(100, Height - 108, 130, 46); goAt = new Rectangle(Width - 330, Height - 112, 230, 54);
        using (var path = Th.Slant(backAt)) using (var pen = new Pen(ink, over == 1 ? 2.5f : 1.4f)) g.DrawPath(pen, path);
        Text_(g, BackText, Th.H(10.5f), ink, backAt, StringAlignment.Center, StringAlignment.Center, false);
        using (var path = Th.Slant(goAt)) using (var b = new SolidBrush(over == 2 ? Th.Mix(ink, Th.Accent, 0.18f) : ink)) g.FillPath(b, path);
        Text_(g, GoText, Th.H(13f), Th.Accent, goAt, StringAlignment.Center, StringAlignment.Center, false);
    }
}

// Between two steps: the old body leaves behind a slanted accent edge that crosses it. Nothing in Performance mode.
public static class OnbWipe {
    public const float Ms = 300f;
    public static Bitmap Snap(Control c) {
        if (c == null || !HeroPanel.AnimationsOn || !Intro.Enabled || !c.IsHandleCreated || !c.Visible || c.Width < 8 || c.Height < 8) return null;
        Form f = c.FindForm();
        if (f == null || !f.Visible || f.Left <= -9000 || f.WindowState == FormWindowState.Minimized) return null;
        var b = new Bitmap(c.Width, c.Height, PixelFormat.Format32bppPArgb);
        c.DrawToBitmap(b, new Rectangle(0, 0, c.Width, c.Height));
        return b;
    }
    // old: OnbWipe.Snap taken before the new content was built; owned (and disposed) by the cover.
    public static void Run(Control host, Rectangle at, Bitmap old) {
        if (old == null) return;
        int w = at.Width, h = at.Height; const float Skew = 90f;
        var cover = new FxCover(Ms, old);
        cover.Bounds = at;
        Func<float, float> edge = delegate(float ms) { return Ease.Bez(0.6f, 0f, 0.2f, 1f, Ease.Clamp(ms / Ms)) * (w + Skew + 20); };
        cover.Cut = delegate(float ms) {
            float x = edge(ms);
            using (var p = new GraphicsPath()) {
                p.AddPolygon(new PointF[] { new PointF(x, 0), new PointF(w + 2, 0), new PointF(w + 2, h), new PointF(x - Skew, h) });
                return new Region(p);
            }
        };
        cover.Draw = delegate(Graphics g, float ms) {
            g.DrawImageUnscaled(old, 0, 0);
            float x = edge(ms);
            if (ms <= 0f) return;
            using (var b = new SolidBrush(Th.Accent)) g.FillPolygon(b, new PointF[] { new PointF(x, 0), new PointF(x + 16, 0), new PointF(x + 16 - Skew, h), new PointF(x - Skew, h) });
        };
        cover.Run(host);
    }
}
