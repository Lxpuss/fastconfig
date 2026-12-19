// Decor overlays: pictures (PNG / JPG / GIF, animated GIFs play, transparency kept) and text drawn on top of the screen.
//   DecorImage     the picture, decoded once with System.Drawing from the copy in the data folder (size / frame caps)
//   DecorRenderer  one item -> a ready picture (size, rotation; text as outlined vector glyphs). Frames are cached while
//                  they fit in a memory budget, so a still picture is drawn once and a GIF costs one copy per frame.
//   DecorWindow    borderless, topmost, click-through (except in Move mode), never activated, per-pixel alpha; the GIF
//                  timer runs only while the window is visible. Placement: ScreenFit (always fully on screen).
//   DecorPreview   tile thumbnails (small game-like picture behind) and the Look card preview (plain surface, Game =
//                  false: the real look is checked with "Preview on screen"); GIF timer only while visible.
//   DecorMoveKeys  Enter / Esc while moving items (the windows never take the focus).
// Model, limits and file handling: src\core\Decor.ps1. Page: src\app\DecorPage.ps1.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.IO;
using System.Windows.Forms;

public sealed class DecorImage : IDisposable {
    MemoryStream ms; Image img; FrameDimension dim; int sel = -1;
    public int Width, Height, Frames = 1;
    public int[] Delays = new int[] { 100 };   // ms per frame
    public string Format = "";                 // png | jpg | gif
    public Image Image { get { return img; } }

    // Format from the first bytes (never from the file name).
    public static string Sniff(byte[] b) {
        if (b == null || b.Length < 12) return null;
        if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return "png";
        if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return "jpg";
        if (b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x38) return "gif";
        if (b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46 && b[8] == 0x57 && b[9] == 0x45 && b[10] == 0x42 && b[11] == 0x50) return "webp";
        return null;
    }

    // Checks a picture without keeping it. "" = fine, else a short reason for the player.
    public static string Probe(byte[] data, int maxSide, int maxFrames, out int w, out int h, out int frames, out string fmt) {
        w = 0; h = 0; frames = 0; fmt = Sniff(data);
        if (fmt == null || fmt == "webp") return global::L.T("Not a PNG, JPG or GIF picture");
        try {
            using (var s = new MemoryStream(data, false))
            using (Image i = Image.FromStream(s, false, true)) {
                w = i.Width; h = i.Height;
                frames = 1;
                foreach (Guid g in i.FrameDimensionsList) if (g == FrameDimension.Time.Guid) frames = Math.Max(1, i.GetFrameCount(FrameDimension.Time));
                if (w < 1 || h < 1) return global::L.T("This picture is empty");
                if (w > maxSide || h > maxSide) return global::L.F("Pictures up to {0} px wide and high", maxSide);
                if (frames > maxFrames) return global::L.F("GIFs up to {0} frames", maxFrames);
                if ((long)w * h * Math.Min(frames, 60) > 160L * 1000 * 1000) return global::L.T("This GIF is too big");
            }
        } catch (Exception) { return global::L.T("This picture could not be read"); }
        return "";
    }

    public static DecorImage Load(byte[] data) {
        int w, h, f; string fmt;
        string why = Probe(data, 4096, 600, out w, out h, out f, out fmt);
        if (why.Length > 0) throw new InvalidDataException(why);
        var d = new DecorImage();
        d.ms = new MemoryStream(data, false);
        d.img = Image.FromStream(d.ms, false, true);
        d.Width = d.img.Width; d.Height = d.img.Height; d.Format = fmt; d.Frames = f;
        d.Delays = new int[f];
        for (int i = 0; i < f; i++) d.Delays[i] = 100;
        if (f > 1) {
            d.dim = FrameDimension.Time;
            try {
                PropertyItem pi = d.img.GetPropertyItem(0x5100);   // frame delays, 1/100 s each (4 bytes per frame)
                for (int i = 0; i < f && i * 4 + 3 < pi.Value.Length; i++) {
                    int cs = BitConverter.ToInt32(pi.Value, i * 4);
                    d.Delays[i] = cs < 2 ? 100 : Math.Min(10000, cs * 10);   // like browsers: 0 / 1 = 100 ms
                }
            } catch (Exception) { }
        }
        return d;
    }
    public static DecorImage FromFile(string path, long maxBytes) {
        var fi = new FileInfo(path);
        if (!fi.Exists || fi.Length > maxBytes || fi.Length < 12) throw new InvalidDataException("Missing or too large");
        return Load(File.ReadAllBytes(path));
    }
    public void Select(int frame) {
        if (Frames <= 1 || img == null) return;
        frame = ((frame % Frames) + Frames) % Frames;
        if (frame == sel) return;
        img.SelectActiveFrame(dim, frame); sel = frame;
    }
    public void Dispose() { if (img != null) { img.Dispose(); img = null; } if (ms != null) { ms.Dispose(); ms = null; } }
}

public class DecorRenderer : IDisposable {
    public const int KindImage = 0, KindText = 1;
    public int Kind = KindImage;
    public DecorImage Img;                    // owned: disposed with the renderer
    public string Source = "";                // file the picture was loaded from (the page reloads only when it changes)
    public string Text = "", FontName = "Inter";
    public bool Bold, Italic, Underline;
    public Color Fill = Color.White, OutlineColor = Color.Black;
    public float Outline = 1f;                // px at 100 %: a crisp flat edge (hard, no blur)
    public bool SoftShadow;                   // an extra soft blurred shadow under the text / picture (off by default)
    public int Scale = 100;                   // 10..400 %
    public int Alpha = 100;                   // 10..100 % (applied by the window / preview, not baked in)
    public float Rot;                         // degrees, -180..180
    public int Pad = 12;                      // free room around the drawing (Move mode frame, pop animation)
    public const float TextEm = 40f;          // text size at 100 %
    // text: letter spacing (px at 100 %), line spacing (%), alignment of the lines (0 left, 1 centre, 2 right)
    public float Spacing; public int LineSpacing = 100; public int AlignText = 1;
    // text fill: one colour or a two-colour gradient at an angle (degrees, 90 = top to bottom)
    public bool Gradient; public Color Fill2 = Color.FromArgb(0, 217, 255); public int GradAngle = 90;
    // text: flat background pill (no shadow): colour, opacity %, corner radius and padding (px at 100 %)
    public bool Pill; public Color PillColor = Color.FromArgb(14, 14, 17); public int PillAlpha = 70, PillRadius = 12, PillPad = 10;
    // pictures: flips, shape (0 as is, 1 rounded corners, 2 circle), tint (colour + strength %), border (px at 100 %), GIF speed %
    public bool FlipH, FlipV; public int Mask;
    public Color Tint = Color.Empty; public int TintAmt;
    public float Border; public Color BorderColor = Color.White;
    public int GifSpeed = 100;
    // live text: "" | clock | session | fps | ping | stopwatch | countdown (DecorLive). The words are the template: "{}" = where the value goes.
    public string Live = "";
    // stopwatch / countdown (live text): UTC ticks of when it began (the window restarts it each time the item appears) and the countdown length.
    public long LiveStart = DateTime.UtcNow.Ticks; public int LiveSeconds = 300;
    public void RestartLive() { LiveStart = DateTime.UtcNow.Ticks; }
    public static long CacheBudget = 96L * 1024 * 1024;
    Bitmap[] cache; Bitmap scratch; int scratchFrame = -1; string painted;

    public int FrameCount { get { return Kind == KindImage && Img != null ? Img.Frames : 1; } }
    public bool Animated { get { return FrameCount > 1; } }
    public int Delay(int f) {
        if (Kind != KindImage || Img == null || Img.Frames <= 1) return 0;
        int d = Img.Delays[((f % Img.Frames) + Img.Frames) % Img.Frames];
        return Math.Max(20, (int)Math.Round(d * 100.0 / Math.Max(25, Math.Min(400, GifSpeed))));
    }

    // Settings changed: the pictures are made again on the next frame.
    // The window draws on the overlay thread while the page (and its preview) changes settings on the main thread: every
    // picture of the renderer is made under one lock, and a picture that is replaced is only disposed 3 s later (a drawing
    // that started with it is long done by then).
    readonly object gate = new object();
    readonly List<KeyValuePair<long, Bitmap>> grave = new List<KeyValuePair<long, Bitmap>>();
    void Retire(Bitmap b) { if (b != null) grave.Add(new KeyValuePair<long, Bitmap>(System.Diagnostics.Stopwatch.GetTimestamp(), b)); }
    void SweepGrave() {
        long now = System.Diagnostics.Stopwatch.GetTimestamp(), lim = 3 * System.Diagnostics.Stopwatch.Frequency;
        for (int i = grave.Count - 1; i >= 0; i--) if (now - grave[i].Key > lim) { try { grave[i].Value.Dispose(); } catch (Exception) { } grave.RemoveAt(i); }
    }
    public void Invalidate() {
        lock (gate) {
            if (cache != null) { foreach (Bitmap b in cache) Retire(b); cache = null; }
            if (scratch != null) { Retire(scratch); scratch = null; } scratchFrame = -1; painted = null;
        }
    }
    public void Dispose() { Invalidate(); if (Img != null) { Img.Dispose(); Img = null; } }

