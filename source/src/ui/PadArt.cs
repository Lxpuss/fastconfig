using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;

// Clean line-art controller for the Controller overlay (own vector outlines, GDI+ paths only). Four layouts (Xbox,
// PlayStation, Switch Pro, Generic) in one 300 x 206 design space. The elements OverlayRenderer.Build already made
// carry the live state (buttons A, sticks X / Y, triggers V by id): this class only places them (Place) and draws them
// (Draw). Everything runs in C#, per frame it only reads that state: no script callbacks. Colours come from the
// overlay's own slots (Border = outline, FillOn = lit button, Fill = body tint, Label / LabelOn = glyphs), so colour
// effects such as the rainbow follow the shared overlay clock.
public static class PadArt {
    // Design space 300 x 228: a 28 px strip on top for the triggers, then the body (300 x 200, 1.5 : 1, like the reference drawings). Every
    // part is DEFINED in the normalised 0..1 body box (centres as fractions of the body width / height, sizes as fractions of the body
    // width) and only multiplied here, so it scales cleanly at any size.
    public const int W = 300, TopPad = 28, BodyH = 200, H = TopPad + BodyH;
    public static bool Letters = false;   // letters / symbols on the face buttons (off: the shapes alone, like the line drawings)
    public static readonly string[] Layouts = { "Xbox", "PlayStation", "Switch Pro", "Generic" };   /*i18n-ok: ids, not drawn*/
    public static readonly string[] PresetNames = { "Neon outline", "Filled", "Minimal", "Rainbow" };   /*i18n-ok: ids, not drawn*/
    public const int FillNone = 0, FillSoft = 1, FillSolid = 2;

    // A ready-made look: the overlay colour slots, outline thickness (tenths of px) and the body fill style.
    public class Preset {
        public string Fill, Border, Label, FillOn, LabelOn; public int FillA, BorderW, ArtFill;
    }
    public static Preset PresetAt(int i) {
        switch (i) {
            case 0: return new Preset { Fill = "#0B1020", FillA = 0, ArtFill = FillNone, Border = "#22E6FF", BorderW = 20, Label = "#22E6FF", FillOn = "#FF2BD6", LabelOn = "#FFFFFF" };
            case 1: return new Preset { Fill = "#1B2236", FillA = 100, ArtFill = FillSolid, Border = "#8FA3C8", BorderW = 12, Label = "#C9D4EA", FillOn = "#3DDC84", LabelOn = "#0B1020" };
            case 2: return new Preset { Fill = "#000000", FillA = 0, ArtFill = FillNone, Border = "#FFFFFF", BorderW = 10, Label = "#FFFFFF", FillOn = "#FFFFFF", LabelOn = "#000000" };
            default: return new Preset { Fill = "#10131C", FillA = 22, ArtFill = FillSoft, Border = "rainbow", BorderW = 16, Label = "rainbow", FillOn = "rainbow", LabelOn = "#10131C" };
        }
    }

    // component types
    const int TRound = 0, TStick = 1, TArm = 2, TPill = 3, TBumper = 4, TTrigger = 5, TBody = 6, TTouch = 7, TPaddle = 8, TKey = 9;
    class Comp {
        public string Id, Glyph = ""; public int Type; public float X, Y, W, H; public int Dir;
        public Comp(string id, int type, float x, float y, float w, float h) { Id = id; Type = type; X = x; Y = y; W = w; H = h; }
        public Comp G(string glyph) { Glyph = glyph; return this; }
        public Comp D(int dir) { Dir = dir; return this; }
    }
    class Deco { public int Kind; public float X, Y, R, R2; public Deco(int k, float x, float y, float r, float r2 = 0) { Kind = k; X = x; Y = y; R = r; R2 = r2; } }   // 0 ring, 1 square, 2 dot, 3 port, 5 d-pad cross (R = arm length, R2 = arm width)

