// Crosshair studio: layer model, the ONE pixel-exact renderer (canvas, preview and in-game overlay all use it),
// and the hand-drawn editor (layers, canvas, inspector, controller panel).
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using System.Windows.Forms;

// ---------------------------------------------------------------- model
public class CrossLayer {
    public string Type = "lines";            // lines (cross) | line | dot | circle | arc | rect | triangle | chevron | text | image
    public string Name = "Crosshair 1"; /*i18n-ok*/
    public bool Visible = true;
    public int X, Y, Rotation, Scale = 100;   // offset from the centre (px), degrees, %
    public Color Color = Color.FromArgb(0, 255, 120);
    public int Opacity = 100;
    public string Style = "rect";             // lines / line / arc / chevron: rect | round ; dot: round | rect
    public int Length = 6, Thickness = 2, Gap = 4;
    public bool ArmTop = true, ArmRight = true, ArmBottom = true, ArmLeft = true;
    public bool DotOn; public int DotSize = 2;  // lines: centre dot
    public int Size = 4;                       // dot layer; text: letter height (px)
    public int Width = 16, Height = 16; public bool Filled;
    public bool OutlineOn; public int OutlineWidth = 1; public Color OutlineColor = Color.Black;
    // Outline = a crisp flat border (hard edge, solid colour, no blur). ShadowOn = an extra soft blurred shadow under it
    // (off by default; older crosshairs never had one, so they all get the crisp outline).
    public bool ShadowOn;
    public string Path = "";
    public int Copies = 1;                     // mirror helper: 1-4 copies turned around the centre
    public int Start = -135, Sweep = 90;       // arc: start angle (0 = right, clockwise) and length, degrees
    public string Text = "GG"; public bool Bold = true;   // text layer

    public static readonly string[] Types = { "lines", "dot", "circle", "rect", "triangle", "image", "line", "arc", "chevron", "text" };
    public CrossLayer Clone() { return (CrossLayer)MemberwiseClone(); }
    static int C(int v, int a, int b) { return v < a ? a : (v > b ? b : v); }
    public static string DefaultName(string t) {
        switch (t) {
            case "dot": return "Dot"; case "circle": return "Circle"; case "rect": return "Rectangle"; case "triangle": return "Triangle"; case "image": return "Image"; /*i18n-ok*/
            case "line": return "Line"; case "arc": return "Arc"; case "chevron": return "Chevron"; case "text": return "Text"; default: return "Crosshair"; /*i18n-ok*/
        }
    }
    // Default layer names are saved in English; translated only where drawn.
    static readonly string[] DefaultNames = { "Dot", "Circle", "Rectangle", "Triangle", "Image", "Line", "Arc", "Chevron", "Text", "Crosshair" }; // i18n: keys
    public static string Label(string name) {
        var m = Regex.Match(name ?? "", @"^(.*?)( \d+)?$"); string b = m.Groups[1].Value;
        return Array.IndexOf(DefaultNames, b) < 0 ? name : global::L.T(b) + m.Groups[2].Value;
    }
    public static string CleanText(string s) {
        var sb = new System.Text.StringBuilder();
        foreach (char ch in (s ?? "")) if (!char.IsControl(ch)) sb.Append(ch);
        string t = sb.ToString().Trim(); if (t.Length > 24) t = t.Substring(0, 24);
        return t.Length == 0 ? "GG" : t;
    }
    // Same ranges as New-CrossConfig (src\core\Profile.ps1).
    public void Clamp() {
        if (Array.IndexOf(Types, Type) < 0) Type = "lines";
        Name = (Name ?? "").Trim(); if (Name.Length > 32) Name = Name.Substring(0, 32); if (Name.Length == 0) Name = DefaultName(Type);
        X = C(X, -500, 500); Y = C(Y, -500, 500); Rotation = C(Rotation, -180, 180); Scale = C(Scale, 10, 400); Opacity = C(Opacity, 0, 100);
        if (Style != "round" && Style != "rect") Style = Type == "dot" ? "round" : "rect";
        Length = C(Length, 0, 200); Thickness = C(Thickness, 1, 50); Gap = C(Gap, 0, 100); DotSize = C(DotSize, 1, 30);
        Size = C(Size, 1, 60); Width = C(Width, 1, 400); Height = C(Height, 1, 400); OutlineWidth = C(OutlineWidth, 1, 6);
        Color = Color.FromArgb(255, Color); OutlineColor = Color.FromArgb(255, OutlineColor);
        if (Path == null) Path = "";
        Copies = C(Copies, 1, 4); Start = C(Start, -180, 180); Sweep = C(Sweep, 10, 360);
        Text = CleanText(Text);
    }
}

public class CrossDoc {
    public const int MaxLayers = 16;
    public List<CrossLayer> Layers = new List<CrossLayer>();
    public bool Pad; public int PadRange = 40, PadTweakZone = 7, PadTweakSens = 8, PadSmooth = 50;
    public bool PadFluid = true;   // stick follow updated once per screen frame (CrossFollow)
    // Stick follow, Fortnite "Tweak Zone" model (PadMath.Tweak): the reticle floats up to PadMax px while the right stick is
    // inside the zone (PadZone % of the stick travel), and stays at the edge (PadPast 0) or goes back (PadPast 1) past it.
    // PadInner = drift ignored near the centre. PadSource: 0 typed by the player, 1 copied from Fortnite, 2 matched on screen.
    // PadRange / PadTweakZone / PadTweakSens are the older full-stick model, still read and saved (not used to move anymore).
    public int PadMax = 8, PadZone = 33, PadInner = 3, PadPast = 0, PadSource = 0;
    public int PadAim;   // 0 = always, 1 = only while aiming (left trigger held), like Fortnite's "Tweak: while aiming"
    // Max offset as a share of the game height, in 1/100 of a percent (72 = 0.72 %; 0 = use PadMax px), so it scales with
    // the resolution. PadCalScale = Fortnite's TweakZoneScale x 100 when it was matched / typed (0 = none): a later
    // change of that scale in Fortnite scales the calibration with it.
    public int PadMaxPct, PadCalScale;
    // Curve exponent x 100 measured by 'Calibrate from Fortnite' (0 = none: linear, or the Controller page curve).
    public int PadExp100;
    // Reactive behaviour (src\ui\CrossLive.cs): what triggers it, how it answers, what changes.
    public string RKind = "none";                              // none | move | shoot | both | hit | aim | custom
    public bool RMove, RShoot, RAim, RHold = true, RShrink;    // triggers; hold = while pressed, else a pulse per press
    public int RWhat, RStrength = 50, RSpeed = 60, REase = 1;  // what: 0 gap, 1 size, 2 spread; ease: 0 linear, 1 smooth, 2 snappy
    // Mode: 0 Draw (layers), 1 Classic (parametric), 2 Image (one picture at the centre).
    public int Mode;
    public int CShape, CArm = 10, CThick = 2, CGap = 4, CDot = 3, CRing = 14, COpacity = 100;   // classic: shape 0 cross, 1 cross+dot, 2 dot, 3 circle, 4 cross+circle
    public bool COutline = true; public Color CColor = Color.FromArgb(0, 255, 120);
    public string IPath = ""; public int IScale = 100, IOpacity = 100;
    static int C(int v, int a, int b) { return v < a ? a : (v > b ? b : v); }
    // The layers that are actually drawn for the current mode.
    public List<CrossLayer> Active() {
        if (Mode == 0) {
            bool any = false; foreach (var l in Layers) if (l.Copies > 1) { any = true; break; }
            if (!any) return Layers;
            var all = new List<CrossLayer>();
            foreach (var l in Layers) { all.Add(l); for (int k = 1; k < l.Copies; k++) all.Add(Turned(l, k * 360.0 / l.Copies)); }
            return all;
        }
        var list = new List<CrossLayer>();
        if (Mode == 2) {
            var im = new CrossLayer(); im.Type = "image"; im.Name = "Image"; im.Path = IPath; im.Scale = IScale; im.Opacity = IOpacity; /*i18n-ok*/
            list.Add(im); return list;
        }
        // centre dot / ring get the parity of the line thickness so the whole crosshair shares one exact centre
        if (CShape == 0 || CShape == 1 || CShape == 4) {
            var l = new CrossLayer(); l.Type = "lines"; l.Length = CArm; l.Thickness = CThick; l.Gap = CGap; l.DotOn = CShape == 1; l.DotSize = CDot * 2 + (CThick & 1);
            l.Color = CColor; l.Opacity = COpacity; l.OutlineOn = COutline; list.Add(l);
        }
        if (CShape == 2) { var d = new CrossLayer(); d.Type = "dot"; d.Style = "round"; d.Size = CDot * 2; d.Color = CColor; d.Opacity = COpacity; d.OutlineOn = COutline; list.Add(d); }
        if (CShape == 3 || CShape == 4) {
            var c = new CrossLayer(); c.Type = "circle"; c.Width = CRing * 2 + (CShape == 4 ? (CThick & 1) : 0); c.Height = c.Width; c.Thickness = CThick; c.Color = CColor; c.Opacity = COpacity; c.OutlineOn = COutline; list.Add(c);
        }
        return list;
    }
    // A copy of a layer turned by 'deg' around the crosshair centre (the mirror helper). Quarter turns stay exact.
    public static CrossLayer Turned(CrossLayer l, double deg) {
        var c = l.Clone(); c.Copies = 1;
        double a = deg * Math.PI / 180.0, cs = Math.Cos(a), sn = Math.Sin(a);
        c.X = (int)Math.Round(l.X * cs - l.Y * sn, MidpointRounding.AwayFromZero);
        c.Y = (int)Math.Round(l.X * sn + l.Y * cs, MidpointRounding.AwayFromZero);
        int r = (int)Math.Round(l.Rotation + deg); r %= 360; if (r > 180) r -= 360; if (r < -180) r += 360;
        c.Rotation = r;
        return c;
    }
    public static readonly string[] ReactKinds = { "none", "move", "shoot", "both", "hit", "aim", "custom" };
    public CrossDoc Clone() {
        var d = (CrossDoc)MemberwiseClone(); d.Layers = new List<CrossLayer>();
        foreach (var l in Layers) d.Layers.Add(l.Clone());
        return d;
    }
    // Back to plain layers (the Editor works on layers): Classic and Image crosshairs become the same layers they draw.
    public void ToLayers() {
        if (Mode == 0) return;
        var list = new List<CrossLayer>();
        foreach (var l in Active()) { var c = l.Clone(); c.Name = CrossTemplates.Unique(null, CrossLayer.DefaultName(c.Type)); list.Add(c); }
        for (int i = 0; i < list.Count; i++) { string b = CrossLayer.DefaultName(list[i].Type); int n = 1; for (int k = 0; k < i; k++) if (list[k].Type == list[i].Type) n++; list[i].Name = b + " " + n; }
        Layers = list; Mode = 0;
    }
    public void Clamp() {
        while (Layers.Count > MaxLayers) Layers.RemoveAt(Layers.Count - 1);
        foreach (var l in Layers) l.Clamp();
        if (Array.IndexOf(ReactKinds, RKind) < 0) RKind = "none";
        RWhat = C(RWhat, 0, 2); RStrength = C(RStrength, 0, 100); RSpeed = C(RSpeed, 0, 100); REase = C(REase, 0, 2); PadSmooth = C(PadSmooth, 0, 100);
        Mode = C(Mode, 0, 2); CShape = C(CShape, 0, 4); CArm = C(CArm, 1, 60); CThick = C(CThick, 1, 10); CGap = C(CGap, 0, 40);
        CDot = C(CDot, 1, 12); CRing = C(CRing, 4, 80); COpacity = C(COpacity, 10, 100); CColor = Color.FromArgb(255, CColor);
        if (IPath == null) IPath = ""; IScale = C(IScale, 10, 400); IOpacity = C(IOpacity, 0, 100);
        PadRange = Math.Max(5, Math.Min(150, PadRange)); PadTweakZone = Math.Max(0, Math.Min(100, PadTweakZone)); PadTweakSens = Math.Max(1, Math.Min(30, PadTweakSens));
        PadMax = C(PadMax, 0, 200); PadMaxPct = C(PadMaxPct, 0, 2000); PadCalScale = C(PadCalScale, 0, 2000); PadExp100 = PadExp100 == 0 ? 0 : C(PadExp100, 30, 400); PadZone = C(PadZone, 5, 100); PadInner = C(PadInner, 0, 30); if (PadInner > PadZone - 2) PadInner = Math.Max(0, PadZone - 2);
        PadPast = C(PadPast, 0, 1); PadSource = C(PadSource, 0, 2); PadAim = C(PadAim, 0, 1);
    }
    // Largest distance (px) from the centre reached by any visible layer.
    public int Extent() {
        float m = 0;
        foreach (var l in Active()) {
            if (!l.Visible || l.Opacity <= 0) continue;
            RectangleF b = CrossRender.Bounds(l, 0, 0);
            m = Math.Max(m, Math.Max(Math.Max(-b.Left, b.Right), Math.Max(-b.Top, b.Bottom)));
        }
        return (int)Math.Ceiling(m);
    }
}

// Pictures of image layers (PNG, JPG, GIF, BMP), loaded once. The file is read into memory first (never locked),
// checked by its first bytes, decoded with validation, at most 4 MB and 2048 x 2048 px. Animated GIFs keep their
// frames (at most 200 and 16 million pixels in total, else only the first frame) and play on the clock below.
public static class CrossImages {
    public const int MaxBytes = 4 * 1024 * 1024, MaxSide = 2048;
    class Pic { public Bitmap[] Frames; public int[] Ends; public int Total; }
    static Dictionary<string, Pic> cache = new Dictionary<string, Pic>(StringComparer.OrdinalIgnoreCase);
    // Animation clock (ms). Tests set Clock to freeze it; -1 = real time.
    public static int Clock = -1;
    public static int Now { get { return Clock >= 0 ? Clock : (Environment.TickCount & int.MaxValue); } }
    public static bool KnownFormat(byte[] b) {
        if (b == null || b.Length < 8) return false;
        if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return true;           // PNG
        if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return true;                            // JPG
        if (b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x38) return true;           // GIF8
        if (b[0] == 0x42 && b[1] == 0x4D) return true;                                            // BMP
        return false;
    }
    static Pic Load(string path) {
        if (string.IsNullOrEmpty(path)) return null;
        try {
            var fi = new FileInfo(path);
            if (!fi.Exists || fi.Length > MaxBytes || fi.Length < 8) return null;
            string key = path + "|" + fi.LastWriteTimeUtc.Ticks + "|" + fi.Length;
            Pic p;
            if (cache.TryGetValue(key, out p)) return p;
            byte[] bytes;
            using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete)) {
                if (fs.Length > MaxBytes) return null;
                bytes = new byte[fs.Length]; int got = 0;
                while (got < bytes.Length) { int n = fs.Read(bytes, got, bytes.Length - got); if (n <= 0) break; got += n; }
                if (got != bytes.Length) return null;
            }
            p = Decode(bytes);
            if (p == null) return null;
            if (cache.Count > 32) cache.Clear();
            cache[key] = p;
            return p;
        } catch (Exception) { return null; }
    }
    static Bitmap Copy(Image raw) {
        var b = new Bitmap(raw.Width, raw.Height, PixelFormat.Format32bppPArgb);
        using (var g = Graphics.FromImage(b)) { g.Clear(Color.Transparent); g.DrawImage(raw, 0, 0, raw.Width, raw.Height); }
        return b;
    }
    static Pic Decode(byte[] bytes) {
        if (!KnownFormat(bytes)) return null;
        using (var ms = new MemoryStream(bytes, false))
        using (var raw = Image.FromStream(ms, false, true)) {
            if (raw.Width < 1 || raw.Height < 1 || raw.Width > MaxSide || raw.Height > MaxSide) return null;
            var p = new Pic();
            int n = 1;
            try { if (Array.IndexOf(raw.FrameDimensionsList, FrameDimension.Time.Guid) >= 0) n = raw.GetFrameCount(FrameDimension.Time); } catch (Exception) { n = 1; }
            if (n > 1 && n <= 200 && (long)n * raw.Width * raw.Height <= 16L * 1024 * 1024) {
                byte[] delays = null;
                try { var pi = raw.GetPropertyItem(0x5100); delays = pi.Value; } catch (Exception) { }
                p.Frames = new Bitmap[n]; p.Ends = new int[n]; int t = 0;
                for (int i = 0; i < n; i++) {
                    raw.SelectActiveFrame(FrameDimension.Time, i);
                    p.Frames[i] = Copy(raw);
                    int cs = (delays != null && delays.Length >= (i + 1) * 4) ? BitConverter.ToInt32(delays, i * 4) : 10;
                    t += Math.Max(20, Math.Min(10000, (cs <= 1 ? 10 : cs) * 10)); p.Ends[i] = t;
                }
                p.Total = t;
            } else { p.Frames = new Bitmap[] { Copy(raw) }; p.Ends = new int[] { 1 }; p.Total = 0; }
            return p;
        }
    }
    // Checks a picture the same way it will be loaded (used for imports and backups). Returns "w x h" or null.
    public static string Check(byte[] bytes) {
        if (bytes == null || bytes.Length > MaxBytes) return null;
        try { var p = Decode(bytes); if (p == null) return null; string s = p.Frames[0].Width + "x" + p.Frames[0].Height; foreach (var f in p.Frames) f.Dispose(); return s; }
        catch (Exception) { return null; }
    }
    // The frame to show now (first frame for still pictures).
    public static Bitmap Get(string path) {
        var p = Load(path); if (p == null) return null;
        if (p.Total <= 0) return p.Frames[0];
        int t = Now % p.Total;
        for (int i = 0; i < p.Ends.Length; i++) if (t < p.Ends[i]) return p.Frames[i];
        return p.Frames[p.Frames.Length - 1];
    }
    public static bool IsAnimated(string path) { var p = Load(path); return p != null && p.Total > 0; }
    public static int FrameCount(string path) { var p = Load(path); return p == null ? 0 : p.Frames.Length; }
    // Milliseconds until the picture changes (int.MaxValue for still pictures).
    public static int NextChange(string path) {
        var p = Load(path); if (p == null || p.Total <= 0) return int.MaxValue;
        int t = Now % p.Total;
        for (int i = 0; i < p.Ends.Length; i++) if (t < p.Ends[i]) return Math.Max(10, p.Ends[i] - t);
        return 10;
    }
}

// Controller maths (shared by the in-game follow loop and the stick indicator).
// offset = direction * range * clamp01((mag - zone) / (1 - zone)) * sensitivity, then capped at range:
// with sensitivity < 1 full deflection reaches sens * range (0.8 -> 80 %), with sensitivity > 1 the range is
// reached earlier, but the crosshair never travels further than Range.
public static class PadMath {
    public static PointF Offset(float x, float y, int range, int zonePct, int sensTenths) {
        double mag = Math.Sqrt(x * x + y * y), zone = Math.Max(0, Math.Min(100, zonePct)) / 100.0;
        if (mag < 1e-6 || mag <= zone || zone >= 1) return PointF.Empty;
        double t = Math.Min(1.0, (mag - zone) / (1.0 - zone));
        double d = Math.Min(range, range * t * sensTenths / 10.0);
        return new PointF((float)(x / mag * d), (float)(-y / mag * d));
    }
    // Fortnite "Tweak Zone" model: small right-stick moves float the reticle without turning the camera.
    //   m = |stick| (0..1);  m <= inner -> 0 (drift);  inside the zone t = (m - inner) / (zone - inner);  offset = max * t ^ exp
    //   past the zone: the reticle stays at max (past 0) or goes back to the centre (past 1).
    // Screen y goes down, the stick's y goes up. exp 1 = linear (the Controller page curve can change it).
    // The max offset in pixels for an area 'height' px high: PadMaxPct (1/100 %) of it when set, else PadMax.
    public static int MaxPx(CrossDoc d, int height) {
        if (d == null) return 0;
        if (d.PadMaxPct > 0 && height > 0) return Math.Max(0, Math.Min(200, (int)Math.Round(d.PadMaxPct * (double)height / 10000.0, MidpointRounding.AwayFromZero)));
        return d.PadMax;
    }
    // Curve exponent: the measured one (PadExp100) when there is one, else the Controller page curve / linear.
    public static double Exp(CrossDoc d) { return (d != null && d.PadExp100 > 0) ? d.PadExp100 / 100.0 : CrossFollow.CurveExp(); }
    public static PointF Tweak(float x, float y, int innerPct, int zonePct, int maxPx, int past, double exp) {
        if (float.IsNaN(x) || float.IsNaN(y) || float.IsInfinity(x) || float.IsInfinity(y) || maxPx <= 0) return PointF.Empty;
        double mag = Math.Sqrt((double)x * x + (double)y * y);
        double zone = Math.Max(0.05, Math.Min(1.0, zonePct / 100.0)), inner = Math.Max(0.0, Math.Min(zone - 0.02, innerPct / 100.0));
        if (mag < 1e-6 || mag <= inner) return PointF.Empty;
        double t;
        if (mag >= zone) { if (past == 1) return PointF.Empty; t = 1.0; }
        else t = (mag - inner) / (zone - inner);
        if (double.IsNaN(exp) || exp <= 0) exp = 1.0;
        t = Math.Pow(Math.Max(0.0, Math.Min(1.0, t)), exp);
        double d = maxPx * t;
        return new PointF((float)(x / mag * d), (float)(-y / mag * d));
    }
}

// Ready-made Draw designs (the preset strip under the canvas). Every element of a design shares the parity of
// its sizes, so the whole design keeps one exact centre. The colour is chosen by the caller (the user's colour).
public static class CrossTemplates {
    // The ready-made library (Presets tab): the twelve shapes players actually use (gap cross, plus, dot, thin / small / tight
    // crosses, circle dot, ring cross, T, chevron, X). Old names still build (saved data and tests): Cross, Gap, Gap cross,
    // Cross + dot, Circle, Target, Box, Diamond, Sniper, Scope, Arcs, Brackets, Square dot, Triangle, Smiley.
    public static readonly string[] Names = { "Classic", "Plus", "Dot", "Dot cross", "Circle dot", "Ring cross", "T-shape", "Chevron", // i18n: keys
        "Small cross", "Thin cross", "X", "Tight cross" }; // i18n: keys
    static CrossLayer Lines(string name, int len, int th, int gap) {
        var l = new CrossLayer(); l.Type = "lines"; l.Name = name; l.Length = len; l.Thickness = th; l.Gap = gap; l.OutlineOn = true; return l;
    }
    static CrossLayer Dot(int size, int x, int y) { var d = NewLayer("dot", null); d.Size = size; d.X = x; d.Y = y; d.OutlineOn = true; return d; }
    static CrossLayer Shape(string type, int w, int h, int th) { var c = NewLayer(type, null); c.Width = w; c.Height = h; c.Thickness = th; c.OutlineOn = true; return c; }
    public static List<CrossLayer> Build(string n) { return Build(n, Color.FromArgb(0, 255, 120)); }
    public static List<CrossLayer> Build(string n, Color color) {
        var list = new List<CrossLayer>();
        switch (n) {
            case "Plus": case "Cross": list.Add(Lines("Crosshair 1", 6, 2, 0)); break; /*i18n-ok*/
            case "Classic": case "Gap": case "Gap cross": list.Add(Lines("Crosshair 1", 6, 2, 4)); break; /*i18n-ok*/
            case "Dot": list.Add(Dot(4, 0, 0)); break;
            case "Circle": case "Circle dot": list.Add(Shape("circle", 14, 14, 2)); list.Add(Dot(2, 0, 0)); break;
            case "Target": case "Ring cross": list.Add(Shape("circle", 20, 20, 2)); list.Add(Lines("Crosshair 1", 6, 2, 6)); break; /*i18n-ok*/
            case "Small cross": list.Add(Lines("Crosshair 1", 4, 1, 3)); break; /*i18n-ok*/
            case "Thin cross": list.Add(Lines("Crosshair 1", 8, 1, 5)); break; /*i18n-ok*/
            case "Tight cross": list.Add(Lines("Crosshair 1", 4, 2, 2)); break; /*i18n-ok*/
            case "Square dot": { var d = Dot(3, 0, 0); d.Style = "rect"; list.Add(d); break; }
            case "T-shape": { var l = Lines("T-shape", 7, 2, 3); l.ArmTop = false; list.Add(l); break; }
            case "Dot cross": case "Cross + dot": { var l = Lines("Crosshair 1", 6, 2, 4); l.DotOn = true; l.DotSize = 2; list.Add(l); break; } /*i18n-ok*/
            case "Box": list.Add(Shape("rect", 14, 14, 2)); list.Add(Dot(2, 0, 0)); break;
            case "Chevron": { var c = Shape("chevron", 14, 7, 2); c.Y = 6; list.Add(c); list.Add(Dot(2, 0, 0)); break; }
            case "Diamond": { var r = Shape("rect", 10, 10, 2); r.Rotation = 45; list.Add(r); list.Add(Dot(2, 0, 0)); break; }
            case "Arcs": { var a = Shape("arc", 20, 20, 2); a.Start = -120; a.Sweep = 60; a.Copies = 4; list.Add(a); list.Add(Dot(2, 0, 0)); break; }
            case "X": { var l = Lines("Crosshair 1", 6, 2, 3); l.Rotation = 45; list.Add(l); break; } /*i18n-ok*/
            case "Sniper": case "Scope": {
                var l = Lines("Crosshair 1", 12, 1, 5); l.OutlineOn = false; list.Add(l); /*i18n-ok*/
                var c = Shape("circle", 31, 31, 1); c.OutlineOn = false; list.Add(c);
                var d = Dot(1, 0, 0); d.OutlineOn = false; d.Style = "rect"; list.Add(d); break; }
            case "Triangle": { var t = Shape("triangle", 12, 10, 2); list.Add(t); break; }
            case "Brackets": { var a = Shape("arc", 22, 22, 2); a.Start = 135; a.Sweep = 90; a.Copies = 2; list.Add(a); list.Add(Dot(2, 0, 0)); break; }
            case "Smiley": {
                list.Add(Shape("circle", 22, 22, 2));
                list.Add(Dot(2, -4, -3)); list.Add(Dot(2, 4, -3));
                var a = Shape("arc", 12, 12, 2); a.Start = 25; a.Sweep = 130; a.Style = "round"; list.Add(a); break; }
        }
        foreach (var l in list) l.Color = Color.FromArgb(255, color);
        return list;
    }
    // Everything that changes the drawing except the name and the colour (to recognise a preset in any colour).
    public static string Key(CrossLayer l) {
        return string.Join("|", new string[] { l.Type, l.Visible ? "1" : "0", l.X.ToString(), l.Y.ToString(), l.Rotation.ToString(), l.Scale.ToString(), l.Opacity.ToString(), l.Style,
            l.Length.ToString(), l.Thickness.ToString(), l.Gap.ToString(), (l.ArmTop ? "1" : "0") + (l.ArmRight ? "1" : "0") + (l.ArmBottom ? "1" : "0") + (l.ArmLeft ? "1" : "0"),
            l.DotOn ? "1" : "0", l.DotSize.ToString(), l.Size.ToString(), l.Width.ToString(), l.Height.ToString(), l.Filled ? "1" : "0",
            l.OutlineOn ? (l.ShadowOn ? "1s" : "1") : (l.ShadowOn ? "0s" : "0"), l.OutlineWidth.ToString(), l.OutlineColor.ToArgb().ToString(), l.Path ?? "",
            l.Copies.ToString(), l.Start.ToString(), l.Sweep.ToString(), l.Type == "text" ? (l.Text ?? "") + (l.Bold ? "b" : "") : "" });
    }
    public static CrossLayer NewLayer(string type, CrossDoc doc) {
        var l = new CrossLayer(); l.Type = type;
        switch (type) {
            case "lines": l.Length = 6; l.Thickness = 2; l.Gap = 4; l.OutlineOn = true; break;
            case "dot": l.Style = "round"; l.Size = 4; break;
            case "circle": l.Width = 20; l.Height = 20; l.Thickness = 2; break;
            case "rect": l.Width = 16; l.Height = 16; l.Thickness = 2; break;
            case "triangle": l.Width = 16; l.Height = 14; l.Thickness = 2; break;
            case "line": l.Length = 12; l.Thickness = 2; l.Y = 10; l.OutlineOn = true; break;
            case "arc": l.Width = 24; l.Height = 24; l.Thickness = 2; l.Start = -135; l.Sweep = 90; break;
            case "chevron": l.Width = 14; l.Height = 7; l.Thickness = 2; l.Y = 8; l.OutlineOn = true; break;
            case "text": l.Text = "GG"; l.Size = 12; l.Bold = true; l.Y = 18; l.OutlineOn = true; break;
        }
        l.Name = Unique(doc, CrossLayer.DefaultName(type));
        return l;
    }
    public static string Unique(CrossDoc doc, string b) {
        if (doc == null) return b + " 1";
        for (int i = 1; ; i++) {
            string n = b + " " + i; bool used = false;
            foreach (var l in doc.Layers) if (string.Equals(l.Name, n, StringComparison.OrdinalIgnoreCase)) { used = true; break; }
            if (!used) return n;
        }
    }
}

// Built-in library of classic crosshairs: { shape, arm, thick, gap, dot, ring, outline(0/1), rgb }.
public static class ClassicPresets {
    public static readonly string[] Names = { "Classic", "Small", "Gap cross", "Cross + dot", "Dot", "Circle", "Circle + cross", "Thin white" }; // i18n: keys
    public static readonly int[][] Values = {
        new int[] { 0, 10, 2, 4, 3, 14, 1, 0x00FF78 }, new int[] { 0, 5, 2, 2, 3, 14, 1, 0x00FF78 }, new int[] { 0, 8, 2, 7, 3, 14, 1, 0x00E6FF },
        new int[] { 1, 8, 2, 5, 1, 14, 1, 0x00FF78 }, new int[] { 2, 10, 2, 4, 2, 14, 1, 0xFF3C3C }, new int[] { 3, 10, 2, 4, 3, 10, 1, 0x00FF78 },
        new int[] { 4, 6, 1, 6, 3, 16, 1, 0xFFE628 }, new int[] { 0, 9, 1, 3, 3, 14, 0, 0xFFFFFF } };
    public static void Apply(CrossDoc d, int i) {
        int[] v = Values[i];
        d.CShape = v[0]; d.CArm = v[1]; d.CThick = v[2]; d.CGap = v[3]; d.CDot = v[4]; d.CRing = v[5]; d.COutline = v[6] == 1;
        d.CColor = Color.FromArgb((v[7] >> 16) & 255, (v[7] >> 8) & 255, v[7] & 255); d.COpacity = 100;
    }
    // The studio's preset strip: the shape only, the user's colour and opacity stay.
    public static void ApplyShape(CrossDoc d, int i) {
        Color c = d.CColor; int op = d.COpacity;
        Apply(d, i); d.CColor = c; d.COpacity = op;
    }
    public static bool SameShape(CrossDoc d, int i) {
        int[] v = Values[i];
        return d.CShape == v[0] && d.CArm == v[1] && d.CThick == v[2] && d.CGap == v[3] && d.CDot == v[4] && d.CRing == v[5] && d.COutline == (v[6] == 1);
    }
}

// ---------------------------------------------------------------- renderer
// Everything is computed in 1x screen pixels. (cx, cy) is the crosshair origin: an integer value is a pixel
// boundary (centre of an even-sized screen), x.5 is a pixel centre (odd-sized screen).
// Each element is snapped so its edges land on whole pixels: odd extents are centred on a pixel, even extents
// on a boundary, so nothing is blurred and every element is perfectly symmetric.
public static class CrossRender {
    public static float Snap(float c, int extent) {
        if ((extent & 1) == 1) return (float)Math.Floor(c) + 0.5f;
        return (float)Math.Floor(c + 0.5f);
    }
    static int Sc(int v, int scale, int min) { return Math.Max(min, (int)Math.Round(v * scale / 100.0, MidpointRounding.AwayFromZero)); }
    static int NormRot(int r) { r %= 360; if (r < 0) r += 360; return r; }
    static RectangleF Ltrb(float l, float t, float r, float b) { return RectangleF.FromLTRB(l, t, r, b); }
    static RectangleF Inf(RectangleF r, float d) { return Ltrb(r.Left - d, r.Top - d, r.Right + d, r.Bottom + d); }

