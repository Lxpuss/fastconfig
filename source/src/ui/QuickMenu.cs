// In-game quick menu v6: a compact square card in a corner of the screen (setting); a long page scrolls inside it.
// In-game quick menu: a soft dark card with a 1 px rim (same look as NoticeCard), icons, section captions, a gliding
// highlight on the selected row and a short fade / slide / grow when it opens and closes.
// Borderless, topmost, click-through, never activated (the game keeps the focus). Navigation keys (arrows,
// Enter, Esc) are temporary global hotkeys owned by src\app\QuickMenu.ps1, registered only while the menu is open.
// Header items split the list into pages (page 2 = "More"); Up / Down walk through every page in a loop.
// Kinds: Toggle (On / Off switch), Command (a plain action row, no chevron: Activate / Back to normal), Action (chevron: More / Back),
// Slider and Choice (value with arrows), Section (small caption), Header (starts a page).
// Also here: TextFx (vector text with tabular digits + soft halo, shared with SessionOverlay.cs), NoticeCard / NoticeStack / QuickOsd
// (premium notice cards over the game, e.g. "Crosshair / On" when a module hotkey is used), HotkeyBox (key combo capture field of the Settings page)
// and LayeredWin (per-pixel alpha window helper).
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public static class LayeredWin {
    [DllImport("user32.dll")] static extern bool UpdateLayeredWindow(IntPtr h, IntPtr dst, ref Point pos, ref Size size, IntPtr src, ref Point srcPos, int key, ref Blend bl, int flags);
    [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr h);
    [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr h, IntPtr dc);
    [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleDC(IntPtr dc);
    [DllImport("gdi32.dll")] static extern bool DeleteDC(IntPtr dc);
    [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr dc, IntPtr o);
    [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr o);
    [StructLayout(LayoutKind.Sequential, Pack = 1)] struct Blend { public byte Op, Flags, Alpha, Format; }
    // layered, transparent (click-through), toolwindow, topmost, noactivate
    public const int ExOverlay = 0x80000 | 0x20 | 0x80 | 0x8 | 0x08000000;
    public static void Push(IntPtr handle, Bitmap bmp, Point pos, int alpha) {
        IntPtr sdc = GetDC(IntPtr.Zero), mdc = CreateCompatibleDC(sdc), hb = bmp.GetHbitmap(Color.FromArgb(0)), old = SelectObject(mdc, hb);
        try {
            var sz = new Size(bmp.Width, bmp.Height); var sp = new Point(0, 0);
            var bl = new Blend { Op = 0, Flags = 0, Alpha = (byte)Math.Max(0, Math.Min(255, alpha)), Format = 1 };
            UpdateLayeredWindow(handle, sdc, ref pos, ref sz, mdc, ref sp, 0, ref bl, 2);
        } finally { SelectObject(mdc, old); DeleteObject(hb); DeleteDC(mdc); ReleaseDC(IntPtr.Zero, sdc); }
    }
    // Font in pixel units from one of the theme families (sizes stay exact whatever the DPI).
    public static Font Px(Font theme, float px) { using (theme) return new Font(theme.FontFamily, px, theme.Style, GraphicsUnit.Pixel); }
    public static StringFormat Fmt(StringAlignment h, StringAlignment v) {
        var f = new StringFormat(StringFormat.GenericTypographic);
        f.Alignment = h; f.LineAlignment = v; f.FormatFlags |= StringFormatFlags.NoWrap | StringFormatFlags.MeasureTrailingSpaces; f.Trimming = StringTrimming.EllipsisCharacter;
        return f;
    }
    public static float Measure(Graphics g, string s, Font f) {
        if (string.IsNullOrEmpty(s)) return 0;
        using (var sf = Fmt(StringAlignment.Near, StringAlignment.Near)) return g.MeasureString(s, f, 2000, sf).Width;
    }
}

// Text as vector outlines (sizes can animate smoothly; digits get one fixed "tabular" width so changing numbers
// never wobble) and a soft halo built from a shrunk copy of the text layer (a cheap blur: no outline, no box).
public static class TextFx {
    // Per thread (overlay windows draw on the overlay thread, the main window on its own): a Graphics and these caches are not shared.
    [ThreadStatic] static Graphics probe;
    static Graphics Probe { get { if (probe == null) { probe = Graphics.FromImage(new Bitmap(1, 1)); probe.TextRenderingHint = TextRenderingHint.AntiAlias; } return probe; } }
    [ThreadStatic] static Dictionary<string, float> digit_, adv_; [ThreadStatic] static Dictionary<string, RectangleF> caps_;
    static Dictionary<string, float> digit { get { if (digit_ == null) digit_ = new Dictionary<string, float>(); return digit_; } }
    static Dictionary<string, float> adv { get { if (adv_ == null) adv_ = new Dictionary<string, float>(); return adv_; } }
    static Dictionary<string, RectangleF> caps { get { if (caps_ == null) caps_ = new Dictionary<string, RectangleF>(); return caps_; } }
    static string Key(Font f) { return f.FontFamily.Name + "|" + (int)f.Style + "|" + f.Size.ToString("0.00"); }
    public static float Adv(string s, Font f) {
        if (string.IsNullOrEmpty(s)) return 0;
        if (s.Length > 1) return LayeredWin.Measure(Probe, s, f);
        string k = Key(f) + "|" + s; float w;
        if (!adv.TryGetValue(k, out w)) { w = LayeredWin.Measure(Probe, s, f); if (adv.Count > 4000) adv.Clear(); adv[k] = w; }
        return w;
    }
    // Widest digit of the font: every digit is centred in a cell that wide.
    public static float DigitW(Font f) {
        float w; string k = Key(f);
        if (!digit.TryGetValue(k, out w)) { w = 0; for (char c = '0'; c <= '9'; c++) w = Math.Max(w, Adv(c.ToString(), f)); digit[k] = w; }
        return w;
    }
    // Top and height of the figures / capitals for this font (from the outline of "0H"), in font pixels.
    public static RectangleF Caps(Font f) {
        RectangleF r; string k = Key(f);
        if (!caps.TryGetValue(k, out r)) {
            using (var p = new GraphicsPath()) using (var sf = new StringFormat(StringFormat.GenericTypographic)) {
                p.AddString("0H", f.FontFamily, (int)f.Style, f.Size, new PointF(0, 0), sf);
                r = p.GetBounds();
            }
            if (r.Height <= 0) r = new RectangleF(0, f.Size * 0.24f, f.Size, f.Size * 0.73f);
            caps[k] = r;
        }
        return r;
    }
    public static float CapH(Font f, float em) { return Caps(f).Height * em / f.Size; }
    // y to give to Add so that the top of the figures lands on capTop.
    public static float TopFor(Font f, float em, float capTop) { return capTop - Caps(f).Y * em / f.Size; }
    public static float Width(string s, Font f, float em, bool tab) {
        if (string.IsNullOrEmpty(s)) return 0;
        float k = em / f.Size;
        if (!tab) return Adv(s, f) * k;
        float w = 0, dw = DigitW(f);
        foreach (char c in s) w += (c >= '0' && c <= '9') ? dw : Adv(c.ToString(), f);
        return w * k;
    }
    // Adds the text with the top-left of its font cell at (x, y); returns the advance.
    public static float Add(GraphicsPath p, string s, Font f, float em, float x, float y, bool tab) {
        if (string.IsNullOrEmpty(s)) return 0;
        float k = em / f.Size;
        using (var sf = new StringFormat(StringFormat.GenericTypographic)) {
            sf.FormatFlags |= StringFormatFlags.MeasureTrailingSpaces | StringFormatFlags.NoWrap;
            if (!tab) { p.AddString(s, f.FontFamily, (int)f.Style, em, new PointF(x, y), sf); return Adv(s, f) * k; }
            float dw = DigitW(f) * k, xx = x;
            foreach (char c in s) {
                string cs = c.ToString();
                float aw = Adv(cs, f) * k;
                if (c >= '0' && c <= '9') { p.AddString(cs, f.FontFamily, (int)f.Style, em, new PointF(xx + (dw - aw) / 2, y), sf); xx += dw; }
                else { if (c != ' ') p.AddString(cs, f.FontFamily, (int)f.Style, em, new PointF(xx, y), sf); xx += aw; }
            }
            return xx - x;
        }
    }
    public static void Fill(Graphics g, GraphicsPath p, Color c) { if (c.A > 0) using (var b = new SolidBrush(c)) g.FillPath(b, p); }

    // Soft halo of a layer: shrunk by div (averaging = blur), recoloured (or kept), stretched back over g.
    public static void Halo(Graphics g, Bitmap layer, Color c, bool recolor, float strength, int div) {
        int w = Math.Max(1, (layer.Width + div - 1) / div), h = Math.Max(1, (layer.Height + div - 1) / div);
        using (var small = new Bitmap(w, h, PixelFormat.Format32bppArgb)) {
            using (var gs = Graphics.FromImage(small)) {
                gs.InterpolationMode = InterpolationMode.HighQualityBilinear; gs.PixelOffsetMode = PixelOffsetMode.HighQuality; gs.CompositingMode = CompositingMode.SourceCopy;
                gs.DrawImage(layer, new Rectangle(0, 0, w, h), 0, 0, w * div, h * div, GraphicsUnit.Pixel);
            }
            float[][] m = recolor
                ? new float[][] { new float[] { 0, 0, 0, 0, 0 }, new float[] { 0, 0, 0, 0, 0 }, new float[] { 0, 0, 0, 0, 0 }, new float[] { 0, 0, 0, strength, 0 }, new float[] { c.R / 255f, c.G / 255f, c.B / 255f, 0, 1 } }
                : new float[][] { new float[] { 1, 0, 0, 0, 0 }, new float[] { 0, 1, 0, 0, 0 }, new float[] { 0, 0, 1, 0, 0 }, new float[] { 0, 0, 0, strength, 0 }, new float[] { 0, 0, 0, 0, 1 } };
            using (var ia = new ImageAttributes()) {
                ia.SetColorMatrix(new ColorMatrix(m)); ia.SetWrapMode(WrapMode.TileFlipXY);
                var im = g.InterpolationMode; var po = g.PixelOffsetMode;
                g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.DrawImage(small, new Rectangle(0, 0, w * div, h * div), 0, 0, w, h, GraphicsUnit.Pixel, ia);
                g.InterpolationMode = im; g.PixelOffsetMode = po;
            }
        }
    }
    // Final picture: a tight + a wide shadow (dark under light text, light under dark text), an optional glow
    // from a second layer (its own colours), then the crisp text.
    // SoftShadow off (default, setting overlaySoftShadow): a crisp flat 1 px outline in the shadow colour instead of the
    // blurred halos (the player does not want realistic soft shadows under overlay text).
    public static bool SoftShadow;
    public static void Compose(Graphics g, Bitmap text, Bitmap glow, Color shadow, float shadowK, float glowK) {
        if (shadowK > 0 && SoftShadow) { Halo(g, text, shadow, true, 1.5f * shadowK, 2); Halo(g, text, shadow, true, 1.25f * shadowK, 6); }
        else if (shadowK > 0) CrispOutline(g, text, shadow, Math.Min(1f, 0.9f * shadowK));
        if (glow != null && glowK > 0) Halo(g, glow, Color.White, false, glowK, 5);
        g.DrawImage(text, 0, 0, text.Width, text.Height);
    }
    // Hard 1 px outline: the layer recoloured and stamped at the 8 neighbouring whole-pixel offsets (no blur).
    public static void CrispOutline(Graphics g, Bitmap layer, Color c, float strength) {
        float[][] m = { new float[] { 0, 0, 0, 0, 0 }, new float[] { 0, 0, 0, 0, 0 }, new float[] { 0, 0, 0, 0, 0 }, new float[] { 0, 0, 0, strength, 0 }, new float[] { c.R / 255f, c.G / 255f, c.B / 255f, 0, 1 } };
        using (var ia = new ImageAttributes()) {
            ia.SetColorMatrix(new ColorMatrix(m));
            var im = g.InterpolationMode; var po = g.PixelOffsetMode;
            g.InterpolationMode = InterpolationMode.NearestNeighbor; g.PixelOffsetMode = PixelOffsetMode.Half;
            using (var stamp = new Bitmap(layer.Width + 2, layer.Height + 2, PixelFormat.Format32bppArgb)) {
                // the 8 shifted copies in one layer, then that layer under the text
                using (var gs = Graphics.FromImage(stamp)) {
                    gs.Clear(Color.Transparent); gs.InterpolationMode = InterpolationMode.NearestNeighbor; gs.PixelOffsetMode = PixelOffsetMode.Half;
                    for (int dy = 0; dy <= 2; dy++) for (int dx = 0; dx <= 2; dx++) if (dx != 1 || dy != 1) gs.DrawImage(layer, new Rectangle(dx, dy, layer.Width, layer.Height), 0, 0, layer.Width, layer.Height, GraphicsUnit.Pixel, ia);
                }
                g.DrawImage(stamp, new Rectangle(-1, -1, stamp.Width, stamp.Height), 0, 0, stamp.Width, stamp.Height, GraphicsUnit.Pixel);
            }
            g.InterpolationMode = im; g.PixelOffsetMode = po;
        }
    }
    public static Color ShadowFor(Color text) {
        double l = (0.299 * text.R + 0.587 * text.G + 0.114 * text.B) / 255.0;
        return l > 0.42 ? Color.FromArgb(0, 0, 0) : Color.FromArgb(255, 255, 255);
    }
    public static Graphics Hq(Bitmap b) {
        var g = Graphics.FromImage(b);
        g.SmoothingMode = SmoothingMode.AntiAlias; g.TextRenderingHint = TextRenderingHint.AntiAlias; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
        return g;
    }
}

// Test / design-check backdrops: a busy "game" picture, pure white, pure black.
public static class Backdrop {
    public static void Paint(Graphics g, Rectangle r, int kind) {
        if (kind == 1) { g.FillRectangle(Brushes.White, r); return; }
        if (kind == 2) { g.FillRectangle(Brushes.Black, r); return; }
        var st = g.Save();
        g.SetClip(r); g.SmoothingMode = SmoothingMode.AntiAlias;
        using (var b = new LinearGradientBrush(r, Color.FromArgb(64, 120, 214), Color.FromArgb(255, 196, 140), 90f)) g.FillRectangle(b, r);
        float w = r.Width, h = r.Height, x = r.X, y = r.Y;
        using (var b = new SolidBrush(Color.FromArgb(235, 255, 252, 236))) g.FillEllipse(b, x + w * 0.70f, y + h * 0.06f, h * 0.30f, h * 0.30f);
        using (var b = new SolidBrush(Color.FromArgb(225, 255, 255, 255))) {
            g.FillEllipse(b, x + w * 0.06f, y + h * 0.10f, w * 0.30f, h * 0.12f); g.FillEllipse(b, x + w * 0.16f, y + h * 0.05f, w * 0.18f, h * 0.14f);
            g.FillEllipse(b, x + w * 0.55f, y + h * 0.30f, w * 0.36f, h * 0.10f);
        }
        using (var b = new SolidBrush(Color.FromArgb(255, 255, 214, 10))) g.FillRectangle(b, x + w * 0.42f, y, w * 0.05f, h * 0.55f);
        using (var b = new SolidBrush(Color.FromArgb(255, 255, 59, 92))) g.FillRectangle(b, x + w * 0.88f, y + h * 0.40f, w * 0.12f, h * 0.20f);
        using (var b = new SolidBrush(Color.FromArgb(255, 46, 120, 70))) g.FillPolygon(b, new PointF[] { new PointF(x, y + h * 0.62f), new PointF(x + w * 0.25f, y + h * 0.48f), new PointF(x + w * 0.5f, y + h * 0.64f), new PointF(x + w * 0.78f, y + h * 0.46f), new PointF(x + w, y + h * 0.60f), new PointF(x + w, y + h), new PointF(x, y + h) });
        using (var b = new SolidBrush(Color.FromArgb(255, 22, 26, 34))) g.FillPolygon(b, new PointF[] { new PointF(x, y + h * 0.80f), new PointF(x + w * 0.35f, y + h * 0.72f), new PointF(x + w * 0.62f, y + h * 0.84f), new PointF(x + w, y + h * 0.76f), new PointF(x + w, y + h), new PointF(x, y + h) });
        using (var pen = new Pen(Color.FromArgb(150, 255, 255, 255), 3f)) for (int i = 0; i < 6; i++) g.DrawLine(pen, x + w * (0.05f + i * 0.17f), y + h * 0.9f, x + w * (0.12f + i * 0.17f), y + h * 0.66f);
        g.Restore(st);
    }
    // The overlay picture placed on a backdrop (pad pixels all around).
    public static Bitmap On(Bitmap overlay, int kind, int pad) {
        var b = new Bitmap(overlay.Width + 2 * pad, overlay.Height + 2 * pad, PixelFormat.Format32bppArgb);
        using (var g = Graphics.FromImage(b)) { Paint(g, new Rectangle(0, 0, b.Width, b.Height), kind); g.DrawImage(overlay, pad, pad, overlay.Width, overlay.Height); }
        return b;
    }
}

public class QuickMenu : Form {
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); TestShade.Cloak(Handle); }
    // Header: starts a page (index > 0). Section: small caption inside a page (not selectable).
    public const int Header = 0, Toggle = 1, Action = 2, Slider = 3, Choice = 4, Section = 5, Command = 6;
    int[] kinds = new int[0], pageOf = new int[0], slot = new int[0];
    string[] names = new string[0], notes = new string[0], values = new string[0], icons = new string[0];
    bool[] states = new bool[0]; float[] fracs = new float[0], rowY = new float[0];
    public string Title = "FastConfig";
    public string Status = "Normal";   // kept for callers; the pill reads StatusOn /*i18n-ok*/
    public bool StatusOn;
    public string Hint = L.T("↑↓ Select    ←→ Change    Esc Close");
    int sel = -1, pages = 1, shown = -1; float selY, anim, nudge, pageFade = 1f; int nudgeDir;
    bool opening; FrameTimer tm = new FrameTimer();
    string flash = ""; int flashKind, flashUntil;
    // open: the card slides in, then the rows one after the other; the selected row grows. All off with Windows
    // animations off / Performance mode (HeroPanel.AnimationsOn).
    const int IntroMs = 40 + 8 * 28 + 180;
    float rowT = IntroMs, selGrow = 1f; int openTick;
    public bool Frost;   // frosted glass palette: a translucent card (opaque in Performance mode)
    static bool Anim { get { return HeroPanel.AnimationsOn; } }
    float RowP(int order) {
        float t = Math.Max(0f, Math.Min(1f, (rowT - 40 - Math.Min(order, 8) * 28) / 180f));
        return 1f - (1f - t) * (1f - t) * (1f - t);
    }
    // soft dark card (NoticeCard look): width, outer margin (window), radius, row heights, header and footer
    // flat angular card (docs\looks\V3-menu-rapide.png): square corners, 2 px rule under the header, a big slanted lime
    // Activate / Back to normal, flat rows with slanted switches, the selected row filled lime (a little bigger), key hints.
    // compact square card (docs\looks\premier-lancement.html): always W x W; a page with more rows than fit scrolls with the selection
    const int W = 280, M = 14, RowH = 32, CmdH = 44, SecH = 24, Cap = 40, Foot = 26, Pad = 4;
    float scrollY, scrollTo;
    float RowHOf(int i) { return kinds[i] == Command ? CmdH : (kinds[i] == Section ? SecH : RowH); }
    // user settings (Quick menu page): opacity 0.5..1, size 0.8..1.3, position 0..8 (3 x 3, 0 = top left), screen index
    public float MenuOpacity = 1f, MenuScale = 1f; public int Position = 0, ScreenIndex = 0;
    Font fName, fVal, fCap, fHint, fTitle;

    public QuickMenu() {
        FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual; TopMost = true;
        Size = new Size(W + 2 * M, 300);
        fName = LayeredWin.Px(Th.H(10f), 13.5f); fVal = LayeredWin.Px(Th.Reg(10f), 12.5f);
        fCap = LayeredWin.Px(Th.H(9.5f), 11f); fHint = LayeredWin.Px(Th.Mid(9.5f), 11f);
        fTitle = LayeredWin.Px(Th.H(10f), 14f);
        tm.Interval = 15;
        tm.Tick += delegate {
            bool a = Th.Approach(ref anim, opening ? 1f : 0f, 0.24f);
            if (sel >= 0 && sel < rowY.Length) a |= Th.Approach(ref selY, rowY[sel], 0.34f);
            a |= Th.Approach(ref scrollY, scrollTo, 0.34f);
            a |= Th.Approach(ref nudge, 0f, 0.18f);
            a |= Th.Approach(ref pageFade, 1f, 0.22f);
            a |= Th.Approach(ref selGrow, 1f, 0.28f);
            if (rowT < IntroMs) { rowT = (float)FrameClock.Now - openTick; a = true; }
            bool fl = flash.Length > 0 && Environment.TickCount < flashUntil;
            bool ended = flash.Length > 0 && !fl; if (ended) flash = "";
            if (a || ended) Render();   // a message that only waits costs nothing
            if (!a && !fl) { tm.Stop(); if (!opening) Hide(); }
        };
    }
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams { get { var p = base.CreateParams; p.ExStyle |= LayeredWin.ExOverlay; return p; } }
    protected override void WndProc(ref Message m) { if (m.Msg == 0x21) { m.Result = (IntPtr)3; return; } base.WndProc(ref m); }

    // ---------- model ----------
    public int Count { get { return kinds.Length; } }
    public bool IsOpen { get { return opening; } }
    public int PageCount { get { return pages; } }
    public int Page { get { return (sel >= 0 && sel < pageOf.Length) ? pageOf[sel] : 0; } }
    static bool Pickable(int k) { return k != Header && k != Section; }
    public void SetItems(int[] k, string[] n, string[] nt) {
        int c = k == null ? 0 : k.Length;
        kinds = new int[c]; names = new string[c]; notes = new string[c]; values = new string[c]; states = new bool[c]; fracs = new float[c];
        pageOf = new int[c]; slot = new int[c]; rowY = new float[c];
        if (icons.Length != c) icons = new string[c];
        int page = 0, s = 0; float y = 0;
        for (int i = 0; i < c; i++) {
            kinds[i] = k[i]; names[i] = (n != null && i < n.Length && n[i] != null) ? n[i] : "";
            notes[i] = (nt != null && i < nt.Length && nt[i] != null) ? nt[i] : ""; values[i] = ""; fracs[i] = -1;
            if (kinds[i] == Header && i > 0) { page++; s = 0; y = 0; }
            pageOf[i] = page; slot[i] = Pickable(kinds[i]) ? s++ : -1;
            rowY[i] = y;
            if (kinds[i] == Section) y += (y > 0 ? SecH + 6 : SecH); else if (kinds[i] != Header) y += RowHOf(i);
            if (kinds[i] == Section && rowY[i] > 0) rowY[i] += 6;   // a little air above a section
        }
        pages = page + 1;
        if (sel < 0 || sel >= c || !Pickable(kinds[sel])) sel = Next(-1, 1);
        shown = -1; Moved(true);
    }
    // Optional: one icon name per item (UiIcons / ModuleIcons kinds).
    public void SetIcons(string[] ic) { icons = new string[kinds.Length]; for (int i = 0; i < kinds.Length; i++) icons[i] = (ic != null && i < ic.Length) ? ic[i] : null; }
    public void SetItem(int i, bool on, string value, float frac) {
        if (i < 0 || i >= kinds.Length) return;
        states[i] = on; values[i] = value ?? ""; fracs[i] = frac;
    }
    // Row label that follows a state ("Activate" / "Back to normal").
    public void SetName(int i, string name) { if (i >= 0 && i < names.Length) names[i] = name ?? ""; }
    public void SetNote(int i, string note) { if (i >= 0 && i < notes.Length) { notes[i] = note ?? ""; } }
    public int Selected {
        get { return sel; }
        set { if (value < 0 || value >= kinds.Length || !Pickable(kinds[value])) return; sel = value; Moved(false); Kick(); }
    }
    public int Kind(int i) { return (i >= 0 && i < kinds.Length) ? kinds[i] : -1; }
    int Next(int from, int d) {
        int c = kinds.Length; if (c == 0) return -1;
        int i = from;
        for (int n = 0; n < c; n++) { i = ((i + d) % c + c) % c; if (Pickable(kinds[i])) return i; }
        return -1;
    }
    public void Step(int d) { int n = Next(sel, d < 0 ? -1 : 1); if (n >= 0) { sel = n; Moved(false); Kick(); } }
    // Selects the first row of a page ("More" / "Back").
    public void Jump(int page) {
        for (int i = 0; i < kinds.Length; i++) if (Pickable(kinds[i]) && pageOf[i] == page) { Selected = i; return; }
    }
    void Moved(bool snap) {
        if (sel < 0) return;
        if (pageOf[sel] != shown) { shown = pageOf[sel]; selY = rowY[sel]; scrollY = scrollTo = ScrollFor(sel, 0f); pageFade = snap || !Anim ? 1f : 0f; }
        else { scrollTo = ScrollFor(sel, scrollTo); if (snap || !Anim) { selY = rowY[sel]; scrollY = scrollTo; } }
        selGrow = snap || !Anim ? 1f : 0f;
    }
    // Short "value changed" pulse on the selected row (the arrow on that side lights up).
    public void Nudge(int dir) { nudgeDir = dir; nudge = Anim ? 1f : 0f; Kick(); }
    public void Flash(string text, int kind) { flash = text ?? ""; flashKind = kind; flashUntil = Environment.TickCount + 2200; Kick(); }
    void Kick() { if (IsHandleCreated && Visible) { tm.Start(); if (!Anim) Render(); } }

    float PageH(int page) { float h = 0; for (int i = 0; i < kinds.Length; i++) if (pageOf[i] == page && kinds[i] != Header) h = Math.Max(h, rowY[i] + RowHOf(i)); return h; }
    // The rows live between the header and the footer; the card stays square whatever the page holds.
    const float ListH = W - Cap - 2 * Pad - Foot;
    public int PanelHeight { get { return W; } }
    // Scroll offset that keeps row i (and the caption above it) in view, moving as little as possible from cur.
    float ScrollFor(int i, float cur) {
        float max = Math.Max(0f, PageH(pageOf[i]) - ListH);
        if (max <= 0f) return 0f;
        float top = i > 0 && kinds[i - 1] == Section && pageOf[i - 1] == pageOf[i] ? rowY[i - 1] : rowY[i];
        if (slot[i] == 0) top = 0f;
        if (cur > top) cur = top;
        if (rowY[i] + RowHOf(i) > cur + ListH) cur = rowY[i] + RowHOf(i) - ListH;
        return Math.Max(0f, Math.Min(max, cur));
    }

    // ---------- open / close ----------
    public void Open() {
        Size = new Size(W + 2 * M, PanelHeight + 2 * M);
        if (!IsHandleCreated) CreateHandle();
        if (sel < 0 || sel >= kinds.Length || !Pickable(kinds[sel])) sel = Next(-1, 1);
        shown = -1; Moved(true); opening = true;
        openTick = (int)FrameClock.Now; rowT = Anim ? 0f : IntroMs;
        if (!Visible) { anim = Anim ? 0f : 1f; Show(); }
        else if (!Anim) anim = 1f;
        tm.Start(); Render();
    }
    public void CloseMenu() {
        opening = false;
        if (!IsHandleCreated || !Visible) return;
        if (!Anim) { anim = 0f; tm.Stop(); Hide(); } else tm.Start();
    }

    // The screen the menu opens on (setting; the primary one when that screen is gone).
    public Screen TargetScreen() { var all = Screen.AllScreens; return ScreenIndex > 0 && ScreenIndex < all.Length ? all[ScreenIndex] : Screen.PrimaryScreen; }
    // Transparent margin around the card in a picture of width w (it scales with the menu).
    public static int MarginFor(int w) { return (int)Math.Round(M * w / (float)(W + 2 * M)); }

    public void Render() {
        if (!IsHandleCreated || !Visible) return;
        Rectangle scr = TargetScreen().Bounds;
        using (var bmp = Compose(anim)) {
            float e = Smooth(anim);
            Point pos = Place(scr, bmp.Size, Position, MarginFor(bmp.Width));
            pos.X -= (int)((1f - e) * 36 * (Position % 3 == 2 ? -1 : 1));
            LayeredWin.Push(Handle, bmp, pos, (int)(255 * e * Math.Max(0.4f, Math.Min(1f, MenuOpacity))));
        }
    }
    // Picture of the fully open menu (preview of the Quick menu page, tests, design checks): every animation settled.
    public Bitmap Snapshot() {
        if (sel >= 0) { shown = pageOf[sel]; selY = rowY[sel]; scrollY = scrollTo = ScrollFor(sel, scrollTo); } pageFade = 1f; selGrow = 1f; rowT = IntroMs;
        return Compose(1f);
    }
    // Picture part-way through the open animation (0..1), for design checks.
    public Bitmap SnapshotAt(float t) {
        if (sel >= 0) { shown = pageOf[sel]; selY = rowY[sel]; scrollY = scrollTo = ScrollFor(sel, scrollTo); } pageFade = 1f; selGrow = 1f; rowT = t * IntroMs;
        try { return Compose(t); } finally { rowT = IntroMs; }
    }
    public void SaveSnapshot(string path) { using (var b = Snapshot()) b.Save(path, ImageFormat.Png); }

    // Where the card goes for position 0..8 (3 x 3 grid), always fully on the screen (18 px from its edges when it fits).
    public static Point Place(Rectangle scr, Size s, int pos) { return Place(scr, s, pos, M); }
    public static Point Place(Rectangle scr, Size s, int pos, int m) {
        int col = Math.Max(0, Math.Min(2, pos % 3)), row = Math.Max(0, Math.Min(2, pos / 3));
        int x = col == 0 ? scr.X + 18 - m : col == 1 ? scr.X + (scr.Width - s.Width) / 2 : scr.Right - 18 + m - s.Width;
        int y = row == 0 ? scr.Y + 18 - m : row == 1 ? scr.Y + (scr.Height - s.Height) / 2 : scr.Bottom - 18 + m - s.Height;
        x = Math.Max(scr.X - m, Math.Min(x, scr.Right + m - s.Width)); y = Math.Max(scr.Y - m, Math.Min(y, scr.Bottom + m - s.Height));
        return new Point(x, y);
    }
    // Text as outlines: GDI+ hinting left a gap after the first letter at these small sizes ("C rosshair").
    static void Str(Graphics g, string s, Font f, Brush b, RectangleF r, StringFormat sf) {
        if (string.IsNullOrEmpty(s)) return;
        using (var p = new GraphicsPath(FillMode.Winding)) { p.AddString(s, f.FontFamily, (int)f.Style, f.Size, r, sf); g.FillPath(b, p); }   // overlapping contours stay filled
    }
    // ---------- drawing ----------
    static float Smooth(float t) { t = Math.Max(0f, Math.Min(1f, t)); return t * t * (3 - 2 * t); }
    static Color A(Color c, float a) { return Color.FromArgb(Math.Max(0, Math.Min(255, (int)(c.A * a))), c.R, c.G, c.B); }
    static Color Ink { get { return Th.Text; } } static Color Soft { get { return Th.Muted; } } static Color Faint { get { return Th.Mix(Th.Muted, Th.Bg, 0.3f); } }

    Bitmap Compose(float open) {
        float sc = Math.Max(0.8f, Math.Min(1.3f, MenuScale));
        int bw = (int)Math.Ceiling((W + 2 * M) * sc), bh = (int)Math.Ceiling((PanelHeight + 2 * M) * sc);
        var scr = TargetScreen().Bounds;   // never larger than the screen (stretched 1440 x 1080, high DPI)
        if (bh > scr.Height || bw > scr.Width) { sc *= Math.Min(scr.Height / (float)bh, scr.Width / (float)bw); bw = (int)Math.Ceiling((W + 2 * M) * sc); bh = (int)Math.Ceiling((PanelHeight + 2 * M) * sc); }
        var bmp = new Bitmap(bw, bh, PixelFormat.Format32bppPArgb);
        using (var g = Graphics.FromImage(bmp)) {
            g.Clear(Color.Transparent);
            if (Math.Abs(sc - 1f) > 0.001f) g.ScaleTransform(sc, sc);
            bh = PanelHeight + 2 * M;
            g.SmoothingMode = SmoothingMode.AntiAlias; g.TextRenderingHint = TextRenderingHint.AntiAlias; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            // open / close: the card grows from 96 % around its left middle (with the fade and slide of the window)
            float e = Smooth(open), k = 0.96f + 0.04f * e;
            if (k < 0.999f) { g.TranslateTransform(M, bh / 2f); g.ScaleTransform(k, k); g.TranslateTransform(-M, -bh / 2f); }
            DrawCard(g);
        }
        return bmp;
    }

    void DrawCard(Graphics g) {
        var r = new RectangleF(M, M, W, PanelHeight);
        bool glass = Frost && !Th.LowFx;   // Performance mode: opaque
        using (var pen = new Pen(Color.FromArgb(90, 0, 0, 0))) g.DrawRectangle(pen, r.X - 1, r.Y - 1, r.Width + 1, r.Height + 1);
        using (var b = new SolidBrush(glass ? Color.FromArgb(205, 16, 19, 14) : Th.Bg)) g.FillRectangle(b, r);
        using (var pen = new Pen(glass ? Color.FromArgb(70, 255, 255, 255) : Th.Line)) g.DrawRectangle(pen, r.X, r.Y, r.Width - 1, r.Height - 1);
        int page = shown < 0 ? 0 : shown;
        DrawHeader(g, r, page);
        float top = r.Y + Cap + Pad;
        float fa = 0.2f + 0.8f * pageFade, slide = (1f - pageFade) * 8f;
        // flat rows; Activate / Back to normal is always lime, the selected row is filled lime and a little bigger.
        // While the menu opens, each row slides in a moment after the one above it.
        float side = Position % 3 == 2 ? 1f : -1f;
        int order = 0;
        var list = g.Save();
        g.SetClip(new RectangleF(r.X + 1, r.Y + Cap, W - 2, ListH + 2 * Pad), CombineMode.Intersect);
        for (int i = 0; i < kinds.Length; i++) {
            if (kinds[i] == Header || pageOf[i] != page) continue;
            float y = top + rowY[i] - scrollY;
            if (y + RowHOf(i) <= top - Pad || y >= top + ListH + Pad) continue;
            float p = RowP(order++);
            if (p <= 0.02f) continue;
            float ra = fa * p, dx = side * (1f - p) * 30f;
            var st = g.Save();
            if (dx != 0f) g.TranslateTransform(dx, 0);
            DrawRow(g, r, i, page, y, ra, slide);
            g.Restore(st);
        }
        g.Restore(list);
        float full = PageH(page);
        if (full > ListH) {   // where we are in a long page
            float h = Math.Max(20f, ListH * ListH / full), at = top + (ListH - h) * Math.Max(0f, Math.Min(1f, scrollY / (full - ListH)));
            using (var b = new SolidBrush(Th.Muted)) g.FillRectangle(b, r.Right - 4, at, 2, h);
        }
        DrawFoot(g, r);
    }

    void DrawRow(Graphics g, RectangleF r, int i, int page, float y, float fa, float slide) {
            if (kinds[i] == Section) { DrawSection(g, r, i, y, fa); return; }
            bool hot = i == sel, cmd = kinds[i] == Command;
            float cy = y + RowHOf(i) / 2f, x = r.X + 14 - slide;
            if (cmd) {
                float grow = hot ? 2f * selGrow : 0f;
                using (var p = SlantRect(new RectangleF(r.X + 7 - grow, y + 3 - grow, W - 14 + 2 * grow, CmdH - 6 + 2 * grow), 9f)) using (var b = Th.AccentBrush(new RectangleF(r.X + 7, y + 3, W - 14, CmdH - 6), 0f, 0f, Math.Max(0, Math.Min(255, (int)(255 * fa))))) g.FillPath(b, p);
                using (var f = LayeredWin.Px(Th.H(10f), hot ? 17f + 1.5f * selGrow : 17f)) using (var sf = LayeredWin.Fmt(StringAlignment.Near, StringAlignment.Center)) using (var b = new SolidBrush(A(Th.Ink, fa))) Str(g, names[i], f, b, new RectangleF(x + 3, cy - 14, W - 90, 28), sf);
                if (hot) using (var sf = LayeredWin.Fmt(StringAlignment.Far, StringAlignment.Center)) using (var b = new SolidBrush(A(Color.FromArgb(170, Th.Ink), fa))) Str(g, L.T("Enter", "key"), fHint, b, new RectangleF(r.Right - 128, cy - 9, 108, 18), sf);
                return;
            }
            if (hot) {
                // the plate glides from the row that was selected (selY) and grows as it lands
                float k = selGrow, py = r.Y + Cap + Pad + selY - scrollY;
                using (var p = SlantRect(new RectangleF(r.X + 8 - 3 * k, py + 1 - k, W - 16 + 6 * k, RowH - 2 + 2 * k), 6f + k)) using (var b = Th.AccentBrush(new RectangleF(r.X + 8, py + 1, W - 16, RowH - 2), 0f, 0f, Math.Max(0, Math.Min(255, (int)(255 * fa))))) g.FillPath(b, p);
            }
            else if (i + 1 < kinds.Length && pageOf[i + 1] == page && kinds[i + 1] != Section && sel != i + 1) using (var pen = new Pen(A(Frost ? Color.FromArgb(46, 255, 255, 255) : Th.Line, fa))) g.DrawLine(pen, r.X + 12, y + RowH, r.Right - 12, y + RowH);
            Color inkRow = hot ? Th.Ink : Ink, softRow = hot ? Color.FromArgb(190, Th.Ink) : Soft;
            string ic = i < icons.Length ? icons[i] : null;
            float tx = x;
            if (!string.IsNullOrEmpty(ic)) { UiIcons.Draw(g, ic, new RectangleF(x, cy - 7, 14, 14), softRow, fa); tx = x + 22; }
            g.SmoothingMode = SmoothingMode.AntiAlias; g.TextRenderingHint = TextRenderingHint.AntiAlias;
            float right = r.Right - 14;
            float valW = 0;
            switch (kinds[i]) {
                case Toggle: valW = DrawSwitch(g, i, right, cy, fa); break;
                case Slider: case Choice: valW = DrawValue(g, i, right, cy, hot, fa, inkRow, softRow); break;
                default: valW = DrawAction(g, i, right, cy, hot, fa, inkRow, softRow); break;
            }
            using (var sf = LayeredWin.Fmt(StringAlignment.Near, StringAlignment.Center)) {
                sf.Trimming = StringTrimming.EllipsisCharacter; sf.FormatFlags |= StringFormatFlags.NoWrap;
                using (var f = hot ? LayeredWin.Px(Th.H(10f), 13.5f + 1f * selGrow) : null) using (var b = new SolidBrush(A(inkRow, fa))) Str(g, names[i], f ?? fName, b, new RectangleF(tx, cy - 11, right - valW - 8 - tx, 22), sf);
            }
    }

    void DrawHeader(Graphics g, RectangleF r, int page) {
        string head = null;
        for (int i = 0; i < kinds.Length; i++) if (kinds[i] == Header && pageOf[i] == page && names[i].Length > 0 && page > 0) { head = names[i]; break; }
        float cy = r.Y + Cap / 2f + 1;
        // logo tile
        var tile = new RectangleF(r.X + 10, cy - 11, 22, 22);
        if (page > 0) {
            using (var br = new SolidBrush(Th.Card2)) g.FillRectangle(br, tile);
            UiIcons.Draw(g, "more", new RectangleF(tile.X + 4, tile.Y + 4, 14, 14), Ink, 1f);
        } else {
            // the app's own F mark (same as the title bar and the icon), not a generic lightning bolt
            var st0 = g.Save(); g.SmoothingMode = SmoothingMode.AntiAlias; Th.DrawLogo(g, tile.X + 1, tile.Y + 1, 20, false); g.Restore(st0);
        }
        g.TextRenderingHint = TextRenderingHint.AntiAlias;
        using (var sf = LayeredWin.Fmt(StringAlignment.Near, StringAlignment.Center))
        using (var b = new SolidBrush(Ink)) Str(g, head ?? Title, fTitle, b, new RectangleF(tile.Right + 8, cy - 11, 130, 22), sf);
        // status pill: "Active" (green dot) / "Normal" (same words as the app: Active / Normal)
        // status tag: slanted, lime with italic dark "Active" / quiet "Normal"
        string st = StatusOn ? L.T("Active") : L.T("Normal", "state");
        using (var fs = LayeredWin.Px(Th.H(10f), 11.5f)) {
            float tw = LayeredWin.Measure(g, st, fs);
            var pill = new RectangleF(r.Right - 10 - (tw + 22), cy - 9, tw + 22, 18);
            using (var p = SlantRect(pill, 5f)) using (var b = StatusOn ? Th.AccentBrush(pill) : new SolidBrush(Th.Card2)) g.FillPath(b, p);
            var s0 = g.Save(); float by = cy + 6; g.TranslateTransform(0, by); g.MultiplyTransform(new Matrix(1, 0, -0.2f, 1, 0, 0)); g.TranslateTransform(0, -by);
            using (var sf = LayeredWin.Fmt(StringAlignment.Center, StringAlignment.Center))
            using (var b = new SolidBrush(StatusOn ? Th.Ink : Soft)) Str(g, st, fs, b, new RectangleF(pill.X + 1, cy - 9, pill.Width, 18), sf);
            g.Restore(s0);
        }
        using (var b = new SolidBrush(Ink)) g.FillRectangle(b, r.X, r.Y + Cap - 2, r.Width, 2);
    }

    void DrawSection(Graphics g, RectangleF r, int i, float y, float fa) {
        string t = names[i];   // sentence case, like every caption of the app
        float x = r.X + 14, cy = y + SecH / 2f + 2;
        g.TextRenderingHint = TextRenderingHint.AntiAlias;
        using (var sf = LayeredWin.Fmt(StringAlignment.Near, StringAlignment.Center)) using (var b = new SolidBrush(A(Faint, fa))) Str(g, t, fCap, b, new RectangleF(x, cy - 9, W - 28, 18), sf);
    }

    // small switch: green when on
    float DrawSwitch(Graphics g, int i, float right, float cy, float fa) {
        bool on = states[i];
        var tr = new RectangleF(right - 30, cy - 8, 30, 16);
        bool hot = i == sel;
        if (hot && on) { using (var p = SlantRect(tr, 4f)) using (var b = new SolidBrush(A(Th.Ink, fa))) g.FillPath(b, p);
            float kh = tr.Height - 6, kw = kh * 1.2f; using (var p = SlantRect(new RectangleF(tr.Right - 4 - kw, tr.Y + 3, kw, kh), 3f)) using (var b = new SolidBrush(A(Th.Accent, fa))) g.FillPath(b, p); }
        else HSwitch.Draw(g, tr, on ? 1f : 0f, true, hot ? Th.Accent : Th.Bg);
        return 30;
    }

    // value with "‹ value ›" arrows on the selected row, and a thin level bar for sliders
    static GraphicsPath SlantRect(RectangleF r, float s) {
        var p = new GraphicsPath();
        p.AddPolygon(new PointF[] { new PointF(r.X + s, r.Y), new PointF(r.Right, r.Y), new PointF(r.Right - s, r.Bottom), new PointF(r.X, r.Bottom) });
        return p;
    }
    float DrawValue(Graphics g, int i, float right, float cy, bool hot, float fa, Color ink, Color soft) {
        string v = values[i];
        if (!hot && kinds[i] == Choice && v.Length > 0) v = "\u2039 " + (v.Length > 14 ? v.Substring(0, 13) + "\u2026" : v) + " \u203A";
        float aw = hot ? 12f : 0f;
        float vw = TextFx.Width(v, fVal, 12.5f, true);
        float maxW = 104; if (vw > maxW) { while (v.Length > 2 && TextFx.Width(v + "…", fVal, 12.5f, true) > maxW) v = v.Substring(0, v.Length - 1); v += "…"; vw = TextFx.Width(v, fVal, 12.5f, true); }
        float vx = right - aw - vw;
        using (var p = new GraphicsPath()) {
            TextFx.Add(p, v, fVal, 12.5f, vx, TextFx.TopFor(fVal, 12.5f, cy - TextFx.CapH(fVal, 12.5f) / 2f - (kinds[i] == Slider && fracs[i] >= 0 ? 3 : 0)), true);
            TextFx.Fill(g, p, A(hot ? ink : soft, fa));
        }
        if (kinds[i] == Slider && fracs[i] >= 0) {
            float bw = Math.Max(vw, 30f), bx = right - aw - bw, by = cy + 7;
            using (var b = new SolidBrush(A(hot ? Color.FromArgb(60, Th.Ink) : Th.OffTrackC, fa))) g.FillRectangle(b, bx, by, bw, 2);
            using (var b = new SolidBrush(A(hot ? ink : soft, fa))) g.FillRectangle(b, bx, by, bw * Math.Max(0f, Math.Min(1f, fracs[i])), 2);
        }
        if (hot) {
            for (int s = -1; s <= 1; s += 2) {
                bool lit = nudge > 0.05f && nudgeDir == s;
                float off = lit ? s * 2.5f * nudge : 0;
                float ax = (s < 0 ? vx - 10 : right) + off, d = s < 0 ? 4f : -4f;
                using (var pen = new Pen(A(lit ? ink : soft, fa), 1.6f)) { pen.StartCap = pen.EndCap = LineCap.Round; pen.LineJoin = LineJoin.Round;
                    g.DrawLines(pen, new PointF[] { new PointF(ax + d, cy - 4f), new PointF(ax, cy), new PointF(ax + d, cy + 4f) }); }
            }
            return vw + aw + 10;
        }
        return vw;
    }

    // "More ›" / "‹ Back": a chevron
    float DrawAction(Graphics g, int i, float right, float cy, bool hot, float fa, Color ink, Color soft) {
        if (kinds[i] == Command || values[i] == "‹") return 0;   // "Activate" is a plain row; "Back": its icon says it
        using (var pen = new Pen(A(hot ? ink : soft, fa), 1.7f)) { pen.StartCap = pen.EndCap = LineCap.Round; pen.LineJoin = LineJoin.Round;
            float x = right - 4;
            g.DrawLines(pen, new PointF[] { new PointF(x - 5, cy - 5), new PointF(x, cy), new PointF(x - 5, cy + 5) });
        }
        return 12;
    }

    // Footer: key hints, or the last message for a moment.
    void DrawFoot(Graphics g, RectangleF r) {
        float y = r.Bottom - Foot, cy = y + Foot / 2f;
        using (var pen = new Pen(Th.Line)) g.DrawLine(pen, r.X + 10, y, r.Right - 10, y);
        float x = r.X + 12;
        g.TextRenderingHint = TextRenderingHint.AntiAlias;
        if (flash.Length > 0 && Environment.TickCount < flashUntil) {
            Color c = flashKind == 1 ? Th.Ok : (flashKind == 2 ? Color.FromArgb(255, 108, 108) : Ink);
            using (var b = new SolidBrush(c)) g.FillEllipse(b, x, cy - 3.5f, 7, 7);
            using (var sf = LayeredWin.Fmt(StringAlignment.Near, StringAlignment.Center))
            using (var b = new SolidBrush(Ink)) Str(g, flash, fHint, b, new RectangleF(x + 14, cy - 9, W - 40, 18), sf);
            return;
        }
        var parts = System.Text.RegularExpressions.Regex.Split(Hint ?? "", @"\s{3,}");
        for (int i = 0; i < parts.Length; i++) {
            var al = i == 0 ? StringAlignment.Near : (i == parts.Length - 1 ? StringAlignment.Far : StringAlignment.Center);
            using (var sf = LayeredWin.Fmt(al, StringAlignment.Center))
            using (var b = new SolidBrush(Soft)) Str(g, parts[i], fHint, b, new RectangleF(x, cy - 9, r.Right - 12 - x, 18), sf);
        }
    }
}

