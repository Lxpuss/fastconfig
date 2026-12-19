// The animations of docs\looks\animations-choisies.html: open / close of the app, start of the first run, end of the
// first run. Same shapes, times and easing as the page (stage there: 600 x 380), driven by FrameClock. Nothing unless
// Enabled (set by the real app only: never -Shots / tests) and HeroPanel.AnimationsOn; a click or a key skips.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

public static class Intro {
    public static bool Enabled;
    const float OpenMs = 1500f, CloseMs = 600f, SetupMs = 2300f, FinishMs = 1450f;

    static bool Can(Form f) { return Enabled && f != null && !f.IsDisposed && f.Visible && f.Left > -9000 && f.WindowState != FormWindowState.Minimized && HeroPanel.AnimationsOn; }

    // ---------- easings of the page ----------
    static float Out(float x) { return Ease.Bez(0.16f, 1f, 0.3f, 1f, x); }
    static float Io(float x) { return Ease.Bez(0.76f, 0f, 0.18f, 1f, x); }
    static float In(float x) { return Ease.Bez(0.6f, 0f, 0.8f, 0.2f, x); }
    static float Soft(float x) { return Ease.Bez(0.3f, 0f, 0.1f, 1f, x); }
    static float Seg(float t, float a, float b) { return Ease.Clamp((t - a) / (b - a)); }
    static float Lerp(float a, float b, float p) { return a + (b - a) * p; }

    // ---------- the app's blocks (they slide / fade in one after the other) ----------
    public class Block { public Bitmap Face; public Rectangle At; }
    [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr h, IntPtr dc, int flags);
    static Bitmap Snap(Control c) {
        try {
            var b = new Bitmap(Math.Max(1, c.Width), Math.Max(1, c.Height), PixelFormat.Format32bppPArgb);
            using (var g = Graphics.FromImage(b)) {
                IntPtr dc = g.GetHdc();
                bool ok = PrintWindow(c.Handle, dc, 2);
                g.ReleaseHdc(dc);
                if (!ok) { b.Dispose(); return null; }
            }
            return b;
        } catch (Exception) { return null; }
    }
    static void Collect(Form f, Control host, Control skip, List<Block> into, int depth) {
        for (int i = host.Controls.Count - 1; i >= 0; i--) {   // back to front
            Control c = host.Controls[i];
            if (c == skip || c is FxCover || !c.Visible || c.Width < 4 || c.Height < 4) continue;
            if (depth < 2 && c.HasChildren && c.Width > f.ClientSize.Width / 2 && c.Height > f.ClientSize.Height / 2) { Collect(f, c, skip, into, depth + 1); continue; }
            Bitmap face = Snap(c); if (face == null) continue;
            into.Add(new Block { Face = face, At = new Rectangle(f.PointToClient(c.PointToScreen(Point.Empty)), c.Size) });
        }
    }
    public static List<Block> Blocks(Form f, Control skip) { var l = new List<Block>(); Collect(f, f, skip, l, 0); return l; }
    static int[] Order(List<Block> l) {
        var idx = new List<int>(); for (int i = 0; i < l.Count; i++) idx.Add(i);
        idx.Sort(delegate(int a, int b) { int c = l[a].At.Top.CompareTo(l[b].At.Top); return c != 0 ? c : l[a].At.Left.CompareTo(l[b].At.Left); });
        var rank = new int[l.Count]; for (int i = 0; i < idx.Count; i++) rank[idx[i]] = Math.Min(5, i);
        return rank;
    }
    static void DrawBlock(Graphics g, Block b, float alpha, float dx) {
        if (alpha <= 0f) return;
        var at = new Rectangle(b.At.X + (int)Math.Round(dx), b.At.Y, b.At.Width, b.At.Height);
        if (alpha >= 1f) { g.DrawImageUnscaled(b.Face, at.Location); return; }
        using (var ia = new ImageAttributes()) {
            var m = new ColorMatrix(); m.Matrix33 = alpha; ia.SetColorMatrix(m);
            g.DrawImage(b.Face, at, 0, 0, b.Face.Width, b.Face.Height, GraphicsUnit.Pixel, ia);
        }
    }

    // ---------- shapes (src\ui\IntroShapes.cs, shared with the loading cover of FastConfig.exe) ----------
    static Color Dark { get { return Th.Bg; } }   // every colour follows the user's theme
    static IntroShapes.Look Colours { get { return new IntroShapes.Look(Th.Bg, Th.Accent, Th.Accent2, Th.Accent3); } }
    static PointF[] PlaneShape(Size s, float p) { return IntroShapes.PlaneShape(s, p); }
    static void Plane(Graphics g, Size s, int n, float p) { IntroShapes.Plane(g, s, n, p, Colours); }
    static void Logo(Graphics g, float x, float y, float size, Color tile, Color f) { IntroShapes.Logo(g, x, y, size, tile, f); }

