// Live theme change (docs\THEME-API.md): the colours of Th change, the window already on screen follows, no restart.
// Owner-drawn controls read Th when they paint; what a control was GIVEN at build time (BackColor, ForeColor) is moved
// from the old token to the same token of the new look here. Pages not built yet read the new colours when they are.
// Overlays, crosshair and the quick menu are other windows: never touched.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using System.Windows.Forms;

// a control that works its own colours out of Th (a fill that follows its hover or its state)
public interface IThemed { void ThemeChanged(); }
// a box that paints the Panels gradient itself: its children ask it for their piece (null = plain colour)
public interface IFillHost { Brush Fill(RectangleF whole); }

public sealed class AreaFill {
    public Color[] C; public float Angle;
    public Color Average {
        get { int r = 0, g = 0, b = 0; foreach (Color c in C) { r += c.R; g += c.G; b += c.B; } return Color.FromArgb(r / C.Length, g / C.Length, b / C.Length); }
    }
    public Brush Make(RectangleF r) { return Make(r, 0, 0, 0, 255); }
    public Brush Make(RectangleF r, int dr, int dg, int db, int alpha) {
        Func<Color, Color> f = delegate(Color c) { return Color.FromArgb(alpha, Math.Max(0, Math.Min(255, c.R + dr)), Math.Max(0, Math.Min(255, c.G + dg)), Math.Max(0, Math.Min(255, c.B + db))); };
        if (C.Length == 1) return new SolidBrush(f(C[0]));
        return Th.GradientBrush(r, f(C[0]), C.Length > 2 ? f(C[1]) : Th.Mix(f(C[0]), f(C[1]), 0.5f), f(C[C.Length - 1]), Angle);
    }
}

// The colour areas of a theme beyond the accent (docs\THEME-API.md): page background, side bar, panels, titles.
// Spec: "accent=@90;bg=#a,#b@45;side=#a@0;panel=#a,#b,#c@135;title=#a,#b@0". Gradients show in the main window only.
public static class Areas {
    public static AreaFill Bg, Side, Panel, Title;     // Bg / Side / Panel: set only for a gradient; Title: 1..3 colours
    public static bool SideOwn;                        // the side bar has its own colour(s): it picks its own ink
    public static Color SideInk, SideSoft;
    public static float AccentAngle = 35f;
    public const float SideWidth = 200f;               // the open rail: the gradient does not move while it opens
    public static Form Root;                           // the main window (Hook)

    public static void Reset() { Bg = Side = Panel = Title = null; SideOwn = false; AccentAngle = 35f; }

    // After Th.ApplyTheme / Th.SetColors, before Th.SetAccent. The colours come already checked for readability.
    public static void Apply(string spec) {
        Reset();
        if (string.IsNullOrEmpty(spec)) return;
        foreach (string part in spec.Split(';')) {
            int eq = part.IndexOf('='); if (eq < 1) continue;
            string name = part.Substring(0, eq), rest = part.Substring(eq + 1);
            float angle = -1f; int at = rest.IndexOf('@');
            if (at >= 0) { int a; if (int.TryParse(rest.Substring(at + 1), out a)) angle = a; rest = rest.Substring(0, at); }
            if (name == "accent") { if (angle >= 0f) AccentAngle = angle; continue; }
            var cols = new List<Color>();
            foreach (string h in rest.Split(',')) { Color c; if (ColorPick.TryHex(h, out c)) cols.Add(c); }
            if (cols.Count == 0) continue;
            var f = new AreaFill { C = cols.ToArray(), Angle = angle < 0f ? 45f : angle };
            if (name == "bg" && cols.Count > 1) {
                Th.SetColors(f.Average, Th.Text);
                // secondary text must read on every part of the gradient, not only on its middle
                Color m = Th.Muted;
                for (int i = 1; i <= 10 && Th.WorstContrast(m, f.C) < 4.5; i++) m = Th.Mix(Th.Muted, Th.Mix(Th.Text, Th.Bg, 0.012f), i / 10f);
                Th.Muted = m; Bg = f;
            } else if (name == "side") {
                SideOwn = true; Th.Side = f.Average;
                if (cols.Count > 1) Side = f;
                SideInk = Th.InkOver(f.C, Th.Text);
                SideSoft = SideInk;
                for (int i = 6; i >= 1; i--) { Color m = Th.Mix(SideInk, Th.Side, i * 0.05f); if (Th.WorstContrast(m, f.C) >= 4.5) { SideSoft = m; break; } }
            } else if (name == "panel") {
                Th.Card2 = f.Average;
                if (cols.Count > 1) Panel = f;
            } else if (name == "title") Title = f;
        }
    }