// ---------- Quick menu page: live preview and position picker ----------
// The menu at its real size (shrunk only when the box is too small) over the user's own screen (ScreenPic, memory only;
// a flat colour without it), held against the same side / corner of the box as it will be on the screen.
public class MenuPreview : Control {
    Bitmap menu; int pos = 3; float opacity = 1f;
    public MenuPreview() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        ScreenPic.Changed += Repaint;
    }
    void Repaint(object s, EventArgs e) { if (!IsDisposed) Invalidate(); }
    // Takes ownership of the picture.
    public void Set(Bitmap m, int position, float alpha) {
        if (menu != null && menu != m) menu.Dispose();
        menu = m; pos = position; opacity = Math.Max(0.4f, Math.Min(1f, alpha));
        Invalidate();
    }
    public RectangleF MenuRect() {
        if (menu == null) return RectangleF.Empty;
        float k = Math.Min(1f, Math.Min(Width / (float)menu.Width, Height / (float)menu.Height));
        var s = new Size((int)(menu.Width * k), (int)(menu.Height * k));
        Point p = QuickMenu.Place(new Rectangle(0, 0, Width, Height), s, pos, QuickMenu.MarginFor(s.Width));
        return new RectangleF(p.X, p.Y, s.Width, s.Height);
    }
    protected override void OnPaint(PaintEventArgs e) {
        var g = e.Graphics;
        var r = ClientRectangle;
        if (!ScreenPic.Fill(g, r, 1f)) using (var b = new LinearGradientBrush(r, Color.FromArgb(52, 66, 74), Color.FromArgb(38, 44, 30), 90f)) g.FillRectangle(b, r);
        if (menu == null) return;
        g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
        using (var ia = new ImageAttributes()) {
            var cm = new ColorMatrix(); cm.Matrix33 = opacity; ia.SetColorMatrix(cm);
            var m = MenuRect();
            g.DrawImage(menu, new PointF[] { new PointF(m.X, m.Y), new PointF(m.Right, m.Y), new PointF(m.X, m.Bottom) }, new RectangleF(0, 0, menu.Width, menu.Height), GraphicsUnit.Pixel, ia);
        }
    }
    protected override void Dispose(bool disposing) { if (disposing) { ScreenPic.Changed -= Repaint; if (menu != null) { menu.Dispose(); menu = null; } } base.Dispose(disposing); }
}

