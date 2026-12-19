// "Liquid glass": a lens that refracts what is behind it (CPU, GDI+ only).
// How it works: the control first paints itself WITHOUT the glass element into a reused backdrop bitmap
// (GlassLayer.Begin/End). The lens is then rendered per pixel into a small reused bitmap: every pixel inside the
// rounded-rect samples the backdrop through a magnifying + edge-refracting mapping (signed distance field of the
// rounded rect gives depth and surface normal), with a light chromatic split at the rim, white tint, specular
// arc top-left, bounce bottom-right, 1px rim light, inner shade, and a soft outer glow/shadow.
// Nothing is allocated per frame once the bitmaps have their size; the lens is re-rendered only when it changes.
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Windows.Forms;

// Damped spring (semi-implicit Euler, sub-stepped): smooth motion with a little overshoot.
public class Spring {
    public float X, V, Target;
    public float K = 260f, D = 22f, Eps = 0.002f;
    public Spring() { }
    // zeta < 1 overshoots (0.5 = lively, 0.8 = calm).
    public Spring(float stiffness, float zeta, float eps) { K = stiffness; D = 2f * (float)Math.Sqrt(stiffness) * zeta; Eps = eps; }
    public void Snap(float v) { X = v; Target = v; V = 0; }
    public bool Moving { get { return X != Target || V != 0; } }
    public bool Step(float dt) {
        if (!Moving) return false;
        const int n = 4; float h = dt / n;
        for (int i = 0; i < n; i++) { float a = K * (Target - X) - D * V; V += a * h; X += V * h; }
        if (Math.Abs(Target - X) < Eps && Math.Abs(V) < Eps * 30f) { X = Target; V = 0; return false; }
        return true;
    }
}

public class LensStyle {
    public float Magnify = 1.25f;   // magnification at the centre
    public float Refract = 4f;      // px: the rim pulls in what lies just outside the lens (bent edge)
    public float Chroma = 0.35f;    // chromatic split at the rim (fraction of Refract)
    public float Tint = 0.08f;      // white tint
    public float Solid = 0f;        // 0 = clear glass, 1 = opaque fill (resting thumb / knob)
    public Color SolidColor = Color.White;
    public float Spec = 1f;         // specular highlight strength
    public float Glow = 0.35f;      // soft outer white glow
    public float Shadow = 0.4f;     // soft drop shadow
    public float Rim = 0.7f;        // 1px rim light
    public int Pad = 7;             // room around the lens for glow / shadow
    public float AnchorX = 0.5f;    // where magnification is centred (fraction of the lens width)
    public float Shimmer = -1f;     // 0..1 = position of the resting highlight sweep, < 0 = none
    public void CopyTo(LensStyle o) {
        o.Magnify = Magnify; o.Refract = Refract; o.Chroma = Chroma; o.Tint = Tint; o.Solid = Solid; o.SolidColor = SolidColor;
        o.Spec = Spec; o.Glow = Glow; o.Shadow = Shadow; o.Rim = Rim; o.Pad = Pad; o.AnchorX = AnchorX; o.Shimmer = Shimmer;
    }
    public bool Same(LensStyle o) {
        return o.Magnify == Magnify && o.Refract == Refract && o.Chroma == Chroma && o.Tint == Tint && o.Solid == Solid && o.SolidColor.ToArgb() == SolidColor.ToArgb()
            && o.Spec == Spec && o.Glow == Glow && o.Shadow == Shadow && o.Rim == Rim && o.Pad == Pad && o.AnchorX == AnchorX && o.Shimmer == Shimmer;
    }
}

// One per control: the backdrop snapshot + the rendered lens, both reused.
public class GlassLayer : IDisposable {
    Bitmap back; Graphics bg; int bw, bh;
    int[] src, tmp, samp;
    Bitmap lens; int[] lbuf; int lcapW, lcapH;
    public float Frost = 0.55f;     // 0 = sharp, 1 = blurred backdrop seen through the glass
    public int Version;
    // last render (cache)
    RectangleF lastR; float lastRad; int lastVer = -1; LensStyle lastSt = new LensStyle(); Rectangle lastBox; bool hasLast;

