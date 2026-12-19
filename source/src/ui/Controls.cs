using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public static class Th {
    // The look (docs\looks\mix.html): warm near-black (dark) or paper (light), thin rules instead of cards, one lime accent
    // used as a fill (dark text on it) for Activate, the live state and the selection. ApplyTheme sets every token (before
    // the window is built, and again on a live change: src\ui\ThemeLive.cs then moves the built controls over).
    public static bool Light;
    public static Color Bg = Color.FromArgb(16, 17, 16);
    public static Color Side = Color.FromArgb(16, 17, 16);
    public static Color Card = Color.FromArgb(16, 17, 16);
    public static Color Card2 = Color.FromArgb(25, 27, 24);
    public static Color Line = Color.FromArgb(38, 40, 36);
    public static Color Text = Color.FromArgb(236, 238, 231);
    // secondary text (tests\ModuleStateTests.ps1 checks its contrast)
    public static Color Muted = Color.FromArgb(170, 174, 164);
    public static Color Accent = Color.FromArgb(184, 221, 60);
    public static Color Ink = Color.FromArgb(20, 22, 12);        // text on the lime fill
    public static Color OffTrackC = Color.FromArgb(51, 54, 47);
    public static Color AccText = Color.FromArgb(198, 232, 98);  // lime as text (dark theme only; light uses a deep olive)
    // live / applied status: the accent (a dot or tag is a fill, so it stays lime in both themes)
    public static Color Ok { get { return Accent; } }
    public static Color Bad = Color.FromArgb(232, 92, 80);
    // The two other main colours the user picks (Settings > Appearance). Text too close to the background is replaced by
    // the near-black or near-white that reads best, so a window can never become unreadable.
    public static Color ReadableText(Color bg, Color text) {
        Color t = Color.FromArgb(255, text);
        if (Contrast(bg, t) >= 4.5) return t;
        Color d = Color.FromArgb(16, 17, 16), w = Color.FromArgb(246, 246, 241);
        Color best = Contrast(bg, d) >= Contrast(bg, w) ? d : w;
        if (Contrast(bg, best) >= 4.5) return best;
        return Contrast(bg, Color.Black) >= Contrast(bg, Color.White) ? Color.Black : Color.White;
    }
    // Notices, the on-screen cards and the photo bar are dark plates in both themes; with colours of the user's own they
    // take those instead.
    public static bool Custom;
    public static Color PlateBg { get { return Custom ? Bg : Color.FromArgb(16, 17, 16); } }
    public static Color PlateInk { get { return Custom ? Text : Color.FromArgb(236, 238, 231); } }
    // After ApplyTheme, before SetAccent: every surface, line and muted tone is mixed from these two.
    public static void SetColors(Color bg, Color text) {
        Custom = true;
        bg = Color.FromArgb(255, bg);
        Light = Contrast(bg, Color.Black) >= Contrast(bg, Color.White);
        Bg = bg; Card = bg; Text = ReadableText(bg, text);
        Side = Light ? Mix(bg, Text, 0.035f) : bg;
        Card2 = Mix(bg, Text, 0.06f); Line = Mix(bg, Text, 0.13f); OffTrackC = Mix(bg, Text, 0.19f);
        Muted = Mix(Text, bg, 0.012f);   // never exactly Text: a live theme change tells the two apart (ThemeLive)
        for (int i = 7; i >= 1; i--) { Color m = Mix(Text, bg, i * 0.05f); if (Contrast(bg, m) >= 4.5) { Muted = m; break; } }
        Bad = Light ? Color.FromArgb(190, 50, 40) : Color.FromArgb(232, 92, 80);
        TToggle.OffTrack = OffTrackC; TToggle.OffRim = Line;
    }
    // A neutral grey designed on the default dark window, e.g. N(150, 150, 162). On that window: exactly it. On a light
    // or custom background: the same step between the background and the text, so it never stays a dark-theme grey.
    public static Color N(int r, int g, int b) {
        if (!Light && !Custom) return Color.FromArgb(r, g, b);
        return Mix(Bg, Text, Step(r, g, b));
    }
    // the same on the dark plates (notices, quick menu), which stay dark in the light theme
    public static Color NPlate(int r, int g, int b) { return Custom ? Mix(PlateBg, PlateInk, Step(r, g, b)) : Color.FromArgb(r, g, b); }
    static float Step(int r, int g, int b) { return Math.Max(0f, Math.Min(1f, ((r + g + b) / 3f - 16.3f) / (235f - 16.3f))); }
    public static void ApplyTheme(bool light) {
        Light = light; Custom = false;
        Accent = Color.FromArgb(184, 221, 60);
        if (light) {
            Bg = Color.FromArgb(246, 246, 241); Side = Color.FromArgb(238, 238, 231); Card = Bg; Card2 = Color.FromArgb(232, 233, 224);
            Line = Color.FromArgb(220, 221, 211); Text = Color.FromArgb(25, 26, 22); Muted = Color.FromArgb(70, 73, 63);
            OffTrackC = Color.FromArgb(207, 209, 198); AccText = Color.FromArgb(79, 106, 0); Bad = Color.FromArgb(190, 50, 40);
            if (Accent == Color.FromArgb(184, 221, 60)) Accent = Color.FromArgb(180, 218, 46);
        } else {
            Bg = Color.FromArgb(16, 17, 16); Side = Bg; Card = Bg; Card2 = Color.FromArgb(25, 27, 24);
            Line = Color.FromArgb(38, 40, 36); Text = Color.FromArgb(236, 238, 231); Muted = Color.FromArgb(170, 174, 164);
            OffTrackC = Color.FromArgb(51, 54, 47); AccText = Color.FromArgb(198, 232, 98); Bad = Color.FromArgb(232, 92, 80);
        }
        TToggle.OffTrack = OffTrackC; TToggle.OffRim = Line;
        Areas.Reset();
        headFont = null; bodyFont = null; semiFont = null;
    }
    // "Liquid glass" effects (src\ui\Glass.cs). Off = the flat drawing. Setting: settings.glass.
    // Efficiency mode (settings.lowFx): no glass, no glow halos, no hover/press/slide animations (jump to the end state),
    // static colour instead of rainbow, slower overlay clock.
    // Liquid glass is retired from the product (plain flat look). Glass.cs stays in the repo; GlassOn is always false.
    public static bool GlassPref = false, LowFx = false;
    public static bool GlassOn { get { return false; } set { } }
    // Glow halos are off in the plain look (Glow() draws nothing unless this is turned back on).
    public static bool GlowOn = false;
    public static int FrameMs { get { return LowFx ? 33 : 15; } }

    // Main window asleep (hidden in the tray or minimised): UI timers pause, CPU ~0 when idle.
    static Form mainForm; static bool asleep;
    public static event EventHandler Woke;
    public static bool Asleep { get { return asleep; } }
    public static void WatchMain(Form f) {
        if (f == null || mainForm == f) return;
        mainForm = f;
        // every menu of the app (tray menu, drop-downs) draws in the app's own colours instead of the stock light menu
        try { ToolStripManager.Renderer = new DarkMenuRenderer(); } catch { }
        f.VisibleChanged += delegate { UpdSleep(); };
        f.Resize += delegate { UpdSleep(); };
        UpdSleep();
    }
    static void UpdSleep() {
        bool a = mainForm == null || !mainForm.Visible || mainForm.WindowState == FormWindowState.Minimized;
        if (a == asleep) return;
        asleep = a;
        if (!a && Woke != null) Woke(null, EventArgs.Empty);
    }
    // True when nothing of 'c' can be seen (hidden page, minimised / hidden window): its timer may stop.
    public static bool Idle(Control c) {
        if (c == null || c.IsDisposed || !c.Visible) return true;
        Form f = c.FindForm();
        return f == null || !f.Visible || f.WindowState == FormWindowState.Minimized;
    }

    // Couleur lisible posee SUR l accent (noir sur accent clair, blanc sur accent fonce).
    public static Color OnAccent {
        get { return Contrast(Accent, Ink) >= Contrast(Accent, Color.White) ? Ink : Color.White; }
    }
    // WCAG contrast of two opaque colours (1 .. 21).
    static double Lum(Color c) {
        Func<int, double> f = delegate(int v) { double x = v / 255.0; return x <= 0.03928 ? x / 12.92 : Math.Pow((x + 0.055) / 1.055, 2.4); };
        return 0.2126 * f(c.R) + 0.7152 * f(c.G) + 0.0722 * f(c.B);
    }
    public static double Contrast(Color a, Color b) { double x = Lum(a), y = Lum(b); return (Math.Max(x, y) + 0.05) / (Math.Min(x, y) + 0.05); }
    // The accent is a fill with dark text on it, and the live mark on the dark window: a colour too dark for that is
    // lightened (same hue) until the text reads.
    public static Color ReadableAccent(Color c) {
        Color r = Color.FromArgb(255, c);
        for (int i = 1; i <= 20 && Contrast(r, Ink) < 4.5; i++) r = Mix(Color.FromArgb(255, c), Color.White, i * 0.05f);
        return r;
    }
    public static void SetAccent(Color c) {
        Accent = ReadableAccent(c);
        Color t = Light ? Accent : Mix(Accent, Color.White, 0.15f);
        for (int i = 1; i <= 20 && Light && Contrast(t, Bg) < 4.5; i++) t = Mix(Accent, Color.Black, i * 0.05f);
        AccText = t;
    }
    // Two accent tones: Accent is for fills; outlines, arrows and accent text use this one, which is the darker AccText
    // on a light background (the bright accent barely shows on paper).
    public static Color AccLine { get { return Light ? AccText : Accent; } }
    // Gradient accent (the 3-stop palettes): Accent is the first stop, these two follow. Empty = solid, drawn as before.
    public static Color Accent2 = Color.Empty, Accent3 = Color.Empty;
    public static bool Gradient { get { return !Accent2.IsEmpty; } }
    // A stop too dark for the text on the accent is lightened (same hue), as the solid accent is.
    static Color Stop(Color c) {
        Color r = Color.FromArgb(255, c);
        for (int i = 1; i <= 20 && Contrast(r, Ink) < 3.0; i++) r = Mix(Color.FromArgb(255, c), Color.White, i * 0.05f);
        return r;
    }
    public static void SetStops(Color second, Color third) {
        Accent2 = second.IsEmpty ? Color.Empty : Stop(second);
        Accent3 = second.IsEmpty ? Color.Empty : (third.IsEmpty ? Accent2 : Stop(third));
    }
    // The one brush every big accent surface paints with: solid, or the gradient across r (diagonal).
    public static Brush AccentBrush(RectangleF r) { return AccentBrush(r, 0f, 0f, 255); }
    public static Brush AccentBrush(RectangleF r, float lighten, float darken, int alpha) {
        Func<Color, Color> f = delegate(Color c) { if (lighten > 0f) c = Mix(c, Color.White, lighten); if (darken > 0f) c = Mix(c, Color.Black, darken); return Color.FromArgb(alpha, c); };
        if (!Gradient) return new SolidBrush(f(Accent));
        return GradientBrush(r, f(Accent), f(Accent2), f(Accent3), Areas.AccentAngle);
    }
    // ---- the other colour areas (Areas, src\ui\ThemeLive.cs) ----
    // Clear a control to what is behind it: one colour, or its piece of the area's gradient.
    public static void Back(Graphics g, Control c) { Surface(g, c, BgOf(c)); }
    public static void Surface(Graphics g, Control c, Color solid) {
        using (Brush b = Areas.Behind(c, solid)) {
            if (b == null) g.Clear(solid);
            else g.FillRectangle(b, -1, -1, c.Width + 2, c.Height + 2);
        }
    }
    public static Brush BackBrush(Control c, Color solid) { return Areas.Behind(c, solid) ?? new SolidBrush(solid); }
    // A panel fill over r. 'solid' is Card2 or a shade of it (hover, press): the gradient takes the same shade.
    public static Brush PanelBrush(RectangleF r, Color solid) {
        if (Areas.Panel == null) return new SolidBrush(solid);
        return Areas.Panel.Make(r, solid.R - Card2.R, solid.G - Card2.G, solid.B - Card2.B, solid.A);
    }
    // Page and section titles, the Home preset name.
    public static Brush TitleBrush(RectangleF r, int alpha) {
        if (Areas.Title == null) return new SolidBrush(Color.FromArgb(alpha, Text));
        return Areas.Title.Make(r, 0, 0, 0, alpha);
    }
    public static Color SideText { get { return Areas.SideOwn ? Areas.SideInk : Text; } }
    public static Color SideMuted { get { return Areas.SideOwn ? Areas.SideSoft : Muted; } }
    public static double WorstContrast(Color ink, Color[] on) { double w = 21.0; foreach (Color c in on) w = Math.Min(w, Contrast(ink, c)); return w; }
    // The wanted ink if it reads on every colour; else near-black or near-white, whichever reads best on the worst one.
    public static Color InkOver(Color[] on, Color wanted) {
        Color w = Color.FromArgb(255, wanted);
        if (WorstContrast(w, on) >= 4.5) return w;
        Color d = Color.FromArgb(16, 17, 16), l = Color.FromArgb(246, 246, 241);
        return WorstContrast(d, on) >= WorstContrast(l, on) ? d : l;
    }
    // Colours the ink cannot be read on are pulled away from it (darker under light ink, lighter under dark ink).
    public static Color[] Tone(Color[] stops, Color ink, double min) {
        Color away = Contrast(ink, Color.Black) >= Contrast(ink, Color.White) ? Color.Black : Color.White;
        var r = new Color[stops.Length];
        for (int k = 0; k < stops.Length; k++) {
            Color from = Color.FromArgb(255, stops[k]), c = from;
            for (int i = 1; i <= 20 && Contrast(ink, c) < min; i++) c = Mix(from, away, i * 0.05f);
            r[k] = c;
        }
        return r;
    }
    public static Brush GradientBrush(RectangleF r, Color a, Color b, Color c) { return GradientBrush(r, a, b, c, 35f); }
    public static Brush GradientBrush(RectangleF r, Color a, Color b, Color c, float angle) {
        r.Inflate(1f, 1f); if (r.Width < 3f) r.Width = 3f; if (r.Height < 3f) r.Height = 3f;
        var g = new LinearGradientBrush(r, a, c, angle, false);
        var blend = new ColorBlend(3); blend.Colors = new Color[] { a, b, c }; blend.Positions = new float[] { 0f, 0.5f, 1f };
        g.InterpolationColors = blend; g.WrapMode = WrapMode.TileFlipXY;
        return g;
    }
    static string headFont;
    // Heading font: Inter SemiBold (real weight, Apple-like), then SF Pro / Segoe UI Variable / Segoe UI Semibold.
    public static Font H(float s) {
        if (headFont == null) {
            // headings: Bahnschrift SemiBold (ships with Windows 10 1709+), else Segoe UI Semibold
            headFont = Pick("Bahnschrift SemiBold", "Segoe UI Variable Display Semib", "Segoe UI Semibold");
        }
        return Mk(headFont, Up(s), FontStyle.Regular);
    }
    // Legibility at 1080p / 100 % DPI: no text of the app is drawn under MinPt (8 to 9 pt Medium on a dark background
    // reads as blur). A floor, not a boost: larger sizes keep their layout. Under 8 pt is asked on purpose (a caption in a
    // fixed 66 px tile, CrossStudio SK.Tiny) and is kept.
    public const float MinPt = 9.5f;
    public static float Up(float s) { return (s < MinPt && s >= 8f) ? MinPt : s; }
    // Halo doux autour d un trace : plusieurs traits de plus en plus larges et transparents.
    public static void Glow(Graphics g, GraphicsPath path, Color c, int size, float strength) {
        if (!GlowOn || strength <= 0.01f || LowFx) return;
        for (int i = size; i >= 1; i--) {
            float k = 1f - (i - 1) / (float)size;
            int a = (int)(255 * strength * k * k * 0.30f);
            if (a < 1) continue;
            using (var pen = new Pen(Color.FromArgb(Math.Min(255, a), c), i * 2f)) { pen.LineJoin = LineJoin.Round; g.DrawPath(pen, path); }
        }
    }

    // body: Segoe UI Variable Text (Windows 11), else Segoe UI. Bold asks for the real Semibold face.
    public static Font F(float s, FontStyle st) {
        if ((st & FontStyle.Bold) != 0) return Mk(SemiFam(), Up(s), st & ~FontStyle.Bold);
        return Mk(BodyFam(), Up(s), st);
    }
    static string semiFont;
    static string SemiFam() { if (semiFont == null) semiFont = Pick("Segoe UI Variable Text Semibold", "Segoe UI Semibold"); return semiFont; }
    // Inter Medium (overlays, emphasised body text), else the body font.
    public static Font Mid(float s) { return Priv("Inter Medium") != null ? Mk("Inter Medium", Up(s), FontStyle.Regular) : F(s, FontStyle.Regular); }
    static string bodyFont;
    static string BodyFam() { if (bodyFont == null) bodyFont = Pick("Segoe UI Variable Text", "Segoe UI"); return bodyFont; }
    // pfcBold holds the Bold file alone: GDI+ draws EVERY style of a private family with the first file added to it, so
    // Regular + Bold in one collection gave either all-bold text (Bold first) or a fake, smeared bold (Regular first).
    static System.Drawing.Text.PrivateFontCollection pfc, pfcBold;
    // Loads the fonts bundled with the app (assets\fonts\*.ttf) so it looks the same on every PC.
    public static void LoadFonts(string dir) {
        try {
            if (pfc == null) pfc = new System.Drawing.Text.PrivateFontCollection();
            if (pfcBold == null) pfcBold = new System.Drawing.Text.PrivateFontCollection();
            string[] files = System.IO.Directory.Exists(dir) ? System.IO.Directory.GetFiles(dir, "*.ttf") : new string[0];
            foreach (string f in files) {
                if (f.EndsWith("-Bold.ttf", StringComparison.OrdinalIgnoreCase)) pfcBold.AddFontFile(f); else pfc.AddFontFile(f);
                // labels draw with GDI (TextRenderer), which cannot see a PrivateFontCollection: the same files are
                // registered for this process only, so every PC gets Inter, not a fallback font
                try { AddFontResourceEx(f, 0x10, IntPtr.Zero); } catch { }
            }
            headFont = null; bodyFont = null; semiFont = null;
        } catch { }
    }
    [DllImport("gdi32.dll", CharSet = CharSet.Unicode)] static extern int AddFontResourceEx(string name, uint fl, IntPtr res);
    // The bundled files carry the family name "Inter FC" (assets\fonts, name table only: see Inter-LICENSE.txt). With the
    // plain name "Inter", GDI (TextRenderer, every native control) silently used an Inter installed on the PC instead,
    // often the unhinted variable font of Google Fonts, which draws blurry at 100 % DPI. The app keeps asking for the
    // logical names "Inter", "Inter Medium", "Inter SemiBold" (settings, overlays); Bundled() gives the real family name.
    // The files are named InterFC-*.ttf on purpose: Windows caches a font's names by file path, so a renamed family in a
    // file at the old path (Inter-*.ttf) was still registered under the old name and GDI drew Arial.
    public static string Bundled(string logical) {
        if (logical == "Inter" || logical == "Inter Medium" || logical == "Inter SemiBold") return "Inter FC" + logical.Substring(5);
        return logical;
    }
    static bool IsInter(string n) { return n == "Inter" || n == "Inter Medium" || n == "Inter SemiBold"; }
    static FontFamily Priv(string n) { n = Bundled(n); if (pfc != null) foreach (FontFamily ff in pfc.Families) if (ff.Name == n) return ff; return null; }
    public static Font Mk(string name, float s, FontStyle st) { return Mk(name, s, st, GraphicsUnit.Point); }
    // Same in any unit (overlays size their text in pixels). An installed Inter is never used (see Bundled): without the
    // bundled files, Inter falls back to Segoe UI of the same weight.
    public static Font Mk(string name, float s, FontStyle st, GraphicsUnit u) {
        FontFamily pf = Priv(name);
        if (pf != null && (st & FontStyle.Bold) != 0 && Bundled(name) == "Inter FC" && pfcBold != null)
            foreach (FontFamily bf in pfcBold.Families) if (bf.Name == "Inter FC") return new Font(bf, s, st, u);   // the real Inter Bold
        if (pf != null) return new Font(pf, s, st, u);
        if (IsInter(name)) return new Font(name == "Inter SemiBold" ? "Segoe UI Semibold" : "Segoe UI", s, st, u);
        return new Font(name, s, st, u);
    }
    static string Pick(params string[] names) {
        foreach (string n in names) if (Priv(n) != null) return n;
        foreach (string n in names) if (!IsInter(n)) foreach (FontFamily ff in FontFamily.Families) if (ff.Name == n) return n;
        return "Segoe UI";
    }
    public static Font Semi(float s) { return Mk(SemiFam(), Up(s), FontStyle.Regular); }
    // Body / description text: Inter Regular (labels and values stay Medium through F, titles SemiBold): the type scale
    // has real steps (docs\REVIEW-v1-beauty.md 14) instead of one weight everywhere.
    public static Font Reg(float s) { return Mk(BodyFam(), Up(s), FontStyle.Regular); }

    // Switch colours follow the accent (white accent = white track, dark knob). Green stays for "live" status only.
    public static Color SwitchTrack(float pos) { return Mix(TToggle.OffTrack, Accent, pos); }
    public static Color SwitchKnob(float pos) { return Mix(Light ? Bg : Color.FromArgb(150, 154, 144), Light ? Text : Bg, pos); }

    // Brand: the title bar wordmark (assets\brand\wordmark-header.png, tools\Make-Brand.ps1). Null = drawn logo + name.
    public static Bitmap Wordmark;
    public static void LoadBrand(string dir) {
        try {
            string p = System.IO.Path.Combine(dir, "wordmark-header.png");
            if (!System.IO.File.Exists(p)) return;
            using (var fs = System.IO.File.OpenRead(p)) using (var im = Image.FromStream(fs)) Wordmark = new Bitmap(im);   // no lock on the file
        } catch { Wordmark = null; }
    }

    // Signature of the app: a slanted bar (speed slash).
    public static GraphicsPath Slash(float x, float y, float w, float h, float skew) {
        var p = new GraphicsPath();
        p.AddPolygon(new PointF[] { new PointF(x + skew, y), new PointF(x + skew + w, y), new PointF(x + w, y + h), new PointF(x, y + h) });
        return p;
    }
    // Logo mark: slanted "F" on a rounded tile (tile = size x size).
    public static void DrawLogo(Graphics g, float x, float y, float size, bool glow) {
        float k = size / 22f;
        using (var p = Round(new RectangleF(x, y, size, size), 5 * k)) using (var b = new SolidBrush(Text)) { if (glow) Glow(g, p, Accent, 5, 0.6f); g.FillPath(b, p); }
        var st = g.Save();
        var m = new Matrix(); m.Translate(x, y + 11 * k); m.Multiply(new Matrix(1, 0, -0.22f, 1, 0, 0)); m.Translate(0, -11 * k);
        g.Transform = m;
        using (var b = new SolidBrush(Bg)) {
            g.FillRectangle(b, 7.6f * k, 5 * k, 3f * k, 12.4f * k);
            g.FillRectangle(b, 7.6f * k, 5 * k, 9f * k, 3f * k);
            g.FillRectangle(b, 7.6f * k, 10.2f * k, 6.2f * k, 2.6f * k);
        }
        g.Restore(st);
    }
    public static Bitmap Logo(int size) {
        var bm = new Bitmap(size, size, System.Drawing.Imaging.PixelFormat.Format32bppArgb);
        using (var g = Graphics.FromImage(bm)) { Hq(g); DrawLogo(g, 1, 1, size - 2, false); }
        return bm;
    }

    // The primary button shape: a parallelogram slanted like the F of the logo (9 px at 46 px high), corners eased.
    public static GraphicsPath Slant(RectangleF r) {
        float s = Math.Min(10f, r.Height * 0.2f);
        var p = new GraphicsPath();
        p.AddPolygon(new PointF[] { new PointF(r.X + s, r.Y), new PointF(r.Right, r.Y), new PointF(r.Right - s, r.Bottom), new PointF(r.X, r.Bottom) });
        return p;
    }
    // The app's angular box: top left and bottom right cut on the slant (instead of rounded corners).
    public static GraphicsPath Cut(RectangleF r, float k) {
        var p = new GraphicsPath();
        float kx = k * 0.6f;
        p.AddPolygon(new PointF[] { new PointF(r.X + kx, r.Y), new PointF(r.Right, r.Y), new PointF(r.Right, r.Bottom - k), new PointF(r.Right - kx, r.Bottom), new PointF(r.X, r.Bottom), new PointF(r.X, r.Y + k) });
        return p;
    }
    public static GraphicsPath Round(RectangleF r, float rad) {
        var p = new GraphicsPath();
        if (rad <= 0) { p.AddRectangle(r); return p; }
        float d = rad * 2;
        p.AddArc(r.X, r.Y, d, d, 180, 90);
        p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
        p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        p.CloseFigure();
        return p;
    }
    public static Color Mix(Color a, Color b, float t) {
        if (t < 0) t = 0; if (t > 1) t = 1;
        return Color.FromArgb((int)(a.A + (b.A - a.A) * t), (int)(a.R + (b.R - a.R) * t), (int)(a.G + (b.G - a.G) * t), (int)(a.B + (b.B - a.B) * t));
    }
    // Text: grayscale anti-aliasing with full contrast (TextContrast 0). Compared side by side through the real draw paths,
    // it is the cleanest on the dark background: true Inter spacing and weight, no ClearType colour fringes, no blocky
    // GDI grayscale. Every text of the app goes through GDI+ this way (labels too: TLabel, HText).
    public static void Hq(Graphics g) {
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.TextRenderingHint = TextRenderingHint.AntiAlias;
        g.TextContrast = 0;
    }
    // Cap height in em of the families the app draws (glyph bounds, not the line box): used to centre text optically.
    static float CapEm(Font f) {
        string n = f.FontFamily.Name;
        if (n.StartsWith("Inter")) return 0.727f;
        if (n.StartsWith("Bahnschrift")) return 0.70f;
        return 0.70f;
    }
    // Ink box of the capitals of font f as DrawString draws them from y = 0: {top of "H", cap height} in pixels. Measured
    // once per font by drawing "HE" and reading the rows that hold ink (font metrics alone were 1 - 2 px off for Inter).
    static Dictionary<string, float[]> inkCache = new Dictionary<string, float[]>();
    static float[] InkBox(Font f, float dpi) {
        string k = f.FontFamily.Name + "|" + f.SizeInPoints + "|" + (int)f.Style + "|" + dpi;
        float[] v;
        if (inkCache.TryGetValue(k, out v)) return v;
        float em = f.SizeInPoints * dpi / 72f;
        v = new float[] { em * 0.969f - em * CapEm(f), em * CapEm(f) };   // fallback: metrics
        try {
            int w = (int)Math.Ceiling(em * 3) + 8, h = (int)Math.Ceiling(em * 2) + 8;
            using (var bm = new Bitmap(w, h, System.Drawing.Imaging.PixelFormat.Format32bppArgb)) {
            bm.SetResolution(dpi, dpi);
            using (var g = Graphics.FromImage(bm)) {
                g.Clear(Color.Black); Hq(g);
                using (var sf = Typo(false)) { sf.LineAlignment = StringAlignment.Near; g.DrawString("HE", f, Brushes.White, new RectangleF(2, 0, w - 4, h), sf); }
                int t = -1, b = -1;
                for (int y = 0; y < h; y++) {
                    int mx = 0; for (int x = 0; x < w; x++) { int c = bm.GetPixel(x, y).R; if (c > mx) mx = c; }
                    if (mx > 100) { if (t < 0) t = y; b = y; }
                }
                if (t >= 0 && b > t) v = new float[] { t, b - t + 1 };
            } }
        } catch { }
        inkCache[k] = v;
        return v;
    }
    // Draws one string. A vertically centred single line (sf.LineAlignment = Center, NoWrap) is centred on its cap height:
    // the visible letters sit in the middle of the pill / button / row, not the font's line box (ascent + descent).
    public static void DrawText(Graphics g, string s, Font f, Brush b, RectangleF r, StringFormat sf) {
        if (string.IsNullOrEmpty(s)) return;
        if (sf == null || sf.LineAlignment != StringAlignment.Center || (sf.FormatFlags & StringFormatFlags.NoWrap) == 0 || s.IndexOf('\n') >= 0) { g.DrawString(s, f, b, r, sf); return; }
        float[] ink = InkBox(f, g.DpiY);   // where the capitals really are, measured from the drawn glyphs
        float top = (float)Math.Round(r.Y + r.Height / 2f - (ink[0] + ink[1] / 2f));
        using (var s2 = (StringFormat)sf.Clone()) {
            s2.LineAlignment = StringAlignment.Near;
            g.DrawString(s, f, b, new RectangleF(r.X, top, r.Width, f.GetHeight(g) + 2f), s2);
        }
    }
    public static void DrawText(Graphics g, string s, Font f, Brush b, RectangleF r) { if (!string.IsNullOrEmpty(s)) g.DrawString(s, f, b, r); }
    public static void DrawText(Graphics g, string s, Font f, Color c, RectangleF r, StringFormat sf) { using (var b = new SolidBrush(c)) DrawText(g, s, f, b, r, sf); }
    // Width of a single line as DrawText draws it with a typographic format (no padding).
    static Graphics probe;
    public static float TextW(string s, Font f) {
        if (string.IsNullOrEmpty(s)) return 0f;
        if (probe == null) { probe = Graphics.FromImage(new Bitmap(1, 1)); Hq(probe); }
        using (var sf = Typo(false)) return probe.MeasureString(s, f, new PointF(0, 0), sf).Width;
    }
    public static StringFormat Typo(bool ellipsis) {
        var sf = (StringFormat)StringFormat.GenericTypographic.Clone();
        sf.FormatFlags |= StringFormatFlags.NoWrap | StringFormatFlags.MeasureTrailingSpaces;
        sf.LineAlignment = StringAlignment.Center;
        if (ellipsis) sf.Trimming = StringTrimming.EllipsisCharacter;
        return sf;
    }
    public static Color BgOf(Control c) {
        Control p = c.Parent;
        while (p != null) { if (p.BackColor.A == 255) return p.BackColor; p = p.Parent; }
        return Bg;
    }
    public static bool Approach(ref float v, float t, float s) {
        if (LowFx || Math.Abs(v - t) < 0.01f) { v = t; return false; }
        // s is the step for a 15.6 ms frame: scaled to the real frame time, so the speed never depends on the frame rate
        v += (t - v) * (1f - (float)Math.Pow(1f - s, FrameClock.StepMs / 15.6f)); return true;
    }
}