    static Comp[][] layouts = new Comp[4][]; static Deco[][] decos = new Deco[4][];
    static Comp[] Layout(int opt) {
        int o = Math.Max(0, Math.Min(3, opt));
        lock (layouts) { if (layouts[o] == null) Make(o); }
        return layouts[o];
    }
    // centre at (xb, yb) of the BODY box (0..1 each; the body sits below the TopPad strip that holds the triggers), size (wf, hf) as
    // fractions of the body WIDTH (so a circle stays round)
    static float PX(float xb) { return xb * W; }
    static float PY(float yb) { return TopPad + yb * BodyH; }
    static Comp N(string id, int type, float xb, float yb, float wf, float hf) { return new Comp(id, type, PX(xb), PY(yb), wf * W, hf * W); }
    // measured on the reference line drawings (fractions of the body width): stick ring 16.5 %, face-button diamond 21 %, d-pad cross 14 %
    const float FaceD = 0.072f, FaceSpan = 0.21f, XDpad = 0.14f, XDpadW = 0.05f, PsKeyL = 0.062f, PsKeyW = 0.05f, PsKeyOff = 0.054f;
    static void Make(int o) {
        var l = new List<Comp>(); var d = new List<Deco>();
        bool ps = o == 1, sw = o == 2, gen = o == 3, sym = ps || gen;
        float stickD = sym ? 0.15f : 0.165f;
        l.Add(N("BODY", TBody, 0.5f, 0.5f, 0.99f, 0.74f));
        // bumpers: slim curved bars on the shoulders; triggers: curved paddles standing behind and above them
        float bx = sym ? 0.805f : 0.75f, bw = sym ? 0.14f : 0.23f;
        l.Add(N("LB", TBumper, 1f - bx, sym ? 0.06f : 0.07f, bw, 0.075f)); l.Add(N("RB", TBumper, bx, sym ? 0.06f : 0.07f, bw, 0.075f));
        foreach (bool left in new bool[] { true, false }) using (GraphicsPath tp = TriggerPath(o, left, 1f)) {
            RectangleF tb = tp.GetBounds();
            l.Add(new Comp(left ? "LT" : "RT", TTrigger, tb.X + tb.Width / 2f, tb.Y + tb.Height / 2f, tb.Width, tb.Height));
        }
        float lsx, lsy, rsx, rsy, dx, dy, fx, fy;
        if (ps) { lsx = 0.346f; rsx = 0.654f; lsy = rsy = 0.522f; dx = 0.199f; fx = 0.801f; dy = fy = 0.303f; }
        else if (gen) { lsx = 0.36f; rsx = 0.64f; lsy = rsy = 0.56f; dx = 0.20f; fx = 0.80f; dy = fy = 0.30f; }
        else { lsx = 0.251f; lsy = 0.306f; rsx = 0.626f; rsy = 0.535f; dx = 0.372f; dy = 0.535f; fx = 0.752f; fy = 0.303f; }   // Xbox / Switch: asymmetric
        l.Add(N("LS", TStick, lsx, lsy, stickD, stickD)); l.Add(N("RS", TStick, rsx, rsy, stickD, stickD));
        float cx = PX(dx), cy = PY(dy);
        if (sym) {   // four separate rounded keys
            float off = PsKeyOff * W, kl = PsKeyL * W, kw = PsKeyW * W;
            l.Add(new Comp("DU", TKey, cx, cy - off, kw, kl)); l.Add(new Comp("DD", TKey, cx, cy + off, kw, kl));
            l.Add(new Comp("DL", TKey, cx - off, cy, kl, kw)); l.Add(new Comp("DR", TKey, cx + off, cy, kl, kw));
        } else {     // one rounded cross inside a ring
            float L = XDpad * W / 2f, aw = XDpadW * W;
            l.Add(new Comp("DU", TArm, cx, cy - L / 2f, aw, L)); l.Add(new Comp("DD", TArm, cx, cy + L / 2f, aw, L));
            l.Add(new Comp("DL", TArm, cx - L / 2f, cy, L, aw)); l.Add(new Comp("DR", TArm, cx + L / 2f, cy, L, aw));
            d.Add(new Deco(5, cx, cy, L, aw));
            d.Add(new Deco(0, cx, cy, 0.0835f * W));
        }
        float fo = (FaceSpan - FaceD) / 2f;
        string gy = ps ? "t" : (sw ? "X" : "Y"), gb = ps ? "o" : (sw ? "A" : "B"), ga = ps ? "x" : (sw ? "B" : "A"), gx = ps ? "s" : (sw ? "Y" : "X");
        float fcx = PX(fx), fcy = PY(fy);
        l.Add(new Comp("Y", TRound, fcx, fcy - fo * W, FaceD * W, FaceD * W).G(gy)); l.Add(new Comp("A", TRound, fcx, fcy + fo * W, FaceD * W, FaceD * W).G(ga));
        l.Add(new Comp("X", TRound, fcx - fo * W, fcy, FaceD * W, FaceD * W).G(gx)); l.Add(new Comp("B", TRound, fcx + fo * W, fcy, FaceD * W, FaceD * W).G(gb));
        if (ps) {
            l.Add(N("TOUCH", TTouch, 0.5f, 0.197f, 0.341f, 0.219f));                         // big touchpad, top centre
            l.Add(N("VIEW", TPill, 0.297f, 0.115f, 0.032f, 0.052f)); l.Add(N("MENU", TPill, 0.703f, 0.115f, 0.032f, 0.052f));   // share / options ovals
            d.Add(new Deco(0, PX(0.5f), PY(0.52f), 0.0285f * W));                            // PS button
            for (int r = 0; r < 2; r++) for (int i = 0; i < 6; i++) d.Add(new Deco(2, PX(0.5f) + (i - 2.5f) * 0.0145f * W, PY(0.395f + r * 0.035f), 0.0035f * W));   // speaker dots
            d.Add(new Deco(3, PX(0.5f), PY(0.60f), 0.019f * W, 0.02f * W));                  // USB port notch
        } else if (sw) {
            l.Add(N("VIEW", TRound, 0.431f, 0.304f, 0.05f, 0.05f).G("-")); l.Add(N("MENU", TRound, 0.569f, 0.304f, 0.05f, 0.05f).G("+"));
            d.Add(new Deco(1, PX(0.5f), PY(0.46f), 0.02f * W));
        } else if (gen) {
            l.Add(N("VIEW", TPill, 0.46f, 0.30f, 0.055f, 0.026f)); l.Add(N("MENU", TPill, 0.54f, 0.30f, 0.055f, 0.026f));
        } else {
            l.Add(N("VIEW", TRound, 0.431f, 0.304f, 0.053f, 0.053f)); l.Add(N("MENU", TRound, 0.569f, 0.304f, 0.053f, 0.053f));   // two small centre buttons
        }
        l.Add(N("P1", TPaddle, 0.875f, 0.74f, 0.07f, 0.034f)); l.Add(N("P2", TPaddle, 0.885f, 0.84f, 0.07f, 0.034f));
        l.Add(N("P3", TPaddle, 0.125f, 0.74f, 0.07f, 0.034f)); l.Add(N("P4", TPaddle, 0.115f, 0.84f, 0.07f, 0.034f));
        layouts[o] = l.ToArray(); decos[o] = d.ToArray();
    }
    static Comp Find(Comp[] cs, string id) { for (int i = 0; i < cs.Length; i++) if (cs[i].Id == id) return cs[i]; return null; }

