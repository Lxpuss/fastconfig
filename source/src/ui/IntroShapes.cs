// The shapes of the opening animation (planes, light sweep, logo), with the colours passed in: compiled into the app's DLL
// (src\ui\Intro.cs) and into FastConfig.exe (the loading cover of src\host\Host.cs draws the same frames before the app is
// loaded). Same shapes, times and easing as docs\looks\animations-choisies.html. No dependency on the app's classes.
using System;
using System.Drawing;
using System.Drawing.Drawing2D;

public static class IntroShapes {
    public const float OpenMs = 1500f;
    public const float PlanesHoldMs = 679f;   // the planes cover the window and have not started to leave
    public const float LogoHoldMs = 700f;     // the F has risen to the middle
    public const float SweepEndMs = 880f;     // the light has crossed: the picture no longer changes while held

    public struct Look {
        public Color Bg, Accent, Accent2, Accent3;   // Accent2 empty = plain accent, no gradient
        public Look(Color bg, Color accent, Color accent2, Color accent3) { Bg = bg; Accent = accent; Accent2 = accent2; Accent3 = accent3; }
    }

    static float Bez(float x1, float y1, float x2, float y2, float x) {
        if (x <= 0f) return 0f; if (x >= 1f) return 1f;
        float lo = 0f, hi = 1f, t = x;
        for (int i = 0; i < 20; i++) { t = (lo + hi) / 2f; float u = 1f - t; if (3f * u * u * t * x1 + 3f * u * t * t * x2 + t * t * t < x) lo = t; else hi = t; }
        float v = 1f - t; return 3f * v * v * t * y1 + 3f * v * t * t * y2 + t * t * t;
    }
    public static float Out(float x) { return Bez(0.16f, 1f, 0.3f, 1f, x); }
    static float Io(float x) { return Bez(0.76f, 0f, 0.18f, 1f, x); }
    static float Soft(float x) { return Bez(0.3f, 0f, 0.1f, 1f, x); }
    static float Seg(float t, float a, float b) { float x = (t - a) / (b - a); return x < 0f ? 0f : (x > 1f ? 1f : x); }
    static float Lerp(float a, float b, float p) { return a + (b - a) * p; }
    static Color Mix(Color a, Color b, float t) {
        if (t < 0) t = 0; if (t > 1) t = 1;
        return Color.FromArgb((int)(a.A + (b.A - a.A) * t), (int)(a.R + (b.R - a.R) * t), (int)(a.G + (b.G - a.G) * t), (int)(a.B + (b.B - a.B) * t));
    }
    static Color Shade(Color a, float k) { return Color.FromArgb(Math.Min(255, (int)(a.R * k)), Math.Min(255, (int)(a.G * k)), Math.Min(255, (int)(a.B * k))); }

    // a slanted plane (slope of the F) that covers the window when p = 0; p = -1.02 left of it, 1.04 right of it
    public static PointF[] PlaneShape(Size s, float p) {
        float sk = s.Height * 0.221f, pad = sk + 4f, w = s.Width + 2 * pad, x = -pad + p * w;
        return new PointF[] { new PointF(x + sk, -1), new PointF(x + w, -1), new PointF(x + w - sk, s.Height + 1), new PointF(x, s.Height + 1) };
    }
    public static void Plane(Graphics g, Size s, int n, float p, Look c) {
        if (p <= -1.01f || p >= 1.03f) return;
        PointF[] q = PlaneShape(s, p);
        // soft shadow around the two slanted edges
        for (int i = 1; i <= 5; i++) using (var pen = new Pen(Color.FromArgb(22, 0, 0, 0), i * 8f)) { g.DrawLine(pen, q[0], q[3]); g.DrawLine(pen, q[1], q[2]); }
        float x0 = q[3].X, x1 = q[1].X;
        using (var b = new LinearGradientBrush(new PointF(x0 - 2, 0), new PointF(x1 + 2, (x1 - x0) * 0.18f), Color.Black, Color.White)) {
            var cb = new ColorBlend(3);
            cb.Colors = n == 1 ? new Color[] { Shade(c.Accent, 0.19f), Shade(c.Accent, 0.285f), Shade(c.Accent, 0.375f) } : n == 2 ? new Color[] { Shade(c.Accent, 0.52f), Shade(c.Accent, 0.645f), Shade(c.Accent, 0.77f) } : !c.Accent2.IsEmpty ? new Color[] { c.Accent, c.Accent2, c.Accent3 } : new Color[] { Shade(c.Accent, 0.91f), Mix(c.Accent, Color.White, 0.1f), Shade(c.Accent, 0.925f) };
            cb.Positions = new float[] { 0f, n == 3 ? 0.55f : 0.5f, 1f };
            b.InterpolationColors = cb;
            g.FillPolygon(b, q);
        }
        if (n == 3) using (var pen = new Pen(Color.FromArgb(9, c.Bg), 1f)) {
            float sk = s.Height * 0.221f, step = Math.Max(40f, s.Width * 119f / 600f);
            for (float x = x0 + step; x < x1 - sk; x += step) g.DrawLine(pen, x + sk, 0, x, s.Height);
        }
    }
    static GraphicsPath FPath() {
        var p = new GraphicsPath();
        p.AddPolygon(new PointF[] { new PointF(421, 250), new PointF(814, 250), new PointF(785.5f, 381), new PointF(523.5f, 381), new PointF(502.5f, 477), new PointF(642, 477), new PointF(617, 591), new PointF(477, 591), new PointF(433, 791.5f), new PointF(302.5f, 791.5f) });
        return p;
    }
    // tile (transparent colour = F only) + F, in a square of side size with its top left corner at x, y
    public static void Logo(Graphics g, float x, float y, float size, Color tile, Color f) {
        var st = g.Save();
        g.TranslateTransform(x, y); g.ScaleTransform(size / 1024f, size / 1024f);
        if (tile.A > 0) using (var path = new GraphicsPath()) {
            const float d = 460f;
            path.AddArc(0, 0, d, d, 180, 90); path.AddArc(1024 - d, 0, d, d, 270, 90); path.AddArc(1024 - d, 1024 - d, d, d, 0, 90); path.AddArc(0, 1024 - d, d, d, 90, 90); path.CloseFigure();
            using (var b = new SolidBrush(tile)) g.FillPath(b, path);
        }
        using (var path = FPath()) using (var b = new SolidBrush(f)) g.FillPath(b, path);
        g.Restore(st);
    }