public static class Win {
    [DllImport("user32.dll")] static extern bool ReleaseCapture();
    [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, int m, int w, int l);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr SendMessage(IntPtr h, int m, int w, string l);
    public static void Drag(IntPtr h) { ReleaseCapture(); SendMessage(h, 0xA1, 2, 0); }
    public static void Cue(IntPtr h, string t) { SendMessage(h, 0x1501, 0, t); }
}

public class TCard : Panel {
    public string Title = "";
    public int Radius = 12;
    // Plain (Settings): a section, not a box. No frame; a rule under its heading row (RuleY, 0 = none).
    bool plain; public int RuleY = 35;
    // set after the section is built: what was given the box colour (labels, switches) takes the page colour
    public bool Plain { get { return plain; } set { plain = value; if (value) { Flatten(this, BackColor.ToArgb()); BackColor = Th.Bg; } Invalidate(); } }
    static void Flatten(Control c, int was) {
        foreach (Control k in c.Controls) { Flatten(k, was); if (k.BackColor.ToArgb() == was) k.BackColor = Th.Bg; }
    }
    Font f = Th.H(8.5f);
    public TCard() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        BackColor = Th.Card;
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g);
        Th.Back(g, this);
        if (Plain) { if (RuleY > 0) using (var b = new SolidBrush(Th.Line)) g.FillRectangle(b, 22, RuleY, Width - 44, 1); }
        else using (var path = Th.Cut(new RectangleF(0.5f, 0.5f, Width - 1, Height - 1), Radius + 4))
        using (var b = Th.BackBrush(this, Th.Card))
        using (var pen = new Pen(Th.Line)) { g.FillPath(b, path); g.DrawPath(pen, path); }
        if (Title.Length > 0) using (var b2 = new SolidBrush(Th.Muted)) g.DrawString(Title, f, b2, 20, 15);
    }
}

// Label drawn like the rest of the app (Th.DrawText: grayscale Inter, one line centred on its cap height). A stock Label
// draws with GDI ClearType: colour fringes on the dark background and a heavier, different-looking Inter.
public class TLabel : Label {
    protected override void OnPaintBackground(PaintEventArgs e) {
        using (Brush b = Areas.Behind(this, BackColor)) {
            if (b == null) base.OnPaintBackground(e); else e.Graphics.FillRectangle(b, ClientRectangle);
        }
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g);
        string s = Text; if (string.IsNullOrEmpty(s)) return;
        var sf = (StringFormat)StringFormat.GenericTypographic.Clone();
        sf.FormatFlags |= StringFormatFlags.MeasureTrailingSpaces;
        sf.FormatFlags &= ~StringFormatFlags.LineLimit;
        ContentAlignment a = TextAlign;
        sf.Alignment = (a == ContentAlignment.TopCenter || a == ContentAlignment.MiddleCenter || a == ContentAlignment.BottomCenter) ? StringAlignment.Center
            : (a == ContentAlignment.TopRight || a == ContentAlignment.MiddleRight || a == ContentAlignment.BottomRight) ? StringAlignment.Far : StringAlignment.Near;
        sf.LineAlignment = (a == ContentAlignment.MiddleLeft || a == ContentAlignment.MiddleCenter || a == ContentAlignment.MiddleRight) ? StringAlignment.Center
            : (a == ContentAlignment.BottomLeft || a == ContentAlignment.BottomCenter || a == ContentAlignment.BottomRight) ? StringAlignment.Far : StringAlignment.Near;
        var r = new RectangleF(Padding.Left, Padding.Top, Width - Padding.Horizontal, Height - Padding.Vertical);
        float lh = Font.GetHeight(g);
        bool one = s.IndexOf('\n') < 0 && (AutoEllipsis || AutoSize || r.Height < lh * 1.9f || Th.TextW(s, Font) <= r.Width);
        if (one) { sf.FormatFlags |= StringFormatFlags.NoWrap; if (AutoEllipsis) sf.Trimming = StringTrimming.EllipsisCharacter; }
        else sf.Trimming = StringTrimming.EllipsisWord;
        Color fore = ForeColor;
        if (Areas.SideOwn && Areas.InSide(this)) fore = fore.ToArgb() == Th.Muted.ToArgb() ? Th.SideMuted : (fore.ToArgb() == Th.Text.ToArgb() ? Th.SideText : fore);
        Color c = Enabled ? fore : Th.Mix(fore, Th.BgOf(this), 0.45f);
        // a single line asked at the top keeps its top: centred on the cap height inside its first line box
        if (one && sf.LineAlignment == StringAlignment.Near) { sf.LineAlignment = StringAlignment.Center; r.Height = Math.Min(r.Height, (float)Math.Ceiling(lh)); }
        else if (one && sf.LineAlignment == StringAlignment.Far) { sf.LineAlignment = StringAlignment.Center; float h2 = (float)Math.Ceiling(lh); r.Y = r.Bottom - h2; r.Height = h2; }
        Th.DrawText(g, s, Font, c, r, sf);
        sf.Dispose();
    }
}