    // For tests and tools: one part of a layout in the normalised box. cx / cy = centre as a fraction of the width / height of the
    // overlay box, w / h = size as a fraction of the body WIDTH. false = no such part.
    public static bool Part(int opt, string id, out float cx, out float cy, out float w, out float h) {
        Comp c = Find(Layout(opt), id); cx = cy = w = h = 0;
        if (c == null) return false;
        cx = c.X / W; cy = c.Y / H; w = c.W / W; h = c.H / W; return true;
    }
    // Depth of the grips as a fraction of the body height: from the lowest point of the body up to the edge between the grips.
    public static float GripDepth(int opt) {
        using (GraphicsPath p = BodyPath(opt)) {
            p.Flatten(new Matrix(), 0.05f);
            float mid = 0, low = 0;
            foreach (PointF q in p.PathPoints) { low = Math.Max(low, q.Y); if (Math.Abs(q.X - W / 2f) < 0.02f * W) mid = Math.Max(mid, q.Y); }
            return (low - mid) / BodyH;
        }
    }

    // Sets every element's rectangle to its place in the art (the key picker hit-tests on these) and the overlay size.
    public static void Place(OverlayRenderer r) {
        Comp[] cs = Layout(r.Opt);
        foreach (OvElem e in r.Elems) {
            Comp c = Find(cs, e.Id);
            RectangleF rc = c == null ? RectangleF.Empty : new RectangleF(c.X - c.W / 2f, c.Y - c.H / 2f, c.W, c.H);
            e.Shell = null; e.Cell = rc; e.R = rc;
        }
        r.BaseW = W; r.BaseH = H;
    }

