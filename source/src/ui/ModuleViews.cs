// Modules: icons drawn as code (24 px grid, 1.6 px round stroke, 12 % fill behind the stroke, solid dots as accents),
// the sidebar item, the heart button, the master switch (ActiveSwitch), the module store card, the page fade. Logic: src\core\Modules.ps1.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Windows.Forms;

// Tiny SVG path reader (M L H V C A Z, absolute and relative): the icons are written like their SVG references.
public static class SvgPath {
    public static GraphicsPath Parse(string d) {
        var p = new GraphicsPath();
        var tk = Tokens(d); int i = 0; char cmd = 'M';
        PointF cur = PointF.Empty, start = PointF.Empty; bool open = false;
        while (i < tk.Count) {
            if (tk[i].Length == 1 && char.IsLetter(tk[i][0])) { cmd = tk[i][0]; i++; }
            bool rel = char.IsLower(cmd); char c = char.ToUpperInvariant(cmd);
            float ox = rel ? cur.X : 0, oy = rel ? cur.Y : 0;
            switch (c) {
                case 'M': {
                    var q = new PointF(ox + N(tk, ref i), oy + N(tk, ref i));
                    if (open) p.StartFigure();
                    cur = start = q; open = true; cmd = rel ? 'l' : 'L'; break; }
                case 'L': { var q = new PointF(ox + N(tk, ref i), oy + N(tk, ref i)); p.AddLine(cur, q); cur = q; break; }
                case 'H': { var q = new PointF((rel ? cur.X : 0) + N(tk, ref i), cur.Y); p.AddLine(cur, q); cur = q; break; }
                case 'V': { var q = new PointF(cur.X, (rel ? cur.Y : 0) + N(tk, ref i)); p.AddLine(cur, q); cur = q; break; }
                case 'C': {
                    var a = new PointF(ox + N(tk, ref i), oy + N(tk, ref i)); var b = new PointF(ox + N(tk, ref i), oy + N(tk, ref i));
                    var q = new PointF(ox + N(tk, ref i), oy + N(tk, ref i)); p.AddBezier(cur, a, b, q); cur = q; break; }
                case 'A': {
                    float rx = N(tk, ref i), ry = N(tk, ref i), rot = N(tk, ref i); bool large = N(tk, ref i) != 0, sweep = N(tk, ref i) != 0;
                    var q = new PointF(ox + N(tk, ref i), oy + N(tk, ref i)); Arc(p, cur, q, rx, ry, rot, large, sweep); cur = q; break; }
                case 'Z': { p.CloseFigure(); cur = start; open = false; break; }
                default: i++; break;
            }
        }
        return p;
    }
    static float N(List<string> t, ref int i) { return float.Parse(t[i++], CultureInfo.InvariantCulture); }
    static List<string> Tokens(string d) {
        var l = new List<string>(); int i = 0;
        while (i < d.Length) {
            char ch = d[i];
            if (char.IsLetter(ch) && ch != 'e') { l.Add(ch.ToString()); i++; continue; }
            if (ch == ',' || char.IsWhiteSpace(ch)) { i++; continue; }
            int s = i; bool dot = false;
            if (ch == '-' || ch == '+') i++;
            while (i < d.Length && (char.IsDigit(d[i]) || (d[i] == '.' && !dot))) { if (d[i] == '.') dot = true; i++; }
            if (i == s) { i++; continue; }
            l.Add(d.Substring(s, i - s));
        }
        return l;
    }
    // SVG endpoint arc -> cubic Beziers (SVG spec F.6.5).
    static void Arc(GraphicsPath p, PointF a, PointF b, float rx, float ry, float rotDeg, bool large, bool sweep) {
        if (rx == 0 || ry == 0) { p.AddLine(a, b); return; }
        double phi = rotDeg * Math.PI / 180, cs = Math.Cos(phi), sn = Math.Sin(phi);
        double dx = (a.X - b.X) / 2.0, dy = (a.Y - b.Y) / 2.0;
        double x1 = cs * dx + sn * dy, y1 = -sn * dx + cs * dy;
        double Rx = Math.Abs(rx), Ry = Math.Abs(ry);
        double lam = x1 * x1 / (Rx * Rx) + y1 * y1 / (Ry * Ry);
        if (lam > 1) { double s = Math.Sqrt(lam); Rx *= s; Ry *= s; }
        double num = Rx * Rx * Ry * Ry - Rx * Rx * y1 * y1 - Ry * Ry * x1 * x1, den = Rx * Rx * y1 * y1 + Ry * Ry * x1 * x1;
        double co = Math.Sqrt(Math.Max(0, num / den)); if (large == sweep) co = -co;
        double cx1 = co * Rx * y1 / Ry, cy1 = -co * Ry * x1 / Rx;
        double cx = cs * cx1 - sn * cy1 + (a.X + b.X) / 2.0, cy = sn * cx1 + cs * cy1 + (a.Y + b.Y) / 2.0;
        double t1 = Math.Atan2((y1 - cy1) / Ry, (x1 - cx1) / Rx), t2 = Math.Atan2((-y1 - cy1) / Ry, (-x1 - cx1) / Rx);
        double dt = t2 - t1;
        if (sweep && dt < 0) dt += 2 * Math.PI; else if (!sweep && dt > 0) dt -= 2 * Math.PI;
        int segs = (int)Math.Ceiling(Math.Abs(dt) / (Math.PI / 2)); if (segs < 1) segs = 1;
        double step = dt / segs, k = 4.0 / 3.0 * Math.Tan(step / 4);
        PointF prev = a;
        for (int s = 0; s < segs; s++) {
            double ta = t1 + s * step, tb = ta + step;
            double ca = Math.Cos(ta), sa = Math.Sin(ta), cb = Math.Cos(tb), sb = Math.Sin(tb);
            Func<double, double, PointF> M = (ux, uy) => new PointF((float)(cs * Rx * ux - sn * Ry * uy + cx), (float)(sn * Rx * ux + cs * Ry * uy + cy));
            PointF c1 = M(ca - k * sa, sa + k * ca), c2 = M(cb + k * sb, sb - k * cb), e = (s == segs - 1) ? b : M(cb, sb);
            p.AddBezier(prev, c1, c2, e); prev = e;
        }
    }
}

public static class ModuleIcons {
    public static readonly string[] Kinds = { "home", "screen", "game", "crosshair", "overlays", "stats", "controller", "optimization", "modules", "settings", "decor",
        "launch", "sticks", "pccheck", "sensitivity", "keypresets", "accounts", "sharing", "backup", "netdiag", "mic", "nowplaying", "extratools", "appvolume" };
    static Graphics G; static Color C; static float A = 1f;
    static Pen Pn(float w, float op) { var p = new Pen(Color.FromArgb(Math.Max(0, Math.Min(255, (int)(255 * op * A))), C), w * Weight); p.StartCap = p.EndCap = LineCap.Square; p.LineJoin = LineJoin.Bevel; return p; }
    public const float Weight = 1.28f;
    static Brush Fill(float op) { return new SolidBrush(Color.FromArgb(Math.Max(0, Math.Min(255, (int)(255 * op * A))), C)); }
    // stroke (+ 12 % fill when fill = true)
    static void P(string d, bool fill, float w = 1.6f, float op = 1f) {
        using (var gp = SvgPath.Parse(d)) {
            if (fill) using (var b = Fill(0.24f)) G.FillPath(b, gp);
            using (var pen = Pn(w, op)) G.DrawPath(pen, gp);
        }
    }
    static void Circ(double dcx, double dcy, double dr, bool fill, float w = 1.6f) { float cx = (float)dcx, cy = (float)dcy, r = (float)dr;
        if (fill) using (var b = Fill(0.24f)) G.FillEllipse(b, cx - r, cy - r, 2 * r, 2 * r);
        using (var pen = Pn(w, 1f)) G.DrawEllipse(pen, cx - r, cy - r, 2 * r, 2 * r);
    }
    static void Ln(double x1, double y1, double x2, double y2, float w = 1.6f) { using (var pen = Pn(w, 1f)) G.DrawLine(pen, (float)x1, (float)y1, (float)x2, (float)y2); }
    static void Dot(double dcx, double dcy, double dr) { float cx = (float)dcx, cy = (float)dcy, r = (float)dr * 1.1f; using (var b = Fill(1f)) G.FillPolygon(b, new PointF[] { new PointF(cx - r * 0.6f, cy - r), new PointF(cx + r * 1.2f, cy - r), new PointF(cx + r * 0.6f, cy + r), new PointF(cx - r * 1.2f, cy + r) }); }
    static void Box(double x, double y, double w, double h, double r, bool fill) {
        using (var gp = Th.Cut(new RectangleF((float)x, (float)y, (float)w, (float)h), (float)r + 1.4f)) {
            if (fill) using (var b = Fill(0.24f)) G.FillPath(b, gp);
            using (var pen = Pn(1.6f, 1f)) G.DrawPath(pen, gp);
        }
    }