// 3 x 3 grid of screen positions (0 = top left ... 8 = bottom right): click a cell, or use the arrow keys.
public class PositionPicker : Control {
    int val = 3, over = -1;
    public event EventHandler Changed;
    public PositionPicker() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.Selectable, true);
        TabStop = true; Cursor = Cursors.Hand; Size = new Size(132, 84);
    }
    public int Value { get { return val; } set { val = Math.Max(0, Math.Min(8, value)); Invalidate(); } }
    void Pick(int v) { if (v < 0 || v > 8 || v == val) return; val = v; Invalidate(); if (Changed != null) Changed(this, EventArgs.Empty); }
    RectangleF Cell(int i) { float w = (Width - 2) / 3f, h = (Height - 2) / 3f; return new RectangleF(1 + (i % 3) * w + 2, 1 + (i / 3) * h + 2, w - 4, h - 4); }
    int At(Point p) { int c = Math.Max(0, Math.Min(2, p.X * 3 / Math.Max(1, Width))), r = Math.Max(0, Math.Min(2, p.Y * 3 / Math.Max(1, Height))); return r * 3 + c; }
    protected override void OnMouseMove(MouseEventArgs e) { int a = At(e.Location); if (a != over) { over = a; Invalidate(); } base.OnMouseMove(e); }
    protected override void OnMouseLeave(EventArgs e) { over = -1; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) { Focus(); if (e.Button == MouseButtons.Left) Pick(At(e.Location)); base.OnMouseDown(e); }
    protected override bool IsInputKey(Keys k) { return k == Keys.Left || k == Keys.Right || k == Keys.Up || k == Keys.Down || base.IsInputKey(k); }
    protected override void OnKeyDown(KeyEventArgs e) {
        if (e.KeyCode == Keys.Left && val % 3 > 0) Pick(val - 1);
        else if (e.KeyCode == Keys.Right && val % 3 < 2) Pick(val + 1);
        else if (e.KeyCode == Keys.Up) Pick(val - 3);
        else if (e.KeyCode == Keys.Down) Pick(val + 3);
        base.OnKeyDown(e);
    }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
    protected override void OnPaint(PaintEventArgs e) {
        var g = e.Graphics; g.Clear(Th.BgOf(this)); g.SmoothingMode = SmoothingMode.AntiAlias;
        for (int i = 0; i < 9; i++) {
            var r = Cell(i);
            if (i == val) r.Inflate(1.5f, 1.5f);   // selected = bigger
            using (var p = new GraphicsPath()) {
                p.AddPolygon(new PointF[] { new PointF(r.X + 5, r.Y), new PointF(r.Right, r.Y), new PointF(r.Right - 5, r.Bottom), new PointF(r.X, r.Bottom) });
                using (var b = new SolidBrush(i == val ? Th.Accent : (i == over ? Th.OffTrackC : Th.Card2))) g.FillPath(b, p);
            }
        }
        if (Focused) using (var pen = new Pen(Th.Text)) g.DrawRectangle(pen, 0, 0, Width - 1, Height - 1);
    }
}