    // ---------- opening (0 .. 1500 ms) ----------
    public static void DrawOpen(Graphics g, Size s, float t, List<Block> blocks, int[] rank, PointF dock, float dockSize) { DrawOpen(g, s, t, blocks, rank, dock, dockSize, true); }
    static void DrawOpen(Graphics g, Size s, float t, List<Block> blocks, int[] rank, PointF dock, float dockSize, bool light) {
        Th.Hq(g); g.Clear(Th.Bg);
        float k = Math.Min(s.Width / 600f, s.Height / 380f);
        for (int i = 0; i < blocks.Count; i++) {
            float a = 780f + rank[i] * 45f, p = Out(Seg(t, a, a + 450f));
            if (blocks[i].At.Top == 0 && t >= 1180f) p = 1f;   // the title bar is there when the logo lands in it
            DrawBlock(g, blocks[i], p, -22f * k * (1f - p));
        }
        IntroShapes.Front(g, s, t, light ? t : IntroShapes.SweepEndMs, t, dock, dockSize, Colours);
    }

    // ---------- the loading cover (src\host\Host.cs): FastConfig.exe shows the first part while the app loads ----------
    public static string SplashFile;   // the colours the cover uses next time (<data>\splash.txt)
    // Also the window's bounds (left;top;width;height, fields 6-9): the cover is drawn where the window will be, whatever place and size
    // (or maximised) the player left it at. A window that is hidden / minimised keeps the bounds already in the file.
    static void SaveSplash(Form f) {
        try {
            if (!Enabled || string.IsNullOrEmpty(SplashFile)) return;
            string now = Th.Bg.ToArgb() + ";" + Th.Accent.ToArgb() + ";" + (Th.Gradient ? Th.Accent2.ToArgb() : 0) + ";" + (Th.Gradient ? Th.Accent3.ToArgb() : 0) + ";" + (HeroPanel.AnimationsOn ? 1 : 0);
            if (f != null && !f.IsDisposed && f.IsHandleCreated && f.Visible && f.Left > -9000 && f.WindowState != FormWindowState.Minimized) now += ";" + f.Left + ";" + f.Top + ";" + f.Width + ";" + f.Height;
            else if (System.IO.File.Exists(SplashFile)) { string[] old = System.IO.File.ReadAllText(SplashFile).Split(';'); if (old.Length >= 9) now += ";" + string.Join(";", old, 5, 4); }
            if (!System.IO.File.Exists(SplashFile) || System.IO.File.ReadAllText(SplashFile) != now) System.IO.File.WriteAllText(SplashFile, now);
        } catch (Exception) { }
    }
    static Action TakeCover() {
        var drop = AppDomain.CurrentDomain.GetData("FastConfig.Cover") as Action;
        AppDomain.CurrentDomain.SetData("FastConfig.Cover", null);
        return drop;
    }
    // before the window is shown: it stays clear while the cover is up, Launch takes over from there
    public static void Prepare(Form f) {
        if (AppDomain.CurrentDomain.GetData("FastConfig.Cover") != null) f.Opacity = 0;
    }
    [DllImport("dwmapi.dll")] static extern int DwmFlush();