    // Draws icon 'kind' in the square 'r' (24 px grid scaled to r), colour 'c', opacity 'alpha'.
    public static void Draw(Graphics g, string kind, RectangleF r, Color c, float alpha) {
        if (g == null) return;
        var st = g.Save();
        g.SmoothingMode = SmoothingMode.AntiAlias; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
        float s = Math.Min(r.Width, r.Height) / 24f;
        g.TranslateTransform(r.X + (r.Width - 24 * s) / 2f, r.Y + (r.Height - 24 * s) / 2f); g.ScaleTransform(s, s);
        G = g; C = c; A = alpha;
        try {
            switch (kind) {
                case "home":
                    P("M3.8 10.6L12 3.9l8.2 6.7V19a1.6 1.6 0 0 1-1.6 1.6H5.4A1.6 1.6 0 0 1 3.8 19z", true);   /*i18n-ok*/
                    P("M9.8 20.6v-4.4a2.2 2.2 0 0 1 4.4 0v4.4", false); Dot(12, 11.4, 1.2f); break;   /*i18n-ok*/
                case "screen":
                    Box(2.4f, 4.6f, 19.2f, 12.6f, 2f, true); Ln(12, 17.2f, 12, 20.4f); Ln(8.4f, 20.4f, 15.6f, 20.4f); Dot(18.4f, 7.9f, 1.1f); break;
                case "game":   // the game page ("Fortnite"): an arcade stick, so it never looks like the Controller test pad
                    Box(3.8, 14.4, 16.4, 6, 2.2, true); Ln(12, 14.4, 12, 9.2); Circ(12, 6.4, 2.8, true); Dot(16.6, 17.4, 1.1); break;
                case "launch":   // Launch with my settings: play
                    P("M8 5.8c0-.9 1-1.4 1.7-.9l9.4 6.2c.7.4.7 1.4 0 1.8l-9.4 6.2c-.7.5-1.7 0-1.7-.9z", true); Dot(4.2, 12, 1.1); break;   /*i18n-ok*/
                case "sticks":   // Stick calibration: a thumbstick off its centre
                    Circ(12, 12, 8.6, true); Circ(13.8, 10.2, 3.4, false); Dot(12, 12, 1.1); break;
                case "pccheck":   // PC check: a chip with a check
                    Box(5.4, 5.4, 13.2, 13.2, 2.4, true);
                    Ln(9.4, 2.6, 9.4, 5.4); Ln(14.6, 2.6, 14.6, 5.4); Ln(9.4, 18.6, 9.4, 21.4); Ln(14.6, 18.6, 14.6, 21.4);
                    Ln(2.6, 9.4, 5.4, 9.4); Ln(2.6, 14.6, 5.4, 14.6); Ln(18.6, 9.4, 21.4, 9.4); Ln(18.6, 14.6, 21.4, 14.6);
                    P("M9.2 12.2l2 2 3.8-4.2", false, 1.8f); break;   /*i18n-ok*/
                case "sensitivity":   // Sensitivity converter: a mouse and two opposite arrows
                    Box(3.4, 5, 8.6, 14, 4.3, true); Ln(7.7, 5.4, 7.7, 9);
                    Ln(15, 9.2, 20.6, 9.2); P("M18.4 7l2.2 2.2-2.2 2.2", false);   /*i18n-ok*/
                    Ln(15, 14.8, 20.6, 14.8); P("M17.2 12.6L15 14.8l2.2 2.2", false); break;   /*i18n-ok*/
                case "keypresets":   // Key presets: a key cap seen from above (bevelled corners)
                    Box(3.2, 3.6, 17.6, 16.8, 3.2, true); Box(6.6, 5.8, 10.8, 9.8, 2, false);
                    Ln(4.4, 19.2, 7.2, 15); Ln(19.6, 19.2, 16.8, 15); Dot(12, 10.7, 1.1); break;
                case "accounts":   // Epic accounts: two people
                    Circ(9.6, 8.4, 3.4, true); P("M3.4 19.6a6.2 6.2 0 0 1 12.4 0", false);   /*i18n-ok*/
                    P("M15.6 5.2a3.2 3.2 0 0 1 0 6.4", false); P("M18 13.8a6.2 6.2 0 0 1 2.6 5.8", false); break;   /*i18n-ok*/
                case "sharing":   // Sharing: three linked dots
                    Circ(17.4, 5.8, 2.6, true); Circ(6.6, 12, 2.6, true); Circ(17.4, 18.2, 2.6, true);
                    Ln(8.9, 10.7, 15.1, 7.1); Ln(8.9, 13.3, 15.1, 16.9); break;
                case "backup":   // Backup: an archive box
                    Box(3, 4.2, 18, 4.8, 1.6, true); P("M4.6 9v8.8a2 2 0 0 0 2 2h10.8a2 2 0 0 0 2-2V9", true); Ln(10, 13, 14, 13); break;   /*i18n-ok*/
                case "crosshair":
                    Circ(12, 12, 6, true);
                    Ln(12, 2.2f, 12, 7.4f); Ln(12, 16.6f, 12, 21.8f); Ln(2.2f, 12, 7.4f, 12); Ln(16.6f, 12, 21.8f, 12); Dot(12, 12, 1.3f); break;
                case "overlays":
                    Box(2.4, 5.6, 19.2, 12.8, 2.4, true);
                    Dot(6.6, 9.7, 1.05); Dot(10.2, 9.7, 1.05); Dot(13.8, 9.7, 1.05); Dot(17.4, 9.7, 1.05); Ln(8, 14.4, 16, 14.4); break;
                case "stats":
                    Box(3.6f, 12.6f, 4, 7.8f, 1.2f, true); Box(10, 8.4f, 4, 12, 1.2f, true); Box(16.4f, 4.2f, 4, 16.2f, 1.2f, true); Dot(18.4f, 7.4f, 1.1f); break;
                case "controller":
                    P("M6.5 6.5h11a4 4 0 0 1 3.9 3.2l1.1 5.4a3 3 0 0 1-5.3 2.3L16 15.5H8l-1.2 1.9a3 3 0 0 1-5.3-2.3l1.1-5.4A4 4 0 0 1 6.5 6.5z", true);   /*i18n-ok*/
                    Ln(7.6f, 9.2f, 7.6f, 12.4f); Ln(6f, 10.8f, 9.2f, 10.8f); Dot(16, 9.9f, 1.1f); Dot(18.2f, 11.9f, 1.1f); break;
                case "optimization":
                    P("M4.64 17.75A8.5 8.5 0 1 1 19.36 17.75", false, 1.6f, 0.38f);   /*i18n-ok*/
                    P("M4.64 17.75A8.5 8.5 0 0 1 18.3 7.8", false, 1.9f);   /*i18n-ok*/
                    Ln(12, 13.5f, 15.6f, 9.5f); Dot(12, 13.5f, 1.5f); break;
                case "modules":
                    Box(3.6f, 3.6f, 7.2f, 7.2f, 1.8f, true); Box(13.2f, 3.6f, 7.2f, 7.2f, 1.8f, true); Box(3.6f, 13.2f, 7.2f, 7.2f, 1.8f, true);
                    Ln(16.8f, 13.6f, 16.8f, 20); Ln(13.6f, 16.8f, 20, 16.8f); break;
                case "quickmenu":
                    Box(4, 3.4f, 16, 17.2f, 1.6f, true); Ln(7.4f, 8, 16.6f, 8); Ln(7.4f, 12, 16.6f, 12); Ln(7.4f, 16, 12.6f, 16); break;
                case "settings":
                    Ln(3.6f, 7.4f, 6.5f, 7.4f); Ln(11.5f, 7.4f, 20.4f, 7.4f); Ln(3.6f, 16.6f, 12.5f, 16.6f); Ln(17.5f, 16.6f, 20.4f, 16.6f);
                    Circ(9, 7.4f, 2.5f, true); Circ(15, 16.6f, 2.5f, true); break;
                case "decor":
                    Box(2.8f, 4.6f, 18.4f, 14.8f, 2.2f, true);
                    P("M3.4 17.2l5.2-5.2 4.2 4.2 2.6-2.6 5.4 5.4", false); Dot(15.8f, 9.4f, 1.6f); break;   /*i18n-ok*/
                case "extratools":
                    P("M14.8 4.6a4.6 4.6 0 0 0-3.9 6.1L4.4 17.2a1.9 1.9 0 0 0 2.7 2.7l6.5-6.5a4.6 4.6 0 0 0 6-4.1l-2.9 2.9-2.5-.6-.6-2.5z", true); Dot(6.1f, 18.1f, 1f); break;   /*i18n-ok*/
                case "mic":
                    Box(8.8f, 3f, 6.4f, 11f, 3.2f, true); P("M5.6 11.4a6.4 6.4 0 0 0 12.8 0", false); Ln(12, 17.8f, 12, 21f); Ln(8.6f, 21f, 15.4f, 21f); break;   /*i18n-ok*/
                case "netdiag":
                    P("M3.2 9.4a12 12 0 0 1 17.6 0", false); P("M6.4 12.8a7.4 7.4 0 0 1 11.2 0", false); P("M9.6 16a3 3 0 0 1 4.8 0", false); Dot(12, 19.2f, 1.4f); break;   /*i18n-ok*/
                case "nowplaying":
                    P("M10.4 17.4V6.2l9.2-2v11.2", false); Circ(7.8, 17.4, 2.6, true); Circ(17.2, 15.4, 2.6, true); break;   /*i18n-ok*/
                case "clips":   // an arrow going back round a play triangle: the last seconds again
                    P("M5.2 8.4A7.8 7.8 0 1 1 4.2 12", false); P("M4.4 4.4l.8 4 4-.6", false); P("M10.4 9.2l4.6 2.8-4.6 2.8z", true); break;   /*i18n-ok*/
                case "screenrec":
                    Circ(12, 12, 8.6f, true); Dot(12, 12, 4.2f); break;
                case "screenshot":   // a camera
                    P("M3.4 8.8a2 2 0 0 1 2-2h2.4l1.6-2.2h5.2l1.6 2.2h2.4a2 2 0 0 1 2 2v8.6a2 2 0 0 1-2 2H5.4a2 2 0 0 1-2-2z", true); Circ(12, 13, 3.6f, false); break;   /*i18n-ok*/
                case "appvolume":   // two mixer sliders
                    Ln(8, 3.6f, 8, 20.4f); Ln(16, 3.6f, 16, 20.4f); Box(5, 13, 6, 3.6f, 1, true); Box(13, 6.6f, 6, 3.6f, 1, true); break;
                case "recap":   // a stopwatch: the time played
                    Circ(12, 13.4f, 7.8f, true); Ln(12, 13.4f, 12, 8.8f); Ln(12, 13.4f, 15.2f, 15.2f); Ln(9.6f, 2.8f, 14.4f, 2.8f); Ln(12, 2.8f, 12, 5.6f); Ln(18, 7.4f, 19.6f, 5.8f); break;
                // notice icons (same grid and stroke; src\ui\QuickMenu.cs NoticeCard, Toast)
                case "check":
                    Circ(12, 12, 8.6f, true); P("M8.2 12.3l2.6 2.6 5-5.4", false, 1.8f); break;   /*i18n-ok*/
                case "warn":
                    P("M10.6 4.4a1.6 1.6 0 0 1 2.8 0l7.4 13.2a1.6 1.6 0 0 1-1.4 2.4H4.6a1.6 1.6 0 0 1-1.4-2.4z", true);   /*i18n-ok*/
                    Ln(12, 9.4f, 12, 13.6f, 1.8f); Dot(12, 16.6f, 1.1f); break;
                case "info":
                    Circ(12, 12, 8.6f, true); Ln(12, 11.2f, 12, 16.2f, 1.8f); Dot(12, 8.1f, 1.1f); break;
                default:
                    Circ(12, 12, 7.5f, true); Dot(12, 12, 1.4f); break;
            }
        } finally { g.Restore(st); G = null; }
    }