    // The words drawn now (live sources fill in their value).
    public string ShownText { get { return Kind == KindText && Live.Length > 0 ? DecorLive.Fill(Live, Text, this) : Text; } }
    // Live text: true when the value changed since the last picture (the caller then places and pushes again).
    public bool RefreshLive() {
        if (Kind != KindText || Live.Length == 0) return false;
        string s = ShownText;
        if (painted == null || s == painted) return false;
        Invalidate(); return true;
    }

    float K { get { return Math.Max(10, Math.Min(400, Scale)) / 100f; } }

    FontFamily Family(out FontStyle st, out bool fakeItalic) {
        st = (Bold ? FontStyle.Bold : FontStyle.Regular) | (Italic ? FontStyle.Italic : FontStyle.Regular);
        fakeItalic = false;
        FontFamily ff = null;
        if (!string.IsNullOrEmpty(FontName) && FontName != "Inter") { try { ff = new FontFamily(FontName); } catch (Exception) { ff = null; } }
        if (ff == null) { using (Font f = Th.Mk("Inter", 10f, Bold ? FontStyle.Bold : FontStyle.Regular)) ff = f.FontFamily; }
        if (!ff.IsStyleAvailable(st) && Italic) { st &= ~FontStyle.Italic; fakeItalic = true; }   // no italic face: slanted by hand
        if (!ff.IsStyleAvailable(st)) { st &= ~FontStyle.Bold; }
        if (!ff.IsStyleAvailable(st)) { st = FontStyle.Regular; if (!ff.IsStyleAvailable(st)) { using (Font f = Th.Mk("Inter", 10f, FontStyle.Regular)) ff = f.FontFamily; } }
        return ff;
    }
    [ThreadStatic] static Bitmap measureBmp; [ThreadStatic] static Graphics measureG;   // per thread (GDI+ Graphics is not shared)
    static Graphics Meas { get { if (measureG == null) { measureBmp = new Bitmap(1, 1); measureG = Graphics.FromImage(measureBmp); measureG.TextRenderingHint = TextRenderingHint.AntiAlias; } return measureG; } }
    // Lines of text as one vector path: each line placed by the alignment, letter spacing by hand, underline as a bar.
    GraphicsPath TextPath() {
        var p = new GraphicsPath(FillMode.Winding);   // winding: overlapping contours (variable fonts, letter spacing) stay filled
        string t = ShownText; if (string.IsNullOrEmpty(t)) t = " ";
        string[] lines = t.Replace("\r\n", "\n").Replace('\r', '\n').Split('\n');
        if (lines.Length > 8) Array.Resize(ref lines, 8);
        FontStyle st; bool fake; FontFamily ff = Family(out st, out fake);
        float em = TextEm * K;
        float emH = ff.GetEmHeight(st);
        float lineH = em * ff.GetLineSpacing(st) / emH * Math.Max(50, Math.Min(300, LineSpacing)) / 100f;
        float asc = em * ff.GetCellAscent(st) / emH;
        float sp = Spacing * K;
        using (var sf = new StringFormat(StringFormat.GenericTypographic))
        using (var font = new Font(ff, em, st, GraphicsUnit.Pixel)) {
            sf.FormatFlags |= StringFormatFlags.NoWrap | StringFormatFlags.MeasureTrailingSpaces;
            var widths = new float[lines.Length]; float maxW = 0;
            for (int i = 0; i < lines.Length; i++) { widths[i] = LineWidth(lines[i], font, sf, sp); maxW = Math.Max(maxW, widths[i]); }
            for (int i = 0; i < lines.Length; i++) {
                string ln = lines[i];
                float x0 = AlignText == 0 ? 0 : (AlignText == 2 ? maxW - widths[i] : (maxW - widths[i]) / 2f);
                float y0 = i * lineH;
                if (ln.Length > 0) {
                    if (Math.Abs(sp) < 0.01f) p.AddString(ln, ff, (int)st, em, new PointF(x0, y0), sf);
                    else {
                        float x = x0;
                        foreach (char c in ln) {
                            string cs = c.ToString();
                            if (c != ' ') p.AddString(cs, ff, (int)st, em, new PointF(x, y0), sf);
                            x += Meas.MeasureString(cs, font, PointF.Empty, sf).Width + sp;
                        }
                    }
                }
                if (Underline && widths[i] > 0) {
                    float th = Math.Max(1f, em * 0.065f);
                    p.AddRectangle(new RectangleF(x0, y0 + asc + em * 0.09f, widths[i], th));
                }
            }
        }
        if (fake) using (var m = new Matrix(1f, 0f, -0.2f, 1f, 0f, 0f)) p.Transform(m);
        return p;
    }
    static float LineWidth(string ln, Font f, StringFormat sf, float sp) {
        if (ln.Length == 0) return 0;
        if (Math.Abs(sp) < 0.01f) return Meas.MeasureString(ln, f, PointF.Empty, sf).Width;
        float w = 0; foreach (char c in ln) w += Meas.MeasureString(c.ToString(), f, PointF.Empty, sf).Width + sp;
        return Math.Max(0, w - sp);
    }
    float OutlinePx { get { return Kind == KindText ? Math.Max(0f, Math.Min(8f, Outline)) * K : 0f; } }
    // room for the soft shadow (offset + blur)
    float ShadowPx { get { return SoftShadow ? (float)Math.Ceiling(Math.Max(3f, 5f * K)) : 0f; } }
    float PillPx { get { return Kind == KindText && Pill ? Math.Max(0, Math.Min(40, PillPad)) * K : 0f; } }

    // Picture size on screen before rotation (a circle is a square cut from the middle).
    SizeF ImageSize {
        get {
            if (Img == null) return new SizeF(64, 64);
            float w = Img.Width * K, h = Img.Height * K;
            if (Mask == 2) { float s = Math.Min(w, h); w = s; h = s; }
            float m = Math.Max(w, h);
            if (m > 4096) { w = w * 4096 / m; h = h * 4096 / m; }
            return new SizeF(Math.Max(1, w), Math.Max(1, h));
        }
    }
    // Size of the drawing before rotation (no pad).
    public SizeF ContentSize {
        get {
            float sh = ShadowPx;
            if (Kind == KindImage) { SizeF s = ImageSize; return new SizeF(s.Width + 2 * sh, s.Height + 2 * sh); }
            using (GraphicsPath p = TextPath()) {
                RectangleF r = p.GetBounds();
                float o = OutlinePx, pp = PillPx;
                if (r.Width <= 0 || r.Height <= 0) r = new RectangleF(0, 0, TextEm * K * 0.4f, TextEm * K * 0.7f);
                return new SizeF(r.Width + 2 * o + 2 + 2 * sh + 2 * pp, r.Height + 2 * o + 2 + 2 * sh + 2 * pp);
            }
        }
    }
    // Window / picture size: rotated drawing + pad all around.
    public Size PixelSize {
        get {
            SizeF c = ContentSize;
            double a = Math.Abs(Rot) * Math.PI / 180.0, cs = Math.Abs(Math.Cos(a)), sn = Math.Abs(Math.Sin(a));
            int w = (int)Math.Ceiling(c.Width * cs + c.Height * sn - 1e-3), h = (int)Math.Ceiling(c.Width * sn + c.Height * cs - 1e-3);   // (cos 90 is not exactly 0)
            return new Size(Math.Min(8192, w + 2 * Pad), Math.Min(8192, h + 2 * Pad));
        }
    }

    // Picture of frame f (owned by the renderer: do not dispose). Alpha is NOT applied here.
    public Bitmap Frame(int f) { lock (gate) { SweepGrave(); return FrameCore(f); } }
    Bitmap FrameCore(int f) {
        int n = FrameCount; f = ((f % n) + n) % n;
        Size ps = PixelSize;
        long per = (long)ps.Width * ps.Height * 4;
        bool canCache = per * n <= CacheBudget;
        if (canCache) {
            if (cache == null || cache.Length != n) { Invalidate(); cache = new Bitmap[n]; }
            if (cache[f] == null) cache[f] = Paint(f, ps);
            return cache[f];
        }
        if (scratch == null || scratchFrame != f) { Retire(scratch); scratch = Paint(f, ps); scratchFrame = f; }
        return scratch;
    }