public class TButton : Control {
    public bool Primary, Flat, LeftAlign, Danger;
    public bool Solid;  // with Danger: a plain red block with white text (the destructive answer of a dialog)
    public bool Dark;   // primary drawn in ink on a lime surface (Home "Back to normal" on the Active block)
    public bool KeepPad;   // keeps the 6 px glow margin when not primary (buttons that switch between primary and normal)
    public int Radius = 8;
    public string Badge = null;
    public string Icon = "";   // UiIcons kind drawn left of the centred text ("" = none)
    public NavGlass NavHost;   // sidebar: glass pill gliding behind the selected item (src\ui\Glass.cs)
    bool selected;
    public bool Selected {
        get { return selected; }
        set { if (selected == value) return; selected = value; if (value && NavHost != null) NavHost.MoveTo(this); Invalidate(); }
    }
    float hv, pr, mx, my, sx, sy; bool over, down; FrameTimer tm = new FrameTimer();
    Font bf = Th.F(8f, FontStyle.Regular);
    public TButton() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        // StandardDoubleClick off: a quick second click is a second Click, never swallowed as a DoubleClick
        SetStyle(ControlStyles.StandardDoubleClick, false);
        Cursor = Cursors.Hand; Font = Th.Semi(9.5f); Size = new Size(120, 36);
        tm.Interval = 15; tm.Tick += delegate { Tick(); };
    }
    void Tick() {
        bool a = false;
        a |= Th.Approach(ref hv, over ? 1f : 0f, 0.2f);
        a |= Th.Approach(ref pr, down ? 1f : 0f, 0.4f);
        if (Th.GlassOn && over) { a |= Th.Approach(ref sx, mx, 0.22f); a |= Th.Approach(ref sy, my, 0.22f); }
        Invalidate(); if (!a) tm.Stop();
    }
    protected override void OnMouseEnter(EventArgs e) {
        over = true;
        Point p = PointToClient(Cursor.Position); mx = sx = p.X; my = sy = p.Y;
        tm.Start(); base.OnMouseEnter(e);
    }
    protected override void OnMouseMove(MouseEventArgs e) { mx = e.X; my = e.Y; if (Th.GlassOn && over) tm.Start(); base.OnMouseMove(e); }
    protected override void OnLocationChanged(EventArgs e) { base.OnLocationChanged(e); if (NavHost != null) NavHost.Relayout(); }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); if (NavHost != null) NavHost.Relayout(); }
    // Preview / tests: pretend the cursor hovers at (x, y).
    public void PoseHover(float x, float y) { over = true; hv = 1f; mx = sx = x; my = sy = y; Invalidate(); }
    protected override void OnMouseLeave(EventArgs e) { over = false; down = false; tm.Start(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) { if (e.Button == MouseButtons.Left) { down = true; Fx.Pressed(this); tm.Start(); } base.OnMouseDown(e); }
    protected override void OnMouseUp(MouseEventArgs e) { down = false; tm.Start(); base.OnMouseUp(e); }
    protected override void OnEnabledChanged(EventArgs e) { Invalidate(); base.OnEnabledChanged(e); }
    protected override void OnTextChanged(EventArgs e) { Invalidate(); base.OnTextChanged(e); }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
    protected override bool IsInputKey(Keys k) { return k == Keys.Enter || k == Keys.Space || base.IsInputKey(k); }
    protected override void OnKeyUp(KeyEventArgs e) { if (Enabled && (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space)) OnClick(EventArgs.Empty); base.OnKeyUp(e); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g);
        Color bg = Th.BgOf(this); Th.Back(g, this);
        HeroPanel hp = Parent as HeroPanel;
        if (Th.Gradient && hp != null && hp.Active) using (var hb = Th.AccentBrush(new RectangleF(-Left, -Top, hp.Width, hp.Height))) g.FillRectangle(hb, -1, -1, Width + 2, Height + 2);   // 1 px over: no flat line left at the edges
        RectangleF r = new RectangleF(0.5f, 0.5f, Width - 1, Height - 1);
        // KeepPad: the control is laid out 6 px larger on each side than the button it shows (Add-PrimaryBtn). A short control
        // has no such margin: it never shows a button under 31 px high. Primary alone does not shrink (the halo is off).
        int m = (KeepPad || (Primary && Th.GlowOn)) ? Math.Max(0, Math.Min(6, (Height - 32) / 2)) : 0;
        if (m > 0) r = new RectangleF(m + 0.5f, m + 0.5f, Width - 2 * m - 1, Height - 2 * m - 1);
        bool navGlass = Flat && NavHost != null && Th.GlassOn;
        Color fill, txt = Th.Text;
        if (Primary) {
            fill = Dark ? Th.Mix(Th.Ink, Color.White, hv * 0.08f) : Th.Mix(Th.Accent, Color.White, hv * 0.10f); fill = Th.Mix(fill, Color.Black, pr * 0.22f); txt = Dark ? Color.FromArgb(244, 246, 238) : Th.OnAccent;
        } else if (Danger && Solid) {
            fill = Th.Mix(Color.FromArgb(200, 52, 42), Color.White, hv * 0.12f); fill = Th.Mix(fill, Color.Black, pr * 0.22f); txt = Color.White;
        } else if (Danger) {
            // ghost button: the normal dark fill, soft red text, a faint red wash on hover (no solid red block)
            fill = Th.Mix(Th.Card2, Th.Bad, 0.04f + hv * 0.12f); fill = Th.Mix(fill, Color.Black, pr * 0.22f); txt = Th.Mix(Th.Bad, Color.White, 0.3f);
        } else if (Flat) {
            fill = (Selected && !navGlass) ? Th.Card2 : Th.Mix(bg, Th.Card2, hv * (navGlass ? 0.6f : 1f));
        } else {
            fill = Th.Mix(Th.Card2, Color.White, hv * 0.07f); fill = Th.Mix(fill, Color.Black, pr * 0.22f);
        }
        if (!Enabled) { fill = Primary ? Th.Mix(Th.Card2, bg, 0.35f) : Th.Mix(fill, bg, 0.55f); txt = Th.Muted; }
        // a flat button shows what is behind it: over a gradient its hover is a see-through wash, not a block of one colour
        if (Flat && !Primary && !Danger && (Areas.Bg != null || Areas.Side != null)) fill = Color.FromArgb(Enabled ? (int)(255 * (Selected && !navGlass ? 1f : hv)) : 0, Th.Card2);
        bool panel = !Primary && !Flat && !Danger;
        using (var path = (Primary && Enabled) ? Th.Slant(r) : Th.Cut(r, Radius + 1)) using (var b = (Primary && Enabled && !Dark && Th.Gradient) ? Th.AccentBrush(r, hv * 0.10f, pr * 0.22f, 255) : panel ? Th.PanelBrush(r, fill) : new SolidBrush(fill)) {
            if (Primary && Enabled) Th.Glow(g, path, Th.Accent, 6, 0.55f + hv * 0.9f);
            g.FillPath(b, path);
            // glass: a soft highlight follows the cursor
            if (Th.GlassOn && !Primary && Enabled && hv > 0.01f) {
                // glass hover: a soft light pooling under the cursor + a thin edge light (no hard outline)
                Glass.Sheen(g, path, sx, sy, Math.Max(Width, Height) * 0.55f, (int)(hv * (Flat ? 22 : 34)));
                if (!Flat) Glass.Edge(g, r, Radius, hv);
            }
            if (!Primary && !Flat && !(Danger && Solid)) using (var pen = new Pen(Danger ? Th.Mix(Th.Mix(Th.Line, Th.Bad, 0.35f), Th.Bad, hv * 0.5f) : Th.Mix(Th.Line, Th.AccLine, hv * 0.7f))) g.DrawPath(pen, path);
            if (!Primary && !Flat && !Enabled) using (var pen = new Pen(Th.Mix(Th.Line, bg, 0.4f))) g.DrawPath(pen, path);
            // keyboard focus ring (only after Tab navigation, never on mouse clicks)
            if (Focused && ShowFocusCues && NavHost == null)
                using (var fr = Th.Cut(new RectangleF(r.X + 2f, r.Y + 2f, r.Width - 4f, r.Height - 4f), Math.Max(2, Radius - 2)))
                using (var pen = new Pen(Primary ? Color.FromArgb(150, Th.OnAccent) : Color.FromArgb(150, Th.AccLine), 1.2f)) g.DrawPath(pen, fr);
        }
        if (Flat && Selected && !navGlass && LeftAlign)   // sidebar: small white dot on the grey selection
            using (var ab = new SolidBrush(Th.Accent)) g.FillEllipse(ab, 9f, Height / 2f - 2.5f, 5f, 5f);
        PaintLabel(g, Selected, hv, txt);
        if (navGlass) NavHost.PaintOver(g, this);
    }
    // Text + badge (also used by NavGlass to build the backdrop seen through the glass).
    public void PaintLabel(Graphics g, bool asSelected, float hover) { PaintLabel(g, asSelected, hover, Enabled ? Th.Text : Th.Muted); }
    void PaintLabel(Graphics g, bool asSelected, float hover, Color txt) {
        var sf = new StringFormat();
        sf.LineAlignment = StringAlignment.Center; sf.Alignment = LeftAlign ? StringAlignment.Near : StringAlignment.Center;
        sf.Trimming = StringTrimming.EllipsisCharacter; sf.FormatFlags = StringFormatFlags.NoWrap;
        float pad = LeftAlign ? 18 : 3, end = LeftAlign ? 6 : 3;   // centred text: narrow margins, a short button keeps its word
        Color tcol = Flat && !asSelected && !Primary ? Th.Mix(Th.Muted, Th.Text, Math.Max(hover, 0.35f)) : txt;
        if (!string.IsNullOrEmpty(Icon) && !LeftAlign) {
            // icon + text centred together (Back to normal: the counter-clockwise arrow)
            float tw = g.MeasureString(Text, Font).Width, iw = 16, gap = 7, x0 = (Width - (iw + gap + tw)) / 2f;
            UiIcons.Draw(g, Icon, new RectangleF(x0, Height / 2f - iw / 2f, iw, iw), tcol, 1f);
            Th.Hq(g);
            pad = x0 + iw + gap - 2; sf.Alignment = StringAlignment.Near;
        }
        using (var tb = new SolidBrush(tcol))
            Th.DrawText(g, Text, Font, tb, new RectangleF(pad, 0, Width - pad - end, Height), sf);
        if (Badge != null) {
            SizeF bs = g.MeasureString(Badge, bf);
            RectangleF br = new RectangleF(Width - bs.Width - 22, (Height - 18) / 2f, bs.Width + 10, 18);
            using (var p2 = Th.Slant(br)) using (var b2 = new SolidBrush(Th.Card2)) g.FillPath(b2, p2);
            using (var b3 = new SolidBrush(Th.Muted)) g.DrawString(Badge, bf, b3, br.X + 5, br.Y + 2.5f);
        }
    }
}

public class TToggle : Control {
    bool chk, press, posed, painted; float pos; Knob knob; FrameTimer tm = new FrameTimer();
    // glass: knob position (spring, overshoots), press squash, glassiness (0 = solid knob, 1 = clear lens)
    Spring kx = new Spring(360f, 0.42f, 0.002f), kp = new Spring(480f, 0.42f, 0.002f), kg = new Spring(300f, 0.75f, 0.002f);
    GlassLayer layer; LensStyle st = new LensStyle();
    public event EventHandler CheckedChanged;
    // off state: a track that reads on every dark surface (the old near-black track looked like nothing)
    public static Color OffTrack = Color.FromArgb(52, 52, 60), OffRim = Color.FromArgb(92, 92, 104);
    public TToggle() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        SetStyle(ControlStyles.StandardDoubleClick, false);   // every click toggles (a fast second click is not eaten as a double-click)
        Cursor = Cursors.Hand; Font = Th.F(9.5f, FontStyle.Regular); Size = new Size(260, 28);
        tm.Interval = 15; tm.Tick += delegate { Tick(); };
    }
    void Tick() {
        bool a = knob.Step(ref pos, chk);
        if (Th.GlassOn) {
            kx.Target = chk ? 1f : 0f; kp.Target = press ? 1f : 0f;
            bool moving = Math.Abs(kx.Target - kx.X) > 0.03f || Math.Abs(kx.V) > 0.4f;
            kg.Target = (press || moving) ? 1f : 0f;
            float dt = FrameClock.StepMs / 1000f; a |= kx.Step(dt); a |= kp.Step(dt); a |= kg.Step(dt);
        } else { kx.Snap(chk ? 1f : 0f); kp.Snap(0); kg.Snap(0); }
        Invalidate(); if (!a) tm.Stop();
    }
    public bool Checked {
        get { return chk; }
        set {
            if (chk == value) return;
            chk = value; posed = false;
            // never drawn yet, or not on screen (a page being built or about to be shown): the new state at once, so a page
            // just opened never plays Off -> On. A switch the player sees slides.
            if (!IsHandleCreated || !painted || !Visible) { tm.Stop(); pos = chk ? 1f : 0f; kx.Snap(pos); kp.Snap(0); kg.Snap(0); } else { kg.Target = 1f; tm.Start(); }
            Invalidate();
            if (CheckedChanged != null) CheckedChanged(this, EventArgs.Empty);
        }
    }
    // Preview / tests: knob at x (0..1, may overshoot), pressed amount, glassiness, speed.
    public void Pose(float x, float pressed, float glass, float velocity) { posed = true; kx.X = x; kx.V = velocity; kp.X = pressed; kg.X = glass; pos = Math.Max(0f, Math.Min(1f, x)); Invalidate(); }
    protected override void OnMouseDown(MouseEventArgs e) { if (e.Button == MouseButtons.Left && Enabled) { press = true; posed = false; tm.Start(); } base.OnMouseDown(e); }
    protected override void OnMouseUp(MouseEventArgs e) { press = false; tm.Start(); base.OnMouseUp(e); }
    protected override void OnMouseLeave(EventArgs e) { if (press) { press = false; tm.Start(); } base.OnMouseLeave(e); }
    protected override void OnClick(EventArgs e) { if (Enabled) Checked = !Checked; base.OnClick(e); }
    protected override void OnEnabledChanged(EventArgs e) { Cursor = Enabled ? Cursors.Hand : Cursors.Default; Invalidate(); base.OnEnabledChanged(e); }
    protected override void OnHandleCreated(EventArgs e) { pos = chk ? 1f : 0f; kx.Snap(pos); base.OnHandleCreated(e); FitText(); }
    protected override void OnTextChanged(EventArgs e) { base.OnTextChanged(e); if (IsHandleCreated) FitText(); Invalidate(); }
    // never clip a short label by a few pixels: widen to the right (at most 24 px; real layout bugs stay visible)
    void FitText() {
        if (string.IsNullOrEmpty(Text) || Parent == null) return;
        int need = 72 + TextRenderer.MeasureText(Text, Font).Width;
        if (need > Width && need - Width <= 24) Width = need;
    }
    protected override void Dispose(bool disposing) { if (disposing) { tm.Dispose(); if (layer != null) layer.Dispose(); } base.Dispose(disposing); }
    void PaintGlass(Graphics g, Color bg) {
        if (!tm.Enabled && !posed) { kx.Snap(chk ? 1f : 0f); kp.Snap(0); kg.Snap(0); }
        if (layer == null) { layer = new GlassLayer(); layer.Frost = 0.3f; }
        float cy = Height / 2f;
        float p = Math.Max(0f, Math.Min(1f, kx.X));
        RectangleF tr = new RectangleF(5.5f, cy - 11, 40, 22);
        Color track = Th.Mix(Th.Card2, Th.Accent, pos);
        if (!Enabled) track = Th.Mix(track, bg, 0.5f);
        // backdrop: everything except the knob
        Graphics b0 = layer.Begin(Width, Height);
        b0.Clear(bg);
        using (var tp = Th.Round(tr, 11)) {
            if (Enabled) Th.Glow(b0, tp, Th.Accent, 5, pos * 0.8f);
            using (var b = new SolidBrush(track)) b0.FillPath(b, tp);
            if (Th.Gradient && pos > 0.01f && Enabled) using (var gb = Th.AccentBrush(tr, 0f, 0f, (int)(255 * Math.Min(1f, pos)))) b0.FillPath(gb, tp);
            // the "on" side fills in behind the knob as it slides (seen refracted through the glass)
            float fx = 17f + kx.X * 18f;
            if (fx > tr.X + 2 && p > 0.01f) {
                var st0 = b0.Save(); b0.SetClip(tp, CombineMode.Intersect);
                using (var fb = Th.AccentBrush(tr, 0f, 0f, (int)(255 * Math.Min(1f, p * 1.3f)))) b0.FillRectangle(fb, tr.X, tr.Y, fx - tr.X, tr.Height);
                b0.Restore(st0);
            }
            if (pos < 0.99f) using (var pen = new Pen(Th.Mix(Th.Line, track, pos))) b0.DrawPath(pen, tp);
        }
        using (var b = new SolidBrush(Enabled ? Th.Text : Th.Muted)) Th.DrawText(b0, Text, Font, b, new RectangleF(58, 0, Width - 58, Height), new StringFormat { LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap });
        layer.End();
        layer.DrawBackdrop(g);
        // knob: solid at rest, a stretching lens while pressed / sliding
        float pr = kp.X, gl = Math.Max(0f, Math.Min(1f, kg.X));
        float vs = Math.Min(0.45f, Math.Abs(kx.V) / 14f);                // speed -> stretch along x
        float w = (16f + 12f * pr) * (1f + vs * 0.8f), h = (16f + 6f * pr) * (1f - vs * 0.22f);
        float kcx = 17.5f + kx.X * 18f;
        RectangleF L = new RectangleF(kcx - w / 2f, cy - h / 2f, w, h);
        Color knob = Th.Mix(Th.N(150, 150, 162), Th.OnAccent, pos);
        if (!Enabled) knob = Th.Mix(Th.SwitchKnob(Ease.Clamp(pos)), track, 0.35f);
        st.Solid = 1f - gl; st.SolidColor = knob;
        st.Magnify = 1f + 0.3f * gl; st.Refract = 1.5f + 4.5f * gl; st.Chroma = 0.55f;
        st.Tint = 0.05f; st.Spec = 0.6f + 0.4f * gl; st.Glow = 0.08f + 0.06f * gl; st.Shadow = 0.4f; st.Rim = 0.6f + 0.4f * gl; st.Pad = 5;
        layer.DrawLens(g, L, h / 2f, st, 0, 0);
    }
    protected override void OnPaint(PaintEventArgs e) {
        painted = true;
        Graphics g = e.Graphics; Th.Hq(g);
        Color bg = Th.BgOf(this);
        if (Th.GlassOn) { PaintGlass(g, bg); return; }
        Th.Back(g, this);
        float cy = Height / 2f;
        // plain switch: clearly visible grey track with a light rim when off, green track when on, white knob
        // angular switch (docs\looks\v2.html): slanted track, slanted knob that slides
        RectangleF tr = new RectangleF(4f, cy - 11, 42, 22);
        float s = 6f;
        Color track = Th.SwitchTrack(Ease.Clamp(pos));
        if (!Enabled) track = Th.Mix(track, bg, 0.5f);
        using (var b = new SolidBrush(track)) g.FillPolygon(b, new PointF[] { new PointF(tr.X + s, tr.Y), new PointF(tr.Right, tr.Y), new PointF(tr.Right - s, tr.Bottom), new PointF(tr.X, tr.Bottom) });
        float kh = 14, kw = press ? 22 : 17, ks = 4, kx = tr.X + 7 + pos * (tr.Width - kw - 14), ky = cy - kh / 2f;
        using (var b = new SolidBrush(Enabled ? Th.SwitchKnob(Ease.Clamp(pos)) : Th.Mix(Th.SwitchKnob(Ease.Clamp(pos)), track, 0.35f))) g.FillPolygon(b, new PointF[] { new PointF(kx + ks, ky), new PointF(kx + kw, ky), new PointF(kx + kw - ks, ky + kh), new PointF(kx, ky + kh) });
        using (var b = new SolidBrush(Enabled ? Th.Text : Th.Muted)) Th.DrawText(g, Text, Font, b, new RectangleF(58, 0, Width - 58, Height), new StringFormat { LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap });
    }
}