    // ---------- closing (0 .. 600 ms: 2300 .. 2900 on the page) ----------
    public static void DrawClose(Graphics g, Size s, float t, Bitmap app) {
        Th.Hq(g); g.Clear(Th.Bg);
        if (app != null) g.DrawImageUnscaled(app, 0, 0);
        float k = Math.Min(s.Width / 600f, s.Height / 380f);
        for (int n = 0; n < 3; n++) { float b = n == 2 ? 0f : n == 1 ? 50f : 100f; if (t > b) Plane(g, s, n + 1, 1.04f * (1f - Out(Seg(t, b, b + 260f)))); }
        if (t > 120f && t < 540f) {
            float up = Out(Seg(t, 120f, 300f)), off = In(Seg(t, 300f, 540f)), al = t < 300f ? up : 1f - off, size = 120f * k;
            float x = s.Width / 2f - size / 2f + (-14f * (1f - up) + 40f * off) * k, y = s.Height / 2f - size / 2f + (62f * (1f - up) - 180f * off) * k;
            float gp = t < 300f ? 0f : t < 380f ? Soft(Seg(t, 300f, 380f)) : 1f;
            for (int n = 0; n < 3; n++) {
                float d = (3 - n) * 17f * k, ga = t < 380f ? (0.22f + n * 0.07f) * gp : (0.22f + n * 0.07f) * (1f - Seg(t, 380f, 540f));
                if (ga > 0.005f) Logo(g, x - d * 0.4f * gp, y + d * 1.8f * gp, size, Color.Transparent, Color.FromArgb((int)(255 * ga), Dark));
            }
            Logo(g, x, y, size, Color.FromArgb((int)(255 * al), Dark), Color.FromArgb((int)(255 * al), Th.Accent));
        }
    }
    // the window itself: shrinks a little and is wiped away to the right behind a slanted edge (320 .. 600 ms)
    public static Region CloseCut(Size s, float t) {
        float p = Io(Seg(t, 320f, 600f)), sc = 1f - 0.035f * p, w = s.Width, h = s.Height;
        var q = new PointF[] { new PointF(Lerp(-0.2f, 1.2f, p) * w, -0.2f * h), new PointF(1.4f * w, -0.2f * h), new PointF(1.2f * w, 1.2f * h), new PointF(Lerp(-0.4f, 1.0f, p) * w, 1.2f * h) };
        using (var path = new GraphicsPath()) {
            path.AddPolygon(q);
            var r = new Region(path);
            r.Intersect(new RectangleF(w * (1f - sc) / 2f, h * (1f - sc) / 2f, w * sc, h * sc));
            return r;
        }
    }