    Bitmap Paint(int f, Size ps) {
        var bmp = new Bitmap(Math.Max(1, ps.Width), Math.Max(1, ps.Height), PixelFormat.Format32bppPArgb);
        if (Kind == KindText) painted = ShownText;
        using (var g = Graphics.FromImage(bmp)) {
            g.Clear(Color.Transparent);
            g.SmoothingMode = SmoothingMode.AntiAlias; g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality; g.CompositingQuality = CompositingQuality.HighQuality;
            g.TranslateTransform(ps.Width / 2f, ps.Height / 2f);
            if (Math.Abs(Rot) > 0.01f) g.RotateTransform(Rot);
            if (Kind == KindImage) {
                if (Img != null) {
                    Img.Select(f);
                    SizeF s = ImageSize;
                    if (SoftShadow) PaintImageShadow(g, s, ps);
                    PaintImage(g, s, null);
                }
            } else {
                using (GraphicsPath p = TextPath()) {
                    RectangleF r = p.GetBounds();
                    float o = OutlinePx;
                    // centred, with the text origin on a whole pixel when it is not rotated (steadier, crisper edges)
                    float tx = -r.X - r.Width / 2f, ty = -r.Y - r.Height / 2f;
                    if (Math.Abs(Rot) <= 0.01f) { tx = (float)Math.Round(ps.Width / 2f + tx) - ps.Width / 2f; ty = (float)Math.Round(ps.Height / 2f + ty) - ps.Height / 2f; }
                    using (var m = new Matrix()) { m.Translate(tx, ty); p.Transform(m); }
                    RectangleF tb = p.GetBounds();
                    if (Pill) PaintPill(g, tb, o);
                    if (SoftShadow) PaintSoftShadow(g, p, o, ps);
                    // outline: a flat hard edge in one colour (pen centred on the glyph edge, the fill covers its inner half)
                    if (o > 0.05f) using (var pen = new Pen(OutlineColor, o * 2f)) { pen.LineJoin = LineJoin.Round; g.DrawPath(pen, p); }
                    using (Brush b = FillBrush(tb)) g.FillPath(b, p);
                }
            }
        }
        return bmp;
    }
    // Rainbow text: the fill runs through the hues (speed and phase come from the window), saturation and how many hues
    // are spread across the letters (0 = the whole text one colour, 1 = a full turn from the first letter to the last).
    public float RainbowSat = 1f, RainbowSpread = 0f; float rbHue = float.NaN;
    public static Color Hsv(float h, float s, float v) {
        h = ((h % 360f) + 360f) % 360f; s = Math.Max(0f, Math.Min(1f, s)); v = Math.Max(0f, Math.Min(1f, v));
        float c = v * s, x = c * (1 - Math.Abs((h / 60f) % 2 - 1)), m = v - c, r = 0, g = 0, b = 0;
        if (h < 60) { r = c; g = x; } else if (h < 120) { r = x; g = c; } else if (h < 180) { g = c; b = x; }
        else if (h < 240) { g = x; b = c; } else if (h < 300) { r = x; b = c; } else { r = c; b = x; }
        return Color.FromArgb((int)Math.Round((r + m) * 255), (int)Math.Round((g + m) * 255), (int)Math.Round((b + m) * 255));
    }
    // One frame of the text with the rainbow at 'hue' degrees (not cached; the window asks for it ~30 times a second).
    public Bitmap PaintRainbow(float hue) {
        lock (gate) {
            rbHue = hue;
            try { return Paint(0, PixelSize); } finally { rbHue = float.NaN; }
        }
    }
    Brush FillBrush(RectangleF tb) {
        if (!float.IsNaN(rbHue)) {
            if (RainbowSpread < 0.01f || tb.Width < 2) return new SolidBrush(Hsv(rbHue, RainbowSat, 1f));
            var rr0 = RectangleF.Inflate(tb, 1, 1);
            var lb = new LinearGradientBrush(rr0, Color.White, Color.White, 0f, false);
            var cb = new ColorBlend(13); cb.Positions = new float[13]; cb.Colors = new Color[13];
            for (int i = 0; i < 13; i++) { cb.Positions[i] = i / 12f; cb.Colors[i] = Hsv(rbHue + RainbowSpread * 360f * i / 12f, RainbowSat, 1f); }
            lb.InterpolationColors = cb; return lb;
        }
        if (!Gradient || tb.Width < 1 || tb.Height < 1) return new SolidBrush(Fill);
        var rr = RectangleF.Inflate(tb, 1, 1);
        return new LinearGradientBrush(rr, Fill, Fill2, (float)(((GradAngle % 360) + 360) % 360), true);
    }
    void PaintPill(Graphics g, RectangleF tb, float o) {
        float pad = PillPx + o;
        var rr = RectangleF.Inflate(tb, pad, pad);
        float rad = Math.Min(Math.Max(0, PillRadius) * K, Math.Min(rr.Width, rr.Height) / 2f);
        int a = (int)Math.Round(255 * Math.Max(10, Math.Min(100, PillAlpha)) / 100.0);
        using (var b = new SolidBrush(Color.FromArgb(a, PillColor))) {
            if (rad < 0.5f) g.FillRectangle(b, rr);
            else using (var path = Th.Round(rr, rad)) g.FillPath(b, path);
        }
    }
    // The picture centred at the origin: flips, shape (clip), tint, border. ia = null: normal colours.
    void PaintImage(Graphics g, SizeF s, ImageAttributes forced) {
        var dst = new RectangleF(-s.Width / 2f, -s.Height / 2f, s.Width, s.Height);
        var st = g.Save();
        if (FlipH || FlipV) g.ScaleTransform(FlipH ? -1f : 1f, FlipV ? -1f : 1f);
        GraphicsPath shape = ShapePath(dst);
        if (shape != null) g.SetClip(shape, CombineMode.Intersect);
        // source: a circle takes the middle square of the picture
        RectangleF src = new RectangleF(0, 0, Img.Width, Img.Height);
        if (Mask == 2) { float m = Math.Min(Img.Width, Img.Height); src = new RectangleF((Img.Width - m) / 2f, (Img.Height - m) / 2f, m, m); }
        using (var ia = forced == null ? new ImageAttributes() : null) {
            ImageAttributes use = forced ?? ia;
            if (forced == null) {
                use.SetWrapMode(WrapMode.TileFlipXY);   // clean edges when scaled
                if (Tint != Color.Empty && TintAmt > 0) use.SetColorMatrix(TintMatrix(Tint, TintAmt / 100f));
            }
            g.DrawImage(Img.Image, new Rectangle((int)Math.Round(dst.X), (int)Math.Round(dst.Y), (int)Math.Round(dst.Width), (int)Math.Round(dst.Height)),
                src.X, src.Y, src.Width, src.Height, GraphicsUnit.Pixel, use);
        }
        g.ResetClip();
        if (forced == null && Border > 0.05f) {
            float bw = Math.Max(1f, Math.Min(12f, Border) * K);
            var br = RectangleF.Inflate(dst, -bw / 2f, -bw / 2f);
            using (var pen = new Pen(BorderColor, bw)) {
                GraphicsPath bp = ShapePath(br);
                if (bp != null) { g.DrawPath(pen, bp); bp.Dispose(); } else g.DrawRectangle(pen, br.X, br.Y, br.Width, br.Height);
            }
        }
        if (shape != null) shape.Dispose();
        g.Restore(st);
    }
    GraphicsPath ShapePath(RectangleF r) {
        if (Mask == 2) { var p = new GraphicsPath(); p.AddEllipse(r); return p; }
        if (Mask == 1) return Th.Round(r, Math.Max(2f, Math.Min(r.Width, r.Height) * 0.16f));
        return null;
    }
    // Tint: the picture's lightness in the tint colour, mixed with the original by 'a' (0..1).
    public static ColorMatrix TintMatrix(Color t, float a) {
        a = Math.Max(0f, Math.Min(1f, a));
        float tr = t.R / 255f, tg = t.G / 255f, tb = t.B / 255f;
        float[] lw = { 0.299f, 0.587f, 0.114f };
        var m = new float[5][];
        for (int i = 0; i < 5; i++) m[i] = new float[5];
        for (int i = 0; i < 3; i++) {
            m[i][0] = a * lw[i] * tr + (i == 0 ? 1 - a : 0);
            m[i][1] = a * lw[i] * tg + (i == 1 ? 1 - a : 0);
            m[i][2] = a * lw[i] * tb + (i == 2 ? 1 - a : 0);
        }
        m[3][3] = 1; m[4][4] = 1;
        return new ColorMatrix(m);
    }
    void PaintImageShadow(Graphics g, SizeF s, Size ps) {
        using (var layer = new Bitmap(ps.Width, ps.Height, PixelFormat.Format32bppArgb)) {
            using (var gl = Graphics.FromImage(layer)) {
                gl.SmoothingMode = SmoothingMode.AntiAlias;
                gl.Transform = g.Transform;
                float d = Math.Max(1.5f, 2f * K);
                gl.TranslateTransform(d, d);
                using (var ia = new ImageAttributes()) {
                    var cm = new ColorMatrix(); cm.Matrix00 = 0; cm.Matrix11 = 0; cm.Matrix22 = 0;   // black, alpha kept
                    ia.SetColorMatrix(cm);
                    PaintImage(gl, s, ia);
                }
            }
            var st = g.Save();
            g.ResetTransform();
            TextFx.Halo(g, layer, Color.Black, true, 0.55f, Math.Max(2, (int)Math.Round(3 * K)));
            g.Restore(st);
        }
    }
    // Optional soft shadow (SoftShadow on): the glyph silhouette, a little lower right, blurred (shrink + stretch back).
    void PaintSoftShadow(Graphics g, GraphicsPath p, float o, Size ps) {
        using (var layer = new Bitmap(ps.Width, ps.Height, PixelFormat.Format32bppArgb)) {
            using (var gl = Graphics.FromImage(layer)) {
                gl.SmoothingMode = SmoothingMode.AntiAlias;
                gl.Transform = g.Transform;
                float d = Math.Max(1.5f, 2f * K);
                gl.TranslateTransform(d, d);
                using (var b = new SolidBrush(Color.Black)) gl.FillPath(b, p);
                if (o > 0.05f) using (var pen = new Pen(Color.Black, o * 2f)) { pen.LineJoin = LineJoin.Round; gl.DrawPath(pen, p); }
            }
            var st = g.Save();
            g.ResetTransform();
            TextFx.Halo(g, layer, Color.Black, true, 0.55f, Math.Max(2, (int)Math.Round(3 * K)));
            g.Restore(st);
        }
    }
}