// ---------- On-screen notices (module hotkeys, overlay on / off, alerts) ----------
// One look for every notice over the game: a rounded dark card with a 1 px rim (a faint dark line outside so it holds on
// bright maps), a small white duotone icon on its own tile (same icons as the modules), a title and one short secondary
// line in Inter. No glow, no shadow halo. Cards fade and slide in from above, stack (newest under the others), and fade
// out. The windows are click-through, topmost, never activated, kept on screen (ScreenFit) and hidden from capture in
// streamer mode (CaptureGuard: they are not stream overlays).
public static class NoticeCard {
    public const int IconBox = 30, MinW = 220, MaxW = 440;
    static Font fT, fS;
    public static Font TitleFont { get { if (fT == null) fT = LayeredWin.Px(Th.H(10f), 13f); return fT; } }
    public static Font SubFont { get { if (fS == null) fS = LayeredWin.Px(Th.F(9.5f, FontStyle.Regular), 12.5f); return fS; } }
    public static Color Surface { get { return Color.FromArgb(250, Th.PlateBg); } }
    // secondary line colour: 0 muted, 1 good (green), 2 bad (red), 3 white
    public static Color Tone(int tone) {
        switch (tone) { case 1: return Th.Ok; case 2: return Color.FromArgb(255, 108, 108); case 3: return Th.PlateInk; default: return Th.NPlate(170, 174, 164); }
    }
    static Graphics probe;
    static float W(string s, Font f) { if (probe == null) { probe = Graphics.FromImage(new Bitmap(1, 1)); probe.TextRenderingHint = TextRenderingHint.AntiAliasGridFit; } return LayeredWin.Measure(probe, s, f); }
    // Body text wraps (up to 4 lines): a long notice is never cut off.
    static float SubH(string sub, float w) {
        if (string.IsNullOrEmpty(sub)) return 0;
        W("", SubFont);
        using (var sf = Wrap()) return Math.Min(70f, (float)Math.Ceiling(probe.MeasureString(sub, SubFont, new SizeF(w + 1f, 200f), sf).Height));
    }
    static StringFormat Wrap() { var f = new StringFormat(StringFormat.GenericTypographic); f.FormatFlags &= ~StringFormatFlags.NoWrap; f.FormatFlags &= ~StringFormatFlags.LineLimit; f.Trimming = StringTrimming.EllipsisWord; return f; }
    const float Left = 12 + IconBox + 18, RightPad = 20;
    public static Size Measure(string title, string sub) {
        float tw = W(title ?? "", TitleFont), sw = string.IsNullOrEmpty(sub) ? 0 : W(sub, SubFont);
        int w = (int)Math.Ceiling(Left + Math.Max(tw, sw) + RightPad + 2);
        w = Math.Max(MinW, Math.Min(MaxW, w));
        if (string.IsNullOrEmpty(sub)) return new Size(w, 46);
        return new Size(w, (int)Math.Max(56f, SubH(sub, w - Left - RightPad) + 38f));
    }
    // The app's slanted outline (like its primary button): same lean on every notice.
    public static float Skew(float h) { return Math.Min(10f, h * 0.2f); }
    static PointF[] Quad(float x0, float x1, float y, float h, float s) { return new PointF[] { new PointF(x0 + s, y), new PointF(x1 + s, y), new PointF(x1, y + h), new PointF(x0, y + h) }; }
    // Angular sweep, the language of Activate: p 0..1 uncovers the card from the left behind a slanted lime edge;
    // leaving = the same edge crosses again and takes it away. Call before drawing the card; returns the state to restore.
    public static GraphicsState Sweep(Graphics g, RectangleF r, float p, bool leaving) {
        var st = g.Save();
        float s = Skew(r.Height) * 2f, x = r.X - s + (r.Width + 2 * s) * MAnim.Clamp(leaving ? 1f - p : p);
        var path = new GraphicsPath();
        if (leaving) path.AddPolygon(Quad(x, r.Right + s, r.Y - 2, r.Height + 4, s));
        else path.AddPolygon(Quad(r.X - s - 2, x, r.Y - 2, r.Height + 4, s));
        using (path) g.SetClip(path, CombineMode.Intersect);
        return st;
    }
    public static void SweepEdge(Graphics g, RectangleF r, float p, bool leaving, Color c) {
        if (p <= 0.01f || p >= 0.99f) return;
        float s = Skew(r.Height) * 2f, x = r.X - s + (r.Width + 2 * s) * MAnim.Clamp(leaving ? 1f - p : p);
        var st = g.Save(); g.SetClip(r, CombineMode.Intersect); g.SmoothingMode = SmoothingMode.AntiAlias;
        using (var b = new SolidBrush(c)) g.FillPolygon(b, Quad(x - (leaving ? 0 : 7), x + (leaving ? 7 : 0), r.Y, r.Height, s * (r.Height / (r.Height + 4))));
        g.Restore(st);
    }
    public static Color BlockColor(string icon, int tone) { return (icon == "warn" || tone == 2) ? Th.Bad : Th.Accent; }
    // Card in r at opacity a (0..1): near-black slanted plate, lime (or red) slanted icon block, Bahnschrift title.
    public static void Draw(Graphics g, RectangleF r, string icon, string title, string sub, int tone, float a) {
        if (a <= 0.004f) return;
        g.SmoothingMode = SmoothingMode.AntiAlias; g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
        Func<Color, float, Color> A = delegate(Color c, float k) { return Color.FromArgb(Math.Max(0, Math.Min(255, (int)(c.A * k * a))), c.R, c.G, c.B); };
        float s = Skew(r.Height);
        PointF[] card = Quad(r.X, r.Right - s, r.Y, r.Height - 1, s);
        using (var b = new SolidBrush(A(Surface, 1f))) g.FillPolygon(b, card);
        using (var b = new SolidBrush(A(BlockColor(icon, tone), 1f))) g.FillPolygon(b, Quad(r.X, r.X + 12 + IconBox - s / 2f, r.Y, r.Height - 1, s));
        using (var pen = new Pen(A(Color.FromArgb(255, 56, 60, 52), 1f))) g.DrawPolygon(pen, card);
        Color ink = (icon == "warn" || tone == 2) ? Color.White : Th.Ink;
        ModuleIcons.Draw(g, string.IsNullOrEmpty(icon) ? "info" : icon, new RectangleF(r.X + 13, r.Y + (r.Height - 22) / 2f, 22, 22), ink, a);
        g.SmoothingMode = SmoothingMode.AntiAlias; g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
        float tx = r.X + Left, tw = r.Right - RightPad + 4 - tx;
        using (var sf = LayeredWin.Fmt(StringAlignment.Near, StringAlignment.Center)) {
            if (string.IsNullOrEmpty(sub)) {
                using (var b = new SolidBrush(A(Th.PlateInk, 1f))) g.DrawString(title ?? "", TitleFont, b, new RectangleF(tx, r.Y, tw, r.Height), sf);
            } else {
                float sh = SubH(sub, r.Width - Left - RightPad), top = r.Y + (r.Height - (20 + sh)) / 2f;
                g.SmoothingMode = SmoothingMode.AntiAlias; g.TextRenderingHint = TextRenderingHint.AntiAlias;   // grid fitting opens gaps ("W hen")
                using (var b = new SolidBrush(A(Th.PlateInk, 1f))) g.DrawString(title ?? "", TitleFont, b, new RectangleF(tx, top, tw, 20), sf);
                using (var w = Wrap()) using (var b = new SolidBrush(A(Tone(tone), 1f))) g.DrawString(sub, SubFont, b, new RectangleF(tx, top + 20, tw, sh + 2), w);
            }
        }
    }
    public static Bitmap Picture(string icon, string title, string sub, int tone) {
        Size s = Measure(title, sub); int m = 4;
        var bmp = new Bitmap(s.Width + 2 * m, s.Height + 2 * m, PixelFormat.Format32bppPArgb);
        using (var g = Graphics.FromImage(bmp)) { g.Clear(Color.Transparent); Draw(g, new RectangleF(m, m, s.Width, s.Height), icon, title, sub, tone, 1f); }
        return bmp;
    }
}