    // ---------- first run, start (0 .. 2300 ms) ----------
    public static void DrawSetup(Graphics g, Size s, float t, string title) {
        Th.Hq(g); g.Clear(Th.Bg);
        float k = Math.Min(s.Width / 600f, s.Height / 380f), ox = (s.Width - 600f * k) / 2f, oy = (s.Height - 380f * k) / 2f;
        float tx, ty, sc;
        if (t < 720f) { float p = Ease.Bez(0.65f, 0f, 0.15f, 1f, Seg(t, 160f, 720f)); tx = Lerp(12, 1, p); ty = Lerp(16, 1, p); sc = Lerp(16f, 2.1f, p); }
        else { float p = Ease.Bez(0.2f, 0.6f, 0.2f, 1f, Seg(t, 720f, 1250f)); tx = Lerp(1, 0, p); ty = Lerp(1, 0, p); sc = Lerp(2.1f, 1f, p); }
        // element 120 x 120 at (240, 104), transform origin 40% 58.6%
        float orx = 240f + 48f, ory = 104f + 70.32f;
        float lx = orx + tx + (240f - orx) * sc, ly = ory + ty + (104f - ory) * sc;
        Logo(g, ox + lx * k, oy + ly * k, 120f * sc * k, Th.Accent, Dark);
        float tp = Out(Seg(t, 1000f, 1600f));
        if (t > 1000f) using (var ff = new Font(Th.H(22f).FontFamily, 36f * k, FontStyle.Bold | FontStyle.Italic, GraphicsUnit.Pixel))
        using (var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap })
        using (var br = new SolidBrush(Th.Text)) {
            float w = g.MeasureString(title, ff).Width + 16f * k, h = 44f * k, x = (s.Width - w) / 2f, y = oy + 250f * k + 8f * k * (1f - tp), sk = 14f * k;
            var st = g.Save();
            using (var path = new GraphicsPath()) {
                path.AddPolygon(new PointF[] { new PointF(x, y), new PointF(x + w * 1.08f * tp, y), new PointF(x - sk + (w + sk) * tp, y + h), new PointF(x - sk, y + h) });
                g.SetClip(path);
            }
            g.DrawString(title, ff, br, new RectangleF(x - 40, y, w + 80, h), sf);
            g.Restore(st);
        }
        float rp = Out(Seg(t, 1250f, 1750f));
        if (rp > 0f) {
            float x = ox + 272f * k, y = oy + 304f * k, w = 56f * k * rp, h = 3f * k, sk = h * 0.22f;
            using (var b = Th.AccentBrush(new RectangleF(x, y, Math.Max(1f, w), h))) g.FillPolygon(b, new PointF[] { new PointF(x + sk, y), new PointF(x + w + sk, y), new PointF(x + w - sk, y + h), new PointF(x - sk, y + h) });
        }
    }

    // ---------- first run, end (0 .. 1450 ms + 50 per block: 600 .. 2300 on the page) ----------
    public static void DrawFinish(Graphics g, Size s, float t, List<Block> blocks, int[] rank) {
        Th.Hq(g); g.Clear(Th.Bg);
        if (blocks != null) for (int i = 0; i < blocks.Count; i++) DrawBlock(g, blocks[i], Soft(Seg(t, 1050f + rank[i] * 50f, 1450f + rank[i] * 50f)), 0f);
        Plane(g, s, 3, t < 500f ? -1.02f * (1f - Io(Seg(t, 0f, 500f))) : 1.04f * Io(Seg(t, 500f, 1000f)));
    }

    // ---------- playing ----------
    class Skip : IMessageFilter {
        public Action Now;
        public bool PreFilterMessage(ref Message m) {
            if (m.Msg == 0x100 || m.Msg == 0x104 || m.Msg == 0x201 || m.Msg == 0x204 || m.Msg == 0x207) { Now(); return true; }
            return false;
        }
    }
    static void Skippable(Control cover) {
        var s = new Skip(); s.Now = delegate { cover.Dispose(); };
        Application.AddMessageFilter(s);
        cover.Disposed += delegate { Application.RemoveMessageFilter(s); };
    }
    static void Free(List<Block> l) { if (l != null) { foreach (var b in l) b.Face.Dispose(); l.Clear(); } }

    static FxCover opening; static Control setupOn; static string setupTitle;

    public static void Launch(Form f) {
        Action drop = TakeCover();
        try {
            SaveSplash(f);
            if (!Can(f)) { if (drop != null) { f.Opacity = 1; drop(); } PlayPendingSetup(); Done(); return; }
            f.Update();
            var blocks = Blocks(f, null); var rank = Order(blocks);
            bool resume = drop != null;   // the cover has played the start: only the planes leaving are left
            float from = resume ? IntroShapes.PlanesHoldMs : 0f;
            var cover = new FxCover(OpenMs - from, null); cover.Bounds = f.ClientRectangle;
            int tb = 44; foreach (Control c in f.Controls) if (c is TitleBar) tb = c.Height;
            float mark = Th.Wordmark != null && Th.Bg.GetBrightness() < 0.5f ? Th.Wordmark.Height : 22f;
            var dock = new PointF(18f + mark / 2f, tb / 2f);
            cover.Draw = delegate(Graphics g, float ms) { DrawOpen(g, cover.Size, from + ms, blocks, rank, dock, mark, !resume); };
            // the window arrives from depth (0 .. 300 ms): it fades and grows from 94 %
            FrameTimer tm = null; Region was = f.Region;
            Action arrived = delegate {
                if (tm == null) return;
                tm.Dispose(); tm = null; if (f.IsDisposed) return;
                f.Opacity = 1; Region r = f.Region; f.Region = was; if (r != null && r != was) r.Dispose();
            };
            if (!resume) {
                f.Opacity = 0;
                tm = new FrameTimer { Interval = 15 }; var w = new Tween(); w.Start(300f);
                tm.Tick += delegate {
                    float now = w.Ms;
                    if (now >= 300f || f.IsDisposed) { arrived(); return; }
                    float p = Out(now / 300f), sc = 0.94f + 0.06f * p;
                    f.Opacity = p;
                    Region old = f.Region;
                    f.Region = new Region(new RectangleF(f.Width * (1f - sc) / 2f, f.Height * (1f - sc) / 2f, f.Width * sc, f.Height * sc));
                    if (old != null && old != was) old.Dispose();
                };
            }
            opening = cover;
            cover.Disposed += delegate { arrived(); Free(blocks); opening = null; if (f.IsHandleCreated && !f.IsDisposed) PlayPendingSetup(); Done(); };
            if (tm != null) tm.Start();
            cover.Run(f);
            Skippable(cover);
            if (resume) {   // the same picture is there: the window takes over from the loading cover
                cover.Refresh(); f.Opacity = 1; f.Activate(); f.Update();
                try { DwmFlush(); } catch (Exception) { }
                drop();
            }
        } catch (Exception) { try { f.Opacity = 1; if (drop != null) drop(); } catch (Exception) { } Done(); }
    }

    // The opening is over (or there is none): what the start left for later can run (TryhardSwitch.ps1).
    public static Action WhenOpened;
    static void Done() { Action a = WhenOpened; WhenOpened = null; if (a != null) try { a(); } catch (Exception) { } }

    // Show-FirstRun: over the setup panel. Before the window is shown (or while it opens): played after the opening.
    public static void Setup(Control panel, string title) {
        if (!Enabled || !HeroPanel.AnimationsOn || panel == null) return;
        setupOn = panel; setupTitle = title;
        Form f = panel.FindForm();
        if (opening == null && f != null && f.Visible) PlayPendingSetup();
    }
    static void PlayPendingSetup() {
        Control p = setupOn; setupOn = null;
        try {
            if (p == null || p.IsDisposed) return;
            Form f = p.FindForm(); if (!Can(f)) return;
            string title = setupTitle;
            var cover = new FxCover(SetupMs, null); cover.Bounds = p.Bounds;
            cover.Draw = delegate(Graphics g, float ms) { DrawSetup(g, cover.Size, ms, title); };
            p.Disposed += delegate { cover.Dispose(); };
            cover.Run(f);
            Skippable(cover);
        } catch (Exception) { }
    }

    // "Open Home" at the end of the first run: the lime plane covers, `then` switches to the app, the plane leaves.
    public static void Finish(Form f, Action then) {
        if (!Can(f)) { then(); return; }
        var cover = new FxCover(FinishMs + 250f, null); cover.Bounds = f.ClientRectangle;
        List<Block> blocks = null; int[] rank = null; bool done = false;
        Action change = delegate {
            if (done) return; done = true;
            then();
            try { if (!cover.IsDisposed && !f.IsDisposed) { cover.BringToFront(); f.Update(); blocks = Blocks(f, cover); rank = Order(blocks); } } catch (Exception) { }
        };
        cover.Draw = delegate(Graphics g, float ms) { DrawFinish(g, cover.Size, ms, blocks, rank); };
        cover.Cut = delegate(float ms) {
            if (ms >= 500f) { change(); return new Region(new Rectangle(Point.Empty, cover.Size)); }
            using (var path = new GraphicsPath()) { path.AddPolygon(PlaneShape(cover.Size, -1.02f * (1f - Io(Seg(ms, 0f, 500f))))); return new Region(path); }
        };
        cover.Region = new Region(Rectangle.Empty);
        cover.Disposed += delegate { try { if (!f.IsDisposed) change(); } catch (Exception) { } Free(blocks); };
        cover.Run(f);
        Skippable(cover);
    }

    // ---------- closing: a ghost of the window plays it, the app itself is already hidden / done ----------
    // wait = true (quit): returns when it is over (never more than 1 s). wait = false (to the tray): plays on its own.
    public static void Close(Form f, bool wait) {
        Ghost gh = null;
        try {
            SaveSplash(f);
            if (!Can(f)) return;
            Bitmap app = Snap(f); if (app == null) return;
            gh = new Ghost(app, f.Bounds);
            gh.Play();
            f.Hide();
            if (!wait) { Skippable(gh); return; }
            Skippable(gh);
            var sw = System.Diagnostics.Stopwatch.StartNew();
            while (!gh.IsDisposed && sw.ElapsedMilliseconds < 1000) { Application.DoEvents(); System.Threading.Thread.Sleep(2); }
            gh.Dispose();
        } catch (Exception) { if (gh != null) gh.Dispose(); }
    }

    class Ghost : Form {
        readonly Bitmap app; Tween w; FrameTimer tm; float now;
        public Ghost(Bitmap face, Rectangle at) {
            app = face;
            FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual; Bounds = at; TopMost = true;
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.Opaque, true);
        }
        protected override bool ShowWithoutActivation { get { return true; } }
        protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); TestShade.Cloak(Handle); }
        protected override CreateParams CreateParams { get { var p = base.CreateParams; p.ExStyle |= 0x08000000 | 0x80; return p; } }   // NOACTIVATE | TOOLWINDOW
        public void Play() {
            Show(); w.Start(CloseMs);
            tm = new FrameTimer { Interval = 15 };
            tm.Tick += delegate {
                now = w.Ms;
                if (now >= CloseMs) { Dispose(); return; }
                if (now > 320f) { Region old = Region; Region = CloseCut(Size, now); if (old != null) old.Dispose(); }
                Invalidate();
            };
            tm.Start();
        }
        protected override void OnPaint(PaintEventArgs e) { DrawClose(e.Graphics, ClientSize, now, app); }
        protected override void Dispose(bool disposing) {
            if (disposing) { if (tm != null) tm.Dispose(); app.Dispose(); }
            base.Dispose(disposing);
        }
    }
}