// Live text values for Decor text items (pulled once a second, only while such an item is on screen).
//   clock = local time HH:mm, session = time since the game started (or since FastConfig started), fps = StatsFeed (needs
//   Real FPS on the Stats page), ping = NetSampler to the Stats ping server (its thread stops 10 s after the last ask).
public static class DecorLive {
    public static long SessionStart = DateTime.UtcNow.Ticks;   // UTC ticks; the page moves it when the game starts
    public static readonly string[] Ids = { "clock", "session", "fps", "ping", "stopwatch", "countdown" };
    public static string Value(string id) { return Value(id, true); }
    // m:ss, or h:mm:ss from one hour
    public static string Span(long s) {
        return s >= 3600 ? string.Format("{0}:{1:00}:{2:00}", s / 3600, (s / 60) % 60, s % 60) : string.Format("{0}:{1:00}", s / 60, s % 60);
    }
    // stopwatch counts up and countdown counts down (stops at 0:00) from the renderer's LiveStart; the others ignore r.
    public static string Value(string id, bool unit, DecorRenderer r) {
        if (r != null && (id == "stopwatch" || id == "countdown")) {
            long s = Math.Max(0, (DateTime.UtcNow.Ticks - r.LiveStart) / TimeSpan.TicksPerSecond);
            if (id == "countdown") s = Math.Max(0, r.LiveSeconds - s);
            return Span(s);
        }
        return Value(id, unit);
    }
    // unit = false: the bare number (a "{}" template carries its own words: "FPS {}")
    public static string Value(string id, bool unit) {
        switch (id) {
            case "clock": return DateTime.Now.ToString("HH:mm");
            case "session": return Span(Math.Max(0, (DateTime.UtcNow.Ticks - SessionStart) / TimeSpan.TicksPerSecond));
            case "fps": return (StatsFeed.Fps >= 0 ? ((int)Math.Round(StatsFeed.Fps)).ToString() : "--") + (unit ? " FPS" : "");
            case "ping": { double[] v = NetSampler.Sample(StatsFeed.Host); return (v[0] >= 0 ? ((int)Math.Round(v[0])).ToString() : "--") + (unit ? " ms" : ""); }
        }
        return "";
    }
    // The item's words as a template: "{}" is replaced by the value, else the value alone.
    public static string Fill(string id, string template) { return Fill(id, template, null); }
    public static string Fill(string id, string template, DecorRenderer r) {
        bool tpl = !string.IsNullOrEmpty(template) && template.Contains("{}");
        string v = Value(id, !tpl, r);
        if (v.Length == 0) return template ?? "";
        return tpl ? template.Replace("{}", v) : v;
    }
}

// Entrance (when an item appears) and idle animations. Cheap by design: fade, pulse and float only change the window's
// opacity / spot (the same picture is pushed again); slide moves it; pop scales and rainbow recolours a copy of the cached
// picture (~30 fps, only while the item is on screen). Nothing runs for items without an animation.
public static class DecorFx {
    public const int EnterNone = 0, EnterFade = 1, EnterSlide = 2, EnterPop = 3;
    public const int IdleNone = 0, IdlePulse = 1, IdleFloat = 2, IdleRainbow = 3;
    public const double EnterMs = 450;                      // default duration (the item can ask for 100..2000 ms, enter and exit)
    public const int FromBottom = 0, FromTop = 1, FromLeft = 2, FromRight = 3;   // the side a slide comes from / leaves to
    // Rainbow phase in degrees: speed 100 % = a full turn in 6 s. Shared = one clock for every item, so two rainbow items stay in step.
    static readonly System.Diagnostics.Stopwatch clock = System.Diagnostics.Stopwatch.StartNew();
    public static float RainbowHue(double ms, int speedPct, bool shared) {
        double t = shared ? clock.Elapsed.TotalMilliseconds : ms;
        return (float)((t / 6000.0 * 360.0 * Math.Max(10, Math.Min(400, speedPct)) / 100.0) % 360.0);
    }
    public static bool Busy(int enter, int idle, double ms) { return Busy(enter, EnterMs, idle, ms); }
    public static bool Busy(int enter, double enterMs, int idle, double ms) { return idle != IdleNone || (enter != EnterNone && ms < enterMs); }
    static double EaseOut(double t) { t = Math.Max(0, Math.Min(1, t)); return 1 - Math.Pow(1 - t, 3); }
    static double EaseIn(double t) { t = Math.Max(0, Math.Min(1, t)); return t * t * t; }
    // State at 'ms' after the item appeared: opacity factor, offset (px), scale factor, hue turn (degrees).
    public static void At(int enter, int idle, double ms, float k, out float alpha, out float dx, out float dy, out float scale, out float hue) {
        AtEx(enter, EnterMs, EnterNone, EnterMs, -1, idle, ms, k, FromBottom, out alpha, out dx, out dy, out scale, out hue);
    }
    // Same with the entrance / exit durations, the slide side and the exit: exitMsAgo < 0 = not leaving, else ms since the
    // exit started (the entrance is over by then: leaving wins). Fade / slide / pop all end fully transparent.
    public static void AtEx(int enter, double enterMs, int exit, double exitMs, double exitMsAgo, int idle, double ms, float k, int from, out float alpha, out float dx, out float dy, out float scale, out float hue) {
        alpha = 1; dx = 0; dy = 0; scale = 1; hue = 0;
        enterMs = Math.Max(1, enterMs); exitMs = Math.Max(1, exitMs);
        float vx = from == FromLeft ? -1 : from == FromRight ? 1 : 0, vy = from == FromTop ? -1 : from == FromBottom ? 1 : 0;
        if (exitMsAgo >= 0 && exit != EnterNone) {
            double e = EaseIn(exitMsAgo / exitMs);
            alpha = (float)(1 - e);
            if (exit == EnterSlide) { dx = (float)Math.Round(vx * e * 28 * k); dy = (float)Math.Round(vy * e * 28 * k); }
            else if (exit == EnterPop) scale = (float)(1 - 0.4 * e);
        } else if (enter != EnterNone && ms < enterMs) {
            double e = EaseOut(ms / enterMs);
            alpha = (float)e;
            if (enter == EnterSlide) { dx = (float)Math.Round(vx * (1 - e) * 28 * k); dy = (float)Math.Round(vy * (1 - e) * 28 * k); }
            else if (enter == EnterPop) { double t = ms / enterMs; scale = (float)(t < 0.7 ? 0.6 + 0.44 * EaseOut(t / 0.7) : 1.04 - 0.04 * ((t - 0.7) / 0.3)); }
        }
        switch (idle) {
            case IdlePulse: alpha *= (float)(0.86 + 0.14 * Math.Cos(ms / 1600.0 * 2 * Math.PI)); break;
            case IdleFloat: dy += (float)Math.Round(Math.Sin(ms / 2400.0 * 2 * Math.PI) * 4 * k); break;
            case IdleRainbow: hue = (float)((ms / 6000.0 * 360.0) % 360.0); break;
        }
    }
    // A copy of 'src' (same size) scaled about its centre and / or hue-turned. Caller disposes.
    public static Bitmap Apply(Bitmap src, float scale, float hue) {
        var b = new Bitmap(src.Width, src.Height, PixelFormat.Format32bppPArgb);
        using (var g = Graphics.FromImage(b)) {
            g.Clear(Color.Transparent);
            g.InterpolationMode = InterpolationMode.HighQualityBilinear; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            float w = src.Width * scale, h = src.Height * scale;
            var dst = new RectangleF((src.Width - w) / 2f, (src.Height - h) / 2f, w, h);
            using (var ia = new ImageAttributes()) {
                if (Math.Abs(hue) > 0.01f) ia.SetColorMatrix(HueMatrix(hue));
                g.DrawImage(src, Rectangle.Round(dst), 0, 0, src.Width, src.Height, GraphicsUnit.Pixel, ia);
            }
        }
        return b;
    }
    // Hue rotation that keeps lightness (standard luminance-preserving rotation matrix).
    public static ColorMatrix HueMatrix(float deg) {
        double a = deg * Math.PI / 180.0; float c = (float)Math.Cos(a), s = (float)Math.Sin(a);
        float lr = 0.213f, lg = 0.715f, lb = 0.072f;
        var m = new float[5][];
        m[0] = new float[] { lr + c * (1 - lr) + s * (-lr), lr + c * (-lr) + s * 0.143f, lr + c * (-lr) + s * (-(1 - lr)), 0, 0 };
        m[1] = new float[] { lg + c * (-lg) + s * (-lg), lg + c * (1 - lg) + s * 0.140f, lg + c * (-lg) + s * lg, 0, 0 };
        m[2] = new float[] { lb + c * (-lb) + s * (1 - lb), lb + c * (-lb) + s * (-0.283f), lb + c * (1 - lb) + s * lb, 0, 0 };
        m[3] = new float[] { 0, 0, 0, 1, 0 };
        m[4] = new float[] { 0, 0, 0, 0, 1 };
        return new ColorMatrix(m);
    }
}