// Notice windows share the top centre of the primary screen: each one sits under the ones shown before it.
public static class NoticeStack {
    static readonly List<Form> order = new List<Form>();
    static readonly Dictionary<Form, int> heights = new Dictionary<Form, int>();
    public const int Top = 18, Gap = 8;
    public static event EventHandler Changed;
    public static void Set(Form f, int h) {
        bool ch = false;
        if (!order.Contains(f)) { order.Add(f); ch = true; }
        int old; if (!heights.TryGetValue(f, out old) || old != h) { heights[f] = h; ch = true; }
        if (ch && Changed != null) Changed(f, EventArgs.Empty);
    }
    public static void Remove(Form f) { if (order.Remove(f)) { heights.Remove(f); if (Changed != null) Changed(f, EventArgs.Empty); } }
    public static int OffsetFor(Form f) {
        int y = 0;
        foreach (Form o in order.ToArray()) { if (o == f) break; int h; if (!o.IsDisposed && heights.TryGetValue(o, out h)) y += h + Gap; }
        return y;
    }
    public static int Count { get { return order.Count; } }
}

// Module notices ("Crosshair / On" when a hotkey switches it), docs\looksnimations-2.html number 9: a dark tag with the
// name and a lime state block slides in from the right edge of the screen, waits, slides back. One window, several tags
// stacked; a notice with the same title replaces the one already shown. Longer messages use the NoticeCard.
public class QuickOsd : Form {
    class N { public string Icon = "", Title = "", Sub = ""; public int Tone; public float A, Y; public bool Leaving; public int Until; }
    readonly List<N> list = new List<N>();
    FrameTimer tm = new FrameTimer();
    public int HoldMs = 1800;
    public const int MaxCards = 4, M = 6, TagH = 44;
    static Font fTag, fState;
    static bool IsTag(string sub) { return !string.IsNullOrEmpty(sub) && sub.Length <= 16; }
    static Size SizeOf(string title, string sub) {
        if (!IsTag(sub)) return NoticeCard.Measure(title, sub);
        if (fTag == null) { fTag = LayeredWin.Px(Th.H(10f), 16f); fState = LayeredWin.Px(Th.H(10f), 17f); }
        float tw = Math.Min(300f, TextFx.Adv(title ?? "", fTag)), sw = TextFx.Adv(sub, fState);
        return new Size((int)Math.Ceiling(16 + tw + 16 + Math.Max(58f, sw + 36)), TagH);
    }
    static void DrawTag(Graphics g, RectangleF r, string title, string sub, int tone) {
        g.SmoothingMode = SmoothingMode.AntiAlias; g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
        float k = NoticeCard.Skew(r.Height);
        var plate = new PointF[] { new PointF(r.X + k, r.Y), new PointF(r.Right - 1, r.Y), new PointF(r.Right - 1 - k, r.Bottom - 1), new PointF(r.X, r.Bottom - 1) };
        using (var b = new SolidBrush(Color.FromArgb(250, Th.PlateBg))) g.FillPolygon(b, plate);
        float bw = Math.Max(58f, TextFx.Adv(sub, fState) + 36);
        var block = new RectangleF(r.Right - bw, r.Y, bw, r.Height);
        Color fill = tone == 1 ? Th.Accent : tone == 2 ? Th.Bad : Th.NPlate(51, 54, 47);
        using (var b = new SolidBrush(fill)) g.FillPolygon(b, new PointF[] { new PointF(block.X + k, r.Y), new PointF(r.Right - 1, r.Y), new PointF(r.Right - 1 - k, r.Bottom - 1), new PointF(block.X, r.Bottom - 1) });
        using (var pen = new Pen(Color.FromArgb(255, 56, 60, 52))) g.DrawPolygon(pen, plate);
        using (var sf = LayeredWin.Fmt(StringAlignment.Near, StringAlignment.Center))
        using (var b = new SolidBrush(Th.PlateInk)) g.DrawString(title ?? "", fTag, b, new RectangleF(r.X + 16, r.Y + 1, block.X - r.X - 24, r.Height), sf);
        using (var sf = LayeredWin.Fmt(StringAlignment.Center, StringAlignment.Center))
        using (var b = new SolidBrush(tone == 1 ? Th.Ink : Th.PlateInk)) g.DrawString(sub, fState, b, new RectangleF(block.X, r.Y + 1, block.Width, r.Height), sf);
    }
    public QuickOsd() {
        FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual; TopMost = true;
        Size = new Size(320, 70);
        tm.Interval = 15;
        float last = float.NaN;
        tm.Tick += delegate {
            if (!Advance(HeroPanel.AnimationsOn ? 0.8f : 100f)) { tm.Stop(); last = float.NaN; Hide(); return; }
            float now = list.Count * 1000f; foreach (N n in list) now += n.A * 31f + n.Y;
            if (now != last) { last = now; Render(); }   // nothing is redrawn while the tags only wait
        };
    }
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams { get { var p = base.CreateParams; p.ExStyle |= LayeredWin.ExOverlay; return p; } }
    protected override void WndProc(ref Message m) { if (m.Msg == 0x21) { m.Result = (IntPtr)3; return; } base.WndProc(ref m); }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); TestShade.Cloak(Handle); try { CaptureGuard.Guard(this); } catch (Exception) { } }
    public int Count { get { return list.Count; } }
    public string[] Titles { get { var t = new string[list.Count]; for (int i = 0; i < t.Length; i++) t[i] = list[i].Title; return t; } }
    public string[] Subs { get { var t = new string[list.Count]; for (int i = 0; i < t.Length; i++) t[i] = list[i].Sub; return t; } }
    static bool Has(string lower, string word) { return lower.Contains(word.ToLowerInvariant()); }
    public static string IconFor(string title) {
        string t = (title ?? "").ToLowerInvariant();
        // the titles arrive translated: the French (or other) words of the same modules count too
        if (t.Contains("crosshair") || Has(t, L.T("Crosshair"))) return "crosshair";
        if (t.Contains("stats") || t.Contains("performance") || t.Contains("session")) return "stats";
        if (t.Contains("decor") || Has(t, L.T("Decor"))) return "decor";
        if (t.Contains("overlay") || Has(t, L.T("On-screen keys"))) return "overlays";
        if (t.Contains("tryhard") || t.Contains("screen") || t == "active" || t.Contains("back to normal") || Has(t, L.T("Back to normal"))) return "screen";
        return "info";
    }
    // Adds / updates a card without showing anything (tests, snapshots, headless).
    public void Prepare(string t, string s, bool isOn) { Prepare(IconFor(t), t, s, isOn ? 1 : 0); }
    public void Prepare(string icon, string t, string s, int tone) {
        N n = null;
        foreach (N x in list) if (x.Title == (t ?? "") && !x.Leaving) { n = x; break; }
        if (n == null) {
            n = new N(); n.Y = Stacked(list.Count); list.Add(n);
            int live = 0; foreach (N x in list) if (!x.Leaving) live++;
            for (int i = 0; i < list.Count && live > MaxCards; i++) if (!list[i].Leaving) { list[i].Leaving = true; live--; }
        }
        n.Icon = icon ?? ""; n.Title = t ?? ""; n.Sub = s ?? ""; n.Tone = tone; n.Until = Environment.TickCount + HoldMs;
    }
    public void Notify(string t, string s, bool isOn) { Notify(IconFor(t), t, s, isOn ? 1 : 0); }
    public void Notify(string icon, string t, string s, int tone) {
        Prepare(icon, t, s, tone);
        if (!IsHandleCreated) CreateHandle();
        if (!Visible) Show();
        tm.Start(); Render();
    }
    float Stacked(int index) { float y = 0; for (int i = 0; i < index && i < list.Count; i++) if (!list[i].Leaving || list[i].A > 0.05f) y += SizeOf(list[i].Title, list[i].Sub).Height + NoticeStack.Gap; return y; }
    // One animation step (k = step size factor; tests pass a large k to jump). False when nothing is left.
    public bool Advance(float k) {
        int now = Environment.TickCount;
        foreach (N n in list) { if (!n.Leaving && now - n.Until >= 0) n.Leaving = true; }
        float y = 0;
        for (int i = 0; i < list.Count; i++) {
            N n = list[i];
            Th.Approach(ref n.A, n.Leaving ? 0f : 1f, Math.Min(1f, (n.Leaving ? 0.16f : 0.22f) * k));
            Th.Approach(ref n.Y, y, Math.Min(1f, 0.25f * k));
            if (!n.Leaving || n.A > 0.05f) y += SizeOf(n.Title, n.Sub).Height + NoticeStack.Gap;
        }
        list.RemoveAll(delegate(N n) { return n.Leaving && n.A <= 0.01f; });
        return list.Count > 0;
    }
    // Every card fully shown (tests and design checks).
    public Bitmap Snapshot() {
        var keep = new float[list.Count]; for (int i = 0; i < list.Count; i++) { keep[i] = list[i].A; list[i].A = 1f; }
        try { float y = 0; foreach (N n in list) { n.Y = y; y += SizeOf(n.Title, n.Sub).Height + NoticeStack.Gap; } return Compose(); }
        finally { for (int i = 0; i < list.Count; i++) list[i].A = keep[i]; }
    }
    public void SaveSnapshot(string path) { using (var b = Snapshot()) b.Save(path, ImageFormat.Png); }
    // The right edge of the picture is the right edge of the screen: a tag sliding out is cut there.
    Bitmap Compose() {
        int w = 1, h = 0;
        foreach (N n in list) { Size s = SizeOf(n.Title, n.Sub); w = Math.Max(w, s.Width); h = Math.Max(h, (int)Math.Ceiling(n.Y) + s.Height); }
        var bmp = new Bitmap(w + M, Math.Max(1, h) + 2 * M, PixelFormat.Format32bppPArgb);
        using (var g = Graphics.FromImage(bmp)) {
            g.Clear(Color.Transparent);
            foreach (N n in list) {
                Size s = SizeOf(n.Title, n.Sub);
                float t = Math.Max(0f, Math.Min(1f, n.A)), ease = 1f - (1f - t) * (1f - t) * (1f - t);
                var r = new RectangleF(bmp.Width - s.Width, M + n.Y, s.Width, s.Height);
                if (ease <= 0.004f) continue;
                float p = n.Leaving ? t : ease;
                var st = NoticeCard.Sweep(g, r, p, n.Leaving);
                if (IsTag(n.Sub)) DrawTag(g, r, n.Title, n.Sub, n.Tone);
                else NoticeCard.Draw(g, r, n.Icon, n.Title, n.Sub, n.Tone, 1f);
                g.Restore(st);
                NoticeCard.SweepEdge(g, r, p, n.Leaving, NoticeCard.BlockColor(n.Icon, n.Tone));
            }
        }
        return bmp;
    }
    void Render() {
        if (!IsHandleCreated || !Visible) return;
        Rectangle area = ScreenFit.Primary;
        using (var bmp = Compose()) {
            Point p = ScreenFit.Clamp(new Point(area.Right - bmp.Width, area.Y + NoticeStack.Top - M), bmp.Size, area);
            LayeredWin.Push(Handle, bmp, p, 255);
        }
    }
    protected override void Dispose(bool disposing) { if (disposing) tm.Stop(); base.Dispose(disposing); }
}