// The app's menu look for every ToolStrip (the tray menu is a stock ContextMenuStrip): dark card, hairline border,
// rounded hover, Inter text. Set once for the whole app by Th.WatchMain (ToolStripManager.Renderer).
public class DarkMenuRenderer : ToolStripRenderer {
    static System.Runtime.CompilerServices.ConditionalWeakTable<ToolStrip, object> tuned = new System.Runtime.CompilerServices.ConditionalWeakTable<ToolStrip, object>();
    // first paint of a drop-down menu: Inter, no icon column, roomier rows (a stock menu is a tight 22 px)
    static void Tune(ToolStrip ts) {
        var dd = ts as ToolStripDropDownMenu; object o;
        if (dd == null || tuned.TryGetValue(dd, out o)) return;
        tuned.Add(dd, "x");
        dd.ShowImageMargin = false; dd.ShowCheckMargin = false; dd.Font = Th.Semi(9.5f);
        dd.Padding = new Padding(0, 5, 0, 5);
        foreach (ToolStripItem it in dd.Items) it.Padding = new Padding(12, 6, 12, 6);
    }
    protected override void OnRenderToolStripBackground(ToolStripRenderEventArgs e) {
        Tune(e.ToolStrip);
        using (var b = new SolidBrush(Th.Card)) e.Graphics.FillRectangle(b, e.AffectedBounds);
    }
    protected override void OnRenderToolStripBorder(ToolStripRenderEventArgs e) {
        using (var pen = new Pen(Th.Line)) e.Graphics.DrawRectangle(pen, 0, 0, e.ToolStrip.Width - 1, e.ToolStrip.Height - 1);
    }
    protected override void OnRenderImageMargin(ToolStripRenderEventArgs e) { }
    protected override void OnRenderMenuItemBackground(ToolStripItemRenderEventArgs e) {
        if (!e.Item.Selected || !e.Item.Enabled) return;
        Th.Hq(e.Graphics);
        var r = new RectangleF(4, 1, e.Item.Width - 8, e.Item.Height - 2);
        using (var p = Th.Slant(r)) using (var b = new SolidBrush(Th.Card2)) e.Graphics.FillPath(b, p);
        using (var p = Th.Slash(r.X, r.Y, 3f, r.Height, Math.Min(10f, r.Height * 0.2f))) using (var b = new SolidBrush(Th.Accent)) e.Graphics.FillPath(b, p);
    }
    protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e) {
        e.TextColor = e.Item.Enabled ? (e.Item.Selected ? Th.Text : Th.Mix(Th.Muted, Th.Text, 0.8f)) : Th.Muted;
        base.OnRenderItemText(e);
    }
    protected override void OnRenderSeparator(ToolStripSeparatorRenderEventArgs e) {
        using (var pen = new Pen(Th.Line)) e.Graphics.DrawLine(pen, 10, e.Item.Height / 2, e.Item.Width - 10, e.Item.Height / 2);
    }
    protected override void OnRenderArrow(ToolStripArrowRenderEventArgs e) { e.ArrowColor = Th.Muted; base.OnRenderArrow(e); }
}

// Tooltip in the app's look (the stock one is a yellow / grey box): dark card, hairline border, Inter, wraps at 320 px.
public class TTip : ToolTip {
    static Font f = Th.F(8.5f, FontStyle.Regular);
    const TextFormatFlags Flags = TextFormatFlags.WordBreak | TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix;
    public TTip() {
        OwnerDraw = true; AutoPopDelay = 15000; InitialDelay = 350; ReshowDelay = 120;
        BackColor = Th.Card2; ForeColor = Th.Text;
        Popup += delegate(object s, PopupEventArgs e) {
            string t = e.AssociatedControl != null ? GetToolTip(e.AssociatedControl) : "";
            Size sz = TextRenderer.MeasureText(t ?? "", f, new Size(320, 0), Flags);
            e.ToolTipSize = new Size(sz.Width + 22, sz.Height + 16);
        };
        Draw += delegate(object s, DrawToolTipEventArgs e) {
            Graphics g = e.Graphics;
            using (var b = new SolidBrush(Th.Card2)) g.FillRectangle(b, e.Bounds);
            using (var pen = new Pen(Th.Line)) g.DrawRectangle(pen, 0, 0, e.Bounds.Width - 1, e.Bounds.Height - 1);
            TextRenderer.DrawText(g, e.ToolTipText, f, new Rectangle(11, 8, e.Bounds.Width - 22, e.Bounds.Height - 16), Th.Text, Flags);
        };
    }
}

// A small outlined tag after a label ("Admin"): a requirement that fits in one word.
public class TagChip : Control {
    Font f = Th.F(8f, FontStyle.Regular);
    public TagChip() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        Size = new Size(48, 20);
    }
    public int PreferredW { get { return TextRenderer.MeasureText(Text ?? "", f, new Size(400, 40), TextFormatFlags.NoPadding | TextFormatFlags.SingleLine).Width + 18; } }
    protected override void OnTextChanged(EventArgs e) { base.OnTextChanged(e); Invalidate(); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        using (var p = Th.Slant(new RectangleF(0.5f, 0.5f, Width - 1, Height - 1))) using (var pen = new Pen(Th.Line)) g.DrawPath(pen, p);
        TextRenderer.DrawText(g, Text ?? "", f, new Rectangle(0, 0, Width, Height), Th.Muted, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding | TextFormatFlags.SingleLine);
    }
}

public class TSlider : Control {
    int min = 0, max = 100, val = 0; bool drag; float hv; bool over; FrameTimer tm = new FrameTimer();
    // glass: thumb x (px, spring), grab (0 = small pill, 1 = big lens; overshoots on grab and release)
    Spring sx = new Spring(700f, 0.62f, 0.05f), grab = new Spring(260f, 0.42f, 0.002f);
    bool posed; GlassLayer layer; LensStyle st = new LensStyle();
    public event EventHandler ValueChanged;
    public string BubbleText = null;   // the value as the row writes it ("65%"); null = the plain number
    SliderBubble bubble;
    public SliderBubble Bubble { get { return bubble; } }
    string Shown { get { return string.IsNullOrEmpty(BubbleText) ? val.ToString() : BubbleText; } }
    // The value bubble above the thumb while it is held (docs\looks\animations-2.html, 11).
    void ShowBubble() {
        if (!IsHandleCreated || !Visible) return;
        if (bubble == null || bubble.IsDisposed) bubble = new SliderBubble();
        bubble.Point(PointToScreen(new Point((int)Math.Round(XOf(val)), Height / 2 - 13)), Shown);
    }
    void HideBubble() { if (bubble != null && !bubble.IsDisposed) bubble.Release(); }
    protected override void OnMouseCaptureChanged(EventArgs e) { if (!Capture && drag) { drag = false; tm.Start(); HideBubble(); } base.OnMouseCaptureChanged(e); }
    protected override void OnVisibleChanged(EventArgs e) { if (!Visible) { drag = false; if (bubble != null && !bubble.IsDisposed) bubble.Hide(); } base.OnVisibleChanged(e); }
    public TSlider() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.Selectable, true);
        SetStyle(ControlStyles.StandardDoubleClick, false);
        Cursor = Cursors.Hand; Size = new Size(300, 34); TabStop = true;
        tm.Interval = 15; tm.Tick += delegate { Tick(); };
    }
    void Tick() {
        bool a = Th.Approach(ref hv, (over || drag) ? 1f : 0f, 0.25f);
        if (Th.GlassOn) {
            if (!drag) sx.Target = XOf(val);
            grab.Target = drag ? 1f : 0f;
            float dt = FrameClock.StepMs / 1000f; a |= sx.Step(dt); a |= grab.Step(dt);
            if (drag) a = true;
        }
        Invalidate(); if (!a) tm.Stop();
    }
    float XOf(int v) { float t = (max == min) ? 0f : (v - min) / (float)(max - min); return 10f + (Width - 20f) * t; }
    public int Minimum { get { return min; } set { min = value; Invalidate(); } }
    public int Maximum { get { return max; } set { max = value; Invalidate(); } }
    public int Value {
        get { return val; }
        set {
            int v = Math.Max(min, Math.Min(max, value));
            if (v == val) return;
            val = v; Invalidate();
            if (Th.GlassOn && IsHandleCreated && !drag) { posed = false; tm.Start(); }
            if (ValueChanged != null) ValueChanged(this, EventArgs.Empty);
            if (drag) ShowBubble();   // after the event: the row has written BubbleText
        }
    }
    void SetFromX(int x) {
        float t = (x - 10f) / Math.Max(1f, Width - 20f);
        Value = (int)Math.Round(min + t * (max - min));
        sx.Target = Math.Max(10f, Math.Min(Width - 10f, x));
    }
    // Preview / tests: thumb at x px, grab amount (0..1, may overshoot), horizontal speed px/s.
    public void Pose(float x, float grabbed, float velocity) { posed = true; sx.X = x; sx.V = velocity; grab.X = grabbed; Invalidate(); }
    protected override void OnMouseEnter(EventArgs e) { over = true; tm.Start(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { over = false; tm.Start(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) { if (e.Button == MouseButtons.Left) { Focus(); posed = false; drag = true; tm.Start(); SetFromX(e.X); ShowBubble(); } base.OnMouseDown(e); }
    protected override void OnMouseMove(MouseEventArgs e) { if (drag) SetFromX(e.X); base.OnMouseMove(e); }
    protected override void OnMouseUp(MouseEventArgs e) { drag = false; tm.Start(); HideBubble(); base.OnMouseUp(e); }
    protected override bool IsInputKey(Keys k) { return k == Keys.Left || k == Keys.Right || base.IsInputKey(k); }
    protected override void OnKeyDown(KeyEventArgs e) {
        if (e.KeyCode == Keys.Left) Value = val - 1; else if (e.KeyCode == Keys.Right) Value = val + 1;
        base.OnKeyDown(e);
    }
    protected override void Dispose(bool disposing) { if (disposing) { tm.Dispose(); if (layer != null) layer.Dispose(); if (bubble != null) bubble.Dispose(); } base.Dispose(disposing); }
    void PaintGlass(Graphics g, Color bg) {
        if (!tm.Enabled && !posed && !drag) { sx.Snap(XOf(val)); grab.Snap(0f); }
        if (layer == null) { layer = new GlassLayer(); layer.Frost = 0.25f; }
        float x0 = 10, x1 = Width - 10, cy = Height / 2f;
        float kx = Math.Max(x0, Math.Min(x1, sx.X));
        // backdrop: track, ticks and the glowing filled part (no thumb)
        Graphics b0 = layer.Begin(Width, Height);
        b0.Clear(bg);
        using (var p = Th.Round(new RectangleF(x0, cy - 2, x1 - x0, 4), 2)) using (var b = new SolidBrush(Th.Line)) b0.FillPath(b, p);
        using (var tb = new SolidBrush(Color.FromArgb(70, Th.Muted))) {
            int n = 10;
            for (int i = 0; i <= n; i++) { float tx = x0 + (x1 - x0) * i / n; b0.FillRectangle(tb, tx - 0.5f, cy - 6, 1f, 3f); b0.FillRectangle(tb, tx - 0.5f, cy + 3, 1f, 3f); }
        }
        if (kx > x0 + 1) using (var p = Th.Round(new RectangleF(x0, cy - 2, kx - x0, 4), 2)) using (var b = new SolidBrush(Th.Accent)) { Th.Glow(b0, p, Th.Accent, 3, 0.3f + hv * 0.15f); b0.FillPath(b, p); }
        layer.End();
        layer.DrawBackdrop(g);
        // thumb: small solid pill at rest -> big clear lens while held; squash & stretch with speed
        float gr = grab.X, g1 = Math.Max(0f, Math.Min(1f, gr));
        float vs = Math.Min(0.42f, Math.Abs(sx.V) / 1700f) * (0.35f + 0.65f * g1);
        float w = (22f + 22f * gr + hv * 2f) * (1f + vs), h = (13f + 13f * gr + hv * 1f) * (1f - vs * 0.42f);
        h = Math.Max(8f, Math.Min(Height - 2f, h));
        RectangleF L = new RectangleF(kx - w / 2f, cy - h / 2f, w, h);
        if (L.X < 2f) L.X = 2f; else if (L.Right > Width - 2f) L.X = Width - 2f - w;   // keep the lens inside at the ends
        st.Solid = Math.Max(0f, 1f - g1 * 1.5f); st.SolidColor = Th.Accent;
        st.Magnify = 1f + 0.5f * g1; st.Refract = 1.5f + 5.5f * g1; st.Chroma = 0.25f;
        st.Tint = 0.05f; st.Spec = 0.6f + 0.4f * g1; st.Glow = 0.35f + 0.25f * hv; st.Shadow = 0.5f; st.Rim = 0.5f + 0.3f * g1; st.Pad = 6;
        layer.DrawLens(g, L, h / 2f, st, 0, 0);
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g);
        Color bg = Th.BgOf(this);
        if (Th.GlassOn) { PaintGlass(g, bg); return; }
        Th.Back(g, this);
        float x0 = 10, x1 = Width - 10, cy = Height / 2f;
        float t = (max == min) ? 0f : (val - min) / (float)(max - min);
        float kx = x0 + (x1 - x0) * t;
        using (var p = Th.Round(new RectangleF(x0, cy - 2, x1 - x0, 4), 2)) using (var b = new SolidBrush(Th.Line)) g.FillPath(b, p);
        if (kx > x0 + 1) using (var p = Th.Round(new RectangleF(x0, cy - 2, kx - x0, 4), 2)) using (var b = Th.AccentBrush(new RectangleF(x0, cy - 2, x1 - x0, 4))) g.FillPath(b, p);
        // plain white round thumb, grows a little on hover / drag
        // slanted thumb (docs\looks\v2.html), a little bigger on hover / drag
        float r = 7f + hv * 1f + (drag ? 1.5f : 0f), w = r * 0.8f, sk = r * 0.35f;
        using (var b = new SolidBrush(Th.N(240, 242, 236))) g.FillPolygon(b, new PointF[] { new PointF(kx - w + sk, cy - r), new PointF(kx + w + sk, cy - r), new PointF(kx + w - sk, cy + r), new PointF(kx - w - sk, cy + r) });
    }
}

// The value of a held slider in an accent box above its thumb: it pops up with a little overshoot, follows the thumb
// and drops away on release. A layered, click-through window that never takes focus (a slider is only 34 px high, and
// nothing is added to the page). Performance mode: shown and hidden at once.
public class SliderBubble : Form {
    const int Pad = 8, BoxH = 22, WinW = 120, WinH = 40;
    Point anchor; string text = ""; float t; bool held; FrameTimer tm = new FrameTimer(); int at;
    float from;
    public SliderBubble() {
        FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual; Size = new Size(WinW, WinH);
        tm.Interval = 15;
        tm.Tick += delegate {
            float p = Math.Min(1f, (float)(FrameClock.Now - at) / (held ? 250f : 140f));
            t = from + ((held ? 1f : 0f) - from) * p;
            Draw();
            if (p >= 1f) { tm.Stop(); if (!held) Hide(); }
        };
    }
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams { get { var p = base.CreateParams; p.ExStyle |= LayeredWin.ExOverlay; return p; } }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); TestShade.Cloak(Handle); }
    public bool Held { get { return held; } }
    public string Value { get { return text; } }
    void Go(bool on) {
        held = on;
        if (!HeroPanel.AnimationsOn) { tm.Stop(); t = on ? 1f : 0f; if (!on) Hide(); return; }
        from = t; at = (int)FrameClock.Now; tm.Start();
    }
    // bottom = the middle of the box's bottom edge, in screen coordinates
    public void Point(Point bottom, string value) {
        anchor = bottom; text = value ?? "";
        if (!IsHandleCreated) CreateHandle();
        if (!held) { Go(true); Draw(); Show(); }
        Draw();
    }
    public void Release() { if (held) Go(false); }
    // The box at pop amount p (0 = small, low and clear; 1 = in place). Also used by tests.
    public static Bitmap Picture(string value, float p) {
        var bmp = new Bitmap(WinW, WinH, System.Drawing.Imaging.PixelFormat.Format32bppPArgb);
        float c = p - 1f, back = 1f + 3.2f * c * c * c + 2.2f * c * c;   // overshoots a little, lands on 1
        float k = 0.6f + 0.4f * back;
        using (var g = Graphics.FromImage(bmp)) using (var f = Th.H(9.5f)) {
            g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias; g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
            float w = Math.Min(WinW - 6, Math.Max(44f, g.MeasureString(value, f).Width + 2 * Pad));
            float bottom = WinH - 4 + (1f - p) * 4f;
            var r = new RectangleF((WinW - w * k) / 2f, bottom - BoxH * k, w * k, BoxH * k);
            int a = Math.Max(0, Math.Min(255, (int)(255 * Math.Min(1f, p * 1.6f))));
            using (var b = Th.AccentBrush(r, 0f, 0f, a)) g.FillRectangle(b, r);
            g.TranslateTransform(r.X + r.Width / 2f, r.Y + r.Height / 2f); g.ScaleTransform(k, k);
            using (var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap })
            using (var b = new SolidBrush(Color.FromArgb(a, Th.OnAccent))) g.DrawString(value, f, b, new RectangleF(-w / 2f, -BoxH / 2f, w, BoxH), sf);
        }
        return bmp;
    }
    void Draw() {
        if (!IsHandleCreated) return;
        using (var bmp = Picture(text, t)) LayeredWin.Push(Handle, bmp, new Point(anchor.X - WinW / 2, anchor.Y - (WinH - 4)), 255);
    }
    protected override void Dispose(bool disposing) { if (disposing) tm.Dispose(); base.Dispose(disposing); }
}