    public Bitmap Backdrop { get { return back; } }
    public int Width { get { return bw; } }
    public int Height { get { return bh; } }

    // Graphics to paint the control WITHOUT its glass element (same coordinates as the control).
    public Graphics Begin(int w, int h) {
        w = Math.Max(2, w); h = Math.Max(2, h);
        if (back == null || bw != w || bh != h) {
            if (bg != null) bg.Dispose(); if (back != null) back.Dispose();
            back = new Bitmap(w, h, PixelFormat.Format32bppPArgb); bw = w; bh = h;
            bg = Graphics.FromImage(back);
            src = new int[w * h]; tmp = new int[w * h]; samp = new int[w * h];
        }
        bg.ResetTransform(); bg.ResetClip(); Th.Hq(bg);
        bg.CompositingMode = CompositingMode.SourceOver;
        return bg;
    }
    // Snapshot finished: grab the pixels and prepare the slightly frosted copy the lens samples from.
    public void End() {
        bg.Flush();
        var d = back.LockBits(new Rectangle(0, 0, bw, bh), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        try { for (int y = 0; y < bh; y++) Marshal.Copy(new IntPtr(d.Scan0.ToInt64() + (long)y * d.Stride), src, y * bw, bw); }
        finally { back.UnlockBits(d); }
        BoxBlur();
        Version++;
    }
    // Use any bitmap as backdrop (static API).
    public void Capture(Bitmap b) {
        var g = Begin(b.Width, b.Height);
        g.CompositingMode = CompositingMode.SourceCopy;
        g.DrawImage(b, new Rectangle(0, 0, b.Width, b.Height), 0, 0, b.Width, b.Height, GraphicsUnit.Pixel);
        g.CompositingMode = CompositingMode.SourceOver;
        End();
    }
    // Paints the backdrop 1:1 on the control.
    public void DrawBackdrop(Graphics g) {
        if (back == null) return;
        var cm = g.CompositingMode; var im = g.InterpolationMode; var pm = g.PixelOffsetMode;
        g.CompositingMode = CompositingMode.SourceCopy; g.InterpolationMode = InterpolationMode.NearestNeighbor; g.PixelOffsetMode = PixelOffsetMode.Half;
        g.DrawImage(back, new Rectangle(0, 0, bw, bh), 0, 0, bw, bh, GraphicsUnit.Pixel);
        g.CompositingMode = cm; g.InterpolationMode = im; g.PixelOffsetMode = pm;
    }

    void BoxBlur() {
        int w = bw, h = bh;
        // horizontal (radius 1) into tmp, vertical into samp, then mix with sharp source by Frost
        for (int y = 0; y < h; y++) {
            int row = y * w;
            for (int x = 0; x < w; x++) {
                int a = src[row + Math.Max(0, x - 1)], b = src[row + x], c = src[row + Math.Min(w - 1, x + 1)];
                tmp[row + x] = Avg3(a, b, c);
            }
        }
        float f = Math.Max(0f, Math.Min(1f, Frost)); int fi = (int)(f * 256);
        for (int y = 0; y < h; y++) {
            int r0 = Math.Max(0, y - 1) * w, r1 = y * w, r2 = Math.Min(h - 1, y + 1) * w;
            for (int x = 0; x < w; x++) {
                int bl = Avg3(tmp[r0 + x], tmp[r1 + x], tmp[r2 + x]);
                int s = src[r1 + x];
                int rr = (((s >> 16) & 255) * (256 - fi) + ((bl >> 16) & 255) * fi) >> 8;
                int gg = (((s >> 8) & 255) * (256 - fi) + ((bl >> 8) & 255) * fi) >> 8;
                int bb = ((s & 255) * (256 - fi) + (bl & 255) * fi) >> 8;
                samp[r1 + x] = (255 << 24) | (rr << 16) | (gg << 8) | bb;
            }
        }
    }
    static int Avg3(int a, int b, int c) {
        int r = (((a >> 16) & 255) + ((b >> 16) & 255) * 2 + ((c >> 16) & 255)) >> 2;
        int g = (((a >> 8) & 255) + ((b >> 8) & 255) * 2 + ((c >> 8) & 255)) >> 2;
        int bl = ((a & 255) + (b & 255) * 2 + (c & 255)) >> 2;
        return (255 << 24) | (r << 16) | (g << 8) | bl;
    }

    float Ch(float x, float y, int shift) {
        x -= 0.5f; y -= 0.5f;
        float mx = bw - 1.001f, my = bh - 1.001f;
        if (x < 0) x = 0; else if (x > mx) x = mx;
        if (y < 0) y = 0; else if (y > my) y = my;
        int ix = (int)x, iy = (int)y; float fx = x - ix, fy = y - iy;
        int i = iy * bw + ix;
        float c00 = (samp[i] >> shift) & 255, c10 = (samp[i + 1] >> shift) & 255;
        float c01 = (samp[i + bw] >> shift) & 255, c11 = (samp[i + bw + 1] >> shift) & 255;
        float top = c00 + (c10 - c00) * fx, bot = c01 + (c11 - c01) * fx;
        return top + (bot - top) * fy;
    }

    // Signed distance to a rounded rect centred at 0 (half sizes hx, hy, radius r) + outward normal.
    static float Sdf(float dx, float dy, float hx, float hy, float r, out float nx, out float ny) {
        float ax = Math.Abs(dx), ay = Math.Abs(dy);
        float qx = ax - (hx - r), qy = ay - (hy - r);
        float ox = Math.Max(qx, 0f), oy = Math.Max(qy, 0f);
        float len = (float)Math.Sqrt(ox * ox + oy * oy);
        float d = len + Math.Min(Math.Max(qx, qy), 0f) - r;
        if (qx > 0 && qy > 0 && len > 1e-4f) { nx = ox / len; ny = oy / len; }
        else if (qx > qy) { nx = 1; ny = 0; } else { nx = 0; ny = 1; }
        if (dx < 0) nx = -nx; if (dy < 0) ny = -ny;
        return d;
    }

    // Renders the lens (in backdrop coordinates) into the reused lens bitmap. Returns the pixel box it covers.
    public Rectangle Render(RectangleF L, float radius, LensStyle s) {
        if (samp == null || L.Width < 2 || L.Height < 2) return Rectangle.Empty;
        if (hasLast && lastVer == Version && lastR == L && lastRad == radius && lastSt.Same(s)) return lastBox;
        int pad = Math.Max(1, s.Pad);
        int x0 = (int)Math.Floor(L.X) - pad, y0 = (int)Math.Floor(L.Y) - pad;
        int x1 = (int)Math.Ceiling(L.Right) + pad, y1 = (int)Math.Ceiling(L.Bottom) + pad;
        int w = x1 - x0, h = y1 - y0;
        if (lens == null || w > lcapW || h > lcapH) {
            if (lens != null) lens.Dispose();
            lcapW = Math.Max(w, lcapW); lcapH = Math.Max(h, lcapH);
            lens = new Bitmap(lcapW, lcapH, PixelFormat.Format32bppArgb); lbuf = new int[lcapW * lcapH];
        }
        float cx = L.X + L.Width / 2f, cy = L.Y + L.Height / 2f, hx = L.Width / 2f, hy = L.Height / 2f;
        float r = Math.Min(radius, Math.Min(hx, hy));
        float rim = Math.Max(2.5f, Math.Min(hx, hy) * 0.9f);            // refraction band
        float refr = Math.Min(s.Refract, rim * 0.45f);                    // inward pull at the rim (no fold-over)
        float arcIn = Math.Min(3.2f, Math.Min(hx, hy) * 0.28f), arcW = Math.Max(0.9f, Math.Min(hx, hy) * 0.12f);
        float M = Math.Max(0.5f, s.Magnify);
        float mcx = L.X + L.Width * s.AnchorX;
        float lx = -0.55f, ly = -0.835f;                                   // light from top-left
        float tint = Math.Max(0f, Math.Min(1f, s.Tint)), solid = Math.Max(0f, Math.Min(1f, s.Solid));
        float sr = s.SolidColor.R, sg = s.SolidColor.G, sb = s.SolidColor.B;
        float glowK = Math.Max(0f, s.Glow), shK = Math.Max(0f, s.Shadow);
        for (int py = 0; py < h; py++) {
            int row = py * lcapW;
            float fy = y0 + py + 0.5f;
            for (int px = 0; px < w; px++) {
                float fx = x0 + px + 0.5f;
                float dx = fx - cx, dy = fy - cy, nx, ny;
                float d = Sdf(dx, dy, hx, hy, r, out nx, out ny);
                // outside part: white glow over a soft shadow (shadow offset 2px down)
                float oa = 0f, oc = 0f;
                if (d > -1f) {
                    float g0 = Math.Max(0f, d) / pad; float ga = g0 < 1f ? glowK * (1f - g0) * (1f - g0) * 0.45f : 0f;
                    float tnx, tny; float ds = Sdf(dx, dy - 2.5f, hx, hy, r, out tnx, out tny);
                    float s0 = (Math.Max(0f, ds) + 1.5f) / (pad + 1.5f); float sa = s0 < 1f ? shK * (1f - s0) * (1f - s0) * 0.5f : 0f;
                    oa = ga + sa * (1f - ga);
                    oc = oa > 0.001f ? 255f * ga / oa : 0f;
                }
                float cov = 0.5f - d; if (cov > 1f) cov = 1f;
                if (cov <= 0f) {
                    if (oa < 0.004f) { lbuf[row + px] = 0; continue; }
                    int ia = (int)(oa * 255f), ic = (int)oc;
                    lbuf[row + px] = (ia << 24) | (ic << 16) | (ic << 8) | ic;
                    continue;
                }
                float depth = Math.Max(0f, -d);
                float t = 1f - depth / rim; if (t < 0f) t = 0f;
                float t2 = t * t;
                // magnify about the centre, and pull content inward near the rim (stronger magnification toward the
                // edge, like a thick convex lens). Capped so the mapping never folds over.
                float k = refr * t2;
                float sx = mcx + (fx - mcx) / M - nx * k, sy = cy + dy / M - ny * k;
                float ck = (0.3f + k * 0.45f) * s.Chroma * t;   // subtle fringe, only at the rim
                float R = Ch(sx + nx * ck, sy + ny * ck, 16);
                float G = Ch(sx, sy, 8);
                float B = Ch(sx - nx * ck, sy - ny * ck, 0);
                // what is seen through the glass is a little brighter and more saturated
                float lum = 0.3f * R + 0.59f * G + 0.11f * B;
                R = lum + (R - lum) * 1.3f; G = lum + (G - lum) * 1.3f; B = lum + (B - lum) * 1.3f;
                R = R * 1.06f + 5f; G = G * 1.06f + 5f; B = B * 1.06f + 5f;
                R += (255f - R) * tint; G += (255f - G) * tint; B += (255f - B) * tint;
                if (solid > 0f) { R += (sr - R) * solid; G += (sg - G) * solid; B += (sb - B) * solid; }
                // light from the top-left
                float ndl = nx * lx + ny * ly;
                float up = ndl > 0 ? ndl : 0f, dn = ndl < 0 ? -ndl : 0f;
                // faint inner shadow on the far side, gives the glass some thickness (no dark body)
                float inner = 0.10f * t2 * t * dn;
                R *= 1f - inner; G *= 1f - inner; B *= 1f - inner;
                // thin high-contrast edge light (top-left) + softer counter-glow (bottom-right); thicker where light bends
                float ew = 1.1f + 1.3f * up + 0.6f * dn;
                float e = depth < ew ? 1f - depth / ew : 0f; e *= e;
                float edge = s.Rim * e * (0.10f + 1.0f * up * up + 0.55f * dn * dn);
                // refraction glow just inside the edge
                float glowIn = s.Spec * t2 * t2 * (0.22f * up + 0.12f * dn);
                // specular arc a few px inside the top-left rim
                float ad = depth - arcIn; float arc = s.Spec * 0.55f * up * up * up * (float)Math.Exp(-ad * ad / (arcW * arcW));
                // one-shot shimmer: a soft diagonal band sweeping across when the glass comes to rest
                float shim = 0f;
                if (s.Shimmer >= 0f) { float u = (dx / hx + dy / hy) * 0.5f, pz = -1.5f + 3f * s.Shimmer; float q = (u - pz) / 0.22f; shim = 0.20f * (float)Math.Exp(-q * q) * (1f - solid); }
                float add = edge + glowIn + arc + shim; if (add > 1f) add = 1f;
                R += (255f - R) * add; G += (255f - G) * add; B += (255f - B) * add;
                // composite over the outside part for anti-aliased edges
                float A = cov + oa * (1f - cov);
                float wo = oa * (1f - cov);
                R = (R * cov + oc * wo) / A; G = (G * cov + oc * wo) / A; B = (B * cov + oc * wo) / A;
                int ai = (int)(A * 255f + 0.5f), ri = Clamp(R), gi = Clamp(G), bi = Clamp(B);
                lbuf[row + px] = (ai << 24) | (ri << 16) | (gi << 8) | bi;
            }
        }
        var bd = lens.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
        try { for (int y = 0; y < h; y++) Marshal.Copy(lbuf, y * lcapW, new IntPtr(bd.Scan0.ToInt64() + (long)y * bd.Stride), w); }
        finally { lens.UnlockBits(bd); }
        lastR = L; lastRad = radius; lastVer = Version; s.CopyTo(lastSt); hasLast = true;
        lastBox = new Rectangle(x0, y0, w, h);
        return lastBox;
    }
    static int Clamp(float v) { return v < 0 ? 0 : (v > 255 ? 255 : (int)(v + 0.5f)); }

    // Render (cached) and draw the lens; (ox, oy) shifts it when another control paints part of it.
    public void DrawLens(Graphics g, RectangleF L, float radius, LensStyle s, float ox, float oy) {
        Rectangle box = Render(L, radius, s);
        if (box.Width <= 0) return;
        var im = g.InterpolationMode; var pm = g.PixelOffsetMode; var cm = g.CompositingMode;
        g.InterpolationMode = InterpolationMode.NearestNeighbor; g.PixelOffsetMode = PixelOffsetMode.Half; g.CompositingMode = CompositingMode.SourceOver;
        g.DrawImage(lens, new Rectangle(box.X + (int)ox, box.Y + (int)oy, box.Width, box.Height), 0, 0, box.Width, box.Height, GraphicsUnit.Pixel);
        g.InterpolationMode = im; g.PixelOffsetMode = pm; g.CompositingMode = cm;
    }
    public Rectangle LastBox { get { return lastBox; } }

    public void Dispose() {
        if (bg != null) { bg.Dispose(); bg = null; }
        if (back != null) { back.Dispose(); back = null; }
        if (lens != null) { lens.Dispose(); lens = null; }
    }
}

public static class Glass {
    static GlassLayer shared;
    static LensStyle sharedSt = new LensStyle();
    // One-shot lens over any backdrop bitmap (backdrop = the control painted without the glass element).
    // magnify ~1.15-1.4, strength 0..1 scales refraction, chroma and highlights.
    public static void DrawLens(Graphics g, Bitmap backdrop, RectangleF lens, float radius, float magnify, float strength) {
        DrawLens(g, backdrop, lens, radius, magnify, strength, 0.08f);
    }
    public static void DrawLens(Graphics g, Bitmap backdrop, RectangleF lens, float radius, float magnify, float strength, float tint) {
        if (backdrop == null) return;
        if (shared == null) shared = new GlassLayer();
        shared.Capture(backdrop);
        sharedSt.Magnify = magnify; sharedSt.Refract = 2f + 5f * strength; sharedSt.Chroma = 0.35f * strength;
        sharedSt.Tint = tint; sharedSt.Spec = 0.4f + 0.6f * strength; sharedSt.Solid = 0f;
        shared.DrawLens(g, lens, radius, sharedSt, 0, 0);
    }