// "Press a key combo" field: click, press the keys, done. Esc cancels, Backspace / Delete or the x clears.
// Raises CaptureChanged when capture starts / ends (the app suspends its own global hotkeys meanwhile, otherwise
// Windows would swallow the keys that are already registered) and Committed when the value changes.
public class HotkeyBox : Control {
    [DllImport("user32.dll")] static extern short GetKeyState(int vk);
    string val = "", err = ""; bool cap, hover, hoverX; int errUntil; Timer tm = new Timer();
    public string Placeholder = L.T("Set a shortcut");
    public event EventHandler Committed, CaptureChanged;
    public HotkeyBox() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.Selectable, true);
        TabStop = true; Cursor = Cursors.Hand; Size = new Size(170, 30); Font = Th.F(9.5f, FontStyle.Regular);
        tm.Interval = 120; tm.Tick += delegate { if (!cap && Environment.TickCount > errUntil) { err = ""; tm.Stop(); } Invalidate(); };
    }
    public string Value { get { return val; } set { val = value ?? ""; Invalidate(); } }
    public bool Capturing { get { return cap; } }
    public void ShowError(string m) { err = m ?? ""; errUntil = Environment.TickCount + 2200; tm.Start(); Invalidate(); if (err.Length > 0) Fx.Shake(this); }

    void Begin() { if (cap) return; cap = true; err = ""; tm.Start(); Invalidate(); if (CaptureChanged != null) CaptureChanged(this, EventArgs.Empty); }
    void End(string commit) {
        if (!cap) return;
        cap = false;
        bool changed = commit != null && commit != val;
        if (changed) val = commit;
        Invalidate();
        if (changed && Committed != null) Committed(this, EventArgs.Empty);
        if (CaptureChanged != null) CaptureChanged(this, EventArgs.Empty);
    }
    RectangleF XRect { get { return new RectangleF(Width - 26, (Height - 18) / 2f, 18, 18); } }
    protected override void OnMouseMove(MouseEventArgs e) { bool x = val.Length > 0 && !cap && XRect.Contains(e.Location); if (!hover || x != hoverX) { hover = true; hoverX = x; Invalidate(); } base.OnMouseMove(e); }
    protected override void OnMouseLeave(EventArgs e) { hover = false; hoverX = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) {
        if (e.Button == MouseButtons.Left) {
            if (!cap && val.Length > 0 && XRect.Contains(e.Location)) { val = ""; Invalidate(); if (Committed != null) Committed(this, EventArgs.Empty); }
            else if (cap) End(null);
            else { Focus(); Begin(); }
        }
        base.OnMouseDown(e);
    }
    protected override void OnLostFocus(EventArgs e) { End(null); base.OnLostFocus(e); }
    protected override bool IsInputKey(Keys k) { return cap || base.IsInputKey(k); }
    protected override bool ProcessCmdKey(ref Message msg, Keys keyData) {
        if (!cap) return base.ProcessCmdKey(ref msg, keyData);
        Keys k = keyData & Keys.KeyCode; Keys mods = keyData & Keys.Modifiers;
        bool win = (GetKeyState(0x5B) & 0x8000) != 0 || (GetKeyState(0x5C) & 0x8000) != 0;
        if (k == Keys.Escape && mods == Keys.None) { End(null); return true; }
        if ((k == Keys.Back || k == Keys.Delete) && mods == Keys.None && !win) { End(""); return true; }
        if (IsModifier(k)) { Invalidate(); return true; }
        string name = KeyName(k);
        if (name == null) { ShowError(L.T("That key can't be used")); return true; }
        bool anyMod = mods != Keys.None || win;
        if (!anyMod && !BareAllowed(k)) { ShowError(L.T("Add Ctrl or Alt")); return true; }
        End(Combo(mods, win, name));
        return true;
    }
    protected override void OnKeyUp(KeyEventArgs e) { if (cap) Invalidate(); base.OnKeyUp(e); }

    static bool IsModifier(Keys k) {
        return k == Keys.ControlKey || k == Keys.ShiftKey || k == Keys.Menu || k == Keys.LWin || k == Keys.RWin ||
               k == Keys.LControlKey || k == Keys.RControlKey || k == Keys.LShiftKey || k == Keys.RShiftKey || k == Keys.LMenu || k == Keys.RMenu;
    }
    public static string Combo(Keys mods, bool win, string key) {
        var parts = new List<string>();
        if ((mods & Keys.Control) != 0) parts.Add("Ctrl");   /*i18n-ok*/
        if ((mods & Keys.Alt) != 0) parts.Add("Alt");   /*i18n-ok*/
        if ((mods & Keys.Shift) != 0) parts.Add("Shift");   /*i18n-ok*/
        if (win) parts.Add("Win");   /*i18n-ok*/
        if (key != null) parts.Add(key);
        return string.Join(" + ", parts.ToArray());
    }
    // Shown form of a combo ("Shift" -> "Maj" in French). Display only: Value keeps the English names.
    static string Pretty(string v) {
        string[] p = v.Split(new string[] { " + " }, StringSplitOptions.None);
        for (int i = 0; i < p.Length; i++) {
            switch (p[i]) {
                case "Shift": p[i] = L.T("Shift", "key"); break;
                case "Win": p[i] = L.T("Win", "key"); break;
                case "Insert": p[i] = L.T("Insert", "key"); break;
                case "Home": p[i] = L.T("Home", "key"); break;
                case "End": p[i] = L.T("End", "key"); break;
                case "PageUp": p[i] = L.T("PageUp", "key"); break;
                case "PageDown": p[i] = L.T("PageDown", "key"); break;
            }
        }
        return string.Join(" + ", p);
    }
    // Keys that can be bound. null = not allowed.
    public static string KeyName(Keys k) {
        if (k >= Keys.A && k <= Keys.Z) return ((char)('A' + (k - Keys.A))).ToString();
        if (k >= Keys.D0 && k <= Keys.D9) return ((char)('0' + (k - Keys.D0))).ToString();
        if (k >= Keys.F1 && k <= Keys.F24) return "F" + (1 + (k - Keys.F1));
        if (k >= Keys.NumPad0 && k <= Keys.NumPad9) return "Num " + (k - Keys.NumPad0);   /*i18n-ok*/
        switch (k) {
            case Keys.Insert: return "Insert"; case Keys.Home: return "Home"; case Keys.End: return "End";   /*i18n-ok*/
            case Keys.PageUp: return "PageUp"; case Keys.PageDown: return "PageDown";   /*i18n-ok*/
        }
        return null;
    }
    // Keys that may be used without a modifier (they never type text).
    public static bool BareAllowed(Keys k) { return (k >= Keys.F1 && k <= Keys.F24) || k == Keys.Insert || k == Keys.Home || k == Keys.End || k == Keys.PageUp || k == Keys.PageDown; }

    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); g.Clear(Th.BgOf(this));
        var r = new RectangleF(0.5f, 0.5f, Width - 1, Height - 1);
        using (var p = Th.Cut(r, 9)) {
            if (cap) Th.Glow(g, p, Th.Accent, 4, 0.5f);
            using (var b = new SolidBrush(cap ? Th.Mix(Th.Card2, Th.Accent, 0.06f) : Th.Card2)) g.FillPath(b, p);
            using (var pen = new Pen(cap ? Th.Accent : (hover ? Th.Mix(Th.Line, Th.Muted, 0.5f) : Th.Line))) g.DrawPath(pen, p);
        }
        string t; Color c;
        if (err.Length > 0) { t = err; c = Th.Bad; }
        else if (cap) {
            bool win = (GetKeyState(0x5B) & 0x8000) != 0 || (GetKeyState(0x5C) & 0x8000) != 0;
            string held = Combo(Control.ModifierKeys, win, null);
            t = held.Length > 0 ? Pretty(held) + " + ..." : L.T("Press a key combo"); c = held.Length > 0 ? Th.Text : Th.Muted;
        }
        else if (val.Length > 0) { t = Pretty(val); c = Th.Text; }
        else { t = Placeholder; c = Th.Muted; }
        using (var sf = new StringFormat { LineAlignment = StringAlignment.Center, Trimming = StringTrimming.EllipsisCharacter, FormatFlags = StringFormatFlags.NoWrap })
        using (var f = (val.Length > 0 && !cap && err.Length == 0) ? Th.Semi(9.5f) : Th.F(9.5f, FontStyle.Regular))
        using (var b = new SolidBrush(c)) g.DrawString(t, f, b, new RectangleF(10, 0, Width - 38, Height), sf);
        if (!cap && val.Length > 0 && hover) {
            var x = XRect;
            if (hoverX) using (var b = new SolidBrush(Th.Line)) g.FillEllipse(b, x);
            using (var pen = new Pen(hoverX ? Th.Text : Th.Muted, 1.5f)) {
                float cx = x.X + 9, cy = x.Y + 9;
                g.DrawLine(pen, cx - 3.5f, cy - 3.5f, cx + 3.5f, cy + 3.5f); g.DrawLine(pen, cx + 3.5f, cy - 3.5f, cx - 3.5f, cy + 3.5f);
            }
        }
    }
}
