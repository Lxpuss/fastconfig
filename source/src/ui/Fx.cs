// Animations that act on whole controls (docs\looks\animations-2.html): a block that glides to its new place instead of
// jumping, delete (12), error shake (13), theme wipe (7); open / close: Intro.cs. All driven by FrameClock; no PowerShell per frame;
// nothing in Performance mode / Windows animations off (HeroPanel.AnimationsOn): the final state is there at once.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public static class Fx {
    static bool Can(Control c) {
        if (c == null || c.IsDisposed || !c.IsHandleCreated || !c.Visible || !HeroPanel.AnimationsOn || Th.Idle(c)) return false;
        Form f = c.FindForm(); return f == null || f.Left > -9000;   // off-screen (-Shots, tests): the final state at once
    }

    // ---------- glide: a control moves to a new Top (the Home list when the sentence above grows) ----------
    class Move { public FrameTimer T; public Tween W; public int From, To; }
    static readonly Dictionary<Control, Move> moves = new Dictionary<Control, Move>();
    public static void Glide(Control c, int top) {
        Move m;
        if (c == null) return;
        if (moves.TryGetValue(c, out m)) { if (m.To == top) return; m.T.Dispose(); moves.Remove(c); }
        if (c.Top == top) return;
        if (!Can(c)) { c.Top = top; return; }
        m = new Move { From = c.Top, To = top, T = new FrameTimer { Interval = 15 } };
        m.W.Start(300f);
        Move mm = m;
        m.T.Tick += delegate {
            float p = mm.W.P;
            if (!c.IsDisposed) c.Top = (int)Math.Round(mm.From + (mm.To - mm.From) * Ease.Out(p));
            if (p >= 1f || c.IsDisposed) { mm.T.Dispose(); moves.Remove(c); }
        };
        moves[c] = m; m.T.Start();
    }
    // a layout that places the control itself (resize): drop any glide in flight
    public static void Still(Control c) { Move m; if (c != null && moves.TryGetValue(c, out m)) { m.T.Dispose(); moves.Remove(c); } }

    // ---------- page opened: the list rows come in one after the other (animations.html) ----------
    public static void Cascade(Control page) {
        if (page == null || !HeroPanel.AnimationsOn) return;
        var rows = new List<Control>(); Find(page, rows);
        rows.Sort(delegate(Control a, Control b) { return a.Top.CompareTo(b.Top); });
        for (int i = 0; i < rows.Count; i++) ((HomeRow)rows[i]).SlideIn(Math.Min(i, 10) * 50);
        var tiles = new List<Control>(); foreach (Control x in page.Controls) if (x is OverTile && x.Visible) tiles.Add(x);
        tiles.Sort(delegate(Control a, Control b) { return a.Left.CompareTo(b.Left); });
        for (int i = 0; i < tiles.Count; i++) Rise(tiles[i], Math.Min(i, 8) * 45);
        // card pages (Library, capture, app volume, recap, module pages, Settings): the cards on screen come up in the same
        // way, top to bottom. Only those in view: moving what is below the fold would cost frames for nothing.
        var cards = new List<Control>();
        foreach (Control x in page.Controls) if ((x is TCard || x is ModuleCard) && x.Visible && x.Top < page.ClientSize.Height && x.Bottom > 0) cards.Add(x);
        cards.Sort(delegate(Control a, Control b) { return a.Top != b.Top ? a.Top.CompareTo(b.Top) : a.Left.CompareTo(b.Left); });
        for (int i = 0; i < cards.Count; i++) Rise(cards[i], Math.Min(i, 6) * 35, 12);   // a short lift: cards sit close under captions
    }
    static void Rise(Control c, int delay, int lift = 28) {
        if (!Can(c) || moves.ContainsKey(c)) return;
        var m = new Move { From = c.Top + (int)(lift * c.DeviceDpi / 96f), To = c.Top, T = new FrameTimer { Interval = 15 } };
        m.W.Start(420f, delay);
        c.Top = m.From;
        Move mm = m; int at = m.From - m.To;   // how far below its place it is now
        m.T.Tick += delegate {
            float p = mm.W.P;
            // moved by steps, not to a fixed Top: a page scrolled while the cards rise keeps them where they belong
            if (!c.IsDisposed) { int now = (int)Math.Round((mm.From - mm.To) * (1f - Ease.Out(p))); c.Top += now - at; at = now; }
            if (p >= 1f || c.IsDisposed) { mm.T.Dispose(); moves.Remove(c); }
        };
        moves[c] = m; m.T.Start();
    }
    static void Find(Control c, List<Control> into) { foreach (Control x in c.Controls) { if (!x.Visible) continue; if (x is HomeRow) into.Add(x); else Find(x, into); } }

    // ---------- 1 / 2: "Saved" and "Copied" on the button that was pressed ----------
    static Control last;
    public static void Pressed(Control c) { Form f = c.FindForm(); if (f != null && !f.Modal) last = c; }
    public static void Saved(string text) { Done(last, text, false); }
    public static void Copied(string text) { Done(last, text, true); }
    // save: a light block with the word sweeps across the button; copy: the label rolls up and the word comes from below
    public static void Done(Control c, string text, bool copy) {
        if (!Can(c)) return;
        Form f = c.FindForm(); if (f == null) return;
        Bitmap face = Snap(c); if (face == null) return;
        var font = Th.H(10.5f);
        int w = Math.Max(c.Width, (int)Th.TextW(text, font) + 56), h = c.Height;
        Point at = f.PointToClient(c.PointToScreen(Point.Empty));
        at.X = Math.Max(0, Math.Min(f.ClientSize.Width - w, at.X - (w - c.Width) / 2));
        var cover = new FxCover(1600f, face);
        cover.Bounds = new Rectangle(at.X, at.Y, w, h);
        int fx0 = (w - c.Width) / 2; float sk = Math.Min(9f, h * 0.2f);
        cover.Draw = delegate(Graphics g, float ms) {
            Th.Hq(g);
            Color back = copy ? Th.N(28, 30, 26) : Th.Bg;
            g.Clear(back);
            float inP = Ease.Sweep(ms / (copy ? 240f : 320f)), outP = Ease.Sweep((ms - (copy ? 1300f : 1200f)) / (copy ? 240f : 400f));
            var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap };
            if (copy) {
                float y = h * (inP - outP);
                g.DrawImageUnscaled(face, fx0, outP > 0f ? (int)(h * (1f - outP)) : (int)(-h * inP));
                using (var b = new SolidBrush(Th.Accent)) g.DrawString(text, font, b, new RectangleF(0, outP > 0f ? -h * outP : h * (1f - inP), w, h), sf);
            } else {
                g.DrawImageUnscaled(face, fx0, 0);
                float x = -w - sk + (w + sk) * inP + (w + sk) * outP;
                var st = g.Save();
                using (var path = new GraphicsPath()) {
                    path.AddPolygon(new PointF[] { new PointF(x + sk, 0), new PointF(x + w + sk, 0), new PointF(x + w - sk, h), new PointF(x - sk, h) });
                    using (var b = new SolidBrush(Th.Text)) g.FillPath(b, path);
                    g.SetClip(path);
                }
                using (var b = new SolidBrush(Th.Bg)) g.DrawString(text, font, b, new RectangleF(x, 0, w, h), sf);
                g.Restore(st);
            }
            sf.Dispose();
        };
        cover.MouseDown += delegate { cover.Dispose(); };
        cover.Run(f);
    }

    // ---------- 12: the item about to be deleted (set by the list that was clicked) ----------
    static Control doomed; static Rectangle doomedAt;
    public static void Mark(Control c, Rectangle area) { doomed = c; doomedAt = area; }
    public static void DeleteMarked() { if (doomed != null) Delete(doomed, doomedAt); doomed = null; }

    // ---------- 13: error shake ----------
    public static void ShakePressed() { Shake(last); }
    static readonly HashSet<Control> shaking = new HashSet<Control>();
    public static void Shake(Control c) {
        if (!Can(c) || shaking.Contains(c)) return;
        shaking.Add(c);
        int x = c.Left; float k = c.DeviceDpi / 96f; Tween w = new Tween(); w.Start(420f);
        var tm = new FrameTimer { Interval = 15 };
        float[] at = { 0f, -10f, 9f, -6f, 4f, 0f };
        tm.Tick += delegate {
            float p = w.P, s = p * 5f; int i = Math.Min(4, (int)s); float u = s - i; u = u * u * (3f - 2f * u);
            if (!c.IsDisposed) c.Left = x + (int)Math.Round((at[i] + (at[i + 1] - at[i]) * u) * k);
            if (p >= 1f || c.IsDisposed) { if (!c.IsDisposed) c.Left = x; tm.Dispose(); shaking.Remove(c); }
        };
        tm.Start();
    }

    // ---------- 12: delete ----------
    // Call just before the item is removed: a picture of it slides left over a red band, then the band folds away.
    public static void Delete(Control item) { if (item != null) Delete(item, item.ClientRectangle); }
    public static void Delete(Control item, Rectangle area) {
        if (!Can(item) || area.Width < 8 || area.Height < 8) return;
        Form f = item.FindForm(); if (f == null) return;
        Bitmap shot = Snap(item); if (shot == null) return;
        area.Intersect(new Rectangle(0, 0, shot.Width, shot.Height));
        Bitmap face = shot.Clone(area, shot.PixelFormat); shot.Dispose();
        Rectangle r = new Rectangle(f.PointToClient(item.PointToScreen(area.Location)), area.Size);
        var cover = new FxCover(620f, face);
        cover.Bounds = r;
        float k = f.DeviceDpi / 96f;
        cover.Draw = delegate(Graphics g, float ms) {
            g.Clear(Color.FromArgb(201, 68, 56));
            float peek = Math.Min(90f * k, r.Width * 0.45f);
            float x = ms < 190f ? -peek * Ease.Sweep(ms / 190f) : (ms < 270f ? -peek : -peek - (r.Width - peek) * Ease.Sweep((ms - 270f) / 220f));
            using (var ft = Th.H(10.5f)) using (var b = new SolidBrush(Color.White))
                g.DrawString(L.T("Delete"), ft, b, new RectangleF(0, 0, r.Width - 16 * k, r.Height), new StringFormat { Alignment = StringAlignment.Far, LineAlignment = StringAlignment.Center });
            g.DrawImageUnscaled(face, (int)Math.Round(x), 0);
            if (ms > 480f) cover.Height = Math.Max(1, (int)(r.Height * (1f - Ease.Out((ms - 480f) / 140f))));
        };
        cover.Run(f);
    }

    internal static Region Left(Size s, float p) {
        float sk = Math.Min(60f, s.Width * 0.08f), x = (s.Width + sk) * p;
        using (var path = new GraphicsPath()) {
            path.AddPolygon(new PointF[] { new PointF(-1, 0), new PointF(x, 0), new PointF(x - sk, s.Height + 1), new PointF(-1, s.Height + 1) });
            return new Region(path);
        }
    }

    // what is still covered when the slanted edge is at p (0..1) from the left
    internal static Region Right(Size s, float p) {
        float sk = Math.Min(60f, s.Width * 0.08f), x = (s.Width + sk) * p;
        using (var path = new GraphicsPath()) {
            path.AddPolygon(new PointF[] { new PointF(x, 0), new PointF(s.Width + 1, 0), new PointF(s.Width + 1, s.Height + 1), new PointF(x - sk, s.Height + 1) });
            return new Region(path);
        }
    }

    [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr h, IntPtr dc, int flags);
    static Bitmap Snap(Control c) {
        try {
            var b = new Bitmap(Math.Max(1, c.Width), Math.Max(1, c.Height), PixelFormat.Format32bppPArgb);
            using (var g = Graphics.FromImage(b)) {
                IntPtr dc = g.GetHdc();
                bool ok = PrintWindow(c.Handle, dc, 2);   // PW_RENDERFULLCONTENT
                g.ReleaseHdc(dc);
                if (!ok) { b.Dispose(); return null; }
            }
            return b;
        } catch (Exception) { return null; }
    }
}