    // The gradient behind control c where it would otherwise be filled with 'solid'; null = fill it with 'solid'.
    public static Brush Behind(Control c, Color solid) {
        if (c == null || solid.A != 255) return null;
        int v = solid.ToArgb(), x = 0, y = 0, boxX = 0, boxY = 0;
        bool side = false, inBox = true; Control p = c, box = null;
        while (true) {
            if (p.Name == "SideBar" || p.Name == "SideSpacer") side = true;
            if (p != c) {
                var host = p as IFillHost;
                if (host != null && p.BackColor.ToArgb() == v) return host.Fill(new RectangleF(-x, -y, p.Width, p.Height));
            }
            if (inBox) { if (p.BackColor.ToArgb() == v) { box = p; boxX = x; boxY = y; } else if (box != null) inBox = false; }
            if (p.Parent == null) break;
            x += p.Left; y += p.Top; p = p.Parent;
        }
        if ((Bg == null && Side == null && Panel == null) || p != Root) return null;
        if (side) return Side != null && v == Th.Side.ToArgb() ? Side.Make(new RectangleF(-x, -y, SideWidth, p.Height)) : null;
        if (Panel != null && v == Th.Card2.ToArgb()) return box != null ? Panel.Make(new RectangleF(-boxX, -boxY, box.Width, box.Height)) : null;
        if (Bg != null && (v == Th.Bg.ToArgb() || v == Th.Card.ToArgb())) return Bg.Make(new RectangleF(-x, -y, p.ClientSize.Width, p.ClientSize.Height));
        return null;
    }
    public static bool InSide(Control c) { for (; c != null; c = c.Parent) if (c.Name == "SideBar") return true; return false; }

    // The gradient stays put on the window, so a scrolled view is drawn again (moved pixels would carry the old piece).
    public static void Scrolled(Control c) { if (Bg != null || Side != null) c.Invalidate(true); }

    // Plain WinForms panels paint one colour: the main window's are given the gradient on top, now and as they are added.
    static readonly ConditionalWeakTable<Control, object> hooked = new ConditionalWeakTable<Control, object>();
    public static void Hook(Control root) {
        var f = root as Form;
        if (f != null && Root != f) { Root = f; f.Resize += delegate { if (Bg != null || Side != null) f.Invalidate(true); }; }
        Walk(root);
    }
    static void Walk(Control c) {
        object o;
        if (c == null || hooked.TryGetValue(c, out o)) return;
        hooked.Add(c, c);
        var view = c as ScrollableControl; if (view != null) view.Scroll += delegate { Scrolled(view); };
        c.ControlAdded += delegate(object s, ControlEventArgs e) { Walk(e.Control); };
        if (c.GetType() == typeof(Panel)) c.Paint += delegate(object s, PaintEventArgs e) {
            var p = (Control)s;
            using (Brush b = Behind(p, p.BackColor)) if (b != null) e.Graphics.FillRectangle(b, e.ClipRectangle);
        };
        foreach (Control k in c.Controls) Walk(k);
    }
}

public static class ThemeLive {
    const int Bg = 0, Side = 1, Card = 2, Card2 = 3, Line = 4, Text = 5, Muted = 6, Accent = 7, AccText = 8, Ink = 9, Off = 10, Bad = 11;
    public static Color[] Capture() {
        return new Color[] { Th.Bg, Th.Side, Th.Card, Th.Card2, Th.Line, Th.Text, Th.Muted, Th.Accent, Th.AccText, Th.Ink, Th.OffTrackC, Th.Bad };
    }
    // the token a control was last matched to: two tokens may share one colour in a look and differ in the next
    class Tag { public int Back = -1, Fore = -1; }
    static readonly ConditionalWeakTable<Control, Tag> tags = new ConditionalWeakTable<Control, Tag>();
    static readonly int[] BackOrder = { Bg, Card, Card2, Line, Side, Text, Muted, Accent, Off, Ink, Bad, AccText };
    static readonly int[] SideOrder = { Side, Bg, Card2, Line, Text, Muted, Accent, Off, Ink, Bad, AccText, Card };
    static readonly int[] ForeOrder = { Text, Muted, Accent, AccText, Bad, Line, Ink, Bg, Card2, Card, Side, Off };