    // Faint glass edge for panels (toasts, dialogs): top sheen + light rim brighter top-left.
    public static void Edge(Graphics g, RectangleF r, float radius, float alpha) {
        if (alpha <= 0.01f || r.Width < 4 || r.Height < 4) return;
        using (var p = Th.Round(r, radius)) {
            var hr = new RectangleF(r.X, r.Y, r.Width, Math.Max(2f, r.Height * 0.55f));
            using (var sb = new LinearGradientBrush(new RectangleF(hr.X, hr.Y - 1, hr.Width, hr.Height + 2), Color.FromArgb((int)(16 * alpha), 255, 255, 255), Color.FromArgb(0, 255, 255, 255), 90f)) {
                var st = g.Save(); g.SetClip(p, CombineMode.Intersect); g.FillRectangle(sb, hr); g.Restore(st);
            }
            using (var lb = new LinearGradientBrush(new RectangleF(r.X - 1, r.Y - 1, r.Width + 2, r.Height + 2), Color.White, Color.White, 35f)) {
                var cb = new ColorBlend(4);
                cb.Colors = new Color[] { Color.FromArgb((int)(110 * alpha), 255, 255, 255), Color.FromArgb((int)(26 * alpha), 255, 255, 255), Color.FromArgb((int)(14 * alpha), 255, 255, 255), Color.FromArgb((int)(46 * alpha), 255, 255, 255) };
                cb.Positions = new float[] { 0f, 0.35f, 0.7f, 1f };
                lb.InterpolationColors = cb;
                using (var pen = new Pen(lb, 1f)) g.DrawPath(pen, p);
            }
        }
    }