    // ----- outlines: Bezier paths in the BODY box (traced on the reference drawings), mirrored left / right by construction -----
    // a segment is a line (4 numbers: x0 y0 x1 y1) or a cubic Bezier (8 numbers); the right half runs from the top centre clockwise to the bottom centre
    static float[][] Half(int o) {
        if (o == 1 || o == 3) return new float[][] {   // PlayStation: flat top, big rounded handles, wide flat lower edge
            new float[] { 0.5f, 0.04f, 0.737f, 0.04f },
            new float[] { 0.737f, 0.04f, 0.78f, 0.05f, 0.83f, 0.07f, 0.872f, 0.098f }, new float[] { 0.872f, 0.098f, 0.93f, 0.14f, 0.97f, 0.30f, 0.996f, 0.50f },
            new float[] { 0.996f, 0.50f, 1.0f, 0.60f, 1.0f, 0.72f, 1.0f, 0.80f }, new float[] { 1.0f, 0.80f, 1.0f, 0.93f, 0.96f, 0.995f, 0.90f, 0.996f },
            new float[] { 0.90f, 0.996f, 0.85f, 0.996f, 0.825f, 0.92f, 0.79f, 0.82f }, new float[] { 0.79f, 0.82f, 0.76f, 0.74f, 0.74f, 0.685f, 0.69f, 0.67f },
            new float[] { 0.69f, 0.67f, 0.5f, 0.67f } };
        return new float[][] {   // Xbox / Switch: straight filled top bridge, wide shoulders, long grips with rounded points, flat bottom between them
            new float[] { 0.5f, 0.037f, 0.633f, 0.037f }, new float[] { 0.633f, 0.037f, 0.653f, 0.095f },
            new float[] { 0.653f, 0.095f, 0.70f, 0.045f, 0.79f, 0.062f, 0.849f, 0.115f }, new float[] { 0.849f, 0.115f, 0.866f, 0.128f, 0.876f, 0.14f, 0.884f, 0.165f },
            new float[] { 0.884f, 0.165f, 0.93f, 0.30f, 0.975f, 0.52f, 0.992f, 0.68f }, new float[] { 0.992f, 0.68f, 1.006f, 0.81f, 0.99f, 0.91f, 0.945f, 0.965f },
            new float[] { 0.945f, 0.965f, 0.925f, 0.99f, 0.905f, 1.002f, 0.886f, 0.996f }, new float[] { 0.886f, 0.996f, 0.874f, 0.992f, 0.862f, 0.975f, 0.732f, 0.772f },
            new float[] { 0.732f, 0.772f, 0.718f, 0.75f, 0.705f, 0.737f, 0.68f, 0.737f }, new float[] { 0.68f, 0.737f, 0.5f, 0.737f } };
    }
    // the detail line under the Xbox / Switch top bridge (inside the filled body, not a cut-out), from bumper to bumper
    static void BridgeLine(Graphics g, Pen pen) {
        PointF a = Pt(0.653f, 0.095f, true), b = Pt(0.597f, 0.207f, true), c = Pt(0.597f, 0.207f, false), d = Pt(0.653f, 0.095f, false);
        g.DrawLines(pen, new PointF[] { a, new PointF(b.X - 2f, b.Y - 4f), new PointF(b.X - 0.5f, b.Y - 1f), new PointF(b.X + 3f, b.Y),
            new PointF(c.X - 3f, c.Y), new PointF(c.X + 0.5f, c.Y - 1f), new PointF(c.X + 2f, c.Y - 4f), d });
    }
    static PointF Pt(float xb, float yb, bool mirror) { return new PointF((mirror ? 1f - xb : xb) * W, PY(yb)); }
    static GraphicsPath BodyPath(int o) {
        var p = new GraphicsPath(); float[][] half = Half(o);
        foreach (float[] s in half) {
            if (s.Length == 4) p.AddLine(Pt(s[0], s[1], false), Pt(s[2], s[3], false));
            else p.AddBezier(Pt(s[0], s[1], false), Pt(s[2], s[3], false), Pt(s[4], s[5], false), Pt(s[6], s[7], false));
        }
        for (int i = half.Length - 1; i >= 0; i--) {
            float[] s = half[i];
            if (s.Length == 4) p.AddLine(Pt(s[2], s[3], true), Pt(s[0], s[1], true));
            else p.AddBezier(Pt(s[6], s[7], true), Pt(s[4], s[5], true), Pt(s[2], s[3], true), Pt(s[0], s[1], true));
        }
        p.CloseFigure();
        return p;
    }
    static void RoundRect(GraphicsPath p, float x, float y, float w, float h, float r) {
        float d = Math.Min(r * 2, Math.Min(w, h));
        p.AddArc(x, y, d, d, 180, 90); p.AddArc(x + w - d, y, d, d, 270, 90); p.AddArc(x + w - d, y + h - d, d, d, 0, 90); p.AddArc(x, y + h - d, d, d, 90, 90); p.CloseFigure();
    }
    // a closed polygon with rounded corners (radius r)
    static GraphicsPath RoundPoly(PointF[] v, float r) {
        var p = new GraphicsPath(); int n = v.Length; PointF? first = null; PointF last = PointF.Empty;
        for (int i = 0; i < n; i++) {
            PointF a = v[(i + n - 1) % n], b = v[i], c = v[(i + 1) % n];
            float la = (float)Math.Sqrt((a.X - b.X) * (a.X - b.X) + (a.Y - b.Y) * (a.Y - b.Y)), lc = (float)Math.Sqrt((c.X - b.X) * (c.X - b.X) + (c.Y - b.Y) * (c.Y - b.Y));
            float ta = Math.Min(r / la, 0.5f), tc = Math.Min(r / lc, 0.5f);
            PointF p1 = new PointF(b.X + (a.X - b.X) * ta, b.Y + (a.Y - b.Y) * ta), p2 = new PointF(b.X + (c.X - b.X) * tc, b.Y + (c.Y - b.Y) * tc);
            if (first == null) first = p1; else p.AddLine(last, p1);
            p.AddBezier(p1, new PointF(p1.X + (b.X - p1.X) * 0.55f, p1.Y + (b.Y - p1.Y) * 0.55f), new PointF(p2.X + (b.X - p2.X) * 0.55f, p2.Y + (b.Y - p2.Y) * 0.55f), p2);
            last = p2;
        }
        p.CloseFigure(); return p;
    }
    static GraphicsPath CrossPath(float cx, float cy, float L, float aw) {
        float h = aw / 2f;
        return RoundPoly(new PointF[] { new PointF(cx - h, cy - L), new PointF(cx + h, cy - L), new PointF(cx + h, cy - h), new PointF(cx + L, cy - h), new PointF(cx + L, cy + h), new PointF(cx + h, cy + h),
            new PointF(cx + h, cy + L), new PointF(cx - h, cy + L), new PointF(cx - h, cy + h), new PointF(cx - L, cy + h), new PointF(cx - L, cy - h), new PointF(cx - h, cy - h) }, aw * 0.28f);
    }
    // the top arc of a bumper (4 Bezier points in the body box) and the shoulder end it sits on
    static float[] BumperArc(int o) {
        if (o == 1 || o == 3) return new float[] { 0.737f, 0.045f, 0.76f, -0.015f, 0.84f, -0.02f, 0.875f, 0.065f, 0.872f, 0.098f };
        return new float[] { 0.633f, 0.037f, 0.682f, -0.012f, 0.81f, 0.0f, 0.843f, 0.08f, 0.849f, 0.115f };
    }
    // bar = the closed bumper (fill), edge = what is stroked (the arc and the end caps: the lower edge is the body outline itself)
    static void BumperPaths(int o, bool left, out GraphicsPath bar, out GraphicsPath edge) {
        float[] a = BumperArc(o); bool m = left;
        PointF p0 = Pt(a[0], a[1], m), p1 = Pt(a[2], a[3], m), p2 = Pt(a[4], a[5], m), p3 = Pt(a[6], a[7], m), p4 = Pt(a[8], a[9], m);
        float[] sh = Half(o)[o == 1 || o == 3 ? 1 : 2];   // the shoulder-top segment the bumper rests on
        bar = new GraphicsPath(); bar.AddBezier(p0, p1, p2, p3); bar.AddLine(p3, p4);
        bar.AddBezier(p4, Pt(sh[4], sh[5], m), Pt(sh[2], sh[3], m), Pt(sh[0], sh[1], m)); bar.CloseFigure();
        edge = new GraphicsPath(); edge.AddBezier(p0, p1, p2, p3); edge.AddLine(p3, p4);
        edge.StartFigure(); edge.AddLine(Pt(sh[0], sh[1], m), p0);
    }
    // The right trigger: two cubics in design px (y relative to the top of the body box). The lower edge runs along the
    // bumper with a small gap, the upper one is the rounded back of the paddle. The left trigger is the mirror image.
    static float[] TriggerCurves(int o) {
        if (o == 1 || o == 3) return new float[] { 226, 0, 233, -6, 250, -6, 260, 5,     227, -15, 229, -28, 253, -28, 259, -8 };
        return new float[] { 199, -1, 212, -7, 236, -6, 248, 6,     202, -15, 205, -27, 240, -28, 247, -7 };
    }
    // The part of the trigger from its lower edge up to level v (1 = the whole shape): the pressure fill follows the curve.
    static GraphicsPath TriggerPath(int o, bool left, float v) {
        float[] c = TriggerCurves(o); var lo = new PointF[4]; var hi = new PointF[4];
        for (int i = 0; i < 4; i++) {
            float x0 = c[i * 2], y0 = c[i * 2 + 1], x1 = x0 + (c[8 + i * 2] - x0) * v, y1 = y0 + (c[9 + i * 2] - y0) * v;
            lo[i] = new PointF(left ? W - x0 : x0, TopPad + y0); hi[i] = new PointF(left ? W - x1 : x1, TopPad + y1);
        }
        var p = new GraphicsPath();
        p.AddBezier(lo[0], lo[1], lo[2], lo[3]);
        p.AddLine(lo[3], hi[3]);
        p.AddBezier(hi[3], hi[2], hi[1], hi[0]);
        p.CloseFigure(); return p;
    }