// A resolution change hidden behind black: fade in, the mode changes while fully black, a settle wait so the monitor is
// back, fade out. The cover lives on its own thread (a busy or hung UI thread never leaves it on screen), takes no focus,
// lets clicks through, and a watchdog removes it whatever happens. Only its own switch (Settings > Transition) turns it
// off: Windows animation settings and Performance mode do not, a fade to black moves nothing.
// SettleMs is long on purpose: a monitor stays dark for about a second while it takes a new mode, and a fade back that
// ends in that time is never seen.
public static class ScreenFade {
    public const int FadeInMs = 300, SettleMs = 1200, FadeOutMs = 450, WatchdogMs = 8000;
    public static bool Enabled;          // the real app only (never -Shots / tests)
    public static bool On = true;        // Settings > Transition
    public static float Speed = 1f;      // Fast 0.7, Normal 1, Slow 1.8
    public static bool OffScreen;        // tests: the whole sequence, away from the real screens
    public static string Trace = "";     // tests
    static readonly object gate = new object();
    static Thread thread; static Cover cover;

    public static bool Active { get { lock (gate) return thread != null && thread.IsAlive; } }

    // What the cover spans: the screens as they are, grown enough for a w x h mode coming next and for monitors that move.
    // Never past 16000 px a side: the desktop compositor cannot draw a surface beyond 16384.
    public static Rectangle CoverBounds(Rectangle screens, int w, int h) {
        const int pad = 1200, max = 16000;
        int cw = screens.Width + pad + Math.Max(pad, w), ch = screens.Height + pad + Math.Max(pad, h);
        int x = screens.X - pad, y = screens.Y - pad;
        if (cw > max) { x += (cw - max) / 2; cw = max; }
        if (ch > max) { y += (ch - max) / 2; ch = max; }
        return new Rectangle(x, y, cw, ch);
    }