    public static GraphicsPath Heart(RectangleF r) {
        // heart in a 24 grid, scaled into r
        var p = SvgPath.Parse("M12 20.2C6.4 16.2 3.2 13.1 3.2 9.4A4.5 4.5 0 0 1 12 7.3a4.5 4.5 0 0 1 8.8 2.1c0 3.7-3.2 6.8-8.8 10.8z");   /*i18n-ok*/
        float s = Math.Min(r.Width, r.Height) / 24f;
        var m = new Matrix(); m.Translate(r.X + (r.Width - 24 * s) / 2f, r.Y + (r.Height - 24 * s) / 2f); m.Scale(s, s);
        p.Transform(m); return p;
    }
    // White heart. fill 0..1 = how much of the inside is filled (grows from the middle), scale = size factor around the
    // centre of r, line 0..1 = outline opacity, c = colour.
    public static void DrawHeart(Graphics g, RectangleF r, float fill, float scale, float line, Color c) {
        var st = g.Save();
        g.SmoothingMode = SmoothingMode.AntiAlias; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
        float w = r.Width * scale, h = r.Height * scale;
        var rr = new RectangleF(r.X + (r.Width - w) / 2f, r.Y + (r.Height - h) / 2f, w, h);
        using (var hp = Heart(rr)) {
            if (line > 0.01f) {
                using (var b = new SolidBrush(Color.FromArgb(MAnim.A(0.10f * line), c))) g.FillPath(b, hp);
            }
            if (fill >= 0.995f) { using (var b = new SolidBrush(c)) g.FillPath(b, hp); }
            else if (fill > 0.005f) {
                // the fill grows as a disc from the middle of the heart, clipped to its shape
                float cx = rr.X + rr.Width / 2f, cy = rr.Y + rr.Height * 0.52f, rad = rr.Width * 0.62f * fill;
                g.SetClip(hp, CombineMode.Intersect);
                using (var b = new SolidBrush(c)) g.FillEllipse(b, cx - rad, cy - rad, rad * 2, rad * 2);
                g.ResetClip();
            }
            float lo = Math.Max(line, fill);
            if (lo > 0.01f) using (var pen = new Pen(Color.FromArgb(MAnim.A(lo), c), 1.6f)) { pen.LineJoin = LineJoin.Round; g.DrawPath(pen, hp); }
        }
        g.Restore(st);
    }
    // Small burst around a heart that was just filled: a ring and six dots flying out. t 0..1.
    public static void DrawBurst(Graphics g, PointF c, float r0, float t, Color col) {
        if (t <= 0f || t >= 1f) return;
        float e = MAnim.Out(t), fade = 1f - t;
        var st = g.Save(); g.SmoothingMode = SmoothingMode.AntiAlias; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
        float rr = r0 * (0.95f + 0.55f * e);
        using (var pen = new Pen(Color.FromArgb(MAnim.A(0.38f * fade * fade), col), 0.5f + 1.1f * fade)) g.DrawEllipse(pen, c.X - rr, c.Y - rr, rr * 2, rr * 2);
        using (var b = new SolidBrush(Color.FromArgb(MAnim.A(0.9f * fade), col))) {
            for (int i = 0; i < 6; i++) {
                double a = (i * 60 + 30) * Math.PI / 180;
                float d = r0 * (1.05f + 0.5f * e), ds = 1.5f * fade + 0.2f;
                g.FillEllipse(b, c.X + (float)Math.Cos(a) * d - ds, c.Y + (float)Math.Sin(a) * d - ds, ds * 2, ds * 2);
            }
        }
        g.Restore(st);
    }
}

// Timing for the module views: one clock, easings (animations are time based, so they look the same at any frame rate).
public static class MAnim {
    static readonly System.Diagnostics.Stopwatch clock = System.Diagnostics.Stopwatch.StartNew();
    public static float Now { get { return (float)clock.Elapsed.TotalMilliseconds; } }
    public static float Clamp(float v) { return v < 0f ? 0f : (v > 1f ? 1f : v); }
    public static float Out(float t) { t = Clamp(t); float u = 1f - t; return 1f - u * u * u; }
    public static float In(float t) { t = Clamp(t); return t * t * t; }
    public static float InOut(float t) { t = Clamp(t); return t < 0.5f ? 4f * t * t * t : 1f - (float)Math.Pow(-2f * t + 2f, 3) / 2f; }
    public static int A(float a) { return Math.Max(0, Math.Min(255, (int)(255 * a))); }
}

// Sidebar item: icon + label (no heart: hearts live on the Library page), soft slide when the order changes, a short
// fade-in when it appears, cross-faded selection. Badge (any text) = a small dot on the icon, never a text pill.
// Temp = a page that is open but not in the menu: the item shows at 60 % while the page is open.
public class NavItem : Control {
    public string Icon = "";
    public string Badge = null;
    public bool Temp;
    public static NavItem KbFocused;   // focus came from the keyboard (SideRail keeps the sidebar open)
    bool selected, over, down; float hv, pr, sel;
    float y0, ty, slideT0 = -1f, appearT0 = -1f;
    const float SlideMs = 260f, AppearMs = 240f;
    FrameTimer tm = new FrameTimer();
    public NavItem() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        SetStyle(ControlStyles.StandardDoubleClick, false);
        Cursor = Cursors.Hand; Font = Th.F(10f, FontStyle.Regular); Size = new Size(176, 40);
        tm.Interval = Th.FrameMs; tm.Tick += delegate { Tick(); };
    }
    bool CanAnim { get { return IsHandleCreated && Visible && !Th.LowFx && Parent != null && Parent.Visible && !Th.Idle(this); } }
    public bool Selected {
        get { return selected; }
        set {
            if (selected == value) return; selected = value;
            if (value) NavPill.MoveTo(this, CanAnim); else NavPill.Release(this);
            if (CanAnim) tm.Start(); else sel = value ? 1f : 0f; Invalidate();
        }
    }
    public int TargetTop { get { return (int)ty; } }
    public bool Sliding { get { return slideT0 >= 0f; } }
    // moves to y: a soft slide when shown, a jump otherwise
    public void SlideTo(int top) {
        ty = top;
        if (!CanAnim) { slideT0 = -1f; Top = top; return; }
        if (Top == top && slideT0 < 0f) return;
        y0 = Top; slideT0 = MAnim.Now; tm.Start();
    }
    // just added to the list: fades and slides in from the left
    public void Appear() { if (!CanAnim) { appearT0 = -1f; return; } appearT0 = MAnim.Now; tm.Start(); Invalidate(); }
    public void FinishSlide() { slideT0 = -1f; appearT0 = -1f; Top = (int)ty; sel = selected ? 1f : 0f; Invalidate(); }
    void Tick() {
        bool a = false;
        a |= Th.Approach(ref hv, over ? 1f : 0f, 0.22f);
        a |= Th.Approach(ref pr, down ? 1f : 0f, 0.45f);
        a |= Th.Approach(ref sel, selected ? 1f : 0f, 0.3f);
        if (slideT0 >= 0f) {
            float p = (MAnim.Now - slideT0) / SlideMs;
            if (p >= 1f) { slideT0 = -1f; Top = (int)ty; }
            else { Top = (int)Math.Round(y0 + (ty - y0) * MAnim.Out(p)); a = true; }
        }
        if (appearT0 >= 0f) { if (MAnim.Now - appearT0 >= AppearMs) appearT0 = -1f; else a = true; }
        Invalidate(); if (!a) tm.Stop();
    }
    protected override void OnVisibleChanged(EventArgs e) { if (!Visible) { slideT0 = -1f; appearT0 = -1f; tm.Stop(); } base.OnVisibleChanged(e); }
    protected override void OnGotFocus(EventArgs e) { if (Control.MouseButtons == MouseButtons.None) KbFocused = this; base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { if (KbFocused == this) KbFocused = null; base.OnLostFocus(e); }
    protected override void OnMouseEnter(EventArgs e) { over = true; tm.Start(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { over = false; down = false; tm.Start(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) { if (e.Button == MouseButtons.Left) { down = true; tm.Start(); } base.OnMouseDown(e); }
    protected override void OnMouseUp(MouseEventArgs e) { down = false; tm.Start(); base.OnMouseUp(e); }
    protected override bool IsInputKey(Keys k) { return k == Keys.Enter || k == Keys.Space || base.IsInputKey(k); }
    protected override void OnKeyUp(KeyEventArgs e) { if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space) OnClick(EventArgs.Empty); base.OnKeyUp(e); }
    protected override void OnTextChanged(EventArgs e) { Invalidate(); base.OnTextChanged(e); }
    protected override void Dispose(bool disposing) { if (disposing) tm.Dispose(); base.Dispose(disposing); }
    // Preview / -Shots: pretend the cursor hovers.
    public void PoseHover() { over = true; hv = 1f; Invalidate(); }
    public void ClearHover() { over = false; hv = 0f; Invalidate(); }
    // Live: the module of this entry is on right now (a lime square with a bolt, at the icon's corner or on the right).
    bool live; public bool Live { get { return live; } set { if (live == value) return; live = value; Invalidate(); } }
    Font semiF, bigF;
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g);
        Color bg = Th.BgOf(this); Th.Back(g, this);
        float ap = appearT0 >= 0f ? MAnim.Out((MAnim.Now - appearT0) / AppearMs) : 1f;
        float dx = -10f * (1f - ap);
        bool open = Width >= 120;
        // the look (docs\looks\v2.html): the selected entry is filled lime with a slanted right edge and dark content; a
        // hovered entry gets its icon and label echoed in lime 3 px down-right behind them (no box, no outline)
        if (sel > 0.01f) {
            float w = Width - 1f, s = 8f;
            using (var path = new GraphicsPath()) {
                path.AddPolygon(new PointF[] { new PointF(0, 0), new PointF(w, 0), new PointF(w - s, Height), new PointF(0, Height) });
                using (var b = Th.AccentBrush(new RectangleF(0, 0, w, Height), 0f, 0f, MAnim.A(sel))) g.FillPath(b, path);
            }
        }
        float vis = ap * (Temp ? 0.6f : 1f);
        Color tc = sel > 0.5f ? Th.Ink : Th.Mix(bg, Th.Mix(Th.SideMuted, Th.SideText, Math.Max(hv, 0f)), vis);
        if (semiF == null || Math.Abs(semiF.SizeInPoints - Font.SizeInPoints - 0.5f) > 0.01f) semiF = Th.H(Font.SizeInPoints + 0.5f);   // heavy menu text
        float iconX = open ? 22f : (Width - 20f) / 2f;
        float isz = 22f + 2f * sel;   // the selected entry is a little bigger (icon and label)
        // hover (docs/looks/rail.html): the entry lifts 2 px as an outlined slanted plate and leaves a lime echo of the plate
        // behind it. Only the shape is echoed: icon and label are drawn once, so they always stay readable.
        float h = sel < 0.5f ? hv : 0f, lift = 2f * h;
        if (h > 0.01f) {
            float w = Width - 6f, s = 8f, ph = Height - 5f;
            var back = new PointF[] { new PointF(1 + 4 * h, 1 + 4 * h), new PointF(w + 4 * h, 1 + 4 * h), new PointF(w - s + 4 * h, 1 + ph + 4 * h), new PointF(1 + 4 * h, 1 + ph + 4 * h) };
            var front = new PointF[] { new PointF(3 - lift, 3 - lift), new PointF(w + 2 - lift, 3 - lift), new PointF(w + 2 - s - lift, 3 + ph - lift), new PointF(3 - lift, 3 + ph - lift) };
            using (var b = Th.AccentBrush(new RectangleF(0, 0, Width, Height), 0f, 0f, MAnim.A(h))) g.FillPolygon(b, back);
            using (var b = Th.BackBrush(this, bg)) g.FillPolygon(b, front);
            using (var pen = new Pen(Color.FromArgb(MAnim.A(h), Th.SideText), 1.5f)) g.DrawPolygon(pen, front);
        }
        var ir = new RectangleF(iconX + dx - (isz - 20f) / 2f - lift, Height / 2f - isz / 2f - lift, isz, isz);
        float tx = 58f + dx - lift, right = Width - (live ? 40 : 10);
        var sf = new StringFormat { LineAlignment = StringAlignment.Center, Trimming = StringTrimming.EllipsisCharacter, FormatFlags = StringFormatFlags.NoWrap };
        if (Icon.Length > 0) ModuleIcons.Draw(g, Icon, ir, tc, 1f);
        if (!string.IsNullOrEmpty(Badge)) {
            float d = 7f, bx = ir.Right - d + 2.5f, by = ir.Y - 1.5f;
            using (var b3 = new SolidBrush(sel > 0.5f ? Th.Ink : Th.Mix(bg, Th.SideText, ap))) g.FillEllipse(b3, bx, by, d, d);
        }
        if (live) {
            float bs = open ? 16f : 12f;
            var lb = open ? new RectangleF(Width - 30f, Height / 2f - bs / 2f, bs, bs) : new RectangleF(ir.Right - 3f, ir.Y - 6f, bs, bs);
            Color lf = sel > 0.5f ? Th.Ink : Th.Accent, li = sel > 0.5f ? Th.Accent : Th.Ink;
            using (var b = new SolidBrush(lf)) g.FillRectangle(b, lb);
            float k = bs / 16f, cx = lb.X, cy = lb.Y;
            using (var b = new SolidBrush(li)) g.FillPolygon(b, new PointF[] { new PointF(cx + 9.5f * k, cy + 2.5f * k), new PointF(cx + 4.5f * k, cy + 9f * k), new PointF(cx + 7.5f * k, cy + 9f * k), new PointF(cx + 6.5f * k, cy + 13.5f * k), new PointF(cx + 11.5f * k, cy + 7f * k), new PointF(cx + 8.5f * k, cy + 7f * k) });
        }
        if (!open) return;
        if (bigF == null || Math.Abs(bigF.SizeInPoints - Font.SizeInPoints - 1.5f) > 0.01f) bigF = Th.H(Font.SizeInPoints + 1.5f);   // selected: a little bigger, Bahnschrift
        using (var tb = new SolidBrush(tc)) Th.DrawText(g, Text, sel > 0.5f ? bigF : semiF, tb, new RectangleF(tx, -lift, right - tx, Height), sf);
    }
}
// The sidebar's one selection pill: glides from the old item to the new one (140 ms, ease-out) and follows the item while
// it slides. NavItem draws whatever part of it crosses its bounds.
public static class NavPill {
    static NavItem sel; static float fromY, t0 = -1f; static FrameTimer tm;
    public const float Ms = 140f;
    static float CurY() {
        if (sel == null) return float.NaN;
        if (t0 < 0f || float.IsNaN(fromY)) return sel.Top;
        float p = MAnim.Clamp((MAnim.Now - t0) / Ms);
        return fromY + (sel.Top - fromY) * MAnim.Out(p);
    }
    public static float YFor(NavItem item) {
        if (sel == null || item == null || sel.Parent != item.Parent || !sel.Visible) return float.NaN;
        return CurY();
    }
    public static void MoveTo(NavItem item, bool animate) {
        float was = CurY();
        NavItem old = sel; sel = item;
        if (!animate || old == null || old.Parent != item.Parent || float.IsNaN(was) || Th.LowFx) { t0 = -1f; Repaint(item); return; }
        fromY = was; t0 = MAnim.Now;
        if (tm == null) { tm = new FrameTimer(); tm.Interval = Th.FrameMs; tm.Tick += delegate { if (t0 >= 0f && MAnim.Now - t0 > Ms) { t0 = -1f; tm.Stop(); } if (sel != null) Repaint(sel); }; }
        tm.Start();
    }
    public static void Release(NavItem item) { if (sel == item) { sel = null; t0 = -1f; if (item != null) Repaint(item); } }
    static void Repaint(NavItem item) {
        if (item == null || item.Parent == null) return;
        foreach (Control c in item.Parent.Controls) if (c is NavItem && c.Visible) c.Invalidate();
    }
}

