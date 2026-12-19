// Optimization page views (src\app\OptimizePage.ps1):
//   AlertRenderer / AlertOverlay  short alert over the game ("PING 112 ms"), the same notice card as the module notices
//                                 (NoticeCard, QuickMenu.cs), borderless, topmost, click-through, never activated, fades out.
//   AlertPreview                  the same text over the screen picture, on the Alerts tab.
//   SessionList                   History tab: one row per session with a tiny sparkline; click marks up to two rows (A, B).
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Windows.Forms;

public class AlertRenderer {
    public struct Row { public string L, V, U; }
    public List<Row> Rows = new List<Row>();
    public static readonly Color Tint = Color.FromArgb(255, 92, 92);
    public string Sub = "Above your alert limit";   // i18n: keys
    const int M = 6, CellGap = 18;
    static Graphics probe;
    static float W(string s, Font f) { if (string.IsNullOrEmpty(s)) return 0; if (probe == null) { probe = Graphics.FromImage(new Bitmap(1, 1)); probe.TextRenderingHint = TextRenderingHint.AntiAliasGridFit; } return LayeredWin.Measure(probe, s, f); }

    public AlertRenderer() { }
    public void Clear() { Rows.Clear(); }
    public void Add(string label, string value, string unit) {
        var r = new Row(); r.L = label ?? ""; r.V = value ?? ""; r.U = unit ?? "";
        if (Rows.Count < 4) Rows.Add(r);
    }
    float CellW(Row r) { return W(r.L, NoticeCard.SubFont) + 6 + W(r.V + r.U, NoticeCard.TitleFont); }
    // Width from content: no value = just the warning tile (nothing to read, so no line and no minimum width);
    // with values = the usual notice card (MinW like every other notice), growing with each value.
    Size Card {
        get {
            if (Rows.Count == 0) return new Size(12 + NoticeCard.IconBox + 12, 56);
            float w = 12 + NoticeCard.IconBox + 12 + 18;
            float cells = 0; for (int i = 0; i < Rows.Count; i++) cells += CellW(Rows[i]) + (i > 0 ? CellGap : 0);
            w += Math.Max(cells, W(L.T(Sub), NoticeCard.SubFont));
            return new Size((int)Math.Ceiling(Math.Max(NoticeCard.MinW, w)), 56);
        }
    }
    public Size PixelSize { get { Size c = Card; return new Size(c.Width + 2 * M, c.Height + 2 * M); } }
    // The alert card: warning icon, LABEL value per number (values in red), one short line under it.
    public Bitmap Picture() { return Picture(1f); }
    public Bitmap Picture(float a) {
        Size c = Card;
        var bmp = new Bitmap(c.Width + 2 * M, c.Height + 2 * M, PixelFormat.Format32bppPArgb);
        using (var g = Graphics.FromImage(bmp)) {
            g.Clear(Color.Transparent);
            var r = new RectangleF(M, M, c.Width, c.Height);
            NoticeCard.Draw(g, r, "warn", "", null, 0, a);   // card + icon only
            float x = r.X + 12 + NoticeCard.IconBox + 12, cy = r.Y + r.Height / 2f;
            int al = Math.Max(0, Math.Min(255, (int)(255 * a)));
            using (var sf = LayeredWin.Fmt(StringAlignment.Near, StringAlignment.Center))
            using (var lab = new SolidBrush(Color.FromArgb(al * 200 / 255, 200, 200, 210)))
            using (var val = new SolidBrush(Color.FromArgb(al, Tint)))
            using (var sub = new SolidBrush(Color.FromArgb(al, NoticeCard.Tone(0)))) {
                foreach (Row row in Rows) {
                    float lw = W(row.L, NoticeCard.SubFont);
                    g.DrawString(row.L, NoticeCard.SubFont, lab, new RectangleF(x, cy - 19, lw + 4, 20), sf);
                    float vw = W(row.V + row.U, NoticeCard.TitleFont);
                    g.DrawString(row.V + row.U, NoticeCard.TitleFont, val, new RectangleF(x + lw + 6, cy - 19.5f, vw + 6, 20), sf);
                    x += lw + 6 + vw + CellGap;
                }
                if (Rows.Count > 0) g.DrawString(L.T(Sub), NoticeCard.SubFont, sub, new RectangleF(r.X + 12 + NoticeCard.IconBox + 12, cy + 1, r.Width - 70, 18), sf);
            }
        }
        return bmp;
    }
}