    // Arms of a lines layer (rotation by quarter turns is applied by swapping arms, so it stays crisp).
    static List<RectangleF> LineRects(CrossLayer L, float cx, float cy, out float ecx, out float ecy, out bool transform) {
        int s = L.Scale, t = Sc(L.Thickness, s, 1), len = Sc(L.Length, s, 0), gap = Sc(L.Gap, s, 0);
        int r = NormRot(L.Rotation);
        bool top = L.ArmTop, rt = L.ArmRight, bot = L.ArmBottom, lf = L.ArmLeft;
        transform = r % 90 != 0;
        if (!transform) for (int k = 0; k < r / 90; k++) { bool tmp = lf; lf = bot; bot = rt; rt = top; top = tmp; }
        ecx = Snap(cx + L.X, t); ecy = Snap(cy + L.Y, t);
        float h = t / 2f, d = gap + ((t & 1) == 1 ? 0.5f : 0f);
        var list = new List<RectangleF>();
        if (len > 0) {
            if (lf) list.Add(Ltrb(ecx - d - len, ecy - h, ecx - d, ecy + h));
            if (rt) list.Add(Ltrb(ecx + d, ecy - h, ecx + d + len, ecy + h));
            if (top) list.Add(Ltrb(ecx - h, ecy - d - len, ecx + h, ecy - d));
            if (bot) list.Add(Ltrb(ecx - h, ecy + d, ecx + h, ecy + d + len));
            if (gap == 0 && (lf || rt || top || bot)) list.Add(Ltrb(ecx - h, ecy - h, ecx + h, ecy + h));
        }
        return list;
    }
    static RectangleF DotRect(int size, int scale, float px, float py) {
        int ds = Sc(size, scale, 1); float x = Snap(px, ds), y = Snap(py, ds);
        return Ltrb(x - ds / 2f, y - ds / 2f, x + ds / 2f, y + ds / 2f);
    }
    static void BoxOf(CrossLayer L, float cx, float cy, out RectangleF box, out int rot) {
        int s = L.Scale, W = Sc(L.Type == "line" ? Math.Max(1, L.Length) : L.Width, s, 1), H = Sc(L.Type == "line" ? L.Thickness : L.Height, s, 1);
        rot = NormRot(L.Rotation);
        // shapes that look the same turned by a half / quarter turn: swap the sides instead (stays pixel-exact)
        bool sym = L.Type == "rect" || L.Type == "circle" || L.Type == "line";
        if (sym) { if (rot == 90 || rot == 270) { int k = W; W = H; H = k; rot = 0; } else if (rot == 180) rot = 0; }
        float ex = Snap(cx + L.X, W), ey = Snap(cy + L.Y, H);
        box = Ltrb(ex - W / 2f, ey - H / 2f, ex + W / 2f, ey + H / 2f);
    }
    static bool ImageBox(CrossLayer L, float cx, float cy, out RectangleF box, out Bitmap img) {
        img = CrossImages.Get(L.Path);
        int w = img != null ? Sc(img.Width, L.Scale, 1) : 16, h = img != null ? Sc(img.Height, L.Scale, 1) : 16;
        float ex = Snap(cx + L.X, w), ey = Snap(cy + L.Y, h);
        box = Ltrb(ex - w / 2f, ey - h / 2f, ex + w / 2f, ey + h / 2f);
        return img != null;
    }
    static PointF[] Tri(RectangleF b, double k) {
        double W = b.Width, H = b.Height, leg = Math.Sqrt(W * W / 4 + H * H), rho = (W * H / 2) / ((W + 2 * leg) / 2);
        float ix = b.X + b.Width / 2f, iy = (float)(b.Bottom - rho);
        PointF[] p = { new PointF(ix, b.Top), new PointF(b.Right, b.Bottom), new PointF(b.Left, b.Bottom) };
        for (int i = 0; i < 3; i++) p[i] = new PointF((float)(ix + (p[i].X - ix) * k), (float)(iy + (p[i].Y - iy) * k));
        return p;
    }
    static double TriRho(RectangleF b) { double W = b.Width, H = b.Height, leg = Math.Sqrt(W * W / 4 + H * H); return (W * H / 2) / ((W + 2 * leg) / 2); }

    // Bounding box (including the outline) in the same coordinates as the render.
    public static RectangleF Bounds(CrossLayer L, float cx, float cy) {
        RectangleF b = RectangleF.Empty; bool tr = false; float px = cx + L.X, py = cy + L.Y; int r = NormRot(L.Rotation);
        bool ol = L.OutlineOn && L.Type != "image", sh = L.ShadowOn && L.Type != "image";
        float shGrow = sh ? (ol ? 0 : L.OutlineWidth) + ShadowBlur : 0;
        switch (L.Type) {
            case "lines": {
                float ex, ey; var rects = LineRects(L, cx, cy, out ex, out ey, out tr); px = ex; py = ey;
                float h = Math.Max(1, Sc(L.Thickness, L.Scale, 1)) / 2f;
                b = Ltrb(ex - h, ey - h, ex + h, ey + h);
                foreach (var q in rects) b = RectangleF.Union(b, q);
                if (L.DotOn) b = RectangleF.Union(b, DotRect(L.DotSize, L.Scale, cx + L.X, cy + L.Y));
                break; }
            case "dot": b = DotRect(L.Size, L.Scale, px, py); tr = L.Style == "rect" && r % 90 != 0; break;
            case "image": { Bitmap img; ImageBox(L, cx, cy, out b, out img); tr = r != 0; break; }
            case "text": {
                using (var p = TextPath(L, cx, cy)) { b = p.GetBounds(); }
                if (ol) b = Inf(b, L.OutlineWidth);
                if (sh) b = Inf(b, shGrow);
                return Ltrb((float)Math.Floor(b.Left), (float)Math.Floor(b.Top), (float)Math.Ceiling(b.Right), (float)Math.Ceiling(b.Bottom)); }
            default: { int rr; BoxOf(L, cx, cy, out b, out rr); tr = rr != 0; break; }
        }
        if (ol) b = Inf(b, L.OutlineWidth);
        if (sh) b = Inf(b, shGrow);
        if (tr) {
            var pts = new PointF[] { new PointF(b.Left, b.Top), new PointF(b.Right, b.Top), new PointF(b.Right, b.Bottom), new PointF(b.Left, b.Bottom) };
            using (var m = new Matrix()) { m.RotateAt(r, new PointF(L.Type == "lines" ? px : b.X + b.Width / 2f, L.Type == "lines" ? py : b.Y + b.Height / 2f)); m.TransformPoints(pts); }
            float l = float.MaxValue, t = float.MaxValue, rgt = float.MinValue, bt = float.MinValue;
            foreach (var p in pts) { l = Math.Min(l, p.X); t = Math.Min(t, p.Y); rgt = Math.Max(rgt, p.X); bt = Math.Max(bt, p.Y); }
            b = Ltrb((float)Math.Floor(l), (float)Math.Floor(t), (float)Math.Ceiling(rgt), (float)Math.Ceiling(bt));
        }
        return b;
    }

    // Text layer: the outline of the letters (Inter, the app font), centred on the layer position, already rotated.
    static FontFamily famBold, famReg;
    static FontFamily Family(bool bold) {
        try {
            if (bold) { if (famBold == null) famBold = Th.Semi(10f).FontFamily; return famBold; }
            if (famReg == null) famReg = Th.F(10f, FontStyle.Regular).FontFamily; return famReg;
        } catch (Exception) { return FontFamily.GenericSansSerif; }
    }
    public static GraphicsPath TextPath(CrossLayer L, float cx, float cy) {
        var p = new GraphicsPath();
        float em = Math.Max(4f, L.Size * L.Scale / 100f * 1.36f);   // Size = cap height in px (roughly)
        using (var sf = new StringFormat(StringFormat.GenericTypographic)) p.AddString(L.Text ?? "", Family(L.Bold), (int)FontStyle.Regular, em, new PointF(0, 0), sf);
        RectangleF b = p.GetBounds();
        if (b.Width <= 0 || b.Height <= 0) return p;
        float tx = (float)Math.Round(cx + L.X - (b.X + b.Width / 2f)), ty = (float)Math.Round(cy + L.Y - (b.Y + b.Height / 2f));
        using (var m = new Matrix()) {
            m.Translate(tx, ty);
            int r = NormRot(L.Rotation);
            if (r != 0) m.RotateAt(r, new PointF(cx + L.X, cy + L.Y), MatrixOrder.Append);
            p.Transform(m);
        }
        return p;
    }

    static void Fill(Graphics g, Brush b, RectangleF r, bool round) {
        if (r.Width <= 0 || r.Height <= 0) return;
        if (!round) { g.FillRectangle(b, r); return; }
        using (var p = Th.Round(r, Math.Min(r.Width, r.Height) / 2f)) g.FillPath(b, p);
    }
    static void FillDot(Graphics g, Brush b, RectangleF r, bool round) {
        if (round && r.Width > 2) g.FillEllipse(b, r); else g.FillRectangle(b, r);
    }
    static void Rotate(Graphics g, float x, float y, int deg) { g.TranslateTransform(x, y); g.RotateTransform(deg); g.TranslateTransform(-x, -y); }
    static GraphicsPath Ring(RectangleF box, float outerGrow, float innerInset, bool ellipse) {
        var p = new GraphicsPath(FillMode.Alternate);
        RectangleF o = Inf(box, outerGrow);
        if (ellipse) p.AddEllipse(o); else p.AddRectangle(o);
        if (innerInset >= 0) {
            RectangleF i = Inf(box, -innerInset);
            if (i.Width > 0 && i.Height > 0) { if (ellipse) p.AddEllipse(i); else p.AddRectangle(i); }
        }
        return p;
    }

    // Draws one layer fully opaque (opacity is applied by Render when compositing).
    // Round shapes are anti-aliased by GDI+, which is not exactly mirror-symmetric: they are drawn once into a
    // small bitmap whose top-left quarter is mirrored, so the final pixels are symmetric around the exact centre.
    public static void DrawLayer(Graphics g, CrossLayer L, float cx, float cy) {
        bool mh = false, mv = false; int r = NormRot(L.Rotation);
        switch (L.Type) {
            case "dot": mh = mv = L.Style == "round"; break;
            case "circle": { RectangleF bx; int rr; BoxOf(L, cx, cy, out bx, out rr); mh = mv = rr == 0 || bx.Width == bx.Height; break; }
            case "rect": { RectangleF bx; int rr; BoxOf(L, cx, cy, out bx, out rr); mh = mv = rr != 0 && rr % 45 == 0 && bx.Width == bx.Height; break; }
            case "triangle": case "chevron": { RectangleF bx; int rr; BoxOf(L, cx, cy, out bx, out rr); mh = rr == 0; break; }
            case "arc": {   // an arc centred on an axis (up, down, left, right) is mirrored across that axis
                if (L.Sweep >= 360) { mh = mv = r % 90 == 0; break; }
                if (r % 90 != 0 && L.Width != L.Height) break;
                int a = ((L.Start * 2 + L.Sweep + r * 2) % 360 + 360) % 360;   // twice the centre angle
                if (a == 180) mh = true; else if (a == 0) mv = true;
                break; }
            case "lines": {
                int t = Sc(L.Thickness, L.Scale, 1), ds = Sc(L.DotSize, L.Scale, 1);
                bool sameParity = !L.DotOn || ((t & 1) == (ds & 1));
                bool four = L.ArmLeft && L.ArmRight && L.ArmTop && L.ArmBottom;
                if (L.Style == "round" && r % 90 == 0 && sameParity && L.ArmLeft == L.ArmRight && L.ArmTop == L.ArmBottom) mh = mv = true;
                else if (r % 90 != 0 && r % 45 == 0 && sameParity && four) mh = mv = true;   // X shape
                break; }
        }
        bool fx = (L.OutlineOn || L.ShadowOn) && L.Type != "image";   // outline / shadow made from the drawn pixels
        if (!mh && !mv && !fx) { DrawLayerRaw(g, L, cx, cy, false); return; }
        RectangleF b = Bounds(L, cx, cy);
        Rectangle R = Rectangle.FromLTRB((int)Math.Floor(b.Left) - 1, (int)Math.Floor(b.Top) - 1, (int)Math.Ceiling(b.Right) + 1, (int)Math.Ceiling(b.Bottom) + 1);
        if (R.Width <= 0 || R.Height <= 0 || R.Width > 4096 || R.Height > 4096) { DrawLayerRaw(g, L, cx, cy, L.OutlineOn); return; }
        using (var tmp = new Bitmap(R.Width, R.Height, PixelFormat.Format32bppPArgb)) {
            using (var tg = Graphics.FromImage(tmp)) { tg.Clear(Color.Transparent); Setup(tg); DrawLayerRaw(tg, L, cx - R.X, cy - R.Y, false); }
            if (fx) Effects(tmp, L, r);
            if (mh || mv) Mirror(tmp, mh, mv);
            var im = g.InterpolationMode; g.InterpolationMode = InterpolationMode.NearestNeighbor;
            g.DrawImage(tmp, new Rectangle(R.X, R.Y, R.Width, R.Height), 0, 0, R.Width, R.Height, GraphicsUnit.Pixel);
            g.InterpolationMode = im;
        }
    }
    static void Mirror(Bitmap b, bool h, bool v) {
        int w = b.Width, hh = b.Height;
        var data = b.LockBits(new Rectangle(0, 0, w, hh), ImageLockMode.ReadWrite, PixelFormat.Format32bppPArgb);
        int[] px = new int[w * hh];
        try {
            for (int y = 0; y < hh; y++) Marshal.Copy(new IntPtr(data.Scan0.ToInt64() + (long)y * data.Stride), px, y * w, w);
            if (h) for (int y = 0; y < hh; y++) for (int x = (w + 1) / 2; x < w; x++) px[y * w + x] = px[y * w + (w - 1 - x)];
            if (v) for (int y = (hh + 1) / 2; y < hh; y++) Array.Copy(px, (hh - 1 - y) * w, px, y * w, w);
            for (int y = 0; y < hh; y++) Marshal.Copy(px, y * w, new IntPtr(data.Scan0.ToInt64() + (long)y * data.Stride), w);
        } finally { b.UnlockBits(data); }
    }
    // Soft shadow: blur radius (px) around the outline.
    public const int ShadowBlur = 2;
    // Outline and soft shadow made from the layer's own pixels (drawn without outline into 'b'):
    //   outline = every pixel within OutlineWidth of a visible pixel (alpha >= 16), filled with ONE flat colour at full alpha:
    //             a hard 1-pixel-exact border, no blur, the same for every shape, text included. Axis-aligned straight
    //             shapes use a square neighbourhood (= the old rectangle outline), round / turned ones a round one.
    //   shadow  = that same border shape, box-blurred (ShadowBlur) at 65 % of the outline colour, under the outline.
    // The fill is then put back on top (premultiplied 'over'). Symmetric input gives symmetric output.
    static void Effects(Bitmap b, CrossLayer L, int rot) {
        int w = b.Width, h = b.Height, n = w * h;
        var data = b.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadWrite, PixelFormat.Format32bppPArgb);
        int[] px = new int[n];
        try {
            for (int y = 0; y < h; y++) Marshal.Copy(new IntPtr(data.Scan0.ToInt64() + (long)y * data.Stride), px, y * w, w);
            int ow = Math.Max(1, Math.Min(6, L.OutlineWidth));
            bool square = rot % 90 == 0 && (L.Type == "lines" || L.Type == "line" || L.Type == "rect" || (L.Type == "dot" && L.Style == "rect"));
            bool[] solid = new bool[n];
            for (int i = 0; i < n; i++) solid[i] = ((px[i] >> 24) & 255) >= 16;   // every visible pixel (a faint anti-aliased tip too), so nothing pokes out of the outline
            // dilation by ow (separable for the square case, explicit disc otherwise)
            bool[] grow = new bool[n];
            if (square) {
                bool[] rowp = new bool[n];
                for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
                    bool on = false; for (int k = Math.Max(0, x - ow); k <= Math.Min(w - 1, x + ow) && !on; k++) on = solid[y * w + k];
                    rowp[y * w + x] = on;
                }
                for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
                    bool on = false; for (int k = Math.Max(0, y - ow); k <= Math.Min(h - 1, y + ow) && !on; k++) on = rowp[k * w + x];
                    grow[y * w + x] = on;
                }
            } else {
                int lim = ow * ow + ow;
                for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
                    if (solid[y * w + x]) { grow[y * w + x] = true; continue; }
                    bool on = false;
                    for (int dy = -ow; dy <= ow && !on; dy++) {
                        int yy = y + dy; if (yy < 0 || yy >= h) continue;
                        for (int dx = -ow; dx <= ow; dx++) {
                            int xx = x + dx; if (xx < 0 || xx >= w || dx * dx + dy * dy > lim) continue;
                            if (solid[yy * w + xx]) { on = true; break; }
                        }
                    }
                    grow[y * w + x] = on;
                }
            }
            Color oc = Color.FromArgb(255, L.OutlineColor);
            int ocR = oc.R, ocG = oc.G, ocB = oc.B;
            float[] shadow = null;
            if (L.ShadowOn) {
                // box blur of the grown shape (two separable passes)
                float[] a = new float[n], t2 = new float[n]; int rb = ShadowBlur; float k = 1f / (2 * rb + 1);
                for (int i = 0; i < n; i++) a[i] = grow[i] ? 1f : 0f;
                for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { float s = 0; for (int d = -rb; d <= rb; d++) { int xx = x + d; if (xx >= 0 && xx < w) s += a[y * w + xx]; } t2[y * w + x] = s * k; }
                for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { float s = 0; for (int d = -rb; d <= rb; d++) { int yy = y + d; if (yy >= 0 && yy < h) s += t2[yy * w + x]; } a[y * w + x] = s * k; }
                shadow = a;
            }
            for (int i = 0; i < n; i++) {
                // under-layer: soft shadow, then the hard outline
                int ua = 0, ur = 0, ug = 0, ubl = 0;
                if (shadow != null && shadow[i] > 0.001f) { ua = (int)Math.Round(shadow[i] * 0.65f * 255f); ur = ocR * ua / 255; ug = ocG * ua / 255; ubl = ocB * ua / 255; }
                if (L.OutlineOn && grow[i]) { ua = 255; ur = ocR; ug = ocG; ubl = ocB; }
                if (ua == 0) continue;
                int p = px[i], fa = (p >> 24) & 255;
                if (fa >= 255) continue;
                int inv = 255 - fa;
                int na = fa + ua * inv / 255, nr = ((p >> 16) & 255) + ur * inv / 255, ng = ((p >> 8) & 255) + ug * inv / 255, nb = (p & 255) + ubl * inv / 255;
                px[i] = (Math.Min(255, na) << 24) | (Math.Min(255, nr) << 16) | (Math.Min(255, ng) << 8) | Math.Min(255, nb);
            }
            for (int y = 0; y < h; y++) Marshal.Copy(px, y * w, new IntPtr(data.Scan0.ToInt64() + (long)y * data.Stride), w);
        } finally { b.UnlockBits(data); }
    }
    static void DrawLayerRaw(Graphics g, CrossLayer L, float cx, float cy, bool outline) {
        Color col = Color.FromArgb(255, L.Color), oc = Color.FromArgb(255, L.OutlineColor);
        bool ol = outline && L.OutlineOn; int ow = L.OutlineWidth, r = NormRot(L.Rotation);
        GraphicsState st = null;
        switch (L.Type) {
            case "lines": {
                float ex, ey; bool tr; var rects = LineRects(L, cx, cy, out ex, out ey, out tr);
                bool round = L.Style == "round";
                RectangleF dot = L.DotOn ? DotRect(L.DotSize, L.Scale, cx + L.X, cy + L.Y) : RectangleF.Empty;
                if (tr) { st = g.Save(); Rotate(g, ex, ey, r); }
                if (ol) using (var b = new SolidBrush(oc)) { foreach (var q in rects) Fill(g, b, Inf(q, ow), round); if (L.DotOn) FillDot(g, b, Inf(dot, ow), round); }
                using (var b = new SolidBrush(col)) { foreach (var q in rects) Fill(g, b, q, round); if (L.DotOn) FillDot(g, b, dot, round); }
                break; }
            case "dot": {
                RectangleF d = DotRect(L.Size, L.Scale, cx + L.X, cy + L.Y); bool round = L.Style == "round";
                if (!round && r % 90 != 0) { st = g.Save(); Rotate(g, d.X + d.Width / 2f, d.Y + d.Height / 2f, r); }
                if (ol) using (var b = new SolidBrush(oc)) FillDot(g, b, Inf(d, ow), round);
                using (var b = new SolidBrush(col)) FillDot(g, b, d, round);
                break; }
            case "circle": case "rect": {
                RectangleF box; int rr; BoxOf(L, cx, cy, out box, out rr);
                int t = Sc(L.Thickness, L.Scale, 1); bool ell = L.Type == "circle";
                bool solid = L.Filled || t * 2 >= Math.Min(box.Width, box.Height);
                if (rr != 0) { st = g.Save(); Rotate(g, box.X + box.Width / 2f, box.Y + box.Height / 2f, rr); }
                if (ol) using (var p = Ring(box, ow, solid ? -1 : t + ow, ell)) using (var b = new SolidBrush(oc)) g.FillPath(b, p);
                using (var p = Ring(box, 0, solid ? -1 : t, ell)) using (var b = new SolidBrush(col)) g.FillPath(b, p);
                break; }
            case "line": {
                RectangleF box; int rr; BoxOf(L, cx, cy, out box, out rr); bool round = L.Style == "round";
                if (rr != 0) { st = g.Save(); Rotate(g, box.X + box.Width / 2f, box.Y + box.Height / 2f, rr); }
                if (ol) using (var b = new SolidBrush(oc)) Fill(g, b, Inf(box, ow), round);
                using (var b = new SolidBrush(col)) Fill(g, b, box, round);
                break; }
            case "arc": {
                RectangleF box; int rr; BoxOf(L, cx, cy, out box, out rr);
                int t = Sc(L.Thickness, L.Scale, 1); bool round = L.Style == "round";
                RectangleF e = Inf(box, -t / 2f); if (e.Width <= 0 || e.Height <= 0) break;
                if (rr != 0) { st = g.Save(); Rotate(g, box.X + box.Width / 2f, box.Y + box.Height / 2f, rr); }
                float rad = Math.Max(1f, Math.Min(e.Width, e.Height) / 2f);
                if (ol) {
                    float ext = L.Sweep >= 360 ? 0 : (float)(ow / rad * 180.0 / Math.PI);
                    using (var pen = new Pen(oc, t + 2 * ow)) {
                        pen.StartCap = pen.EndCap = round ? LineCap.Round : LineCap.Flat;
                        if (L.Sweep >= 360) g.DrawEllipse(pen, e); else g.DrawArc(pen, e, L.Start - ext, L.Sweep + 2 * ext);
                    }
                }
                using (var pen = new Pen(col, t)) {
                    pen.StartCap = pen.EndCap = round ? LineCap.Round : LineCap.Flat;
                    if (L.Sweep >= 360) g.DrawEllipse(pen, e); else g.DrawArc(pen, e, L.Start, L.Sweep);
                }
                break; }
            case "chevron": {
                RectangleF box; int rr; BoxOf(L, cx, cy, out box, out rr);
                int t = Sc(L.Thickness, L.Scale, 1); bool round = L.Style == "round";
                float h = t / 2f; float mx = box.X + box.Width / 2f;
                var pts = new PointF[] { new PointF(box.Left + h, box.Bottom - h), new PointF(mx, box.Top + h), new PointF(box.Right - h, box.Bottom - h) };
                if (rr != 0) { st = g.Save(); Rotate(g, box.X + box.Width / 2f, box.Y + box.Height / 2f, rr); }
                for (int pass = ol ? 0 : 1; pass < 2; pass++)
                    using (var pen = new Pen(pass == 0 ? oc : col, pass == 0 ? t + 2 * ow : t)) {
                        pen.StartCap = pen.EndCap = round ? LineCap.Round : LineCap.Square;
                        pen.LineJoin = round ? LineJoin.Round : LineJoin.MiterClipped; pen.MiterLimit = 2f;
                        g.DrawLines(pen, pts);
                    }
                break; }
            case "text": {
                using (var p = TextPath(L, cx, cy)) {
                    if (ol) using (var pen = new Pen(oc, ow * 2f)) { pen.LineJoin = LineJoin.Round; g.DrawPath(pen, p); }
                    using (var b = new SolidBrush(col)) g.FillPath(b, p);
                }
                break; }
            case "triangle": {
                RectangleF box; int rr; BoxOf(L, cx, cy, out box, out rr);
                int t = Sc(L.Thickness, L.Scale, 1); double rho = TriRho(box);
                if (rr != 0) { st = g.Save(); Rotate(g, box.X + box.Width / 2f, box.Y + box.Height / 2f, rr); }
                bool solid = L.Filled || t >= rho;
                if (ol) using (var p = new GraphicsPath(FillMode.Alternate)) using (var b = new SolidBrush(oc)) {
                    p.AddPolygon(Tri(box, (rho + ow) / rho));
                    if (!solid && rho - t - ow > 0.5) p.AddPolygon(Tri(box, (rho - t - ow) / rho));
                    g.FillPath(b, p);
                }
                using (var p = new GraphicsPath(FillMode.Alternate)) using (var b = new SolidBrush(col)) {
                    p.AddPolygon(Tri(box, 1));
                    if (!solid) p.AddPolygon(Tri(box, (rho - t) / rho));
                    g.FillPath(b, p);
                }
                break; }
            case "image": {
                RectangleF box; Bitmap img;
                if (!ImageBox(L, cx, cy, out box, out img)) break;
                if (r != 0) { st = g.Save(); Rotate(g, box.X + box.Width / 2f, box.Y + box.Height / 2f, r); }
                var im = g.InterpolationMode;
                g.InterpolationMode = (box.Width == img.Width && box.Height == img.Height) ? InterpolationMode.NearestNeighbor : InterpolationMode.HighQualityBicubic;
                g.DrawImage(img, new Rectangle((int)box.X, (int)box.Y, (int)box.Width, (int)box.Height), 0, 0, img.Width, img.Height, GraphicsUnit.Pixel);
                g.InterpolationMode = im;
                break; }
        }
        if (st != null) g.Restore(st);
    }

    static void Setup(Graphics g) {
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.PixelOffsetMode = PixelOffsetMode.Half;     // pixel i covers [i, i+1]: whole-pixel rectangles stay crisp
        g.CompositingQuality = CompositingQuality.HighQuality;
        g.InterpolationMode = InterpolationMode.NearestNeighbor;
    }

    // The renderer: a w x h premultiplied bitmap, crosshair origin at (cx, cy).
    // A layer and its copies around the centre. 2 or 4 copies are made by turning the drawn pixels (exact quarter /
    // half turns around the crosshair centre), so the result is pixel-symmetric; 3 copies are drawn turned.
    // The turns are done on the raw premultiplied pixels and merged with a per-channel max (order-free), then drawn
    // once: GDI+ RotateFlip + a DrawImage per copy re-rounded the anti-aliased edges (alpha off by 1 on the turned
    // copies), which broke the mirror symmetry of 'Arcs' / arc x4.
    static void TurnCopies(Bitmap b, int n) {
        int w = b.Width, h = b.Height;
        if (n != 2 && (n != 4 || w != h)) return;
        var data = b.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadWrite, PixelFormat.Format32bppPArgb);
        int[] src = new int[w * h];
        try {
            for (int y = 0; y < h; y++) Marshal.Copy(new IntPtr(data.Scan0.ToInt64() + (long)y * data.Stride), src, y * w, w);
            int[] dst = (int[])src.Clone();
            for (int k = 1; k < n; k++) {
                int q = n == 2 ? 2 : k;   // quarter turns, clockwise
                for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
                    int s = q == 2 ? src[(h - 1 - y) * w + (w - 1 - x)] : q == 1 ? src[(w - 1 - x) * w + y] : src[x * w + (w - 1 - y)];
                    if (s == 0) continue;
                    int d = dst[y * w + x], m = 0;
                    for (int sh = 0; sh < 32; sh += 8) m |= Math.Max((d >> sh) & 255, (s >> sh) & 255) << sh;
                    dst[y * w + x] = m;
                }
            }
            for (int y = 0; y < h; y++) Marshal.Copy(dst, y * w, new IntPtr(data.Scan0.ToInt64() + (long)y * data.Stride), w);
        } finally { b.UnlockBits(data); }
    }
    static void DrawCopies(Graphics g, CrossLayer L, float cx, float cy) {
        int n = L.Copies;
        if (n <= 1) { DrawLayer(g, L, cx, cy); return; }
        var b = L.Clone(); b.Copies = 1;
        float fx = cx - (float)Math.Floor(cx), fy = cy - (float)Math.Floor(cy);
        bool hx = Math.Abs(fx - 0.5f) < 0.01f, hy = Math.Abs(fy - 0.5f) < 0.01f;
        bool grid = (hx || fx < 0.01f) && (hy || fy < 0.01f);
        RectangleF bb = Bounds(b, 0, 0);
        // Turn around the pixel point the shape itself snaps to (Snap: an even-sized shape sits on a pixel corner, an
        // odd one on a pixel centre). On a half-pixel crosshair centre (odd screen) an even shape is drawn 0.5 px
        // right / below, like every other layer; turning around the exact centre instead put each copy 1 px off its
        // mirror image.
        float rx = cx, ry = cy;
        if (grid && n != 3) {
            rx = Snap(cx, ((int)Math.Round(bb.Width)) & 1); ry = Snap(cy, ((int)Math.Round(bb.Height)) & 1);
            hx = Math.Abs(rx - (float)Math.Floor(rx) - 0.5f) < 0.01f; hy = Math.Abs(ry - (float)Math.Floor(ry) - 0.5f) < 0.01f;
        }
        if (!grid || n == 3 || (n == 4 && hx != hy)) { DrawLayer(g, b, cx, cy); for (int k = 1; k < n; k++) DrawLayer(g, CrossDoc.Turned(L, k * 360.0 / n), cx, cy); return; }
        int e = (int)Math.Ceiling(Math.Max(Math.Max(-bb.Left, bb.Right), Math.Max(-bb.Top, bb.Bottom))) + 2;
        if (e > 2048) { DrawLayer(g, b, cx, cy); return; }
        int sx = hx ? 2 * e + 1 : 2 * e, sy = hy ? 2 * e + 1 : 2 * e;
        int ox = (int)Math.Round(rx - sx / 2f), oy = (int)Math.Round(ry - sy / 2f);
        using (var tmp = new Bitmap(sx, sy, PixelFormat.Format32bppPArgb)) {
            using (var tg = Graphics.FromImage(tmp)) { tg.Clear(Color.Transparent); Setup(tg); DrawLayer(tg, b, cx - ox, cy - oy); }
            TurnCopies(tmp, n);
            var im = g.InterpolationMode; var pm = g.PixelOffsetMode;
            g.InterpolationMode = InterpolationMode.NearestNeighbor; g.PixelOffsetMode = PixelOffsetMode.Half;
            g.DrawImage(tmp, new Rectangle(ox, oy, sx, sy), 0, 0, sx, sy, GraphicsUnit.Pixel);   // all copies in one pass
            g.InterpolationMode = im; g.PixelOffsetMode = pm;
        }
    }
    public static Bitmap Render(CrossDoc d, int w, int h, float cx, float cy) {
        var bmp = new Bitmap(Math.Max(1, w), Math.Max(1, h), PixelFormat.Format32bppPArgb);
        using (var g = Graphics.FromImage(bmp)) {
            g.Clear(Color.Transparent); Setup(g);
            if (d == null) return bmp;
            foreach (var L in (d.Mode == 0 ? d.Layers : d.Active())) {
                if (!L.Visible || L.Opacity <= 0) continue;
                if (L.Opacity >= 100) { DrawCopies(g, L, cx, cy); continue; }
                using (var tmp = new Bitmap(bmp.Width, bmp.Height, PixelFormat.Format32bppPArgb)) {
                    using (var tg = Graphics.FromImage(tmp)) { tg.Clear(Color.Transparent); Setup(tg); DrawCopies(tg, L, cx, cy); }
                    var cm = new ColorMatrix(); cm.Matrix33 = L.Opacity / 100f;
                    using (var ia = new ImageAttributes()) {
                        ia.SetColorMatrix(cm);
                        g.DrawImage(tmp, new Rectangle(0, 0, bmp.Width, bmp.Height), 0, 0, bmp.Width, bmp.Height, GraphicsUnit.Pixel, ia);
                    }
                }
            }
        }
        return bmp;
    }
}

// Pixel diagnostics used by the automated tests (bounding box, mirror symmetry, crispness).
public static class CrossDiag {
    // Returns "minX,minY,maxX,maxY,symH,symV,crisp" (sym/crisp as 1/0), or "empty".
    public static string Analyze(Bitmap b) {
        int w = b.Width, h = b.Height;
        var data = b.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        int[] px = new int[w * h];
        try { for (int y = 0; y < h; y++) Marshal.Copy(new IntPtr(data.Scan0.ToInt64() + (long)y * data.Stride), px, y * w, w); }
        finally { b.UnlockBits(data); }
        int x0 = w, y0 = h, x1 = -1, y1 = -1; bool crisp = true;
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
            int a = (px[y * w + x] >> 24) & 255;
            if (a == 0) continue;
            if (a != 255) crisp = false;
            if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y;
        }
        if (x1 < 0) return "empty";
        bool sh = true, sv = true;
        for (int y = y0; y <= y1; y++) for (int x = x0; x <= x1; x++) {
            int v = px[y * w + x];
            if (v != px[y * w + (x0 + x1 - x)]) sh = false;
            if (v != px[(y0 + y1 - y) * w + x]) sv = false;
        }
        return x0 + "," + y0 + "," + x1 + "," + y1 + "," + (sh ? 1 : 0) + "," + (sv ? 1 : 0) + "," + (crisp ? 1 : 0);
    }
}

// ---------------------------------------------------------------- UI kit
public static class SK {
    static Font fs, fb, fc, ft, fbb, fsub;
    static Font fti; public static Font Tiny { get { if (fti == null) fti = Th.F(7.5f, FontStyle.Regular); return fti; } }
    public static Font Small { get { if (fs == null) fs = Th.F(8.25f, FontStyle.Regular); return fs; } }
    public static Font Body { get { if (fb == null) fb = Th.F(9f, FontStyle.Regular); return fb; } }
    public static Font BodyB { get { if (fbb == null) fbb = Th.Semi(9f); return fbb; } }
    public static Font Cap { get { if (fc == null) fc = Th.H(9f); return fc; } }
    public static Font Title { get { if (ft == null) ft = Th.H(20f); return ft; } }
    public static Font Sub { get { if (fsub == null) fsub = Th.F(9.5f, FontStyle.Regular); return fsub; } }
    public static Color OnAccent() { double l = (0.299 * Th.Accent.R + 0.587 * Th.Accent.G + 0.114 * Th.Accent.B) / 255.0; return l > 0.6 ? Th.Bg : Color.White; }
    public static Color CanvasBg { get { return Th.Mix(Th.Bg, Color.Black, 0.45f); } }
    public static void Text(Graphics g, string s, Font f, Color c, RectangleF r, StringAlignment h) {
        using (var sf = new StringFormat()) using (var b = new SolidBrush(c)) {
            sf.Alignment = h; sf.LineAlignment = StringAlignment.Center; sf.FormatFlags = StringFormatFlags.NoWrap; sf.Trimming = StringTrimming.EllipsisCharacter;
            g.DrawString(s ?? "", f, b, r, sf);
        }
    }
    public static void Box(Graphics g, RectangleF r, float rad, Color fill, Color line) {
        using (var p = Th.Round(r, rad)) {
            if (fill.A > 0) using (var b = new SolidBrush(fill)) g.FillPath(b, p);
            if (line.A > 0) using (var pen = new Pen(line)) g.DrawPath(pen, p);
        }
    }
    // Short message on a dark pill (readable on any preview background).
    public static void Pill(Graphics g, string s, float cx, float cy) {
        float w = g.MeasureString(s, Small).Width + 22;
        var r = new RectangleF(cx - w / 2f, cy - 13, w, 26);
        Box(g, r, 8, Color.FromArgb(235, Th.Card2), Th.Line);
        Text(g, s, Small, Th.Text, r, StringAlignment.Center);
    }
    public static string Hex(Color c) { return c.R.ToString("X2") + c.G.ToString("X2") + c.B.ToString("X2"); }
    public static Control Focused() { IntPtr h = GetFocus(); return h == IntPtr.Zero ? null : Control.FromHandle(h); }
    [DllImport("user32.dll")] static extern IntPtr GetFocus();
}