public class PopupList : Control {
    TCombo owner; int hover = -1;
    public const int ItemH = 32;
    public PopupList(TCombo o) {
        owner = o; SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
        Font = Th.Semi(9.5f); BackColor = Th.Card2; Cursor = Cursors.Hand;
        Size = new Size(o.Width, o.Items.Count * ItemH + 8);
    }
    protected override void OnMouseMove(MouseEventArgs e) { int h = (e.Y - 4) / ItemH; if (h != hover) { hover = h; Invalidate(); } base.OnMouseMove(e); }
    protected override void OnMouseLeave(EventArgs e) { hover = -1; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseUp(MouseEventArgs e) {
        int i = (e.Y - 4) / ItemH;
        if (i >= 0 && i < owner.Items.Count) owner.Choose(i);
        base.OnMouseUp(e);
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); g.Clear(Th.Card2);
        for (int i = 0; i < owner.Items.Count; i++) {
            RectangleF r = new RectangleF(4, 4 + i * ItemH, Width - 8, ItemH - 2);
            bool sel = (owner.Items[i] == owner.Text);
            if (sel) using (var p = Th.Slant(r)) using (var b = Th.AccentBrush(r)) g.FillPath(b, p);
            else if (i == hover) {
                using (var p = Th.Slant(r)) using (var b = new SolidBrush(Th.Mix(Th.Card2, Th.Text, 0.09f))) g.FillPath(b, p);
                using (var p = Th.Slash(r.X, r.Y, 3f, r.Height, Math.Min(10f, r.Height * 0.2f))) using (var b = Th.AccentBrush(r)) g.FillPath(b, p);
            }
            using (var b = new SolidBrush(sel ? Th.Ink : Th.Text))
                Th.DrawText(g, owner.Items[i], Font, b, new RectangleF(r.X + 14, r.Y, r.Width - 22, r.Height), new StringFormat { LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap });
        }
        using (var pen = new Pen(Th.Line)) g.DrawRectangle(pen, 0, 0, Width - 1, Height - 1);
    }
}

public class TCombo : Control {
    public List<string> Items = new List<string>();
    int sel = -1; bool open, over; float hv; FrameTimer tm = new FrameTimer(); ToolStripDropDown dd; int closedAt;
    public event EventHandler SelectionChangeCommitted;
    public TCombo() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        SetStyle(ControlStyles.StandardDoubleClick, false);
        Cursor = Cursors.Hand; Font = Th.F(9.5f, FontStyle.Regular); Size = new Size(240, 36);
        tm.Interval = 15; tm.Tick += delegate { if (!Th.Approach(ref hv, (over || open) ? 1f : 0f, 0.25f)) tm.Stop(); Invalidate(); };
    }
    public int SelectedIndex {
        get { return sel; }
        set { sel = value; if (value >= 0 && value < Items.Count) base.Text = Items[value]; Invalidate(); }
    }
    protected override void OnTextChanged(EventArgs e) { Invalidate(); base.OnTextChanged(e); }
    protected override void OnMouseEnter(EventArgs e) { over = true; tm.Start(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { over = false; tm.Start(); base.OnMouseLeave(e); }
    protected override void OnClick(EventArgs e) {
        base.OnClick(e);
        if (!Enabled || Environment.TickCount - closedAt < 250) return;
        var list = new PopupList(this);
        var host = new ToolStripControlHost(list);
        host.Margin = Padding.Empty; host.Padding = Padding.Empty; host.AutoSize = false; host.Size = list.Size;
        dd = new ToolStripDropDown();
        dd.Padding = Padding.Empty; dd.BackColor = Th.Card2;
        dd.Items.Add(host);
        dd.Closed += delegate { open = false; closedAt = Environment.TickCount; tm.Start(); };
        open = true; tm.Start();
        dd.Show(this, new Point(0, Height + 4));
    }
    public void Choose(int i) {
        sel = i; base.Text = Items[i];
        if (dd != null) dd.Close();
        Invalidate();
        if (SelectionChangeCommitted != null) SelectionChangeCommitted(this, EventArgs.Empty);
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g);
        Th.Back(g, this);
        RectangleF r = new RectangleF(0.5f, 0.5f, Width - 1, Height - 1);
        using (var p = Th.Cut(r, 9)) {
            using (var b = Th.PanelBrush(r, Th.Mix(Th.Card2, Th.Text, hv * 0.05f))) g.FillPath(b, p);
            using (var pen = new Pen(Th.Mix(Th.Line, Th.AccLine, hv * (open ? 1f : 0.6f)))) g.DrawPath(pen, p);
        }
        using (var b = new SolidBrush(Th.Text))
            Th.DrawText(g, Text, Font, b, new RectangleF(12, 0, Width - 40, Height), new StringFormat { LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap, Trimming = StringTrimming.EllipsisCharacter });
        float cy = Height / 2f; float dy = open ? 2.5f : -2.5f;
        using (var pen = new Pen(open ? Th.AccLine : Th.Muted, 2.4f)) { pen.StartCap = LineCap.Flat; pen.EndCap = LineCap.Flat; pen.LineJoin = LineJoin.Miter;
            g.DrawLines(pen, new PointF[] { new PointF(Width - 24, cy + dy), new PointF(Width - 18, cy - dy), new PointF(Width - 12, cy + dy) }); }
    }
}

public class TInput : Control {
    TextBox tb = new TextBox(); bool focus; string ph = "";
    public TInput() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        Font = Th.F(10f, FontStyle.Regular); Size = new Size(240, 36);
        tb.BorderStyle = BorderStyle.None; tb.BackColor = Th.Card2; tb.ForeColor = Th.Text; tb.Font = Font;
        tb.GotFocus += delegate { focus = true; Invalidate(); };
        tb.LostFocus += delegate { focus = false; Invalidate(); };
        tb.TextChanged += delegate { OnTextChanged(EventArgs.Empty); };
        tb.HandleCreated += delegate { Win.Cue(tb.Handle, ph); };
        Controls.Add(tb);
    }
    public string Placeholder { get { return ph; } set { ph = value; if (tb.IsHandleCreated) Win.Cue(tb.Handle, ph); } }
    public TextBox Box { get { return tb; } }   // the inner box: key events, focus (the games picker)
    public override string Text { get { return tb.Text; } set { tb.Text = value; } }
    public int MaxLength { get { return tb.MaxLength; } set { tb.MaxLength = value; } }
    // Several lines (Enter = new line): the box fills the control instead of one centred line.
    public bool Multiline {
        get { return tb.Multiline; }
        set { tb.Multiline = value; tb.AcceptsReturn = value; tb.WordWrap = false; OnResize(EventArgs.Empty); }
    }
    protected override void OnResize(EventArgs e) {
        base.OnResize(e);
        if (tb.Multiline) tb.SetBounds(12, 8, Math.Max(10, Width - 24), Math.Max(10, Height - 16));
        else tb.SetBounds(12, (Height - tb.Height) / 2, Math.Max(10, Width - 24), tb.Height);
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g);
        Th.Back(g, this);
        using (var p = Th.Cut(new RectangleF(0.5f, 0.5f, Width - 1, Height - 1), 9)) {
            using (var b = new SolidBrush(Th.Card2)) g.FillPath(b, p);
            using (var pen = new Pen(focus ? Th.AccLine : Th.Line)) g.DrawPath(pen, p);
        }
    }
}

public class TList : Control {
    public List<string> Items = new List<string>();
    int sel = -1, hover = -1; float top, want;
    FrameTimer gl = new FrameTimer();
    public const int ItemH = 42;
    public event EventHandler SelectionChangeCommitted;
    public TList() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        SetStyle(ControlStyles.StandardDoubleClick, false);
        Font = Th.Semi(10f); Cursor = Cursors.Hand; Size = new Size(260, 300);
        gl.Interval = 15; gl.Tick += delegate { bool a = Th.Approach(ref top, want, 0.22f); if (Math.Abs(top - want) < 0.5f) { top = want; a = false; } Invalidate(); if (!a) gl.Stop(); };
    }
    public int SelectedIndex { get { return sel; } set { sel = value; Invalidate(); } }
    public string SelectedItem { get { return (sel >= 0 && sel < Items.Count) ? Items[sel] : null; } }
    int At(int y) { return (int)((y + top) / ItemH); }
    float MaxTop { get { return Math.Max(0, Items.Count * ItemH - Height); } }
    protected override void OnMouseMove(MouseEventArgs e) { int h = At(e.Y); if (h != hover) { hover = h; Invalidate(); } base.OnMouseMove(e); }
    protected override void OnMouseLeave(EventArgs e) { hover = -1; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseWheel(MouseEventArgs e) {
        if (!gl.Enabled) want = top;
        want = Math.Max(0, Math.Min(MaxTop, want - e.Delta * ItemH / 120f));
        if (Th.LowFx) { top = want; Invalidate(); } else gl.Start();
        base.OnMouseWheel(e);
    }
    protected override void OnMouseUp(MouseEventArgs e) {
        int i = At(e.Y);
        if (i >= 0 && i < Items.Count) { sel = i; Invalidate(); if (SelectionChangeCommitted != null) SelectionChangeCommitted(this, EventArgs.Empty); }
        base.OnMouseUp(e);
    }
    protected override void Dispose(bool disposing) { if (disposing) gl.Dispose(); base.Dispose(disposing); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g);
        Th.Back(g, this);
        if (top > MaxTop) top = want = MaxTop;
        if (MaxTop > 0) {
            float th = Math.Max(30f, (float)Height * Height / (Items.Count * ItemH));
            using (var p = Th.Slash(Width - 7, (Height - th) * top / MaxTop, 3f, th, 3f)) using (var b = new SolidBrush(Th.Mix(Th.BgOf(this), Th.Muted, 0.55f))) g.FillPath(b, p);
        }
        int rw = MaxTop > 0 ? Width - 10 : Width;
        for (int i = (int)(top / ItemH); i < Items.Count; i++) {
            float y = i * ItemH - top; if (y > Height) break;
            RectangleF r = new RectangleF(0, y + 2, rw, ItemH - 4);
            bool s = (i == sel);
            if (s || i == hover) using (var p = Th.Slant(r)) using (var b = new SolidBrush(s ? Th.Card2 : Th.Mix(Th.Card, Th.Card2, 0.6f))) g.FillPath(b, p);
            if (s) using (var p = Th.Slash(r.X, r.Y, 4f, r.Height, Math.Min(10f, r.Height * 0.2f))) using (var b = Th.AccentBrush(r)) g.FillPath(b, p);
            using (var b = new SolidBrush(s ? Th.Text : Th.Mix(Th.Muted, Th.Text, 0.7f)))
                Th.DrawText(g, Items[i], Font, b, new RectangleF(18, y + 2, Width - 24, ItemH - 4), new StringFormat { LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap, Trimming = StringTrimming.EllipsisCharacter });
        }
    }
}

// Status dot. Active: green with a soft glow (Glow = true, the Home hero) that breathes slowly (4 s, +/-10 % alpha) while
// it can be seen; PulseOnce() plays one soft ring (scale 1 -> 1.6, fading, 400 ms) when the mode turns Active. One timer,
// stopped while hidden / minimised / in efficiency mode (CPU 0 when idle). Without Glow: a still dot.
public class StatusDot : Control {
    bool active; float pulseT0 = -1f; Timer tm = new Timer();
    public static bool Pulse = false;   // kept for older callers: the endless ring of earlier versions stays retired
    public bool Glow;                   // soft halo + breathing (the Home hero); the sidebar dot stays plain
    public float Dim = 8f;              // dot diameter
    public StatusDot() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
        Size = new Size(20, 20); tm.Interval = 40;
        tm.Tick += delegate {
            if (Th.LowFx || Th.Idle(this) || !active || (!Glow && pulseT0 < 0f)) { tm.Stop(); pulseT0 = -1f; Invalidate(); return; }
            if (pulseT0 >= 0f && MAnim.Now - pulseT0 > 420f) pulseT0 = -1f;
            Invalidate();
        };
        Th.Woke += delegate { Resume(); };
    }
    void Resume() { if (active && (Glow || pulseT0 >= 0f) && !Th.LowFx && !IsDisposed && !Th.Idle(this)) tm.Start(); }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); Resume(); }
    protected override void OnParentChanged(EventArgs e) { base.OnParentChanged(e); Resume(); }
    protected override void Dispose(bool disposing) { if (disposing) tm.Dispose(); base.Dispose(disposing); }
    public bool Active { get { return active; } set { active = value; if (active) Resume(); else { tm.Stop(); pulseT0 = -1f; } Invalidate(); } }
    public void PulseOnce() { if (!active || Th.LowFx) return; pulseT0 = MAnim.Now; Resume(); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        float cx = Width / 2f, cy = Height / 2f, r = Dim / 2f;
        if (active && Glow) {
            // soft halo (35 % at the centre) that breathes at a 4 s period
            float br = Th.LowFx ? 1f : 1f + 0.10f * (float)Math.Sin(MAnim.Now / 4000.0 * 2 * Math.PI);
            float hr = Math.Min(Math.Min(cx, cy), r * 2.6f);
            using (var gp = new GraphicsPath()) {
                gp.AddEllipse(cx - hr, cy - hr, hr * 2, hr * 2);
                using (var pb = new PathGradientBrush(gp)) {
                    pb.CenterColor = Color.FromArgb(Math.Min(255, (int)(90 * br)), Th.Ok);
                    pb.SurroundColors = new Color[] { Color.FromArgb(0, Th.Ok) };
                    g.FillPath(pb, gp);
                }
            }
        }
        if (active && pulseT0 >= 0f) {
            float p = MAnim.Clamp((MAnim.Now - pulseT0) / 400f), k = 1f + 0.6f * MAnim.Out(p) * 1.6f;
            float pr = Math.Min(Math.Min(cx, cy) - 1f, r * k);
            using (var pen = new Pen(Color.FromArgb((int)(170 * (1f - p)), Th.Ok), 1.6f)) g.DrawEllipse(pen, cx - pr, cy - pr, pr * 2, pr * 2);
        }
        using (var b = new SolidBrush(active ? Th.Ok : Th.Mix(Th.Muted, Th.BgOf(this), 0.25f))) g.FillEllipse(b, cx - r, cy - r, r * 2, r * 2);
    }
}