public class AlertOverlay : Form {
    public AlertRenderer R = new AlertRenderer();
    public int ShowMs = 5000;
    public int PermY = 0;                        // unused (kept for callers): alerts stack at the top centre with the other notices
    Timer hide; FrameTimer fade; float a; bool leaving;   // fade: frame clock (time based, same speed whatever the timer resolution)
    public AlertOverlay() {
        FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual; TopMost = true;
        Size = new Size(10, 10);
        hide = new Timer(); hide.Tick += delegate { hide.Stop(); leaving = true; fade.Start(); };
        fade = new FrameTimer(); fade.Interval = 15;
        fade.Tick += delegate {
            bool moving = Th.Approach(ref a, leaving ? 0f : 1f, leaving ? 0.16f : 0.22f);
            if (!moving && leaving) { fade.Stop(); NoticeStack.Remove(this); Hide(); return; }
            if (!moving) fade.Stop();
            Render();
        };
        NoticeStack.Changed += OnStack;
    }
    void OnStack(object s, EventArgs e) { if (s != this && Visible && !IsDisposed) Render(); }
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams { get { var p = base.CreateParams; p.ExStyle |= LayeredWin.ExOverlay; return p; } }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); TestShade.Cloak(Handle); CaptureGuard.Guard(this); }   // streamer mode
    protected override void WndProc(ref Message m) { if (m.Msg == 0x21) { m.Result = (IntPtr)3; return; } base.WndProc(ref m); }
    public Point Spot {
        get {
            // top centre of the primary monitor's working area, under the other notices, always fully on screen
            Rectangle area = ScreenFit.Primary; Size s = R.PixelSize;
            float ease = a * a * (3 - 2 * a);
            int y = area.Y + NoticeStack.Top - 6 + NoticeStack.OffsetFor(this) - (int)((1f - ease) * 10);
            return ScreenFit.Clamp(new Point(area.X + (area.Width - s.Width) / 2, y), s, area);
        }
    }
    // Shows the current rows for ShowMs, then fades out (a new alert restarts the clock).
    public void Flash() {
        if (R.Rows.Count == 0 || IsDisposed) return;
        leaving = false;
        if (!Visible) { a = 0; Show(); }
        fade.Start(); Render();
        hide.Stop(); hide.Interval = Math.Max(1000, ShowMs); hide.Start();
    }
    public void Render() {
        if (!IsHandleCreated || IsDisposed || !Visible) return;
        float ease = a * a * (3 - 2 * a);
        using (var bmp = R.Picture()) {
            if (Size != bmp.Size) Size = bmp.Size;
            NoticeStack.Set(this, bmp.Height - 12);
            LayeredWin.Push(Handle, bmp, Spot, (int)(255 * ease));
        }
    }
    protected override void Dispose(bool disposing) {
        if (disposing) { NoticeStack.Changed -= OnStack; NoticeStack.Remove(this); if (hide != null) { hide.Stop(); hide.Dispose(); } if (fade != null) { fade.Stop(); fade.Dispose(); } }
        base.Dispose(disposing);
    }
}

// The alert as it will look, over a busy game-like picture.
public class AlertPreview : Control {
    public AlertRenderer R = new AlertRenderer();
    public AlertPreview() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        Size = new Size(328, 96); ShotButton.Attach(this);
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        using (var path = Th.Round(new RectangleF(0.5f, 0.5f, Width - 1, Height - 1), 10)) {
            var old = g.Clip; g.SetClip(path, CombineMode.Replace);
            ScreenPic.PaintScreen(g, new Rectangle(0, 0, Width, Height), InputPreview.Surface);
            using (var pic = R.Picture()) {
                float sc = Math.Min(0.7f, Math.Min((Width - 16f) / pic.Width, (Height - 16f) / pic.Height));
                float w = pic.Width * sc, h = pic.Height * sc;
                g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.DrawImage(pic, (Width - w) / 2f, 8, w, h);
            }
            g.Clip = old;
            Th.Hq(g);
            using (var pen = new Pen(Th.Line)) g.DrawPath(pen, path);
        }
    }
}