    class Item { public Control C; public Color Back, Fore; public bool Side; }
    static void Collect(Control c, bool inSide, Control side, List<Item> into, Dictionary<Control, bool> seen) {
        if (c == null || c.IsDisposed || seen.ContainsKey(c)) return;
        seen[c] = true;
        inSide |= c == side || c.Name == "SideSpacer";
        into.Add(new Item { C = c, Back = c.BackColor, Fore = c.ForeColor, Side = inSide });
        foreach (Control k in c.Controls) Collect(k, inSide, side, into, seen);
    }
    // roots: the window, plus menus and panels that are not inside it. side: the sidebar (its background is Th.Side).
    // before: ThemeLive.Capture() taken before Th changed.
    public static int Recolor(Control[] roots, Control side, Color[] before) {
        Color[] now = Capture();
        var items = new List<Item>(); var seen = new Dictionary<Control, bool>();
        foreach (Control r in roots) Collect(r, false, side, items, seen);   // read everything first: children inherit
        var was = new Dictionary<Control, Color>();
        foreach (Item it in items) was[it.C] = it.Back;
        int n = 0;
        foreach (Item it in items) {   // parents come before their children
            Tag t = tags.GetValue(it.C, delegate { return new Tag(); });
            try {
                var own = it.C as IThemed;
                if (own != null) own.ThemeChanged();
                // a colour never given to the control follows its parent by itself: it must stay that way
                else if (it.C == side || it.C.Name == "SideSpacer") { it.C.BackColor = now[Side]; t.Back = Side; }
                else if (Given(it.C, "BackColor")) {
                    Color pw, b;
                    if (it.C.Parent != null && was.TryGetValue(it.C.Parent, out pw) && pw.ToArgb() == it.Back.ToArgb()) b = it.C.Parent.BackColor;
                    else b = Map(it.Back, before, now, ref t.Back, it.Side ? SideOrder : BackOrder);
                    if (b.ToArgb() != it.Back.ToArgb()) { it.C.BackColor = b; n++; }
                }
                if (Given(it.C, "ForeColor")) {
                    Color f = Map(it.Fore, before, now, ref t.Fore, ForeOrder);
                    if (f.ToArgb() != it.Fore.ToArgb()) { it.C.ForeColor = f; n++; }
                }
            } catch (Exception) { }   // a control that refuses a colour keeps its own
        }
        return n;
    }
    static bool Given(Control c, string property) {
        var p = System.ComponentModel.TypeDescriptor.GetProperties(typeof(Control))[property];
        return p == null || p.ShouldSerializeValue(c);
    }
    static Color Map(Color c, Color[] old, Color[] now, ref int tag, int[] order) {
        if (c.A != 255 || c.IsSystemColor) return c;
        int v = c.ToArgb();
        if (tag >= 0 && old[tag].ToArgb() == v) return now[tag];
        foreach (int i in order) if (old[i].ToArgb() == v) { tag = i; return now[i]; }
        tag = -1;
        Color m;
        if (Between(c, old[Bg], old[Text], now[Bg], now[Text], out m)) return m;     // a shade mixed from the two
        if (Between(c, old[Bg], old[Accent], now[Bg], now[Accent], out m)) return m; // an accent wash
        return c;   // not a theme colour (a swatch, a warning orange): kept
    }
    static bool Between(Color c, Color a, Color b, Color a2, Color b2, out Color r) {
        r = c;
        float dr = b.R - a.R, dg = b.G - a.G, db = b.B - a.B, len = dr * dr + dg * dg + db * db;
        if (len < 100f) return false;
        float t = ((c.R - a.R) * dr + (c.G - a.G) * dg + (c.B - a.B) * db) / len;
        if (t <= 0.01f || t >= 0.99f) return false;
        if (Math.Abs(a.R + dr * t - c.R) > 2f || Math.Abs(a.G + dg * t - c.G) > 2f || Math.Abs(a.B + db * t - c.B) > 2f) return false;
        r = Th.Mix(a2, b2, t);
        return true;
    }
}