    // Soft highlight that follows the cursor (button hover sheen), clipped to the button shape.
    public static void Sheen(Graphics g, GraphicsPath clip, float x, float y, float rad, int alpha) {
        if (alpha <= 0 || rad < 2) return;
        using (var gp = new GraphicsPath()) {
            gp.AddEllipse(x - rad, y - rad, rad * 2, rad * 2);
            using (var pb = new PathGradientBrush(gp)) {
                pb.CenterPoint = new PointF(x, y);
                pb.CenterColor = Color.FromArgb(Math.Min(255, alpha), 255, 255, 255);
                pb.SurroundColors = new Color[] { Color.FromArgb(0, 255, 255, 255) };
                var st = g.Save(); g.SetClip(clip, CombineMode.Intersect); g.FillPath(pb, gp); g.Restore(st);
            }
        }
    }
}

// Glass pill gliding behind the selected sidebar item. It sits BEHIND the nav buttons: it paints the gaps between
// them, and each Flat TButton paints the part of the lens that crosses it (TButton.NavHost). Click handling is untouched.
public class NavGlass : Control {
    System.Collections.Generic.List<TButton> items = new System.Collections.Generic.List<TButton>();
    TButton sel; Spring y = new Spring(200f, 0.47f, 0.05f), hgt = new Spring(300f, 0.42f, 0.05f);
    float shim = -1f;   // resting highlight sweep 0..1
    float lx, lw, baseH; bool posed;
    GlassLayer layer = new GlassLayer(); LensStyle st = new LensStyle(); FrameTimer tm = new FrameTimer(); int sig = int.MinValue;
    Rectangle lastPaint = Rectangle.Empty;
    public NavGlass() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.Opaque, true);
        TabStop = false; layer.Frost = 0.35f;
        st.Magnify = 1.03f; st.Refract = 1.8f; st.Chroma = 0.10f; st.Tint = 0.06f; st.Spec = 1f; st.Glow = 0.10f; st.Shadow = 0.35f; st.Rim = 1f; st.Pad = 6; st.AnchorX = 0.1f;
        tm.Interval = 15; tm.Tick += delegate { Tick(); };
    }
    // Finds the Flat buttons of the parent panel and attaches to them.
    public void Bind() {
        if (Parent == null) return;
        items.Clear();
        foreach (Control c in Parent.Controls) { var b = c as TButton; if (b != null && b.Flat) { items.Add(b); b.NavHost = this; if (b.Selected) sel = b; } }
        Relayout();
        SendToBack();
    }
    internal void Relayout() {
        if (items.Count == 0) return;
        Rectangle u = items[0].Bounds;
        foreach (TButton b in items) u = Rectangle.Union(u, b.Bounds);
        u.Inflate(6, 6);
        if (Bounds != u) Bounds = u;
        if (!tm.Enabled && !posed) SnapToSel();
        sig = int.MinValue; Invalidate(); InvalidateItems(Rectangle.Empty, true);
    }
    void SnapToSel() {
        if (sel == null) return;
        RectangleF r = Target(sel);
        lx = r.X; lw = r.Width; baseH = r.Height;
        y.Snap(r.Y + r.Height / 2f); hgt.Snap(r.Height);
    }
    RectangleF Target(TButton b) { return new RectangleF(b.Left - Left + 3, b.Top - Top + 3, b.Width - 6, b.Height - 6); }   // capsule inset in the item
    internal void MoveTo(TButton b) {
        TButton old = sel; sel = b; posed = false;
        if (b == null) return;
        RectangleF r = Target(b);
        lx = r.X; lw = r.Width; baseH = r.Height;
        if (!Th.GlassOn || !IsHandleCreated || !Visible || old == null || FindForm() == null || !FindForm().Visible) { SnapToSel(); sig = int.MinValue; Invalidate(); return; }
        y.Target = r.Y + r.Height / 2f; hgt.Target = r.Height;
        // a little "lift": the pill swells as it leaves, then settles
        hgt.V += 140f; shim = -1f;
        sig = int.MinValue; tm.Start();
    }
    // Forces a pose (preview / tests): lens centre y and vertical speed.
    public void Pose(float centreY, float velocity) { Pose(centreY, velocity, -1f); }
    public void Pose(float centreY, float velocity, float shimmer) { posed = true; shim = shimmer; y.X = centreY; y.V = velocity; hgt.X = baseH; hgt.V = 0; Invalidate(); InvalidateItems(Rectangle.Empty, true); }
    void Tick() {
        float dt = FrameClock.StepMs / 1000f, k = FrameClock.StepMs / 15.6f;
        bool a = y.Step(dt); a |= hgt.Step(dt);
        // when it comes to rest: one gentle highlight sweep, then the timer stops
        if (!a && shim == -1f && !Th.LowFx) shim = 0f;
        if (shim >= 0f) { shim += 0.028f * k; if (shim > 1f) shim = -2f; else a = true; }
        Rectangle box = LensBox();
        Rectangle dirty = lastPaint.IsEmpty ? box : Rectangle.Union(box, lastPaint);
        lastPaint = box;
        Invalidate(dirty); InvalidateItems(dirty, false);
        if (!a) { tm.Stop(); shim = -1f; Invalidate(); InvalidateItems(Rectangle.Empty, true); }
    }
    void InvalidateItems(Rectangle r, bool all) {
        foreach (TButton b in items) {
            if (!b.Visible) continue;
            if (all) { b.Invalidate(); continue; }
            Rectangle br = new Rectangle(b.Left - Left, b.Top - Top, b.Width, b.Height);
            if (br.IntersectsWith(r)) { Rectangle x = Rectangle.Intersect(br, r); x.Offset(-br.X, -br.Y); b.Invalidate(x); }
        }
    }
    public RectangleF LensRect() {
        float v = y.V;
        float s = Math.Min(0.38f, Math.Abs(v) / 2600f);          // stretch along the motion (vertical)
        float h = hgt.X * (1f + s);
        float w = lw * (1f - s * 0.10f);
        return new RectangleF(lx + (lw - w) / 2f, y.X - h / 2f, w, h);
    }
    Rectangle LensBox() { RectangleF r = LensRect(); var b = Rectangle.Round(r); b.Inflate(st.Pad + 4, st.Pad + 4); return b; }
    int Sig() {
        unchecked {
            int h = 17;
            h = h * 31 + (sel == null ? -1 : items.IndexOf(sel));
            h = h * 31 + Th.Accent.ToArgb(); h = h * 31 + Width; h = h * 31 + Height;
            foreach (TButton b in items) { h = h * 31 + b.Top; h = h * 31 + (b.Visible ? 1 : 0); h = h * 31 + (b.Text == null ? 0 : b.Text.GetHashCode()); h = h * 31 + (b.Badge == null ? 0 : b.Badge.GetHashCode()); }
            return h;
        }
    }
    void EnsureBackdrop() {
        int s = Sig();
        if (s == sig && layer.Backdrop != null && layer.Width == Width && layer.Height == Height) return;
        sig = s;
        Graphics g = layer.Begin(Width, Height);
        Th.Back(g, this);
        foreach (TButton b in items) {
            if (!b.Visible) continue;
            var gs = g.Save(); g.TranslateTransform(b.Left - Left, b.Top - Top);
            b.PaintLabel(g, b == sel, 0f);
            g.Restore(gs);
        }
        layer.End();
    }
    // Paints the part of the lens that crosses 'who' (this panel or one of the buttons).
    internal void PaintOver(Graphics g, Control who) {
        if (!Th.GlassOn || sel == null || !sel.Visible) return;
        float ox = Left - who.Left, oy = Top - who.Top;
        Rectangle box = LensBox(); box.Offset((int)ox, (int)oy);
        if (!box.IntersectsWith(new Rectangle(0, 0, who.Width, who.Height))) return;
        EnsureBackdrop();
        RectangleF L = LensRect();
        st.Shimmer = shim >= 0f ? shim : -1f;
        layer.DrawLens(g, L, L.Height / 2f, st, ox, oy);
        // a small glowing dot rides on the glass
        using (var ap = new GraphicsPath()) {
            ap.AddEllipse(L.X + 7f + ox, L.Y + L.Height / 2f - 2.5f + oy, 5f, 5f);
            Th.Glow(g, ap, Th.Accent, 4, 0.7f);
            using (var ab = new SolidBrush(Th.Accent)) g.FillPath(ab, ap);
        }
    }
    // Own buffer (not OptimizedDoubleBuffer, which would blit over the buttons in DrawToBitmap / WM_PRINT).
    Bitmap buf; Graphics bufG;
    protected override void OnPaintBackground(PaintEventArgs e) { }
    protected override void OnPaint(PaintEventArgs e) {
        if (Width < 1 || Height < 1) return;
        if (buf == null || buf.Width != Width || buf.Height != Height) {
            if (bufG != null) bufG.Dispose(); if (buf != null) buf.Dispose();
            buf = new Bitmap(Width, Height, System.Drawing.Imaging.PixelFormat.Format32bppPArgb); bufG = Graphics.FromImage(buf);
        }
        Th.Hq(bufG); bufG.ResetClip(); bufG.SetClip(e.ClipRectangle);
        bufG.Clear(Th.BgOf(this));
        PaintOver(bufG, this);
        Graphics g = e.Graphics;
        // never paint over the buttons (they draw their own part of the lens)
        foreach (TButton b in items) if (b.Visible) g.ExcludeClip(new Rectangle(b.Left - Left, b.Top - Top, b.Width, b.Height));
        var cm = g.CompositingMode; g.CompositingMode = CompositingMode.SourceCopy;
        g.DrawImage(buf, e.ClipRectangle, e.ClipRectangle, GraphicsUnit.Pixel);
        g.CompositingMode = cm;
    }
    protected override void Dispose(bool disposing) {
        if (disposing) { tm.Dispose(); layer.Dispose(); if (bufG != null) bufG.Dispose(); if (buf != null) buf.Dispose(); }
        base.Dispose(disposing);
    }
}