    // ----- colours -----
    static Color Mul(Color c, float a) { a = Math.Max(0f, Math.Min(1f, a)); return Color.FromArgb((int)Math.Round(c.A * a), c.R, c.G, c.B); }
    static Color Mix(Color a, Color b, float t) { t = Math.Max(0f, Math.Min(1f, t)); return Color.FromArgb((int)(a.A + (b.A - a.A) * t), (int)(a.R + (b.R - a.R) * t), (int)(a.G + (b.G - a.G) * t), (int)(a.B + (b.B - a.B) * t)); }

    static readonly Dictionary<string, GraphicsPath> glyphs = new Dictionary<string, GraphicsPath>();
    // letters / symbols as paths centred on the origin, 1 design unit = 1 px at 100 %, cached
    static GraphicsPath Glyph(string g) {
        GraphicsPath p;
        lock (glyphs) {
            if (glyphs.TryGetValue(g, out p)) return p;
            p = new GraphicsPath();
            switch (g) {
                case "t": p.AddPolygon(new PointF[] { new PointF(0, -5.2f), new PointF(5.2f, 4f), new PointF(-5.2f, 4f) }); break;
                case "o": p.AddEllipse(-4.6f, -4.6f, 9.2f, 9.2f); break;
                case "s": p.AddRectangle(new RectangleF(-4.3f, -4.3f, 8.6f, 8.6f)); break;
                case "x": p.AddLine(-4.4f, -4.4f, 4.4f, 4.4f); p.StartFigure(); p.AddLine(4.4f, -4.4f, -4.4f, 4.4f); break;
                case "+": p.AddLine(-3.6f, 0, 3.6f, 0); p.StartFigure(); p.AddLine(0, -3.6f, 0, 3.6f); break;
                case "-": p.AddLine(-3.6f, 0, 3.6f, 0); break;
                default: {
                    FontStyle st; FontFamily ff = OverlayRenderer.LabelFamily(2, out st);
                    using (var sf = new StringFormat(StringFormat.GenericTypographic)) p.AddString(g, ff, (int)st, 11.5f, new PointF(0, 0), sf);
                    RectangleF b = p.GetBounds();
                    using (var m = new Matrix()) { m.Translate(-(b.X + b.Width / 2f), -(b.Y + b.Height / 2f)); p.Transform(m); }
                    break;
                }
            }
            glyphs[g] = p; return p;
        }
    }
    // symbols are line art (outlines, like the real ones); the letters A B X Y are filled
    static bool Outlined(string g) { return g == "x" || g == "+" || g == "-" || g == "o" || g == "s" || g == "t"; }