// The cross-fade: a click-through picture of the old look over the window, the new look is applied underneath, the
// picture fades out on the shared frame clock (src\ui\Anim.cs). Nothing in Performance mode, hidden or in test runs.
public static class ThemeFade {
    public const float Ms = 320f;
    public static bool Force;   // tests: run the fade in a test window
    static Veil veil;
    public static bool Running { get { return veil != null && !veil.IsDisposed; } }

    static bool Can(Form f) {
        return (Intro.Enabled || Force) && HeroPanel.AnimationsOn && f != null && !f.IsDisposed && f.IsHandleCreated && f.Visible
            && f.WindowState != FormWindowState.Minimized && (Force || f.Left > -9000);
    }

    [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr h, IntPtr dc, int flags);
    [DllImport("dwmapi.dll")] static extern int DwmFlush();
    static Bitmap Snap(Control c) {
        Bitmap b = null;
        try {
            b = new Bitmap(Math.Max(1, c.Width), Math.Max(1, c.Height), PixelFormat.Format32bppPArgb);
            using (var g = Graphics.FromImage(b)) {
                IntPtr dc = g.GetHdc();
                bool ok = PrintWindow(c.Handle, dc, 2);   // PW_RENDERFULLCONTENT
                g.ReleaseHdc(dc);
                if (!ok) { b.Dispose(); return null; }
            }
            return b;
        } catch (Exception) { if (b != null) b.Dispose(); return null; }
    }

    // apply() runs exactly once, fade or not.
    public static void Run(Form f, bool animate, Action apply) {
        Veil v = null;
        try {
            if (animate && Can(f)) {
                Bitmap face = Snap(f);
                if (face != null) {
                    if (Running) veil.DrawOver(face);   // a second pick during a fade: starts from what is on screen
                    v = new Veil(face);
                    v.Bounds = f.Bounds;
                    v.Show(f); v.Update();
                    try { DwmFlush(); } catch (Exception) { }
                }
            }
        } catch (Exception) { if (v != null) v.Dispose(); v = null; }
        if (veil != null) { veil.Dispose(); veil = null; }
        veil = v;
        try { apply(); }
        finally {
            if (f != null && !f.IsDisposed) { f.Invalidate(true); if (v != null) f.Update(); }
            if (v != null) v.Play();
        }
    }

    class Veil : Form {
        readonly Bitmap face; FrameTimer tm; Tween w; System.Windows.Forms.Timer guard;
        public Veil(Bitmap picture) {
            face = picture;
            FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual;
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.Opaque, true);
            Opacity = 0.999;   // layered from the start
        }
        protected override bool ShowWithoutActivation { get { return true; } }
        protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); TestShade.Cloak(Handle); CaptureGuard.Guard(this); }
        // TRANSPARENT (click through) | NOACTIVATE | TOOLWINDOW
        protected override CreateParams CreateParams { get { var p = base.CreateParams; p.ExStyle |= 0x20 | 0x08000000 | 0x80; return p; } }
        protected override void OnPaint(PaintEventArgs e) { e.Graphics.DrawImageUnscaled(face, 0, 0); }
        public void DrawOver(Bitmap on) {
            using (var g = Graphics.FromImage(on)) using (var ia = new ImageAttributes()) {
                var m = new ColorMatrix(); m.Matrix33 = Ease.Clamp((float)Opacity); ia.SetColorMatrix(m);
                g.DrawImage(face, new Rectangle(0, 0, face.Width, face.Height), 0, 0, face.Width, face.Height, GraphicsUnit.Pixel, ia);
            }
        }
        public void Play() {
            if (IsDisposed) return;
            w.Start(Ms);
            tm = new FrameTimer { Interval = 15 };
            tm.Tick += delegate {
                float p = w.P;
                if (p >= 1f) { Dispose(); return; }
                Opacity = 0.999 * (1.0 - Ease.Bez(0.4f, 0f, 0.2f, 1f, p));
            };
            tm.Start();
            guard = new System.Windows.Forms.Timer { Interval = 2000 };   // never left on screen
            guard.Tick += delegate { Dispose(); };
            guard.Start();
        }
        protected override void Dispose(bool disposing) {
            if (disposing) { if (tm != null) tm.Dispose(); if (guard != null) guard.Dispose(); face.Dispose(); }
            base.Dispose(disposing);
        }
    }
}