// Demo 3: a pick (shape, colour, ready-made crosshair): the tile pops and a lime square ring grows out of it and fades.
public class PickFx {
    readonly Control host; FrameTimer tm; Tween w;
    public PickFx(Control c) { host = c; }
    public void Play() {
        if (!HeroPanel.AnimationsOn || !host.IsHandleCreated || !host.Visible) return;
        if (tm == null) { tm = new FrameTimer(); tm.Interval = 15; tm.Tick += delegate { if (!w.Running) tm.Stop(); host.Invalidate(); }; host.Disposed += delegate { tm.Dispose(); }; }
        w.Start(500f); tm.Start();
    }
    public bool On { get { return tm != null && tm.Enabled; } }
    public RectangleF Popped(RectangleF r) {
        if (!On) return r;
        float s = 0.75f + 0.25f * Ease.Pop(w.Ms / 280f);
        return RectangleF.Inflate(r, r.Width * (s - 1f) / 2f, r.Height * (s - 1f) / 2f);
    }
    public void Ring(Graphics g, RectangleF r) {
        if (!On) return;
        float p = Ease.Bez(0f, 0f, 0.58f, 1f, Ease.Clamp(w.Ms / 500f)), gw = r.Width * 0.45f * p, gh = r.Height * 0.45f * p;
        using (var pen = new Pen(Color.FromArgb((int)(255 * (1f - p)), Th.Accent), 2f)) g.DrawRectangle(pen, r.X - gw, r.Y - gh, r.Width + 2 * gw, r.Height + 2 * gh);
    }
}

// A short-lived picture over the window: draws itself from the elapsed time, may cut away what it no longer covers, gone
// when its time is over.
public class FxCover : Control {
    public delegate Region Cutter(float ms);
    public Action<Graphics, float> Draw; public Cutter Cut;
    readonly float total; Tween w; FrameTimer tm; Bitmap own; float now;
    public FxCover(float ms, Bitmap owned) {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.Opaque, true);
        total = ms; own = owned;
    }
    public void Run(Control host) { host.Controls.Add(this); BringToFront(); Go(); }
    public void Go() {
        w.Start(total);
        tm = new FrameTimer { Interval = 15 };
        tm.Tick += delegate {
            now = w.Ms;
            if (now >= total) { Dispose(); return; }
            if (Cut != null) { Region r = Cut(now); if (r != null) { Region old = Region; Region = r; if (old != null) old.Dispose(); } }
            Invalidate();
        };
        tm.Start();
    }
    protected override void OnPaint(PaintEventArgs e) { if (Draw != null) Draw(e.Graphics, now); }
    protected override void Dispose(bool disposing) {
        if (disposing) { if (tm != null) tm.Dispose(); if (own != null) { own.Dispose(); own = null; } }
        base.Dispose(disposing);
    }
}