public class SCtl : Control {
    public SCtl() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        Font = SK.Body;
    }
}

public static class Glyph {
    static void L(Graphics g, Pen p, float a, float b, float c, float d) { g.DrawLine(p, a, b, c, d); }
    public static void Draw(Graphics g, string n, RectangleF r, Color c) {
        float cx = r.X + r.Width / 2f, cy = r.Y + r.Height / 2f, s = Math.Min(r.Width, r.Height) / 16f;
        var sm = g.SmoothingMode; g.SmoothingMode = SmoothingMode.AntiAlias;
        var st = g.Save();
        if (n == "redo") { g.TranslateTransform(2 * cx, 0); g.ScaleTransform(-1, 1); n = "undo"; }
        using (var p = new Pen(c, 1.4f)) using (var b = new SolidBrush(c)) {
            p.StartCap = LineCap.Round; p.EndCap = LineCap.Round; p.LineJoin = LineJoin.Round;
            switch (n) {
                case "lines": L(g, p, cx, cy - 7 * s, cx, cy - 2.5f * s); L(g, p, cx, cy + 2.5f * s, cx, cy + 7 * s); L(g, p, cx - 7 * s, cy, cx - 2.5f * s, cy); L(g, p, cx + 2.5f * s, cy, cx + 7 * s, cy); break;
                case "dot": g.FillEllipse(b, cx - 2.5f * s, cy - 2.5f * s, 5 * s, 5 * s); break;
                case "circle": g.DrawEllipse(p, cx - 6 * s, cy - 6 * s, 12 * s, 12 * s); break;
                case "rect": g.DrawRectangle(p, cx - 5.5f * s, cy - 5.5f * s, 11 * s, 11 * s); break;
                case "triangle": g.DrawPolygon(p, new PointF[] { new PointF(cx, cy - 6 * s), new PointF(cx + 6.5f * s, cy + 5 * s), new PointF(cx - 6.5f * s, cy + 5 * s) }); break;
                case "line": L(g, p, cx - 6.5f * s, cy + 4.5f * s, cx + 6.5f * s, cy - 4.5f * s); break;
                case "arc": g.DrawArc(p, cx - 6 * s, cy - 4 * s, 12 * s, 12 * s, 200, 140); g.FillEllipse(b, cx - 1.2f * s, cy + 3 * s, 2.4f * s, 2.4f * s); break;
                case "chevron": g.DrawLines(p, new PointF[] { new PointF(cx - 6 * s, cy + 3.5f * s), new PointF(cx, cy - 3.5f * s), new PointF(cx + 6 * s, cy + 3.5f * s) }); break;
                case "text":
                    L(g, p, cx - 5.5f * s, cy - 5.5f * s, cx + 5.5f * s, cy - 5.5f * s); L(g, p, cx, cy - 5.5f * s, cx, cy + 6 * s);
                    L(g, p, cx - 2.5f * s, cy + 6 * s, cx + 2.5f * s, cy + 6 * s); break;
                case "mirror":
                    g.DrawArc(p, cx - 6 * s, cy - 6 * s, 12 * s, 12 * s, 20, 140); g.DrawArc(p, cx - 6 * s, cy - 6 * s, 12 * s, 12 * s, 200, 140);
                    g.FillEllipse(b, cx - 1.5f * s, cy - 1.5f * s, 3 * s, 3 * s); break;
                case "pad":
                    using (var path = Th.Round(new RectangleF(cx - 7 * s, cy - 4 * s, 14 * s, 9 * s), 4 * s)) g.DrawPath(p, path);
                    L(g, p, cx - 4.5f * s, cy + 0.5f * s, cx - 1.5f * s, cy + 0.5f * s); L(g, p, cx - 3 * s, cy - 1 * s, cx - 3 * s, cy + 2 * s);
                    g.FillEllipse(b, cx + 2.5f * s, cy - 1 * s, 2.4f * s, 2.4f * s); break;
                case "bolt": g.DrawLines(p, new PointF[] { new PointF(cx + 1.5f * s, cy - 7 * s), new PointF(cx - 3.5f * s, cy + 1 * s), new PointF(cx + 0.5f * s, cy + 1 * s), new PointF(cx - 1.5f * s, cy + 7 * s), new PointF(cx + 3.5f * s, cy - 1 * s), new PointF(cx - 0.5f * s, cy - 1 * s), new PointF(cx + 1.5f * s, cy - 7 * s) }); break;
                case "image":
                    g.DrawRectangle(p, cx - 6.5f * s, cy - 5 * s, 13 * s, 10 * s);
                    g.DrawLines(p, new PointF[] { new PointF(cx - 6 * s, cy + 4 * s), new PointF(cx - 2 * s, cy), new PointF(cx + 1 * s, cy + 3 * s), new PointF(cx + 3 * s, cy + 1 * s), new PointF(cx + 6 * s, cy + 4 * s) });
                    g.FillEllipse(b, cx + 1.5f * s, cy - 3.5f * s, 2.4f * s, 2.4f * s); break;
                case "eye": case "eyeoff":
                    using (var path = new GraphicsPath()) {
                        path.AddBezier(cx - 7 * s, cy, cx - 3 * s, cy - 5 * s, cx + 3 * s, cy - 5 * s, cx + 7 * s, cy);
                        path.AddBezier(cx + 7 * s, cy, cx + 3 * s, cy + 5 * s, cx - 3 * s, cy + 5 * s, cx - 7 * s, cy);
                        g.DrawPath(p, path);
                    }
                    g.FillEllipse(b, cx - 2 * s, cy - 2 * s, 4 * s, 4 * s);
                    if (n == "eyeoff") L(g, p, cx - 6 * s, cy + 5 * s, cx + 6 * s, cy - 5 * s);
                    break;
                case "up": L(g, p, cx, cy + 5 * s, cx, cy - 5 * s); L(g, p, cx - 4 * s, cy - 1 * s, cx, cy - 5 * s); L(g, p, cx + 4 * s, cy - 1 * s, cx, cy - 5 * s); break;
                case "down": L(g, p, cx, cy - 5 * s, cx, cy + 5 * s); L(g, p, cx - 4 * s, cy + 1 * s, cx, cy + 5 * s); L(g, p, cx + 4 * s, cy + 1 * s, cx, cy + 5 * s); break;
                case "dup": case "copy": g.DrawRectangle(p, cx - 6 * s, cy - 6 * s, 8 * s, 8 * s); g.DrawRectangle(p, cx - 2 * s, cy - 2 * s, 8 * s, 8 * s); break;
                case "paste":
                    g.DrawRectangle(p, cx - 5 * s, cy - 5 * s, 10 * s, 12 * s);
                    g.DrawRectangle(p, cx - 2.5f * s, cy - 7 * s, 5 * s, 3 * s);
                    L(g, p, cx - 2.5f * s, cy, cx + 2.5f * s, cy); L(g, p, cx - 2.5f * s, cy + 3 * s, cx + 1.5f * s, cy + 3 * s); break;
                case "export": case "import":
                    g.DrawLines(p, new PointF[] { new PointF(cx - 6 * s, cy + 1 * s), new PointF(cx - 6 * s, cy + 6 * s), new PointF(cx + 6 * s, cy + 6 * s), new PointF(cx + 6 * s, cy + 1 * s) });
                    L(g, p, cx, cy - 6 * s, cx, cy + 3 * s);
                    if (n == "export") { L(g, p, cx - 3.5f * s, cy - 2.5f * s, cx, cy - 6 * s); L(g, p, cx + 3.5f * s, cy - 2.5f * s, cx, cy - 6 * s); }
                    else { L(g, p, cx - 3.5f * s, cy - 0.5f * s, cx, cy + 3 * s); L(g, p, cx + 3.5f * s, cy - 0.5f * s, cx, cy + 3 * s); }
                    break;
                case "trash":
                    L(g, p, cx - 6 * s, cy - 4 * s, cx + 6 * s, cy - 4 * s); L(g, p, cx - 2 * s, cy - 6 * s, cx + 2 * s, cy - 6 * s);
                    g.DrawLines(p, new PointF[] { new PointF(cx - 4.5f * s, cy - 4 * s), new PointF(cx - 3.5f * s, cy + 6 * s), new PointF(cx + 3.5f * s, cy + 6 * s), new PointF(cx + 4.5f * s, cy - 4 * s) }); break;
                case "undo":
                    g.DrawArc(p, cx - 5 * s, cy - 4 * s, 11 * s, 10 * s, 190, 250);
                    L(g, p, cx - 5.4f * s, cy + 0.2f * s, cx - 7.4f * s, cy - 3 * s); L(g, p, cx - 5.4f * s, cy + 0.2f * s, cx - 1.8f * s, cy - 1.2f * s); break;
                case "plus": L(g, p, cx - 5 * s, cy, cx + 5 * s, cy); L(g, p, cx, cy - 5 * s, cx, cy + 5 * s); break;
                case "reset":
                    g.DrawArc(p, cx - 5.5f * s, cy - 5.5f * s, 11 * s, 11 * s, -60, 300);
                    L(g, p, cx + 2.75f * s, cy - 4.76f * s, cx + 3.2f * s, cy - 8.4f * s); L(g, p, cx + 2.75f * s, cy - 4.76f * s, cx + 6.3f * s, cy - 4.2f * s); break;
                case "minus": L(g, p, cx - 5 * s, cy, cx + 5 * s, cy); break;
                case "x": L(g, p, cx - 4.5f * s, cy - 4.5f * s, cx + 4.5f * s, cy + 4.5f * s); L(g, p, cx + 4.5f * s, cy - 4.5f * s, cx - 4.5f * s, cy + 4.5f * s); break;
                case "pencil":
                    g.DrawPolygon(p, new PointF[] { new PointF(cx + 3 * s, cy - 6 * s), new PointF(cx + 6 * s, cy - 3 * s), new PointF(cx - 3 * s, cy + 6 * s), new PointF(cx - 6.5f * s, cy + 6.5f * s), new PointF(cx - 6 * s, cy + 3 * s) });
                    L(g, p, cx + 1 * s, cy - 4 * s, cx + 4 * s, cy - 1 * s); break;
                case "more": g.FillEllipse(b, cx - 6.5f * s, cy - 1.4f * s, 2.8f * s, 2.8f * s); g.FillEllipse(b, cx - 1.4f * s, cy - 1.4f * s, 2.8f * s, 2.8f * s); g.FillEllipse(b, cx + 3.7f * s, cy - 1.4f * s, 2.8f * s, 2.8f * s); break;
                case "save": g.DrawRectangle(p, cx - 6 * s, cy - 6 * s, 12 * s, 12 * s); g.DrawRectangle(p, cx - 3 * s, cy - 6 * s, 6 * s, 4 * s); g.DrawRectangle(p, cx - 3.5f * s, cy + 1 * s, 7 * s, 5 * s); break;
                case "chevdown": g.DrawLines(p, new PointF[] { new PointF(cx - 4 * s, cy - 2 * s), new PointF(cx, cy + 2 * s), new PointF(cx + 4 * s, cy - 2 * s) }); break;
                case "chevright": g.DrawLines(p, new PointF[] { new PointF(cx - 2 * s, cy - 4 * s), new PointF(cx + 2 * s, cy), new PointF(cx - 2 * s, cy + 4 * s) }); break;
            }
        }
        g.Restore(st); g.SmoothingMode = sm;
    }
}

// Preview background: the user's screen (ScreenPic), else a flat dark colour. The drawn backgrounds are gone.
public static class CrossBg {
    public static readonly string[] Names = { "Take a new picture" }; // i18n: keys
    static Bitmap grass;
    public static bool IsLight(int i) { return ScreenPic.IsLight; }
    public static void Fill(Graphics g, Rectangle r, int i) { Fill(g, r, i, 1f); }
    public static void Fill(Graphics g, Rectangle r, int i, float zoom) {
        if (r.Width <= 0 || r.Height <= 0) return;
        if (ScreenPic.Fill(g, r, zoom)) return;
        var sm = g.SmoothingMode; g.SmoothingMode = SmoothingMode.None;
        using (var b = new SolidBrush(Color.FromArgb(17, 17, 21))) g.FillRectangle(b, r);
        g.SmoothingMode = sm;
    }    static Bitmap Grass() {
        if (grass != null) return grass;
        var rnd = new Random(11); const int n = 96;
        var bm = new Bitmap(n, n, PixelFormat.Format32bppArgb);
        for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) { int v = rnd.Next(-12, 13); bm.SetPixel(x, y, Color.FromArgb(70 + v / 2, 118 + v, 52 + v / 3)); }
        for (int k = 0; k < 260; k++) {
            int x = rnd.Next(n), y = rnd.Next(n), len = 2 + rnd.Next(4); bool hi = rnd.Next(3) > 0;
            Color c = hi ? Color.FromArgb(104, 156, 74) : Color.FromArgb(46, 86, 38);
            for (int j = 0; j < len; j++) bm.SetPixel(x, (y - j + n) % n, c);
        }
        grass = bm; return bm;
    }
    public static Color Grid(int i, int a) { return IsLight(i) ? Color.FromArgb(Math.Min(255, a + 8), 0, 0, 0) : Color.FromArgb(a, 255, 255, 255); }
    // A crosshair drawn pixel-exact in a rounded box, at the largest whole zoom that fits (at most maxZoom).
    public static void Thumb(Graphics g, CrossDoc d, Rectangle box, int bg, int maxZoom, float radius) {
        if (box.Width < 4 || box.Height < 4) return;
        var st = g.Save();
        using (var clip = Th.Round(new RectangleF(box.X, box.Y, box.Width, box.Height), radius)) {
            g.SetClip(clip, CombineMode.Intersect);
            Fill(g, box, bg);
            int ext = Math.Max(1, d.Extent());
            int z = Math.Max(1, Math.Min(maxZoom, (Math.Min(box.Width, box.Height) - 6) / (2 * ext + 2)));
            int w = (box.Width / z + 4) & ~1, h = (box.Height / z + 4) & ~1;
            int cx = box.X + box.Width / 2, cy = box.Y + box.Height / 2;
            using (var bmp = CrossRender.Render(d, w, h, w / 2, h / 2)) {
                g.InterpolationMode = InterpolationMode.NearestNeighbor; g.PixelOffsetMode = PixelOffsetMode.Half;
                g.DrawImage(bmp, new Rectangle(cx - w * z / 2, cy - h * z / 2, w * z, h * z), 0, 0, w, h, GraphicsUnit.Pixel);
            }
        }
        g.Restore(st);
    }
}

// Card with a hairline border and an optional small caption.
public class SCard : SCtl {
    public string Title;
    public SCard(string title) { Title = title; BackColor = Th.Card; }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        SK.Box(g, new RectangleF(0.5f, 0.5f, Width - 1, Height - 1), 12, Th.Card, Th.Line);
        if (!string.IsNullOrEmpty(Title)) SK.Text(g, Title, SK.Cap, Th.Muted, new RectangleF(16, 8, Width - 32, 28), StringAlignment.Near);
    }
}

public class TText : SCtl {
    public Color Tone = Th.Muted; public bool Wrap; public StringAlignment Align = StringAlignment.Near;
    protected override void OnTextChanged(EventArgs e) { Invalidate(); base.OnTextChanged(e); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        if (!Wrap) { SK.Text(g, Text, Font, Tone, new RectangleF(0, 0, Width, Height), Align); return; }
        using (var b = new SolidBrush(Tone)) g.DrawString(Text, Font, b, new RectangleF(0, 0, Width, Height));
    }
}

// Small caption above a group of controls, with an optional muted note on the right.
public class Caption : SCtl {
    public string Note = "";
    public Caption(string t) { Text = t; Size = new Size(260, 20); }
    protected override void OnTextChanged(EventArgs e) { Invalidate(); base.OnTextChanged(e); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        float tw = g.MeasureString(Text, SK.Cap).Width + 8;
        SK.Text(g, Text, SK.Cap, Th.Mix(Th.Muted, Th.Text, 0.25f), new RectangleF(0, 0, Width, Height), StringAlignment.Near);
        if (!string.IsNullOrEmpty(Note)) SK.Text(g, Note, SK.Small, Th.Muted, new RectangleF(tw, 0, Math.Max(10, Width - tw), Height), StringAlignment.Far);
    }
}