/// The "on Home" / "in menu" link of a Library card and of a module page header: plain clickable text. On = the accent
// word ('On Home'), off = a quiet '+ Home'. Click is raised as usual; the page decides and sets On.
public class HeartButton : Control {
    bool on, over;
    public string OnText = L.T("In menu"), OffText = L.T("+ Menu");
    public HeartButton() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        SetStyle(ControlStyles.StandardDoubleClick, false);
        Cursor = Cursors.Hand; Size = new Size(66, 24); Font = Th.Semi(9f);
    }
    public bool On { get { return on; } set { if (on == value) return; on = value; AccessibleName = on ? OnText : OffText; Invalidate(); } }
    // both words fit, so the link does not move when it is clicked
    public int PreferredWidth { get { return (int)Math.Ceiling(Math.Max(Th.TextW(OnText, Font), Th.TextW(OffText, Font))) + 6; } }
    public void Words(string onText, string offText) { OnText = onText ?? ""; OffText = offText ?? ""; AccessibleName = on ? OnText : OffText; Invalidate(); }
    protected override void OnMouseEnter(EventArgs e) { over = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { over = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
    protected override bool IsInputKey(Keys k) { return k == Keys.Enter || k == Keys.Space || base.IsInputKey(k); }
    protected override void OnKeyUp(KeyEventArgs e) { if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space) OnClick(EventArgs.Empty); base.OnKeyUp(e); }
    protected override void OnEnabledChanged(EventArgs e) { Cursor = Enabled ? Cursors.Hand : Cursors.Default; Invalidate(); base.OnEnabledChanged(e); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Color bg = Th.BgOf(this); Th.Back(g, this);
        string s = on ? OnText : OffText;
        bool hot = Enabled && (over || (Focused && ShowFocusCues));
        Color c = on ? Th.AccLine : (hot ? Th.Text : Th.Muted);
        using (var sf = new StringFormat(StringFormat.GenericTypographic) { Alignment = StringAlignment.Far, LineAlignment = StringAlignment.Center }) {
            sf.FormatFlags |= StringFormatFlags.NoWrap;
            Th.DrawText(g, s, Font, c, new RectangleF(0, 0, Width - 2, Height), sf);
        }
        if (hot) using (var b = new SolidBrush(c)) { float w = Math.Min(Width - 2, Th.TextW(s, Font)); g.FillRectangle(b, Width - 2 - w, Height - 4, w, 1); }
    }
}

// The module master switch (page header, Library card): the SAME switch as every settings row (TToggle: small green
// track, white knob), with the word 'On' / 'Off' after it. A click flips it like any switch; the owner then sets On to
// what really runs.
public class ActiveSwitch : TToggle {
    public string OnText = L.T("On"), OffText = L.T("Off"), Neutral = "";
    public ActiveSwitch() {
        Size = new Size(96, 32);
        CheckedChanged += delegate { Invalidate(); };
    }
    public bool On { get { return Checked; } set { Checked = value; } }
    // -Shots / tests: knob at rest at once.
    public void Snap() { Pose(Checked ? 1f : 0f, 0f, 0f, 0f); }
    protected override void OnClick(EventArgs e) { if (!string.IsNullOrEmpty(Neutral) || !Enabled) return; base.OnClick(e); }
    protected override bool IsInputKey(Keys k) { return k == Keys.Enter || k == Keys.Space || base.IsInputKey(k); }
    protected override void OnKeyUp(KeyEventArgs e) { if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space) OnClick(EventArgs.Empty); base.OnKeyUp(e); }
    protected override void OnPaint(PaintEventArgs e) {
        base.OnPaint(e);   // the track and knob (TToggle, its Text stays empty so it never widens itself)
        using (var b = new SolidBrush(Enabled ? Th.Text : Th.Muted))
            Th.DrawText(e.Graphics, Checked ? OnText : OffText, Font, b, new RectangleF(54, 0, Width - 54, Height), new StringFormat { LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap });
    }
}

