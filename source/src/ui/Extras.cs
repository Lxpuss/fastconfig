// Controles complementaires : apercu avant/apres, crosshair (dessin, apercu, calque en jeu), manette, dialogues.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Windows.Forms;

// Dessine l'image comme le fera l'ecran : meme formule que Display.Gamma.
public static class ImageMath {
    public static byte[] Lut(double bri, double con, double gam) {
        var l = new byte[256];
        for (int i = 0; i < 256; i++) {
            double v = Math.Pow(i / 255.0, 1.0 / Math.Max(0.1, gam));
            v = (v - 0.5) * con + 0.5 + bri;
            if (v < 0) v = 0; if (v > 1) v = 1;
            l[i] = (byte)Math.Round(v * 255);
        }
        return l;
    }
    public static Bitmap Apply(Bitmap src, byte[] lut) {
        var dst = new Bitmap(src.Width, src.Height, PixelFormat.Format32bppArgb);
        var r = new Rectangle(0, 0, src.Width, src.Height);
        BitmapData a = src.LockBits(r, ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        BitmapData b = dst.LockBits(r, ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
        int n = Math.Abs(a.Stride) * src.Height;
        byte[] buf = new byte[n];
        Marshal.Copy(a.Scan0, buf, 0, n);
        for (int i = 0; i < n; i += 4) { buf[i] = lut[buf[i]]; buf[i + 1] = lut[buf[i + 1]]; buf[i + 2] = lut[buf[i + 2]]; }
        Marshal.Copy(buf, 0, b.Scan0, n);
        src.UnlockBits(a); dst.UnlockBits(b);
        return dst;
    }
}

// Apercu avant / apres : une scene (ou une capture chargee) coupee en deux par une poignee.
public class PreviewBox : Control {
    Bitmap original, adjusted; int bri, con = 100, gam = 100; float split = 0.5f; bool drag;
    public PreviewBox() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        Size = new Size(360, 200); Cursor = Cursors.SizeWE; Font = Th.F(8.5f, FontStyle.Bold);
        FromScreen(); ScreenPic.Changed += OnPicture;
    }
    public void SetValues(int b, int c, int g) { bri = b; con = c; gam = g; Rebuild(); Invalidate(); }
    public void LoadImage(string path) {
        try {
            using (var raw = new Bitmap(path)) {
                var bm = new Bitmap(480, 270);
                using (var g = Graphics.FromImage(bm)) { g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.DrawImage(raw, 0, 0, 480, 270); }
                original = bm;
            }
            Rebuild(); Invalidate();
        } catch { }
    }
    public void SetImage(Bitmap src) {
        if (src == null) return;
        var bm = new Bitmap(640, 360);
        using (var g = Graphics.FromImage(bm)) { g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.DrawImage(src, 0, 0, 640, 360); }
        original = bm; Rebuild(); Invalidate();
    }
    // The user's own screen (ScreenPic), else a flat dark picture.
    void FromScreen() {
        var bm = new Bitmap(640, 360);
        using (var g = Graphics.FromImage(bm)) ScreenPic.PaintScreen(g, new Rectangle(0, 0, 640, 360), Color.FromArgb(52, 56, 62));
        original = bm; Rebuild();
    }
    void OnPicture(object s, EventArgs e) { FromScreen(); Invalidate(); }
    protected override void Dispose(bool disposing) { if (disposing) ScreenPic.Changed -= OnPicture; base.Dispose(disposing); }
    void Rebuild() {
        if (adjusted != null) adjusted.Dispose();
        adjusted = ImageMath.Apply(original, ImageMath.Lut(bri / 100.0, con / 100.0, gam / 100.0));
    }
    void SetSplit(int x) { split = Math.Max(0.04f, Math.Min(0.96f, x / (float)Math.Max(1, Width))); Invalidate(); }
    protected override void OnMouseDown(MouseEventArgs e) { if (e.Button == MouseButtons.Left) { drag = true; SetSplit(e.X); } base.OnMouseDown(e); }
    protected override void OnMouseMove(MouseEventArgs e) { if (drag) SetSplit(e.X); base.OnMouseMove(e); }
    protected override void OnMouseUp(MouseEventArgs e) { drag = false; base.OnMouseUp(e); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        var rect = new RectangleF(0.5f, 0.5f, Width - 1, Height - 1);
        int sx = (int)(Width * split);
        using (var path = Th.Round(rect, 10)) {
            var old = g.Clip; g.SetClip(path, CombineMode.Replace);
            g.InterpolationMode = InterpolationMode.HighQualityBilinear;
            g.DrawImage(adjusted, new Rectangle(0, 0, Width, Height));
            g.SetClip(new Rectangle(0, 0, sx, Height), CombineMode.Intersect);
            g.DrawImage(original, new Rectangle(0, 0, Width, Height));
            g.Clip = old;
            using (var pen = new Pen(Th.Line)) g.DrawPath(pen, path);
        }
        using (var pen = new Pen(Color.White, 2f)) g.DrawLine(pen, sx, 6, sx, Height - 6);
        using (var b = new SolidBrush(Color.White)) g.FillEllipse(b, sx - 11, Height / 2 - 11, 22, 22);
        using (var pen = new Pen(Color.FromArgb(90, 95, 110), 2f)) {
            g.DrawLine(pen, sx - 5, Height / 2, sx - 2, Height / 2 - 3); g.DrawLine(pen, sx - 5, Height / 2, sx - 2, Height / 2 + 3);
            g.DrawLine(pen, sx + 5, Height / 2, sx + 2, Height / 2 - 3); g.DrawLine(pen, sx + 5, Height / 2, sx + 2, Height / 2 + 3);
        }
        Label(g, L.T("Before"), 10, false); Label(g, L.T("After"), Width - 10, true);
    }
    void Label(Graphics g, string t, int x, bool alignRight) {
        int w = (int)Math.Ceiling(g.MeasureString(t, Font).Width) + 12;
        if (alignRight) x -= w;
        using (var p = Th.Round(new RectangleF(x, 10, w, 22), 6)) using (var b = new SolidBrush(Color.FromArgb(150, 10, 10, 14))) g.FillPath(b, p);
        using (var b = new SolidBrush(Color.White)) g.DrawString(t, Font, b, x + 6, 13);
    }
}

// Lecture du stick droit de la manette (XInput). Lecture seule : rien n'est envoye au jeu.
public static class Pad {
    public static bool Connected;
    // Retourne le stick droit, de -1 a 1 (y vers le haut = positif).
    // The pad in use, whatever its slot (PadScan, src\ui\CrossLive.cs): it used to read slot 0 only, twice per call.
    public static bool Read(out float x, out float y) {
        bool ok = PadScan.ReadRight(out x, out y);
        Connected = ok;
        return ok;
    }
}

// In-game crosshair: borderless, always on top, click-through, never activated (works with borderless windowed games).
// The picture comes from CrossRender (the same renderer as the editor) and is placed at the exact centre of the
// primary screen's CURRENT display mode (stretched resolutions included), pixel-snapped.
public class CrossOverlay : OverlayForm {
    [DllImport("user32.dll")] static extern bool UpdateLayeredWindow(IntPtr h, IntPtr dst, ref Point pos, ref Size size, IntPtr src, ref Point srcPos, int key, ref Blend bl, int flags);
    [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr h);
    [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr h, IntPtr dc);
    [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleDC(IntPtr dc);
    [DllImport("gdi32.dll")] static extern bool DeleteDC(IntPtr dc);
    [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr dc, IntPtr o);
    [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr o);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr ctx);
    [StructLayout(LayoutKind.Sequential, Pack = 1)] struct Blend { public byte Op, Flags, Alpha, Format; }