public class IconBtn : SCtl {
    public string Icon; public bool Bordered = true; bool over, down;
    public IconBtn(string icon) { Icon = icon; Size = new Size(32, 32); Cursor = Cursors.Hand; }
    protected override void OnMouseEnter(EventArgs e) { over = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { over = false; down = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) { down = true; Fx.Pressed(this); Invalidate(); base.OnMouseDown(e); }
    protected override void OnMouseUp(MouseEventArgs e) { down = false; Invalidate(); base.OnMouseUp(e); }
    protected override void OnEnabledChanged(EventArgs e) { Invalidate(); Cursor = Enabled ? Cursors.Hand : Cursors.Default; base.OnEnabledChanged(e); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Color bg = Th.BgOf(this); Th.Back(g, this);
        var r = new RectangleF(0.5f, 0.5f, Width - 1, Height - 1);
        Color fill = Bordered ? Th.Card2 : bg;
        if (Enabled && over) fill = Th.Mix(Bordered ? Th.Card2 : bg, Th.Text, down ? 0.10f : 0.06f);
        SK.Box(g, r, 8, fill, Bordered ? (over && Enabled ? Th.Mix(Th.Line, Th.Text, 0.2f) : Th.Line) : Color.Transparent);
        Color c = !Enabled ? Th.Mix(Th.Muted, bg, 0.5f) : (over ? Th.Text : Th.Mix(Th.Muted, Th.Text, 0.45f));
        Glyph.Draw(g, Icon, new RectangleF(Width / 2f - 8, Height / 2f - 8, 16, 16), c);
    }
}

// Hand-drawn numeric stepper: drag the label to scrub, click the value to type, arrows / wheel when focused.
public class TNumber : SCtl {
    int min, max = 100, val; public int Step = 1, Decimals;
    public string Label = "", Suffix = "", Icon;
    public int Gesture; int lastWheel, lastKey;
    bool over, scrub, moved; int downX, downVal, hot; TextBox ed; Timer rep = new Timer(); int repDir, repN;
    public event EventHandler ValueChanged;
    public TNumber() {
        SetStyle(ControlStyles.Selectable, true); TabStop = true; Size = new Size(110, 32);
        rep.Tick += delegate { repN++; rep.Interval = 45; Bump(repDir); };
    }
    public int Minimum { get { return min; } set { min = value; if (val < min) val = min; Invalidate(); } }
    public int Maximum { get { return max; } set { max = value; if (val > max) val = max; Invalidate(); } }
    public int Value { get { return val; } set { int v = Clamp(value); if (v != val) { val = v; Invalidate(); } } }
    int Clamp(int v) { return v < min ? min : (v > max ? max : v); }
    void SetUser(int v) { v = Clamp(v); if (v == val) return; val = v; Invalidate(); if (ValueChanged != null) ValueChanged(this, EventArgs.Empty); }
    void Bump(int dir) { SetUser(val + dir * Step * ((ModifierKeys & Keys.Shift) != 0 ? 10 : 1)); }
    public string Fmt(int v) {
        if (Decimals <= 0) return v.ToString(CultureInfo.InvariantCulture);
        return (v / Math.Pow(10, Decimals)).ToString("F" + Decimals, CultureInfo.InvariantCulture);
    }
    Rectangle UpR { get { return new Rectangle(Width - 15, 3, 12, Height / 2 - 3); } }
    Rectangle DnR { get { return new Rectangle(Width - 15, Height / 2, 12, Height / 2 - 3); } }
    protected override void OnMouseDown(MouseEventArgs e) {
        base.OnMouseDown(e);
        if (ed != null || e.Button != MouseButtons.Left) return;
        Focus();
        if (UpR.Contains(e.Location) || DnR.Contains(e.Location)) {
            Gesture++; repDir = UpR.Contains(e.Location) ? 1 : -1; Bump(repDir); repN = 0; rep.Interval = 380; rep.Start(); return;
        }
        scrub = true; moved = false; downX = e.X; downVal = val; Gesture++; Capture = true;
    }
    protected override void OnMouseMove(MouseEventArgs e) {
        base.OnMouseMove(e);
        int h = UpR.Contains(e.Location) ? 1 : (DnR.Contains(e.Location) ? -1 : 0);
        if (h != hot) { hot = h; Invalidate(); }
        Cursor = h != 0 ? Cursors.Hand : (e.X < Width / 2 ? Cursors.SizeWE : Cursors.IBeam);
        if (!scrub) return;
        int dx = e.X - downX;
        if (!moved && Math.Abs(dx) > 3) moved = true;
        if (moved) SetUser(downVal + (dx / 3) * Step * ((ModifierKeys & Keys.Shift) != 0 ? 5 : 1));
    }
    protected override void OnMouseUp(MouseEventArgs e) {
        base.OnMouseUp(e); rep.Stop(); Capture = false;
        if (scrub && !moved) BeginEdit();
        scrub = false;
    }
    protected override void OnMouseEnter(EventArgs e) { over = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { over = false; hot = 0; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
    protected override void OnMouseWheel(MouseEventArgs e) {
        if (Focused) {
            int now = Environment.TickCount; if (now - lastWheel > 700) Gesture++; lastWheel = now;
            Bump(e.Delta > 0 ? 1 : -1);
            var h = e as HandledMouseEventArgs; if (h != null) h.Handled = true;
            return;
        }
        base.OnMouseWheel(e);
    }
    protected override bool IsInputKey(Keys k) { return k == Keys.Up || k == Keys.Down || base.IsInputKey(k); }
    protected override void OnKeyDown(KeyEventArgs e) {
        if (e.KeyCode == Keys.Up || e.KeyCode == Keys.Down) {
            int now = Environment.TickCount; if (now - lastKey > 700) Gesture++; lastKey = now;
            Bump(e.KeyCode == Keys.Up ? 1 : -1); e.Handled = true;
        } else if (e.KeyCode == Keys.Enter) { BeginEdit(); e.Handled = true; }
        base.OnKeyDown(e);
    }
    public void BeginEdit() {
        if (ed != null) return;
        ed = new TextBox(); ed.BorderStyle = BorderStyle.None; ed.BackColor = Th.Card2; ed.ForeColor = Th.Text; ed.Font = SK.Body;
        ed.TextAlign = HorizontalAlignment.Right; ed.Text = Fmt(val);
        int x = Icon != null ? 26 : 8;
        ed.SetBounds(x, (Height - ed.PreferredHeight) / 2, Math.Max(20, Width - x - 18), ed.PreferredHeight);
        Controls.Add(ed); ed.Focus(); ed.SelectAll();
        ed.KeyDown += (s, k) => {
            if (k.KeyCode == Keys.Enter) { EndEdit(true); k.SuppressKeyPress = true; }
            else if (k.KeyCode == Keys.Escape) { EndEdit(false); k.SuppressKeyPress = true; }
        };
        ed.LostFocus += (s, a) => EndEdit(true);
        Invalidate();
    }
    void EndEdit(bool ok) {
        if (ed == null) return;
        TextBox t = ed; ed = null; string txt = t.Text;
        Controls.Remove(t); BeginInvoke((Action)(() => t.Dispose()));
        if (ok) {
            var sb = new System.Text.StringBuilder();
            foreach (char ch in txt.Replace(',', '.')) if (char.IsDigit(ch) || ch == '-' || ch == '.') sb.Append(ch);
            double d;
            if (double.TryParse(sb.ToString(), NumberStyles.Float, CultureInfo.InvariantCulture, out d)) { Gesture++; SetUser((int)Math.Round(d * Math.Pow(10, Decimals))); }
        }
        Invalidate();
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        bool f = Focused || ed != null;
        Color line = f ? Th.Mix(Th.Line, Th.Accent, 0.55f) : (over ? Th.Mix(Th.Line, Th.Text, 0.12f) : Th.Line);
        SK.Box(g, new RectangleF(0.5f, 0.5f, Width - 1, Height - 1), 7, Th.Mix(Th.Card2, Th.Text, over ? 0.03f : 0f), line);
        float x = 9;
        if (Icon != null) { Glyph.Draw(g, Icon, new RectangleF(7, Height / 2f - 7, 14, 14), Th.Muted); x = 26; }
        else if (Label.Length > 0) SK.Text(g, Label, SK.Small, Th.Muted, new RectangleF(8, 0, Width - 24, Height), StringAlignment.Near);
        if (ed == null) {
            float right = Width - 17;
            if (Suffix.Length > 0) {
                float sw = g.MeasureString(Suffix, SK.Small, 100, StringFormat.GenericTypographic).Width + 1;
                SK.Text(g, Suffix, SK.Small, Th.Muted, new RectangleF(right - sw - 2, 0, sw + 4, Height), StringAlignment.Far);
                right -= sw + 2;
            }
            SK.Text(g, Fmt(val), SK.Body, Th.Text, new RectangleF(x, 0, right - x, Height), StringAlignment.Far);
        }
        int a = over ? 220 : 110;
        using (var b1 = new SolidBrush(Color.FromArgb(hot == 1 ? 255 : a, hot == 1 ? Th.Text : Th.Muted)))
            g.FillPolygon(b1, new PointF[] { new PointF(Width - 12.5f, Height / 2f - 3), new PointF(Width - 9, Height / 2f - 7), new PointF(Width - 5.5f, Height / 2f - 3) });
        using (var b2 = new SolidBrush(Color.FromArgb(hot == -1 ? 255 : a, hot == -1 ? Th.Text : Th.Muted)))
            g.FillPolygon(b2, new PointF[] { new PointF(Width - 12.5f, Height / 2f + 3), new PointF(Width - 9, Height / 2f + 7), new PointF(Width - 5.5f, Height / 2f + 3) });
    }
}

// Four arm toggles (top, right, bottom, left): turn one off for T-shapes.
public class TArms : SCtl {
    public bool[] Arms = { true, true, true, true }; int hover = -1;
    public int Last = -1;
    public event EventHandler Changed;
    public TArms() { Size = new Size(110, 32); Cursor = Cursors.Hand; }
    int Hit(int x) { return Math.Max(0, Math.Min(3, (x - 2) * 4 / Math.Max(1, Width - 4))); }
    protected override void OnMouseMove(MouseEventArgs e) { int h = Hit(e.X); if (h != hover) { hover = h; Invalidate(); } base.OnMouseMove(e); }
    protected override void OnMouseLeave(EventArgs e) { hover = -1; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseUp(MouseEventArgs e) {
        int i = Hit(e.X); Arms[i] = !Arms[i]; Last = i; Invalidate();
        if (Changed != null) Changed(this, EventArgs.Empty);
        base.OnMouseUp(e);
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        SK.Box(g, new RectangleF(0.5f, 0.5f, Width - 1, Height - 1), 7, Th.Card2, Th.Line);
        float cw = (Width - 4f) / 4;
        string[] names = { global::L.T("Top"), global::L.T("Right"), global::L.T("Bottom"), global::L.T("Left") };
        for (int i = 0; i < 4; i++) {
            var r = new RectangleF(2 + i * cw + 1, 3, cw - 2, Height - 6);
            if (Arms[i]) SK.Box(g, r, 5, Th.Mix(Th.Card2, Th.Text, 0.10f), Color.Transparent);
            else if (hover == i) SK.Box(g, r, 5, Th.Mix(Th.Card2, Th.Text, 0.04f), Color.Transparent);
            float cx = r.X + 14, cy = r.Y + r.Height / 2f;
            using (var faint = new Pen(Th.Line, 1.6f)) {
                g.DrawLine(faint, cx, cy - 6, cx, cy - 2.5f); g.DrawLine(faint, cx + 2.5f, cy, cx + 6, cy);
                g.DrawLine(faint, cx, cy + 2.5f, cx, cy + 6); g.DrawLine(faint, cx - 6, cy, cx - 2.5f, cy);
            }
            using (var pen = new Pen(Arms[i] ? Th.Text : Th.Muted, 1.8f)) {
                pen.StartCap = LineCap.Round; pen.EndCap = LineCap.Round;
                if (i == 0) g.DrawLine(pen, cx, cy - 6, cx, cy - 2.5f);
                else if (i == 1) g.DrawLine(pen, cx + 2.5f, cy, cx + 6, cy);
                else if (i == 2) g.DrawLine(pen, cx, cy + 2.5f, cx, cy + 6);
                else g.DrawLine(pen, cx - 6, cy, cx - 2.5f, cy);
            }
            if (r.Width > 52) SK.Text(g, names[i], SK.Small, Arms[i] ? Th.Text : Th.Muted, new RectangleF(r.X + 24, r.Y, r.Width - 26, r.Height), StringAlignment.Near);
        }
    }
}

// Small colour dialog shown in a drop-down: presets, saturation/value square, hue bar.
public class ColorPicker : SCtl {
    public Action<Color> OnPick; public Action OnBegin;
    float h, s, v; int drag;
    public static readonly Color[] Presets = {
        Color.FromArgb(0, 255, 120), Color.FromArgb(0, 230, 255), Color.FromArgb(255, 60, 60), Color.FromArgb(255, 230, 40),
        Color.FromArgb(255, 255, 255), Color.FromArgb(255, 110, 220), Color.FromArgb(170, 110, 255), Color.FromArgb(0, 0, 0) };
    Rectangle PR(int i) { return new Rectangle(12 + i * 25, 12, 20, 20); }
    Rectangle SVR { get { return new Rectangle(12, 42, 196, 112); } }
    Rectangle HR { get { return new Rectangle(12, 164, 196, 12); } }
    public ColorPicker() { Size = new Size(220, 188); BackColor = Th.Card2; Cursor = Cursors.Hand; }
    public void SetColor(Color c) { ToHsv(c, out h, out s, out v); Invalidate(); }
    public static void ToHsv(Color c, out float h, out float s, out float v) {
        float r = c.R / 255f, g = c.G / 255f, b = c.B / 255f, mx = Math.Max(r, Math.Max(g, b)), mn = Math.Min(r, Math.Min(g, b)), d = mx - mn;
        v = mx; s = mx <= 0 ? 0 : d / mx;
        if (d <= 0) h = 0; else if (mx == r) h = 60 * (((g - b) / d) % 6); else if (mx == g) h = 60 * ((b - r) / d + 2); else h = 60 * ((r - g) / d + 4);
        if (h < 0) h += 360;
    }
    public static Color FromHsv(float h, float s, float v) {
        h = ((h % 360) + 360) % 360; float c = v * s, x = c * (1 - Math.Abs((h / 60f) % 2 - 1)), m = v - c, r = 0, g = 0, b = 0;
        if (h < 60) { r = c; g = x; } else if (h < 120) { r = x; g = c; } else if (h < 180) { g = c; b = x; } else if (h < 240) { g = x; b = c; } else if (h < 300) { r = x; b = c; } else { r = c; b = x; }
        return Color.FromArgb((int)Math.Round((r + m) * 255), (int)Math.Round((g + m) * 255), (int)Math.Round((b + m) * 255));
    }
    void Emit() { Invalidate(); if (OnPick != null) OnPick(FromHsv(h, s, v)); }
    void Track(Point p) {
        if (drag == 1) { s = Math.Max(0, Math.Min(1, (p.X - SVR.X) / (float)SVR.Width)); v = 1 - Math.Max(0, Math.Min(1, (p.Y - SVR.Y) / (float)SVR.Height)); Emit(); }
        else if (drag == 2) { h = Math.Max(0, Math.Min(359.9f, (p.X - HR.X) / (float)HR.Width * 360f)); Emit(); }
    }
    protected override void OnMouseDown(MouseEventArgs e) {
        for (int i = 0; i < Presets.Length; i++) if (PR(i).Contains(e.Location)) { if (OnBegin != null) OnBegin(); SetColor(Presets[i]); Emit(); return; }
        if (Rectangle.Inflate(SVR, 4, 4).Contains(e.Location)) drag = 1; else if (Rectangle.Inflate(HR, 4, 6).Contains(e.Location)) drag = 2;
        if (drag != 0) { if (OnBegin != null) OnBegin(); Track(e.Location); }
        base.OnMouseDown(e);
    }
    protected override void OnMouseMove(MouseEventArgs e) { Track(e.Location); base.OnMouseMove(e); }
    protected override void OnMouseUp(MouseEventArgs e) { drag = 0; base.OnMouseUp(e); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); g.Clear(Th.Card2);
        Color cur = FromHsv(h, s, v);
        for (int i = 0; i < Presets.Length; i++) {
            var r = PR(i);
            using (var b = new SolidBrush(Presets[i])) g.FillEllipse(b, r);
            using (var pen = new Pen(Th.Line)) g.DrawEllipse(pen, r);
            if (Presets[i].ToArgb() == cur.ToArgb()) using (var pen = new Pen(Th.Text, 1.6f)) g.DrawEllipse(pen, r.X - 2.5f, r.Y - 2.5f, r.Width + 5, r.Height + 5);
        }
        var sv = SVR; var sm = g.SmoothingMode; g.SmoothingMode = SmoothingMode.None;
        using (var b = new SolidBrush(FromHsv(h, 1, 1))) g.FillRectangle(b, sv);
        using (var b = new LinearGradientBrush(new Rectangle(sv.X - 1, sv.Y, sv.Width + 2, sv.Height), Color.White, Color.FromArgb(0, 255, 255, 255), 0f)) g.FillRectangle(b, sv);
        using (var b = new LinearGradientBrush(new Rectangle(sv.X, sv.Y - 1, sv.Width, sv.Height + 2), Color.FromArgb(0, 0, 0, 0), Color.Black, 90f)) g.FillRectangle(b, sv);
        var hr = HR;
        using (var b = new LinearGradientBrush(hr, Color.Red, Color.Red, 0f)) {
            var cb = new ColorBlend(7);
            cb.Colors = new Color[] { Color.FromArgb(255, 0, 0), Color.FromArgb(255, 255, 0), Color.FromArgb(0, 255, 0), Color.FromArgb(0, 255, 255), Color.FromArgb(0, 0, 255), Color.FromArgb(255, 0, 255), Color.FromArgb(255, 0, 0) };
            cb.Positions = new float[] { 0, 1 / 6f, 2 / 6f, 3 / 6f, 4 / 6f, 5 / 6f, 1 };
            b.InterpolationColors = cb; g.FillRectangle(b, hr);
        }
        g.SmoothingMode = sm;
        float mx = sv.X + s * sv.Width, my = sv.Y + (1 - v) * sv.Height;
        using (var pen = new Pen(Color.White, 2f)) g.DrawEllipse(pen, mx - 5, my - 5, 10, 10);
        using (var pen = new Pen(Color.FromArgb(120, 0, 0, 0))) g.DrawEllipse(pen, mx - 6.5f, my - 6.5f, 13, 13);
        float hx = hr.X + h / 360f * hr.Width;
        using (var b = new SolidBrush(Color.White)) g.FillRectangle(b, hx - 2, hr.Y - 3, 4, hr.Height + 6);
        using (var pen = new Pen(Color.FromArgb(120, 0, 0, 0))) g.DrawRectangle(pen, hx - 2.5f, hr.Y - 3.5f, 5, hr.Height + 7);
        using (var pen = new Pen(Th.Line)) g.DrawRectangle(pen, 0, 0, Width - 1, Height - 1);
    }
    public static void Open(Control owner, Color c, Action<Color> pick, Action begin) {
        var p = new ColorPicker(); p.SetColor(c); p.OnPick = pick; p.OnBegin = begin;
        var host = new ToolStripControlHost(p); host.Margin = Padding.Empty; host.Padding = Padding.Empty; host.AutoSize = false; host.Size = p.Size;
        var dd = new ToolStripDropDown(); dd.Padding = Padding.Empty; dd.BackColor = Th.Card2; dd.Items.Add(host);
        dd.Closed += delegate { owner.BeginInvoke((Action)(() => dd.Dispose())); };
        dd.Show(owner, new Point(0, owner.Height + 4));
    }
}

// Colour row (advanced): swatch (opens the colour dialog) and hex input.
public class TColorField : SCtl {
    Color val = Color.FromArgb(0, 255, 120); TextBox ed; int hot;
    public int Gesture;
    public event EventHandler ColorChanged;
    public TColorField() { Size = new Size(228, 32); Cursor = Cursors.Hand; }
    public Color Value { get { return val; } set { val = Color.FromArgb(255, value); Invalidate(); } }
    Rectangle SwR { get { return new Rectangle(0, 0, 32, Height); } }
    Rectangle HexR { get { return new Rectangle(38, 0, Width - 38, Height); } }
    void SetUser(Color c) {
        c = Color.FromArgb(255, c); if (c.ToArgb() == val.ToArgb()) return;
        val = c; Invalidate(); if (ColorChanged != null) ColorChanged(this, EventArgs.Empty);
    }
    protected override void OnMouseMove(MouseEventArgs e) { int h = SwR.Contains(e.Location) ? 1 : (HexR.Contains(e.Location) ? 2 : 0); if (h != hot) { hot = h; Invalidate(); } Cursor = h == 2 ? Cursors.IBeam : Cursors.Hand; base.OnMouseMove(e); }
    protected override void OnMouseLeave(EventArgs e) { hot = 0; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) {
        base.OnMouseDown(e);
        if (e.Button != MouseButtons.Left || ed != null) return;
        if (SwR.Contains(e.Location)) ColorPicker.Open(this, val, c => SetUser(c), () => Gesture++);
        else if (HexR.Contains(e.Location)) BeginEdit();
    }
    void BeginEdit() {
        ed = new TextBox(); ed.BorderStyle = BorderStyle.None; ed.BackColor = Th.Card2; ed.ForeColor = Th.Text; ed.Font = SK.Body;
        ed.MaxLength = 7; ed.Text = SK.Hex(val); var r = HexR;
        ed.SetBounds(r.X + 22, (Height - ed.PreferredHeight) / 2, r.Width - 28, ed.PreferredHeight);
        Controls.Add(ed); ed.Focus(); ed.SelectAll();
        ed.KeyDown += (s, k) => {
            if (k.KeyCode == Keys.Enter) { EndEdit(true); k.SuppressKeyPress = true; }
            else if (k.KeyCode == Keys.Escape) { EndEdit(false); k.SuppressKeyPress = true; }
        };
        ed.LostFocus += (s, a) => EndEdit(true);
        Invalidate();
    }
    void EndEdit(bool ok) {
        if (ed == null) return;
        TextBox t = ed; ed = null; string txt = t.Text.Trim().TrimStart('#');
        Controls.Remove(t); BeginInvoke((Action)(() => t.Dispose()));
        if (ok) {
            if (txt.Length == 3) txt = "" + txt[0] + txt[0] + txt[1] + txt[1] + txt[2] + txt[2];
            int n;
            if (txt.Length == 6 && int.TryParse(txt, NumberStyles.HexNumber, CultureInfo.InvariantCulture, out n)) { Gesture++; SetUser(Color.FromArgb((n >> 16) & 255, (n >> 8) & 255, n & 255)); }
        }
        Invalidate();
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        var sw = SwR;
        SK.Box(g, new RectangleF(0.5f, 0.5f, sw.Width - 1, sw.Height - 1), 7, Th.Card2, hot == 1 ? Th.Mix(Th.Line, Th.Text, 0.25f) : Th.Line);
        SK.Box(g, new RectangleF(5, 5, sw.Width - 10, sw.Height - 10), 4, val, Color.FromArgb(60, 255, 255, 255));
        var hr = HexR;
        SK.Box(g, new RectangleF(hr.X + 0.5f, 0.5f, hr.Width - 1, hr.Height - 1), 7, Th.Card2, ed != null ? Th.Mix(Th.Line, Th.Accent, 0.55f) : (hot == 2 ? Th.Mix(Th.Line, Th.Text, 0.12f) : Th.Line));
        SK.Text(g, "#", SK.Small, Th.Muted, new RectangleF(hr.X + 9, 0, 14, Height), StringAlignment.Near);
        if (ed == null) SK.Text(g, SK.Hex(val), SK.Body, Th.Text, new RectangleF(hr.X + 21, 0, hr.Width - 26, Height), StringAlignment.Near);
    }
}

// Colour swatches: the usual crosshair colours in one click, the last one opens a full colour picker.
public class SwatchRow : SCtl {
    public static readonly Color[] Colors = {
        Color.FromArgb(0, 255, 120), Color.FromArgb(0, 230, 255), Color.FromArgb(255, 230, 40), Color.FromArgb(255, 60, 60),
        Color.FromArgb(255, 110, 220), Color.FromArgb(170, 110, 255), Color.FromArgb(255, 255, 255), Color.FromArgb(0, 0, 0) };
    Color val = Color.FromArgb(0, 255, 120); int hover = -1;
    public int Gesture;
    public event EventHandler Changed;
    PickFx pick;
    public SwatchRow() { Size = new Size(260, 30); Cursor = Cursors.Hand; pick = new PickFx(this); }
    public Color Value { get { return val; } set { val = Color.FromArgb(255, value); Invalidate(); } }
    int N { get { return Colors.Length + 1; } }
    float Step { get { return Math.Min(32f, (Width - 2f) / N); } }
    RectangleF Cell(int i) { float s = Step, d = Math.Min(24f, s - 6); return new RectangleF(1 + i * s + (s - d) / 2f, (Height - d) / 2f, d, d); }
    int Hit(Point p) { for (int i = 0; i < N; i++) { var r = Cell(i); r.Inflate(3, 3); if (r.Contains(p)) return i; } return -1; }
    int Current() { for (int i = 0; i < Colors.Length; i++) if (Colors[i].ToArgb() == val.ToArgb()) return i; return Colors.Length; }
    void SetUser(Color c) { c = Color.FromArgb(255, c); if (c.ToArgb() == val.ToArgb()) return; val = c; Invalidate(); if (Changed != null) Changed(this, EventArgs.Empty); }
    protected override void OnMouseMove(MouseEventArgs e) { int h = Hit(e.Location); if (h != hover) { hover = h; Invalidate(); } base.OnMouseMove(e); }
    protected override void OnMouseLeave(EventArgs e) { hover = -1; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) {
        base.OnMouseDown(e);
        if (e.Button != MouseButtons.Left) return;
        int i = Hit(e.Location); if (i < 0) return;
        if (i < Colors.Length) { Gesture++; SetUser(Colors[i]); pick.Play(); }
        else ColorPicker.Open(this, val, c => SetUser(c), () => Gesture++);
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        int cur = Current();
        for (int i = 0; i < N; i++) {
            var r = Cell(i);
            if (i == cur) r = pick.Popped(RectangleF.Inflate(r, 2.5f, 2.5f));   // square swatches (docs\looks\v2.html); the selected one is bigger
            if (i < Colors.Length) {
                using (var b = new SolidBrush(Colors[i])) g.FillRectangle(b, r);
                using (var pen = new Pen(Color.FromArgb(Colors[i].GetBrightness() < 0.2f ? 90 : 40, 255, 255, 255))) g.DrawRectangle(pen, r.X, r.Y, r.Width, r.Height);
            } else {
                // custom colour: hue ring, filled with the colour when it is not one of the swatches
                for (int k = 0; k < 12; k++) using (var b = new SolidBrush(ColorPicker.FromHsv(k * 30, 0.85f, 1f))) g.FillPie(b, r.X, r.Y, r.Width, r.Height, k * 30 - 90, 31);
                var inner = RectangleF.Inflate(r, -4, -4);
                using (var b = new SolidBrush(cur == Colors.Length ? val : Th.Card2)) g.FillEllipse(b, inner);
                if (cur != Colors.Length) Glyph.Draw(g, "plus", new RectangleF(inner.X + inner.Width / 2f - 6, inner.Y + inner.Height / 2f - 6, 12, 12), Th.Text);
            }
            if (i == cur) using (var pen = new Pen(Th.Text, 2f)) g.DrawRectangle(pen, r.X - 3f, r.Y - 3f, r.Width + 6, r.Height + 6);
            else if (i == hover) using (var pen = new Pen(Th.Muted, 1.2f)) g.DrawRectangle(pen, r.X - 3, r.Y - 3, r.Width + 6, r.Height + 6);
        }
        if (cur >= 0) pick.Ring(g, Cell(cur));
    }
}

// "Label  [====o----]  value": the slider row used by every page of the app.
public class SliderLine : SCtl {
    public TSlider Slider = new TSlider(); public string Label, Suffix; public int Decimals, Gesture, LabelW = 92, ValW = 52; bool loading;
    public event EventHandler ValueChanged;
    public SliderLine(string label, string suffix, int min, int max) {
        Label = label; Suffix = suffix ?? ""; Size = new Size(260, 34);
        Slider.Maximum = max; Slider.Minimum = min; Controls.Add(Slider);
        Slider.ValueChanged += delegate { Invalidate(); if (!loading && ValueChanged != null) ValueChanged(this, EventArgs.Empty); };
        Slider.MouseDown += delegate { Gesture++; };
        Slider.KeyDown += delegate { Gesture++; };
    }
    public int Value {
        get { return Slider.Value; }
        set { loading = true; try { if (value > Slider.Maximum) Slider.Maximum = value; Slider.Value = value; } finally { loading = false; } Invalidate(); }
    }
    public string ValueText {
        get {
            string v = Decimals > 0 ? (Slider.Value / Math.Pow(10, Decimals)).ToString("F" + Decimals, CultureInfo.InvariantCulture) : Slider.Value.ToString(CultureInfo.InvariantCulture);
            return Suffix.Length == 0 ? v : (Suffix == "%" || Suffix == "×" ? v + Suffix : v + " " + Suffix);
        }
    }
    protected override void OnResize(EventArgs e) { base.OnResize(e); Slider.SetBounds(LabelW - 10, (Height - 30) / 2, Math.Max(40, Width - LabelW - ValW + 14), 30); }
    protected override void OnEnabledChanged(EventArgs e) { Invalidate(); base.OnEnabledChanged(e); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        Color tc = Enabled ? Th.Text : Th.Muted;
        SK.Text(g, Label, SK.Body, tc, new RectangleF(0, 0, LabelW - 12, Height), StringAlignment.Near);
        SK.Text(g, ValueText, SK.BodyB, tc, new RectangleF(Width - ValW, 0, ValW, Height), StringAlignment.Far);
    }
}

// "More settings" fold header.
public class FoldHeader : SCtl {
    public bool Open; bool over; public event EventHandler Toggled;
    public FoldHeader(string t) { Text = t; Size = new Size(260, 30); Cursor = Cursors.Hand; }
    protected override void OnMouseEnter(EventArgs e) { over = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { over = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseUp(MouseEventArgs e) {
        base.OnMouseUp(e); if (e.Button != MouseButtons.Left) return;
        Open = !Open; Invalidate(); if (Toggled != null) Toggled(this, EventArgs.Empty);
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        using (var pen = new Pen(Th.Line)) g.DrawLine(pen, 0, 0, Width, 0);
        Color c = over ? Th.Text : Th.Mix(Th.Muted, Th.Text, 0.35f);
        Glyph.Draw(g, Open ? "chevdown" : "chevright", new RectangleF(0, Height / 2f - 6, 14, 14), c);
        SK.Text(g, Text, SK.Cap, c, new RectangleF(20, 2, Width - 20, Height - 2), StringAlignment.Near);
    }
}

// Vertical form with optional rows and wheel scrolling (the settings column).
public class FormStack : SCtl {
    class Row { public Control A, B; public int H, Gap; public bool Shown = true; }
    List<Row> rows = new List<Row>(); SCtl content; int scroll, contentH;
    public int PadX = 16, PadTop = 14; public string Empty = "", EmptySub = "";
    public FormStack() { BackColor = Th.Card; content = new SCtl(); content.BackColor = Th.Card; Controls.Add(content); }
    public T Add<T>(T c, int h, int gap) where T : Control { var r = new Row(); r.A = c; r.H = h; r.Gap = gap; rows.Add(r); content.Controls.Add(c); return c; }
    public void AddPair(Control a, Control b, int h, int gap) { var r = new Row(); r.A = a; r.B = b; r.H = h; r.Gap = gap; rows.Add(r); content.Controls.Add(a); content.Controls.Add(b); }
    public void Show(Control c, bool on) { foreach (var r in rows) if (r.A == c || r.B == c) r.Shown = on; }
    // A row whose content changes height (a table with a different number of lines).
    public void SetRowHeight(Control c, int h) { foreach (var r in rows) if (r.A == c) { if (r.H != h) { r.H = h; Relayout(); } return; } }
    public void ScrollToEnd() { scroll = int.MaxValue / 2; Relayout(); }
    bool AnyShown { get { foreach (var r in rows) if (r.Shown) return true; return false; } }
    public void Relayout() {
        int y = PadTop;
        foreach (var r in rows) if (r.Shown) y += r.H + r.Gap;
        contentH = y + 6;
        bool bar = contentH > Height;
        int w = Width - PadX * 2 - (bar ? 4 : 0);
        y = PadTop;
        foreach (var r in rows) {
            r.A.Visible = r.Shown; if (r.B != null) r.B.Visible = r.Shown;
            if (!r.Shown) continue;
            if (r.B == null) r.A.SetBounds(PadX, y, w, r.H);
            else { int cw = (w - 8) / 2; r.A.SetBounds(PadX, y, cw, r.H); r.B.SetBounds(PadX + cw + 8, y, w - cw - 8, r.H); }
            y += r.H + r.Gap;
        }
        scroll = Math.Max(0, Math.Min(scroll, contentH - Height));
        content.Visible = AnyShown;
        content.SetBounds(0, -scroll, Width - (bar ? 11 : 0), Math.Max(contentH, Height));
        Invalidate();
    }
    protected override void OnResize(EventArgs e) { base.OnResize(e); Relayout(); }
    protected override void OnMouseWheel(MouseEventArgs e) {
        if (contentH > Height) { scroll -= e.Delta / 120 * 48; Relayout(); }
        var h = e as HandledMouseEventArgs; if (h != null) h.Handled = true;
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Surface(g, this, Th.Card);
        if (!AnyShown && Empty.Length > 0) {
            SK.Text(g, Empty, SK.Body, Th.Muted, new RectangleF(0, Height / 2f - 30, Width, 20), StringAlignment.Center);
            SK.Text(g, EmptySub, SK.Small, Th.Mix(Th.Muted, Th.Card, 0.3f), new RectangleF(0, Height / 2f - 8, Width, 18), StringAlignment.Center);
            return;
        }
        if (contentH > Height) {
            float th = Math.Max(24, Height * (float)Height / contentH), ty = (Height - th) * scroll / (float)Math.Max(1, contentH - Height);
            SK.Box(g, new RectangleF(Width - 9, ty + 2, 3, th - 4), 1.5f, Th.Line, Color.Transparent);
        }
    }
}

// Generic drop-down menu with glyphs.
public class MenuPop : SCtl {
    string[] items, glyphs; Action<int> pick; int hover = -1; ToolStripDropDown dd; const int IH = 32;
    MenuPop(string[] it, string[] gl, Action<int> p) { items = it; glyphs = gl; pick = p; Size = new Size(196, it.Length * IH + 8); BackColor = Th.Card2; Cursor = Cursors.Hand; }
    public static void Open(Control owner, Point at, string[] items, string[] glyphs, Action<int> pick) {
        var m = new MenuPop(items, glyphs, pick);
        var host = new ToolStripControlHost(m); host.Margin = Padding.Empty; host.Padding = Padding.Empty; host.AutoSize = false; host.Size = m.Size;
        var dd = new ToolStripDropDown(); dd.Padding = Padding.Empty; dd.BackColor = Th.Card2; dd.Items.Add(host); m.dd = dd;
        dd.Closed += delegate { owner.BeginInvoke((Action)(() => dd.Dispose())); };
        dd.Show(owner, at);
    }
    protected override void OnMouseMove(MouseEventArgs e) { int h = (e.Y - 4) / IH; if (h != hover) { hover = h; Invalidate(); } base.OnMouseMove(e); }
    protected override void OnMouseLeave(EventArgs e) { hover = -1; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseUp(MouseEventArgs e) {
        int i = (e.Y - 4) / IH;
        if (i >= 0 && i < items.Length) { dd.Close(); pick(i); }
        base.OnMouseUp(e);
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); g.Clear(Th.Card2);
        for (int i = 0; i < items.Length; i++) {
            var r = new RectangleF(4, 4 + i * IH, Width - 8, IH - 2);
            if (i == hover) SK.Box(g, r, 6, Th.Mix(Th.Card2, Th.Text, 0.07f), Color.Transparent);
            Glyph.Draw(g, glyphs[i], new RectangleF(r.X + 9, r.Y + r.Height / 2f - 7, 14, 14), i == hover ? Th.Text : Th.Muted);
            SK.Text(g, items[i], SK.Body, Th.Text, new RectangleF(r.X + 34, r.Y, r.Width - 38, r.Height), StringAlignment.Near);
        }
        using (var pen = new Pen(Th.Line)) g.DrawRectangle(pen, 0, 0, Width - 1, Height - 1);
    }
}

// ---------------------------------------------------------------- small controls of the crosshair page
// A few short words, one chosen ("Gap | Size | Spread"), or several when Multi is set ("Move | Shoot | Aim").
public class ChipRow : SCtl {
    public string[] Items; public bool Multi; public bool[] Flags; int sel = -1, hover = -1;
    public int Gesture;
    public event EventHandler Changed;
    Slider2 slide;
    public ChipRow(params string[] items) { Items = items; Flags = new bool[items.Length]; Size = new Size(260, 30); Cursor = Cursors.Hand; slide = new Slider2(this); }
    public int Selected { get { return sel; } set { sel = value; Invalidate(); } }
    public void SetFlags(params bool[] f) { for (int i = 0; i < Flags.Length && i < f.Length; i++) Flags[i] = f[i]; Invalidate(); }
    float CellW { get { return (Width - 4f) / Math.Max(1, Items.Length); } }
    RectangleF Cell(int i) { float w = CellW; return new RectangleF(2 + i * w + 1, 3, w - 2, Height - 6); }
    int Hit(Point p) { if (p.Y < 0 || p.Y > Height) return -1; int i = (int)((p.X - 2) / CellW); return i >= 0 && i < Items.Length ? i : -1; }
    protected override void OnMouseMove(MouseEventArgs e) { int h = Hit(e.Location); if (h != hover) { hover = h; Invalidate(); } base.OnMouseMove(e); }
    protected override void OnMouseLeave(EventArgs e) { hover = -1; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnEnabledChanged(EventArgs e) { Invalidate(); base.OnEnabledChanged(e); }
    protected override void OnMouseUp(MouseEventArgs e) {
        base.OnMouseUp(e);
        if (e.Button != MouseButtons.Left || !Enabled) return;
        int i = Hit(e.Location); if (i < 0) return;
        if (Multi) Flags[i] = !Flags[i]; else { if (i == sel) return; sel = i; }
        Gesture++; Invalidate();
        if (Changed != null) Changed(this, EventArgs.Empty);
    }
    public bool IsOn(int i) { return Multi ? Flags[i] : i == sel; }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        SK.Box(g, new RectangleF(0.5f, 0.5f, Width - 1, Height - 1), 8, Th.Card2, Th.Line);
        if (!Multi && sel >= 0 && sel < Items.Length) SK.Box(g, slide.To(sel, Cell(sel)), 6, Enabled ? Th.Accent : Th.Mix(Th.Card2, Th.Text, 0.25f), Color.Transparent);
        for (int i = 0; i < Items.Length; i++) {
            var r = Cell(i); bool on = IsOn(i);
            if (on) { if (Multi) SK.Box(g, r, 6, Enabled ? Th.Accent : Th.Mix(Th.Card2, Th.Text, 0.25f), Color.Transparent); }
            else if (hover == i && Enabled) SK.Box(g, r, 6, Th.Mix(Th.Card2, Th.Text, 0.07f), Color.Transparent);
            Color tc = on ? (Enabled ? Th.OnAccent : Th.Card2) : (Enabled ? (hover == i ? Th.Text : Th.Mix(Th.Muted, Th.Text, 0.35f)) : Th.Mix(Th.Muted, Th.Card2, 0.4f));
            SK.Text(g, Items[i], on ? SK.BodyB : SK.Small, tc, r, StringAlignment.Center);
        }
    }
}

// One line of text (the text layer): click to type, Enter to keep, Esc to cancel.
public class TTextField : SCtl {
    string val = ""; TextBox ed; bool over; public int MaxLength = 24;
    public event EventHandler ValueChanged;
    public TTextField() { Size = new Size(228, 32); Cursor = Cursors.IBeam; }
    public string Value { get { return val; } set { val = value ?? ""; Invalidate(); } }
    public bool Editing { get { return ed != null; } }
    protected override void OnMouseEnter(EventArgs e) { over = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { over = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) { base.OnMouseDown(e); if (e.Button == MouseButtons.Left) BeginEdit(); }
    public void BeginEdit() {
        if (ed != null) return;
        ed = new TextBox(); ed.BorderStyle = BorderStyle.None; ed.BackColor = Th.Card2; ed.ForeColor = Th.Text; ed.Font = SK.Body; ed.MaxLength = MaxLength;
        ed.Text = val; ed.SetBounds(10, (Height - ed.PreferredHeight) / 2, Width - 20, ed.PreferredHeight);
        Controls.Add(ed); ed.Focus(); ed.SelectAll();
        ed.KeyDown += (s, k) => {
            if (k.KeyCode == Keys.Enter) { EndEdit(true); k.SuppressKeyPress = true; }
            else if (k.KeyCode == Keys.Escape) { EndEdit(false); k.SuppressKeyPress = true; }
        };
        ed.LostFocus += (s, a) => EndEdit(true);
        Invalidate();
    }
    public void EndEdit(bool ok) {
        if (ed == null) return;
        TextBox t = ed; ed = null; string txt = t.Text;
        Controls.Remove(t); BeginInvoke((Action)(() => t.Dispose()));
        if (ok && txt != val) { val = txt; if (ValueChanged != null) ValueChanged(this, EventArgs.Empty); }
        Invalidate();
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        SK.Box(g, new RectangleF(0.5f, 0.5f, Width - 1, Height - 1), 7, Th.Card2, ed != null ? Th.Mix(Th.Line, Th.Accent, 0.55f) : (over ? Th.Mix(Th.Line, Th.Text, 0.15f) : Th.Line));
        if (ed == null) SK.Text(g, val, SK.Body, Th.Text, new RectangleF(10, 0, Width - 20, Height), StringAlignment.Near);
    }
}

// Presets: the reactive behaviours as a short list of radio rows.
public class ReactList : SCtl {
    CrossStudio st; int hover = -1; public const int RowH = 31;
    public ReactList(CrossStudio s) { st = s; Cursor = Cursors.Hand; Size = new Size(260, RowH * CrossReact.Kinds.Length); }
    int Row(int y) { int r = y / RowH; return y >= 0 && r < CrossReact.Kinds.Length ? r : -1; }
    protected override void OnMouseMove(MouseEventArgs e) { int h = Row(e.Y); if (h != hover) { hover = h; Invalidate(); } base.OnMouseMove(e); }
    protected override void OnMouseLeave(EventArgs e) { hover = -1; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseUp(MouseEventArgs e) { base.OnMouseUp(e); int r = Row(e.Y); if (e.Button == MouseButtons.Left && r >= 0) st.SetReactKind(CrossReact.Kinds[r]); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        string cur = st.Doc.RKind;
        for (int i = 0; i < CrossReact.Kinds.Length; i++) {
            var r = new RectangleF(0.5f, i * RowH + 1, Width - 1, RowH - 2); bool sel = CrossReact.Kinds[i] == cur;
            if (sel) SK.Box(g, r, 7, Th.Card2, Th.Mix(Th.Line, Th.Accent, 0.3f));
            else if (hover == i) SK.Box(g, r, 7, Th.Mix(Th.Card, Th.Card2, 0.6f), Color.Transparent);
            float cy = r.Y + r.Height / 2f;
            using (var pen = new Pen(sel ? Th.Text : Th.Mix(Th.Muted, Th.Card, 0.2f), 1.4f)) g.DrawEllipse(pen, 10, cy - 6.5f, 13, 13);
            if (sel) using (var b = new SolidBrush(Th.Text)) g.FillEllipse(b, 13.5f, cy - 3, 6, 6);
            string name = global::L.T(CrossReact.KindNames[i]); Font f = sel ? SK.BodyB : SK.Body;
            float nw = g.MeasureString(name, f).Width + 6;
            SK.Text(g, name, f, sel || hover == i ? Th.Text : Th.Mix(Th.Muted, Th.Text, 0.55f), new RectangleF(32, r.Y, Math.Min(nw, Width - 40), r.Height), StringAlignment.Near);
            string hn = global::L.T(CrossReact.KindHints[i]);
            if (g.MeasureString(hn, SK.Small).Width + 4 <= Width - 44 - nw) SK.Text(g, hn, SK.Small, Th.Muted, new RectangleF(32 + nw, r.Y, Width - 40 - nw, r.Height), StringAlignment.Far);
        }
    }
}

// "Reacts" tab. Simple (Presets): the list + strength + speed. Full (Editor): every setting.
public class ReactPanel : FormStack {
    CrossStudio st; bool loading; public bool Full;
    ReactList list; Caption capList, capTrig, capResp, capEff, capWhat, capEase, capTune; TToggle tOn; ChipRow cTrig, cResp, cEff, cWhat, cEase;
    SliderLine sStr, sSpd; TText hint, trigHint; TButton bMore;
    public ReactPanel(CrossStudio s, bool full) {
        st = s; Full = full; PadTop = 10;
        if (!full) {
            capList = Add(new Caption(global::L.T("Reactive behaviour")), 20, 6);
            list = Add(new ReactList(s), ReactList.RowH * CrossReact.Kinds.Length, 12);
        } else {
            var t = new TToggle(); t.Text = global::L.T("Reacts to the game"); tOn = Add(t, 28, 10);
            capTrig = Add(new Caption(global::L.T("Starts when you")), 20, 6);
            cTrig = Add(new ChipRow(global::L.T("Move", "xh"), global::L.T("Shoot", "xh"), global::L.T("Aim", "xh")), 30, 4); cTrig.Multi = true;
            trigHint = new TText(); trigHint.Font = SK.Small; trigHint.Wrap = true; trigHint.Text = global::L.T("Move: keys or left stick. Shoot: left click or RT. Aim: right click or LT."); Add(trigHint, 44, 8);
            capResp = Add(new Caption(global::L.T("Answer", "xh")), 20, 6); cResp = Add(new ChipRow(global::L.T("While held"), global::L.T("Pulse per press")), 30, 10);
            capEff = Add(new Caption(global::L.T("Effect")), 20, 6); cEff = Add(new ChipRow(global::L.T("Grow"), global::L.T("Shrink")), 30, 10);
            capWhat = Add(new Caption(global::L.T("What changes")), 20, 6); cWhat = Add(new ChipRow(Array.ConvertAll(CrossReact.WhatNames, x => global::L.T(x, "xh"))), 30, 10);
            capEase = Add(new Caption(global::L.T("Curve")), 20, 6); cEase = Add(new ChipRow(Array.ConvertAll(CrossReact.EaseNames, x => global::L.T(x, "xh"))), 30, 12);
            capTune = Add(new Caption(global::L.T("Amount")), 20, 4);
        }
        sStr = Add(new SliderLine(global::L.T("Strength"), "%", 0, 100), 34, 4);
        sSpd = Add(new SliderLine(global::L.T("Speed"), "%", 0, 100), 34, 10);
        hint = new TText(); hint.Font = SK.Small; hint.Wrap = true; hint.Text = global::L.T("Try it: click or hold on the preview."); Add(hint, 20, 8);
        if (!full) { bMore = Add(new TButton(), 34, 6); bMore.Text = global::L.T("More options in the Editor"); bMore.Font = SK.Body; bMore.Click += delegate { st.SetView(1); st.ShowTab(1); }; }
        sStr.ValueChanged += delegate { if (!loading) st.EditDoc("rstr:" + sStr.Gesture, d => d.RStrength = sStr.Value); };
        sSpd.ValueChanged += delegate { if (!loading) st.EditDoc("rspd:" + sSpd.Gesture, d => d.RSpeed = sSpd.Value); };
        if (full) {
            tOn.CheckedChanged += delegate {
                if (loading) return;
                st.EditDoc(null, d => {
                    if (!tOn.Checked) d.RKind = "none";
                    else if (!(d.RMove || d.RShoot || d.RAim)) CrossReact.ApplyKind(d, "move");
                    else d.RKind = CrossReact.KindOf(d);
                });
            };
            cTrig.Changed += delegate { if (!loading) st.EditDoc(null, d => { d.RMove = cTrig.Flags[0]; d.RShoot = cTrig.Flags[1]; d.RAim = cTrig.Flags[2]; d.RKind = CrossReact.KindOf(d); }); };
            cResp.Changed += delegate { if (!loading) st.EditDoc(null, d => { d.RHold = cResp.Selected == 0; Fix(d); }); };
            cEff.Changed += delegate { if (!loading) st.EditDoc(null, d => { d.RShrink = cEff.Selected == 1; Fix(d); }); };
            cWhat.Changed += delegate { if (!loading) st.EditDoc(null, d => d.RWhat = cWhat.Selected); };
            cEase.Changed += delegate { if (!loading) st.EditDoc(null, d => d.REase = cEase.Selected); };
        }
    }
    static void Fix(CrossDoc d) { if (d.RKind != "none") d.RKind = CrossReact.KindOf(d); }
    public void Bind() {
        var d = st.Doc; loading = true;
        try {
            bool on = d.RKind != "none";
            sStr.Value = d.RStrength; sSpd.Value = d.RSpeed;
            float f = CrossReact.Factor(d, 1f);
            string amount = d.RShrink ? global::L.F("down to {0}%", global::L.Num(f * 100, "0")) : global::L.F("up to {0}×", global::L.Num(f, "0.0"));
            if (!Full) {
                capList.Note = d.RKind == "custom" ? global::L.T("custom, set in the Editor") : (on ? amount : "");
                capList.Invalidate(); list.Invalidate();
                sStr.Enabled = sSpd.Enabled = on;
            } else {
                tOn.Checked = on;
                cTrig.SetFlags(d.RMove, d.RShoot, d.RAim); cResp.Selected = d.RHold ? 0 : 1; cEff.Selected = d.RShrink ? 1 : 0; cWhat.Selected = d.RWhat; cEase.Selected = d.REase;
                capTune.Note = on ? amount : "";
                foreach (Control c in new Control[] { cTrig, cResp, cEff, cWhat, cEase, sStr, sSpd }) c.Enabled = on;
                capTune.Invalidate();
            }
            hint.Visible = on;
            Show(hint, on);
        } finally { loading = false; }
        Relayout();
    }
}

// Live right-stick indicator: gate, dead zone, raw stick and the resulting crosshair offset.
public class PadStick : SCtl {
    CrossStudio st; Timer tm = new Timer(); float x, y; bool conn, polled;
    public PadStick(CrossStudio s) { st = s; Size = new Size(228, 104); tm.Interval = 33; tm.Tick += delegate { try { Poll(); } catch (Exception) { tm.Interval = 1000; } }; tm.Start(); Th.Woke += delegate { Wake(); }; }
    // the timer stops while nothing can see it (hidden page or tab, tray, minimised) and restarts when shown again
    void Wake() { if (!IsDisposed && !Th.Idle(this)) tm.Start(); }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); Wake(); }
    void Poll() {
        if (Th.Idle(this)) { tm.Stop(); return; }
        tm.Interval = Th.LowFx ? 66 : 33;
        float a, b; bool ok = PadScan.ReadRight(out a, out b); if (!ok) { a = 0; b = 0; }
        if (!ok) tm.Interval = 250;   // no controller: look again 4 times a second only (the reader re-scans the pads once a second)
        if (!polled || ok != conn || Math.Abs(a - x) > 0.004f || Math.Abs(b - y) > 0.004f) { polled = true; conn = ok; x = a; y = b; Invalidate(); }
    }
    protected override void Dispose(bool d) { if (d) tm.Dispose(); base.Dispose(d); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        SK.Box(g, new RectangleF(0.5f, 0.5f, Width - 1, Height - 1), 10, Th.Card2, Th.Line);
        float R = (Height - 24) / 2f, gx = 14 + R, gy = Height / 2f;
        var d = st.Stick != null ? st.Stick.Effective() : st.Doc;
        int maxPx = PadMath.MaxPx(d, st.Stick != null ? st.Stick.ScreenH : 1080);
        using (var pen = new Pen(Th.Line)) { g.DrawEllipse(pen, gx - R, gy - R, R * 2, R * 2); g.DrawLine(pen, gx - R, gy, gx + R, gy); g.DrawLine(pen, gx, gy - R, gx, gy + R); }
        float zr = R * d.PadZone / 100f;
        if (zr > 0.5f) using (var b = new SolidBrush(Color.FromArgb(28, Th.Text))) g.FillEllipse(b, gx - zr, gy - zr, zr * 2, zr * 2);
        if (zr > 0.5f) using (var pen = new Pen(Th.Muted)) { pen.DashStyle = DashStyle.Dot; g.DrawEllipse(pen, gx - zr, gy - zr, zr * 2, zr * 2); }
        float sx = gx + Math.Max(-1, Math.Min(1, x)) * R, sy = gy - Math.Max(-1, Math.Min(1, y)) * R;
        using (var b = new SolidBrush(conn ? Th.Mix(Th.Muted, Th.Text, 0.4f) : Th.Line)) g.FillEllipse(b, sx - 3.5f, sy - 3.5f, 7, 7);
        PointF off = d.Pad ? PadMath.Tweak(x, y, d.PadInner, d.PadZone, maxPx, d.PadPast, PadMath.Exp(d)) : PointF.Empty;
        float ox = gx + off.X / Math.Max(1, maxPx) * R, oy = gy + off.Y / Math.Max(1, maxPx) * R;
        using (var pen = new Pen(Th.AccLine, 1.6f)) { g.DrawEllipse(pen, ox - 5, oy - 5, 10, 10); g.DrawLine(pen, ox - 8, oy, ox - 6, oy); g.DrawLine(pen, ox + 6, oy, ox + 8, oy); }
        float tx = gx + R + 18, tw = Width - tx - 10;
        SK.Text(g, global::L.T("Controller"), SK.Small, Th.Muted, new RectangleF(tx, 10, tw, 16), StringAlignment.Near);
        SK.Text(g, conn ? global::L.T("Connected") : global::L.T("Not connected"), SK.BodyB, conn ? Th.AccLine : Th.Text, new RectangleF(tx, 26, tw, 18), StringAlignment.Near);
        double mag = Math.Min(1.0, Math.Sqrt(x * x + y * y));
        double om = Math.Sqrt(off.X * off.X + off.Y * off.Y);
        SK.Text(g, global::L.T("Stick"), SK.Small, Th.Muted, new RectangleF(tx, 52, tw, 18), StringAlignment.Near);
        SK.Text(g, (mag * 100).ToString("0", CultureInfo.InvariantCulture) + "%", SK.Small, Th.Text, new RectangleF(tx, 52, tw, 18), StringAlignment.Far);
        SK.Text(g, global::L.T("Moves by"), SK.Small, Th.Muted, new RectangleF(tx, 72, tw, 18), StringAlignment.Near);
        SK.Text(g, om.ToString("0", CultureInfo.InvariantCulture) + " px", SK.Small, Th.Text, new RectangleF(tx, 72, tw, 18), StringAlignment.Far);
    }
}

// "Stick" tab: the crosshair follows the right stick (controller players), and the values Fortnite saved.
// Same model as Fortnite's "Tweak Zone": small right-stick moves float the crosshair a few pixels, it comes back when
// the stick is let go. Max offset = how far (px); the player matches it against Fortnite's reticle on screen.
// Key / value rows ("Dead zone  15%"): the reading of Fortnite's values. Text that is not a list of values (a message such as
// "Fortnite settings not found") is shown as one wrapped paragraph.
public class KvTable : SCtl {
    List<string[]> rows = new List<string[]>(); string plain = ""; public const int RowH = 20;
    public string Raw = "";
    public int RowCount { get { return rows.Count; } }
    public string Key(int i) { return rows[i][0]; }
    public string Value(int i) { return rows[i][1]; }
    public int Needed { get { return rows.Count > 0 ? rows.Count * RowH : 34; } }
    public void SetRows(List<string[]> r, string text) { rows = r ?? new List<string[]>(); plain = rows.Count == 0 ? (text ?? "") : ""; Raw = text ?? ""; Invalidate(); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        if (rows.Count == 0) { using (var b = new SolidBrush(Th.Muted)) g.DrawString(plain, SK.Small, b, new RectangleF(0, 0, Width, Height)); return; }
        for (int i = 0; i < rows.Count; i++) {
            float y = i * RowH;
            SK.Text(g, rows[i][0], SK.Small, Th.Muted, new RectangleF(0, y, 104, RowH), StringAlignment.Near);
            SK.Text(g, rows[i][1], SK.Body, Th.Text, new RectangleF(108, y, Math.Max(10, Width - 108), RowH), StringAlignment.Near);
        }
    }
}

public class StickPanel : FormStack {
    CrossStudio st; bool loading; TToggle follow, curve, aim, ffn, ovr, fluid; SliderLine maxOff, zone, inner, smooth; ChipRow past; TButton fn, match;
    TText help, note, curveNote, maxNote, src; KvTable fsum; PadStick stick; Caption capFn, capPast;
    // Fortnite values PowerShell read (Read-FortnitePadValues + Get-CrossPadEffective). They apply while AutoOn.
    bool fAvail, fPad = true; int fZone = 33, fAim, fMaxPct, fScale, fExp, fSmooth = -1, fInner = -1;
    public event EventHandler FortniteModeChanged, CalibrateRequested, CalAccepted, CalDiscarded;
    TButton cal, calYes, calNo; TText calText;
    public TButton CalibrateButton { get { return cal; } }
    public string CalText { get { return calText.Text; } }
    public bool CalPending { get { return calYes.Visible; } }
    public string NoteText { get { return note.Text; } }
    public string SummaryText { get { return fsum.Raw; } }
    public KvTable SummaryTable { get { return fsum; } }
    public bool CurveOn { get { return curve.Checked; } }
    public TButton FortniteButton { get { return fn; } }
    public TButton MatchButton { get { return match; } }
    public TToggle FollowSwitch { get { return follow; } }
    public TToggle FollowFortniteSwitch { get { return ffn; } }
    public TToggle OverrideSwitch { get { return ovr; } }
    public SliderLine MaxSlider { get { return maxOff; } }
    public SliderLine ZoneSlider { get { return zone; } }
    public bool FollowFortnite { get { return ffn.Checked; } }
    public bool OverrideOn { get { return ovr.Checked; } }
    // Fortnite's values are in use: following them, a reading is there and Override is off.
    public bool AutoOn { get { return ffn.Checked && fAvail && !ovr.Checked; } }
    // Game height (px) the max offset is a share of (set by PowerShell: the game window, else the screen; 1080 until then).
    public int ScreenH = 1080;
    public StickPanel(CrossStudio s) {
        st = s; PadTop = 10;
        follow = new TToggle(); follow.Text = global::L.T("Follow the right stick"); Add(follow, 28, 4);
        help = new TText(); help.Wrap = true; help.Font = SK.Small; help.Text = global::L.T("Small stick moves float the crosshair. It comes back when you let go."); Add(help, 34, 10);
        capFn = Add(new Caption("Fortnite"), 20, 6);
        ffn = new TToggle(); ffn.Text = global::L.T("Follow Fortnite settings"); Add(ffn, 28, 4);
        fsum = new KvTable(); fsum.SetRows(null, global::L.T("Reads your Fortnite settings by itself.")); Add(fsum, 34, 6);
        ovr = new TToggle(); ovr.Text = global::L.T("Override (type my own values)"); Add(ovr, 28, 10);
        maxOff = Add(new SliderLine(global::L.T("Max offset"), "px", 0, 60), 34, 0);
        maxNote = new TText(); maxNote.Font = SK.Small; Add(maxNote, 18, 6);
        zone = Add(new SliderLine(global::L.T("Tweak zone"), "%", 5, 100), 34, 4);
        inner = Add(new SliderLine(global::L.T("Ignore drift"), "%", 0, 30), 34, 4);
        smooth = Add(new SliderLine(global::L.T("Smoothing"), "%", 0, 100), 34, 8);
        fluid = new TToggle(); fluid.Text = global::L.T("Fluid movement"); Add(fluid, 28, 8);
        capPast = Add(new Caption(global::L.T("Stick pushed past the zone")), 20, 6);
        past = Add(new ChipRow(global::L.T("Stays at edge"), global::L.T("Back to centre")), 30, 8);
        aim = new TToggle(); aim.Text = global::L.T("Only while aiming (LT)"); Add(aim, 28, 6);
        src = new TText(); src.Font = SK.Small; src.Wrap = true; Add(src, 30, 10);
        fn = new TButton(); fn.Text = global::L.T("Read Fortnite now"); fn.Font = SK.Body;
        match = new TButton(); match.Text = global::L.T("Match on screen"); match.Font = SK.Body;
        if (CrossStudio.GameUi) AddPair(fn, match, 34, 6); else Add(match, 34, 6);
        note = new TText(); note.Wrap = true; note.Font = SK.Small; note.Text = global::L.T("Hold the stick, raise Max offset until the ring meets the reticle."); Add(note, 34, 8);
        cal = Add(new TButton(), 34, 4); cal.Text = global::L.T("Calibrate from Fortnite"); cal.Font = SK.Body;
        calText = new TText(); calText.Wrap = true; calText.Font = SK.Small; calText.Text = global::L.T("In a match or Creative with the reticle visible: follow the steps under the centre."); Add(calText, 48, 4);
        calYes = new TButton(); calYes.Text = global::L.T("Use these values"); calYes.Font = SK.Body; calNo = new TButton(); calNo.Text = global::L.T("Discard"); calNo.Font = SK.Body;
        AddPair(calYes, calNo, 34, 12); calYes.Visible = calNo.Visible = false; Show(calYes, false);
        cal.Click += delegate { if (CalibrateRequested != null) CalibrateRequested(this, EventArgs.Empty); };
        calYes.Click += delegate { if (CalAccepted != null) CalAccepted(this, EventArgs.Empty); };
        calNo.Click += delegate { if (CalDiscarded != null) CalDiscarded(this, EventArgs.Empty); };
        curve = new TToggle(); curve.Text = global::L.T("Use my Controller curve"); Add(curve, 28, 2);
        curveNote = new TText(); curveNote.Font = SK.Small; curveNote.Text = global::L.T("Controller page > Response"); Add(curveNote, 18, 12);
        stick = Add(new PadStick(s), 104, 8);
        follow.CheckedChanged += delegate { if (!loading) { st.EditDoc(null, d => d.Pad = follow.Checked); } };
        maxOff.ValueChanged += delegate { if (!loading) SetMax(maxOff.Value, "pmax:" + maxOff.Gesture); };
        zone.ValueChanged += delegate { if (!loading) st.EditDoc("pzone:" + zone.Gesture, d => { d.PadZone = zone.Value; if (d.PadSource == 1) d.PadSource = 0; }); };
        inner.ValueChanged += delegate { if (!loading) st.EditDoc("pinner:" + inner.Gesture, d => d.PadInner = inner.Value); };
        smooth.ValueChanged += delegate { if (!loading) st.EditDoc("smooth:" + smooth.Gesture, d => d.PadSmooth = smooth.Value); };
        fluid.CheckedChanged += delegate { if (!loading) st.EditDoc(null, d => d.PadFluid = fluid.Checked); };
        past.Changed += delegate { if (!loading) st.EditDoc(null, d => d.PadPast = Math.Max(0, past.Selected)); };
        aim.CheckedChanged += delegate { if (!loading) st.EditDoc(null, d => d.PadAim = aim.Checked ? 1 : 0); };
        ffn.CheckedChanged += delegate { if (!loading) { Sync(); if (FortniteModeChanged != null) FortniteModeChanged(this, EventArgs.Empty); } };
        ovr.CheckedChanged += delegate { if (!loading) { Sync(); if (FortniteModeChanged != null) FortniteModeChanged(this, EventArgs.Empty); } };
        fn.Click += delegate { st.RaiseFortnite(); };
        match.Click += delegate { st.RaiseMatch(); };
        curve.CheckedChanged += delegate { if (!loading) st.RaiseCurve(curve.Checked); };
        if (!CrossStudio.GameUi) { Show(capFn, false); Show(ffn, false); Show(fsum, false); Show(ovr, false); Show(cal, false); Show(calText, false); }
    }
    // Max offset in px at the current game height -> stored as a share of the height (scales with the resolution).
    // While Fortnite's values are in use it is a calibration: kept with Fortnite's tweak scale, so it follows that scale too.
    public void SetMax(int px, string gesture) {
        int h = Math.Max(1, ScreenH); bool auto = AutoOn; int sc = fScale;
        st.EditDoc(gesture, d => {
            d.PadMax = Math.Max(0, Math.Min(200, px));
            d.PadMaxPct = px <= 0 ? 0 : Math.Max(1, Math.Min(2000, (int)Math.Round(px * 10000.0 / h)));
            if (auto) { d.PadSource = 2; d.PadCalScale = sc; } else { d.PadCalScale = 0; if (d.PadSource == 1) d.PadSource = 0; }
        });
    }
    // The values the overlay uses: the crosshair's own, with Fortnite's tweak zone / aiming / max offset when AutoOn.
    // Only the stick fields are copied (cheap: drawn on every paint of the stick indicator).
    public CrossDoc Effective() {
        var s = st.Doc; var d = new CrossDoc();
        d.Pad = s.Pad; d.PadInner = s.PadInner; d.PadPast = s.PadPast; d.PadSmooth = s.PadSmooth; d.PadZone = s.PadZone; d.PadAim = s.PadAim;
        d.PadMax = s.PadMax; d.PadMaxPct = s.PadMaxPct; d.PadCalScale = s.PadCalScale; d.PadSource = s.PadSource;
        d.PadExp100 = s.PadExp100;
        if (AutoOn) {
            d.Pad = s.Pad && fPad; d.PadZone = fZone; d.PadAim = fAim; d.PadMaxPct = fMaxPct;
            if (fInner >= 0) d.PadInner = fInner; if (fExp > 0) d.PadExp100 = fExp; if (fSmooth >= 0) d.PadSmooth = fSmooth;
            if (d.PadInner > d.PadZone - 2) d.PadInner = Math.Max(0, d.PadZone - 2);
        }
        return d;
    }
    // From PowerShell: the switches (app settings), whether a Fortnite reading is there, its summary and the values it gives.
    public void SetFortnite(bool followOn, bool overrideOn, bool available, string summary, bool tweakOn, int zonePct, int aimOnly, int maxPct, int scale100) { SetFortnite(followOn, overrideOn, available, summary, tweakOn, zonePct, aimOnly, maxPct, scale100, -1, 0, -1); }
    // ... with the calibration's measured drift / curve / smoothing (-1 / 0 = not measured).
    public void SetFortnite(bool followOn, bool overrideOn, bool available, string summary, bool tweakOn, int zonePct, int aimOnly, int maxPct, int scale100, int innerPct, int exp100, int smoothPct) {
        fInner = innerPct; fExp = exp100; fSmooth = smoothPct;
        loading = true;
        try {
            ffn.Checked = followOn; ovr.Checked = overrideOn; fAvail = available; fPad = tweakOn;
            fZone = Math.Max(5, Math.Min(100, zonePct)); fAim = aimOnly == 1 ? 1 : 0; fMaxPct = Math.Max(0, Math.Min(2000, maxPct)); fScale = Math.Max(0, Math.Min(2000, scale100));
            string txt = string.IsNullOrEmpty(summary) ? (followOn ? global::L.T("Fortnite settings not found: your own values are used.") : global::L.T("Off: your own values are used.")) : summary;
            fsum.SetRows(string.IsNullOrEmpty(summary) ? null : Pairs(summary), txt);
            SetRowHeight(fsum, fsum.Needed);
        } finally { loading = false; }
        Sync();
    }
    // The one-sentence reading of Fortnite's values as key / value rows: Dead zone 15% / Tweak zone 33% / Max offset 8 px /
    // Active always / Read 15:30. Anything it does not recognise gives no rows (the text is shown as it came).
    List<string[]> Pairs(string s) {
        try {
            var dz = Regex.Match(s, @"dead zone (\d+) %"); var tz = Regex.Match(s, @"Tweak zone (\d+) %(?: \([^)]*\))?, ([^.]+)\.");
            var mo = Regex.Match(s, @"Max offset ([\d.]+) % of the game height"); var rd = Regex.Match(s, @"Read ([0-9:]+)\.");
            if (!dz.Success || !tz.Success || !mo.Success) return null;
            double pct = double.Parse(mo.Groups[1].Value, CultureInfo.InvariantCulture);
            var l = new List<string[]>();
            l.Add(new string[] { global::L.T("Dead zone"), dz.Groups[1].Value + "%" });
            l.Add(new string[] { global::L.T("Tweak zone"), tz.Groups[1].Value + "%" });
            l.Add(new string[] { global::L.T("Max offset"), Math.Max(0, (int)Math.Round(pct * ScreenH / 100.0)) + " px" });
            l.Add(new string[] { global::L.T("Active", "xh"), global::L.T(tz.Groups[2].Value) });
            if (rd.Success) l.Add(new string[] { global::L.T("Read at"), rd.Groups[1].Value });
            if (s.Contains("Override is on")) l.Add(new string[] { global::L.T("Override"), global::L.T("On", "override") });
            if (s.Contains("Calibrated on screen")) l.Add(new string[] { global::L.T("Calibrated"), global::L.T("Yes") });
            return l;
        } catch { return null; }
    }
    public void SetNote(string text) { note.Text = text ?? ""; note.Invalidate(); }
    // Calibration: running (button text), and the before / after text with Use / Discard while a result waits.
    public void SetCalibrating(bool on) { cal.Text = on ? global::L.T("Stop calibrating") : global::L.T("Calibrate from Fortnite"); cal.Invalidate(); }
    public void SetCalResult(string text, bool pending) {
        calText.Text = text ?? ""; calText.Invalidate();
        calYes.Visible = calNo.Visible = pending; Show(calYes, pending); Relayout();
    }
    public void SetMatching(bool on) { match.Text = on ? global::L.T("Stop matching") : global::L.T("Match on screen"); match.Invalidate(); }
    public void SetCurve(bool on, string name) {
        loading = true; try { curve.Checked = on; } finally { loading = false; }
        curveNote.Text = string.IsNullOrEmpty(name) ? global::L.T("Controller page > Response") : global::L.F("Controller page > Response: {0}", name); curveNote.Invalidate();
    }
    public static string SourceText(int s) {
        return s == 1 ? global::L.T("Tweak zone copied from Fortnite. Max offset: typed by you.") : (s == 2 ? global::L.T("Max offset matched on screen.") : global::L.T("Values typed by you."));
    }
    public static string AutoSourceText(CrossDoc d) {
        bool cal = d != null && (d.PadCalScale > 0 || d.PadSource == 2) && d.PadMaxPct > 0;
        return cal ? global::L.T("From Fortnite, updates by itself. Max offset matched on screen (scales with the resolution).")
                   : global::L.T("From Fortnite, updates by itself. Max offset from Fortnite's tweak scale (share of the game height).");
    }
    public void Sync() {
        loading = true;
        try {
            var s = st.Doc; var d = Effective(); bool auto = AutoOn;
            int px = PadMath.MaxPx(d, ScreenH);
            follow.Checked = s.Pad; maxOff.Value = Math.Min(60, px); zone.Value = d.PadZone; inner.Value = d.PadInner; smooth.Value = d.PadSmooth; fluid.Checked = s.PadFluid;
            past.Selected = d.PadPast; aim.Checked = d.PadAim == 1;
            maxOff.Enabled = inner.Enabled = smooth.Enabled = fluid.Enabled = curve.Enabled = s.Pad;
            zone.Enabled = aim.Enabled = s.Pad && !auto;   // Fortnite's own values: shown, not typed (Override to type them)
            ovr.Enabled = ffn.Checked;
            double pct = 100.0 * px / Math.Max(1, ScreenH);
            maxNote.Text = global::L.F("{0}% of the game height ({1} px)", global::L.Num(pct, "0.00"), ScreenH); maxNote.Invalidate();
            src.Text = auto ? AutoSourceText(s) : SourceText(s.PadSource); src.Invalidate();
            fn.Text = ffn.Checked ? global::L.T("Read Fortnite now") : global::L.T("Copy from Fortnite"); fn.Invalidate();
        } finally { loading = false; }
        stick.Invalidate();
    }
}

// "Place" tab: where the centre is (the game's own window or the whole screen), a small nudge, and a centre check.
// These are app settings (not part of the crosshair): PowerShell stores them (crossCentreOn, crossNudgeX / Y).
public class PlacePanel : FormStack {
    CrossStudio st; bool loading; ChipRow mode; TNumber nx, ny; TButton check; TText now, help;
    public event EventHandler PlaceChanged, CheckRequested;
    public int CentreMode { get { return Math.Max(0, mode.Selected); } }   // 0 game window, 1 screen
    public int NudgeX { get { return nx.Value; } }
    public int NudgeY { get { return ny.Value; } }
    public string NowText { get { return now.Text; } }
    public TButton CheckButton { get { return check; } }
    static TNumber Num(string label) { var n = new TNumber(); n.Label = label; n.Suffix = "px"; n.Minimum = -50; n.Maximum = 50; return n; }
    public PlacePanel(CrossStudio s) {
        st = s; PadTop = 12;
        Add(new Caption(global::L.T("Centre on")), 20, 6);
        mode = Add(new ChipRow(global::L.T("Game window"), global::L.T("Screen")), 30, 6);
        now = new TText(); now.Font = SK.Small; now.Wrap = true; now.Text = global::L.T("Screen centre."); Add(now, 34, 12);
        Add(new Caption(global::L.T("Nudge")), 20, 6);
        nx = Num(global::L.T("Left / right")); ny = Num(global::L.T("Up / down")); AddPair(nx, ny, 32, 12);
        check = Add(new TButton(), 34, 6); check.Text = global::L.T("Centre check"); check.Font = SK.Body;
        help = new TText(); help.Font = SK.Small; help.Wrap = true; help.Text = global::L.T("Thin lines cross at the exact centre for 3 s."); Add(help, 30, 8);
        mode.Changed += delegate { if (!loading && PlaceChanged != null) PlaceChanged(this, EventArgs.Empty); };
        nx.ValueChanged += delegate { if (!loading && PlaceChanged != null) PlaceChanged(this, EventArgs.Empty); };
        ny.ValueChanged += delegate { if (!loading && PlaceChanged != null) PlaceChanged(this, EventArgs.Empty); };
        check.Click += delegate { if (CheckRequested != null) CheckRequested(this, EventArgs.Empty); };
    }
    public void SetValues(int centreMode, int x, int y) {
        loading = true;
        try { mode.Selected = Math.Max(0, Math.Min(1, centreMode)); nx.Value = Math.Max(-50, Math.Min(50, x)); ny.Value = Math.Max(-50, Math.Min(50, y)); }
        finally { loading = false; }
        mode.Invalidate(); nx.Invalidate(); ny.Invalidate();
    }
    public void SetNow(string text) { now.Text = text ?? ""; now.Invalidate(); }
}

// A key field for weapon keys: click, then press a key or a side mouse button (no modifier needed, unlike HotkeyBox:
// weapon keys are plain keys like 1, Tab or Mouse 4). Backspace / Delete clears, Esc cancels.
public class KeyCapture : SCtl {
    public int Vk; public string KeyText = ""; public string Caption = ""; bool cap;
    public event EventHandler Committed;
    public bool Capturing { get { return cap; } }
    public KeyCapture() { Size = new Size(160, 34); SetStyle(ControlStyles.Selectable, true); TabStop = true; Cursor = Cursors.Hand; }
    public void SetKey(int vk, string text) { Vk = Math.Max(0, Math.Min(255, vk)); KeyText = vk > 0 ? (string.IsNullOrEmpty(text) ? VkName(vk) : text) : ""; Invalidate(); }
    // Readable name of a virtual-key code (the same labels as Fortnite's keys where they exist).
    public static string VkName(int vk) {
        if (vk >= 0x41 && vk <= 0x5A) return ((char)vk).ToString();
        if (vk >= 0x30 && vk <= 0x39) return ((char)vk).ToString();
        if (vk >= 0x70 && vk <= 0x87) return "F" + (vk - 0x6F);
        if (vk >= 0x60 && vk <= 0x69) return "Num " + (vk - 0x60); /*i18n-ok*/
        switch (vk) {
            case 0x01: return "Mouse L"; case 0x02: return "Mouse R"; case 0x04: return "Mouse M"; case 0x05: return "Mouse 4"; case 0x06: return "Mouse 5"; // i18n: keys#key
            case 0x09: return "Tab"; case 0x20: return "Space"; case 0x14: return "Caps"; case 0x10: case 0xA0: return "L-Shift"; case 0xA1: return "R-Shift"; // i18n: keys#key
            case 0x11: case 0xA2: return "L-Ctrl"; case 0xA3: return "R-Ctrl"; case 0x12: case 0xA4: return "L-Alt"; case 0xA5: return "R-Alt"; // i18n: keys#key
            case 0x26: return "Up"; case 0x28: return "Down"; case 0x25: return "Left"; case 0x27: return "Right"; // i18n: keys#key
        } // i18n: keys#key
        return "Key " + vk; /*i18n-ok*/
    }
    void Begin() { cap = true; Focus(); Invalidate(); }
    void End(int vk) {
        cap = false;
        if (vk >= 0) { Vk = vk; KeyText = vk > 0 ? VkName(vk) : ""; if (Committed != null) Committed(this, EventArgs.Empty); }
        Invalidate();
    }
    protected override bool IsInputKey(Keys k) { return true; }
    protected override void OnMouseDown(MouseEventArgs e) {
        base.OnMouseDown(e);
        if (!cap) { if (e.Button == MouseButtons.Left) Begin(); return; }
        if (e.Button == MouseButtons.XButton1) End(0x05); else if (e.Button == MouseButtons.XButton2) End(0x06); else if (e.Button == MouseButtons.Middle) End(0x04);
    }
    protected override void OnKeyDown(KeyEventArgs e) {
        base.OnKeyDown(e);
        if (!cap) { if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space) Begin(); return; }
        e.Handled = true; e.SuppressKeyPress = true;
        if (e.KeyCode == Keys.Escape) { End(-1); return; }
        if (e.KeyCode == Keys.Back || e.KeyCode == Keys.Delete) { End(0); return; }
        int vk = (int)e.KeyCode;
        if (vk == 0x10) vk = 0xA0; else if (vk == 0x11) vk = 0xA2; else if (vk == 0x12) vk = 0xA4;
        End(vk);
    }
    protected override void OnLostFocus(EventArgs e) { base.OnLostFocus(e); if (cap) End(-1); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        SK.Box(g, new RectangleF(0.5f, 0.5f, Width - 1, Height - 1), 8, Th.Card2, cap ? Th.AccLine : Th.Line);
        SK.Text(g, Caption, SK.Small, Th.Muted, new RectangleF(10, 0, Width - 20, Height), StringAlignment.Near);
        string v = cap ? global::L.T("Press a key...") : (Vk > 0 ? (KeyText.Length > 1 ? global::L.T(KeyText, "key") : KeyText) : global::L.T("None", "key"));
        SK.Text(g, v, SK.BodyB, cap ? Th.AccLine : (Vk > 0 ? Th.Text : Th.Muted), new RectangleF(10, 0, Width - 20, Height), StringAlignment.Far);
    }
}

// "Keys" tab: switch to one of My crosshairs with each weapon-slot key (filled from the player's own Fortnite keys),
// and the Fortnite keys that were found. App settings: PowerShell stores them (crossSlotsOn, crossSlots).
public class KeysPanel : FormStack {
    CrossStudio st; bool loading; TToggle on; TText help, list, padList; TButton reread, fill, padBtn; TCombo padLayout;
    readonly KeyCapture[] keys = new KeyCapture[5]; readonly TCombo[] picks = new TCombo[5];
    public event EventHandler SlotsChanged, ReadRequested, FillRequested, PadRequested, PadLayoutChanged;
    public TButton PadButton { get { return padBtn; } }
    public TCombo PadLayout { get { return padLayout; } }
    public string PadListText { get { return padList.Text; } }
    // The controller buttons (Fortnite's own, read-only): list text + the layout shown (0 Xbox, 1 PlayStation, 2 Switch).
    public void SetPad(string text, int layout) {
        loading = true;
        try { padList.Text = text ?? ""; padList.Invalidate(); padLayout.SelectedIndex = Math.Max(0, Math.Min(2, layout)); padLayout.Invalidate(); }
        finally { loading = false; }
    }
    public bool SwitchOn { get { return on.Checked; } }
    public TToggle Switch { get { return on; } }
    public string ListText { get { return list.Text; } }
    public int SlotVk(int i) { return keys[i].Vk; }
    public string SlotKeyText(int i) { return keys[i].KeyText; }
    public int SlotPick(int i) { return Math.Max(0, picks[i].SelectedIndex); }   // 0 = the normal crosshair
    public KeyCapture SlotKey(int i) { return keys[i]; }
    public TCombo SlotCombo(int i) { return picks[i]; }
    public TButton ReadButton { get { return reread; } }
    public TButton FillButton { get { return fill; } }
    public KeysPanel(CrossStudio s) {
        st = s; PadTop = 10;
        on = new TToggle(); on.Text = global::L.T("Switch with weapon keys"); Add(on, 28, 4);
        help = new TText(); help.Wrap = true; help.Font = SK.Small; help.Text = global::L.T("Each weapon key shows one of My crosshairs."); Add(help, 40, 10);
        for (int i = 0; i < 5; i++) {
            keys[i] = new KeyCapture(); keys[i].Caption = global::L.F("Slot {0}", i + 1);
            picks[i] = new TCombo(); picks[i].Items.Add(global::L.T("Normal", "xh")); picks[i].SelectedIndex = 0;
            AddPair(keys[i], picks[i], 34, 6);
            keys[i].Committed += delegate { if (!loading && SlotsChanged != null) SlotsChanged(this, EventArgs.Empty); };
            picks[i].SelectionChangeCommitted += delegate { if (!loading && SlotsChanged != null) SlotsChanged(this, EventArgs.Empty); };
        }
        var keysCap = Add(new Caption(global::L.T("Your Fortnite keys")), 20, 6);
        list = new TText(); list.Wrap = true; list.Font = SK.Small; list.Text = global::L.T("Not read yet."); Add(list, 150, 8);
        reread = new TButton(); reread.Text = global::L.T("Re-read"); reread.Font = SK.Body; fill = new TButton(); fill.Text = global::L.T("Copy PC keys from Fortnite"); fill.Font = SK.Body;
        AddPair(reread, fill, 34, 10);
        var padCap = Add(new Caption(global::L.T("Fortnite controller buttons")), 20, 14);
        padList = new TText(); padList.Wrap = true; padList.Font = SK.Small; padList.Text = global::L.T("Not copied yet. They become the button mapping of the controller overlay."); Add(padList, 150, 8);
        padLayout = new TCombo(); padLayout.Items.Add("Xbox"); padLayout.Items.Add("PlayStation"); padLayout.Items.Add("Switch"); padLayout.SelectedIndex = 0; /*i18n-ok*/
        padBtn = new TButton(); padBtn.Text = global::L.T("Copy controller buttons from Fortnite"); padBtn.Font = SK.Body;
        AddPair(padBtn, padLayout, 34, 10);
        padBtn.Click += delegate { if (PadRequested != null) PadRequested(this, EventArgs.Empty); };
        padLayout.SelectionChangeCommitted += delegate { if (!loading && PadLayoutChanged != null) PadLayoutChanged(this, EventArgs.Empty); };
        on.CheckedChanged += delegate { if (!loading && SlotsChanged != null) SlotsChanged(this, EventArgs.Empty); };
        reread.Click += delegate { if (ReadRequested != null) ReadRequested(this, EventArgs.Empty); };
        fill.Click += delegate { if (FillRequested != null) FillRequested(this, EventArgs.Empty); };
        if (!CrossStudio.GameUi) { Show(keysCap, false); Show(list, false); Show(reread, false); Show(padCap, false); Show(padList, false); Show(padBtn, false); }
    }
    // items = My crosshairs names; vk / text / pick per slot (pick 0 = normal crosshair, n = items[n-1]).
    public void SetSlots(bool switchOn, int[] vk, string[] text, string[] items, int[] pick) {
        loading = true;
        try {
            on.Checked = switchOn;
            for (int i = 0; i < 5; i++) {
                keys[i].SetKey(vk != null && i < vk.Length ? vk[i] : 0, text != null && i < text.Length ? text[i] : "");
                picks[i].Items.Clear(); picks[i].Items.Add(global::L.T("Normal", "xh"));
                if (items != null) foreach (var n in items) picks[i].Items.Add(n ?? "");
                int p = pick != null && i < pick.Length ? pick[i] : 0;
                picks[i].SelectedIndex = (p >= 0 && p < picks[i].Items.Count) ? p : 0;
                picks[i].Invalidate();
            }
        } finally { loading = false; }
    }
    public void SetList(string text) { list.Text = text ?? ""; list.Invalidate(); }
}

// Presets "Look" tab: one value for the whole crosshair, whatever it is made of.
public class QuickPanel : FormStack {
    CrossStudio st; bool loading;
    Caption capCol; SwatchRow sw; TButton bPic; SliderLine sSize, sThick, sGap, sOp; TToggle tOut, tShadow;
    public TToggle OutlineSwitch { get { return tOut; } }
    public TToggle ShadowSwitch { get { return tShadow; } }
    public QuickPanel(CrossStudio s) {
        st = s; PadTop = 4;
        capCol = Add(new Caption(global::L.T("Colour")), 18, 2); sw = Add(new SwatchRow(), 30, 8);
        bPic = Add(new TButton(), 34, 12); bPic.Text = global::L.T("Choose another picture…"); bPic.Font = SK.Body;
        sSize = Add(new SliderLine(global::L.T("Size"), "px", 1, 40), 32, 2);
        sThick = Add(new SliderLine(global::L.T("Thickness"), "px", 1, 12), 32, 2);
        sGap = Add(new SliderLine(global::L.T("Centre gap"), "px", 0, 30), 32, 2);
        sOp = Add(new SliderLine(global::L.T("Opacity"), "%", 10, 100), 32, 6);
        tOut = new TToggle(); tOut.Text = global::L.T("Outline"); tShadow = new TToggle(); tShadow.Text = global::L.T("Shadow");
        AddPair(tOut, tShadow, 28, 0);
        sw.Changed += delegate { if (!loading) st.SimpleSet("color", 0, sw.Value, "s-col:" + sw.Gesture); };
        sSize.ValueChanged += delegate { if (!loading) st.SimpleSet("size", sSize.Value, Color.Empty, "s-size:" + sSize.Gesture); };
        sThick.ValueChanged += delegate { if (!loading) st.SimpleSet("thick", sThick.Value, Color.Empty, "s-th:" + sThick.Gesture); };
        sGap.ValueChanged += delegate { if (!loading) st.SimpleSet("gap", sGap.Value, Color.Empty, "s-gap:" + sGap.Gesture); };
        sOp.ValueChanged += delegate { if (!loading) st.SimpleSet("op", sOp.Value, Color.Empty, "s-op:" + sOp.Gesture); };
        tOut.CheckedChanged += delegate { if (!loading) st.SimpleSet("outline", tOut.Checked ? 1 : 0, Color.Empty, null); };
        tShadow.CheckedChanged += delegate { if (!loading) st.SimpleSet("shadow", tShadow.Checked ? 1 : 0, Color.Empty, null); };
        bPic.Click += delegate { st.RequestImage(-2); };
    }
    public void Bind() {
        loading = true;
        try {
            var d = st.Doc; bool img = d.Mode == 2;
            int v, mn, mx;
            Show(capCol, !img); Show(sw, !img); Show(bPic, img);
            bool has = st.SimpleGet("size", out v, out mn, out mx); Show(sSize, has);
            if (has) { sSize.Suffix = img ? "%" : "px"; sSize.Slider.Minimum = mn; sSize.Slider.Maximum = mx; sSize.Value = v; sSize.Invalidate(); }
            has = st.SimpleGet("thick", out v, out mn, out mx); Show(sThick, has); if (has) sThick.Value = v;
            has = st.SimpleGet("gap", out v, out mn, out mx); Show(sGap, has); if (has) sGap.Value = v;
            has = st.SimpleGet("op", out v, out mn, out mx); Show(sOp, has); if (has) { sOp.Slider.Minimum = mn; sOp.Value = v; }
            has = st.SimpleGet("outline", out v, out mn, out mx); Show(tOut, has); if (has) tOut.Checked = v != 0;
            has = st.SimpleGet("shadow", out v, out mn, out mx); Show(tShadow, has); if (has) tShadow.Checked = v != 0;
            sw.Value = st.CurrentColor();
        } finally { loading = false; }
        Relayout();
    }
}

// ---------------------------------------------------------------- Editor parts
public class LayerList : SCtl {
    CrossStudio st; int hover = -1, hoverFoot = -1, scroll; const int RowH = 30; TextBox ed; int edIdx = -1;
    static readonly string[] FootIcons = { "up", "down", "dup", "trash" };
    static readonly string[] FootTips = { "Move up", "Move down", "Duplicate (Ctrl+D)", "Delete (Del)" }; // i18n: keys
    public LayerList(CrossStudio s) { st = s; SetStyle(ControlStyles.Selectable, true); TabStop = true; }
    int Count { get { return st.Doc.Layers.Count; } }
    Rectangle ListR { get { return new Rectangle(0, 0, Width, Height - 38); } }
    Rectangle FootR(int i) { return new Rectangle(i * 30, Height - 32, 28, 28); }
    int RowAt(int y) { if (y < 0 || y >= ListR.Bottom) return -1; return (y + scroll) / RowH; }
    bool FootEnabled(int i) {
        int sel = st.Selected; if (sel < 0) return false;
        if (i == 0) return sel < Count - 1; if (i == 1) return sel > 0; if (i == 2) return Count < CrossDoc.MaxLayers; return true;
    }
    public void EnsureVisible() {
        int sel = st.Selected; if (sel < 0) return; int row = Count - 1 - sel; int lh = ListR.Height;
        if (row * RowH < scroll) scroll = row * RowH; else if ((row + 1) * RowH > scroll + lh) scroll = (row + 1) * RowH - lh;
        ClampScroll();
    }
    void ClampScroll() { scroll = Math.Max(0, Math.Min(scroll, Math.Max(0, (Count + 1) * RowH - ListR.Height))); }
    protected override void OnMouseMove(MouseEventArgs e) {
        int h = RowAt(e.Y), f = -1;
        for (int i = 0; i < 4; i++) if (FootR(i).Contains(e.Location)) f = i;
        if (h != hover || f != hoverFoot) { hover = h; hoverFoot = f; Invalidate(); }
        Cursor = (h >= 0 && h <= Count) || (f >= 0 && FootEnabled(f)) ? Cursors.Hand : Cursors.Default;
        base.OnMouseMove(e);
    }
    protected override void OnMouseLeave(EventArgs e) { hover = -1; hoverFoot = -1; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseWheel(MouseEventArgs e) {
        scroll -= e.Delta / 120 * RowH; ClampScroll(); Invalidate();
        var h = e as HandledMouseEventArgs; if (h != null) h.Handled = true;
    }
    protected override void OnMouseDown(MouseEventArgs e) {
        base.OnMouseDown(e); Focus();
        if (e.Button != MouseButtons.Left) return;
        for (int i = 0; i < 4; i++) if (FootR(i).Contains(e.Location)) {
            if (!FootEnabled(i)) return;
            if (i == 0) st.MoveSelected(1); else if (i == 1) st.MoveSelected(-1); else if (i == 2) st.DuplicateSelected(); else st.DeleteSelected();
            return;
        }
        int row = RowAt(e.Y); if (row < 0) return;
        if (row < Count) {
            int idx = Count - 1 - row;
            if (e.X < 30) st.ToggleVisible(idx); else st.Select(idx);
        } else if (row == Count) {
            int y = row * RowH - scroll + RowH;
            st.OpenAddMenu(this, new Point(4, y));
        }
    }
    protected override void OnMouseDoubleClick(MouseEventArgs e) {
        base.OnMouseDoubleClick(e);
        int row = RowAt(e.Y);
        if (row >= 0 && row < Count && e.X >= 30) BeginRename(Count - 1 - row);
    }
    public void BeginRename(int idx) {
        if (ed != null || idx < 0 || idx >= Count) return;
        edIdx = idx; int row = Count - 1 - idx;
        ed = new TextBox(); ed.BorderStyle = BorderStyle.None; ed.BackColor = Th.Card2; ed.ForeColor = Th.Text; ed.Font = SK.Body; ed.MaxLength = 32;
        ed.Text = st.Doc.Layers[idx].Name;
        ed.SetBounds(56, row * RowH - scroll + (RowH - ed.PreferredHeight) / 2, Width - 64, ed.PreferredHeight);
        Controls.Add(ed); ed.Focus(); ed.SelectAll();
        ed.KeyDown += (s, k) => {
            if (k.KeyCode == Keys.Enter) { EndRename(true); k.SuppressKeyPress = true; }
            else if (k.KeyCode == Keys.Escape) { EndRename(false); k.SuppressKeyPress = true; }
        };
        ed.LostFocus += (s, a) => EndRename(true);
    }
    void EndRename(bool ok) {
        if (ed == null) return;
        TextBox t = ed; ed = null; string name = t.Text;
        Controls.Remove(t); BeginInvoke((Action)(() => t.Dispose()));
        if (ok) st.Rename(edIdx, name);
        Invalidate();
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        int n = Count; var lr = ListR; ClampScroll();
        g.SetClip(lr);
        for (int row = 0; row <= n; row++) {
            int y = row * RowH - scroll; if (y + RowH < 0 || y > lr.Bottom) continue;
            var rr = new RectangleF(0.5f, y + 1, Width - 1, RowH - 2);
            if (row < n) {
                int idx = n - 1 - row; var L = st.Doc.Layers[idx]; bool sel = idx == st.Selected;
                if (sel) SK.Box(g, rr, 7, Th.Card2, Th.Mix(Th.Line, Th.Accent, 0.3f));
                else if (hover == row) SK.Box(g, rr, 7, Th.Mix(Th.Card, Th.Card2, 0.6f), Color.Transparent);
                Glyph.Draw(g, L.Visible ? "eye" : "eyeoff", new RectangleF(8, y + 7, 16, 16), L.Visible ? (sel || hover == row ? Th.Text : Th.Muted) : Th.Mix(Th.Muted, Th.Card, 0.3f));
                Glyph.Draw(g, L.Type, new RectangleF(32, y + 8, 14, 14), L.Type == "image" ? Th.Muted : Th.Mix(L.Color, Th.Text, 0.15f));
                if (!(ed != null && edIdx == idx)) {
                    float right = Width - 6;
                    if (L.Copies > 1) { string c = "×" + L.Copies; SK.Text(g, c, SK.Small, Th.Muted, new RectangleF(Width - 34, y, 28, RowH), StringAlignment.Far); right -= 30; }
                    SK.Text(g, CrossLayer.Label(L.Name), sel ? SK.BodyB : SK.Body, L.Visible ? Th.Text : Th.Muted, new RectangleF(54, y, right - 54, RowH), StringAlignment.Near);
                }
            } else if (n < CrossDoc.MaxLayers) {
                Color c = hover == row ? Th.Text : Th.Muted;
                Glyph.Draw(g, "plus", new RectangleF(8, y + 7, 16, 16), c);
                SK.Text(g, global::L.T("Add a shape"), SK.Body, c, new RectangleF(32, y, Width - 38, RowH), StringAlignment.Near);
            }
        }
        g.ResetClip();
        for (int i = 0; i < 4; i++) {
            var r = FootR(i); bool en = FootEnabled(i);
            if (en && hoverFoot == i) SK.Box(g, new RectangleF(r.X + 0.5f, r.Y + 0.5f, r.Width - 1, r.Height - 1), 6, Th.Card2, Color.Transparent);
            Glyph.Draw(g, FootIcons[i], new RectangleF(r.X + 6, r.Y + 6, 16, 16), en ? (hoverFoot == i ? Th.Text : Th.Mix(Th.Muted, Th.Text, 0.3f)) : Th.Mix(Th.Muted, Th.Card, 0.55f));
        }
        string tip = hoverFoot >= 0 && FootEnabled(hoverFoot) ? global::L.T(FootTips[hoverFoot]) : global::L.F("{0} / {1} layers", n, CrossDoc.MaxLayers);
        SK.Text(g, tip, SK.Small, Th.Muted, new RectangleF(Width - 130, Height - 32, 130, 28), StringAlignment.Far);
    }
}

// Settings of the selected layer: the common ones first, position / outline / arms under "More settings".
public class LayerInspector : FormStack {
    CrossStudio st; bool loading;
    Caption capCol, capPos, capOut, capArms, capMirror, capText, capArc; SwatchRow sw;
    SliderLine sLen, sThick, sGap, sSize, sW, sH, sST, sScale, sOp, sDot, sRot;
    TToggle tOut, tShadow, tDot, tRound, tFill, tBold; TButton bImg; FoldHeader more; ChipRow cCopies; TTextField fText;
    TNumber nX, nY, nRot, nScl, nOW, nStart, nSweep; TColorField cOut; TArms arms;
    static TToggle Tog(string t) { var x = new TToggle(); x.Text = t; return x; }
    static TNumber Num(string label, string suffix, int min, int max) { var n = new TNumber(); n.Label = label; n.Suffix = suffix; n.Minimum = min; n.Maximum = max; return n; }
    public LayerInspector(CrossStudio s) {
        st = s; PadTop = 12; Empty = global::L.T("No layer selected"); EmptySub = global::L.T("Add one with the bar under the preview");
        capText = Add(new Caption(global::L.T("Text")), 20, 6); fText = Add(new TTextField(), 32, 12);
        capCol = Add(new Caption(global::L.T("Colour")), 20, 6); sw = Add(new SwatchRow(), 30, 14);
        bImg = Add(new TButton(), 34, 14); bImg.Text = global::L.T("Replace picture…"); bImg.Font = SK.Body;
        sLen = Add(new SliderLine(global::L.T("Length"), "px", 0, 40), 34, 6);
        sThick = Add(new SliderLine(global::L.T("Thickness"), "px", 1, 12), 34, 6);
        sGap = Add(new SliderLine(global::L.T("Gap"), "px", 0, 30), 34, 6);
        sSize = Add(new SliderLine(global::L.T("Size"), "px", 1, 40), 34, 6);
        sW = Add(new SliderLine(global::L.T("Width"), "px", 1, 120), 34, 6);
        sH = Add(new SliderLine(global::L.T("Height"), "px", 1, 120), 34, 6);
        sST = Add(new SliderLine(global::L.T("Thickness"), "px", 1, 12), 34, 6);
        sScale = Add(new SliderLine(global::L.T("Size"), "%", 10, 400), 34, 6);
        sRot = Add(new SliderLine(global::L.T("Rotation"), "°", -180, 180), 34, 6);
        sOp = Add(new SliderLine(global::L.T("Opacity"), "%", 0, 100), 34, 12);
        capArc = Add(new Caption(global::L.T("Arc: start and length")), 20, 6);
        nStart = Num(global::L.T("Start", "xh"), "°", -180, 180); nSweep = Num(global::L.T("Length"), "°", 10, 360); nSweep.Step = 5; nStart.Step = 5; AddPair(nStart, nSweep, 32, 12);
        capMirror = Add(new Caption(global::L.T("Copies around the centre")), 20, 6);
        cCopies = Add(new ChipRow("1", "2", "3", "4"), 30, 12);
        tOut = Add(Tog(global::L.T("Outline")), 28, 6);
        tShadow = Add(Tog(global::L.T("Soft shadow")), 28, 8);
        tDot = Add(Tog(global::L.T("Centre dot")), 28, 6);
        sDot = Add(new SliderLine(global::L.T("Dot size"), "px", 1, 12), 34, 8);
        tRound = Add(Tog(global::L.T("Rounded ends")), 28, 8);
        tFill = Add(Tog(global::L.T("Filled")), 28, 8);
        tBold = Add(Tog(global::L.T("Bold")), 28, 8);
        more = Add(new FoldHeader(global::L.T("More settings")), 32, 8);
        capPos = Add(new Caption(global::L.T("Position and rotation")), 20, 6);
        nX = Num(global::L.T("Left / right"), "px", -500, 500); nY = Num(global::L.T("Up / down"), "px", -500, 500); AddPair(nX, nY, 32, 8);
        nRot = Num(global::L.T("Rotate"), "°", -180, 180); nScl = Num(global::L.T("Scale"), "%", 10, 400); nScl.Step = 5; AddPair(nRot, nScl, 32, 14);
        capOut = Add(new Caption(global::L.T("Outline colour and width")), 20, 6);
        cOut = new TColorField(); nOW = Num(global::L.T("Width"), "px", 1, 6); AddPair(cOut, nOW, 32, 14);
        capArms = Add(new Caption(global::L.T("Arms (click one to hide it)")), 20, 6);
        arms = Add(new TArms(), 32, 10);

        sw.Changed += delegate { E("col", sw.Gesture, L => L.Color = sw.Value); };
        fText.ValueChanged += delegate { E(null, 0, L => L.Text = fText.Value); };
        sLen.ValueChanged += delegate { E("len", sLen.Gesture, L => L.Length = sLen.Value); };
        sThick.ValueChanged += delegate { E("thick", sThick.Gesture, L => L.Thickness = sThick.Value); };
        sGap.ValueChanged += delegate { E("gap", sGap.Gesture, L => L.Gap = sGap.Value); };
        sSize.ValueChanged += delegate { E("size", sSize.Gesture, L => L.Size = sSize.Value); };
        sW.ValueChanged += delegate { E("w", sW.Gesture, L => { int was = L.Width; L.Width = sW.Value; if ((L.Type == "circle" || L.Type == "arc") && st.LinkCircle && L.Height == was) L.Height = sW.Value; }); };
        sH.ValueChanged += delegate { E("h", sH.Gesture, L => L.Height = sH.Value); };
        sST.ValueChanged += delegate { E("sthick", sST.Gesture, L => L.Thickness = sST.Value); };
        sScale.ValueChanged += delegate { E("scale", sScale.Gesture, L => L.Scale = sScale.Value); };
        sRot.ValueChanged += delegate { E("srot", sRot.Gesture, L => L.Rotation = sRot.Value); };
        sOp.ValueChanged += delegate { E("op", sOp.Gesture, L => L.Opacity = sOp.Value); };
        sDot.ValueChanged += delegate { E("cdot", sDot.Gesture, L => L.DotSize = sDot.Value); };
        nStart.ValueChanged += delegate { E("start", nStart.Gesture, L => L.Start = nStart.Value); };
        nSweep.ValueChanged += delegate { E("sweep", nSweep.Gesture, L => L.Sweep = nSweep.Value); };
        cCopies.Changed += delegate { E(null, 0, L => L.Copies = cCopies.Selected + 1); };
        tOut.CheckedChanged += delegate { E(null, 0, L => L.OutlineOn = tOut.Checked); };
        tShadow.CheckedChanged += delegate { E(null, 0, L => L.ShadowOn = tShadow.Checked); };
        tDot.CheckedChanged += delegate { E(null, 0, L => L.DotOn = tDot.Checked); };
        tRound.CheckedChanged += delegate { E(null, 0, L => L.Style = tRound.Checked ? "round" : "rect"); };
        tFill.CheckedChanged += delegate { E(null, 0, L => L.Filled = tFill.Checked); };
        tBold.CheckedChanged += delegate { E(null, 0, L => L.Bold = tBold.Checked); };
        nX.ValueChanged += delegate { E("x", nX.Gesture, L => L.X = nX.Value); };
        nY.ValueChanged += delegate { E("y", nY.Gesture, L => L.Y = nY.Value); };
        nRot.ValueChanged += delegate { E("rot", nRot.Gesture, L => L.Rotation = nRot.Value); };
        nScl.ValueChanged += delegate { E("scl", nScl.Gesture, L => L.Scale = nScl.Value); };
        cOut.ColorChanged += delegate { E("ocol", cOut.Gesture, L => L.OutlineColor = cOut.Value); };
        nOW.ValueChanged += delegate { E("ow", nOW.Gesture, L => L.OutlineWidth = nOW.Value); };
        arms.Changed += delegate { E(null, 0, L => { L.ArmTop = arms.Arms[0]; L.ArmRight = arms.Arms[1]; L.ArmBottom = arms.Arms[2]; L.ArmLeft = arms.Arms[3]; }); };
        more.Toggled += delegate { st.MoreOpen = more.Open; Bind(); };
        bImg.Click += delegate { st.RequestImage(st.Selected); };
    }
    void E(string key, int gesture, Action<CrossLayer> f) { if (loading) return; st.EditSel(key == null ? null : key + ":" + gesture, f, key == null); }
    Control[] All { get { return new Control[] { capText, fText, capCol, sw, bImg, sLen, sThick, sGap, sSize, sW, sH, sST, sScale, sRot, sOp, capArc, nStart, capMirror, cCopies, tOut, tShadow, tDot, sDot, tRound, tFill, tBold, more, capPos, nX, nRot, capOut, cOut, capArms, arms }; } }
    public void Bind() {
        loading = true;
        try {
            var L = st.SelLayer;
            if (L == null) { foreach (Control c in All) Show(c, false); }
            else {
                string t = L.Type; bool lines = t == "lines", line = t == "line", dot = t == "dot", img = t == "image", text = t == "text", arc = t == "arc", chev = t == "chevron";
                bool box = t == "circle" || t == "rect" || t == "triangle" || arc || chev, fillable = t == "circle" || t == "rect" || t == "triangle", mo = st.MoreOpen;
                Show(capText, text); Show(fText, text);
                Show(capCol, !img); Show(sw, !img); Show(bImg, img);
                Show(sLen, lines || line); Show(sThick, lines || line); Show(sGap, lines); Show(sSize, dot || text);
                Show(sW, box); Show(sH, box); Show(sST, box && !(fillable && L.Filled)); Show(sScale, img); Show(sRot, img || text || line || arc || chev || t == "triangle" || t == "rect");
                Show(sOp, true);
                Show(capArc, arc); Show(nStart, arc);
                Show(capMirror, true); Show(cCopies, true);
                Show(tOut, !img); Show(tShadow, !img); Show(tDot, lines); Show(sDot, lines && L.DotOn); Show(tRound, lines || dot || line || arc || chev); Show(tFill, fillable); Show(tBold, text);
                Show(more, true); Show(capPos, mo); Show(nX, mo); Show(nRot, mo);
                Show(capOut, mo && !img && (L.OutlineOn || L.ShadowOn)); Show(cOut, mo && !img && (L.OutlineOn || L.ShadowOn)); Show(capArms, mo && lines); Show(arms, mo && lines);
                more.Open = mo;
                sW.Label = global::L.T("Width"); sSize.Label = text ? global::L.T("Letter size") : global::L.T("Size");
                sLen.Slider.Maximum = line ? 120 : 40; sSize.Slider.Maximum = text ? 60 : 40;
                fText.Value = L.Text; sw.Value = L.Color; sLen.Value = L.Length; sThick.Value = L.Thickness; sGap.Value = L.Gap; sSize.Value = L.Size;
                sW.Value = L.Width; sH.Value = L.Height; sST.Value = L.Thickness; sScale.Value = L.Scale; sRot.Value = L.Rotation; sOp.Value = L.Opacity; sDot.Value = L.DotSize;
                nStart.Value = L.Start; nSweep.Value = L.Sweep; cCopies.Selected = Math.Max(0, Math.Min(3, L.Copies - 1));
                tOut.Checked = L.OutlineOn; tShadow.Checked = L.ShadowOn; tDot.Checked = L.DotOn; tRound.Text = dot ? global::L.T("Round dot") : global::L.T("Rounded ends"); tRound.Checked = L.Style == "round"; tFill.Checked = L.Filled; tBold.Checked = L.Bold;
                nX.Value = L.X; nY.Value = L.Y; nRot.Value = L.Rotation; nScl.Value = L.Scale; cOut.Value = L.OutlineColor; nOW.Value = L.OutlineWidth;
                arms.Arms = new bool[] { L.ArmTop, L.ArmRight, L.ArmBottom, L.ArmLeft }; arms.Invalidate();
            }
        } finally { loading = false; }
        Relayout();
    }
}

// Editor "Shape" tab: the layers, then the settings of the selected one.
public class DrawPanel : SCtl {
    public LayerList List; public LayerInspector Insp; Caption cap;
    public DrawPanel(CrossStudio s) {
        BackColor = Th.Card;
        cap = new Caption(global::L.T("Layers")); cap.Note = global::L.T("top is in front");
        List = new LayerList(s); Insp = new LayerInspector(s);
        Controls.AddRange(new Control[] { cap, List, Insp });
    }
    protected override void OnResize(EventArgs e) {
        base.OnResize(e);
        cap.SetBounds(16, 6, Width - 32, 20);
        List.SetBounds(14, 30, Width - 28, 150);
        Insp.SetBounds(0, 188, Width, Math.Max(40, Height - 188));
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Surface(g, this, Th.Card);
        using (var pen = new Pen(Th.Line)) g.DrawLine(pen, 16, 185, Width - 16, 185);
    }
}

// The preview: the crosshair zoomed pixel by pixel on a dark / light / grass background, with a 1:1 inset, playing the
// reactive behaviour (a demo loop, or the player's own clicks / WASD on it) and animated pictures.
// Editor: click a layer to select it, drag it, drag a corner handle to resize, arrows nudge, the bar adds layers.
public class CrossCanvas : SCtl {
    CrossStudio st; public int Zoom = 4, Background; public bool UserZoom, Simple; int panX, panY;
    bool dragging, panning, moved, snapX, snapY, resizing; Point dStart, panStart; int dX, dY, dIdx, gesture, panSX, panSY, hoverTool = -1, hoverZoom = -1, hoverBg = -1, hoverHandle = -1;
    string flash; int flashUntil; Timer flashT = new Timer(), anim = new Timer();
    public readonly CrossReactor Reactor = new CrossReactor();
    int animLast, demoT0 = Environment.TickCount, userUntil; bool uMove, uShoot, uAim; string lastSig = ""; public string Live = "";
    public static readonly string[] Tools = { "lines", "line", "dot", "circle", "arc", "rect", "triangle", "chevron", "text", "image" };
    public static readonly string[] ToolNames = { "Cross", "Line", "Dot", "Circle", "Arc", "Square", "Triangle", "Chevron", "Text", "Picture" }; // i18n: keys
    static readonly int[] Zooms = { 1, 2, 3, 4, 6, 8, 10, 12, 16 };
    static readonly int[] ZoomChips = { 1, 2, 4, 8 };
    static readonly string[] ZoomNames = { "1:1", "2×", "4×", "8×" };
    public CrossCanvas(CrossStudio s) {
        st = s; SetStyle(ControlStyles.Selectable, true); TabStop = true;
        flashT.Interval = 250; flashT.Tick += delegate { if (Environment.TickCount > flashUntil) { flash = null; flashT.Stop(); Invalidate(); } };
        anim.Interval = 16; anim.Tick += delegate { try { Tick(); } catch (Exception) { anim.Stop(); } };   // a bad picture never takes the page down
        Th.Woke += delegate { Kick(); }; ScreenPic.Changed += delegate { if (IsHandleCreated) Invalidate(); };
    }
    protected override void Dispose(bool d) { if (d) { flashT.Dispose(); anim.Dispose(); } base.Dispose(d); }
    public void Flash(string msg) { flash = msg; flashUntil = Environment.TickCount + 2600; flashT.Start(); Invalidate(); }
    bool Light { get { return CrossBg.IsLight(Background); } }
    Color Ink { get { return Light ? Color.FromArgb(20, 20, 24) : Th.Accent; } }
    bool Drawing { get { return !Simple && st.Doc.Mode == 0; } }
    int BarH { get { return Simple ? 0 : 52; } }
    Point Origin { get { return new Point(Width / 2 + panX, (Height - BarH) / 2 + panY); } }
    int ToolW { get { return Math.Max(24, Math.Min(34, (Width - 30) / Tools.Length)); } }
    Rectangle BarR { get { int w = Tools.Length * ToolW + 10; return new Rectangle((Width - w) / 2, Height - 50, w, 40); } }
    Rectangle ToolR(int i) { var b = BarR; return new Rectangle(b.X + 5 + i * ToolW, b.Y + 4, ToolW - 2, 32); }
    Rectangle ZoomBox { get { return new Rectangle(10, 10, ZoomChips.Length * 34 + 4, 30); } }
    Rectangle ZoomR(int i) { return new Rectangle(12 + i * 34, 12, 34, 26); }
    Rectangle BgBox { get { int w = 140; return new Rectangle(Width - 10 - w, 10, w, 30); } }
    Rectangle BgR(int i) { var b = BgBox; return new Rectangle(b.X + 2, 12, 136, 26); }
    Rectangle InsetR { get { return new Rectangle(Width - 14 - 76, Height - BarH - 14 - 76, 76, 76); } }
    bool ShowInset { get { return Zoom > 1 && Width > 320 && Height > 240; } }

    // ---- reaction preview
    bool UserActive { get { return Environment.TickCount - userUntil < 0; } }
    bool Reacting { get { return CrossReact.On(st.Doc) && (Simple || st.RightTab == 1 || UserActive); } }
    bool WantsAnim { get { return !Th.Idle(this) && (Reacting || CrossReact.Animated(st.Doc)); } }
    // the doc drawn right now (reaction applied)
    public CrossDoc Shown { get { return Reactor.Level > 0 ? CrossReact.Apply(st.Doc, Reactor.Level) : st.Doc; } }
    public void Kick() {
        if (IsDisposed) return;
        if (WantsAnim) { if (!anim.Enabled) { animLast = 0; demoT0 = Environment.TickCount; anim.Start(); } }
        else { anim.Stop(); if (Reactor.Level > 0 || Live.Length > 0) { Reactor.Reset(); Live = ""; Invalidate(); } }
    }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); Kick(); }
    void Demo(int now, out bool m, out bool s, out bool a) {
        m = s = a = false; var d = st.Doc;
        int ph = (now - demoT0) % 2800; if (ph < 0) ph += 2800;
        bool on = d.RHold ? (ph >= 500 && ph < 1600) : (ph < 2000 && ph % 650 < 90);
        if (!on) return;
        if (d.RMove) m = true; else if (d.RShoot) s = true; else a = true;
    }
    // Advances the reaction one step (also called by the tests with a fixed time step).
    public void Step(float dt) {
        bool m = false, s = false, a = false;
        if (Reacting) {
            if (UserActive) { m = uMove; s = uShoot; a = uAim; } else Demo(Environment.TickCount, out m, out s, out a);
            Reactor.Step(st.Doc, m, s, a, dt);
        } else Reactor.Reset();
        string lab = "";
        var d = st.Doc;
        if (Reacting) {
            if ((d.RMove && m) || (d.RShoot && s) || (d.RAim && a)) lab = (d.RMove && m) ? global::L.T("Moving") : ((d.RShoot && s) ? global::L.T("Shooting") : global::L.T("Aiming"));
            if (lab.Length > 0 && !UserActive) lab += " (demo)";
        }
        Live = lab;
    }
    void Tick() {
        if (!WantsAnim) { Kick(); return; }
        int now = Environment.TickCount; float dt = animLast == 0 ? 16f : Math.Max(1f, Math.Min(100f, now - animLast)); animLast = now;
        Step(dt);
        var doc = Shown;
        string sig = CrossReact.Signature(doc) + "|" + CrossReact.FrameSig(doc) + "|" + Live;
        if (sig != lastSig) { lastSig = sig; Invalidate(); }
        int next = Reacting ? (Th.LowFx ? 33 : 16) : Math.Max(15, Math.Min(500, CrossReact.NextFrame(doc)));
        if (anim.Interval != next) anim.Interval = next;
    }
    void UserInput(bool m, bool s, bool a) {
        uMove = m; uShoot = s; uAim = a; userUntil = Environment.TickCount + 2500;
        Kick();
    }

    // Largest zoom where the whole crosshair fits comfortably (its largest reaction included).
    public void Fit() {
        UserZoom = false; panX = 0; panY = 0;
        int ext = Math.Max(3, st.Doc.Extent());
        if (CrossReact.On(st.Doc) && !st.Doc.RShrink) ext = Math.Max(ext, CrossReact.Apply(st.Doc, 1f).Extent());
        float avail = Math.Min(Width - 60, Height - BarH - 90) * 0.78f;
        int z = 1; foreach (int c in Zooms) if ((2 * ext + 2) * c <= avail) z = c;
        Zoom = Math.Min(z, 12); Invalidate();
    }
    public void ResetView() { Fit(); }
    public void SetZoom(int z) { Zoom = Math.Max(1, Math.Min(16, z)); UserZoom = true; panX = 0; panY = 0; Invalidate(); }
    protected override void OnResize(EventArgs e) { base.OnResize(e); if (!UserZoom) Fit(); }
    int HitTest(Point p) {
        var o = Origin; float ux = (p.X - o.X) / (float)Zoom, uy = (p.Y - o.Y) / (float)Zoom, slack = Math.Max(1f, 5f / Zoom);
        var ls = st.Doc.Layers;
        for (int i = ls.Count - 1; i >= 0; i--) {
            if (!ls[i].Visible) continue;
            var b = CrossRender.Bounds(ls[i], 0, 0); b.Inflate(slack, slack);
            if (b.Contains(ux, uy)) return i;
        }
        return -1;
    }
    Rectangle SelBox(CrossLayer L) {
        var o = Origin; int z = Zoom; var b = CrossRender.Bounds(L, 0, 0);
        return new Rectangle(o.X + (int)Math.Floor(b.Left * z) - 2, o.Y + (int)Math.Floor(b.Top * z) - 2, (int)Math.Ceiling(b.Width * z) + 4, (int)Math.Ceiling(b.Height * z) + 4);
    }
    Rectangle HandleR(Rectangle r, int i) {
        int x = (i == 0 || i == 3) ? r.Left : r.Right, y = (i < 2) ? r.Top : r.Bottom;
        return new Rectangle(x - 5, y - 5, 10, 10);
    }
    int HandleAt(Point p) {
        var L = Drawing && !Reacting ? st.SelLayer : null; if (L == null || !L.Visible) return -1;
        var r = SelBox(L);
        for (int i = 0; i < 4; i++) { var h = HandleR(r, i); h.Inflate(3, 3); if (h.Contains(p)) return i; }
        return -1;
    }
    bool OnChrome(Point p) { return (!Simple && ZoomBox.Contains(p)) || BgBox.Contains(p) || (Drawing && BarR.Contains(p)); }
    protected override void OnMouseDown(MouseEventArgs e) {
        base.OnMouseDown(e); Focus();
        bool reactTry = CrossReact.On(st.Doc) && (Simple || st.RightTab == 1);
        if (Simple && reactTry && (e.Button == MouseButtons.Left || e.Button == MouseButtons.Right) && !OnChrome(e.Location)) {
            UserInput(false, e.Button == MouseButtons.Left, e.Button == MouseButtons.Right); return;
        }
        if (e.Button == MouseButtons.Middle || (e.Button == MouseButtons.Right && !Simple)) { panning = true; panStart = e.Location; panSX = panX; panSY = panY; Cursor = Cursors.SizeAll; return; }
        if (e.Button != MouseButtons.Left) return;
        if (!Simple) for (int i = 0; i < ZoomChips.Length; i++) if (ZoomR(i).Contains(e.Location)) { SetZoom(ZoomChips[i]); return; }
        for (int i = 0; i < CrossBg.Names.Length; i++) if (BgR(i).Contains(e.Location)) { ScreenPic.Shoot(this); return; }
        if (OnChrome(e.Location)) {
            if (Drawing) for (int i = 0; i < Tools.Length; i++) if (ToolR(i).Contains(e.Location)) { st.AddLayer(Tools[i]); return; }
            return;
        }
        if (reactTry && !Simple) UserInput(false, true, false);
        if (!Drawing) return;
        int hd = HandleAt(e.Location);
        if (hd >= 0) { resizing = true; dIdx = st.Selected; gesture++; return; }
        int hit = HitTest(e.Location);
        if (hit < 0 && st.SelLayer != null) {   // keep dragging the selection when clicking inside its box
            var o = Origin; var b = CrossRender.Bounds(st.SelLayer, 0, 0); b.Inflate(1, 1);
            if (b.Contains((e.X - o.X) / (float)Zoom, (e.Y - o.Y) / (float)Zoom)) hit = st.Selected;
        }
        st.Select(hit);
        if (hit >= 0) { dragging = true; moved = false; dStart = e.Location; dIdx = hit; dX = st.Doc.Layers[hit].X; dY = st.Doc.Layers[hit].Y; gesture++; }
    }
    protected override void OnMouseMove(MouseEventArgs e) {
        base.OnMouseMove(e);
        if (panning) { panX = panSX + e.X - panStart.X; panY = panSY + e.Y - panStart.Y; UserZoom = true; Invalidate(); return; }
        if (resizing) {
            var o = Origin; var L = dIdx >= 0 && dIdx < st.Doc.Layers.Count ? st.Doc.Layers[dIdx] : null; if (L == null) return;
            float dx = Math.Abs(e.X - (o.X + L.X * Zoom)) / (float)Zoom, dy = Math.Abs(e.Y - (o.Y + L.Y * Zoom)) / (float)Zoom;
            st.ResizeLayer(dIdx, dx, dy, (ModifierKeys & Keys.Shift) != 0, "rs" + gesture);
            return;
        }
        if (dragging) {
            if (!moved && (Math.Abs(e.X - dStart.X) > 2 || Math.Abs(e.Y - dStart.Y) > 2)) moved = true;
            if (!moved) return;
            int nx = dX + (int)Math.Round((e.X - dStart.X) / (float)Zoom), ny = dY + (int)Math.Round((e.Y - dStart.Y) / (float)Zoom);
            snapX = Math.Abs(nx) * Zoom <= 8; snapY = Math.Abs(ny) * Zoom <= 8;
            if (snapX) nx = 0; if (snapY) ny = 0;
            st.MoveLayer(dIdx, nx, ny, "drag" + gesture);
            return;
        }
        int ht = -1, hz = -1, hb = -1, hh = HandleAt(e.Location);
        if (Drawing) for (int i = 0; i < Tools.Length; i++) if (ToolR(i).Contains(e.Location)) ht = i;
        if (!Simple) for (int i = 0; i < ZoomChips.Length; i++) if (ZoomR(i).Contains(e.Location)) hz = i;
        for (int i = 0; i < CrossBg.Names.Length; i++) if (BgR(i).Contains(e.Location)) hb = i;
        if (ht != hoverTool || hz != hoverZoom || hb != hoverBg || hh != hoverHandle) { hoverTool = ht; hoverZoom = hz; hoverBg = hb; hoverHandle = hh; Invalidate(); }
        if (hh >= 0) Cursor = (hh == 0 || hh == 2) ? Cursors.SizeNWSE : Cursors.SizeNESW;
        else if (ht >= 0 || hz >= 0 || hb >= 0) Cursor = Cursors.Hand;
        else if (Drawing && HitTest(e.Location) >= 0) Cursor = Cursors.SizeAll;
        else Cursor = Cursors.Default;
    }
    protected override void OnMouseUp(MouseEventArgs e) {
        base.OnMouseUp(e);
        if (panning) { panning = false; Cursor = Cursors.Default; }
        if (uShoot || uAim) UserInput(uMove, false, false);
        dragging = false; resizing = false; snapX = snapY = false; Invalidate();
    }
    protected override void OnMouseLeave(EventArgs e) { hoverTool = hoverZoom = hoverBg = hoverHandle = -1; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseDoubleClick(MouseEventArgs e) { base.OnMouseDoubleClick(e); if (e.Button == MouseButtons.Left && !Simple && HitTest(e.Location) < 0 && !OnChrome(e.Location)) Fit(); }
    protected override void OnMouseWheel(MouseEventArgs e) {
        int i = Array.IndexOf(Zooms, Zoom); if (i < 0) i = 3;
        int ni = Math.Max(0, Math.Min(Zooms.Length - 1, i + (e.Delta > 0 ? 1 : -1)));
        int nz = Zooms[ni];
        if (nz != Zoom) {
            var o = Origin; float ux = (e.X - o.X) / (float)Zoom, uy = (e.Y - o.Y) / (float)Zoom;
            Zoom = nz; UserZoom = true;
            var o2 = Origin; panX += (int)Math.Round(e.X - ux * Zoom - o2.X); panY += (int)Math.Round(e.Y - uy * Zoom - o2.Y);
            Invalidate();
        }
        var h = e as HandledMouseEventArgs; if (h != null) h.Handled = true;
    }
    protected override bool IsInputKey(Keys k) {
        Keys c = k & Keys.KeyCode;
        return c == Keys.Left || c == Keys.Right || c == Keys.Up || c == Keys.Down || base.IsInputKey(k);
    }
    static bool MoveKey(Keys k) { return k == Keys.W || k == Keys.A || k == Keys.S || k == Keys.D || k == Keys.Z || k == Keys.Q; }
    protected override void OnKeyDown(KeyEventArgs e) {
        if (MoveKey(e.KeyCode) && CrossReact.On(st.Doc) && (Simple || st.RightTab == 1) && !e.Control) { UserInput(true, uShoot, uAim); e.Handled = true; base.OnKeyDown(e); return; }
        int step = e.Shift ? 5 : 1;
        if (!Simple) {
            if (e.KeyCode == Keys.Left) st.Nudge(-step, 0); else if (e.KeyCode == Keys.Right) st.Nudge(step, 0);
            else if (e.KeyCode == Keys.Up) st.Nudge(0, -step); else if (e.KeyCode == Keys.Down) st.Nudge(0, step);
        }
        base.OnKeyDown(e);
    }
    protected override void OnKeyUp(KeyEventArgs e) { if (MoveKey(e.KeyCode) && uMove) UserInput(false, uShoot, uAim); base.OnKeyUp(e); }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
    static void Group(Graphics g, Rectangle box, Rectangle[] cells, string[] items, int sel, int hover) {
        SK.Box(g, new RectangleF(box.X + 0.5f, box.Y + 0.5f, box.Width - 1, box.Height - 1), 9, Color.FromArgb(238, Th.Card), Th.Line);
        for (int i = 0; i < items.Length; i++) {
            var r = new RectangleF(cells[i].X + 1, cells[i].Y, cells[i].Width - 2, cells[i].Height);
            if (i == sel) SK.Box(g, r, 7, Th.Accent, Color.Transparent);
            else if (i == hover) SK.Box(g, r, 7, Th.Card2, Color.Transparent);
            SK.Text(g, items[i], i == sel ? SK.BodyB : SK.Small, i == sel ? Th.OnAccent : (i == hover ? Th.Text : Th.Mix(Th.Muted, Th.Text, 0.3f)), r, StringAlignment.Center);
        }
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        var full = new RectangleF(0.5f, 0.5f, Width - 1, Height - 1);
        var doc = Shown;
        using (var clip = Th.Round(full, 10)) {
            g.SetClip(clip);
            CrossBg.Fill(g, new Rectangle(0, 0, Width, Height), Background, Zoom);
            int z = Zoom; var o = Origin;
            int x0 = (int)Math.Floor(-o.X / (float)z) - 1, x1 = (int)Math.Ceiling((Width - o.X) / (float)z) + 1;
            int y0 = (int)Math.Floor(-o.Y / (float)z) - 1, y1 = (int)Math.Ceiling((Height - o.Y) / (float)z) + 1;
            var sm = g.SmoothingMode; g.SmoothingMode = SmoothingMode.None;
            if (z >= 6 && !Simple) using (var pen = new Pen(CrossBg.Grid(Background, z >= 8 ? 14 : 10))) {
                for (int x = x0; x <= x1; x++) g.DrawLine(pen, o.X + x * z, 0, o.X + x * z, Height);
                for (int y = y0; y <= y1; y++) g.DrawLine(pen, 0, o.Y + y * z, Width, o.Y + y * z);
            }
            using (var pv = new Pen(Color.FromArgb((dragging && snapX) ? 230 : (Light ? 40 : 34), Ink)))
            using (var ph = new Pen(Color.FromArgb((dragging && snapY) ? 230 : (Light ? 40 : 34), Ink))) {
                g.DrawLine(pv, o.X, 0, o.X, Height); g.DrawLine(ph, 0, o.Y, Width, o.Y);
            }
            using (var bmp = CrossRender.Render(doc, x1 - x0, y1 - y0, -x0, -y0)) {
                var im = g.InterpolationMode; var pm = g.PixelOffsetMode;
                g.InterpolationMode = InterpolationMode.NearestNeighbor; g.PixelOffsetMode = PixelOffsetMode.Half;
                g.DrawImage(bmp, new Rectangle(o.X + x0 * z, o.Y + y0 * z, (x1 - x0) * z, (y1 - y0) * z), 0, 0, x1 - x0, y1 - y0, GraphicsUnit.Pixel);
                g.InterpolationMode = im; g.PixelOffsetMode = pm;
            }
            var L = Drawing && Reactor.Level <= 0 ? st.SelLayer : null;
            if (L != null) {
                var r = SelBox(L);
                using (var pen = new Pen(Color.FromArgb(170, Ink))) { pen.DashStyle = L.Visible ? DashStyle.Solid : DashStyle.Dash; g.DrawRectangle(pen, r); }
                if (L.Visible) for (int i = 0; i < 4; i++) {
                    var h = HandleR(r, i);
                    using (var b = new SolidBrush(hoverHandle == i || resizing ? Ink : (Light ? Color.White : Th.Card))) g.FillRectangle(b, h);
                    using (var pen = new Pen(Ink)) g.DrawRectangle(pen, h.X, h.Y, h.Width - 1, h.Height - 1);
                }
                g.SmoothingMode = SmoothingMode.AntiAlias;
                var b0 = CrossRender.Bounds(L, 0, 0);
                string lab = (int)Math.Round(b0.Width) + " × " + (int)Math.Round(b0.Height) + " px";
                float lw = g.MeasureString(lab, SK.Small).Width + 14;
                float ly = r.Bottom + 10; if (ly + 22 > Height - BarH - 4) ly = r.Top - 32;
                var lr = new RectangleF(r.X + r.Width / 2f - lw / 2f, ly, lw, 22);
                SK.Box(g, lr, 6, Color.FromArgb(235, Th.Card2), Th.Line);
                SK.Text(g, lab, SK.Small, Th.Text, lr, StringAlignment.Center);
            }
            g.SmoothingMode = SmoothingMode.AntiAlias;
            float cy = (Height - BarH) / 2f;
            if (st.Doc.Mode == 0 && st.Doc.Extent() == 0) SK.Pill(g, Simple ? global::L.T("Nothing drawn. Pick one above.") : global::L.T("Nothing drawn. Add a shape below."), Width / 2f, cy + 40);
            var zc = new Rectangle[ZoomChips.Length]; for (int i = 0; i < zc.Length; i++) zc[i] = ZoomR(i);
            if (!Simple) Group(g, ZoomBox, zc, ZoomNames, Array.IndexOf(ZoomChips, z), hoverZoom);
            var bc = new Rectangle[CrossBg.Names.Length]; for (int i = 0; i < bc.Length; i++) bc[i] = BgR(i);
            if (ScreenPic.Allowed) Group(g, BgBox, bc, Array.ConvertAll(CrossBg.Names, n => global::L.T(n)), -1, hoverBg);
            if (ShowInset) {
                var ir = InsetR;
                CrossBg.Thumb(g, doc, ir, Background, 1, 9);
                using (var p = Th.Round(new RectangleF(ir.X + 0.5f, ir.Y + 0.5f, ir.Width - 1, ir.Height - 1), 9)) using (var pen = new Pen(Th.Line)) g.DrawPath(pen, p);
                var tr = new RectangleF(ir.X + 5, ir.Y + 5, 66, 18);
                SK.Box(g, tr, 5, Color.FromArgb(215, Th.Card), Color.Transparent);
                SK.Text(g, global::L.T("Real size"), SK.Small, Th.Text, tr, StringAlignment.Center);
            }
            // what the reaction preview is doing right now
            if (CrossReact.On(st.Doc) && (Simple || st.RightTab == 1)) {
                string t = Live.Length > 0 ? Live : (Simple ? global::L.T("Click or hold here to test") : global::L.T("Hold a click here to test"));
                float tw = g.MeasureString(t, SK.Small).Width + 30;
                var pr = new RectangleF(10, Height - BarH - 38, tw, 26);
                SK.Box(g, pr, 8, Color.FromArgb(230, Th.Card2), Live.Length > 0 ? Th.Mix(Th.Line, Th.Ok, 0.5f) : Th.Line);
                using (var b = new SolidBrush(Live.Length > 0 ? Th.Ok : Th.Muted)) g.FillEllipse(b, pr.X + 10, pr.Y + 9, 8, 8);
                SK.Text(g, t, SK.Small, Th.Text, new RectangleF(pr.X + 22, pr.Y, tw - 24, pr.Height), StringAlignment.Near);
            }
            if (!Simple) {
                var br = BarR;
                SK.Box(g, new RectangleF(br.X + 0.5f, br.Y + 0.5f, br.Width - 1, br.Height - 1), 12, Color.FromArgb(240, Th.Card), Th.Line);
                for (int i = 0; i < Tools.Length; i++) {
                    var tr = ToolR(i); bool en = Drawing;
                    if (hoverTool == i && en) SK.Box(g, new RectangleF(tr.X + 0.5f, tr.Y + 0.5f, tr.Width - 1, tr.Height - 1), 8, Th.Card2, Color.Transparent);
                    Glyph.Draw(g, Tools[i], new RectangleF(tr.X + tr.Width / 2f - 8, tr.Y + 8, 16, 16), hoverTool == i ? Th.Text : Th.Mix(Th.Muted, Th.Text, 0.35f));
                }
                string t = hoverTool >= 0 ? global::L.F("Add {0}", global::L.T(ToolNames[hoverTool]).ToLower()) + (Tools[hoverTool] == "image" ? " (PNG, JPG, GIF)" /*i18n-ok*/ : "") : null;
                if (t != null) {
                    float tw = g.MeasureString(t, SK.Small).Width + 14; var tr = ToolR(hoverTool);
                    var tl = new RectangleF(Math.Max(6, Math.Min(Width - tw - 6, tr.X + tr.Width / 2f - tw / 2f)), br.Y - 28, tw, 22);
                    SK.Box(g, tl, 6, Th.Card2, Th.Line); SK.Text(g, t, SK.Small, Th.Text, tl, StringAlignment.Center);
                }
            }
            if (flash != null) SK.Pill(g, flash, Width / 2f, Simple ? 62 : Height - BarH - 26);
            g.SmoothingMode = sm;
            g.ResetClip();
            using (var pen = new Pen(Focused ? Th.Mix(Th.Line, Th.Accent, 0.25f) : Th.Line)) g.DrawPath(pen, clip);
        }
    }
}

// ---------------------------------------------------------------- Presets library
// Two rows of thumbnails: "My crosshairs" (Save current first) then the ready-made ones. Click = use it.
// Saved ones: pencil = rename, x = delete (also on right-click). Wheel or the arrows scroll when it does not fit.
public class LibraryGrid : SCtl {
    CrossStudio st; int scroll, hover = -1, hoverBtn; public const int TW = 82, Thumb = 50, HeadH = 20, RowH = 72, GroupGap = 22;
    PickFx pick; int picked = -1;
    public LibraryGrid(CrossStudio s) { st = s; Cursor = Cursors.Hand; Size = new Size(700, HeadH + 2 * RowH); pick = new PickFx(this); }
    void Doom(int index) { foreach (var it in Items()) if (it.Kind == 1 && it.Index == index) { var r = TileR(it); Fx.Mark(this, new Rectangle(it.X - scroll, r.Y, TW, RowH - 2)); } }
    struct Item { public int Kind, Index, X, Row; }   // Kind 0 = save, 1 = mine, 2 = ready-made
    int MineCols { get { return Math.Max(2, (2 + st.SavedCount) / 2); } }
    int ReadyX { get { return MineCols * TW + GroupGap; } }
    int ReadyCols { get { return (st.ReadyCount + 1) / 2; } }
    List<Item> Items() {
        var l = new List<Item>();
        for (int i = 0; i <= st.SavedCount; i++) { var it = new Item(); it.Kind = i == 0 ? 0 : 1; it.Index = i - 1; it.X = (i / 2) * TW; it.Row = i % 2; l.Add(it); }
        int rc = ReadyCols;
        for (int i = 0; i < st.ReadyCount; i++) { var it = new Item(); it.Kind = 2; it.Index = i; it.X = ReadyX + (i % rc) * TW; it.Row = i / rc; l.Add(it); }
        return l;
    }
    int ContentW { get { return ReadyX + ReadyCols * TW; } }
    bool CanLeft { get { return scroll > 0; } }
    bool CanRight { get { return scroll < ContentW - Width; } }
    Rectangle LeftR { get { return new Rectangle(0, HeadH, 26, 2 * RowH); } }
    Rectangle RightR { get { return new Rectangle(Width - 26, HeadH, 26, 2 * RowH); } }
    void Scroll(int d) { scroll = Math.Max(0, Math.Min(Math.Max(0, ContentW - Width), scroll + d)); Invalidate(); }
    Rectangle TileR(Item it) { return new Rectangle(it.X - scroll + (TW - Thumb) / 2, HeadH + it.Row * RowH, Thumb, Thumb); }
    Rectangle EditR(Rectangle r) { return new Rectangle(r.X - 5, r.Y - 5, 18, 18); }
    Rectangle DelR(Rectangle r) { return new Rectangle(r.Right - 13, r.Y - 5, 18, 18); }
    int Hit(Point p, out int btn) {
        btn = 0; var l = Items();
        for (int i = 0; i < l.Count; i++) {
            var r = TileR(l[i]);
            if (l[i].Kind == 1 && i == hover) { if (EditR(r).Contains(p)) { btn = 1; return i; } if (DelR(r).Contains(p)) { btn = 2; return i; } }
            if (p.X >= l[i].X - scroll && p.X < l[i].X - scroll + TW && p.Y >= HeadH + l[i].Row * RowH - 4 && p.Y < HeadH + (l[i].Row + 1) * RowH) return i;
        }
        return -1;
    }
    protected override void OnResize(EventArgs e) { base.OnResize(e); Scroll(0); }
    protected override void OnMouseMove(MouseEventArgs e) {
        int b; int h = Hit(e.Location, out b);
        if ((CanLeft && LeftR.Contains(e.Location)) || (CanRight && RightR.Contains(e.Location))) { h = -1; b = 0; }
        if (h != hover || b != hoverBtn) { hover = h; hoverBtn = b; Invalidate(); }
        base.OnMouseMove(e);
    }
    protected override void OnMouseLeave(EventArgs e) { hover = -1; hoverBtn = 0; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseWheel(MouseEventArgs e) { Scroll(-e.Delta / 120 * TW); var h = e as HandledMouseEventArgs; if (h != null) h.Handled = true; }
    protected override void OnMouseUp(MouseEventArgs e) {
        base.OnMouseUp(e);
        if (CanLeft && LeftR.Contains(e.Location)) { Scroll(-3 * TW); return; }
        if (CanRight && RightR.Contains(e.Location)) { Scroll(3 * TW); return; }
        int b; int i = Hit(e.Location, out b); if (i < 0) return;
        var it = Items()[i];
        if (e.Button == MouseButtons.Right) {
            if (it.Kind != 1) return;
            int idx = it.Index;
            MenuPop.Open(this, e.Location, new string[] { global::L.T("Rename"), global::L.T("Delete") }, new string[] { "pencil", "trash" }, k => { if (k == 0) st.RequestRename(idx); else { Doom(idx); st.RequestDelete(idx); } });
            return;
        }
        if (e.Button != MouseButtons.Left) return;
        if (it.Kind != 0 && b == 0) { picked = i; pick.Play(); }
        ClickItem(it.Kind, it.Index, b);
    }
    // Same as a click on a tile (tests): kind 0 save, 1 mine, 2 ready-made; btn 1 rename, 2 delete.
    public void ClickItem(int kind, int index, int btn) {
        if (kind == 0) st.RequestSave();
        else if (kind == 1) { if (btn == 1) st.RequestRename(index); else if (btn == 2) { Doom(index); st.RequestDelete(index); } else st.ApplySaved(index); }
        else st.ApplyReadyMade(index);
    }
    // Centre of a tile in control coordinates (tests).
    public Point TileCentre(int kind, int index) {
        foreach (var it in Items()) if (it.Kind == kind && (kind == 0 || it.Index == index)) { var r = TileR(it); return new Point(r.X + r.Width / 2, r.Y + r.Height / 2); }
        return Point.Empty;
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        var l = Items();
        int mineX = -scroll, readyX = ReadyX - scroll;
        Color cap = Th.Mix(Th.Muted, Th.Text, 0.25f);
        SK.Text(g, global::L.T("My crosshairs"), SK.Cap, cap, new RectangleF(Math.Max(0, mineX) + 2, 0, Math.Max(10, readyX - Math.Max(0, mineX) - 8), 16), StringAlignment.Near);
        SK.Text(g, global::L.T("Ready-made"), SK.Cap, cap, new RectangleF(Math.Max(0, readyX) + 2, 0, 200, 16), StringAlignment.Near);
        using (var pen = new Pen(Th.Line)) { float sx = readyX - GroupGap / 2f; g.DrawLine(pen, sx, HeadH + 6, sx, HeadH + 2 * RowH - 22); }
        if (st.SavedCount == 0) {   // the empty slots say what goes there
            var hr = new RectangleF(mineX + 6, HeadH + RowH + 4, 2 * TW - 12, Thumb - 8);
            using (var sf = new StringFormat()) { sf.Alignment = StringAlignment.Center; sf.LineAlignment = StringAlignment.Center; using (var b = new SolidBrush(Th.Muted)) g.DrawString(global::L.T("None saved yet"), SK.Small, b, hr, sf); }
        }
        int mine = -1; for (int k = 0; k < st.SavedCount; k++) if (st.IsSaved(k)) { mine = k; break; }   // twins of the current one: one frame, not four
        for (int i = 0; i < l.Count; i++) {
            var it = l[i]; var r = TileR(it); if (r.Right < -10 || r.X > Width + 10) continue;
            bool hov = i == hover, cur = false; string label;
            if (it.Kind == 0) {
                SK.Box(g, new RectangleF(r.X + 0.5f, r.Y + 0.5f, r.Width - 1, r.Height - 1), 10, hov ? Th.Card2 : Th.Card, Color.Transparent);
                using (var p = Th.Round(new RectangleF(r.X + 0.5f, r.Y + 0.5f, r.Width - 1, r.Height - 1), 10)) using (var pen = new Pen(hov ? Th.Text : Th.Mix(Th.Line, Th.Text, 0.25f), 1.2f)) { pen.DashStyle = DashStyle.Dash; g.DrawPath(pen, p); }
                Glyph.Draw(g, "plus", new RectangleF(r.X + r.Width / 2f - 9, r.Y + r.Height / 2f - 9, 18, 18), hov ? Th.Text : Th.Mix(Th.Muted, Th.Text, 0.4f));
                label = global::L.T("Save");
            } else {
                CrossDoc d = it.Kind == 1 ? st.SavedDoc(it.Index) : st.ReadyDoc(it.Index);
                cur = it.Kind == 1 ? it.Index == mine : st.IsReadyMade(it.Index);
                CrossBg.Thumb(g, d, r, st.Background, 2, 10);
                Color line = cur ? Th.AccLine : (hov ? Th.Mix(Th.Line, Th.Text, 0.4f) : Th.Line);
                using (var p = Th.Round(new RectangleF(r.X + 0.5f, r.Y + 0.5f, r.Width - 1, r.Height - 1), 10)) using (var pen = new Pen(line, cur ? 1.8f : 1f)) g.DrawPath(pen, p);
                label = it.Kind == 1 ? st.SavedName(it.Index) : global::L.T(st.ReadyName(it.Index));
                if (it.Kind == 1 && hov) {
                    foreach (int k in new int[] { 1, 2 }) {
                        var br = k == 1 ? EditR(r) : DelR(r);
                        using (var b = new SolidBrush(hoverBtn == k ? Th.Text : Th.Card2)) g.FillEllipse(b, br);
                        using (var pen = new Pen(Th.Line)) g.DrawEllipse(pen, br);
                        Glyph.Draw(g, k == 1 ? "pencil" : "x", new RectangleF(br.X + 3, br.Y + 3, 12, 12), hoverBtn == k ? Th.Bg : Th.Text);
                    }
                }
            }
            if (i == picked) pick.Ring(g, r);
            Font f = cur && g.MeasureString(label, SK.BodyB).Width <= TW ? SK.BodyB : SK.Small;   // bold only when it fits; a long one is trimmed
            SK.Text(g, label, f, cur || hov ? Th.Text : Th.Muted, new RectangleF(it.X - scroll, r.Bottom + 1, TW, 19), StringAlignment.Center);
        }
        foreach (int side in new int[] { -1, 1 }) {
            if (side < 0 ? !CanLeft : !CanRight) continue;
            var ar = side < 0 ? LeftR : RightR; Color bg = Th.BgOf(this);
            var fr = side < 0 ? new Rectangle(0, 0, 44, Height) : new Rectangle(Width - 44, 0, 44, Height);
            using (var lb = new LinearGradientBrush(new Rectangle(fr.X - 1, fr.Y, fr.Width + 2, fr.Height), side < 0 ? bg : Color.FromArgb(0, bg), side < 0 ? Color.FromArgb(0, bg) : bg, 0f)) g.FillRectangle(lb, fr);
            var cr = new RectangleF(ar.X + 1, ar.Y + ar.Height / 2f - 12, 24, 24);
            using (var b = new SolidBrush(Th.Card2)) g.FillEllipse(b, cr);
            using (var pen = new Pen(Th.Line)) g.DrawEllipse(pen, cr);
            var st0 = g.Save();
            if (side < 0) { g.TranslateTransform(2 * (cr.X + 12), 0); g.ScaleTransform(-1, 1); }
            Glyph.Draw(g, "chevright", new RectangleF(cr.X + 5, cr.Y + 5, 14, 14), Th.Text);
            g.Restore(st0);
        }
    }
}

// "More" with a drawn chevron (the same chevron the combo boxes use).
public class MoreBtn : TButton {
    protected override void OnPaint(PaintEventArgs e) {
        base.OnPaint(e);
        Glyph.Draw(e.Graphics, "chevdown", new RectangleF(Width - 26, Height / 2f - 7, 14, 14), Th.Muted);
    }
}

// The bar at the bottom of the page: where the crosshair is right now (on screen, waiting for the game, not shown) and the
// preview button. The On / Off pill and "Only while playing" live in the page header (same place on every module page).
public class LiveBar : SCtl {
    public TButton Preview = new TButton();
    public string Status = "", Detail = ""; public int Tone;   // 0 not shown, 1 on screen now, 2 waiting for the game
    public LiveBar() {
        BackColor = Th.Card;
        Preview.Text = global::L.T("Preview"); Preview.Font = Th.Semi(9.5f);
        Controls.Add(Preview);
    }
    protected override void OnResize(EventArgs e) {
        base.OnResize(e);
        Preview.SetBounds(Width - 10 - 118, (Height - 34) / 2, 118, 34);
        PlaceExtra();
    }
    // "Only while playing" lives here, beside Preview (docs\REVIEW-v1-beauty.md 19: the page header keeps title, switch, tabs, More)
    public Control Extra;
    public void SetExtra(Control c) { Extra = c; c.BackColor = Th.Card; Controls.Add(c); PlaceExtra(); }
    void PlaceExtra() { if (Extra != null) Extra.SetBounds(Preview.Left - 16 - Extra.Width, (Height - 28) / 2, Extra.Width, 28); }
    public void SetState(string status, string detail, int tone) { Status = status ?? ""; Detail = detail ?? ""; Tone = tone; Invalidate(); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Th.Back(g, this);
        SK.Box(g, new RectangleF(0.5f, 0.5f, Width - 1, Height - 1), 12, Th.Card, Tone == 1 ? Th.Mix(Th.Line, Th.Ok, 0.45f) : Th.Line);
        float x = 22;
        float right = (Extra != null && Extra.Visible ? Extra.Left : Preview.Left) - 6, cy = Height / 2f;
        Color dot = Tone == 1 ? Th.Ok : (Tone == 2 ? Color.FromArgb(255, 196, 64) : Th.Mix(Th.Muted, Th.Card, 0.2f));
        float ty = cy - 10;
        using (var b = new SolidBrush(dot)) g.FillEllipse(b, x, ty + 6, 8, 8);
        if (Tone == 1) using (var b = new SolidBrush(Color.FromArgb(50, Th.Ok))) g.FillEllipse(b, x - 4, ty + 2, 16, 16);
        float sw = g.MeasureString(Status, SK.BodyB).Width + 10;
        SK.Text(g, Status, SK.BodyB, Th.Text, new RectangleF(x + 16, ty, Math.Max(10, right - x - 16), 20), StringAlignment.Near);
        if (Detail.Length > 0) SK.Text(g, Detail, SK.Small, Th.Muted, new RectangleF(x + 16 + sw, ty + 1, Math.Max(10, right - x - 16 - sw), 19), StringAlignment.Near);
    }
}

// The module switch of the page header: the same switch, size and place as on every module page. The page binds its
// Checked / CheckedChanged to the preset's 'mCross'.
public class CrossPill : ActiveSwitch { }

// ---------------------------------------------------------------- the studio (the whole Crosshair page)
// Two parts, switched at the top: Presets (pick a ready-made one, quick edits, a reactive behaviour from a list) and the
// Editor (layers on a canvas, every setting). The right card has three tabs in both: Look / Shape, Reacts, Stick.
public class CrossStudio : Control {
    // false without the Fortnite plugin: the parts that read Fortnite's settings are not shown (set before the control is made)
    public static bool GameUi = true;
    public CrossDoc Doc = new CrossDoc();
    public int Selected = -1, ImageTarget = -1;
    public bool MoreOpen, LinkCircle = true;
    public event EventHandler DocChanged, ImageRequested, ImportRequested, ExportRequested, ShowNowRequested, CodeCopyRequested, CodePasteRequested, ImageGenRequested, ReactionRequested;
    public event EventHandler FortniteRequested, CurveChanged, ViewChanged, MatchRequested, KeysShown;
    struct Snap { public CrossDoc Doc; public int Sel; }
    List<Snap> undo = new List<Snap>(), redo = new List<Snap>(); string lastKey; public const int MaxUndo = 20;
    Segmented viewSeg, tabs; IconBtn bUndo, bSave; TButton bMore; PageTitle title; Panel titleRule = new Panel(); LiveBar bar; CrossPill pill; TToggle onlyPlaying;
    SCard cardL, cardR; CrossCanvas canvas, pcanvas; LibraryGrid lib;
    QuickPanel quick; DrawPanel drawPanel; ReactPanel reactS, reactF; StickPanel stick; PlacePanel place; KeysPanel keysP;
    TTip tips; int view; bool syncing;
    Timer pending = new Timer();
    public CrossPill ModuleSwitch { get { return pill; } }
    public TToggle OnlyPlayingSwitch { get { return onlyPlaying; } }
    Control headerKey;   // the on / off shortcut box, right of the pill (src\app\CrosshairPage.ps1)
    public void SetHeaderKey(Control c) { headerKey = c; Controls.Add(c); c.BringToFront(); DoLayout(); }
    Control headerHeart;   // the With Activate / Always / No choice; it takes the On / Off pill's place, as on every module page
    public void SetHeaderHeart(Control c) { headerHeart = c; Controls.Add(c); c.BringToFront(); DoLayout(); }
    public Segmented ViewSwitch { get { return viewSeg; } }
    public Segmented Tabs { get { return tabs; } }
    public LibraryGrid Library { get { return lib; } }
    public CrossCanvas PresetCanvas { get { return pcanvas; } }
    public CrossCanvas EditorCanvas { get { return canvas; } }
    public StickPanel Stick { get { return stick; } }
    public PlacePanel Place { get { return place; } }
    public KeysPanel KeysTab { get { return keysP; } }
    public QuickPanel Quick { get { return quick; } }
    public int UndoCount { get { return undo.Count; } }
    public int RedoCount { get { return redo.Count; } }
    public int Background { get { return canvas.Background; } }
    public int Zoom { get { return canvas.Zoom; } }
    public int View { get { return view; } }
    public bool IsAdvanced { get { return view == 1; } }
    public int RightTab { get { return Math.Max(0, tabs.SelectedIndex); } }
    public bool CurveOn { get { return stick.CurveOn; } }

    public CrossStudio() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        BackColor = Th.Bg; Size = new Size(840, 656);
        pending.Interval = 150; pending.Tick += delegate { Flush(); };
        tips = new TTip();
        title = new PageTitle(); title.Text = global::L.T("Crosshair"); title.Icon = "crosshair"; title.Rule = false; titleRule.BackColor = Th.Text;
        pill = new CrossPill();
        onlyPlaying = new TToggle(); onlyPlaying.Text = global::L.T("Only while playing"); onlyPlaying.Font = Th.F(9.5f, FontStyle.Regular);
        viewSeg = new Segmented(); viewSeg.Items.AddRange(new string[] { global::L.T("Presets"), global::L.T("Editor") }); viewSeg.SetSelectedSilently(0);
        viewSeg.SelectedChanged += delegate { if (!syncing && viewSeg.SelectedIndex >= 0) SetView(viewSeg.SelectedIndex); };
        bar = new LiveBar(); bar.Preview.Click += delegate { RaiseShowNow(); };
        bUndo = new IconBtn("undo"); bUndo.Click += delegate { Undo(); }; tips.SetToolTip(bUndo, global::L.T("Undo (Ctrl+Z). Redo is in More."));
        bSave = new IconBtn("save"); bSave.Click += delegate { RequestSave(); }; tips.SetToolTip(bSave, global::L.T("Save to My crosshairs"));
        bMore = new MoreBtn(); bMore.Text = global::L.T("More"); bMore.Font = SK.Body; bMore.Click += delegate { OpenMoreMenu(); };
        lib = new LibraryGrid(this);
        pcanvas = new CrossCanvas(this); pcanvas.Simple = true;
        canvas = new CrossCanvas(this);
        cardL = new SCard(null); cardL.Controls.Add(canvas);
        tabs = new Segmented(); tabs.Items.AddRange(new string[] { global::L.T("Look", "xh"), global::L.T("Reacts", "xh"), global::L.T("Pad", "xh"), global::L.T("Place", "xh"), global::L.T("Weapons", "xh") }); tabs.SetSelectedSilently(0);
        tabs.SelectedChanged += delegate { UpdateTabs(); };
        quick = new QuickPanel(this); drawPanel = new DrawPanel(this); reactS = new ReactPanel(this, false); reactF = new ReactPanel(this, true); stick = new StickPanel(this); place = new PlacePanel(this); keysP = new KeysPanel(this);
        cardR = new SCard(null); cardR.Controls.AddRange(new Control[] { tabs, quick, drawPanel, reactS, reactF, stick, place, keysP });
        onlyPlaying.Width = 70 + TextRenderer.MeasureText(onlyPlaying.Text, onlyPlaying.Font).Width; bar.SetExtra(onlyPlaying);
        Controls.AddRange(new Control[] { title, pill, viewSeg, bUndo, bSave, bMore, lib, pcanvas, cardL, cardR, bar, titleRule });
        SetStatus("", 0);
        ApplyView(); RefreshAll(true);
    }
    protected override void OnResize(EventArgs e) { base.OnResize(e); DoLayout(); }

    // ---- the two parts
    public void SetView(int v) {
        v = Math.Max(0, Math.Min(1, v));
        if (v == view) { syncing = true; try { viewSeg.SetSelectedSilently(v); } finally { syncing = false; } return; }
        Flush(); view = v;
        if (view == 1 && Doc.Mode != 0) { BeginChange(null); Doc.ToLayers(); Selected = Doc.Layers.Count - 1; Commit(true); }
        if (view == 1 && SelLayer == null && Doc.Layers.Count > 0) Selected = Doc.Layers.Count - 1;
        ApplyView(); RefreshAll(true); FitAll();
        if (ViewChanged != null) ViewChanged(this, EventArgs.Empty);
    }
    public void ShowAdvanced(bool on) { SetView(on ? 1 : 0); }
    void ApplyView() {
        bool ed = view == 1;
        syncing = true; try { viewSeg.SetSelectedSilently(view); } finally { syncing = false; }
        lib.Visible = !ed; pcanvas.Visible = !ed; cardL.Visible = ed; bSave.Visible = ed; bUndo.Visible = ed;   // undo and save belong to the editor
        tabs.Items[0] = ed ? global::L.T("Shape", "xh") : global::L.T("Look", "xh"); tabs.Invalidate();
        UpdateTabs(); DoLayout();
    }
    void UpdateTabs() {
        int t = RightTab; bool ed = view == 1;
        quick.Visible = !ed && t == 0; drawPanel.Visible = ed && t == 0;
        reactS.Visible = !ed && t == 1; reactF.Visible = ed && t == 1; stick.Visible = t == 2; place.Visible = t == 3; keysP.Visible = t == 4;
        canvas.Kick(); pcanvas.Kick(); canvas.Invalidate(); pcanvas.Invalidate();
        if (keysP.Visible && KeysShown != null) KeysShown(this, EventArgs.Empty);   // the Keys tab reads Fortnite's keys the first time it is opened
    }
    public void ShowTab(int i) { tabs.SetSelectedSilently(Math.Max(0, Math.Min(4, i))); UpdateTabs(); }
    void DoLayout() {
        if (cardR == null) return;
        int W = Width, H = Height;
        int lx = 40, fullW = W - 2 * lx;   // the page grid: content x 40..800
        // The module header strip (same coordinates on every module page): title at (38, 24), the On / Off pill 16 px
        // right of it at y 27 (96 x 32), "Only while playing" right after it; the page tabs, undo, save and More sit on the right.
        title.SetBounds(lx, 16, title.TextRight + 4, 52); titleRule.SetBounds(lx, 68, fullW, 2);
        pill.SetBounds(lx + title.TextRight + 18, 27, 96, 32);
        bMore.SetBounds(W - lx - 88, 27, 88, 32);
        int rx = bMore.Left - 6;
        if (bSave.Visible) { bSave.SetBounds(rx - 32, 26, 32, 34); rx = bSave.Left - 4; }
        if (bUndo.Visible) { bUndo.SetBounds(rx - 32, 26, 32, 34); rx = bUndo.Left - 8; }
        viewSeg.SetBounds(rx - 132, 24, 132, 38);
        int hx = pill.Right + 8;
        if (headerHeart != null) { pill.Visible = false; headerHeart.SetBounds(pill.Left, 27, headerHeart.Width, 32); hx = headerHeart.Right + 8; }
        // the shortcut takes what is left; the Editor's undo / save buttons leave none, so it is shown with the Presets
        if (headerKey != null) { int room = viewSeg.Left - hx - 8; headerKey.Visible = room >= 80; headerKey.SetBounds(hx, 28, Math.Max(80, Math.Min(150, room)), 30); }
        int barH = 48, barY = H - 16 - barH;
        bar.SetBounds(lx, barY, fullW, barH);
        int rw = W >= 820 ? 300 : 280, gap = 14, lw = Math.Max(300, fullW - rw - gap);
        int top = 76;
        if (view == 0) {
            lib.SetBounds(lx, top, fullW, LibraryGrid.HeadH + 2 * LibraryGrid.RowH);
            int y2 = lib.Bottom + 8, h2 = Math.Max(160, barY - 12 - y2);
            pcanvas.SetBounds(lx, y2, lw, h2);
            cardR.SetBounds(lx + lw + gap, y2, rw, h2);
        } else {
            int h2 = Math.Max(200, barY - 12 - top);
            cardL.SetBounds(lx, top, lw, h2);
            canvas.SetBounds(12, 12, lw - 24, h2 - 24);
            cardR.SetBounds(lx + lw + gap, top, rw, h2);
        }
        tabs.SetBounds(14, 14, rw - 28, 36);
        foreach (Control p in new Control[] { quick, drawPanel, reactS, reactF, stick, place, keysP }) p.SetBounds(1, 56, rw - 2, Math.Max(40, cardR.Height - 58));
    }
    protected override void OnPaint(PaintEventArgs e) { Graphics g = e.Graphics; Th.Surface(g, this, Th.Bg); }

    // ---- state shown in the bottom bar (set by PowerShell: Update-CrossStatus)
    public CrossLayer SelLayer { get { return (Selected >= 0 && Selected < Doc.Layers.Count) ? Doc.Layers[Selected] : null; } }
    public bool OverlayShown { set { } }   // kept for older callers: the bar says it now
    public bool PreviewOn { set { bar.Preview.Text = value ? global::L.T("Stop") : global::L.T("Preview"); } }
    public string StatusText { get { return bar.Status; } }
    public string StatusDetail { get { return bar.Detail; } }
    public int StatusTone { get { return bar.Tone; } }
    public void SetStatus(string text, int tone) { bar.SetState(text, "", tone); }
    public void SetStatus(string text, string detail, int tone) { bar.SetState(text, detail, tone); }
    public void SetBackground(int i) {
        canvas.Background = pcanvas.Background = Math.Max(0, Math.Min(CrossBg.Names.Length - 1, i));
        canvas.Invalidate(); pcanvas.Invalidate(); lib.Invalidate();
    }
    // "Copy from Fortnite" result and the Controller page curve (set by PowerShell).
    public void SetFortniteNote(string text) { stick.SetNote(text); }
    public void SetCurveInfo(bool on, string name) { stick.SetCurve(on, name); }
    public void RaiseFortnite() { Flush(); if (FortniteRequested != null) FortniteRequested(this, EventArgs.Empty); }
    public void RaiseCurve(bool on) { if (CurveChanged != null) CurveChanged(this, EventArgs.Empty); }
    public void RaiseMatch() { Flush(); if (MatchRequested != null) MatchRequested(this, EventArgs.Empty); }
    public void SetMatching(bool on) { stick.SetMatching(on); }
    public void SetScreenHeight(int h) { if (h > 0 && h != stick.ScreenH) { stick.ScreenH = h; stick.Sync(); } }

    public void LoadDoc(CrossDoc d) {
        Doc = d == null ? new CrossDoc() : d.Clone(); Doc.Clamp();
        undo.Clear(); redo.Clear(); lastKey = null; pending.Stop();
        if (view == 1 && Doc.Mode != 0) Doc.ToLayers();
        Selected = Math.Min(Selected, Doc.Layers.Count - 1); if (Selected < 0 && Doc.Layers.Count > 0) Selected = Doc.Layers.Count - 1;
        RefreshAll(true); FitAll();
    }
    public void BeginChange(string key) {
        if (key != null && key == lastKey) return;
        var s = new Snap(); s.Doc = Doc.Clone(); s.Sel = Selected; undo.Add(s);
        while (undo.Count > MaxUndo) undo.RemoveAt(0);
        redo.Clear(); lastKey = key;
    }
    void Commit(bool rebind) { RefreshAll(rebind); pending.Stop(); pending.Start(); }
    void RefreshAll(bool rebind) {
        if (rebind) { drawPanel.Insp.Bind(); quick.Bind(); reactS.Bind(); reactF.Bind(); stick.Sync(); drawPanel.List.EnsureVisible(); }
        drawPanel.List.Invalidate(); canvas.Invalidate(); pcanvas.Invalidate(); lib.Invalidate(); stick.Invalidate();
        canvas.Kick(); pcanvas.Kick();
        bUndo.Enabled = undo.Count > 0;
    }
    public void Flush() { if (pending.Enabled) { pending.Stop(); if (DocChanged != null) DocChanged(this, EventArgs.Empty); } }

    // ---- edits
    public void EditSel(string key, Action<CrossLayer> f, bool rebind) {
        var L = SelLayer; if (L == null) return;
        BeginChange(key == null ? null : key + "@" + Selected);
        f(L); L.Clamp(); Commit(rebind);
    }
    public void EditDoc(string key, Action<CrossDoc> f) { BeginChange(key); f(Doc); Doc.Clamp(); Commit(key == null); }
    public void Select(int i) {
        if (i >= Doc.Layers.Count) i = Doc.Layers.Count - 1;
        if (i == Selected) return;
        Selected = i; lastKey = null; RefreshAll(true);
    }
    public void AddLayer(string type) {
        if (Doc.Mode != 0) { BeginChange(null); Doc.ToLayers(); Commit(true); }
        if (Doc.Layers.Count >= CrossDoc.MaxLayers) { ActiveCanvas.Flash(global::L.F("Limit reached: {0} layers", CrossDoc.MaxLayers)); return; }
        if (type == "image") { RequestImage(-1); return; }
        var L = CrossTemplates.NewLayer(type, Doc);
        var cur = SelLayer; if (cur != null && cur.Type != "image") L.Color = cur.Color;
        Insert(L);
        if (view == 0) SetView(1);
        ShowTab(0);
    }
    void Insert(CrossLayer L) {
        BeginChange(null);
        int at = Selected >= 0 ? Selected + 1 : Doc.Layers.Count;
        Doc.Layers.Insert(at, L); Selected = at; Commit(true);
    }
    public void OpenAddMenu(Control owner, Point at) {
        var names = new string[CrossCanvas.ToolNames.Length];
        for (int i = 0; i < names.Length; i++) names[i] = global::L.T(CrossCanvas.ToolNames[i]) + (CrossCanvas.Tools[i] == "image" ? "…" : "");
        MenuPop.Open(owner, at, names, CrossCanvas.Tools, i => AddLayer(CrossCanvas.Tools[i]));
    }
    // "More": everything that is not needed to make a crosshair, in plain words.
    void OpenMoreMenu() {
        Flush();
        var it = new List<string>(); var gl = new List<string>(); var act = new List<string>();
        Action<string, string, string> add = (a, b, c) => { it.Add(a); gl.Add(b); act.Add(c); };
        if (redo.Count > 0) add(global::L.T("Redo"), "redo", "redo");
        if (view == 0) add(global::L.T("Save to My crosshairs…"), "save", "save");
        if (Doc.Mode != 2) { add(global::L.T("Copy as a code (to share)"), "copy", "copy"); add(global::L.T("Paste a code"), "paste", "paste"); }
        add(global::L.T("Save to a file (.fcshare)…"), "export", "export");
        add(global::L.T("Open a file (.fcshare)…"), "import", "import");
        add(global::L.T("Make one from a picture…"), "pencil", "genimg");
        add(global::L.T("Reaction test…"), "reset", "reaction");
        add(global::L.T("Start over"), "reset", "reset");
        MenuPop.Open(bMore, new Point(bMore.Width - 196, bMore.Height + 4), it.ToArray(), gl.ToArray(), i => {
            string a = act[i];
            if (a == "redo") Redo(); else if (a == "reset") ResetMode(); else if (a == "save") RequestSave(); else RaiseShare(a);
        });
    }
    CrossCanvas ActiveCanvas { get { return view == 1 ? canvas : pcanvas; } }
    void FitAll() { canvas.Fit(); pcanvas.Fit(); }

    // ---- "My crosshairs" (stored by PowerShell in the settings, independent from the Tryhard presets)
    List<string> savedNames = new List<string>(); List<CrossDoc> savedDocs = new List<CrossDoc>();
    public int SavedTarget = -1;
    public event EventHandler SaveRequested, SavedRenameRequested, SavedDeleteRequested;
    public void SetSaved(string[] names, CrossDoc[] docs) {
        savedNames.Clear(); savedDocs.Clear();
        if (names != null && docs != null) for (int i = 0; i < Math.Min(names.Length, docs.Length); i++) if (docs[i] != null) { savedNames.Add(names[i] ?? ""); savedDocs.Add(docs[i]); }
        lib.Invalidate();
    }
    public int SavedCount { get { return savedDocs.Count; } }
    public string SavedName(int i) { return savedNames[i]; }
    public CrossDoc SavedDoc(int i) { return savedDocs[i]; }
    public bool IsSaved(int i) { return DocKey(savedDocs[i]) == DocKey(Doc); }
    public void ApplySaved(int i) { if (i < 0 || i >= savedDocs.Count) return; ApplyShared(savedDocs[i]); ActiveCanvas.Flash(savedNames[i]); }
    public void RequestSave() { Flush(); if (SaveRequested != null) SaveRequested(this, EventArgs.Empty); }
    public void RequestRename(int i) { SavedTarget = i; if (SavedRenameRequested != null) SavedRenameRequested(this, EventArgs.Empty); }
    public void RequestDelete(int i) { SavedTarget = i; if (SavedDeleteRequested != null) SavedDeleteRequested(this, EventArgs.Empty); }
    // Same look = same key (the shapes, the colour and the reaction; the stick settings are personal).
    public static string DocKey(CrossDoc d) {
        if (d == null) return "";
        var sb = new System.Text.StringBuilder(); sb.Append(d.Mode).Append(';');
        if (d.Mode == 1) sb.Append(string.Join(",", new string[] { d.CShape.ToString(), d.CArm.ToString(), d.CThick.ToString(), d.CGap.ToString(), d.CDot.ToString(), d.CRing.ToString(), d.COpacity.ToString(), d.COutline ? "1" : "0", d.CColor.ToArgb().ToString() }));
        else if (d.Mode == 2) sb.Append(d.IPath ?? "").Append(',').Append(d.IScale).Append(',').Append(d.IOpacity);
        else foreach (var l in d.Layers) sb.Append(CrossTemplates.Key(l)).Append('#').Append(l.Color.ToArgb()).Append(';');
        sb.Append("|r:").Append(d.RKind);
        if (d.RKind != "none") sb.Append(d.RMove ? 1 : 0).Append(d.RShoot ? 1 : 0).Append(d.RAim ? 1 : 0).Append(d.RHold ? 1 : 0).Append(d.RShrink ? 1 : 0).Append(',').Append(d.RWhat).Append(',').Append(d.RStrength).Append(',').Append(d.RSpeed).Append(',').Append(d.REase);
        return sb.ToString();
    }

    // ---- ready-made crosshairs: a fresh shape in the player's colour; the reaction the player picked stays
    public int ReadyCount { get { return CrossTemplates.Names.Length; } }
    public string ReadyName(int i) { return CrossTemplates.Names[i]; }
    public CrossDoc ReadyDoc(int i) { var d = new CrossDoc(); d.Mode = 0; d.Layers = CrossTemplates.Build(CrossTemplates.Names[i], CurrentColor()); return d; }
    public bool IsReadyMade(int i) {
        if (Doc.Mode != 0) return false;
        var t = CrossTemplates.Build(CrossTemplates.Names[i], CurrentColor());
        if (t.Count != Doc.Layers.Count) return false;
        for (int k = 0; k < t.Count; k++) if (CrossTemplates.Key(t[k]) != CrossTemplates.Key(Doc.Layers[k]) || t[k].Color.ToArgb() != Doc.Layers[k].Color.ToArgb()) return false;
        return true;
    }
    public void ApplyReadyMade(int i) {
        if (i < 0 || i >= ReadyCount) return;
        var list = CrossTemplates.Build(CrossTemplates.Names[i], CurrentColor());
        BeginChange(null); Doc.Mode = 0; Doc.Layers = list; Selected = list.Count - 1; Commit(true); FitAll();
    }
    public void SetReactKind(string kind) {
        if (kind == Doc.RKind) return;
        EditDoc(null, d => CrossReact.ApplyKind(d, kind));
        FitAll();
    }

    // ---- the quick controls: one value for the whole crosshair, whatever it is made of
    CrossLayer RefLayer(string kind) {
        CrossLayer best = null;
        foreach (var l in Doc.Layers) {
            if (!l.Visible || l.Type == "image") continue;
            if (kind == "gap") { if (l.Type == "lines") return l; continue; }
            if (kind == "thick") { if (l.Type == "lines") return l; if (best == null && l.Type != "dot" && l.Type != "text" && !l.Filled) best = l; continue; }
            if (kind == "size") { if (l.Type == "lines") return l; if (best == null || (best.Type == "dot" && l.Type != "dot")) best = l; continue; }
            if (best == null) best = l;
        }
        return best;
    }
    static int SizeOf(CrossLayer l) { return (l.Type == "lines" || l.Type == "line") ? l.Length : ((l.Type == "dot" || l.Type == "text") ? l.Size : l.Width); }
    public bool SimpleGet(string kind, out int v, out int min, out int max) {
        v = 0; min = 0; max = 100; var d = Doc;
        if (d.Mode == 2) {
            if (kind == "size") { v = d.IScale; min = 10; max = 400; return true; }
            if (kind == "op") { v = d.IOpacity; min = 10; max = 100; return true; }
            return false;
        }
        if (d.Mode == 1) {
            switch (kind) {
                case "size":
                    if (d.CShape == 2) { v = d.CDot; min = 1; max = 12; } else if (d.CShape == 3) { v = d.CRing; min = 4; max = 60; } else { v = d.CArm; min = 1; max = 30; }
                    return true;
                case "thick": v = d.CThick; min = 1; max = 10; return d.CShape != 2;
                case "gap": v = d.CGap; min = 0; max = 30; return d.CShape == 0 || d.CShape == 1 || d.CShape == 4;
                case "op": v = d.COpacity; min = 10; max = 100; return true;
                case "outline": v = d.COutline ? 1 : 0; return true;
            }
            return false;
        }
        var L = RefLayer(kind == "op" || kind == "outline" || kind == "shadow" ? "any" : kind);
        if (L == null) return false;
        if (kind == "shadow") { v = L.ShadowOn ? 1 : 0; return true; }
        switch (kind) {
            case "size": v = SizeOf(L); if (L.Type == "lines") { min = 1; max = 40; } else if (L.Type == "dot") { min = 1; max = 30; } else if (L.Type == "text") { min = 4; max = 60; } else { min = 4; max = 120; } return true;
            case "thick": v = L.Thickness; min = 1; max = 12; return true;
            case "gap": v = L.Gap; min = 0; max = 30; return true;
            case "op": v = L.Opacity; min = 10; max = 100; return true;
            case "outline": v = L.OutlineOn ? 1 : 0; return true;
        }
        return false;
    }
    public void SimpleSet(string kind, int v, Color c, string key) {
        BeginChange(key);
        var d = Doc;
        if (d.Mode == 2) { if (kind == "size") d.IScale = v; else if (kind == "op") d.IOpacity = v; }
        else if (d.Mode == 1) {
            switch (kind) {
                case "color": d.CColor = c; break;
                case "size": if (d.CShape == 2) d.CDot = v; else if (d.CShape == 3) d.CRing = v; else d.CArm = v; break;
                case "thick": d.CThick = v; break;
                case "gap": d.CGap = v; break;
                case "op": d.COpacity = v; break;
                case "outline": d.COutline = v != 0; break;
            }
        } else {
            var R = RefLayer(kind == "size" ? "size" : "any");
            int delta = (kind == "size" && R != null) ? v - SizeOf(R) : 0;
            foreach (var l in d.Layers) {
                if (l.Type == "image") continue;
                switch (kind) {
                    case "color": l.Color = c; break;
                    case "op": l.Opacity = v; break;
                    case "outline": l.OutlineOn = v != 0; break;
                    case "shadow": l.ShadowOn = v != 0; break;
                    case "gap": if (l.Type == "lines") l.Gap = v; break;
                    case "thick": if (l.Type == "lines" || (l.Type != "dot" && l.Type != "text" && !l.Filled)) l.Thickness = v; break;
                    case "size":
                        if (R == null || l.Type != R.Type) break;   // only the layers of the same kind grow (a ring keeps its centre dot small)
                        if (l.Type == "lines" || l.Type == "line") l.Length = Math.Max(1, l.Length + delta);
                        else if (l.Type == "dot" || l.Type == "text") l.Size = Math.Max(1, l.Size + delta);
                        else { l.Width = Math.Max(2, l.Width + delta); l.Height = Math.Max(2, l.Height + delta); }
                        break;
                }
                l.Clamp();
            }
        }
        d.Clamp(); Commit(kind == "outline" || kind == "shadow");
    }
    public void RaiseShare(string what) {
        Flush();
        EventHandler h = what == "copy" ? CodeCopyRequested : (what == "paste" ? CodePasteRequested : (what == "export" ? ExportRequested : (what == "import" ? ImportRequested : (what == "genimg" ? ImageGenRequested : (what == "reaction" ? ReactionRequested : null)))));
        if (h != null) h(this, EventArgs.Empty);
    }
    public void RequestImage(int target) { ImageTarget = target; Flush(); if (ImageRequested != null) ImageRequested(this, EventArgs.Empty); }
    // Called by PowerShell once the file has been chosen and validated.
    public void SetImage(string path) {
        if (ImageTarget == -2) { EditDoc(null, d => { d.IPath = path; d.Mode = 2; }); FitAll(); return; }
        if (ImageTarget >= 0 && ImageTarget < Doc.Layers.Count && Doc.Layers[ImageTarget].Type == "image") {
            Selected = ImageTarget; EditSel(null, L => L.Path = path, true); return;
        }
        if (Doc.Mode != 0) { BeginChange(null); Doc.ToLayers(); Commit(true); }
        if (Doc.Layers.Count >= CrossDoc.MaxLayers) return;
        var n = CrossTemplates.NewLayer("image", Doc); n.Path = path;
        var img = CrossImages.Get(path);
        if (img != null && Math.Max(img.Width, img.Height) > 64) n.Scale = Math.Max(10, Math.Min(100, (int)(6400 / Math.Max(img.Width, img.Height))));   // big picture: starts small, the player scales it up
        string fn = System.IO.Path.GetFileNameWithoutExtension(path) ?? ""; if (fn.Length > 0 && fn.Length < 13 && !System.Text.RegularExpressions.Regex.IsMatch(fn, "^[0-9a-f]{12}$")) n.Name = fn;
        Insert(n);
        if (view == 0) SetView(1);
        ShowTab(0);
    }
    public void DeleteSelected() {
        if (SelLayer == null) return;
        BeginChange(null); Doc.Layers.RemoveAt(Selected);
        Selected = Math.Min(Selected, Doc.Layers.Count - 1); Commit(true);
    }
    public void DuplicateSelected() {
        var L = SelLayer; if (L == null) return;
        if (Doc.Layers.Count >= CrossDoc.MaxLayers) { ActiveCanvas.Flash(global::L.F("Limit reached: {0} layers", CrossDoc.MaxLayers)); return; }
        var c = L.Clone(); string nm = global::L.F("{0} copy", CrossLayer.Label(L.Name)); c.Name = nm.Length > 32 ? nm.Substring(0, 32) : nm;
        Insert(c);
    }
    public void MoveSelected(int dir) {
        int i = Selected, j = i + dir; if (SelLayer == null || j < 0 || j >= Doc.Layers.Count) return;
        BeginChange(null); var t = Doc.Layers[i]; Doc.Layers[i] = Doc.Layers[j]; Doc.Layers[j] = t; Selected = j; Commit(true);
    }
    public void ToggleVisible(int i) {
        if (i < 0 || i >= Doc.Layers.Count) return;
        BeginChange(null); Doc.Layers[i].Visible = !Doc.Layers[i].Visible; Commit(i == Selected);
    }
    public void Rename(int i, string name) {
        if (i < 0 || i >= Doc.Layers.Count) return;
        name = (name ?? "").Trim(); if (name.Length == 0 || name == Doc.Layers[i].Name) return;
        BeginChange(null); Doc.Layers[i].Name = name; Doc.Layers[i].Clamp(); Commit(false);
    }
    public void MoveLayer(int i, int x, int y, string key) {
        if (i < 0 || i >= Doc.Layers.Count) return;
        var L = Doc.Layers[i]; if (L.X == x && L.Y == y) return;
        BeginChange(key == null ? null : key + "@" + i); L.X = x; L.Y = y; L.Clamp(); Commit(true);
    }
    // Corner handle: (dx, dy) = distance from the layer centre to the mouse, in screen pixels.
    public void ResizeLayer(int i, float dx, float dy, bool keepRatio, string key) {
        if (i < 0 || i >= Doc.Layers.Count) return;
        var L = Doc.Layers[i]; var before = CrossTemplates.Key(L);
        var n = L.Clone(); float k = Math.Max(0.1f, L.Scale / 100f), m = Math.Max(dx, dy);
        switch (L.Type) {
            case "lines": n.Length = (int)Math.Round(m / k - L.Gap - L.Thickness / 2f); break;
            case "line": n.Length = (int)Math.Round(2 * m / k); break;
            case "dot": n.Size = (int)Math.Round(2 * m / k); break;
            case "image": case "text": {
                var c = L.Clone(); c.Scale = 100; c.X = 0; c.Y = 0; c.Rotation = 0; var b = CrossRender.Bounds(c, 0, 0);
                float hw = Math.Max(1f, b.Width / 2f), hh = Math.Max(1f, b.Height / 2f);
                n.Scale = (int)Math.Round(100 * Math.Max(dx / hw, dy / hh)); break; }
            default: {
                int w = (int)Math.Round(2 * dx / k), h = (int)Math.Round(2 * dy / k);
                if (keepRatio || ((L.Type == "circle" || L.Type == "arc") && LinkCircle && L.Width == L.Height)) { int s = Math.Max(w, h); if (L.Width == L.Height) { w = s; h = s; } else { float r = L.Height / (float)Math.Max(1, L.Width); w = s; h = (int)Math.Round(s * r); } }
                n.Width = w; n.Height = h; break; }
        }
        n.Clamp();
        if (CrossTemplates.Key(n) == before) return;
        BeginChange(key + "@" + i); Doc.Layers[i] = n; Commit(true);
    }
    public void Nudge(int dx, int dy) { var L = SelLayer; if (L == null || Doc.Mode != 0) return; MoveLayer(Selected, L.X + dx, L.Y + dy, "nudge"); }   // arrow presses in a row = one undo step

    public Color CurrentColor() {
        if (Doc.Mode == 1) return Doc.CColor;
        foreach (var l in Doc.Layers) if (l.Visible && l.Type != "image") return l.Color;
        return Color.FromArgb(0, 255, 120);
    }
    // Start over: the classic green cross, no reaction (one undo brings the crosshair back). Stick settings stay.
    public void ResetMode() {
        BeginChange(null);
        Doc.Mode = 0; Doc.Layers = CrossTemplates.Build("Classic", Color.FromArgb(0, 255, 120)); Selected = Doc.Layers.Count - 1; /*i18n-ok*/
        CrossReact.ApplyKind(Doc, "none"); Doc.RStrength = 50; Doc.RSpeed = 60; Doc.RWhat = 0; Doc.REase = 1;
        Commit(true); FitAll();
        ActiveCanvas.Flash(global::L.T("Back to the default. Undo brings yours back."));
    }
    public void Undo() {
        if (undo.Count == 0) return;
        var cur = new Snap(); cur.Doc = Doc.Clone(); cur.Sel = Selected; redo.Add(cur);
        var s = undo[undo.Count - 1]; undo.RemoveAt(undo.Count - 1);
        Doc = s.Doc; Selected = Math.Min(s.Sel, Doc.Layers.Count - 1); lastKey = null; Commit(true);
    }
    public void Redo() {
        if (redo.Count == 0) return;
        var cur = new Snap(); cur.Doc = Doc.Clone(); cur.Sel = Selected; undo.Add(cur);
        var s = redo[redo.Count - 1]; redo.RemoveAt(redo.Count - 1);
        Doc = s.Doc; Selected = Math.Min(s.Sel, Doc.Layers.Count - 1); lastKey = null; Commit(true);
    }
    // Old callers (classic / image modes are still read and drawn; the Editor turns them into layers).
    public void SetMode(int m) {
        m = Math.Max(0, Math.Min(2, m)); if (m == Doc.Mode) return;
        BeginChange(null); Doc.Mode = m; Commit(true); FitAll();
    }
    // Shared code / zip import / My crosshairs: takes the look and its reaction, keeps the stick settings.
    public void ApplyShared(CrossDoc d) {
        if (d == null) return;
        BeginChange(null); var c = d.Clone(); c.Clamp(); Doc.Mode = c.Mode;
        if (c.Mode == 0) { Doc.Layers = c.Layers; Selected = Doc.Layers.Count - 1; }
        else if (c.Mode == 1) { Doc.CShape = c.CShape; Doc.CArm = c.CArm; Doc.CThick = c.CThick; Doc.CGap = c.CGap; Doc.CDot = c.CDot; Doc.CRing = c.CRing; Doc.COpacity = c.COpacity; Doc.COutline = c.COutline; Doc.CColor = c.CColor; }
        else { Doc.IPath = c.IPath; Doc.IScale = c.IScale; Doc.IOpacity = c.IOpacity; }
        Doc.RKind = c.RKind; Doc.RMove = c.RMove; Doc.RShoot = c.RShoot; Doc.RAim = c.RAim; Doc.RHold = c.RHold; Doc.RShrink = c.RShrink;
        Doc.RWhat = c.RWhat; Doc.RStrength = c.RStrength; Doc.RSpeed = c.RSpeed; Doc.REase = c.REase;
        if (view == 1 && Doc.Mode != 0) { Doc.ToLayers(); Selected = Doc.Layers.Count - 1; }
        Commit(true); FitAll();
    }
    public void RaiseShowNow() { Flush(); if (ShowNowRequested != null) ShowNowRequested(this, EventArgs.Empty); }
    public void SetZoom(int z) { canvas.SetZoom(z); }

    protected override bool ProcessCmdKey(ref Message msg, Keys keyData) {
        if (!(SK.Focused() is TextBox)) {
            if (keyData == (Keys.Control | Keys.Z)) { Undo(); return true; }
            if (keyData == (Keys.Control | Keys.Y) || keyData == (Keys.Control | Keys.Shift | Keys.Z)) { Redo(); return true; }
            if (view != 1 || Doc.Mode != 0) return base.ProcessCmdKey(ref msg, keyData);
            if (keyData == (Keys.Control | Keys.D)) { DuplicateSelected(); return true; }
            if (keyData == Keys.Delete && (canvas.Focused || drawPanel.List.Focused)) { DeleteSelected(); return true; }
            if (keyData == Keys.F2 && SelLayer != null) { drawPanel.List.BeginRename(Selected); return true; }
        }
        return base.ProcessCmdKey(ref msg, keyData);
    }
}