// One colour row for the module pages: the same swatches in the same order as the crosshair's (green, cyan, yellow,
// red, pink, purple, white, black), then the picker, then a labelled 'Effect' chip. "auto" first when allowed.
// Value is "#RRGGBB", "auto" or an effect spec (ColorFx).
public class FcSwatches : Control {
    public static readonly string[] Palette = { "#00FF78", "#00D9FF", "#FFD60A", "#FF3B5C", "#FF6EDC", "#A66BFF", "#FFFFFF", "#000000" };
    public bool AllowAuto;
    string val = "#FFFFFF"; int hover = -1;
    public event EventHandler ValueChanged;
    const int EffectW = 54;
    public FcSwatches() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        Cursor = Cursors.Hand; Size = new Size(340, 32); Font = Th.F(8.5f, FontStyle.Regular);
    }
    public string Value { get { return val; } set { val = ModeSwatches.Norm(value); Invalidate(); } }
    int Lead { get { return AllowAuto ? 1 : 0; } }
    int Cells { get { return Lead + Palette.Length + 1; } }          // auto, swatches, picker
    float Step { get { return Math.Min(30f, (Width - EffectW - 4f) / Cells); } }
    // x of the middle of a cell (0 = first); Cells = the Effect chip. Used by the click harness.
    public int CellX(int i) { return i >= Cells ? (int)(Cells * Step + 2 + EffectW / 2f) : (int)(i * Step + Step / 2f); }
    int Hit(int x) { if (x < 0) return -1; int i = (int)(x / Step); if (i < Cells) return i; return x <= Cells * Step + 2 + EffectW ? Cells : -1; }
    bool IsFxVal { get { return ColorFx.IsFx(val); } }
    int Current() {
        if (val == "auto") return 0;
        if (IsFxVal) return Cells;
        int i = Array.IndexOf(Palette, val);
        return i >= 0 ? Lead + i : Cells - 1;
    }
    void Set(string v) { val = ModeSwatches.Norm(v); Invalidate(); if (ValueChanged != null) ValueChanged(this, EventArgs.Empty); }
    public void OpenEffects() {
        if (!IsFxVal) Set(ColorFx.PresetSpec(1));
        ColorFxPopup.Open(this, val, delegate(string spec) { Set(spec); });
    }
    protected override void OnMouseMove(MouseEventArgs e) { int h = Hit(e.X); if (h != hover) { hover = h; Invalidate(); } base.OnMouseMove(e); }
    protected override void OnMouseLeave(EventArgs e) { hover = -1; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseUp(MouseEventArgs e) {
        base.OnMouseUp(e);
        if (e.Button != MouseButtons.Left || !Enabled) return;
        int i = Hit(e.X);
        if (i < 0) return;
        if (i == Cells) { OpenEffects(); return; }
        if (AllowAuto && i == 0) { Set("auto"); return; }
        if (i - Lead < Palette.Length) { Set(Palette[i - Lead]); return; }
        Color now = val.StartsWith("#") ? ColorSlot.Parse(val, Color.White).Fixed : Color.White;
        ColorPicker.Open(this, now, c => Set(string.Format("#{0:X2}{1:X2}{2:X2}", c.R, c.G, c.B)), () => { });
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Color bg = Th.BgOf(this); Th.Back(g, this);
        float s = Step, d = Math.Min(22f, s - 6f); int cur = Current();
        for (int i = 0; i < Cells; i++) {
            var r = new RectangleF(i * s + (s - d) / 2f, (Height - d) / 2f, d, d);
            if (AllowAuto && i == 0) {
                using (var b = new SolidBrush(Th.Ok)) g.FillPie(b, r.X, r.Y, r.Width, r.Height, 90, 180);
                using (var b = new SolidBrush(Th.Bad)) g.FillPie(b, r.X, r.Y, r.Width, r.Height, 270, 180);
            } else if (i - Lead < Palette.Length) {
                Color c = ColorSlot.Parse(Palette[i - Lead], Color.White).Fixed;
                using (var b = new SolidBrush(c)) g.FillEllipse(b, r);
                using (var pen = new Pen(Color.FromArgb(c.GetBrightness() < 0.2f ? 90 : 40, 255, 255, 255))) g.DrawEllipse(pen, r);
            } else {
                for (int k = 0; k < 12; k++) using (var b = new SolidBrush(ColorPicker.FromHsv(k * 30, 0.85f, 1f))) g.FillPie(b, r.X, r.Y, r.Width, r.Height, k * 30 - 90, 31);
                var inner = RectangleF.Inflate(r, -4, -4);
                using (var b = new SolidBrush(cur == i ? ColorSlot.Parse(val, Color.White).Fixed : Th.Card2)) g.FillEllipse(b, inner);
                if (cur != i) Glyph.Draw(g, "plus", new RectangleF(inner.X + inner.Width / 2f - 6, inner.Y + inner.Height / 2f - 6, 12, 12), Th.Text);
            }
            if (i == cur) using (var pen = new Pen(Th.Text, 1.8f)) g.DrawEllipse(pen, r.X - 3f, r.Y - 3f, r.Width + 6, r.Height + 6);
            else if (i == hover) using (var pen = new Pen(Th.Muted, 1.2f)) g.DrawEllipse(pen, r.X - 3, r.Y - 3, r.Width + 6, r.Height + 6);
        }
        var chip = new RectangleF(Cells * s + 2.5f, Height / 2f - 12, EffectW - 1, 24);
        bool on = cur == Cells;
        using (var p = Th.Cut(chip, 8)) {
            using (var b = new SolidBrush(Th.Card2)) g.FillPath(b, p);
            using (var pen = new Pen(on ? Th.Text : (hover == Cells ? Th.Muted : Th.Line), on ? 1.6f : 1f)) g.DrawPath(pen, p);
        }
        using (var b = new SolidBrush(Th.Text)) Th.DrawText(g, L.T("Effect"), Font, b, chip, new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap });
    }
}

// A row of small module chips (icon + name): first-run screen, Settings.
public class ModuleStrip : Control {
    string[] icons = new string[0], names = new string[0];
    public ModuleStrip() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        Font = Th.F(9f, FontStyle.Regular); Size = new Size(600, 30);
    }
    public int Count { get { return names.Length; } }
    public void SetItems(string[] ic, string[] nm) { icons = ic ?? new string[0]; names = nm ?? new string[0]; Invalidate(); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g);
        Th.Back(g, this);
        float x = 0, h = Math.Min(Height - 2, 28);
        for (int i = 0; i < names.Length; i++) {
            float w = 34 + g.MeasureString(names[i], Font).Width;
            if (x + w > Width) break;
            var r = new RectangleF(x + 0.5f, (Height - h) / 2f, w, h);
            using (var p = Th.Slant(r)) using (var b = new SolidBrush(Th.Card2)) using (var pen = new Pen(Th.Line)) { g.FillPath(b, p); g.DrawPath(pen, p); }
            ModuleIcons.Draw(g, i < icons.Length ? icons[i] : "", new RectangleF(r.X + 9, r.Y + h / 2f - 8, 16, 16), Th.Text, 1f);
            using (var b = new SolidBrush(Th.Text)) Th.DrawText(g, names[i], Font, b, new RectangleF(r.X + 28, r.Y, w - 28, h), new StringFormat { LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap });
            x += w + 8;
        }
    }
}

/// Library card: a flat panel with a left edge in the accent when it is on Home / in the menu (cross-faded), the line icon,
// the name, the link (HeartBtn) at the top right, two lines of description and, for a module, its On / Off switch
// (ActiveBtn). The whole card opens it (click, or Enter with the keyboard). Hover lifts the card a little and brightens it.
// Not available (Dim: another game, 'Soon') = greyed, nothing to click: the bottom line says why.
// HeartBtn and ActiveBtn are child controls the page creates; the card places them.
public class ModuleCard : Panel, IThemed, IFillHost {
    public string Icon = "", Title = "", Games = "", Desc = "", Badge = null, Reason = "";
    public bool Dim;      // not available (needs another game, soon)
    public bool CanOpen;  // has a page
    public HeartButton HeartBtn; public Control ActiveBtn;   // ActiveBtn: master switch (ActiveSwitch), modules that have one
    bool fav, over, down; float t, h, pr;
    const float Lift = 3f;
    FrameTimer tm = new FrameTimer();
    Font fT = Th.H(11.5f), fD = Th.F(9f, FontStyle.Regular), fR = Th.F(8.5f, FontStyle.Regular);
    public event EventHandler Open;   // a click on the card (not on its link or switch)
    public ModuleCard() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.Selectable, true);
        BackColor = Th.Card; TabStop = true;
        tm.Interval = Th.FrameMs; tm.Tick += delegate { Tick(); };
    }
    bool CanAnim { get { return IsHandleCreated && Visible && !Th.LowFx && !Th.Idle(this); } }
    bool Live { get { return CanOpen && !Dim; } }
    public bool Fav {
        get { return fav; }
        set { if (fav == value) return; fav = value; if (CanAnim) tm.Start(); else { t = fav ? 1f : 0f; ApplyBack(); } Invalidate(true); }
    }
    public float Hover { get { return h; } }
    int LiftPx { get { return (int)Math.Round(Lift * h); } }
    Color FillNow() { return Th.Mix(Th.Mix(Th.Card, Th.Card2, 0.65f), Th.Mix(Th.Card2, Th.Text, 0.05f), h); }   // theme colours (light and dark)
    void ApplyBack() { Color c = FillNow(); if (BackColor != c) BackColor = c; }
    public void ThemeChanged() { ApplyBack(); Invalidate(true); }
    public Brush Fill(RectangleF whole) { return Areas.Panel == null ? null : Th.PanelBrush(whole, BackColor); }
    void Tick() {
        bool a = Th.Approach(ref t, fav ? 1f : 0f, 0.14f);
        a |= Th.Approach(ref h, over && Live ? 1f : 0f, 0.2f);
        a |= Th.Approach(ref pr, down && Live ? 1f : 0f, 0.4f);
        ApplyBack(); PlaceFooter(); Invalidate(true); if (!a) tm.Stop();
    }
    // the transitions end at once (-Shots, tests)
    public void Snap() { t = fav ? 1f : 0f; h = over && Live ? 1f : 0f; pr = 0f; ApplyBack(); PlaceFooter(); Invalidate(true); }
    public void PoseHover(bool on) { over = on; h = on && Live ? 1f : 0f; ApplyBack(); PlaceFooter(); Invalidate(true); }
    public void PlaceFooter() {
        int lp = LiftPx;
        if (HeartBtn != null) { int w = HeartBtn.PreferredWidth; HeartBtn.SetBounds(Width - 10 - w, 15 - lp, w, 22); }
        if (ActiveBtn != null) ActiveBtn.SetBounds(14, Height - 38 - lp, Math.Min(110, Width - 28), 30);
    }
    protected override void OnResize(EventArgs e) { base.OnResize(e); PlaceFooter(); }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); Snap(); }
    protected override void OnControlAdded(ControlEventArgs e) {
        base.OnControlAdded(e);
        e.Control.MouseEnter += delegate { UpdOver(); };
        e.Control.MouseLeave += delegate { UpdOver(); };
    }
    // the cursor is over the card or one of its controls (moving onto them keeps the hover)
    void UpdOver() {
        bool o = false;
        try { o = ClientRectangle.Contains(PointToClient(Cursor.Position)); } catch { }
        if (o != over) { over = o; if (!o) down = false; if (CanAnim) tm.Start(); else Snap(); }
    }
    protected override void OnMouseEnter(EventArgs e) { UpdOver(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { UpdOver(); base.OnMouseLeave(e); }
    protected override void OnMouseMove(MouseEventArgs e) { Cursor = Live ? Cursors.Hand : Cursors.Default; if (!over) UpdOver(); base.OnMouseMove(e); }
    protected override void OnMouseDown(MouseEventArgs e) { if (e.Button == MouseButtons.Left) { down = true; if (CanAnim) tm.Start(); } base.OnMouseDown(e); }
    protected override void OnMouseUp(MouseEventArgs e) { down = false; if (CanAnim) tm.Start(); base.OnMouseUp(e); }
    protected override void OnMouseClick(MouseEventArgs e) { if (e.Button == MouseButtons.Left) PerformOpen(); base.OnMouseClick(e); }
    public void PerformOpen() { if (Live && Open != null) Open(this, EventArgs.Empty); }
    protected override bool IsInputKey(Keys k) { return k == Keys.Enter || k == Keys.Space || base.IsInputKey(k); }
    protected override void OnKeyUp(KeyEventArgs e) { if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space) PerformOpen(); base.OnKeyUp(e); }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
    protected override void OnVisibleChanged(EventArgs e) { if (!Visible) { over = false; down = false; tm.Stop(); h = 0f; pr = 0f; t = fav ? 1f : 0f; ApplyBack(); PlaceFooter(); } base.OnVisibleChanged(e); }
    protected override void Dispose(bool disposing) { if (disposing) tm.Dispose(); base.Dispose(disposing); }
    static string Fit(Graphics g, string s, Font f, float w) {
        if (string.IsNullOrEmpty(s) || g.MeasureString(s, f).Width <= w) return s;
        for (int n = s.Length - 1; n > 1; n--) { string c = s.Substring(0, n).TrimEnd() + "…"; if (g.MeasureString(c, f).Width <= w) return c; }
        return s.Substring(0, 1);
    }
    // at most two lines, broken at spaces; what still does not fit ends with an ellipsis on the second line
    static string[] Wrap2(Graphics g, string s, Font f, float w) {
        if (string.IsNullOrEmpty(s) || g.MeasureString(s, f).Width <= w) return new string[] { s ?? "" };
        string[] words = s.Split(' '); string first = words[0]; int k = 1;
        while (k < words.Length && g.MeasureString(first + " " + words[k], f).Width <= w) { first += " " + words[k]; k++; }
        if (k >= words.Length) return new string[] { first };
        return new string[] { Fit(g, first, f, w), Fit(g, string.Join(" ", words, k, words.Length - k), f, w) };
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); g.PixelOffsetMode = PixelOffsetMode.HighQuality;
        Color bg = Th.BgOf(this);
        Th.Back(g, this);
        float lift = Lift * h, sq = pr * 1f;
        Color fill = Th.Mix(FillNow(), Color.Black, pr * 0.12f);
        var body = new RectangleF(0f, Lift - lift + sq, Width, Height - Lift);
        using (var b = Dim ? new SolidBrush(Th.Mix(fill, bg, 0.5f)) : Th.PanelBrush(new RectangleF(0, 0, Width, Height), fill)) g.FillRectangle(b, body);
        // the left edge: the accent when it is on Home / in the menu
        var edge = new RectangleF(body.X, body.Y, 3f, body.Height);
        using (var b = new SolidBrush(Dim ? Th.Mix(Th.Line, bg, 0.3f) : Th.OffTrackC)) g.FillRectangle(b, edge);
        if (t > 0.01f && !Dim) using (var b = Th.Light ? new SolidBrush(Color.FromArgb(MAnim.A(t), Th.AccLine)) : Th.AccentBrush(edge, 0f, 0f, MAnim.A(t))) g.FillRectangle(b, edge);
        if (Focused && ShowFocusCues) using (var pen = new Pen(Th.AccLine, 1f)) g.DrawRectangle(pen, body.X + 0.5f, body.Y + 0.5f, body.Width - 1, body.Height - 1);
        float y0 = body.Y;
        UiIcons.Draw(g, Icon, new RectangleF(15f, y0 + 13f, 20f, 20f), Dim ? Th.Mix(Th.Muted, bg, 0.45f) : Th.Mix(Th.Mix(Th.Muted, Th.Text, 0.6f), Th.Text, h), 1f);
        float tx = 43f, right = HeartBtn != null && HeartBtn.Visible ? HeartBtn.Left - 4f : Width - 10f;
        Color tc = Dim ? Th.Mix(Th.Muted, bg, 0.15f) : Th.Text;
        // a long name wraps on two lines at a word (never cut mid-word)
        string[] lines = Wrap2(g, Title, fT, right - tx);
        float lh = fT.GetHeight(g);
        using (var b = new SolidBrush(tc)) for (int i = 0; i < lines.Length; i++) g.DrawString(lines[i], fT, b, tx - 2, y0 + 14f + i * lh);
        // 'New' = a small accent dot on the icon's corner
        if (!string.IsNullOrEmpty(Badge) && !Dim) using (var b = new SolidBrush(Th.AccLine)) g.FillEllipse(b, 33f, y0 + 10f, 6f, 6f);
        float dy = y0 + (lines.Length > 1 ? 18f + 2f * lh : 44f);
        var sf = new StringFormat { Trimming = StringTrimming.EllipsisWord };
        Color dc = Dim ? Th.Mix(Th.Muted, bg, 0.3f) : Th.Mix(Th.Muted, Th.Text, 0.25f * h);
        using (var b = new SolidBrush(dc)) Th.DrawText(g, Desc, fD, b, new RectangleF(14, dy, Width - 26, 34), sf);
        bool hasSwitch = ActiveBtn != null && ActiveBtn.Visible;
        // the bottom line: why it is not available, or the one game it works with
        string foot = Reason.Length > 0 ? Reason : (!string.IsNullOrEmpty(Games) && Games != L.T("Every game") ? Games : "");
        if (foot.Length > 0) {
            var mid = new StringFormat { LineAlignment = StringAlignment.Center, Trimming = StringTrimming.EllipsisCharacter, FormatFlags = StringFormatFlags.NoWrap };
            float fx = 14f;
            if (hasSwitch) { fx = 128f; mid.Alignment = StringAlignment.Far; }
            using (var b = new SolidBrush(Th.Muted)) Th.DrawText(g, foot, fR, b, new RectangleF(fx, y0 + body.Height - 36f, Width - 10 - fx, 26f), mid);
        }
    }
}