    // One monitor changes mode: the cover spans that monitor only (grown enough for the w x h mode coming next), the other
    // screens keep showing. One monitor in all, or its rectangle unknown = the old whole-desktop cover. Pure (tests).
    public static Rectangle CoverRect(Rectangle[] all, Rectangle desktop, Rectangle target, int w, int h) {
        if (all == null || all.Length < 2 || target.Width <= 0 || target.Height <= 0) return CoverBounds(desktop, w, h);
        return new Rectangle(target.X, target.Y, Math.Max(target.Width, w), Math.Max(target.Height, h));
    }

    public static bool Before() { return Before(0, 0); }
    // just before the mode changes (to w x h): returns once the screens are black; false = no cover or not black in time
    public static bool Before(int w, int h) { return Before(w, h, null); }
    // device: Windows name of the monitor that changes ("\\.\DISPLAY2"), "" = the primary monitor, null = every screen
    public static bool Before(int w, int h, string device) {
        try {
            if (!Enabled || !On) return false;
            Cover c;
            lock (gate) {
                if (cover != null && !cover.Done && thread.IsAlive) {
                    c = cover; c.Release(false); c.Retarget(device, w, h);
                    if (c.Leaving) c.Black.Reset();   // already fading back: wait until it is black again
                } else {
                    c = cover = new Cover(FadeInMs * Speed, SettleMs * Speed, FadeOutMs * Speed, OffScreen, w, h, device);
                    thread = new Thread(c.Run); thread.IsBackground = true; thread.SetApartmentState(ApartmentState.STA); thread.Name = "ScreenFade";
                    thread.Start();
                }
            }
            return c.Black.WaitOne((int)(FadeInMs * Speed) + 600) && !c.Done;
        } catch (Exception) { return false; }
    }
    // the mode has changed (or failed to): settle, then fade out
    public static void After() { try { lock (gate) { if (cover != null) cover.Release(true); } } catch (Exception) { } }
    // before a box is shown: until the cover is gone
    public static void Wait() {
        try { Thread t; lock (gate) t = thread; if (t != null && t.IsAlive) t.Join(WatchdogMs); } catch (Exception) { }
    }