    // What the opening draws over the app's blocks. Three times, so that the cover can hold the planes and the logo while the
    // light finishes: t for each is the time in the opening (0 .. 1500 ms).
    public static void Front(Graphics g, Size s, float planeT, float sweepT, float logoT, PointF dock, float dockSize, Look c) {
        float k = Math.Min(s.Width / 600f, s.Height / 380f);
        float[][] pl = { new float[] { 0, 820 }, new float[] { 70, 750 }, new float[] { 140, 680 } };
        for (int n = 0; n < 3; n++) {
            float i0 = pl[n][0], o = pl[n][1];
            float p = planeT < o ? -1.02f * (1f - Out(Seg(planeT, i0, i0 + 420f))) : 1.04f * Io(Seg(planeT, o, o + 430f));
            Plane(g, s, n + 1, p, c);
        }
        float sw = Seg(sweepT, 470f, 880f);
        if (sw > 0f && sw < 1f) {
            float w = 170f * k, x = Lerp(-60f * k - w, 900f * k, Soft(sw)), sk = s.Height * 0.22f;
            var q = new PointF[] { new PointF(x + sk, 0), new PointF(x + w + sk, 0), new PointF(x + w, s.Height), new PointF(x, s.Height) };
            using (var b = new LinearGradientBrush(new PointF(x, 0), new PointF(x + w + sk, (w + sk) * 0.22f), Color.Transparent, Color.Transparent)) {
                var cb = new ColorBlend(3); Color gl = Mix(c.Accent, Color.White, 0.9f); cb.Colors = new Color[] { Color.FromArgb(0, gl), Color.FromArgb(80, gl), Color.FromArgb(0, gl) }; cb.Positions = new float[] { 0f, 0.5f, 1f };
                b.InterpolationColors = cb; g.FillPolygon(b, q);
            }
        }
        float t = logoT;
        if (t > 230f && t < 1180f) {
            float size = 120f * k, rise = Out(Seg(t, 230f, 700f)), go = Io(Seg(t, 760f, 1180f)), col = Io(Seg(t, 800f, 1150f));
            float side = Lerp(size, dockSize, go);
            float cx = Lerp(s.Width / 2f - 42f * k * (1f - rise), dock.X, go), cy = Lerp(s.Height / 2f + 190f * k * (1f - rise), dock.Y, go);
            float x = cx - side / 2f, y = cy - side / 2f, fade = Out(Seg(t, 230f, 640f));
            for (int n = 0; n < 3; n++) {   // the trail of the F
                float d = (3 - n) * 17f * k * (1f - fade), al = (0.1f + n * 0.07f) * (1f - fade);
                if (al > 0.005f) Logo(g, x - d * 0.45f, y + d * 2f, side, Color.Transparent, Color.FromArgb((int)(255 * al), c.Bg));
            }
            Logo(g, x, y, side, Mix(c.Bg, c.Accent, col), Mix(c.Accent, c.Bg, col));
        }
    }
}