// Move on screen: Enter (done) and Esc (undo) read straight from the keyboard state while Decor items are framed. The
// item windows never take the focus, so they cannot get key presses; a 50 ms poll runs only during Move mode. Only those
// two keys are looked at, and only their down edge after both were up once (the click that started Move mode).
public static class DecorMoveKeys {
    [System.Runtime.InteropServices.DllImport("user32.dll")] static extern short GetAsyncKeyState(int vk);
    static Timer tm; static bool armed, wasEnter, wasEsc;
    public static event EventHandler<KeyEventArgs> Pressed;
    public static bool Running { get { return tm != null && tm.Enabled; } }
    public static void Start() {
        if (tm == null) { tm = new Timer(); tm.Interval = 50; tm.Tick += delegate { Poll(Down(0x0D), Down(0x1B)); }; }
        armed = false; wasEnter = true; wasEsc = true;
        tm.Start();
    }
    public static void Stop() { if (tm != null) tm.Stop(); }
    static bool Down(int vk) { return (GetAsyncKeyState(vk) & 0x8000) != 0; }
    // One poll (tests call it directly). Returns the key that fired (Keys.None when nothing).
    public static Keys Poll(bool enter, bool esc) {
        Keys fired = Keys.None;
        if (!armed) { if (!enter && !esc) armed = true; }
        else if (enter && !wasEnter) fired = Keys.Enter;
        else if (esc && !wasEsc) fired = Keys.Escape;
        wasEnter = enter; wasEsc = esc;
        if (fired != Keys.None && Pressed != null) Pressed(null, new KeyEventArgs(fired));
        return fired;
    }
    public static void Reset() { armed = false; wasEnter = true; wasEsc = true; }
}