// Page change from / to the Modules page: the old page is drawn on a click-through layered window over the content
// area and fades out over the new one (the GPU does the blending). Never used off-screen (-Shots, tests).
public class PageFade : Form {
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); TestShade.Cloak(Handle); }
    Bitmap img; float t0; FrameTimer tm = new FrameTimer();
    public const float Ms = 150f;
    PageFade(Bitmap b) {
        img = b;
        FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual;
        BackColor = Th.Bg; DoubleBuffered = true;
        tm.Interval = Th.FrameMs; tm.Tick += delegate { Step(); };
    }
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams {
        get { var cp = base.CreateParams; cp.ExStyle |= 0x80000 | 0x20 | 0x80 | 0x08000000; return cp; }   // layered, click-through, tool window, no activate
    }
    static PageFade cur;
    public static bool Running { get { return cur != null; } }
    // Call BEFORE the page changes: takes the picture of 'area' and covers it.
    public static void Play(Control area, Form owner) {
        try {
            if (Th.LowFx || area == null || owner == null || !owner.Visible || owner.WindowState == FormWindowState.Minimized) return;
            var sr = area.RectangleToScreen(area.ClientRectangle);
            if (sr.Width < 10 || sr.Height < 10 || sr.Left < -10000 || sr.Top < -10000) return;   // off-screen window: nothing to show
            if (cur != null) cur.End();
            // the picture is copied from the screen (a few ms; DrawToBitmap of a full page cost 30+ ms per page change), so
            // only while the window is in front: anything over it would be copied too
            if (Form.ActiveForm != owner) return;
            var b = new Bitmap(area.Width, area.Height);
            using (var g = Graphics.FromImage(b)) g.CopyFromScreen(sr.Location, Point.Empty, sr.Size);
            var f = new PageFade(b);
            f.Bounds = sr; f.Opacity = 1; f.Owner = owner;
            cur = f; f.t0 = -1f; f.Show(); f.tm.Start();   // the clock starts at the first tick (after the new page is built)
        } catch { if (cur != null) cur.End(); }
    }
    void Step() {
        if (t0 < 0f) t0 = MAnim.Now;
        float p = (MAnim.Now - t0) / Ms;
        if (p >= 1f) { End(); return; }
        Opacity = 1.0 - MAnim.Out(p);
        Invalidate();
    }
    void End() { tm.Stop(); if (cur == this) cur = null; try { Close(); } catch { } }
    protected override void OnPaint(PaintEventArgs e) {
        float p = t0 < 0f ? 0f : MAnim.Clamp((MAnim.Now - t0) / Ms);
        e.Graphics.Clear(Th.Bg);
        if (img != null) e.Graphics.DrawImageUnscaled(img, 0, (int)Math.Round(-6f * MAnim.Out(p)));
    }
    protected override void Dispose(bool disposing) { if (disposing) { tm.Dispose(); if (img != null) img.Dispose(); img = null; } base.Dispose(disposing); }
}