    public CrossDoc Doc = new CrossDoc();
    public int OffX, OffY;              // controller offset (whole pixels)
    // Where the centre is (CrossPlace): 0 = the game's window client area when the game runs, 1 = the monitor.
    // Nudge = the player's own correction (px). GameProcs = process names of the game (no .exe).
    public int CentreMode, NudgeX, NudgeY; public string[] GameProcs = new string[0];
    public string Source = "screen";    // what the last frame was centred on: "game" | "screen"
    public Rectangle Target;            // that area, in physical screen pixels
    public bool MatchRing;              // "Match on screen": a thin ring at the max follow offset
    int checkUntil;                     // "Centre check": thin lines to the exact centre until this tick
    public bool Checking { get { return checkUntil != 0 && unchecked(checkUntil - Environment.TickCount) > 0; } }
    public static Point TestShift;      // soak tests: moves every frame this far (off-screen) so nothing shows on a real screen
    public void StartCheck(int ms) { if (OverlayThread.Hop(delegate { StartCheck(ms); })) return; checkUntil = unchecked(Environment.TickCount + Math.Max(500, ms)); if (checkUntil == 0) checkUntil = 1; keep.Interval = 200; Render(); }
    public int Renders; public string LastError = "";
    bool perMonitor; Rectangle lastScr; Timer keep = new Timer();
    static int dpiState;                // 0 unknown, 1 available, -1 not available
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams {
        get { var p = base.CreateParams; p.ExStyle |= 0x80000 | 0x20 | 0x80 | 0x8 | 0x08000000; return p; } // layered, transparent, toolwindow, topmost, noactivate
    }
    public CrossOverlay() {
        FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual; TopMost = true;
        Size = new Size(64, 64);
        keep.Interval = 1000; keep.Tick += delegate { KeepUp(); };
    }
    static IntPtr DpiEnter() {
        if (dpiState < 0) return IntPtr.Zero;
        try { IntPtr o = SetThreadDpiAwarenessContext(new IntPtr(-4)); dpiState = o == IntPtr.Zero ? -1 : 1; return o; }
        catch (Exception) { dpiState = -1; return IntPtr.Zero; }
    }
    static void DpiLeave(IntPtr o) { if (o != IntPtr.Zero) try { SetThreadDpiAwarenessContext(o); } catch (Exception) { } }
    // The window is created per-monitor DPI aware, so its coordinates are physical pixels even if the app is not.
    protected override void CreateHandle() {
        if (!OverlayThread.IsOverlay) { base.CreateHandle(); return; }   // OverlayForm moves the call to the overlay thread (the DPI context is per thread)
        IntPtr old = DpiEnter(); perMonitor = old != IntPtr.Zero;
        try { base.CreateHandle(); } finally { DpiLeave(old); }
    }
    // The area to centre on, in physical pixels: the game's window client area (Centre on: Game window, while the game
    // runs) or the FULL bounds of the primary monitor (never the working area). Called inside the per-monitor DPI context.
    Rectangle ScreenRect() {
        Rectangle mon = Rectangle.Empty, game = Rectangle.Empty, gmon;
        if (perMonitor) {
            if (CentreMode == 0 && GameProcs != null && GameProcs.Length > 0 && CrossPlace.FindGame(GameProcs, out game, out gmon)) { if (gmon.Width > 0) mon = gmon; }
            if (mon.Width <= 0) mon = CrossPlace.PrimaryMonitor();
            if (mon.Width <= 0) { int[] c = Display.Current(); if (c[0] > 0 && c[1] > 0) mon = new Rectangle(0, 0, c[0], c[1]); }
        }
        if (mon.Width <= 0) mon = Screen.PrimaryScreen.Bounds;   // no per-monitor DPI on this Windows: logical pixels
        string src; Rectangle r = CrossPlace.Pick(CentreMode, game, mon, out src);
        Source = src; Target = r;
        return r;
    }
    // Bitmap and window position for a screen: the bitmap's centre maps exactly onto the screen centre
    // (x.0 between two pixels for even sizes, x.5 on the middle pixel for odd sizes). The box is big enough for the
    // crosshair, its follow range and the offset it is drawn at (never clipped).
    public static Bitmap Frame(CrossDoc d, Rectangle scr, int offX, int offY, out Point pos) { return Frame(d, scr, offX, offY, false, out pos); }
    public static Bitmap Frame(CrossDoc d, Rectangle scr, int offX, int offY, bool ring, out Point pos) {
        if (d == null) d = new CrossDoc();
        int maxPx = PadMath.MaxPx(d, scr.Height);   // the max follow offset: a share of this area's height (PadMaxPct) or px
        int reach = Math.Max(d.Pad ? maxPx : 0, Math.Max(Math.Abs(offX), Math.Abs(offY)));
        int half = d.Extent() + reach + (ring ? maxPx + 3 : 0) + 4;
        int box = Math.Max(16, Math.Min(2 * half, Math.Max(16, Math.Min(scr.Width, scr.Height) & ~1)));
        pos = new Point(scr.X + scr.Width / 2 - box / 2, scr.Y + scr.Height / 2 - box / 2);
        float cx = scr.X + scr.Width / 2f - pos.X, cy = scr.Y + scr.Height / 2f - pos.Y;
        var bmp = CrossRender.Render(d, box, box, cx + offX, cy + offY);
        if (ring && maxPx > 0) DrawRing(bmp, cx, cy, maxPx);
        return bmp;
    }
    // "Match on screen": a thin white ring with a dark edge, radius = the max follow offset, around the true centre.
    static void DrawRing(Bitmap bmp, float cx, float cy, int r) {
        using (var g = Graphics.FromImage(bmp)) {
            g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
            using (var dark = new Pen(Color.FromArgb(200, 0, 0, 0), 3f)) g.DrawEllipse(dark, cx - r, cy - r, 2 * r, 2 * r);
            using (var pen = new Pen(Color.FromArgb(255, 255, 255, 255), 1f)) g.DrawEllipse(pen, cx - r, cy - r, 2 * r, 2 * r);
        }
    }
    // "Centre check": the whole area, the crosshair, and 1 px magenta lines along the centre row(s) / column(s) from the
    // edges up to a small gap around the centre (one line on an odd size, the two middle ones on an even size).
    // "Calibrate from Fortnite": the step to do, as a card well BELOW the centre (outside the captured centre square),
    // and no crosshair at all (it would cover Fortnite's own reticle in the captures).
    public string Banner;
    public static Rectangle BannerRect(Rectangle scr) {
        int w = Math.Min(scr.Width - 20, 760), h = 64;
        int y = scr.Y + scr.Height / 2 + Math.Max(140, (int)(scr.Height * 0.2));
        if (y + h > scr.Bottom - 10) y = scr.Bottom - 10 - h;
        return new Rectangle(scr.X + scr.Width / 2 - w / 2, y, Math.Max(40, w), h);
    }
    // Guided calibration: BannerDir draws an arrow (1 left, 2 right, 3 up, 4 down, 5 circle), BannerCount a big number in a
    // ring that drains with BannerFrac (1 = just started, 0 = done). -1 = no number.
    public int BannerCount = -1, BannerDir; public float BannerFrac = 1f;
    public static Bitmap FrameBanner(string text, Rectangle scr, out Point pos) { return FrameBanner(text, -1, 0, 1f, scr, out pos); }
    public static Bitmap FrameBanner(string text, int count, int dir, float frac, Rectangle scr, out Point pos) {
        Rectangle r = BannerRect(scr); pos = r.Location;
        var bmp = new Bitmap(r.Width, r.Height, System.Drawing.Imaging.PixelFormat.Format32bppPArgb);
        using (var g = Graphics.FromImage(bmp)) {
            g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias; g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
            using (var bg = new SolidBrush(Color.FromArgb(215, 12, 12, 16))) g.FillRectangle(bg, 0, 0, r.Width, r.Height);
            int left = 8, right = 8;
            if (dir > 0) {   // arrow in a round plate on the left
                left = 64; float cx = 32f, cy = r.Height / 2f, k = 11f;
                using (var pl = new SolidBrush(Color.FromArgb(255, 255, 255, 255))) g.FillEllipse(pl, cx - 22, cy - 22, 44, 44);
                using (var pen = new Pen(Color.FromArgb(255, 14, 14, 18), 3.2f) { StartCap = System.Drawing.Drawing2D.LineCap.Round, EndCap = System.Drawing.Drawing2D.LineCap.Round, LineJoin = System.Drawing.Drawing2D.LineJoin.Round }) {
                    if (dir == 5) { g.DrawArc(pen, cx - k, cy - k, 2 * k, 2 * k, -50, 280); g.DrawLines(pen, new[] { new PointF(cx + k - 1, cy - 9), new PointF(cx + k + 3, cy - 1), new PointF(cx + k - 8, cy - 2) }); }
                    else {
                        float dx = dir == 1 ? -1 : dir == 2 ? 1 : 0, dy = dir == 3 ? -1 : dir == 4 ? 1 : 0;
                        g.DrawLine(pen, cx - dx * k, cy - dy * k, cx + dx * k, cy + dy * k);
                        float px = -dy, py = dx;   // arrow head
                        g.DrawLines(pen, new[] { new PointF(cx + dx * k - dx * 8 + px * 8, cy + dy * k - dy * 8 + py * 8), new PointF(cx + dx * k, cy + dy * k), new PointF(cx + dx * k - dx * 8 - px * 8, cy + dy * k - dy * 8 - py * 8) });
                    }
                }
            }
            if (count >= 0) {   // number in a draining ring on the right
                right = 76; float cx = r.Width - 38f, cy = r.Height / 2f;
                using (var pen = new Pen(Color.FromArgb(70, 255, 255, 255), 4f)) g.DrawEllipse(pen, cx - 22, cy - 22, 44, 44);
                using (var pen = new Pen(Color.FromArgb(255, 0, 217, 255), 4f) { StartCap = System.Drawing.Drawing2D.LineCap.Round, EndCap = System.Drawing.Drawing2D.LineCap.Round })
                    if (frac > 0.001f) g.DrawArc(pen, cx - 22, cy - 22, 44, 44, -90, 360f * Math.Min(1f, frac));
                using (var f = Th.Mk("Inter", 24f, FontStyle.Bold, GraphicsUnit.Pixel))
                using (var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
                    g.DrawString(count.ToString(), f, Brushes.White, new RectangleF(cx - 24, cy - 24, 48, 48), sf);
            }
            using (var f = Th.Mk("Inter SemiBold", 15f, FontStyle.Regular, GraphicsUnit.Pixel))
            using (var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
                g.DrawString(text ?? "", f, Brushes.White, new RectangleF(left, 0, r.Width - left - right, r.Height), sf);
        }
        return bmp;
    }
    public static readonly Color CheckColor = Color.FromArgb(255, 255, 0, 255);
    public static Bitmap FrameCheck(CrossDoc d, Rectangle scr, int offX, int offY, out Point pos) {
        if (d == null) d = new CrossDoc();
        int w = Math.Max(1, Math.Min(8192, scr.Width)), h = Math.Max(1, Math.Min(8192, scr.Height));
        pos = new Point(scr.X, scr.Y);
        float cx = w / 2f, cy = h / 2f;
        var bmp = CrossRender.Render(d, w, h, cx + offX, cy + offY);
        int gap = d.Extent() + 6;
        var cp = CrossPlace.CentrePixel(new Rectangle(0, 0, w, h));
        int x0 = cp.X, x1 = (w % 2 == 0) ? cp.X + 1 : cp.X, y0 = cp.Y, y1 = (h % 2 == 0) ? cp.Y + 1 : cp.Y;
        int col = CheckColor.ToArgb();
        var data = bmp.LockBits(new Rectangle(0, 0, w, h), System.Drawing.Imaging.ImageLockMode.ReadWrite, System.Drawing.Imaging.PixelFormat.Format32bppPArgb);
        try {
            for (int y = 0; y < h; y++) {
                if (y > y0 - gap && y < y1 + gap) continue;
                for (int x = x0; x <= x1; x++) Marshal.WriteInt32(data.Scan0, y * data.Stride + x * 4, col);
            }
            for (int x = 0; x < w; x++) {
                if (x > x0 - gap && x < x1 + gap) continue;
                for (int y = y0; y <= y1; y++) Marshal.WriteInt32(data.Scan0, y * data.Stride + x * 4, col);
            }
        } finally { bmp.UnlockBits(data); }
        return bmp;
    }
    public void Render() {
        if (OverlayThread.Hop(delegate { Render(); })) return;
        if (!IsHandleCreated || IsDisposed) return;
        IntPtr old = perMonitor ? DpiEnter() : IntPtr.Zero;
        try {
            Rectangle scr = ScreenRect(); lastScr = scr;
            Point pos;
            bool check = Checking;
            if (!check && checkUntil != 0) { checkUntil = 0; keep.Interval = 1000; }
            bool banner = !string.IsNullOrEmpty(Banner);
            using (var bmp = banner ? FrameBanner(Banner, BannerCount, BannerDir, BannerFrac, scr, out pos) : check ? FrameCheck(Doc, scr, OffX + NudgeX, OffY + NudgeY, out pos) : Frame(Doc, scr, OffX + NudgeX, OffY + NudgeY, MatchRing, out pos)) {
                IntPtr sdc = GetDC(IntPtr.Zero), mdc = CreateCompatibleDC(sdc), hb = bmp.GetHbitmap(Color.FromArgb(0)), prev = SelectObject(mdc, hb);
                try {
                    var sz = new Size(bmp.Width, bmp.Height); var sp = new Point(0, 0);
                    var bl = new Blend { Op = 0, Flags = 0, Alpha = 255, Format = 1 };
                    if (TestShift.X != 0 || TestShift.Y != 0) pos = new Point(pos.X + TestShift.X, pos.Y + TestShift.Y);
                    UpdateLayeredWindow(Handle, sdc, ref pos, ref sz, mdc, ref sp, 0, ref bl, 2);
                    Renders++; OverlayThread.Frame();
                } finally { SelectObject(mdc, prev); DeleteObject(hb); DeleteDC(mdc); ReleaseDC(IntPtr.Zero, sdc); }
            }
        } catch (Exception ex) { LastError = ex.Message; }
        finally { DpiLeave(old); }
    }
    // Re-centres when the game window moves / resizes, the game starts or closes, or the resolution changes (Tryhard
    // mode stretches the screen), ends the centre check, and stays above the game.
    void KeepUp() {
        try {
            if (!Visible || IsDisposed) return;
            Rectangle now;
            IntPtr old = perMonitor ? DpiEnter() : IntPtr.Zero;
            try { now = ScreenRect(); } finally { DpiLeave(old); }
            if (now != lastScr || (checkUntil != 0 && !Checking)) Render();
            SetWindowPos(Handle, new IntPtr(-1), 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010 | 0x0200);
        } catch (Exception ex) { LastError = ex.Message; }
    }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); if (Visible) keep.Start(); else keep.Stop(); }
    protected override void OnShown(EventArgs e) { base.OnShown(e); Render(); }
    // (streamer mode: OverlayForm.OnHandleCreated guards the window on the overlay thread)
    protected override void Dispose(bool disposing) {
        if (disposing && OverlayThread.Hop(delegate { Dispose(true); })) return;   // the timer belongs to the overlay thread
        if (disposing) keep.Dispose();
        base.Dispose(disposing);
    }
}

// Dialogues dans le style de l'appli.
public static class Dlg2 {
    // Retourne l'index du bouton choisi, ou -1 (fermeture / Echap).
    public static int Choice(Form owner, string title, string message, string[] buttons, int primary, int danger) {
        int result = -1;
        using (var f = Build(title, message, buttons, primary, danger, delegate(int i) { result = i; })) {
            if (f.ShowOver(owner) != DialogResult.OK) result = -1;
        }
        return result;
    }
    // The dialog, not shown (Choice shows it; -Shots draws it to a picture). picked(i) runs when button i is clicked.
    public static ThemedDialog Build(string title, string message, string[] buttons, int primary, int danger, Action<int> picked) {
        var f = new ThemedDialog();
        {
            int P = ThemedDialog.Pad;
            Font body = ThemedDialog.BodyFont;
            int bw = 0; foreach (string s in buttons) bw += ThemedDialog.ButtonWidth(s, f.Font) + 8;
            int w = Math.Max(440, bw - 8 + 2 * P);
            Size ms = TextRenderer.MeasureText(message ?? "", body, new Size(w - 2 * P, 0), TextFormatFlags.WordBreak);
            var t = new Label(); t.Text = title; t.Font = ThemedDialog.TitleFont; t.ForeColor = Th.Text; t.BackColor = Th.Card; t.UseMnemonic = false; t.SetBounds(P, P - 2, w - 2 * P, 26); f.Controls.Add(t);
            var m = new Label(); m.Text = message; m.Font = body; m.ForeColor = ThemedDialog.BodyColor; m.BackColor = Th.Card; m.UseMnemonic = false; m.SetBounds(P, P + 34, w - 2 * P, ms.Height + 6); f.Controls.Add(m);
            int by = m.Bottom + 24;
            f.ClientSize = new Size(w, by + ThemedDialog.BtnH + P);
            int x = w - P;
            for (int i = buttons.Length - 1; i >= 0; i--) {
                int idx = i;
                var b = new TButton(); b.Text = buttons[i]; b.Primary = (i == primary); b.Danger = (i == danger); b.Solid = b.Danger;
                int bwid = ThemedDialog.ButtonWidth(buttons[i], f.Font);
                x -= bwid; b.SetBounds(x, by, bwid, ThemedDialog.BtnH); x -= 8;
                b.Click += delegate { if (picked != null) picked(idx); f.DialogResult = DialogResult.OK; };
                f.Controls.Add(b);
            }
        }
        return f;
    }
    public static bool Confirm(Form owner, string title, string message, string yes, bool danger) {
        return Choice(owner, title, message, new string[] { L.T("Cancel"), yes }, danger ? -1 : 1, danger ? 1 : -1) == 1;
    }
}

// Pastilles de couleur cliquables.
public class Swatches : Control {
    public Color[] Colors = new Color[] {
        Color.FromArgb(0, 255, 120), Color.FromArgb(0, 230, 255), Color.FromArgb(255, 60, 60), Color.FromArgb(255, 230, 40),
        Color.FromArgb(255, 255, 255), Color.FromArgb(255, 110, 220), Color.FromArgb(170, 110, 255), Color.FromArgb(255, 150, 30) };
    Color val = Color.FromArgb(0, 255, 120);
    public event EventHandler ValueChanged;
    public Swatches() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
        Cursor = Cursors.Hand; Size = new Size(8 * 34, 32);
    }
    public Color Value { get { return val; } set { val = value; Invalidate(); } }
    protected override void OnMouseUp(MouseEventArgs e) {
        int i = e.X / Step();
        if (i >= 0 && i < Colors.Length) { val = Colors[i]; Invalidate(); if (ValueChanged != null) ValueChanged(this, EventArgs.Empty); }
        base.OnMouseUp(e);
    }
    int Step() { return Math.Max(16, Math.Min(34, Width / Math.Max(1, Colors.Length))); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        int st = Step(); float d = Math.Min(24f, st - 8f), ring = d + 6f, top = (Height - d) / 2f;
        for (int i = 0; i < Colors.Length; i++) {
            var r = new RectangleF(i * st + (st - d) / 2f, top, d, d);
            using (var b = new SolidBrush(Colors[i])) g.FillEllipse(b, r);
            // a colour close to the page (white on the light theme) keeps an edge
            if (Th.Contrast(Colors[i], Th.BgOf(this)) < 1.5) using (var pen = new Pen(Th.Muted, 1f)) g.DrawEllipse(pen, r);
            if (Colors[i].ToArgb() == val.ToArgb()) using (var pen = new Pen(Th.Text, 2f)) g.DrawEllipse(pen, i * st + (st - ring) / 2f, top - 3f, ring, ring);
        }
    }
}