    class Cover {
        [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
        [DllImport("dwmapi.dll")] static extern int DwmFlush();
        public volatile bool Leaving;
        int toW, toH; volatile string dev; volatile bool replace;
        public readonly ManualResetEvent Black = new ManualResetEvent(false);
        public volatile bool Done;
        volatile bool released; volatile int releasedAt;
        readonly float fadeIn, settle, fadeOut; readonly bool off;
        public Cover(float i, float s, float o, bool offScreen, int w, int h, string device) { fadeIn = i; settle = s; fadeOut = o; off = offScreen; toW = w; toH = h; dev = device; }
        // a second change while the cover is up: another monitor (or another size) = the whole desktop, so nothing shows through
        public void Retarget(string device, int w, int h) {
            if (!string.Equals(dev, device, StringComparison.OrdinalIgnoreCase)) dev = null;
            toW = Math.Max(toW, w); toH = Math.Max(toH, h); replace = true;
        }
        // where the cover sits right now (fresh monitor rectangles: they move while a mode changes)
        Rectangle Area() {
            Rectangle desk = SystemInformation.VirtualScreen;
            string d = dev;
            if (d == null) return CoverBounds(desk, toW, toH);
            Screen[] all = Screen.AllScreens; Rectangle[] rects = new Rectangle[all.Length]; Rectangle target = Rectangle.Empty;
            for (int k = 0; k < all.Length; k++) {
                rects[k] = all[k].Bounds;
                if (d.Length == 0 ? all[k].Primary : string.Equals(all[k].DeviceName, d, StringComparison.OrdinalIgnoreCase)) target = all[k].Bounds;
            }
            return CoverRect(rects, desk, target, toW, toH);
        }
        public void Release(bool yes) { releasedAt = Environment.TickCount; released = yes; }

        public void Run() {
            Window w = null; var tm = new System.Windows.Forms.Timer();
            try {
                w = new Window(); w.Opacity = 0;
                Action place = delegate {
                    Rectangle v = off ? new Rectangle(-32000, -32000, 100, 100) : Area();
                    SetWindowPos(w.Handle, new IntPtr(-1), v.X, v.Y, v.Width, v.Height, 0x10);   // TOPMOST, NOACTIVATE
                };
                w.Show(); place();
                var sw = System.Diagnostics.Stopwatch.StartNew(); double outAt = -1, a = 0; int changed = 0; bool black = false;
                w.DisplayChanged = delegate { changed = Environment.TickCount; place(); Trace += "displaychange "; };
                tm.Interval = 15;
                // black only once it is really on screen: opacity set, then two composed frames
                Action solid = delegate { w.Opacity = 0.996; try { DwmFlush(); DwmFlush(); } catch (Exception) { } Black.Set(); };
                tm.Tick += delegate {
                    double t = sw.Elapsed.TotalMilliseconds;
                    if (replace) { replace = false; place(); }
                    if (t > WatchdogMs) { Trace += "watchdog "; Done = true; Application.ExitThread(); return; }
                    if (!black) {
                        a = Math.Min(1.0, t / fadeIn);
                        if (a >= 1.0) { black = true; Trace += "black "; solid(); return; }
                    } else if (outAt < 0) {
                        int now = Environment.TickCount;
                        if (!released) Black.Set();
                        else if (now - releasedAt >= settle && (changed == 0 || now - changed >= settle)) { outAt = t; Leaving = true; Trace += "fadeout "; }
                    } else if (!released) { outAt = -1; a = 1.0; Leaving = false; Trace += "black "; solid(); return; }   // a second change while leaving: black again
                    else {
                        a = Math.Max(0.0, 1.0 - (t - outAt) / fadeOut);
                        if (a <= 0.0) { Done = true; Application.ExitThread(); return; }
                    }
                    w.Opacity = Math.Min(0.996, a);
                };
                tm.Start();
                Application.Run();
            } catch (Exception) { }
            finally { Done = true; tm.Dispose(); if (w != null) w.Dispose(); Black.Set(); Trace += "gone "; }
        }
    }

    class Window : Form {
        public Action DisplayChanged;
        protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); TestShade.Cloak(Handle); }
        public Window() { FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual; BackColor = Color.Black; Location = new Point(-32000, -32000); Size = new Size(10, 10); }
        protected override bool ShowWithoutActivation { get { return true; } }
        // LAYERED | TRANSPARENT (click through) | NOACTIVATE | TOOLWINDOW | TOPMOST
        protected override CreateParams CreateParams { get { var p = base.CreateParams; p.ExStyle |= 0x80000 | 0x20 | 0x08000000 | 0x80 | 0x8; return p; } }
        protected override void WndProc(ref Message m) { base.WndProc(ref m); if (m.Msg == 0x7E && DisplayChanged != null) DisplayChanged(); }
    }
}