// Customise menu: one list of tools (or modules). Each row = grip, icon, name (+ the reason when it cannot be shown), up / down
// arrows (drawn on hover or keyboard focus only; always clickable), a Show switch.
// Drag a row (or use the arrows, or Alt + Up / Down with the list focused) to change the order; the switch puts the row in or
// out of the sidebar. A row that cannot be shown (needs another game, coming soon) is dimmed with its reason. Changed is
// raised after every change; the page reads Ids / ShownIds and saves (src\app\ModulesPage.ps1 Show-MenuEditor).
public class MenuList : Control {
    public class Row { public string Id = "", Title = "", Sub = "", Icon = "", Why = ""; public bool Shown; }
    public List<Row> Rows = new List<Row>();
    public const int RowH = 44;
    public event EventHandler Changed;
    int hot = -1, hotZone, drag = -1, dragY, dragOff, downRow = -1, downZone, sel = -1;
    bool down; Point downAt;
    Font fT = Th.H(10f), fS = Th.F(9f, FontStyle.Regular);
    public MenuList() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.Selectable, true);
        SetStyle(ControlStyles.StandardDoubleClick, false);
        TabStop = true; Size = new Size(380, RowH);
    }
    public void Clear() { Rows.Clear(); sel = -1; drag = -1; Height = RowH; Invalidate(); }
    public void AddRow(string id, string title, string sub, string icon, string why, bool shown) {
        var r = new Row(); r.Id = id; r.Title = title ?? ""; r.Sub = sub ?? ""; r.Icon = icon ?? ""; r.Why = why ?? "";
        r.Shown = shown && string.IsNullOrEmpty(r.Why);
        Rows.Add(r); Height = Math.Max(RowH, Rows.Count * RowH); Invalidate();
    }
    public int Count { get { return Rows.Count; } }
    public string[] Ids { get { var l = new List<string>(); foreach (var r in Rows) l.Add(r.Id); return l.ToArray(); } }
    public string[] ShownIds { get { var l = new List<string>(); foreach (var r in Rows) if (r.Shown) l.Add(r.Id); return l.ToArray(); } }
    bool CanShow(int i) { return i >= 0 && i < Rows.Count && string.IsNullOrEmpty(Rows[i].Why); }
    public void Toggle(int i) { if (!CanShow(i)) return; Rows[i].Shown = !Rows[i].Shown; Invalidate(); Raise(); }
    public void MoveRow(int i, int by) {
        int t = i + by;
        if (i < 0 || i >= Rows.Count || t < 0 || t >= Rows.Count) return;
        Row r = Rows[i]; Rows.RemoveAt(i); Rows.Insert(t, r); sel = t; Invalidate(); Raise();
    }
    void Raise() { if (Changed != null) Changed(this, EventArgs.Empty); }

    // Zones inside a row: 0 body (drag), 1 up, 2 down, 3 switch. Tests click the middle of a zone (PointOf).
    static Rectangle UpOf(Rectangle r) { return new Rectangle(r.Right - 124, r.Y + (r.Height - 28) / 2, 28, 28); }
    static Rectangle DownOf(Rectangle r) { return new Rectangle(r.Right - 94, r.Y + (r.Height - 28) / 2, 28, 28); }
    static Rectangle SwitchOf(Rectangle r) { return new Rectangle(r.Right - 56, r.Y + (r.Height - 22) / 2, 42, 22); }
    Rectangle RowRect(int i) { return new Rectangle(0, i * RowH, Width, RowH - 4); }
    public Point PointOf(int i, int zone) {
        Rectangle r = RowRect(i);
        Rectangle z = zone == 1 ? UpOf(r) : (zone == 2 ? DownOf(r) : (zone == 3 ? SwitchOf(r) : r));
        if (zone == 0) return new Point(r.X + 40, r.Y + r.Height / 2);
        return new Point(z.X + z.Width / 2, z.Y + z.Height / 2);
    }
    int Hit(Point p, out int zone) {
        zone = 0;
        if (p.Y < 0) return -1;
        int i = p.Y / RowH; if (i < 0 || i >= Rows.Count) return -1;
        Rectangle r = RowRect(i);
        if (!r.Contains(p)) return -1;
        if (SwitchOf(r).Contains(p)) zone = 3; else if (UpOf(r).Contains(p)) zone = 1; else if (DownOf(r).Contains(p)) zone = 2;
        return i;
    }

    protected override void OnMouseDown(MouseEventArgs e) {
        if (e.Button == MouseButtons.Left) {
            Focus(); int z; int i = Hit(e.Location, out z);
            down = true; downAt = e.Location; downRow = i; downZone = z; if (i >= 0) sel = i;
            Invalidate();
        }
        base.OnMouseDown(e);
    }
    protected override void OnMouseMove(MouseEventArgs e) {
        if (down && downRow >= 0 && downZone == 0 && drag < 0 && Math.Abs(e.Y - downAt.Y) > 5) {
            drag = downRow; dragOff = downAt.Y - RowRect(drag).Y; Capture = true; Cursor = Cursors.SizeNS;
        }
        if (drag >= 0) {
            dragY = e.Y;
            int t = Math.Max(0, Math.Min(Rows.Count - 1, (e.Y - dragOff + RowH / 2) / RowH));
            if (t != drag) { Row r = Rows[drag]; Rows.RemoveAt(drag); Rows.Insert(t, r); drag = t; sel = t; }
            Invalidate();
        } else {
            int z; int i = Hit(e.Location, out z);
            if (i != hot || z != hotZone) { hot = i; hotZone = z; Invalidate(); }
            Cursor = (i >= 0 && z != 0 && (z != 3 || CanShow(i))) ? Cursors.Hand : Cursors.Default;
        }
        base.OnMouseMove(e);
    }
    protected override void OnMouseUp(MouseEventArgs e) {
        if (e.Button == MouseButtons.Left && down) {
            down = false;
            if (drag >= 0) { drag = -1; Capture = false; Cursor = Cursors.Default; Invalidate(); Raise(); }
            else if (downRow >= 0 && downRow < Rows.Count) {
                int z; int i = Hit(e.Location, out z);
                if (i == downRow && z == downZone) {
                    if (z == 3) Toggle(i); else if (z == 1) MoveRow(i, -1); else if (z == 2) MoveRow(i, 1);
                }
            }
            downRow = -1;
        }
        base.OnMouseUp(e);
    }
    protected override void OnMouseLeave(EventArgs e) { if (drag < 0 && hot != -1) { hot = -1; Invalidate(); } base.OnMouseLeave(e); }
    protected override bool IsInputKey(Keys k) { Keys c = k & Keys.KeyCode; return c == Keys.Up || c == Keys.Down || c == Keys.Space || base.IsInputKey(k); }
    protected override void OnKeyDown(KeyEventArgs e) {
        if (Rows.Count > 0) {
            if (sel < 0) sel = 0;
            if (e.KeyCode == Keys.Up) { if (e.Alt) MoveRow(sel, -1); else sel = Math.Max(0, sel - 1); e.Handled = true; Invalidate(); }
            else if (e.KeyCode == Keys.Down) { if (e.Alt) MoveRow(sel, 1); else sel = Math.Min(Rows.Count - 1, sel + 1); e.Handled = true; Invalidate(); }
            else if (e.KeyCode == Keys.Space) { Toggle(sel); e.Handled = true; }
        }
        base.OnKeyDown(e);
    }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }

    // one line of text, ellipsis at the end (own copy: the menu editor does not depend on the Home views)
    static void Txt(Graphics g, string s, Font f, Color c, Rectangle r) {
        if (!string.IsNullOrEmpty(s)) TextRenderer.DrawText(g, s, f, r, c, TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.VerticalCenter);
    }
    void DrawArrow(Graphics g, Rectangle r, int dir, bool can, bool isHot) {
        if (isHot && can) using (var p = Th.Cut(new RectangleF(r.X + 0.5f, r.Y + 0.5f, r.Width - 1, r.Height - 1), 8)) using (var b = new SolidBrush(Color.FromArgb(40, 255, 255, 255))) g.FillPath(b, p);
        float cx = r.X + r.Width / 2f, cy = r.Y + r.Height / 2f;
        using (var pen = new Pen(can ? Th.Text : Th.N(70, 70, 80), 1.8f)) {
            pen.StartCap = pen.EndCap = LineCap.Round; pen.LineJoin = LineJoin.Round;
            g.DrawLines(pen, new PointF[] { new PointF(cx - 5f, cy - 2.5f * dir), new PointF(cx, cy + 2.5f * dir), new PointF(cx + 5f, cy - 2.5f * dir) });
        }
    }
    void DrawRow(Graphics g, int i, Rectangle r, bool dragging) {
        Row row = Rows[i]; bool can = string.IsNullOrEmpty(row.Why);
        bool hov = (i == hot && drag < 0) || dragging;
        Color bg = Th.BgOf(this);
        Color fill = Th.Mix(Th.Card, Th.Card2, (row.Shown ? 0.55f : 0f) + (hov ? 0.35f : 0f));
        Color rim = dragging ? Th.N(150, 150, 164) : Th.Mix(Th.Line, Th.N(90, 90, 100), row.Shown ? 0.55f : 0f);
        if (i == sel && Focused) rim = Th.AccLine;
        using (var p = Th.Cut(new RectangleF(r.X + 0.5f, r.Y + 0.5f, r.Width - 1, r.Height - 1), 10)) {
            using (var b = new SolidBrush(fill)) g.FillPath(b, p);
            using (var pen = new Pen(rim)) g.DrawPath(pen, p);
        }
        using (var b = new SolidBrush(Color.FromArgb(hov ? 150 : 90, 160, 160, 172)))
            for (int c = 0; c < 2; c++) for (int k = 0; k < 3; k++) g.FillEllipse(b, r.X + 12 + c * 5, r.Y + r.Height / 2f - 8 + k * 6, 2.6f, 2.6f);
        bool lit = row.Shown && can;
        var tile = new RectangleF(r.X + 32, r.Y + (r.Height - 32) / 2f, 32, 32);
        using (var p = Th.Cut(tile, 9)) {
            using (var b = new SolidBrush(Th.Light || Th.Custom ? (lit ? Th.Bg : Th.Card2) : (lit ? Color.FromArgb(30, 30, 36) : Color.FromArgb(22, 22, 26)))) g.FillPath(b, p);
            using (var pen = new Pen(Color.FromArgb(lit ? 34 : 18, 255, 255, 255))) g.DrawPath(pen, p);
        }
        ModuleIcons.Draw(g, row.Icon, new RectangleF(tile.X + 7, tile.Y + 7, 18, 18), lit ? Th.Text : Th.Muted, 1f);
        // one line: the name, centred; a row that cannot be shown adds its reason under it ('Needs Fortnite')
        int tx = r.X + 74, right = r.Right - 128;
        Color tcol = can ? (row.Shown ? Th.Text : Th.Mix(Th.Text, Th.Muted, 0.3f)) : Th.Muted;
        if (can) Txt(g, row.Title, fT, tcol, new Rectangle(tx, r.Y + (r.Height - 22) / 2, Math.Max(10, right - tx), 22));
        else {
            Txt(g, row.Title, fT, tcol, new Rectangle(tx, r.Y + 4, Math.Max(10, right - tx), 22));
            Txt(g, row.Why, fS, Color.FromArgb(150, 150, 150, 162), new Rectangle(tx, r.Y + 24, Math.Max(10, right - tx), 18));
        }
        if (hov || (i == sel && Focused)) {
            DrawArrow(g, UpOf(r), -1, i > 0 && drag < 0, i == hot && hotZone == 1);
            DrawArrow(g, DownOf(r), 1, i < Rows.Count - 1 && drag < 0, i == hot && hotZone == 2);
        }
        var sw = SwitchOf(r); float pos = row.Shown ? 1f : 0f;
        Color track = Th.SwitchTrack(pos);
        if (!can) track = Th.Mix(track, bg, 0.5f);
        var tr = new RectangleF(sw.X + 1f, sw.Y, 40, 22);
        using (var p = Th.Cut(tr, 11)) using (var b = new SolidBrush(track)) {
            g.FillPath(b, p);
            if (!row.Shown) using (var pen = new Pen(TToggle.OffRim, 1.2f)) g.DrawPath(pen, p);
        }
        using (var b = new SolidBrush(can ? Th.SwitchKnob(pos) : Th.Muted)) g.FillEllipse(b, tr.X + 3.5f + pos * 18f, tr.Y + 3f, 16, 16);
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        for (int i = 0; i < Rows.Count; i++) { if (i == drag) continue; DrawRow(g, i, RowRect(i), false); }
        if (drag >= 0 && drag < Rows.Count) {
            Rectangle r = RowRect(drag); r.Y = Math.Max(0, Math.Min(Height - r.Height, dragY - dragOff));
            DrawRow(g, drag, r, true);
        }
    }
}