    // ----- drawing -----
    public static void Draw(OverlayRenderer r, Graphics g, float ox, float oy, float s, double clock, float op) {
        Comp[] cs = Layout(r.Opt); Deco[] ds = decos[Math.Max(0, Math.Min(3, r.Opt))];
        GraphicsState gs = g.Save();
        try {
            g.SmoothingMode = SmoothingMode.AntiAlias; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            g.TranslateTransform(ox, oy); g.ScaleTransform(s, s);
            float lw = Math.Max(0.6f, r.BorderW * 0.1f);
            float aB = r.BorderA / 100f * op, aFo = r.FillOnA / 100f * op, aL = r.LabelA / 100f * op, aLo = r.LabelOnA / 100f * op;
            float aFill = r.ArtFill == FillNone ? 0f : (r.ArtFill == FillSolid ? Math.Max(r.FillA / 100f, 0.85f) : (r.FillA > 0 ? r.FillA / 100f : 0.22f)) * op;
            bool bodyOn = false;
            foreach (OvElem e in r.Elems) if (e.Id == "BODY" && (!e.Hidden || r.ShowHidden)) { bodyOn = true; break; }
            // body: tint first, then the outline as one stroke (a gradient when the colour is an effect)
            if (bodyOn) {
                using (GraphicsPath body = BodyPath(r.Opt)) {
                    if (aFill > 0.003f) using (var fb = new SolidBrush(Mul(r.Fill.Sample(0.5, clock), aFill))) g.FillPath(fb, body);
                    using (Pen pen = GradPen(r, 0, W, clock, aB, lw)) {
                        g.DrawPath(pen, body);
                        if (r.Opt == 0 || r.Opt == 2) BridgeLine(g, pen);
                    }
                }
                foreach (Deco d in ds) {
                    if (d.Kind == 5) continue;
                    Color dcol = Mul(r.Border.Sample(d.X / W, clock), aB);
                    if (d.Kind == 2) { using (var b = new SolidBrush(dcol)) g.FillEllipse(b, d.X - d.R, d.Y - d.R, d.R * 2, d.R * 2); continue; }
                    using (Pen pen = new Pen(dcol, lw) { LineJoin = LineJoin.Round }) {
                        if (d.Kind == 0) g.DrawEllipse(pen, d.X - d.R, d.Y - d.R, d.R * 2, d.R * 2);
                        else if (d.Kind == 3) using (GraphicsPath pp = new GraphicsPath()) { RoundRect(pp, d.X - d.R, d.Y - d.R2, d.R * 2, d.R2 * 2, 2.5f); g.DrawPath(pen, pp); }
                        else g.DrawRectangle(pen, d.X - d.R, d.Y - d.R, d.R * 2, d.R * 2);
                    }
                }
            }
            GraphicsPath crossPath = null; bool crossDrawn = false;
            foreach (Deco dd in ds) if (dd.Kind == 5) crossPath = CrossPath(dd.X, dd.Y, dd.R, dd.R2);
            try {
            foreach (OvElem e in r.Elems) {
                if (e.Id.Length == 0 || e.Id == "BODY") continue;
                bool ghost = r.ShowHidden && e.Hidden;
                if (e.Hidden && !ghost) continue;
                Comp c = Find(cs, e.Id); if (c == null) continue;
                float a = ghost ? 0f : Math.Max(0f, Math.Min(1f, e.A)), gf = ghost ? 0.3f : 1f;
                float p = c.X / W;
                Color line = Mul(r.Border.Sample(p, clock), Math.Max(aB, ghost ? 0.8f : 0f) * gf);
                Color lit = Mul(r.FillOn.Sample(p, clock), aFo * gf);
                Color idle = Mul(r.Fill.Sample(p, clock), aFill * 0.8f * gf);
                Color gl = Mix(Mul(r.Label.Sample(p, clock), aL * gf), Mul(r.LabelOn.Sample(p, clock), aLo), a);
                if (r.HoverId != null && r.HoverId == e.Id) using (var hp = new Pen(Color.FromArgb(235, 255, 255, 255), 1.4f)) { hp.DashStyle = DashStyle.Dash; g.DrawRectangle(hp, c.X - c.W / 2 - 3, c.Y - c.H / 2 - 3, c.W + 6, c.H + 6); }
                using (Pen pen = new Pen(line, lw) { LineJoin = LineJoin.Round, StartCap = LineCap.Round, EndCap = LineCap.Round }) {
                    switch (c.Type) {
                        case TStick: {   // fixed socket ring with a shallow well; the shaded cap with its concave centre follows the stick
                            float R = c.W / 2f, reach = R * 0.40f, kr = R * 0.62f * (1f - 0.07f * a);   // a clicked cap sinks a little
                            float mx = ghost ? 0 : e.X, my = ghost ? 0 : e.Y, mm = (float)Math.Sqrt(mx * mx + my * my); if (mm > 1f) { mx /= mm; my /= mm; mm = 1f; }
                            if (!Clear(idle)) using (var b = new SolidBrush(idle)) g.FillEllipse(b, c.X - R, c.Y - R, R * 2, R * 2);
                            using (var b = new SolidBrush(Color.FromArgb((int)(50 * aB * gf), 0, 0, 0))) g.FillEllipse(b, c.X - R * 0.84f, c.Y - R * 0.84f, R * 1.68f, R * 1.68f);
                            if (a > 0.01f) using (var b = new SolidBrush(Mul(lit, a * 0.4f))) g.FillEllipse(b, c.X - R, c.Y - R, R * 2, R * 2);   // stick click
                            Color on = Mul(r.FillOn.Sample(p, clock), Math.Max(aFo, aB) * gf);
                            using (var sp = new Pen(Mix(line, on, a), lw * (1f + 0.7f * a))) g.DrawEllipse(sp, c.X - R, c.Y - R, R * 2, R * 2);
                            float kx = c.X + mx * reach, ky = c.Y - my * reach;   // linear: the cap travels as far as the real stick
                            Color kc = Mix(line, on, Math.Max(Math.Min(1f, mm * 1.6f), a));
                            RectangleF cap = new RectangleF(kx - kr, ky - kr, kr * 2, kr * 2);
                            if (!Clear(idle)) using (var b = new SolidBrush(Mix(idle, Color.FromArgb(idle.A, line.R, line.G, line.B), 0.12f))) g.FillEllipse(b, cap);
                            Shade(g, cap, Mul(line, 0.30f), Mul(line, 0.04f));
                            if (a > 0.01f) using (var b = new SolidBrush(Mul(lit, a))) g.FillEllipse(b, cap);
                            float dr = kr * 0.62f; RectangleF dish = new RectangleF(kx - dr, ky - dr, dr * 2, dr * 2);
                            Shade(g, dish, Color.FromArgb((int)(105 * aB * gf), 0, 0, 0), Mul(line, 0.22f));   // concave: dark where the rim shades it, lit opposite
                            using (var kp = new Pen(kc, lw)) g.DrawEllipse(kp, cap);
                            using (var dp = new Pen(Mul(kc, 0.8f), Math.Max(0.6f, lw * 0.75f))) g.DrawEllipse(dp, dish);
                            break;
                        }
                        case TRound: {
                            float R = c.W / 2f;
                            if (!Clear(idle)) using (var b = new SolidBrush(idle)) g.FillEllipse(b, c.X - R, c.Y - R, R * 2, R * 2);
                            if (a > 0.01f) using (var b = new SolidBrush(Mul(lit, a))) g.FillEllipse(b, c.X - R, c.Y - R, R * 2, R * 2);
                            g.DrawEllipse(pen, c.X - R, c.Y - R, R * 2, R * 2);
                            if (Letters && c.Glyph.Length > 0 && !Clear(gl)) Paint(g, Glyph(c.Glyph), c.X, c.Y, gl, Math.Max(0.9f, lw * 0.8f), Outlined(c.Glyph), c.W < 14 ? 0.85f : 1f);
                            break;
                        }
                        case TArm: {   // one rounded cross: filled / outlined once, each arm lights on its own
                            if (crossPath == null) break;
                            if (!crossDrawn) {
                                crossDrawn = true;
                                if (!Clear(idle)) using (var b = new SolidBrush(idle)) g.FillPath(b, crossPath);
                            }
                            if (a > 0.01f) {
                                Region old = g.Clip; g.SetClip(crossPath, CombineMode.Intersect);
                                using (var b = new SolidBrush(Mul(lit, a))) g.FillRectangle(b, c.X - c.W / 2, c.Y - c.H / 2, c.W, c.H);
                                g.Clip = old;
                            }
                            break;
                        }
                        case TKey: using (GraphicsPath kp = new GraphicsPath()) {
                            RoundRect(kp, c.X - c.W / 2, c.Y - c.H / 2, c.W, c.H, Math.Min(c.W, c.H) * 0.4f);
                            if (!Clear(idle)) using (var b = new SolidBrush(idle)) g.FillPath(b, kp);
                            if (a > 0.01f) using (var b = new SolidBrush(Mul(lit, a))) g.FillPath(b, kp);
                            g.DrawPath(pen, kp);
                            break;
                        }
                        case TPill: case TPaddle: using (GraphicsPath pp = new GraphicsPath()) {
                            RoundRect(pp, c.X - c.W / 2, c.Y - c.H / 2, c.W, c.H, Math.Min(c.W, c.H) / 2f);
                            if (!Clear(idle)) using (var b = new SolidBrush(idle)) g.FillPath(b, pp);
                            if (a > 0.01f) using (var b = new SolidBrush(Mul(lit, a))) g.FillPath(b, pp);
                            g.DrawPath(pen, pp);
                            break;
                        }
                        case TTouch: using (GraphicsPath tp = new GraphicsPath()) {
                            RoundRect(tp, c.X - c.W / 2, c.Y - c.H / 2, c.W, c.H, 9);
                            if (!Clear(idle)) using (var b = new SolidBrush(idle)) g.FillPath(b, tp);
                            if (a > 0.01f) using (var b = new SolidBrush(Mul(lit, a * 0.6f))) g.FillPath(b, tp);
                            g.DrawPath(pen, tp);
                            break;
                        }
                        case TBumper: {
                            GraphicsPath bp, ep; BumperPaths(r.Opt, c.X < W / 2f, out bp, out ep);
                            using (bp) using (ep) {
                                if (!Clear(idle)) using (var b = new SolidBrush(idle)) g.FillPath(b, bp);
                                if (a > 0.01f) using (var b = new SolidBrush(Mul(lit, a))) g.FillPath(b, bp);
                                g.DrawPath(pen, ep);
                            }
                            break;
                        }
                        case TTrigger: {   // a curved paddle behind the bumper that fills upwards with the pressure
                            float v = ghost ? 0f : Math.Max(0f, Math.Min(1f, e.V)); bool left = c.X < W / 2f;
                            using (GraphicsPath tp = TriggerPath(r.Opt, left, 1f)) {
                                if (!Clear(idle)) using (var b = new SolidBrush(idle)) g.FillPath(b, tp);
                                if (v > 0.01f) using (GraphicsPath fp = TriggerPath(r.Opt, left, v)) using (var b = new SolidBrush(lit)) g.FillPath(b, fp);
                                g.DrawPath(pen, tp);
                            }
                            break;
                        }
                    }
                }
            }
            if (crossPath != null && !crossDrawn) { }
            if (crossPath != null && crossDrawn) {
                using (Pen cp = new Pen(Mul(r.Border.Sample(0.35, clock), aB), lw) { LineJoin = LineJoin.Round }) g.DrawPath(cp, crossPath);
            }
            } finally { if (crossPath != null) crossPath.Dispose(); }
        } finally { g.Restore(gs); }
    }
    static bool Clear(Color c) { return c.A < 4; }
    // a disc shaded from the top left to the bottom right
    static void Shade(Graphics g, RectangleF r, Color from, Color to) {
        using (var b = new LinearGradientBrush(RectangleF.Inflate(r, 1f, 1f), from, to, 55f)) g.FillEllipse(b, r);
    }
    static void Paint(Graphics g, GraphicsPath gp, float x, float y, Color c, float lw, bool outline, float k) {
        GraphicsState st = g.Save();
        g.TranslateTransform(x, y); if (k != 1f) g.ScaleTransform(k, k);
        if (outline) using (var pen = new Pen(c, lw) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round }) g.DrawPath(pen, gp);
        else using (var b = new SolidBrush(c)) g.FillPath(b, gp);
        g.Restore(st);
    }
    // the outline pen: a plain colour, or a gradient across the width when the colour is an effect
    static Pen GradPen(OverlayRenderer r, float x0, float x1, double clock, float alpha, float w) {
        Pen pen;
        if (r.Border.Fx == null) pen = new Pen(Mul(r.Border.Fixed, alpha), w);
        else {
            var br = new LinearGradientBrush(new RectangleF(x0, 0, x1 - x0, 10), Color.White, Color.White, 0f);
            var cb = new ColorBlend(5); cb.Positions = new float[] { 0, 0.25f, 0.5f, 0.75f, 1f };
            cb.Colors = new Color[5]; for (int i = 0; i < 5; i++) cb.Colors[i] = Mul(r.Border.Sample(cb.Positions[i], clock), alpha);
            br.InterpolationColors = cb;
            pen = new Pen(br, w); br.Dispose();
        }
        pen.LineJoin = LineJoin.Round; pen.StartCap = LineCap.Round; pen.EndCap = LineCap.Round;
        return pen;
    }
}