// A 1 px accent line that draws in from the left (Home hero while Active, 250 ms ease-out) and draws out again.
public class DrawLine : Control {
    float from, to = 0f, t0 = -1f; float cur; FrameTimer tm = new FrameTimer();
    public const float Ms = 250f;
    public DrawLine() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        SetStyle(ControlStyles.Selectable, false); TabStop = false; Height = 2;
        tm.Interval = Th.FrameMs; tm.Tick += delegate {
            float p = MAnim.Clamp((MAnim.Now - t0) / Ms); cur = from + (to - from) * MAnim.Out(p);
            if (p >= 1f) { tm.Stop(); t0 = -1f; } Invalidate();
        };
    }
    public bool Shown { get { return to > 0.5f; } }
    // Show(true) draws it in (animated when it can be seen), Show(false) takes it away.
    public void Show(bool on, bool animate) {
        float target = on ? 1f : 0f;
        if (target == to && t0 < 0f) return;
        to = target;
        if (!animate || Th.LowFx || Th.Idle(this)) { cur = to; tm.Stop(); t0 = -1f; Invalidate(); return; }
        from = cur; t0 = MAnim.Now; tm.Start();
    }
    protected override void Dispose(bool disposing) { if (disposing) tm.Dispose(); base.Dispose(disposing); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Color bg = Th.BgOf(this); Th.Back(g, this);
        using (var pen = new Pen(Th.Line)) g.DrawLine(pen, 0, Height - 1, Width, Height - 1);
        float w = Width * cur; if (w < 1f) return;
        using (var b = new LinearGradientBrush(new RectangleF(0, 0, Math.Max(2f, w), Height), Th.Ok, Th.Mix(Th.Ok, bg, 0.85f), 0f)) g.FillRectangle(b, 0, Height - 1, w, 1);
    }
}

// Three slanted bars fading out: the page-header mark.
public class TSlash : Control {
    public TSlash() { SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true); Size = new Size(26, 30); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        int[] al = { 255, 130, 55 };
        for (int i = 0; i < 3; i++) {
            using (var p = Th.Slash(2 + i * 7, 4, 3.6f, Height - 8, 5f)) {
                if (i == 0) Th.Glow(g, p, Th.Accent, 4, 0.5f);
                using (var b = new SolidBrush(Color.FromArgb(al[i], Th.Accent))) g.FillPath(b, p);
            }
        }
    }
}

public class TitleBar : Control {    public event EventHandler MinimizeClicked;
    public event EventHandler MaximizeClicked;   // maximise / restore (0.9.1: the window is resizable); double-click on the bar does the same
    public event EventHandler CloseClicked;
    int hot; float hMin, hMax, hClose; FrameTimer tm = new FrameTimer(); Font tf = Th.H(11f);
    Rectangle rMin, rMax, rClose;
    public bool ShowMaximize = true;   // false: a window that cannot be resized has no such button
    public TitleBar() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        Height = 44;
        tm.Interval = 15;
        tm.Tick += delegate { bool a = Th.Approach(ref hMin, hot == 1 ? 1f : 0f, 0.3f); a |= Th.Approach(ref hMax, hot == 3 ? 1f : 0f, 0.3f); a |= Th.Approach(ref hClose, hot == 2 ? 1f : 0f, 0.3f); Invalidate(); if (!a) tm.Stop(); };
    }
    public Rectangle MaximizeRect { get { return rMax; } }
    public Rectangle MinimizeRect { get { return rMin; } }
    public Rectangle CloseRect { get { return rClose; } }
    void PlaceButtons() {
        rClose = new Rectangle(Width - 46, 0, 46, Height);
        rMax = ShowMaximize ? new Rectangle(Width - 92, 0, 46, Height) : Rectangle.Empty;
        rMin = new Rectangle(Width - (ShowMaximize ? 138 : 92), 0, 46, Height);
    }
    protected override void OnResize(EventArgs e) { base.OnResize(e); PlaceButtons(); }
    // the title bar lives in the main window: watch it so UI timers pause when it is hidden / minimised
    protected override void OnHandleCreated(EventArgs e) {
        base.OnHandleCreated(e); Th.WatchMain(FindForm());
        var sf = FindForm() as SizableForm; if (sf != null) sf.Chrome += delegate { Invalidate(); };   // the glyph follows maximised / normal
        PlaceButtons();
    }
    bool IsMax { get { var sf = FindForm() as SizableForm; return sf != null && sf.Maximised; } }
    protected override void OnMouseMove(MouseEventArgs e) {
        int h = rClose.Contains(e.Location) ? 2 : (rMax.Contains(e.Location) ? 3 : (rMin.Contains(e.Location) ? 1 : 0));
        if (h != hot) { hot = h; tm.Start(); }
        base.OnMouseMove(e);
    }
    protected override void OnMouseLeave(EventArgs e) { hot = 0; tm.Start(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) {
        if (e.Button == MouseButtons.Left && !rClose.Contains(e.Location) && !rMin.Contains(e.Location) && !rMax.Contains(e.Location)) {
            Form f = FindForm();
            if (f != null) {
                var sf = f as SizableForm;
                if (e.Clicks == 2 && sf != null && ShowMaximize) { if (MaximizeClicked != null) MaximizeClicked(this, EventArgs.Empty); }   // double-click = maximise / restore
                else if (sf == null || (!sf.Simulated && !sf.FullScreen)) Win.Drag(f.Handle);   // (dragging a maximised window brings it back, snapping works: the system's own loop)
            }
        }
        base.OnMouseDown(e);
    }
    protected override void OnMouseUp(MouseEventArgs e) {
        if (e.Button == MouseButtons.Left) {
            if (rClose.Contains(e.Location) && CloseClicked != null) CloseClicked(this, EventArgs.Empty);
            else if (rMax.Contains(e.Location) && MaximizeClicked != null) MaximizeClicked(this, EventArgs.Empty);
            else if (rMin.Contains(e.Location) && MinimizeClicked != null) MinimizeClicked(this, EventArgs.Empty);
        }
        base.OnMouseUp(e);
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g);
        // the bar goes with the side bar when it has its own colours, else with a background gradient
        Form host = FindForm();
        AreaFill fill = Areas.Side != null ? Areas.Side : (Areas.SideOwn ? null : Areas.Bg);
        if (fill == null) g.Clear(Th.Side);
        else using (var b = fill.Make(new RectangleF(0, 0, Width, fill == Areas.Side || host == null ? Height : host.ClientSize.Height))) g.FillRectangle(b, ClientRectangle);
        using (var pen = new Pen(Th.Line)) g.DrawLine(pen, 0, Height - 1, Width, Height - 1);
        // the wordmark (F mark + "FastConfig", assets\brand) at 1:1 so it stays pixel sharp; the drawn logo + name without it
        if (Th.Wordmark != null && Th.Side.GetBrightness() < 0.5f && Th.SideText.GetBrightness() > 0.5f) g.DrawImage(Th.Wordmark, new Rectangle(18, (Height - Th.Wordmark.Height) / 2, Th.Wordmark.Width, Th.Wordmark.Height));
        else {
            Th.DrawLogo(g, 18, 11, 22, true);
            using (var b = new SolidBrush(Th.SideText)) g.DrawString("FastConfig", tf, b, new RectangleF(50, 0, 300, Height), new StringFormat { LineAlignment = StringAlignment.Center });
        }
        if (hMin > 0.01f) using (var b = new SolidBrush(Color.FromArgb((int)(255 * Math.Min(1f, hMin)), Th.Card2))) g.FillRectangle(b, rMin);
        if (hClose > 0.01f) using (var b = new SolidBrush(Color.FromArgb((int)(255 * Math.Min(1f, hClose)), Th.Bad))) g.FillRectangle(b, rClose);
        if (hMax > 0.01f && !rMax.IsEmpty) using (var b = new SolidBrush(Color.FromArgb((int)(255 * Math.Min(1f, hMax)), Th.Card2))) g.FillRectangle(b, rMax);
        if (!rMax.IsEmpty) {   // maximise: one square; restore: two squares, the front one with a gap
            using (var pen = new Pen(Th.Mix(Th.SideMuted, Th.SideText, hMax), 1f)) {
                float cx = rMax.X + 23.5f, cy = Height / 2 + 0.5f;   // half pixels: a 1 px line stays sharp
                if (IsMax) { g.DrawRectangle(pen, cx - 5f, cy - 2f, 7f, 7f); g.DrawLines(pen, new PointF[] { new PointF(cx - 2f, cy - 2f), new PointF(cx - 2f, cy - 5f), new PointF(cx + 5f, cy - 5f), new PointF(cx + 5f, cy + 2f), new PointF(cx + 2f, cy + 2f) }); }
                else g.DrawRectangle(pen, cx - 5f, cy - 5f, 10f, 10f);
            }
        }
        using (var pen = new Pen(Th.Mix(Th.SideMuted, Th.SideText, hMin), 1.3f)) g.DrawLine(pen, rMin.X + 17, Height / 2, rMin.X + 29, Height / 2);
        using (var pen = new Pen(Th.Mix(Th.SideMuted, Color.White, hClose), 1.3f)) {
            int cx = rClose.X + 23, cy = Height / 2;
            g.DrawLine(pen, cx - 5, cy - 5, cx + 5, cy + 5); g.DrawLine(pen, cx - 5, cy + 5, cx + 5, cy - 5);
        }
    }
}

// In-window notice (bottom centre of the page): the same slanted card as the on-screen notices (NoticeCard). A slanted
// edge sweeps it in (like Activate), it stays ~4 s, the same edge sweeps it away. Click-through.
public class Toast : Control {
    string title = "", sub = ""; int kind; float p, t0; int phase; FrameTimer tm = new FrameTimer();
    const float InMs = 380f, HoldMs = 4200f, OutMs = 280f;
    public Toast() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
        Visible = false; Height = 56;
        tm.Interval = 15;
        tm.Tick += delegate {
            float el = MAnim.Now - t0;
            if (phase == 1) { p = Th.LowFx ? 1f : Ease.Sweep(el / InMs); if (p >= 1f) { phase = 2; t0 = MAnim.Now; Shape(); Invalidate(); } else { Shape(); Invalidate(); } }
            else if (phase == 2) { if (el > HoldMs) { phase = 3; t0 = MAnim.Now; p = 0f; } }
            else if (phase == 3) { p = Th.LowFx ? 1f : Ease.Sweep(el / OutMs); if (p >= 1f) { phase = 0; Visible = false; tm.Stop(); } else { Shape(); Invalidate(); } }
            if (phase != 0) Place();
        };
    }
    public string Title { get { return title; } }
    public string Sub { get { return sub; } }
    public int Kind { get { return kind; } }
    void Place() {
        if (Parent == null) return;
        int x = (Parent.ClientSize.Width - Width) / 2, y = Parent.ClientSize.Height - Height - 22;
        if (Left != x || Top != y) Location = new Point(x, y);
    }
    // The window region is the slanted card as far as the sweep has uncovered it: nothing behind it needs transparency.
    void Shape() {
        float s = NoticeCard.Skew(Height), s2 = s * 2f, x = -s2 + (Width + 2 * s2) * MAnim.Clamp(phase == 3 ? 1f - p : (phase == 1 ? p : 1f));
        using (var card = new GraphicsPath()) {
            card.AddPolygon(new PointF[] { new PointF(s, 0), new PointF(Width, 0), new PointF(Width - s, Height), new PointF(0, Height) });
            var rg = new Region(card);
            if (phase != 2) using (var cut = new GraphicsPath()) {
                float a = phase == 3 ? x : -s2 - 2, b = phase == 3 ? Width + s2 : x;
                cut.AddPolygon(new PointF[] { new PointF(a + s2, 0), new PointF(b + s2, 0), new PointF(b, Height), new PointF(a, Height) });
                rg.Intersect(cut);
            }
            var old = Region; Region = rg; if (old != null) old.Dispose();
        }
    }
    // Click-through: the toast covers the bottom of the page for a few seconds; it must never eat clicks on the controls below.
    protected override void WndProc(ref Message m) {
        if (m.Msg == 0x84) { m.Result = (IntPtr)(-1); return; }   // WM_NCHITTEST -> HTTRANSPARENT
        base.WndProc(ref m);
    }
    // "Crosshair added. Heart it to pin it." -> title + secondary line ("A: b" too). Short messages stay on one line.
    public static void Split(string m, out string t, out string s) {
        m = (m ?? "").Trim(); t = m; s = "";
        int i = m.IndexOf(". "); int j = m.IndexOf(": ");
        int k = (i > 0 && (j < 0 || i < j)) ? i : j;
        if (k > 0 && k < m.Length - 2) { t = m.Substring(0, k).TrimEnd(); s =m.Substring(k + 2).Trim(); if (s.EndsWith(".") && s.IndexOf(". ") < 0) s = s.Substring(0, s.Length - 1); }
        else if (t.EndsWith(".") && t.IndexOf(". ") < 0) t = t.Substring(0, t.Length - 1);
    }
    public void Notify(string m) { Notify(m, 0); }
    // Jumps to fully shown (design shots, tests).
    public void Snap() { if (phase == 0) return; phase = 2; p = 1f; t0 = MAnim.Now; Shape(); Place(); Invalidate(); }
    public void Notify(string m, int k) {
        if (Parent == null) return;
        Split(m, out title, out sub); kind = k;
        // a long title has no second line to fall back on: it becomes the wrapped body
        if (sub.Length == 0 && TextRenderer.MeasureText(title, NoticeCard.TitleFont).Width > NoticeCard.MaxW - 90) { sub = title; title = "FastConfig"; }
        Size sz = NoticeCard.Measure(title, sub);
        Size = new Size(Math.Max(240, sz.Width), sz.Height);
        BackColor = NoticeCard.Surface.A == 255 ? NoticeCard.Surface : Color.FromArgb(255, NoticeCard.Surface);
        p = 0f; phase = 1; t0 = MAnim.Now; Shape(); Visible = true; BringToFront(); Place(); tm.Start(); Invalidate();
    }
    protected override void Dispose(bool disposing) { if (disposing) tm.Dispose(); base.Dispose(disposing); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; g.Clear(BackColor);
        var r = new RectangleF(0, 0, Width, Height);
        NoticeCard.Draw(g, r, kind == 1 ? "check" : (kind == 2 ? "warn" : "info"), title, sub, 0, 1f);
        if (phase == 1 || phase == 3) NoticeCard.SweepEdge(g, r, p, phase == 3, NoticeCard.BlockColor(kind == 2 ? "warn" : "info", 0));
    }
}

// Main window for -Shots and test harnesses: far off-screen, no taskbar button, never activated (never steals focus
// from a game). DrawToBitmap still works.
public class HeadlessForm : SizableForm {
    public HeadlessForm() { StartPosition = FormStartPosition.Manual; Location = new Point(-32000, -32000); ShowInTaskbar = false; Simulated = true; }   // Simulated: maximise / full screen only compute bounds, off-screen
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override void SetVisibleCore(bool value) { base.SetVisibleCore(value); if (value && Location.X > -30000) Location = new Point(-32000, -32000); }
    public new void Activate() { }
}