// First run, the screen transition question: a small looping picture of what a resolution change looks like, on the
// user's own screen picture (ScreenPic, memory only). The loop runs only while the control is on screen.
public class TransitionPreview : Control {
    public bool Smooth; public float Speed = 1f;
    FrameTimer tm; double t0 = -1; Bitmap small;
    public TransitionPreview() { SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.Opaque, true); }
    public bool Looping { get { return tm != null && tm.Enabled; } }
    bool Shown_ { get { Form f = FindForm(); return Visible && f != null && f.Visible && f.WindowState != FormWindowState.Minimized; } }
    // how black the picture is at ms into the loop
    public float Dark(float ms) {
        const float at = 900f;
        if (!Smooth) return ms >= at && ms < at + 450f ? 1f : 0f;
        float i = ScreenFade.FadeInMs * Speed, s = ScreenFade.SettleMs * Speed, o = ScreenFade.FadeOutMs * Speed;
        return ms < at ? 0f : ms < at + i ? (ms - at) / i : ms < at + i + s ? 1f : Ease.Clamp(1f - (ms - at - i - s) / o);
    }
    // one loop: long enough for the slowest fade to finish
    public float LoopMs { get { return Math.Max(2600f, 900f + (ScreenFade.FadeInMs + ScreenFade.SettleMs + ScreenFade.FadeOutMs) * Speed + 600f); } }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics;
        if (small == null || small.Size != Size) {
            if (small != null) small.Dispose();
            small = new Bitmap(Math.Max(1, Width), Math.Max(1, Height), PixelFormat.Format32bppPArgb);
            using (var s = Graphics.FromImage(small)) {
                Bitmap pic = ScreenPic.Picture;
                if (pic != null) { s.InterpolationMode = InterpolationMode.HighQualityBilinear; s.DrawImage(pic, new Rectangle(0, 0, Width, Height)); }
                else {   // no picture of the screen: a plain desktop
                    s.Clear(Th.Card2);
                    using (var b = new SolidBrush(Th.Mix(Th.Card2, Th.Text, 0.35f))) s.FillRectangle(b, Width / 8, Height / 6, Width / 2, Height / 2);
                    using (var b = new SolidBrush(Th.Side)) s.FillRectangle(b, 0, Height - Height / 10, Width, Height / 10);
                }
            }
        }
        g.DrawImageUnscaled(small, 0, 0);
        bool run = Intro.Enabled && HeroPanel.AnimationsOn && Shown_;
        if (run && !Looping) {
            if (tm == null) {
                tm = new FrameTimer { Interval = 30 };
                tm.Tick += delegate { if (IsDisposed || !Shown_) tm.Stop(); else Invalidate(); };
            }
            t0 = FrameClock.Now; tm.Start();
        }
        float d = run ? Dark((float)((FrameClock.Now - t0) % LoopMs)) : 0f;
        if (d > 0f) using (var b = new SolidBrush(Color.FromArgb((int)(255 * d), 0, 0, 0))) g.FillRectangle(b, ClientRectangle);
    }
    protected override void Dispose(bool disposing) {
        if (disposing) { if (tm != null) tm.Dispose(); if (small != null) { small.Dispose(); small = null; } }
        base.Dispose(disposing);
    }
}

// Starting FastConfig again while it runs shows the running window instead of an error box. Two named events per data
// folder: "ask" (set by the second launch) and its ".ok" answer. The second launch of FastConfig.exe does the same in
// src\host\Host.cs.
public static class ShowSignal {
    [DllImport("user32.dll")] static extern bool AllowSetForegroundWindow(int pid);
    static EventWaitHandle ask, ok; static RegisteredWaitHandle wait;

    // show: runs on ui's thread; false = this instance is on its way out and does not answer
    public static void Listen(string name, Control ui, Func<bool> show) {
        Stop();
        ask = new EventWaitHandle(false, EventResetMode.AutoReset, name);
        ok = new EventWaitHandle(false, EventResetMode.AutoReset, name + ".ok");
        EventWaitHandle answer = ok;
        Action run = delegate { try { if (show()) answer.Set(); } catch (Exception) { } };
        wait = ThreadPool.RegisterWaitForSingleObject(ask, delegate { try { if (ui.IsHandleCreated && !ui.IsDisposed) ui.BeginInvoke(run); } catch (Exception) { } }, null, Timeout.Infinite, false);
    }
    public static void Stop() {
        if (wait != null) { wait.Unregister(null); wait = null; }
        if (ask != null) { ask.Close(); ask = null; }
        if (ok != null) { ok.Close(); ok = null; }
    }
    // asks the running instance to show its window; true when it answered
    public static bool Ask(string name, int ms) {
        try {
            EventWaitHandle a, o;
            if (!EventWaitHandle.TryOpenExisting(name, out a)) return false;
            using (a) {
                if (!EventWaitHandle.TryOpenExisting(name + ".ok", out o)) return false;
                using (o) { o.Reset(); AllowSetForegroundWindow(-1); a.Set(); return o.WaitOne(ms); }
            }
        } catch (Exception) { return false; }
    }
}