public class SessionItem {
    public string Title = "", Note = "", Value = "", Sub = "";
    public double[] Spark = new double[0];
}

// One row per session: date, game and length on the left, a sparkline, the main number on the right.
// A click marks the row (A, then B); a third click replaces the older mark; clicking a marked row unmarks it.
public class SessionList : Control {
    public List<SessionItem> Items = new List<SessionItem>();
    public List<int> Marks = new List<int>();
    public int ItemH = 54;
    public string Empty = "";
    int hover = -1, top = 0;
    Font fTitle = Th.F(9.5f, FontStyle.Regular), fNote = Th.F(8.5f, FontStyle.Regular), fVal = Th.Semi(10f), fBadge = Th.Semi(7.5f);
    public event EventHandler MarksChanged;

    public SessionList() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.Selectable, true);
        SetStyle(ControlStyles.StandardDoubleClick, false);
        Size = new Size(400, 300);
    }
    public void Add(string title, string note, string value, string sub, double[] spark) {
        var it = new SessionItem(); it.Title = title ?? ""; it.Note = note ?? ""; it.Value = value ?? ""; it.Sub = sub ?? ""; it.Spark = spark ?? new double[0];
        Items.Add(it);
    }
    public void Clear() { Items.Clear(); Marks.Clear(); hover = -1; top = 0; Invalidate(); }
    public void Done() { Marks.RemoveAll(i => i < 0 || i >= Items.Count); top = Math.Max(0, Math.Min(top, MaxTop)); Invalidate(); }
    public void Toggle(int i) {
        if (i < 0 || i >= Items.Count) return;
        if (Marks.Contains(i)) Marks.Remove(i); else { Marks.Add(i); while (Marks.Count > 2) Marks.RemoveAt(0); }
        Invalidate();
        if (MarksChanged != null) MarksChanged(this, EventArgs.Empty);
    }
    int Rows { get { return Math.Max(1, Height / ItemH); } }
    int MaxTop { get { return Math.Max(0, Items.Count - Rows); } }
    int At(int y) { int i = y / ItemH + top; return (i >= 0 && i < Items.Count) ? i : -1; }
    protected override void OnMouseMove(MouseEventArgs e) { int h = At(e.Y); if (h != hover) { hover = h; Cursor = h >= 0 ? Cursors.Hand : Cursors.Default; Invalidate(); } base.OnMouseMove(e); }
    protected override void OnMouseLeave(EventArgs e) { hover = -1; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseWheel(MouseEventArgs e) { top = Math.Max(0, Math.Min(MaxTop, top + (e.Delta < 0 ? 1 : -1))); Invalidate(); base.OnMouseWheel(e); }
    protected override void OnMouseUp(MouseEventArgs e) { if (e.Button == MouseButtons.Left) Toggle(At(e.Y)); base.OnMouseUp(e); }

    static void Spark(Graphics g, double[] v, RectangleF r, Color c) {
        if (v == null) return;
        var pts = new List<double>(); foreach (double d in v) if (d >= 0 && !double.IsNaN(d)) pts.Add(d);
        if (pts.Count < 2) {
            using (var pen = new Pen(Th.Line, 1.5f)) g.DrawLine(pen, r.X, r.Y + r.Height / 2, r.Right, r.Y + r.Height / 2);
            return;
        }
        double lo = double.MaxValue, hi = double.MinValue; foreach (double d in pts) { lo = Math.Min(lo, d); hi = Math.Max(hi, d); }
        if (hi - lo < 1) { hi += 0.5; lo -= 0.5; }
        var p = new PointF[pts.Count];
        for (int i = 0; i < pts.Count; i++) p[i] = new PointF(r.X + r.Width * i / (pts.Count - 1), (float)(r.Bottom - (pts[i] - lo) / (hi - lo) * r.Height));
        using (var pen = new Pen(c, 1.6f)) { pen.LineJoin = LineJoin.Round; g.DrawLines(pen, p); }
        using (var b = new SolidBrush(c)) g.FillEllipse(b, p[p.Length - 1].X - 2.5f, p[p.Length - 1].Y - 2.5f, 5, 5);
    }

    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g);
        Th.Back(g, this);
        if (Items.Count == 0) {
            if (Empty.Length > 0) using (var b = new SolidBrush(Th.Muted)) using (var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
                g.DrawString(Empty, fNote, b, new RectangleF(0, 0, Width, Math.Min(Height, 120)), sf);
            return;
        }
        bool bar = Items.Count > Rows;
        float w = Width - (bar ? 10 : 0);
        var noWrap = new StringFormat { FormatFlags = StringFormatFlags.NoWrap, Trimming = StringTrimming.EllipsisCharacter, LineAlignment = StringAlignment.Center };
        var right = new StringFormat(noWrap); right.Alignment = StringAlignment.Far;
        for (int i = top; i < Items.Count; i++) {
            float y = (i - top) * ItemH; if (y > Height) break;
            SessionItem it = Items[i];
            int mk = Marks.IndexOf(i);
            RectangleF r = new RectangleF(0, y + 2, w, ItemH - 4);
            if (mk >= 0 || i == hover) using (var p = Th.Round(r, 9)) using (var b = new SolidBrush(mk >= 0 ? Th.Card2 : Th.Mix(Th.Card, Th.Card2, 0.5f))) g.FillPath(b, p);
            else if (i > top) using (var pen = new Pen(Th.Line)) g.DrawLine(pen, 14, y, w - 14, y);
            float x = 14;
            // mark badge A / B
            RectangleF br = new RectangleF(x, y + (ItemH - 22) / 2f, 22, 22);
            using (var p = Th.Round(br, 11)) {
                if (mk >= 0) { using (var b = Th.AccentBrush(br)) g.FillPath(b, p); }
                else using (var pen = new Pen(Th.Line)) g.DrawPath(pen, p);
            }
            if (mk >= 0) using (var b = new SolidBrush(Th.Bg)) using (var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
                g.DrawString(mk == 0 ? "A" : "B", fBadge, b, br, sf);
            x += 34;
            float valW = 92, sparkW = 84;
            float textW = Math.Max(40, w - x - valW - sparkW - 30);
            using (var b = new SolidBrush(mk >= 0 ? Th.Text : Th.Mix(Th.Muted, Th.Text, 0.85f))) g.DrawString(it.Title, fTitle, b, new RectangleF(x, y + 7, textW, 22), noWrap);
            using (var b = new SolidBrush(Th.Muted)) g.DrawString(it.Note, fNote, b, new RectangleF(x, y + 28, textW, 18), noWrap);
            Spark(g, it.Spark, new RectangleF(w - valW - sparkW - 16, y + 16, sparkW, ItemH - 32), Th.Mix(Th.Muted, Th.Text, 0.5f));
            using (var b = new SolidBrush(Th.Text)) g.DrawString(it.Value, fVal, b, new RectangleF(w - valW - 10, y + 6, valW, 24), right);
            using (var b = new SolidBrush(Th.Muted)) g.DrawString(it.Sub, fNote, b, new RectangleF(w - valW - 10, y + 28, valW, 18), right);
        }
        if (bar) {
            float h = Height * Rows / (float)Items.Count, ty = (Height - h) * top / (float)Math.Max(1, MaxTop);
            using (var p = Th.Round(new RectangleF(Width - 4, ty + 2, 3, h - 4), 1.5f)) using (var b = new SolidBrush(Th.Line)) g.FillPath(b, p);
        }
    }
}