public class ApplyOverlay : Form {
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); TestShade.Cloak(Handle); }
    string title = ""; string[] steps = new string[0]; int[] st = new int[0];
    float spin, prog, shown, pop; bool closing, done, doneOk; FrameTimer tm = new FrameTimer();   // frame clock: same speed whatever the timer resolution
    Font fTitle = Th.H(13f), fRow = Th.Semi(10f);
    public ApplyOverlay() {
        FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual;
        BackColor = Th.Card; DoubleBuffered = true; Opacity = 0;
        tm.Interval = Th.FrameMs; tm.Tick += OnTick;
    }
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override void OnResize(EventArgs e) {
        base.OnResize(e);
        using (var p = Th.Cut(new RectangleF(0, 0, Width, Height), 18)) Region = new Region(p);
    }
    void OnTick(object s, EventArgs e) {
        float k = FrameClock.StepMs / 15.6f;   // the steps are per 15.6 ms: scaled to the real time of this frame
        spin = (spin + 9f * k) % 360f;
        if (closing) { shown -= 0.12f * k; if (shown <= 0f) { tm.Stop(); Close(); return; } }
        else if (shown < 1f) shown = Math.Min(1f, shown + 0.14f * k);
        Opacity = Math.Max(0.0, Math.Min(1.0, shown));
        float target = 0;
        for (int i = 0; i < st.Length; i++) if (st[i] >= 2) target++;
        target = st.Length == 0 ? 0 : target / st.Length;
        if (done) target = 1;
        Th.Approach(ref prog, target, 0.2f);
        Th.Approach(ref pop, done ? 1f : 0f, 0.2f);
        Invalidate();
    }
    public void Pump(int ms) {
        var sw = Stopwatch.StartNew();
        while (sw.ElapsedMilliseconds < ms) { Application.DoEvents(); System.Threading.Thread.Sleep(8); }
    }
    public void Begin(Form owner, string t, string[] s) {
        title = t; steps = s; st = new int[s.Length];
        ClientSize = new Size(420, 96 + s.Length * 34 + 30);
        Rectangle b = owner.Visible ? owner.Bounds : Screen.PrimaryScreen.WorkingArea;
        Location = new Point(b.X + (b.Width - Width) / 2, b.Y + (b.Height - Height) / 2);
        if (owner.Visible) Owner = owner; else TopMost = true;
        tm.Start(); Show();
        while (shown < 1f) Pump(15);
    }
    public void SetState(int i, int s) { if (i >= 0 && i < st.Length) { st[i] = s; Invalidate(); } }
    public void Finish(string t, bool ok) {
        title = t; done = true; doneOk = ok; Invalidate();
        Pump(400);
        closing = true;
        while (Visible && shown > 0f) Pump(15);
        if (!IsDisposed) Close();
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); g.Clear(Th.Card);
        using (var path = Th.Cut(new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f), 18)) using (var pen = new Pen(Th.Line)) g.DrawPath(pen, path);
        using (var path = Th.Slash(18, 0, 60f, 5f, 3f)) using (var b = Th.AccentBrush(new RectangleF(18, 0, 60f, 5f))) g.FillPath(b, path);
        if (Th.GlassOn) Glass.Edge(g, new RectangleF(0.5f, 0.5f, Width - 1, Height - 1), 14, 1f);
        Color tc = done ? (doneOk ? Th.AccLine : Th.Bad) : Th.Text;
        using (var b = new SolidBrush(tc)) g.DrawString(title, fTitle, b, 24, 22);
        for (int i = 0; i < steps.Length; i++) {
            int y = 70 + i * 34;
            RectangleF ic = new RectangleF(24, y, 22, 22);
            switch (st[i]) {
                case 0: using (var p = Th.Slant(new RectangleF(ic.X, ic.Y + 3, 22, 16))) using (var pen = new Pen(Th.Line, 2f)) g.DrawPath(pen, p); break;
                case 1: using (var pen = new Pen(Th.AccLine, 2.4f)) { pen.StartCap = LineCap.Round; pen.EndCap = LineCap.Round; g.DrawArc(pen, ic.X + 2, ic.Y + 2, 18, 18, spin, 250); } break;
                case 2:
                    using (var p = Th.Slant(new RectangleF(ic.X - 1, ic.Y, 25, 22))) using (var b = new SolidBrush(Th.Ok)) g.FillPath(b, p);
                    using (var pen = new Pen(Th.Ink, 2.2f)) { pen.StartCap = LineCap.Round; pen.EndCap = LineCap.Round; pen.LineJoin = LineJoin.Round;
                        g.DrawLines(pen, new PointF[] { new PointF(ic.X + 6, ic.Y + 11.5f), new PointF(ic.X + 9.8f, ic.Y + 15), new PointF(ic.X + 16, ic.Y + 7.5f) }); }
                    break;
                case 3: using (var pen = new Pen(Th.Muted, 2f)) g.DrawLine(pen, ic.X + 6, ic.Y + 11, ic.X + 16, ic.Y + 11); break;
                default:
                    using (var p = Th.Slant(new RectangleF(ic.X - 1, ic.Y, 25, 22))) using (var b = new SolidBrush(Th.Bad)) g.FillPath(b, p);
                    using (var pen = new Pen(Color.White, 2.2f)) { pen.StartCap = LineCap.Round; pen.EndCap = LineCap.Round;
                        g.DrawLine(pen, ic.X + 7, ic.Y + 7, ic.X + 15, ic.Y + 15); g.DrawLine(pen, ic.X + 15, ic.Y + 7, ic.X + 7, ic.Y + 15); }
                    break;
            }
            using (var b = new SolidBrush(st[i] == 0 || st[i] == 3 ? Th.Muted : Th.Text)) g.DrawString(steps[i], fRow, b, 58, y + 2);
        }
        float by = Height - 24; float bw = Width - 48;
        using (var p = Th.Slash(24, by, bw - 3, 5, 3)) using (var b = new SolidBrush(Th.Line)) g.FillPath(b, p);
        if (prog > 0.01f) using (var p = Th.Slash(24, by, bw * prog - 3, 5, 3)) using (var b = done && !doneOk ? new SolidBrush(Th.Bad) : Th.AccentBrush(new RectangleF(24, by, bw, 5))) g.FillPath(b, p);
    }
}

// The app's dialog window (Dlg.Prompt, Dlg2.Choice): 12 px rounded card with a hairline rim and the system drop shadow;
// while it is open a 40 % black layer dims the window behind it (DimLayer). Layout rules (docs\REVIEW-v1-beauty.md 8):
// 24 px padding, title SemiBold 13 pt, body Regular 10 pt at 70 % white, buttons 36 px with a verb, never "OK".
public class ThemedDialog : Form {
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); TestShade.Cloak(Handle); }
    public const int Pad = 24, BtnH = 36, Corner = 18;
    FrameTimer sweep; float t0;
    public ThemedDialog() {
        FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; KeyPreview = true;
        BackColor = Th.Card; Font = Th.F(9.5f, FontStyle.Regular); DoubleBuffered = true;
        KeyDown += delegate(object s, KeyEventArgs e) { if (e.KeyCode == Keys.Escape) DialogResult = DialogResult.Cancel; };
    }
    protected override CreateParams CreateParams { get { var cp = base.CreateParams; cp.ClassStyle |= 0x20000; return cp; } }   // CS_DROPSHADOW
    protected override void OnResize(EventArgs e) {
        base.OnResize(e);
        if (sweep == null) Shape(1f);
        Invalidate();
    }
    // The window is the cut card, uncovered from the left by a slanted edge while it opens (the Activate sweep).
    void Shape(float p) {
        using (var card = Th.Cut(new RectangleF(0, 0, Width, Height), Corner)) {
            var rg = new Region(card);
            if (p < 1f) using (var cut = new GraphicsPath()) {
                float k = Height * 0.2f, x = (Width + k) * p;
                cut.AddPolygon(new PointF[] { new PointF(-k, 0), new PointF(x, 0), new PointF(x - k, Height), new PointF(-k - k, Height) });
                rg.Intersect(cut);
            }
            var old = Region; Region = rg; if (old != null) old.Dispose();
        }
    }
    protected override void OnLoad(EventArgs e) {
        base.OnLoad(e);
        if (Th.LowFx || Location.X < -30000) return;
        sweep = new FrameTimer(); sweep.Interval = 15; t0 = -1f;
        sweep.Tick += delegate {
            try {
                if (t0 < 0f) t0 = MAnim.Now;
                float p = (MAnim.Now - t0) / 300f; Shape(Ease.Sweep(p));
                if (p >= 1f) EndSweep();
            } catch (Exception) { EndSweep(); throw; }   // a failed frame never leaves the card cut to a sliver
        };
        Shape(0.02f); sweep.Start();
        // the sweep runs on the frame clock: if that clock is late or stopped, the card must still show whole
        sweepGuard = new System.Windows.Forms.Timer(); sweepGuard.Interval = 900;
        // a sweep that began late (busy UI thread) is not cut short: only a clock that never started, or is stuck, is
        sweepGuard.Tick += delegate { sweepGuard.Stop(); if (sweep != null && t0 >= 0f && MAnim.Now - t0 < 300f) { sweepGuard.Interval = 400; sweepGuard.Start(); return; } EndSweep(); };
        sweepGuard.Start();
    }
    System.Windows.Forms.Timer sweepGuard;
    void EndSweep() {
        if (sweep != null) { try { sweep.Stop(); sweep.Dispose(); } catch (Exception) { } sweep = null; }
        if (sweepGuard != null) { try { sweepGuard.Stop(); } catch (Exception) { } }
        if (!IsDisposed) Shape(1f);
    }
    // Always on a screen, in front, and active: a modal dialog nobody can see leaves the window behind it blocked.
    protected override void OnShown(EventArgs e) {
        base.OnShown(e);
        try {
            if (Left > -10000) {
                bool seen = false; Rectangle mid = new Rectangle(Left + Width / 2 - 20, Top + Height / 2 - 20, 40, 40);
                foreach (Screen s in Screen.AllScreens) if (s.WorkingArea.IntersectsWith(mid)) seen = true;
                if (!seen) { Rectangle wa = Screen.PrimaryScreen.WorkingArea; Location = new Point(wa.Left + (wa.Width - Width) / 2, wa.Top + (wa.Height - Height) / 2); }
            }
            Activate();
        } catch (Exception) { }
    }
    protected override void Dispose(bool disposing) {
        if (disposing) {
            if (sweep != null) { sweep.Dispose(); sweep = null; }
            if (sweepGuard != null) { sweepGuard.Dispose(); sweepGuard = null; }
        }
        base.Dispose(disposing);
    }
    protected override void OnPaint(PaintEventArgs e) {
        base.OnPaint(e);
        Graphics g = e.Graphics; Th.Hq(g);
        using (var p = Th.Cut(new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f), Corner)) using (var pen = new Pen(Th.Mix(Th.Line, Th.Text, 0.12f))) g.DrawPath(pen, p);
        using (var p = Th.Slash(Pad - 6, 0, 56f, 5f, 3f)) using (var b = Th.AccentBrush(new RectangleF(Pad - 6, 0, 56f, 5f))) g.FillPath(b, p);
    }
    // For windows built from script with their content at the top: adds the app's own header (title + close) above it.
    public void Frame(string title) {
        const int Head = 52;
        SuspendLayout();
        foreach (Control c in Controls) c.Top += Head;
        ClientSize = new Size(ClientSize.Width, ClientSize.Height + Head);
        Text = title;
        var t = new Label(); t.Text = title; t.Font = TitleFont; t.ForeColor = Th.Text; t.BackColor = BackColor; t.UseMnemonic = false; t.SetBounds(16, 18, ClientSize.Width - 80, 28); Controls.Add(t);
        t.MouseDown += delegate(object s, MouseEventArgs e) { if (e.Button == MouseButtons.Left) Win.Drag(Handle); };
        var x = new TButton(); x.Text = "\u00d7"; x.SetBounds(ClientSize.Width - 52, 14, 38, 32); x.Click += delegate { DialogResult = DialogResult.Cancel; Close(); }; Controls.Add(x);
        MouseDown += delegate(object s, MouseEventArgs e) { if (e.Button == MouseButtons.Left && e.Y < Head) Win.Drag(Handle); };
        ResumeLayout();
    }
    public static Font TitleFont { get { return Th.H(13f); } }
    public static Font BodyFont { get { return Th.Reg(10f); } }
    public static Color BodyColor { get { return Th.Mix(Th.Card, Th.Text, 0.70f); } }
    public static int ButtonWidth(string text, Font f) { return Math.Max(96, TextRenderer.MeasureText(text, f).Width + 32); }
    // Shown modal over 'owner' (dimmed), or centred on the screen when there is no visible owner.
    public DialogResult ShowOver(Form owner) {
        bool hasOwner = owner != null && owner.Visible && owner.WindowState != FormWindowState.Minimized;
        StartPosition = hasOwner ? FormStartPosition.CenterParent : FormStartPosition.CenterScreen;
        if (!hasOwner) TopMost = true;
        DimLayer dim = null; FormClosedEventHandler gone = null; EventHandler recentre = null;
        try {
            if (hasOwner && owner.Left > -10000 && !Th.LowFx) {
                try { dim = new DimLayer(); dim.Cover(owner); }
                catch (Exception ex) { UiWatch.Log("WARN", "Dialog dim layer failed: " + ex.Message); if (dim != null) { try { dim.Dispose(); } catch (Exception) { } dim = null; } }   // the dialog still opens
            }
            // the window under a modal dialog closing (Quit from the tray): the dialog goes with it, nothing is left blocked
            if (hasOwner) { gone = delegate { try { DialogResult = DialogResult.Cancel; } catch (Exception) { } }; owner.FormClosed += gone; }
            // the window under the dialog moved or was resized (Win + arrow, snap, maximise): the dialog stays in the middle of it
            if (hasOwner) { recentre = delegate { try { if (Visible && !IsDisposed && owner != null && !owner.IsDisposed && owner.Left > -10000) Location = new Point(owner.Left + (owner.Width - Width) / 2, owner.Top + (owner.Height - Height) / 2); } catch (Exception) { } }; owner.Resize += recentre; owner.Move += recentre; }
            return hasOwner ? ShowDialog(owner) : ShowDialog();
        } finally {
            if (recentre != null) { try { owner.Resize -= recentre; owner.Move -= recentre; } catch (Exception) { } }
            if (gone != null) { try { owner.FormClosed -= gone; } catch (Exception) { } }
            if (dim != null) { try { dim.Close(); dim.Dispose(); } catch (Exception) { } }
        }
    }
}

// 40 % black over the main window while a dialog is open (layered, click-through, never activated).
public class DimLayer : Form {
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); TestShade.Cloak(Handle); }
    public DimLayer() {
        FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual;
        BackColor = Color.Black; Opacity = 0.40;
    }
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams { get { var cp = base.CreateParams; cp.ExStyle |= 0x80000 | 0x20 | 0x80 | 0x08000000; return cp; } }
    EventHandler follow; Form covered;
    public void Cover(Form owner) {
        Bounds = owner.Bounds; Owner = owner;
        // the window under a dialog moved or resized (Win + arrow, a snap, another monitor): the layer follows it
        covered = owner; follow = delegate { try { if (!IsDisposed && covered != null && !covered.IsDisposed) Bounds = covered.Bounds; } catch (Exception) { } };
        owner.Move += follow; owner.Resize += follow;
        Show();
    }
    protected override void OnFormClosed(FormClosedEventArgs e) {
        if (covered != null && follow != null) { try { covered.Move -= follow; covered.Resize -= follow; } catch (Exception) { } }
        covered = null; follow = null;
        base.OnFormClosed(e);
    }
}

// The app's colour picker (instead of the Windows one): saturation / brightness square, hue strip, hex code, presets.
// forAccent: the readability safeguard is applied and shown, with a Reset to the app's lime.
// One of the app's main colours: a slanted swatch with its name under it; click (or Enter / Space) to change it.
public class ColorSwatch : Control {
    Color val = Color.Black; bool over;
    public bool Inline;   // Settings: a small square with its name beside it, instead of the slanted chip over its name
    public int PreferredWidth { get { return 28 + 8 + TextRenderer.MeasureText(Text, Th.Reg(9.5f), Size.Empty, TextFormatFlags.NoPadding).Width + 2; } }
    public Color Value { get { return val; } set { if (val != value) { val = value; Invalidate(); } } }
    public ColorSwatch() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.Selectable, true);
        SetStyle(ControlStyles.StandardDoubleClick, false);
        Cursor = Cursors.Hand; Size = new Size(88, 62);
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        if (Inline) {
            var sq = new RectangleF(1, (Height - 26) / 2f, 26, 26);
            using (var b = new SolidBrush(val)) g.FillRectangle(b, sq);
            using (var pen = new Pen(over || (Focused && ShowFocusCues) ? Th.Text : Th.Mix(Th.Bg, Th.Text, 0.3f), over || (Focused && ShowFocusCues) ? 2f : 1f)) g.DrawRectangle(pen, sq.X, sq.Y, sq.Width, sq.Height);
            TextRenderer.DrawText(g, Text, Th.Reg(9.5f), new Rectangle(36, 0, Width - 36, Height), Th.Text, TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding);
            return;
        }
        var pts = new PointF[] { new PointF(10, 2), new PointF(Width - 2, 2), new PointF(Width - 10, 38), new PointF(2, 38) };
        using (var b = new SolidBrush(val)) g.FillPolygon(b, pts);
        using (var pen = new Pen(over || Focused ? Th.Text : Th.Mix(Th.Bg, Th.Text, 0.35f), over || Focused ? 2f : 1f)) g.DrawPolygon(pen, pts);
        TextRenderer.DrawText(g, Text, Th.Reg(9f), new Rectangle(0, 42, Width, 20), Th.Text, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding);
    }
    protected override void OnMouseEnter(EventArgs e) { over = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { over = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
    protected override bool IsInputKey(Keys k) { return k == Keys.Enter || k == Keys.Space || base.IsInputKey(k); }
    protected override void OnKeyUp(KeyEventArgs e) { if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space) OnClick(EventArgs.Empty); base.OnKeyUp(e); }
}