public class DecorWindow : OverlayForm {
    DecorRenderer r_ = new DecorRenderer();
    // The renderer is swapped on the overlay thread only (between two frames), so a frame never meets a half-swapped window.
    public DecorRenderer R { get { return r_; } set { if (OverlayThread.Hop(delegate { R = value; })) return; r_ = value; } }
    public string Title = "";
    public int PermX = 500, PermY = 500;          // per mille of the free room on the primary working area
    public event EventHandler PositionCommitted;
    public int FrameIndex;
    public int Renders;                           // count (tests: a still picture is pushed once, not every tick)
    bool edit, drag; Point pos, grab; Size lastBox;
    Timer anim = new Timer();
    // Entrance / idle animation (DecorFx) and live text: their timers run only while the window is visible.
    public int EnterFx, IdleFx, ExitFx, SlideFrom;
    public int EnterMs = 450, ExitMs = 350;       // 100..2000
    public int RainbowSpeed = 100; public bool RainbowSync;   // rainbow idle effect: speed %, one clock for all items
    DateTime shownAt = DateTime.UtcNow, exitAt; bool exiting;
    Timer fx = new Timer(), live = new Timer();

    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams {
        get { var p = base.CreateParams; p.ExStyle |= 0x80000 | 0x80 | 0x8 | 0x08000000; if (!edit) p.ExStyle |= 0x20; return p; } // layered, toolwindow, topmost, noactivate (+ transparent)
    }
    public DecorWindow() {
        FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual; TopMost = true;
        Size = new Size(10, 10);
        anim.Tick += delegate { Step(); };
        fx.Tick += delegate {
            if (exiting && (DateTime.UtcNow - exitAt).TotalMilliseconds >= ExitMs) { exiting = false; fx.Stop(); if (!IsDisposed) Hide(); return; }
            if (!FxBusy) fx.Stop();
            Render();
        };
        live.Interval = 1000;
        live.Tick += delegate { if (R == null || !Visible || IsDisposed || R.Live.Length == 0) { live.Stop(); return; } if (R.RefreshLive()) Place(); };
    }
    double FxMs { get { return (DateTime.UtcNow - shownAt).TotalMilliseconds; } }
    bool FxBusy { get { return R != null && Visible && !IsDisposed && !edit && (exiting || DecorFx.Busy(EnterFx, EnterMs, IdleFx, FxMs)); } }
    // Plays the entrance again (the item just appeared, or its animation was changed on the page).
    public void Replay() { if (OverlayThread.Hop(delegate { Replay(); })) return; exiting = false; shownAt = DateTime.UtcNow; SyncFx(); }
    // Leaves with its exit animation (fade / slide / pop over ExitMs), then hides. No exit animation, Move mode or no
    // window yet = hides at once. Show it again (or CancelExit) before the end and it stays.
    public bool Exiting { get { return exiting; } }
    public void HideAnimated() {
        if (OverlayThread.Hop(delegate { HideAnimated(); })) return;
        if (IsDisposed || !Visible) return;
        if (edit || ExitFx == DecorFx.EnterNone || !IsHandleCreated || R == null) { exiting = false; Hide(); return; }
        if (exiting) return;
        exiting = true; exitAt = DateTime.UtcNow; SyncFx(); Render();
    }
    public void CancelExit() { if (OverlayThread.Hop(delegate { CancelExit(); })) return; if (exiting) Replay(); }
    void SyncFx() {
        if (FxBusy) { fx.Interval = IdleFx == DecorFx.IdleRainbow ? 50 : 33; if (!fx.Enabled) fx.Start(); } else if (fx.Enabled) fx.Stop();
        bool wantLive = R != null && Visible && !IsDisposed && R.Live.Length > 0;
        if (wantLive && !live.Enabled) live.Start(); else if (!wantLive && live.Enabled) live.Stop();
    }
    public bool FxRunning { get { return fx.Enabled; } }
    public bool LiveRunning { get { return live.Enabled; } }
    // (streamer mode: OverlayForm.OnHandleCreated guards the window on the overlay thread)
    protected override void WndProc(ref Message m) {
        if (m.Msg == 0x21) { m.Result = (IntPtr)3; return; }   // WM_MOUSEACTIVATE -> MA_NOACTIVATE: never takes the focus
        base.WndProc(ref m);
    }
    public bool AnimRunning { get { return anim.Enabled; } }
    public bool EditMode {
        get { return edit; }
        set {
            if (edit == value) return;
            if (OverlayThread.Hop(delegate { EditMode = value; })) return;
            edit = value;
            if (IsHandleCreated) {
                int ex = Native.GetWindowLong(Handle, -20);
                ex = value ? (ex & ~0x20) : (ex | 0x20);
                Native.SetWindowLong(Handle, -20, ex);
            }
            Cursor = value && !Locked ? Cursors.SizeAll : Cursors.Default;
            if (!value) drag = false;
            Render();
        }
    }
    static class Native {
        [System.Runtime.InteropServices.DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int i);
        [System.Runtime.InteropServices.DllImport("user32.dll")] public static extern int SetWindowLong(IntPtr h, int i, int v);
    }
    Rectangle Scr { get { return ScreenFit.Primary; } }
    public Point Spot { get { return pos; } }
    // New settings in R (size, rotation, text, picture): pictures made again, anchor kept, on screen.
    public void Changed() { if (OverlayThread.Hop(delegate { Changed(); })) return; if (R == null) return; R.Invalidate(); Place(); SyncAnim(); SyncFx(); }
    protected override void ScreenChanged() { if (!drag) Place(); }
    public void Place() {
        if (OverlayThread.Hop(delegate { Place(); })) return;
        if (R == null) return;   // renderer taken back by the page before closing
        Size b = R.PixelSize;
        PermX = Math.Max(0, Math.Min(1000, PermX)); PermY = Math.Max(0, Math.Min(1000, PermY));
        pos = ScreenFit.At(Scr, b, PermX, PermY); lastBox = b;
        Render();
    }
    void SyncAnim() {
        bool want = R != null && IsHandleCreated && Visible && !IsDisposed && R.Animated;
        if (want && !anim.Enabled) { anim.Interval = Math.Max(20, R.Delay(FrameIndex)); anim.Start(); }
        else if (!want && anim.Enabled) anim.Stop();
    }
    void Step() {
        if (R == null || !Visible || IsDisposed || !R.Animated) { anim.Stop(); return; }
        FrameIndex = (FrameIndex + 1) % R.FrameCount;
        anim.Interval = Math.Max(20, R.Delay(FrameIndex));
        Render();
    }
    public void Render() {
        if (OverlayThread.Hop(delegate { Render(); })) return;
        if (R == null || !IsHandleCreated || IsDisposed || !Visible) return;
        try { RenderCore(); Renders++; OverlayThread.Frame(); }
        catch (Exception ex) { UiWatch.Log("WARN", "Decor frame failed: " + ex.Message); }   // a bad picture never reaches the message loop
    }
    void RenderCore() {
        Size b = R.PixelSize;
        if (b != lastBox && !drag) { pos = ScreenFit.At(Scr, b, PermX, PermY); lastBox = b; }
        Bitmap fr = R.Frame(FrameIndex);
        if (!edit) {
            int al = (int)(255 * Math.Max(10, Math.Min(100, R.Alpha)) / 100);
            if (EnterFx == DecorFx.EnterNone && IdleFx == DecorFx.IdleNone && !exiting) { LayeredWin.Push(Handle, fr, pos, al); return; }
            float fa, dx, dy, sc, hue;
            DecorFx.AtEx(EnterFx, EnterMs, ExitFx, ExitMs, exiting ? (DateTime.UtcNow - exitAt).TotalMilliseconds : -1, IdleFx, FxMs, Math.Max(10, Math.Min(400, R.Scale)) / 100f, SlideFrom, out fa, out dx, out dy, out sc, out hue);
            var fxAt = new Point(pos.X + (int)dx, pos.Y + (int)dy);
            int a2 = Math.Max(0, Math.Min(255, (int)Math.Round(al * fa)));
            if (IdleFx == DecorFx.IdleRainbow) {
                hue = DecorFx.RainbowHue(FxMs, RainbowSpeed, RainbowSync);
                if (R.Kind == DecorRenderer.KindText) {   // text: repainted in the rainbow (saturation, spread over the letters)
                    using (Bitmap rb = R.PaintRainbow(hue)) {
                        if (Math.Abs(sc - 1f) < 0.002f) LayeredWin.Push(Handle, rb, fxAt, a2);
                        else using (Bitmap sb = DecorFx.Apply(rb, sc, 0f)) LayeredWin.Push(Handle, sb, fxAt, a2);
                    }
                    return;
                }
            }
            if (Math.Abs(sc - 1f) < 0.002f && Math.Abs(hue) < 0.01f) LayeredWin.Push(Handle, fr, fxAt, a2);
            else using (Bitmap fxb = DecorFx.Apply(fr, sc, hue)) LayeredWin.Push(Handle, fxb, fxAt, a2);
            return;
        }
        Point at;
        using (Bitmap bmp = ComposeMove(fr, pos, Scr, out at)) LayeredWin.Push(Handle, bmp, at, 255);
    }
    // Move mode picture: the item on a dim plate with a solid white frame (dark rim for bright games) and corner grips,
    // plus a hint chip under it (above it near the bottom of the screen): the selected item says how to move and finish,
    // the others only show their name. 'at' = where the picture goes on screen (the chip can stick out of the item).
    public bool HintFocus;
    public bool Locked;                           // position locked on the page: framed in Move mode but not draggable
    public string Hint { get { return Locked ? (Title.Length > 0 ? Title + "  \u00B7  " : "") + global::L.T("Locked") : HintFocus ? (Title.Length > 0 ? Title + "  \u00B7  " : "") + global::L.T("Drag to move  \u00B7  Enter saves  \u00B7  Esc undoes") : Title; } }
    public const int ChipH = 24, ChipGap = 6;
    public Bitmap ComposeMove(Bitmap fr, Point itemAt, Rectangle scr, out Point at) {
        string hint = Hint;
        Font f = CrispText.Get(1, 12f);
        float tw = hint.Length > 0 ? CrispText.Width(hint, f, false, 0) : 0;
        var item = new Rectangle(itemAt, fr.Size);
        Rectangle chip = Rectangle.Empty;
        if (hint.Length > 0) {
            int cw = (int)Math.Ceiling(tw) + 22;
            int cx = Math.Max(scr.X, Math.Min(scr.Right - cw, item.X + (item.Width - cw) / 2));
            int cy = item.Bottom + ChipGap + ChipH <= scr.Bottom ? item.Bottom + ChipGap : item.Y - ChipGap - ChipH;
            chip = new Rectangle(cx, cy, cw, ChipH);
        }
        Rectangle all = chip.IsEmpty ? item : Rectangle.Union(item, chip);
        at = all.Location;
        var bmp = new Bitmap(Math.Max(1, all.Width), Math.Max(1, all.Height), PixelFormat.Format32bppPArgb);
        using (var g = Graphics.FromImage(bmp)) {
            g.Clear(Color.Transparent); g.SmoothingMode = SmoothingMode.AntiAlias; g.PixelOffsetMode = PixelOffsetMode.Half;
            int ox = item.X - all.X, oy = item.Y - all.Y;
            var rr = new RectangleF(ox + 2f, oy + 2f, item.Width - 4f, item.Height - 4f);
            using (var p = Th.Round(rr, 8)) {
                using (var bb = new SolidBrush(Color.FromArgb(HintFocus ? 120 : 80, 0, 0, 0))) g.FillPath(bb, p);
                g.DrawImage(fr, ox, oy, fr.Width, fr.Height);
                using (var rim = new Pen(Color.FromArgb(160, 0, 0, 0), HintFocus ? 4f : 3f)) g.DrawPath(rim, p);
                using (var pen = new Pen(Color.FromArgb(HintFocus ? 255 : 190, 255, 255, 255), HintFocus ? 2f : 1.2f)) { if (!HintFocus) pen.DashPattern = new float[] { 4f, 3f }; g.DrawPath(pen, p); }
            }
            if (HintFocus) {   // corner grips
                float k = 7f;
                foreach (PointF c in new[] { new PointF(rr.Left, rr.Top), new PointF(rr.Right, rr.Top), new PointF(rr.Left, rr.Bottom), new PointF(rr.Right, rr.Bottom) }) {
                    var q = new RectangleF(c.X - k / 2, c.Y - k / 2, k, k);
                    using (var bb = new SolidBrush(Color.White)) g.FillRectangle(bb, q);
                    using (var pen = new Pen(Color.FromArgb(200, 0, 0, 0), 1f)) g.DrawRectangle(pen, q.X, q.Y, q.Width, q.Height);
                }
            }
            if (!chip.IsEmpty) {
                var cr = new RectangleF(chip.X - all.X + 0.5f, chip.Y - all.Y + 0.5f, chip.Width - 1, chip.Height - 1);
                using (var p = Th.Round(cr, cr.Height / 2f)) {
                    using (var bb = new SolidBrush(HintFocus ? Color.FromArgb(245, 255, 255, 255) : Color.FromArgb(225, 22, 22, 26))) g.FillPath(bb, p);
                    using (var pen = new Pen(HintFocus ? Color.FromArgb(120, 0, 0, 0) : Color.FromArgb(90, 255, 255, 255), 1f)) g.DrawPath(pen, p);
                }
                g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
                float baseY = cr.Y + (cr.Height + CrispText.CapH(f)) / 2f;
                using (var tb = new SolidBrush(HintFocus ? Color.FromArgb(20, 20, 24) : Color.White)) CrispText.Draw(g, hint, f, tb, (float)Math.Round(cr.X + 11), baseY, false, 0);
            }
        }
        return bmp;
    }
    protected override void OnShown(EventArgs e) { base.OnShown(e); Place(); SyncAnim(); SyncFx(); }
    protected override void OnVisibleChanged(EventArgs e) {
        base.OnVisibleChanged(e);
        exiting = false;
        if (Visible) { shownAt = DateTime.UtcNow; if (R != null) { R.RestartLive(); R.RefreshLive(); } }   // entrance plays each time it appears
        SyncAnim(); SyncFx(); if (Visible) Render();
    }
    protected override void OnMouseDown(MouseEventArgs e) {
        if (edit && !Locked && e.Button == MouseButtons.Left) { drag = true; grab = new Point(Cursor.Position.X - pos.X, Cursor.Position.Y - pos.Y); Capture = true; }
        base.OnMouseDown(e);
    }
    protected override void OnMouseMove(MouseEventArgs e) {
        if (drag && R != null) { pos = ScreenFit.Clamp(new Point(Cursor.Position.X - grab.X, Cursor.Position.Y - grab.Y), R.PixelSize, Scr); Render(); }
        base.OnMouseMove(e);
    }
    protected override void OnMouseUp(MouseEventArgs e) {
        if (drag && R != null) {
            drag = false; Capture = false;
            ScreenFit.ToPerm(Scr, R.PixelSize, pos, out PermX, out PermY);
            OverlayThread.Raise(PositionCommitted, this);   // PowerShell handlers run on the main thread
        }
        base.OnMouseUp(e);
    }
    protected override void Dispose(bool disposing) {
        if (disposing && OverlayThread.Hop(delegate { Dispose(true); })) return;   // the timers belong to the overlay thread
        if (disposing) { anim.Stop(); anim.Dispose(); fx.Stop(); fx.Dispose(); live.Stop(); live.Dispose(); if (R != null) { R.Dispose(); R = null; } }
        base.Dispose(disposing);
    }
}