// Sidebar that shows icons only and opens (smoothly) while the mouse is over it or a key moves the focus into it.
// Open, it floats over the page: Edge (a RailEdge beside it) draws a 1 px rim and a soft shadow, faded in with the width.
public class SideRail {
    public Control Side; public int Min = 72, Max = 216; public bool Pinned;
    public RailEdge Edge;
    public event EventHandler Moved;
    float cur; int lastIn; Timer t = new Timer(); FrameTimer glide;
    public SideRail(Control side, int min, int max) {
        Side = side; Min = min; Max = max; cur = min; side.Width = min;
        Edge = new RailEdge(); Edge.Visible = false;
        if (side.Parent != null) { side.Parent.Controls.Add(Edge); Edge.BringToFront(); side.BringToFront(); }
        t.Interval = 20; t.Tick += delegate { Step(); }; t.Start();   // t only watches the pointer, glide moves the rail
    }
    public float Progress { get { return (cur - Min) / (float)(Max - Min); } }
    public void SnapOpen(bool open) { cur = open ? Max : Min; Apply(); }
    bool Want() {
        if (Pinned) return true;
        if (!Side.IsHandleCreated || !Side.Visible) return cur > Min + 1;
        Form f = Side.FindForm();
        if (f == null || !f.Visible || f.WindowState == FormWindowState.Minimized) return false;
        Point p = Side.PointToClient(Control.MousePosition);
        Rectangle r = Side.ClientRectangle; r.Width = Math.Max(r.Width, Min);
        if (r.Contains(p) && Form.ActiveForm == f) { lastIn = Environment.TickCount; return true; }
        if (cur > Min + 1 && Environment.TickCount - lastIn < 180) return true;   // a short grace before closing
        return NavItem.KbFocused != null && NavItem.KbFocused.Parent == Side;
    }
    void Apply() {
        int w = (int)Math.Round(cur);
        float pr = MAnim.Clamp(Progress);
        if (Edge.Parent == null && Side.Parent != null) { Side.Parent.Controls.Add(Edge); }
        bool show = pr > 0.02f && Edge.Parent != null;
        if (show) {
            Edge.SetBounds(Side.Left + w, Side.Top, RailEdge.W, Side.Height);
            if (Math.Abs(Edge.Amount - pr) > 0.01f) { Edge.Amount = pr; Edge.Invalidate(); }
            if (!Edge.Visible) { Edge.Visible = true; Edge.BringToFront(); Side.BringToFront(); }
        } else if (Edge.Visible) Edge.Visible = false;
        if (w == Side.Width) return;
        Side.Width = w; if (Moved != null) Moved(this, EventArgs.Empty);
    }
    void Step() {
        float target = Want() ? Max : Min;
        if (Math.Abs(cur - target) < 0.5f) { if (glide != null) glide.Stop(); if (cur != target) { cur = target; Apply(); } return; }
        if (!Th.LowFx) {
            if (glide == null) { glide = new FrameTimer(); glide.Interval = 15; glide.Tick += delegate { Step(); }; }
            if (!glide.Enabled) { glide.Start(); return; }   // the frames move it
            if (FrameClock.Mine != glide) return;            // not the watching timer: one step per frame
        }
        if (Th.LowFx) cur = target;
        else { float d = (target - cur) * (1f - (float)Math.Pow(0.70, FrameClock.StepMs / 18.0)); if (Math.Abs(d) < 1.5f) d = d < 0 ? -1.5f : 1.5f; cur += d; if ((d > 0 && cur > target) || (d < 0 && cur < target)) cur = target; }
        Apply();
    }
}

// The open sidebar's right edge: a 1 px rim, then a shadow that fades into the page colour (Amount 0..1 = how open).
public class RailEdge : Control {
    public const int W = 12;
    public float Amount = 1f;
    public RailEdge() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        SetStyle(ControlStyles.Selectable, false);
        TabStop = false; Width = W;
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Color bg = Th.Bg;
        Th.Surface(g, this, bg);
        float a = MAnim.Clamp(Amount);
        for (int x = 1; x < Width; x++) {
            float k = 1f - (x - 1) / (float)(Width - 1); k = k * k;
            using (var pen = new Pen(Areas.Bg == null ? Th.Mix(bg, Color.Black, 0.55f * k * a) : Color.FromArgb((int)(140 * k * a), Color.Black))) g.DrawLine(pen, x, 0, x, Height);
        }
        using (var pen = new Pen(Th.Mix(Th.Side, Th.Mix(Th.Line, Color.White, 0.12f), a))) g.DrawLine(pen, 0, 0, 0, Height);
    }
}

// Dark native scroll bars (Windows 10 1809+ / 11): pages that scroll (Settings, Modules, the menu editor).
public static class DarkScroll {
    static readonly System.Runtime.CompilerServices.ConditionalWeakTable<Control, SmoothScroll> done = new System.Runtime.CompilerServices.ConditionalWeakTable<Control, SmoothScroll>();
    // A scrolling panel: no Windows scrollbar, the app's slanted bar instead, and the wheel glides.
    public static void Apply(Control c) {
        var s = c as ScrollableControl; SmoothScroll had;
        if (s == null || done.TryGetValue(c, out had)) return;
        done.Add(c, new SmoothScroll(s));
    }
}

public class SmoothScroll : NativeWindow {
    [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int i);
    [DllImport("user32.dll")] static extern int SetWindowLong(IntPtr h, int i, int v);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int ht, uint flags);
    const int Bars = 0x00200000 | 0x00100000;
    [DllImport("user32.dll")] static extern bool ShowScrollBar(IntPtr h, int bar, bool show);
    // Scrolling through the API puts the Windows bars back: take them away again.
    void NoBars() { if (panel.IsHandleCreated && (GetWindowLong(panel.Handle, -16) & Bars) != 0) ShowScrollBar(panel.Handle, 3, false); }
    readonly ScrollableControl panel; readonly SlantBar bar;
    FrameTimer glide = new FrameTimer(); System.Windows.Forms.Timer watch = new System.Windows.Forms.Timer();
    float cur, target;
    public SmoothScroll(ScrollableControl p) {
        panel = p; bar = new SlantBar(this);
        glide.Interval = 15; glide.Tick += delegate {
            if (panel.IsDisposed) { glide.Stop(); return; }
            // someone else moved the page (code, keyboard focus): leave it where it is
            if (Math.Abs(Offset - (int)Math.Round(cur)) > 2) { glide.Stop(); bar.Invalidate(); return; }
            bool more = Th.Approach(ref cur, target, 0.22f);
            if (Math.Abs(cur - target) < 0.6f) { cur = target; more = false; }
            Move((int)Math.Round(cur));
            if (!more) glide.Stop();
        };
        // the bar follows the page (content grows, page hidden); nothing runs while the page is not shown
        watch.Interval = 120; watch.Tick += delegate { Sync(); };
        p.HandleCreated += delegate { Hook(); };
        p.HandleDestroyed += delegate { ReleaseHandle(); };
        p.VisibleChanged += delegate { if (panel.Visible) watch.Start(); Sync(); };
        p.Layout += delegate { Sync(); };
        p.Disposed += delegate { watch.Dispose(); glide.Dispose(); if (!bar.IsDisposed) bar.Dispose(); };
        if (p.IsHandleCreated) { Hook(); }
        if (p.Visible) watch.Start();
    }
    void Hook() {
        if (Handle != panel.Handle) { ReleaseHandle(); AssignHandle(panel.Handle); }
        SetWindowPos(panel.Handle, IntPtr.Zero, 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0004 | 0x0010 | 0x0020);   // frame changed: drop the bars now
        watch.Start();
    }
    public int Offset { get { return -panel.AutoScrollPosition.Y; } }
    public int Content { get { return panel.AutoScroll ? panel.DisplayRectangle.Height : 0; } }
    public int View { get { return panel.ClientSize.Height; } }
    public int Max { get { return Math.Max(0, Content - View); } }
    void Move(int y) { panel.AutoScrollPosition = new Point(-panel.AutoScrollPosition.X, Math.Max(0, Math.Min(Max, y))); NoBars(); bar.Invalidate(); Seen(); }
    int seen;   // moved here or by code (keyboard focus)
    void Seen() { if (Offset == seen) return; seen = Offset; Areas.Scrolled(panel); }
    public void Jump(int y) { glide.Stop(); Move(y); cur = target = Offset; }
    public void ScrollBy(int dy) {
        if (Max <= 0) return;
        if (!glide.Enabled) cur = target = Offset;
        target = Math.Max(0, Math.Min(Max, target + dy));
        if (Th.LowFx) { Jump((int)target); return; }
        glide.Start();
    }
    public void Sync() {
        if (panel.IsDisposed) { watch.Stop(); return; }
        NoBars();
        Seen();
        Control host = panel.Parent;
        bool show = panel.Visible && host != null && Max > 0 && View > 40;
        if (!panel.Visible) watch.Stop();
        if (!show) { if (bar.Parent != null && bar.Visible) bar.Visible = false; return; }
        if (bar.Parent != host) { host.Controls.Add(bar); }
        var r = new Rectangle(panel.Right - SlantBar.W - 1, panel.Top + 2, SlantBar.W, panel.Height - 4);
        if (bar.Bounds != r) bar.Bounds = r;
        bar.BackColor = panel.BackColor;
        if (!bar.Visible) { bar.Visible = true; }
        if (host.Controls.GetChildIndex(bar) > host.Controls.GetChildIndex(panel)) bar.BringToFront();
        bar.Refresh(Offset, Content);
    }
    protected override void WndProc(ref Message m) {
        if (m.Msg == 0x83) {   // WM_NCCALCSIZE: the Windows bars never take room and are never drawn
            int st = GetWindowLong(m.HWnd, -16);
            if ((st & Bars) != 0) SetWindowLong(m.HWnd, -16, st & ~Bars);
        } else if (m.Msg == 0x20A && panel.AutoScroll && Max > 0) {   // WM_MOUSEWHEEL (also passed up by the children)
            int delta = (short)((m.WParam.ToInt64() >> 16) & 0xFFFF);
            ScrollBy(-delta * 96 / 120);
            m.Result = IntPtr.Zero; return;
        }
        base.WndProc(ref m);
    }
}

// The app's scrollbar: a thin slanted thumb, lime while hovered or dragged.
public class SlantBar : Control {
    public const int W = 10;
    readonly SmoothScroll owner; bool over, drag; int grabY, grabOffset, lastOff = -1, lastContent = -1;
    public SlantBar(SmoothScroll o) {
        owner = o;
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        SetStyle(ControlStyles.Selectable, false); TabStop = false; Visible = false; Cursor = Cursors.Hand;
    }
    public void Refresh(int off, int content) { if (off != lastOff || content != lastContent) { lastOff = off; lastContent = content; Invalidate(); } }
    Rectangle Thumb {
        get {
            int content = Math.Max(1, owner.Content), h = Math.Max(36, (int)((long)Height * owner.View / content));
            h = Math.Min(Height, h);
            int y = owner.Max <= 0 ? 0 : (int)((long)(Height - h) * Math.Min(owner.Max, owner.Offset) / owner.Max);
            return new Rectangle(1, y, W - 2, h);
        }
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); g.Clear(BackColor);
        Rectangle t = Thumb; bool hot = over || drag;
        using (var p = Th.Slash(t.X + (hot ? 0 : 2), t.Y, hot ? 5 : 3, t.Height, 3f)) using (var b = new SolidBrush(hot ? Th.Accent : Th.Mix(BackColor, Th.Muted, 0.55f))) g.FillPath(b, p);
    }
    protected override void OnMouseEnter(EventArgs e) { over = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { over = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) {
        Rectangle t = Thumb;
        if (e.Y < t.Top) owner.ScrollBy(-owner.View * 4 / 5);
        else if (e.Y > t.Bottom) owner.ScrollBy(owner.View * 4 / 5);
        else { drag = true; grabY = Cursor.Position.Y; grabOffset = owner.Offset; Invalidate(); }
        base.OnMouseDown(e);
    }
    protected override void OnMouseMove(MouseEventArgs e) {
        if (drag) { int room = Math.Max(1, Height - Thumb.Height); owner.Jump(grabOffset + (int)((long)(Cursor.Position.Y - grabY) * owner.Max / room)); }
        base.OnMouseMove(e);
    }
    protected override void OnMouseUp(MouseEventArgs e) { drag = false; Invalidate(); base.OnMouseUp(e); }
    protected override void OnMouseWheel(MouseEventArgs e) { owner.ScrollBy(-e.Delta * 96 / 120); }
}