public class ColorPick : ThemedDialog {
    float hue, sat, val; readonly bool accent; int dragging; bool typing;
    readonly TInput hex = new TInput(); readonly Color[] presets; Bitmap square; float squareHue = -1f;
    static readonly Rectangle Sq = new Rectangle(24, 62, 252, 180), Hs = new Rectangle(24, 254, 252, 18), Pv = new Rectangle(296, 62, 140, 40);
    public static readonly Color Lime = Color.FromArgb(184, 221, 60);
    public Color Value { get { return FromHsv(hue, sat, val); } set { ToHsv(value); Sync(); } }
    public Color Result { get { return accent ? Th.ReadableAccent(Value) : Value; } }
    public static Color FromHsv(float h, float s, float v) {
        float c = v * s, x = c * (1 - Math.Abs((h / 60f) % 2 - 1)), m = v - c, r = 0, g = 0, b = 0;
        if (h < 60) { r = c; g = x; } else if (h < 120) { r = x; g = c; } else if (h < 180) { g = c; b = x; }
        else if (h < 240) { g = x; b = c; } else if (h < 300) { r = x; b = c; } else { r = c; b = x; }
        return Color.FromArgb((int)Math.Round((r + m) * 255), (int)Math.Round((g + m) * 255), (int)Math.Round((b + m) * 255));
    }
    void ToHsv(Color c) {
        int max = Math.Max(c.R, Math.Max(c.G, c.B)), min = Math.Min(c.R, Math.Min(c.G, c.B));
        hue = c.GetHue(); sat = max == 0 ? 0 : (max - min) / (float)max; val = max / 255f;
    }
    public ColorPick(Color start, Color[] swatches, bool forAccent) {
        accent = forAccent; presets = swatches ?? new Color[0];
        ClientSize = new Size(460, 372);
        var t = new Label(); t.Text = forAccent ? global::L.T("Accent colour") : global::L.T("Pick a colour"); t.Font = TitleFont; t.ForeColor = Th.Text; t.BackColor = Th.Card; t.SetBounds(Pad, 20, 300, 28); Controls.Add(t);
        hex.SetBounds(296, 150, 140, 34); hex.MaxLength = 7; Controls.Add(hex);
        hex.TextChanged += delegate {
            if (typing) return; Color c;
            if (TryHex(hex.Text, out c)) { ToHsv(c); Invalidate(); Tell(); }
        };
        var use = new TButton(); use.Text = global::L.T("Use colour"); use.Primary = true; use.SetBounds(316, 316, 120, BtnH); use.Click += delegate { DialogResult = DialogResult.OK; }; Controls.Add(use);
        var no = new TButton(); no.Text = global::L.T("Cancel"); no.SetBounds(212, 316, 96, BtnH); no.Click += delegate { DialogResult = DialogResult.Cancel; }; Controls.Add(no);
        if (forAccent) { var rs = new TButton(); rs.Text = global::L.T("Reset to lime"); rs.SetBounds(24, 316, 130, BtnH); rs.Click += delegate { Value = Lime; }; Controls.Add(rs); }
        Value = start;
    }
    public static bool TryHex(string s, out Color c) {
        c = Color.Empty; s = (s ?? "").Trim().TrimStart('#'); int v;
        if (s.Length != 6 || !int.TryParse(s, System.Globalization.NumberStyles.HexNumber, System.Globalization.CultureInfo.InvariantCulture, out v)) return false;
        c = Color.FromArgb(255, (v >> 16) & 255, (v >> 8) & 255, v & 255); return true;
    }
    public static string Hex(Color c) { return string.Format("#{0:X2}{1:X2}{2:X2}", c.R, c.G, c.B); }
    void Sync() { typing = true; hex.Text = Hex(Value); typing = false; Invalidate(); Tell(); }
    // live preview while the colour is being chosen
    public Action<Color> Changed; Color told;
    // A throwing preview callback is logged and dropped: it never reaches the message loop of the modal dialog.
    void Tell() {
        if (Changed == null || Result.ToArgb() == told.ToArgb()) return;
        told = Result;
        try { Changed(told); } catch (Exception ex) { UiWatch.Log("WARN", "Colour picker preview failed: " + ex.GetType().Name + ": " + ex.Message); }
    }
    Rectangle Swatch(int i) { return new Rectangle(24 + i * 34, 282, 30, 20); }
    void Drag(Point p) {
        if (dragging == 1) { sat = MAnim.Clamp((p.X - Sq.X) / (float)(Sq.Width - 1)); val = 1f - MAnim.Clamp((p.Y - Sq.Y) / (float)(Sq.Height - 1)); Sync(); }
        else if (dragging == 2) { hue = 359.9f * MAnim.Clamp((p.X - Hs.X) / (float)(Hs.Width - 1)); Sync(); }
    }
    protected override void OnMouseDown(MouseEventArgs e) {
        if (Sq.Contains(e.Location)) dragging = 1; else if (Hs.Contains(e.Location)) dragging = 2;
        else { for (int i = 0; i < presets.Length; i++) if (Swatch(i).Contains(e.Location)) { Value = presets[i]; return; } if (e.Y < 52) Win.Drag(Handle); }
        Drag(e.Location); base.OnMouseDown(e);
    }
    protected override void OnMouseMove(MouseEventArgs e) {
        if (dragging != 0 && (e.Button & MouseButtons.Left) == 0 && (Control.MouseButtons & MouseButtons.Left) == 0) dragging = 0;   // the button went up elsewhere: stop following the mouse
        Drag(e.Location); base.OnMouseMove(e);
    }
    protected override void OnMouseUp(MouseEventArgs e) { dragging = 0; base.OnMouseUp(e); }
    protected override void OnMouseCaptureChanged(EventArgs e) { if (!Capture) dragging = 0; base.OnMouseCaptureChanged(e); }
    protected override void Dispose(bool disposing) { if (disposing && square != null) { square.Dispose(); square = null; } base.Dispose(disposing); }
    protected override void OnPaint(PaintEventArgs e) {
        base.OnPaint(e);
        Graphics g = e.Graphics; Th.Hq(g);
        if (square == null) square = new Bitmap(Sq.Width, Sq.Height);
        if (Math.Abs(squareHue - hue) > 0.5f) {
            squareHue = hue;
            using (var sg = Graphics.FromImage(square)) {
                var all = new Rectangle(0, 0, Sq.Width, Sq.Height);
                using (var b = new LinearGradientBrush(all, Color.White, FromHsv(hue, 1, 1), 0f)) sg.FillRectangle(b, all);
                using (var b = new LinearGradientBrush(new Rectangle(0, -1, Sq.Width, Sq.Height + 2), Color.FromArgb(0, 0, 0, 0), Color.Black, 90f)) sg.FillRectangle(b, all);
            }
        }
        var st = g.Save();
        using (var p = Th.Cut(Sq, 14)) { g.SetClip(p); g.DrawImageUnscaled(square, Sq.Location); }
        g.Restore(st);
        st = g.Save();
        using (var p = Th.Slant(Hs)) g.SetClip(p);
        for (int i = 0; i < Hs.Width; i++) using (var pen = new Pen(FromHsv(359.9f * i / (Hs.Width - 1), 1, 1))) g.DrawLine(pen, Hs.X + i, Hs.Y, Hs.X + i, Hs.Bottom);
        g.Restore(st);
        float mx = Sq.X + sat * (Sq.Width - 1), my = Sq.Y + (1 - val) * (Sq.Height - 1);
        using (var pen = new Pen(Color.Black, 3f)) g.DrawRectangle(pen, mx - 5, my - 5, 10, 10);
        using (var pen = new Pen(Color.White, 1.5f)) g.DrawRectangle(pen, mx - 5, my - 5, 10, 10);
        float hx = Hs.X + hue / 359.9f * (Hs.Width - 1);
        using (var p = Th.Slash(hx - 5, Hs.Y - 3, 6, Hs.Height + 6, 4f)) { using (var b = new SolidBrush(Color.White)) g.FillPath(b, p); using (var pen = new Pen(Color.Black)) g.DrawPath(pen, p); }
        for (int i = 0; i < presets.Length; i++) using (var p = Th.Slant(Swatch(i))) using (var b = new SolidBrush(presets[i])) g.FillPath(b, p);
        // preview: the colour as it will be used
        Color res = Result, ink = Th.Contrast(res, Th.Ink) >= Th.Contrast(res, Color.White) ? Th.Ink : Color.White;
        using (var p = Th.Slant(Pv)) using (var b = new SolidBrush(res)) g.FillPath(b, p);
        using (var f = Th.H(11f)) using (var b = new SolidBrush(ink))
            Th.DrawText(g, accent ? global::L.T("Activate") : Hex(res), f, b, Pv, new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap });
        if (accent && res.ToArgb() != Value.ToArgb())
            using (var b = new SolidBrush(Th.Muted)) using (var f = Th.F(8.5f, FontStyle.Regular)) g.DrawString(global::L.T("Lightened so that text stays readable."), f, b, new RectangleF(296, 196, 144, 60));
    }
    // null when cancelled.
    public static object Pick(Form owner, Color start, Color[] swatches, bool forAccent) {
        return Pick(owner, start, swatches, forAccent, null);
    }
    public static object Pick(Form owner, Color start, Color[] swatches, bool forAccent, Action<Color> live) {
        using (var d = new ColorPick(start, swatches, forAccent)) { d.Changed = live; return d.ShowOver(owner) == DialogResult.OK ? (object)d.Result : null; }
    }
}

public static class Dlg {
    // A verb for the action button from the dialog title ("Rename preset" -> Rename, "Add a game" -> Add); Save otherwise.
    static readonly string[] Verbs = "Rename|Add|Import|Save".Split('|');   /*i18n-ok*/
    public static string VerbFor(string title) {
        string w = (title ?? "").Trim(); int sp = w.IndexOf(' '); if (sp > 0) w = w.Substring(0, sp);
        // the title's own first word when it is a verb (already translated with the title); V1 is English only
        foreach (string v in Verbs) if (string.Equals(w, v, StringComparison.OrdinalIgnoreCase)) return w;
        return global::L.T("Save");
    }
    public static string Prompt(Form owner, string title, string label, string def) { return Prompt(owner, title, label, def, null); }
    public static string Prompt(Form owner, string title, string label, string def, string verb) {
        string result = null;
        if (string.IsNullOrEmpty(verb)) verb = VerbFor(title);
        using (var f = new ThemedDialog()) {
            int P = ThemedDialog.Pad, w = 420, iw = w - 2 * P;
            var t = new Label(); t.Text = title; t.Font = ThemedDialog.TitleFont; t.ForeColor = Th.Text; t.BackColor = Th.Card; t.UseMnemonic = false; t.SetBounds(P, P - 2, iw, 26); f.Controls.Add(t);
            var l = new Label(); l.Text = label; l.Font = ThemedDialog.BodyFont; l.ForeColor = ThemedDialog.BodyColor; l.BackColor = Th.Card; l.UseMnemonic = false; l.SetBounds(P, P + 32, iw, 20); f.Controls.Add(l);
            var inp = new TInput(); inp.Text = def; inp.SetBounds(P, P + 60, iw, 36); f.Controls.Add(inp);
            int by = P + 60 + 36 + 24;
            f.ClientSize = new Size(w, by + ThemedDialog.BtnH + P);
            // same order as every dialog: Cancel, then the action on the right
            int okW = ThemedDialog.ButtonWidth(verb, f.Font), noW = ThemedDialog.ButtonWidth(global::L.T("Cancel"), f.Font);
            var ok = new TButton(); ok.Text = verb; ok.Primary = true; ok.SetBounds(w - P - okW, by, okW, ThemedDialog.BtnH); f.Controls.Add(ok);
            var no = new TButton(); no.Text = global::L.T("Cancel"); no.SetBounds(ok.Left - 8 - noW, by, noW, ThemedDialog.BtnH); f.Controls.Add(no);
            ok.Click += delegate { result = inp.Text; f.DialogResult = DialogResult.OK; };
            no.Click += delegate { f.DialogResult = DialogResult.Cancel; };
            f.AcceptButton = null;
            f.Shown += delegate { inp.Focus(); };
            f.ShowOver(owner);
        }
        return result;
    }
}

// First run, colour step: one palette as a tile with a small picture of the app in those colours.
public class PaletteTile : Control {
    public Color Back = Color.Black, Ink = Color.White, A1 = Color.Gray, A2 = Color.Empty, A3 = Color.Empty;
    // optional: the theme's own background gradient, accent direction and side bar colour
    public Color Back2 = Color.Empty, Back3 = Color.Empty, SideBar = Color.Empty; public float BackAngle = 45f, Angle = 35f;
    bool sel, over, overX;
    public bool Selected { get { return sel; } set { sel = value; Invalidate(); } }
    // a saved theme: a small cross in its corner (and the Delete key) asks for its removal
    public bool Removable; public event EventHandler RemoveClicked;
    Rectangle Cross { get { return new Rectangle(Width - 28, 4, 24, 24); } }
    public void AskRemove() { if (Removable && RemoveClicked != null) RemoveClicked(this, EventArgs.Empty); }
    protected override void OnMouseMove(MouseEventArgs e) { bool x = Removable && Cross.Contains(e.Location); if (x != overX) { overX = x; Invalidate(); } base.OnMouseMove(e); }
    protected override void OnClick(EventArgs e) { if (overX) { AskRemove(); return; } base.OnClick(e); }
    public PaletteTile() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.Selectable, true);
        SetStyle(ControlStyles.StandardDoubleClick, false);
        Cursor = Cursors.Hand;
    }
    Brush Fill(RectangleF r) { return A2.IsEmpty ? (Brush)new SolidBrush(A1) : Th.GradientBrush(r, A1, A2, A3.IsEmpty ? A2 : A3, Angle); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); g.Clear(Back);
        float w = Width, h = Height;
        if (!Back2.IsEmpty) { var all = new RectangleF(0, 0, w, h); using (var b = Th.GradientBrush(all, Back, Back3.IsEmpty ? Th.Mix(Back, Back2, 0.5f) : Back2, Back3.IsEmpty ? Back2 : Back3, BackAngle)) g.FillRectangle(b, all); }
        if (!SideBar.IsEmpty) using (var b = new SolidBrush(SideBar)) g.FillRectangle(b, w - 10, 0, 10, h - 38);
        var block = new RectangleF(0, 0, w * 0.42f, h - 38);
        using (var b = Fill(block)) g.FillPolygon(b, new PointF[] { new PointF(0, 0), new PointF(block.Right, 0), new PointF(block.Right - 16, block.Bottom), new PointF(0, block.Bottom) });
        using (var b = new SolidBrush(Th.Mix(Back, Ink, 0.55f))) for (int i = 0; i < 3 && Height >= 130; i++) g.FillRectangle(b, w * 0.5f, 18 + i * 17, w * (0.38f - i * 0.07f), 5);
        var btn = new RectangleF(w * 0.5f, h - 70, w * 0.36f, 18);
        using (var b = Fill(btn)) using (var p = Th.Slant(btn)) g.FillPath(b, p);
        // a long name takes the margins before it is cut ("Create your own theme")
        Font nf = Th.Reg(9.5f);
        bool wide = TextRenderer.MeasureText(Text, nf).Width > Width - 16;
        TextRenderer.DrawText(g, Text, nf, new Rectangle(wide ? 5 : 8, Height - 32, Width - (wide ? 7 : 16), 26), Ink, TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis);
        float pw = sel ? 3f : 1f;
        using (var pen = new Pen(sel ? Th.Text : over || Focused ? Th.Muted : Th.Line, pw)) g.DrawRectangle(pen, pw / 2f, pw / 2f, w - pw, h - pw);
        // chosen: a second line in the page colour, so the ring shows on a tile as dark (or light) as the text colour
        if (sel) using (var pen = new Pen(Th.Bg, 2f)) g.DrawRectangle(pen, 4f, 4f, w - 8f, h - 8f);
        if (Removable) {
            Rectangle x = Cross;
            using (var b = new SolidBrush(overX ? Th.Bad : Th.Mix(Back, Ink, 0.14f))) g.FillRectangle(b, x);
            using (var pen = new Pen(overX ? Color.White : Ink, 1.6f)) { g.DrawLine(pen, x.X + 8, x.Y + 8, x.Right - 8, x.Bottom - 8); g.DrawLine(pen, x.Right - 8, x.Y + 8, x.X + 8, x.Bottom - 8); }
        }
    }
    protected override void OnMouseEnter(EventArgs e) { over = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { over = false; overX = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
    protected override bool IsInputKey(Keys k) { return k == Keys.Enter || k == Keys.Space || base.IsInputKey(k); }
    protected override void OnKeyUp(KeyEventArgs e) { if (e.KeyCode == Keys.Delete) AskRemove(); else if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space) { overX = false; OnClick(EventArgs.Empty); } base.OnKeyUp(e); }
}