// The item as it looks over a game: tiles (thumbnail) and the customise card (big preview).
public class DecorPreview : Control {
    DecorRenderer r;
    public DecorRenderer R { get { return r; } set { r = value; frame = 0; Sync(); Invalidate(); } }   // not owned
    public float Dim;                 // 0..1: greys the drawing out (item off)
    public bool Game = true;          // game-like picture behind (else the plain page surface)
    public string Empty = "";         // shown when there is nothing to draw
    public float MaxZoom = 1f;        // never blown up more than this
    int frame; Timer tm = new Timer();
    public DecorPreview() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        Size = new Size(102, 92); ShotButton.Attach(this);
        tm.Tick += delegate {
            if (Th.Idle(this) || r == null || !r.Animated) { tm.Stop(); return; }
            frame = (frame + 1) % r.FrameCount; tm.Interval = Math.Max(30, r.Delay(frame)); Invalidate();
        };
    }
    public void Sync() {
        bool want = IsHandleCreated && Visible && !IsDisposed && r != null && r.Animated;
        if (want && !tm.Enabled) { tm.Interval = Math.Max(30, r.Delay(frame)); tm.Start(); }
        else if (!want && tm.Enabled) tm.Stop();
    }
    public bool Animating { get { return tm.Enabled; } }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); Sync(); }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); Sync(); }
    protected override void OnHandleDestroyed(EventArgs e) { tm.Stop(); base.OnHandleDestroyed(e); }
    protected override void Dispose(bool disposing) { if (disposing) { tm.Stop(); tm.Dispose(); } base.Dispose(disposing); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); g.Clear(Th.BgOf(this));
        var rect = new Rectangle(0, 0, Width, Height);
        using (var path = Th.Round(new RectangleF(0.5f, 0.5f, Width - 1, Height - 1), 8)) {
            var old = g.Clip; g.SetClip(path, CombineMode.Replace);
            ScreenPic.Paint(g, rect, InputPreview.Surface, Width < 220 ? 90 : 0);   // the user's own screen behind
            if (r != null) {
                Bitmap fr = r.Frame(frame);
                int pad = Math.Max(0, r.Pad - 4);
                float cw = fr.Width - 2 * pad, ch = fr.Height - 2 * pad;
                float sc = Math.Min(MaxZoom, Math.Min((Width - 12f) / Math.Max(1, cw), (Height - 12f) / Math.Max(1, ch)));
                float w = fr.Width * sc, h = fr.Height * sc;
                g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                float al = Math.Max(10, Math.Min(100, r.Alpha)) / 100f;
                using (var ia = new ImageAttributes()) {
                    var cm = new ColorMatrix(); cm.Matrix33 = al; ia.SetColorMatrix(cm);
                    g.DrawImage(fr, Rectangle.Round(new RectangleF((Width - w) / 2f, (Height - h) / 2f, w, h)), 0, 0, fr.Width, fr.Height, GraphicsUnit.Pixel, ia);
                }
            } else if (Empty.Length > 0) {
                TextRenderer.DrawText(g, Empty, Font, rect, Th.Muted, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.WordBreak);
            }
            if (Dim > 0.01f) using (var b = new SolidBrush(Color.FromArgb((int)(Math.Min(1f, Dim) * 178), InputPreview.Surface))) g.FillRectangle(b, rect);
            g.Clip = old;
            Th.Hq(g);
            using (var pen = new Pen(Th.Line)) g.DrawPath(pen, path);
        }
    }
}

// Installed fonts for Decor text: every family once (sorted, case-insensitive), without symbol / icon fonts, vertical '@'
// faces or families that cannot make a regular, bold or italic face. Built once, the first time the picker opens.
public static class FontCatalog {
    static string[] all;
    static readonly string[] Skip = { "Marlett", "Webdings", "Wingdings", "Wingdings 2", "Wingdings 3", "Symbol", "MT Extra", "Segoe MDL2 Assets", /*i18n-ok*/
        "Segoe Fluent Icons", "HoloLens MDL2 Assets", "Bookshelf Symbol 7", "MS Reference Specialty", "MS Outlook", "Segoe UI Symbol", "Segoe UI Emoji" }; /*i18n-ok*/
    [System.Runtime.InteropServices.StructLayout(System.Runtime.InteropServices.LayoutKind.Sequential, CharSet = System.Runtime.InteropServices.CharSet.Unicode)]
    class LOGFONT {
        public int lfHeight, lfWidth, lfEscapement, lfOrientation, lfWeight;
        public byte lfItalic, lfUnderline, lfStrikeOut, lfCharSet, lfOutPrecision, lfClipPrecision, lfQuality, lfPitchAndFamily;
        [System.Runtime.InteropServices.MarshalAs(System.Runtime.InteropServices.UnmanagedType.ByValTStr, SizeConst = 32)] public string lfFaceName;
    }
    static System.Threading.Thread warm;
    static readonly object gate = new object();
    // The list once (a few hundred families take a second or two): Warm() builds it on a background thread when the
    // Decor page opens, so the picker is instant; Families() waits for it or builds it itself.
    public static string[] Families() {
        System.Threading.Thread w = warm;
        if (w != null && w.IsAlive) w.Join();
        lock (gate) { if (all == null) all = Build(); return all; }
    }
    public static void Warm() {
        lock (gate) {
            if (all != null || (warm != null && warm.IsAlive)) return;
            warm = new System.Threading.Thread(delegate () { try { lock (gate) { if (all == null) all = Build(); } } catch (Exception) { } });
            warm.IsBackground = true; warm.Priority = System.Threading.ThreadPriority.BelowNormal; warm.Start();
        }
    }
    // Fonts the player installed for himself (per-user fonts: LocalAppData Microsoft Windows Fonts and the user registry
    // list), not the ones that came with Windows. Family names read from the files; only installed ones are kept.
    static string[] user;
    public static string[] User() {
        if (user != null) return user;
        var names = new List<string>();
        try {
            var files = new List<string>();
            string dir = System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Microsoft" + System.IO.Path.DirectorySeparatorChar + "Windows" + System.IO.Path.DirectorySeparatorChar + "Fonts");
            if (System.IO.Directory.Exists(dir)) foreach (string x in System.IO.Directory.GetFiles(dir)) files.Add(x);
            try {
                using (var k = Microsoft.Win32.Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows NT\CurrentVersion\Fonts")) {
                    if (k != null) foreach (string n in k.GetValueNames()) { string v = k.GetValue(n) as string; if (!string.IsNullOrEmpty(v) && System.IO.Path.IsPathRooted(v) && !files.Contains(v)) files.Add(v); }
                }
            } catch (Exception) { }
            int count = 0;
            foreach (string path in files) {
                string ext = System.IO.Path.GetExtension(path).ToLowerInvariant();
                if (ext != ".ttf" && ext != ".otf" && ext != ".ttc") continue;
                if (++count > 400) break;
                try {
                    using (var pc = new System.Drawing.Text.PrivateFontCollection()) {
                        pc.AddFontFile(path);
                        foreach (FontFamily ff in pc.Families) if (!names.Contains(ff.Name)) names.Add(ff.Name);
                    }
                } catch (Exception) { }
            }
        } catch (Exception) { }
        var have = new HashSet<string>(Families(), StringComparer.OrdinalIgnoreCase);
        names = names.FindAll(delegate (string n) { return have.Contains(n); });
        names.Sort(StringComparer.OrdinalIgnoreCase);
        user = names.ToArray(); return user;
    }
    public static bool Ready { get { return all != null; } }
    public static void Reset() { lock (gate) { all = null; user = null; } }
    static string[] Build() {
        var seen = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        seen["Inter"] = "Inter";   // shipped with the app (assets\fonts)
        try {
            using (var ic = new InstalledFontCollection()) {
                foreach (FontFamily f in ic.Families) {
                    try { string n = f.Name; if (!seen.ContainsKey(n) && Usable(f)) seen[n] = n; } catch (Exception) { }
                }
            }
        } catch (Exception) { }
        var list = new List<string>(seen.Values);
        list.Sort(StringComparer.OrdinalIgnoreCase);
        return list.ToArray();
    }
    public static FontStyle FirstStyle(FontFamily f) {
        foreach (FontStyle s in new[] { FontStyle.Regular, FontStyle.Bold, FontStyle.Italic, FontStyle.Bold | FontStyle.Italic }) if (f.IsStyleAvailable(s)) return s;
        return (FontStyle)(-1);
    }
    static bool Usable(FontFamily f) {
        string n = f.Name;
        if (string.IsNullOrEmpty(n) || n.StartsWith("@")) return false;
        foreach (string s in Skip) if (string.Equals(s, n, StringComparison.OrdinalIgnoreCase)) return false;
        FontStyle st = FirstStyle(f);
        if ((int)st < 0) return false;
        try {
            using (var font = new Font(f, 12f, st, GraphicsUnit.Pixel)) {
                var lf = new LOGFONT(); font.ToLogFont(lf);
                if (lf.lfCharSet == 2) return false;   // SYMBOL_CHARSET: pictures instead of letters
            }
        } catch (Exception) { return false; }
        return true;
    }
    // Is this family on this PC? (Inter always: it ships with the app.)
    public static bool Has(string name) {
        if (string.IsNullOrEmpty(name)) return false;
        if (name == "Inter") return true;
        try { using (var ff = new FontFamily(name)) return string.Equals(ff.Name, name, StringComparison.OrdinalIgnoreCase); } catch (Exception) { return false; }
    }
}

// The font list of the Decor text picker: favourites, recent, then every installed family, each name written in its own
// typeface. Owner-drawn: only the rows on screen are drawn and their fonts made (kept in a small cache), so a PC with
// hundreds of fonts opens it instantly. Click a row = Picked; click its star = FavToggled.
public class FontPickerList : ListBox {
    public sealed class Entry {
        public string Name; public bool Header; public bool Fav;
        public override string ToString() { return Name; }
    }
    public sealed class NameEventArgs : EventArgs { public string Name; public NameEventArgs(string n) { Name = n; } }
    public event EventHandler<NameEventArgs> Picked, FavToggled;
    public string Current = "";
    readonly List<string> favs = new List<string>(), recent = new List<string>();
    string filter = "";
    readonly Dictionary<string, Font> fonts = new Dictionary<string, Font>(StringComparer.OrdinalIgnoreCase);
    int hot = -1;
    public const int RowH = 34, StarW = 34;

    public FontPickerList() {
        DrawMode = DrawMode.OwnerDrawFixed; ItemHeight = RowH; IntegralHeight = false; BorderStyle = BorderStyle.None;
        BackColor = Th.Card; ForeColor = Th.Text; Font = Th.F(9f, FontStyle.Regular);
    }
    public void SetLists(IEnumerable<string> fav, IEnumerable<string> rec, string current) {
        favs.Clear(); if (fav != null) favs.AddRange(fav);
        recent.Clear(); if (rec != null) recent.AddRange(rec);
        Current = current ?? ""; Rebuild();
    }
    public string Filter { get { return filter; } set { filter = (value ?? "").Trim(); Rebuild(); } }
    public void Rebuild() {
        BeginUpdate();
        try {
            Items.Clear();
            foreach (Entry e in BuildEntries(FontCatalog.Families(), favs, recent, filter, FontCatalog.User())) Items.Add(e);
            for (int i = 0; i < Items.Count; i++) { var e = (Entry)Items[i]; if (!e.Header && string.Equals(e.Name, Current, StringComparison.OrdinalIgnoreCase)) { SelectedIndex = i; break; } }
        } finally { EndUpdate(); }
    }
    // Rows: "Favourites" + favs, "Recent" + recent (not already favourites), "All fonts" + the rest; a search shows the
    // matching families only (no headers). Names not installed any more are left out.
    public static List<Entry> BuildEntries(string[] all, IList<string> fav, IList<string> rec, string filter) { return BuildEntries(all, fav, rec, filter, new string[0]); }
    public static List<Entry> BuildEntries(string[] all, IList<string> fav, IList<string> rec, string filter, IList<string> mine) {
        var outl = new List<Entry>();
        var have = new HashSet<string>(all, StringComparer.OrdinalIgnoreCase);
        var favSet = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (string f in fav) if (have.Contains(f)) favSet.Add(f);
        if (!string.IsNullOrEmpty(filter)) {
            foreach (string n in all) if (n.IndexOf(filter, StringComparison.OrdinalIgnoreCase) >= 0) outl.Add(new Entry { Name = n, Fav = favSet.Contains(n) });
            return outl;
        }
        var shown = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var fl = new List<string>(); foreach (string f in fav) if (have.Contains(f) && shown.Add(f)) fl.Add(f);
        if (fl.Count > 0) { outl.Add(new Entry { Name = global::L.T("Favourites"), Header = true }); foreach (string f in fl) outl.Add(new Entry { Name = Canon(all, f), Fav = true }); }
        var rl = new List<string>(); foreach (string r in rec) if (have.Contains(r) && shown.Add(r)) rl.Add(r);
        if (rl.Count > 0) { outl.Add(new Entry { Name = global::L.T("Recent"), Header = true }); foreach (string r in rl) outl.Add(new Entry { Name = Canon(all, r) }); }
        var ml = new List<string>(); if (mine != null) foreach (string m in mine) if (have.Contains(m) && shown.Add(m)) ml.Add(m);
        if (ml.Count > 0) { outl.Add(new Entry { Name = global::L.T("Your fonts"), Header = true }); foreach (string m in ml) outl.Add(new Entry { Name = Canon(all, m), Fav = favSet.Contains(m) }); }
        if (outl.Count > 0) outl.Add(new Entry { Name = global::L.T("All fonts"), Header = true });
        foreach (string n in all) outl.Add(new Entry { Name = n, Fav = favSet.Contains(n) });
        return outl;
    }
    static string Canon(string[] all, string n) { foreach (string a in all) if (string.Equals(a, n, StringComparison.OrdinalIgnoreCase)) return a; return n; }

    Font FontOf(string name) {
        Font f;
        if (fonts.TryGetValue(name, out f)) return f;
        if (fonts.Count > 120) { foreach (Font x in fonts.Values) x.Dispose(); fonts.Clear(); }
        f = MakeFont(name, 16f);
        fonts[name] = f;
        return f;
    }
    // The family at 'px' in its first available face (Inter for Inter or a family that fails).
    public static Font MakeFont(string name, float px) {
        try {
            if (name != "Inter") {
                using (var ff = new FontFamily(name)) {
                    FontStyle st = FontCatalog.FirstStyle(ff);
                    if ((int)st >= 0) return new Font(ff, px, st, GraphicsUnit.Pixel);
                }
            }
        } catch (Exception) { }
        using (Font i = Th.Mk("Inter", 10f, FontStyle.Regular)) return new Font(i.FontFamily, px, FontStyle.Regular, GraphicsUnit.Pixel);
    }
    protected override void OnDrawItem(DrawItemEventArgs e) {
        if (e.Index < 0 || e.Index >= Items.Count) return;
        var en = (Entry)Items[e.Index];
        bool sel = (e.State & DrawItemState.Selected) != 0;
        PaintEntry(e.Graphics, e.Bounds, en, sel, e.Index == hot, en.Header ? null : FontOf(en.Name), Font);
    }
    // One row (tests draw rows into a bitmap with this).
    public static void PaintEntry(Graphics g, Rectangle b, Entry en, bool sel, bool hot, Font face, Font ui) {
        g.SmoothingMode = SmoothingMode.None;   // whole-pixel row background: no seams between rows
        using (var bg = new SolidBrush(sel ? Th.Card2 : (hot && !en.Header ? Color.FromArgb(19, 19, 23) : Th.Card))) g.FillRectangle(bg, b);
        g.SmoothingMode = SmoothingMode.AntiAlias; g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
        if (en.Header) {
            TextRenderer.DrawText(g, en.Name.ToUpperInvariant(), ui, new Rectangle(b.X + 12, b.Y + 8, b.Width - 24, b.Height - 8), Th.Muted, TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix);
            return;
        }
        var tr = new RectangleF(b.X + 12, b.Y, b.Width - 12 - StarW, b.Height);
        using (var sf = new StringFormat { LineAlignment = StringAlignment.Center, Trimming = StringTrimming.EllipsisCharacter, FormatFlags = StringFormatFlags.NoWrap })
        using (var tb = new SolidBrush(Th.Text)) g.DrawString(en.Name, face ?? ui, tb, tr, sf);
        // star: filled for a favourite, an outline on the hovered row, nothing otherwise
        if (en.Fav || hot || sel) {
            float cx = b.Right - StarW / 2f, cy = b.Y + b.Height / 2f, r = 7f;
            using (var p = Star(cx, cy, r)) {
                if (en.Fav) using (var sb = new SolidBrush(Color.FromArgb(255, 214, 10))) g.FillPath(sb, p);
                else using (var pen = new Pen(Th.Muted, 1.3f)) g.DrawPath(pen, p);
            }
        }
        if (sel) using (var pen = new Pen(Th.Line)) g.DrawLine(pen, b.X, b.Bottom - 1, b.Right, b.Bottom - 1);
    }
    static GraphicsPath Star(float cx, float cy, float r) {
        var pts = new PointF[10];
        for (int i = 0; i < 10; i++) {
            double a = -Math.PI / 2 + i * Math.PI / 5; float rr = i % 2 == 0 ? r : r * 0.45f;
            pts[i] = new PointF(cx + (float)(Math.Cos(a) * rr), cy + (float)(Math.Sin(a) * rr));
        }
        var p = new GraphicsPath(); p.AddPolygon(pts); return p;
    }
    protected override void OnMouseMove(MouseEventArgs e) {
        int i = IndexFromPoint(e.Location);
        if (i != hot) { int old = hot; hot = i; if (old >= 0 && old < Items.Count) Invalidate(GetItemRectangle(old)); if (hot >= 0 && hot < Items.Count) Invalidate(GetItemRectangle(hot)); }
        Cursor = (i >= 0 && i < Items.Count && !((Entry)Items[i]).Header) ? Cursors.Hand : Cursors.Default;
        base.OnMouseMove(e);
    }
    protected override void OnMouseLeave(EventArgs e) { int old = hot; hot = -1; if (old >= 0 && old < Items.Count) Invalidate(GetItemRectangle(old)); base.OnMouseLeave(e); }
    protected override void OnMouseClick(MouseEventArgs e) {
        base.OnMouseClick(e);
        int i = IndexFromPoint(e.Location);
        if (i < 0 || i >= Items.Count) return;
        var en = (Entry)Items[i];
        if (en.Header) return;
        if (e.X >= Width - StarW) { if (FavToggled != null) FavToggled(this, new NameEventArgs(en.Name)); return; }
        Current = en.Name;
        if (Picked != null) Picked(this, new NameEventArgs(en.Name));
    }
    protected override void OnKeyDown(KeyEventArgs e) {
        if (e.KeyCode == Keys.Enter && SelectedIndex >= 0) { var en = (Entry)Items[SelectedIndex]; if (!en.Header) { Current = en.Name; if (Picked != null) Picked(this, new NameEventArgs(en.Name)); } e.Handled = true; }
        base.OnKeyDown(e);
    }
    protected override void Dispose(bool disposing) {
        if (disposing) { foreach (Font f in fonts.Values) f.Dispose(); fonts.Clear(); }
        base.Dispose(disposing);
    }
}
