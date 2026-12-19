// Overlays d'affichage des touches (clavier, WASD, souris, manette) dessines par-dessus le jeu,
// + modes de couleur partages (couleur fixe "#RRGGBB" ou "rainbow") utilises aussi par le moniteur de performance.
// Lecture seule des entrees : GetAsyncKeyState (sondage ~60 Hz), Raw Input pour la molette/le mouvement, XInput pour la manette.
// Aucun hook, rien n'est jamais envoye au jeu.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Windows.Forms;

// ---------- Couleurs : fixe "#RRGGBB" ou effet (degrade / cycle, voir ColorFx.cs ; "rainbow" = preset Rainbow) ----------
public struct ColorSlot {
    public Color Fixed;      // plain colour (for an effect: its first colour)
    public ColorFx Fx;       // null = plain colour
    bool legacy;             // parsed from the old word "rainbow": At(..., speed) keeps honouring the old speed
    // True when the slot animates (name kept for older callers).
    public bool Rainbow { get { return Fx != null && Fx.Animated; } }
    public bool Animated { get { return Fx != null && Fx.Animated; } }
    public bool Spatial { get { return Fx != null && Fx.Spatial; } }
    public int Dir { get { return Fx != null ? Fx.Dir : 0; } }
    public static ColorSlot Parse(string s, Color def) { return Parse(s, def, 0); }
    // legacySpeed: speed (1..10) given to an old "rainbow" value (0 = default 4).
    public static ColorSlot Parse(string s, Color def, int legacySpeed) {
        ColorSlot c = new ColorSlot(); c.Fixed = def;
        if (s == null) return c;
        s = s.Trim();
        if (ColorFx.IsRainbowWord(s)) { c.Fx = ColorFx.Parse(ColorFx.LegacyRainbow(legacySpeed > 0 ? legacySpeed : 4)); c.legacy = true; c.Fixed = c.Fx.First; return c; }
        if (ColorFx.IsFx(s)) { ColorFx f = ColorFx.Parse(s); if (f != null) { c.Fx = f; c.Fixed = f.First; } return c; }
        if (s.Length == 7 && s[0] == '#') {
            int v;
            if (int.TryParse(s.Substring(1), NumberStyles.HexNumber, CultureInfo.InvariantCulture, out v))
                c.Fixed = Color.FromArgb(255, (v >> 16) & 255, (v >> 8) & 255, v & 255);
        }
        return c;
    }
    // Colour at position p (0..1 along the slot's gradient axis) at time 'clock'.
    public Color Sample(double p, double clock) { return Fx == null ? Fixed : Fx.At(p, clock); }
    // Older API: phase (0..1) = position, speed only used by an old "rainbow" value.
    public Color At(double clock, double phase, int speed) {
        if (Fx == null) return Fixed;
        ColorFx f = Fx;
        if (legacy && speed != f.GSpeed) { f = f.Clone(); f.GSpeed = Math.Max(1, Math.Min(10, speed)); }
        return f.At(Math.Max(0, Math.Min(1, phase)), clock);
    }
}

public static class ColorMode {
    static Stopwatch sw = Stopwatch.StartNew();
    public static double Clock { get { return sw.Elapsed.TotalSeconds; } }
    public static bool IsRainbow(string s) { return s != null && string.Equals(s.Trim(), "rainbow", StringComparison.OrdinalIgnoreCase); }
    public static Color Hue(double h) {
        h = h - Math.Floor(h);
        double x = h * 6; int i = (int)Math.Floor(x); double f = x - i;
        double v = 1.0, s = 0.82, p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f));
        double r, g, b;
        switch (i % 6) {
            case 0: r = v; g = t; b = p; break;
            case 1: r = q; g = v; b = p; break;
            case 2: r = p; g = v; b = t; break;
            case 3: r = p; g = q; b = v; break;
            case 4: r = t; g = p; b = v; break;
            default: r = v; g = p; b = q; break;
        }
        return Color.FromArgb(255, (int)(r * 255), (int)(g * 255), (int)(b * 255));
    }
    public static Color Fade(Color c, float a) {
        if (a < 0) a = 0; if (a > 1) a = 1;
        return Color.FromArgb((int)(c.A * a), c.R, c.G, c.B);
    }
}

// ---------- Une seule minuterie partagee par tous les calques (s'arrete quand plus personne n'en a besoin) ----------
public interface IOverlayTick { void OverlayTick(double dt); }

public static class OverlayTicker {
    static Timer tm;
    static List<IOverlayTick> subs = new List<IOverlayTick>();
    static double last;
    public static long Beats;              // ticks fired so far (a soak test / the watchdog read it: it must keep growing)
    public static double LastBeat;         // ColorMode.Clock of the last tick
    public static double LongestGap;       // longest time between two ticks (UI thread stall), seconds
    public static int Restarts;            // times the watchdog had to restart the timer
    public static int Count { get { return subs.Count; } }
    public static void Add(IOverlayTick t) {
        if (OverlayThread.IsOverlay) { OverTicker.Add(t); return; }   // overlay windows tick on the overlay thread (OverlayHost.cs)
        if (!subs.Contains(t)) subs.Add(t);
        if (tm == null) { tm = new Timer(); tm.Interval = Th.FrameMs; tm.Tick += delegate { Fire(); }; }
        if (!tm.Enabled) { last = ColorMode.Clock; LastBeat = last; tm.Start(); }
    }
    // Called from the app's own slow tick: someone is subscribed but the timer is stopped (or its object was lost) = start it again.
    // Returns true when it had to restart.
    public static bool Watchdog() {
        if (OverlayThread.Running) OverlayThread.Post(delegate { OverTicker.Watchdog(); });   // the overlay thread's own clock
        if (subs.Count == 0) return false;
        if (tm != null && tm.Enabled) return false;
        try { if (tm != null) tm.Dispose(); } catch (Exception) { }
        tm = new Timer(); tm.Interval = Th.FrameMs; tm.Tick += delegate { Fire(); };
        last = ColorMode.Clock; LastBeat = last; tm.Start(); Restarts++;
        return true;
    }
    public static void Remove(IOverlayTick t) {
        if (OverlayThread.IsOverlay) { OverTicker.Remove(t); return; }
        subs.Remove(t);
        if (subs.Count == 0 && tm != null) tm.Stop();
    }
    static void Fire() {
        try {
            double now = ColorMode.Clock;
            if (LastBeat > 0 && now - LastBeat > LongestGap) LongestGap = now - LastBeat;
            LastBeat = now; Beats++;
            if (tm != null && tm.Interval != Th.FrameMs) tm.Interval = Th.FrameMs;   // efficiency mode: ~30 fps
            double dt = Math.Min(0.1, Math.Max(0.001, now - last)); last = now;
            IOverlayTick[] copy = subs.ToArray();
            foreach (IOverlayTick s in copy) { try { s.OverlayTick(dt); } catch (Exception) { } }
        } catch (Exception) { }   // a tick never throws out of the timer
    }
}

// ---------- Raw Input souris : molette + mouvement relatif (marche meme quand le jeu bloque le curseur) ----------
public static class RawMouse {
    [StructLayout(LayoutKind.Sequential)] struct RID { public ushort Page, Usage; public uint Flags; public IntPtr Target; }
    [DllImport("user32.dll", SetLastError = true)] static extern bool RegisterRawInputDevices(RID[] d, uint n, uint size);
    [DllImport("user32.dll")] static extern uint GetRawInputData(IntPtr h, uint cmd, IntPtr data, ref uint size, uint header);
    class Sink : NativeWindow {
        public Sink() { CreateHandle(new CreateParams()); }
        protected override void WndProc(ref Message m) { if (m.Msg == 0x00FF) OnInput(m.LParam); base.WndProc(ref m); }
    }
    static Sink sink; static int refs; static IntPtr buf = IntPtr.Zero;
    public static long X, Y;
    public static int WheelUp, WheelDown;
    public static bool Active { get { return refs > 0 && sink != null; } }
    static readonly object gate = new object();
    // The raw-input window lives on the overlay thread (its messages arrive there, so a busy main thread cannot starve the mouse overlay).
    public static void Acquire() { bool first; lock (gate) { refs++; first = refs == 1; } if (first) Register(true); }
    public static void Release() { bool last; lock (gate) { if (refs <= 0) return; refs--; last = refs == 0; } if (last) Register(false); }
    static void Register(bool on) {
        if (!OverlayThread.IsOverlay) { OverlayThread.Invoke(delegate { Register(on); }); return; }
        try {
            if (on && sink == null) sink = new Sink();
            RID[] d = new RID[1]; d[0].Page = 1; d[0].Usage = 2;
            if (on) { d[0].Flags = 0x100; d[0].Target = sink.Handle; } else { d[0].Flags = 0x1; d[0].Target = IntPtr.Zero; }
            RegisterRawInputDevices(d, 1, (uint)Marshal.SizeOf(typeof(RID)));
        } catch (Exception) { }
    }
    static void OnInput(IntPtr h) {
        try {
            if (buf == IntPtr.Zero) buf = Marshal.AllocHGlobal(256);
            uint size = 256; int hdr = 8 + 2 * IntPtr.Size;
            uint r = GetRawInputData(h, 0x10000003, buf, ref size, (uint)hdr);
            if (r == 0xFFFFFFFF || r == 0) return;
            if (Marshal.ReadInt32(buf, 0) != 0) return;            // RIM_TYPEMOUSE
            int flags = Marshal.ReadInt16(buf, hdr) & 0xFFFF;
            int bf = Marshal.ReadInt16(buf, hdr + 4) & 0xFFFF;
            short bd = Marshal.ReadInt16(buf, hdr + 6);
            if ((flags & 1) == 0) { X += Marshal.ReadInt32(buf, hdr + 12); Y += Marshal.ReadInt32(buf, hdr + 16); }
            if ((bf & 0x0400) != 0) { if (bd > 0) WheelUp++; else if (bd < 0) WheelDown++; }
        } catch (Exception) { }
    }
}

// ---------- Manette XInput complete (classe Pad d'Extras.cs non modifiee) ----------
public static class PadReader {
    // The pad comes from the shared hub (PadScan): this is only a copy of its last state, never an XInput call.
    public static bool Connected { get { return PadScan.Index >= 0; } }
    public static bool Read(InputSnapshot o) {
        o.PadOn = false; o.Buttons = 0; o.LT = o.RT = o.LX = o.LY = o.RX = o.RY = 0;
        PadScan.GP g;
        if (!PadScan.Read(out g)) return false;
        o.PadOn = true; o.Buttons = g.Buttons;
        o.LT = g.LT > 20 ? (g.LT - 20) / 235f : 0f;
        o.RT = g.RT > 20 ? (g.RT - 20) / 235f : 0f;
        Stick(g.LX, g.LY, 7849, out o.LX, out o.LY);
        Stick(g.RX, g.RY, 8689, out o.RX, out o.RY);
        return true;
    }
    static void Stick(short x, short y, int dead, out float ox, out float oy) {
        float fx = Math.Max(-1f, x / 32767f), fy = Math.Max(-1f, y / 32767f);
        float m = (float)Math.Sqrt(fx * fx + fy * fy), d = dead / 32767f;
        if (m <= d) { ox = 0; oy = 0; return; }
        float k = Math.Min(1f, (m - d) / (1 - d)) / m; ox = fx * k; oy = fy * k;
    }
}

// ---------- Binding a paddle: the key or pad button held right now ----------
public static class InputCapture {
    [DllImport("user32.dll")] static extern short GetAsyncKeyState(int vk);
    static readonly int[] PadBits = { 12, 13, 14, 15, 8, 9, 4, 5, 6, 7, 0, 1, 2, 3 };
    static readonly string[] PadNames = { "D-pad up", "D-pad down", "D-pad left", "D-pad right", "Menu", "View", "Left stick", "Right stick", "LB", "RB", "", "", "A", "B", "X", "Y" }; // i18n: keys
    // Held key (1..254) or pad button (400 + bit); -1 = Esc (cancel); 0 = nothing. Left / right click and the generic
    // Shift / Ctrl / Alt codes are skipped (the left / right variants are reported instead).
    public static int Held() {
        if ((GetAsyncKeyState(0x1B) & 0x8000) != 0) return -1;
        var s = new InputSnapshot();
        if (PadReader.Read(s) && s.Buttons != 0) foreach (int b in PadBits) if (((s.Buttons >> b) & 1) != 0) return 400 + b;
        for (int vk = 3; vk <= 254; vk++) {
            if (vk == 0x10 || vk == 0x11 || vk == 0x12 || vk == 0x1B) continue;
            if ((GetAsyncKeyState(vk) & 0x8000) != 0) return vk;
        }
        return 0;
    }
    // Custom overlays: the key or mouse button held right now, mouse clicks included (1..254, no pad, generic
    // Shift / Ctrl / Alt skipped). The caller first waits for everything to be released, so the click on "Add key" is not taken.
    public static int HeldKey() {
        for (int vk = 1; vk <= 254; vk++) {
            if (vk == 0x10 || vk == 0x11 || vk == 0x12 || vk == 3) continue;
            if ((GetAsyncKeyState(vk) & 0x8000) != 0) return vk;
        }
        return 0;
    }
    public static string Name(int code) {
        if (code >= 400 && code <= 415) { string n = PadNames[code - 400]; return n.Length > 0 ? global::L.F("Pad {0}", global::L.T(n)) : ""; }
        if (code < 1 || code > 254) return "";
        switch (code) {
            case 0x04: return global::L.T("Middle click"); case 0x05: return global::L.T("Mouse back"); case 0x06: return global::L.T("Mouse forward");
            case 0x20: return global::L.T("Space"); case 0xA0: return global::L.T("Left Shift"); case 0xA1: return global::L.T("Right Shift");
            case 0xA2: return global::L.T("Left Ctrl"); case 0xA3: return global::L.T("Right Ctrl"); case 0xA4: return global::L.T("Left Alt"); case 0xA5: return global::L.T("Right Alt");
        }
        if (code >= 0x30 && code <= 0x39) return ((char)code).ToString();
        if (code >= 0x41 && code <= 0x5A) return ((char)code).ToString();
        return ((System.Windows.Forms.Keys)code).ToString();
    }
}

// ---------- Etat des entrees a un instant ----------
public class InputSnapshot {
    public bool[] Key = new bool[256];
    public float WheelUp, WheelDown, MoveX, MoveY;
    public bool PadOn; public int Buttons;
    public float LT, RT, LX, LY, RX, RY;
    public void Clear() {
        Array.Clear(Key, 0, Key.Length);
        WheelUp = WheelDown = MoveX = MoveY = 0; PadOn = false; Buttons = 0; LT = RT = LX = LY = RX = RY = 0;
    }
}

public class InputPoller {
    [DllImport("user32.dll")] static extern short GetAsyncKeyState(int vk);
    long lx, ly; int lu, ld; bool first = true;
    // Renvoie vrai s'il y a une activite (touche, bouton, mouvement).
    public bool Poll(InputSnapshot s, int[] vks, bool pad, bool mouse, double dt) {
        bool any = false;
        foreach (int vk in vks) {
            if (vk <= 0 || vk > 255) continue;
            bool d = (GetAsyncKeyState(vk) & 0x8000) != 0;
            s.Key[vk] = d; any |= d;
        }
        float decay = (float)(dt / 0.22);
        s.WheelUp = Math.Max(0f, s.WheelUp - decay); s.WheelDown = Math.Max(0f, s.WheelDown - decay);
        if (mouse && RawMouse.Active) {
            if (first) { lx = RawMouse.X; ly = RawMouse.Y; lu = RawMouse.WheelUp; ld = RawMouse.WheelDown; first = false; }
            if (RawMouse.WheelUp != lu) { s.WheelUp = 1f; lu = RawMouse.WheelUp; any = true; }
            if (RawMouse.WheelDown != ld) { s.WheelDown = 1f; ld = RawMouse.WheelDown; any = true; }
            long dx = RawMouse.X - lx, dy = RawMouse.Y - ly; lx = RawMouse.X; ly = RawMouse.Y;
            float tx = (float)(dx / (Math.Max(0.005, dt) * 1800.0)), ty = (float)(dy / (Math.Max(0.005, dt) * 1800.0));
            float m = (float)Math.Sqrt(tx * tx + ty * ty); if (m > 1) { tx /= m; ty /= m; }
            float k = (float)Math.Min(1.0, dt * 14);
            s.MoveX += (tx - s.MoveX) * k; s.MoveY += (ty - s.MoveY) * k;
            if (m > 0.05f) any = true;
        } else { s.MoveX = 0; s.MoveY = 0; }
        if (pad) {
            if (PadReader.Read(s)) any |= s.Buttons != 0 || s.LT > 0.05f || s.RT > 0.05f || Math.Abs(s.LX) + Math.Abs(s.LY) + Math.Abs(s.RX) + Math.Abs(s.RY) > 0.3f;
        } else { s.PadOn = false; s.Buttons = 0; s.LT = s.RT = s.LX = s.LY = s.RX = s.RY = 0; }
        return any;
    }
}

// ---------- Element d'un overlay ----------
public class OvElem {
    public RectangleF R;              // final rectangle (px at 100 %): after hiding, compaction and spacing
    public RectangleF Cell;           // layout cell (px at 100 %) before compaction; keys: the whole unit cell
    public string Id = "";            // id for the key picker ("" = decor, always shown)
    public bool Key, Hidden;
    public string Label = ""; public int Src; public int Shape; public bool Small; public float Fs;
    public float A, V, X, Y;          // animation 0..1, valeur analogique, position du stick
    public float P = 1f;              // press pulse progress 0..1 (Pop / Ripple), 1 = finished
    public bool Rising;               // A is going up (press) rather than down (release)
    internal GraphicsPath Ink; internal string InkKey;   // label glyphs placed in R (cache)
    internal PointF[] Shell;          // custom outline (px at 100 %, relative to the cell): pad bumpers / triggers
    internal RectangleF LabelBox;     // where the label goes inside a Shell element (same space)
    public ColorSlot Tint;            // free layout: this key's own colour (outline when idle, fill when pressed)
    public bool HasTint;              // false = use the overlay's colours
}

// One element of a free custom layout (the editor in src\ui\OverlayEditor.cs and the model in src\core\Overlays.ps1 share it).
// X / Y / W / H in key units (quarter units: 0.25 steps), Code 0 = a plain label that never lights up.
public class CustomCell {
    public int Code;
    public float X, Y, W = 1f, H = 1f;
    public int Shape;                 // 0 square key, 1 round, 7 pill
    public string Label = "";         // "" = the key's own name
    public string Color = "";         // "" = the overlay's colours, else #RRGGBB
    public CustomCell() { }
    public CustomCell(int code, float x, float y, float w, float h) { Code = code; X = x; Y = y; W = w; H = h; }
    public CustomCell Copy() { return (CustomCell)MemberwiseClone(); }
    public static float Snap(float v, float step) { return step <= 0f ? v : (float)Math.Round(v / step) * step; }
    public void Clamp() {
        if (!(Code == 0 || (Code >= 1 && Code <= 254 && Code != 3) || Code == 300 || Code == 301 || (Code >= 400 && Code <= 415 && Code != 410 && Code != 411))) Code = 0;
        if (float.IsNaN(X) || float.IsInfinity(X)) X = 0f; if (float.IsNaN(Y) || float.IsInfinity(Y)) Y = 0f;
        if (float.IsNaN(W) || float.IsInfinity(W)) W = 1f; if (float.IsNaN(H) || float.IsInfinity(H)) H = 1f;
        X = Math.Max(0f, Math.Min(60f, X)); Y = Math.Max(0f, Math.Min(40f, Y));
        W = Math.Max(0.5f, Math.Min(12f, W)); H = Math.Max(0.5f, Math.Min(8f, H));
        if (Shape != 1 && Shape != 7) Shape = 0;
        if (Label == null) Label = ""; if (Label.Length > 6) Label = Label.Substring(0, 6);
        if (Color == null || !System.Text.RegularExpressions.Regex.IsMatch(Color, "^#[0-9A-Fa-f]{6}$")) Color = "";
    }
}
// Shape : 0 touche, 1 rond, 2 gachette (remplissage), 3 stick, 4 mouvement souris, 5 corps de souris, 6 bouton de souris (decoupe du corps),
//         7 pilule, 8 decor (corps de manette, pave tactile), 9 symbole seul (fleches de molette), 10 corps de manette,
//         11 gachette haute (bumper) collee au corps de manette (contour Shell)
// Src   : 1..255 touche (code virtuel), 300/301 molette haut/bas, 400+n bit n des boutons XInput, 500/501 gachettes, 510/511 sticks, 520 mouvement
// Keyboard ids are PHYSICAL positions named after the US QWERTY key (W = key right of Q): 'WASD only' shows ZQSD on AZERTY.

public class OverlayRenderer {
    public const int KindKeyboard = 0, KindWasd = 1, KindMouse = 2, KindPad = 3, KindCustom = 4;
    // Custom overlay (KindCustom): the keys / mouse buttons the player picked (1..254, 300 / 301 wheel), and how they are laid
    // out: 0 like on the keyboard (mouse buttons on the right), 1 one row, 2 grid.
    public int[] CustomKeys = new int[0];
    public int CustomArr = 0;
    public const int CustomMax = 24;
    // Free layout (set by the editor / model): when it holds cells, CustomKeys / CustomArr are ignored and every cell sits where it was put.
    public CustomCell[] CustomFree;
    public const int FreeMax = 48;
    bool FreeMode { get { return Kind == KindCustom && CustomFree != null && CustomFree.Length > 0; } }
    // Positions (key units of 40 px) the old arrangements give to a list of codes: used once to turn an overlay into a free layout.
    // Returns { code, x, y, w, h } per key, in order.
    public static float[][] LayoutOf(int[] keys, int arr, int layout) {
        var r = new OverlayRenderer(); r.Kind = KindCustom; r.CustomKeys = keys ?? new int[0]; r.CustomArr = C(arr, 0, 2); r.Layout = C(layout, 0, 2); r.CustomFree = null; r.Hide = ""; r.Build();
        var l = new List<float[]>();
        foreach (OvElem e in r.Elems) if (e.Key && e.Id.StartsWith("K")) l.Add(new float[] { e.Src, e.Cell.X / 40f, e.Cell.Y / 40f, e.Cell.Width / 40f, e.Cell.Height / 40f });
        return l.ToArray();
    }
    public const int LayoutQwerty = 0, LayoutAzerty = 1, LayoutQwertz = 2;
    public int Kind = 1, Opt = 1, Scale = 100, Alpha = 100, Radius = 6, Speed = 4;
    public int Layout = 0;
    public bool Azerty { get { return Layout == LayoutAzerty; } set { Layout = value ? LayoutAzerty : LayoutQwerty; } }
    public int Spacing = 3;        // px between keys at 100 %
    public int BorderW = 12;       // border thickness in tenths of px at 100 % (0 = no border)
    public int Weight = 2;         // label weight: 0 Medium, 1 SemiBold, 2 Bold
    public int FontPct = 100;      // label size, % of the automatic size
    public int FillA = 0, BorderA = 100, LabelA = 100, FillOnA = 100, LabelOnA = 100;   // opacity of each colour, %
    public bool Keep;              // hidden keys keep their slot (no compaction)
    // Press animation: how a key / button lights up and releases. Driven by Step() (the shared overlay tick), nothing
    // runs while idle. 0 Instant (on / off, no motion), 1 Fade (default: slow soft release), 2 Bounce (the key swells
    // and settles), 3 Glow (a wide halo while held), 4 Ripple (a ring spreads out from the key).
    public const int AnimNone = 0, AnimFade = 1, AnimPop = 2, AnimGlow = 3, AnimRipple = 4;
    public static readonly string[] AnimNames = { "Instant", "Fade", "Bounce", "Glow", "Ripple" }; // i18n: keys
    int anim = AnimFade;
    public int Anim { get { return anim; } set { anim = C(value, 0, 4); } }
    // seconds: press, release, pulse
    static readonly float[] AnimUp = { 0.001f, 0.05f, 0.03f, 0.04f, 0.03f };
    static readonly float[] AnimDn = { 0.001f, 0.45f, 0.14f, 0.40f, 0.14f };
    static readonly float[] AnimPulse = { 0f, 0f, 0.34f, 0f, 0.55f };
    // Displayed press amount: ease-out both ways (fast start, soft landing).
    float PressAmt(OvElem e) {
        float a = e.A;
        if (anim == AnimNone || a <= 0f || a >= 1f) return a;
        return e.Rising ? 1f - (1f - a) * (1f - a) : a * a;
    }
    public string Hide = "";       // hidden element ids, comma separated
    // Controller paddles P1..P4: XInput does not report back paddles, so each one shows the key (1..254) or XInput
    // button (400 + bit) it is mapped to: "P1=412,P3=32". Unbound paddles are drawn but never light up.
    public string Binds = "";
    public static readonly string[] PaddleIds = { "P1", "P2", "P3", "P4" };
    public static bool ValidBind(int code) { return (code >= 1 && code <= 254) || (code >= 400 && code <= 415 && code != 410 && code != 411); }
    int BindOf(string id) {
        foreach (string part in (Binds ?? "").Split(',')) {
            int i = part.IndexOf('='); if (i <= 0) continue;
            int v; if (part.Substring(0, i).Trim() == id && int.TryParse(part.Substring(i + 1).Trim(), out v) && ValidBind(v)) return v;
        }
        return 0;
    }
    public ColorSlot Fill, Border, Label, FillOn, LabelOn;
    public List<OvElem> Elems = new List<OvElem>();
    public float BaseW = 10, BaseH = 10;
    public int[] Vks = new int[0];
    public bool WantPad, WantMouse, HasRainbow;
    // Controller line-art (PadArt.cs): Opt picks the layout (0 Xbox, 1 PlayStation, 2 Switch Pro, 3 Generic), ArtFill the body fill.
    bool art; public int ArtFill = 1;
    public bool Art { get { return art; } set { if (art != value) { art = value; if (Elems.Count > 0 && Kind == KindPad) Build(); } } }
    public string HoverId;         // key picker: element under the mouse (outlined)
    bool showHidden;
    // Key picker: every element is laid out (full layout) and hidden ones are drawn as faint dashed ghosts.
    public bool ShowHidden { get { return showHidden; } set { if (showHidden != value) { showHidden = value; Build(); } } }

    public OverlayRenderer() {
        Fill = ColorSlot.Parse("#000000", Color.Black); Border = ColorSlot.Parse("#FFFFFF", Color.White); Label = ColorSlot.Parse("#FFFFFF", Color.White);
        FillOn = ColorSlot.Parse("#FFFFFF", Color.White); LabelOn = ColorSlot.Parse("#000000", Color.Black);
        Build();
    }
    static int C(int v, int lo, int hi) { return Math.Max(lo, Math.Min(hi, v)); }

    // Older call (tests, colour effect shots): opaque fill, keys chosen by the old 'opt' switch.
    public void Configure(int kind, bool azerty, int opt, int scale, int alpha, int radius, int speed, string fill, string border, string label, string fillOn, string labelOn) {
        int k = C(kind, 0, 3);
        ConfigureAll(k, azerty ? 1 : 0, opt, DefaultHide(k, opt), false, scale, alpha, radius, speed, 3, 12, 1, 100,
            fill, border, label, fillOn, labelOn, 100, 100, 100, 100, 100);
    }
    public void ConfigureAll(int kind, int layout, int opt, string hide, bool keep, int scale, int alpha, int radius, int speed,
                             int spacing, int borderW, int weight, int fontPct,
                             string fill, string border, string label, string fillOn, string labelOn,
                             int fillA, int borderA, int labelA, int fillOnA, int labelOnA) {
        Kind = C(kind, 0, 4); Layout = C(layout, 0, 2); Opt = C(opt, 0, 3); Hide = hide ?? ""; Keep = keep;
        Scale = C(scale, 50, 200); Alpha = C(alpha, 20, 100); Radius = C(radius, 0, 20); Speed = C(speed, 1, 10);
        Spacing = C(spacing, 0, 20); BorderW = C(borderW, 0, 60); Weight = C(weight, 0, 2); FontPct = C(fontPct, 60, 150);
        FillA = C(fillA, 0, 100); BorderA = C(borderA, 0, 100); LabelA = C(labelA, 0, 100); FillOnA = C(fillOnA, 0, 100); LabelOnA = C(labelOnA, 0, 100);
        Fill = ColorSlot.Parse(fill, Color.Black, Speed); Border = ColorSlot.Parse(border, Color.White, Speed); Label = ColorSlot.Parse(label, Color.White, Speed);
        FillOn = ColorSlot.Parse(fillOn, Color.White, Speed); LabelOn = ColorSlot.Parse(labelOn, Color.Black, Speed);
        Build();
    }

    public Size PixelSize { get { float s = Scale / 100f; return new Size((int)Math.Ceiling(BaseW * s) + 2, (int)Math.Ceiling(BaseH * s) + 2); } }

    // Hidden ids matching the old switch (wasd: extra keys, mouse: movement).
    public static string DefaultHide(int kind, int opt) {
        if (kind == KindWasd) return opt == 0 ? "D1,D2,D3,D4,Q,E,R,F,Z,X,C,V,LShift,LCtrl,Space" : "D1,D2,D3,D4,Z,X,C,V";
        if (kind == KindMouse) return opt == 0 ? "MOVE" : "";
        if (kind == KindPad) return "P1,P2,P3,P4";
        return "";
    }
    // Every element id of an overlay type (both variants), in layout order.
    public static string[] AllIds(int kind) {
        var r = new OverlayRenderer(); var l = new List<string>();
        for (int o = 0; o < 2; o++) {
            r.Kind = C(kind, 0, 3); r.Opt = o; r.Hide = ""; r.Build();
            foreach (OvElem e in r.Elems) if (e.Id.Length > 0 && !l.Contains(e.Id)) l.Add(e.Id);
        }
        return l.ToArray();
    }

    // ----- construction des dispositions -----
    OvElem Add(float x, float y, float w, float h, string label, int src, int shape, string id) {
        var e = new OvElem(); e.Cell = new RectangleF(x, y, w, h); e.R = e.Cell; e.Label = label ?? ""; e.Src = src; e.Shape = shape; e.Id = id ?? "";
        e.Small = e.Label.Length > 1 && !IsGlyph(e.Label);
        Elems.Add(e); return e;
    }
    // A key on the unit grid (x, y, w in units).
    void K(float x, float y, float w, string label, int vk, float u, string id) {
        var e = Add(x * u, y * u, w * u, u, label, vk, 0, id); e.Key = true;
    }
    // A physical key: label and virtual key come from the chosen layout.
    void P(float x, float y, float w, string id, float u) {
        string label; int vk; KeyOf(id, Layout, out label, out vk);
        K(x, y, w, label, vk, u, id);
    }
    static readonly Dictionary<string, object[]> Phys = MakePhys();
    static Dictionary<string, object[]> MakePhys() {
        var d = new Dictionary<string, object[]>();
        // id -> { qwerty label, vk, azerty label, vk, qwertz label, vk }
        d["Grave"] = new object[] { "`", 0xC0, "²", 0xDE, "^", 0xDC }; /*i18n-ok*/
        d["Minus"] = new object[] { "-", 0xBD, ")", 0xDB, "ß", 0xDB }; /*i18n-ok*/
        d["Equal"] = new object[] { "=", 0xBB, "=", 0xBB, "´", 0xDD }; /*i18n-ok*/
        d["LBr"] = new object[] { "[", 0xDB, "^", 0xDD, "Ü", 0xBA }; /*i18n-ok*/
        d["RBr"] = new object[] { "]", 0xDD, "$", 0xBA, "+", 0xBB }; /*i18n-ok*/
        d["BSlash"] = new object[] { "\\", 0xDC, "*", 0xDC, "#", 0xBF }; /*i18n-ok*/
        d["Semi"] = new object[] { ";", 0xBA, "M", 0x4D, "Ö", 0xC0 }; /*i18n-ok*/
        d["Quote"] = new object[] { "'", 0xDE, "ù", 0xC0, "Ä", 0xDE }; /*i18n-ok*/
        d["Comma"] = new object[] { ",", 0xBC, ";", 0xBE, ",", 0xBC }; /*i18n-ok*/
        d["Period"] = new object[] { ".", 0xBE, ":", 0xBF, ".", 0xBE }; /*i18n-ok*/
        d["Slash"] = new object[] { "/", 0xBF, "!", 0xDF, "-", 0xBD }; /*i18n-ok*/
        d["M"] = new object[] { "M", 0x4D, ",", 0xBC, "M", 0x4D };
        d["Q"] = new object[] { "Q", 0x51, "A", 0x41, "Q", 0x51 };
        d["A"] = new object[] { "A", 0x41, "Q", 0x51, "A", 0x41 };
        d["W"] = new object[] { "W", 0x57, "Z", 0x5A, "W", 0x57 };
        d["Z"] = new object[] { "Z", 0x5A, "W", 0x57, "Y", 0x59 };
        d["Y"] = new object[] { "Y", 0x59, "Y", 0x59, "Z", 0x5A };
        d["RAlt"] = new object[] { "Alt", 0xA5, "AltGr", 0xA5, "AltGr", 0xA5 }; /*i18n-ok*/
        string[] fixedIds = { "Esc", "Back", "Tab", "Caps", "Enter", "LShift", "RShift", "LCtrl", "LWin", "LAlt", "Space", "RWin", "Menu", "RCtrl", /*i18n-ok*/
                              "Ins", "Home", "PgUp", "Del", "End", "PgDn", "Up", "Left", "Down", "Right" }; /*i18n-ok*/
        string[] fixedLab = { "Esc", "Back", "Tab", "Caps", "Enter", "Shift", "Shift", "Ctrl", "Win", "Alt", "", "Win", "Menu", "Ctrl", /*i18n-ok*/
                              "Ins", "Home", "PgUp", "Del", "End", "PgDn", "#up", "#lt", "#dn", "#rt" }; /*i18n-ok*/
        int[] fixedVk = { 0x1B, 0x08, 0x09, 0x14, 0x0D, 0xA0, 0xA1, 0xA2, 0x5B, 0xA4, 0x20, 0x5C, 0x5D, 0xA3, 0x2D, 0x24, 0x21, 0x2E, 0x23, 0x22, 0x26, 0x25, 0x28, 0x27 };
        for (int i = 0; i < fixedIds.Length; i++) d[fixedIds[i]] = new object[] { fixedLab[i], fixedVk[i], fixedLab[i], fixedVk[i], fixedLab[i], fixedVk[i] };
        return d;
    }
    public static void KeyOf(string id, int layout, out string label, out int vk) {
        object[] v;
        int l = C(layout, 0, 2);
        if (Phys.TryGetValue(id, out v)) { label = (string)v[l * 2]; vk = (int)v[l * 2 + 1]; return; }
        if (id.Length == 2 && id[0] == 'D' && char.IsDigit(id[1])) { label = id.Substring(1); vk = id[1]; return; }
        if (id.Length >= 2 && id[0] == 'F' && char.IsDigit(id[1])) { int n; int.TryParse(id.Substring(1), out n); label = id; vk = 0x6F + C(n, 1, 12); return; }
        label = id; vk = id.Length == 1 ? char.ToUpperInvariant(id[0]) : 0;
    }

    // One lock for every renderer: Build / Step / Draw share static caches (label inks, fonts, keyboard cells) and the overlay
    // windows draw on the overlay thread while the page previews draw on the main thread. Never held while waiting for anything.
    public static readonly object Gate = new object();
    public void Build() { lock (Gate) { BuildCore(); } }
    void BuildCore() {
        foreach (OvElem e in Elems) if (e.Ink != null) { e.Ink.Dispose(); e.Ink = null; }
        Elems.Clear();
        switch (Kind) {
            case KindKeyboard: BuildKeyboard(); break;
            case KindWasd: BuildWasd(); break;
            case KindMouse: BuildMouse(); break;
            case KindCustom: BuildCustom(); break;
            default: BuildPad(Opt == 1); break;
        }
        var hs = new HashSet<string>(StringComparer.Ordinal);
        foreach (string p in (Hide ?? "").Split(',')) { string t = p.Trim(); if (t.Length > 0) hs.Add(t); }
        foreach (OvElem e in Elems) e.Hidden = e.Id.Length > 0 && hs.Contains(e.Id);
        Arrange();
        var set = new List<int>();
        WantPad = false; WantMouse = false;
        foreach (OvElem e in Elems) {
            if (e.Hidden) continue;
            if (e.Src > 0 && e.Src < 256 && !set.Contains(e.Src)) set.Add(e.Src);
            if (e.Src >= 400 && e.Src < 520) WantPad = true;
            if (e.Src == 300 || e.Src == 301 || e.Src == 520) WantMouse = true;
        }
        Vks = set.ToArray();
        if (art && Kind == KindPad) PadArt.Place(this);
        HasRainbow = Fill.Rainbow || Border.Rainbow || Label.Rainbow || FillOn.Rainbow || LabelOn.Rainbow;
    }
    bool Shown(OvElem e) { return showHidden || !e.Hidden; }

    // Hidden keys leave no gap: empty vertical / horizontal strips are closed (down to a quarter key between groups,
    // so separate clusters stay apart). 'Keep layout' (and the picker) only trims the outer margins.
    void Arrange() {
        bool keys = Kind == KindKeyboard || Kind == KindWasd || Kind == KindCustom;
        float unit = Kind == KindKeyboard ? 30f : 40f;
        float maxGap = (keys && !Keep && !showHidden && !FreeMode) ? unit * 0.25f : float.MaxValue;   // a free layout keeps every gap the player made
        var xs = new List<float[]>(); var ys = new List<float[]>();
        foreach (OvElem e in Elems) if (Shown(e)) { xs.Add(new float[] { e.Cell.Left, e.Cell.Right }); ys.Add(new float[] { e.Cell.Top, e.Cell.Bottom }); }
        if (xs.Count == 0) { BaseW = 1; BaseH = 1; foreach (OvElem e in Elems) e.R = RectangleF.Empty; return; }
        var ax = new List<float[]>(); var ay = new List<float[]>();
        foreach (OvElem e in Elems) { ax.Add(new float[] { e.Cell.Left, e.Cell.Right }); ay.Add(new float[] { e.Cell.Top, e.Cell.Bottom }); }
        List<float[]> mx = Merge(xs), my = Merge(ys);
        float[] ox = Offsets(mx, Merge(ax), maxGap), oy = Offsets(my, Merge(ay), maxGap);
        // spacing: each key keeps its cell start and loses 'Spacing' px on the right / bottom, which leaves exactly
        // 'Spacing' px to the next key; the whole box loses it once too (no outer margin)
        float sp = keys ? Spacing : 0f;
        foreach (OvElem e in Elems) {
            float dx = Off(mx, ox, e.Cell.X), dy = Off(my, oy, e.Cell.Y);
            var c = new RectangleF(e.Cell.X + dx, e.Cell.Y + dy, e.Cell.Width, e.Cell.Height);
            if (e.Key) c = new RectangleF(c.X, c.Y, Math.Max(4f, c.Width - sp), Math.Max(4f, c.Height - sp));
            e.R = c;
        }
        BaseW = Math.Max(1f, mx[mx.Count - 1][1] + ox[ox.Length - 1] - sp);
        BaseH = Math.Max(1f, my[my.Count - 1][1] + oy[oy.Length - 1] - sp);
    }
    static List<float[]> Merge(List<float[]> iv) {
        iv.Sort(delegate(float[] a, float[] b) { return a[0].CompareTo(b[0]); });
        var m = new List<float[]>();
        foreach (float[] v in iv) {
            if (m.Count > 0 && v[0] <= m[m.Count - 1][1] + 0.5f) { if (v[1] > m[m.Count - 1][1]) m[m.Count - 1][1] = v[1]; }
            else m.Add(new float[] { v[0], v[1] });
        }
        return m;
    }
    // Shift of each visible strip. A gap left by hidden keys shrinks to the layout's own empty space inside it (none between
    // rows / within a block, a quarter key between blocks), capped at maxGap; with maxGap = infinity nothing moves.
    static float[] Offsets(List<float[]> m, List<float[]> full, float maxGap) {
        var o = new float[m.Count];
        o[0] = -m[0][0];
        for (int k = 1; k < m.Count; k++) {
            float a = m[k - 1][1], b = m[k][0], gap = b - a, keep = gap;
            if (maxGap < float.MaxValue) {
                keep = 0f;
                for (int i = 1; i < full.Count; i++) {   // original empty space between blocks of the full layout, inside this gap
                    float fa = Math.Max(a, full[i - 1][1]), fb = Math.Min(b, full[i][0]);
                    if (fb > fa) keep += fb - fa;
                }
                keep = Math.Min(keep, maxGap);
            }
            o[k] = o[k - 1] - (gap - keep);
        }
        return o;
    }
    static float Off(List<float[]> m, float[] o, float x) {
        int k = 0;
        for (int i = 0; i < m.Count; i++) if (m[i][0] <= x + 0.5f) k = i;
        return o[k];
    }

    void BuildKeyboard() {
        float u = 30;
        P(0, 0, 1, "Esc", u); /*i18n-ok*/
        for (int i = 0; i < 12; i++) P(2 + i + (i / 4) * 0.5f, 0, 1, "F" + (i + 1), u);
        string[] r1 = { "Grave", "D1", "D2", "D3", "D4", "D5", "D6", "D7", "D8", "D9", "D0", "Minus", "Equal" }; /*i18n-ok*/
        for (int i = 0; i < r1.Length; i++) P(i, 1.25f, 1, r1[i], u);
        P(13, 1.25f, 2, "Back", u); /*i18n-ok*/
        P(0, 2.25f, 1.5f, "Tab", u); /*i18n-ok*/
        string r2 = "QWERTYUIOP";
        for (int i = 0; i < r2.Length; i++) P(1.5f + i, 2.25f, 1, r2[i].ToString(), u);
        P(11.5f, 2.25f, 1, "LBr", u); P(12.5f, 2.25f, 1, "RBr", u); P(13.5f, 2.25f, 1.5f, "BSlash", u);
        P(0, 3.25f, 1.75f, "Caps", u); /*i18n-ok*/
        string r3 = "ASDFGHJKL";
        for (int i = 0; i < r3.Length; i++) P(1.75f + i, 3.25f, 1, r3[i].ToString(), u);
        P(10.75f, 3.25f, 1, "Semi", u); P(11.75f, 3.25f, 1, "Quote", u); P(12.75f, 3.25f, 2.25f, "Enter", u); /*i18n-ok*/
        P(0, 4.25f, 2.25f, "LShift", u);
        string r4 = "ZXCVBNM";
        for (int i = 0; i < r4.Length; i++) P(2.25f + i, 4.25f, 1, r4[i].ToString(), u);
        P(9.25f, 4.25f, 1, "Comma", u); P(10.25f, 4.25f, 1, "Period", u); P(11.25f, 4.25f, 1, "Slash", u); P(12.25f, 4.25f, 2.75f, "RShift", u); /*i18n-ok*/
        string[] bl = { "LCtrl", "LWin", "LAlt" };
        for (int i = 0; i < 3; i++) P(i * 1.25f, 5.25f, 1.25f, bl[i], u);
        P(3.75f, 5.25f, 6.25f, "Space", u); /*i18n-ok*/
        string[] br = { "RAlt", "RWin", "Menu", "RCtrl" }; /*i18n-ok*/
        for (int i = 0; i < 4; i++) P(10 + i * 1.25f, 5.25f, 1.25f, br[i], u);
        string[] nav = { "Ins", "Home", "PgUp", "Del", "End", "PgDn" }; /*i18n-ok*/
        for (int i = 0; i < 6; i++) P(15.25f + (i % 3), 1.25f + (i / 3), 1, nav[i], u);
        P(16.25f, 4.25f, 1, "Up", u); /*i18n-ok*/
        P(15.25f, 5.25f, 1, "Left", u); P(16.25f, 5.25f, 1, "Down", u); P(17.25f, 5.25f, 1, "Right", u); /*i18n-ok*/
    }

    // Compact gaming block on a grid: 1-4 / QWER / ASDF / ZXCV / Shift Ctrl / Space (letters follow the layout: AZER / QSDF / WXCV on AZERTY).
    void BuildWasd() {
        float u = 40;
        string[][] rows = { new string[] { "D1", "D2", "D3", "D4" }, new string[] { "Q", "W", "E", "R" }, new string[] { "A", "S", "D", "F" }, new string[] { "Z", "X", "C", "V" } };
        for (int y = 0; y < rows.Length; y++) for (int x = 0; x < 4; x++) P(x, y, 1, rows[y][x], u);
        K(0, 4, 2, "Shift", 0x10, u, "LShift"); K(2, 4, 2, "Ctrl", 0x11, u, "LCtrl"); /*i18n-ok*/
        K(0, 5, 4, "Space", 0x20, u, "Space"); /*i18n-ok*/
    }

    // ----- custom overlay -----
    // Key cap label of a code: the layout's own character for letter / symbol keys, short words for the rest.
    public static bool ValidPadCode(int code) { return code >= 400 && code <= 415 && code != 410 && code != 411; }
    // Controller button on a free-layout cell (code = 400 + XInput bit).
    public static string PadCellLabel(int code) {
        switch (code - 400) {
            case 0: return "#up"; case 1: return "#dn"; case 2: return "#lt"; case 3: return "#rt";
            case 4: return "Menu"; case 5: return "View"; case 6: return "L3"; case 7: return "R3"; /*i18n-ok*/
            case 8: return "LB"; case 9: return "RB"; case 12: return "A"; case 13: return "B"; case 14: return "X"; case 15: return "Y";
        }
        return "?";
    }
    public static string CustomLabel(int code, int layout) {
        if (ValidPadCode(code)) return PadCellLabel(code);
        switch (code) {
            case 0x01: return "LMB"; case 0x02: return "RMB"; case 0x04: return "MMB"; case 0x05: return "M4"; case 0x06: return "M5";
            case 300: return "#up"; case 301: return "#dn";
            case 0x20: return "Space"; case 0x10: case 0xA0: case 0xA1: return "Shift"; case 0x11: case 0xA2: case 0xA3: return "Ctrl"; /*i18n-ok*/
            case 0x12: case 0xA4: return "Alt"; case 0xA5: return C(layout, 0, 2) == 0 ? "Alt" : "AltGr"; /*i18n-ok*/
            case 0x0D: return "Enter"; case 0x09: return "Tab"; case 0x14: return "Caps"; case 0x08: return "Back"; case 0x1B: return "Esc"; /*i18n-ok*/
            case 0x26: return "#up"; case 0x28: return "#dn"; case 0x25: return "#lt"; case 0x27: return "#rt";
            case 0x2D: return "Ins"; case 0x2E: return "Del"; case 0x24: return "Home"; case 0x23: return "End"; case 0x21: return "PgUp"; case 0x22: return "PgDn"; /*i18n-ok*/
            case 0x5B: case 0x5C: return "Win"; case 0x5D: return "Menu"; /*i18n-ok*/
        }
        if (code >= 0x70 && code <= 0x87) return "F" + (code - 0x6F);
        if (code >= 0x60 && code <= 0x69) return "Num" + (code - 0x60); /*i18n-ok*/
        string id = PhysIdOf(code, layout);
        if (id != null) { string l; int v; KeyOf(id, layout, out l, out v); if (l.Length > 0) return l; }
        if ((code >= 0x30 && code <= 0x39) || (code >= 0x41 && code <= 0x5A)) return ((char)code).ToString();
        return code >= 1 && code <= 254 ? ((Keys)code).ToString() : "?";
    }
    public static bool ValidCustom(int code) { return (code >= 1 && code <= 254 && code != 3) || code == 300 || code == 301; }
    // Physical key id (keyboard overlay) whose virtual key in this layout is 'code', or null.
    static string PhysIdOf(int code, int layout) {
        if (code == 0x10) code = 0xA0; else if (code == 0x11) code = 0xA2; else if (code == 0x12) code = 0xA4;
        foreach (OvElem e in KbCells(layout)) if (e.Src == code) return e.Id;
        return null;
    }
    static List<OvElem>[] kbCells = new List<OvElem>[3];
    // The full keyboard layout (cells in 30 px units), built once per layout.
    static List<OvElem> KbCells(int layout) {
        int l = C(layout, 0, 2);
        if (kbCells[l] == null) { var r = new OverlayRenderer(); r.Kind = KindKeyboard; r.Layout = l; r.Hide = ""; r.Build(); kbCells[l] = new List<OvElem>(r.Elems); }
        return kbCells[l];
    }
    static float CapUnits(int code) {
        if (code == 0x20) return 3f;
        if (code == 0x10 || code == 0xA0 || code == 0xA1 || code == 0x0D || code == 0x14) return 1.75f;
        if (code == 0x11 || code == 0xA2 || code == 0xA3 || code == 0x09 || code == 0x08 || code == 0x12 || code == 0xA4 || code == 0xA5) return 1.5f;
        return 1f;
    }
    void CustomCap(float x, float y, float w, int code, float u) {
        string lab = CustomLabel(code, Layout);
        bool wheel = code == 300 || code == 301;
        var e = Add(x * u, y * u, w * u, u, lab, code, 0, "K" + code); e.Key = true;
        if (wheel) e.Fs = 0.46f;
    }
    // Free layout: each cell where it was put (units of 40 px), own shape / label / colour.
    void BuildFree(float u) {
        int n = 0;
        foreach (CustomCell src in CustomFree) {
            if (src == null) continue;
            if (n >= FreeMax) break;
            CustomCell c = src.Copy(); c.Clamp();
            string lab = c.Label.Length > 0 ? c.Label : (c.Code == 0 ? "" : CustomLabel(c.Code, Layout));
            int shape = c.Shape == 1 ? 1 : (c.Shape == 7 ? 7 : 0);
            var e = Add(c.X * u, c.Y * u, c.W * u, c.H * u, lab, c.Code, shape, "F" + n);
            e.Key = true;
            if (c.Code == 300 || c.Code == 301) e.Fs = 0.46f;
            if (c.Color.Length > 0) { e.Tint = ColorSlot.Parse(c.Color, Color.White, Speed); e.HasTint = true; }
            n++;
        }
        if (n == 0) { var hint = Add(0, 0, 3 * u, u, "+", 0, 8, ""); hint.V = Radius; }
    }
    void BuildCustom() {
        float u = 40;
        if (FreeMode) { BuildFree(u); return; }
        var codes = new List<int>();
        foreach (int c in CustomKeys ?? new int[0]) if (ValidCustom(c) && !codes.Contains(c) && codes.Count < CustomMax) codes.Add(c);
        if (codes.Count == 0) { var hint = Add(0, 0, 3 * u, u, "+", 0, 8, ""); hint.V = Radius; return; }
        if (CustomArr == 1) {   // one row, in the order the keys were added
            float x = 0; foreach (int c in codes) { float w = CapUnits(c); CustomCap(x, 0, w, c, u); x += w; }
            return;
        }
        if (CustomArr == 2) {   // grid: rows of up to 4 units, wrapped
            float x = 0, y = 0, rowW = Math.Max(4f, (float)Math.Ceiling(Math.Sqrt(codes.Count)));
            foreach (int c in codes) {
                float w = Math.Min(rowW, c == 0x20 ? 2f : 1f);
                if (x > 0 && x + w > rowW + 0.01f) { x = 0; y += 1; }
                CustomCap(x, y, w, c, u); x += w;
            }
            return;
        }
        // like on the keyboard: physical positions (Space at most 3 keys wide), mouse buttons to the right, the rest below
        var kb = KbCells(Layout); var rest = new List<int>(); var mouse = new List<int>();
        float k = u / 30f, maxX = 0, minY = float.MaxValue, maxY = 0; bool anyKb = false;
        var placed = new List<KeyValuePair<int, RectangleF>>();
        foreach (int c in codes) {
            if (c <= 6 || c == 300 || c == 301) { mouse.Add(c); continue; }
            string id = PhysIdOf(c, Layout); OvElem cell = null;
            if (id != null) foreach (OvElem e in kb) if (e.Id == id) { cell = e; break; }
            if (cell == null) { rest.Add(c); continue; }
            var r = new RectangleF(cell.Cell.X * k, cell.Cell.Y * k, Math.Min(cell.Cell.Width * k, 3 * u), u);
            placed.Add(new KeyValuePair<int, RectangleF>(c, r));
            maxX = Math.Max(maxX, r.Right); minY = Math.Min(minY, r.Y); maxY = Math.Max(maxY, r.Bottom); anyKb = true;
        }
        if (!anyKb) { minY = 0; maxY = 0; }
        foreach (var kv in placed) { var e = Add(kv.Value.X, kv.Value.Y - minY, kv.Value.Width, u, CustomLabel(kv.Key, Layout), kv.Key, 0, "K" + kv.Key); e.Key = true; }
        float mx = anyKb ? maxX + u * 0.5f : 0, my = 0;
        // mouse: LMB RMB side by side, MMB / wheel between them on a second row, M4 / M5 under
        int col = 0;
        foreach (int c in mouse) { CustomCap(mx / u + (col % 2), my / u + (col / 2), 1f, c, u); col++; }
        float ry = (anyKb ? maxY - minY : 0) + (mouse.Count > 0 && !anyKb ? ((mouse.Count + 1) / 2) * u : 0);
        if (anyKb && mouse.Count > 0) ry = Math.Max(ry, ((mouse.Count + 1) / 2) * u);
        float rx = 0;
        foreach (int c in rest) { float w = CapUnits(c); CustomCap(rx / u, ry / u, w, c, u); rx += w * u; }
    }

    void BuildMouse() {
        var body = Add(14, 0, 104, 156, "", 0, 5, ""); body.V = 48;
        Add(14, 0, 52, 76, "", 0x01, 6, "L"); Add(66, 0, 52, 76, "", 0x02, 6, "R");
        Add(57, 14, 18, 50, "", 0x04, 7, "M");
        Add(57, 17, 18, 14, "#up", 300, 9, "WHEEL"); Add(57, 47, 18, 14, "#dn", 301, 9, "WHEEL");
        // thumb buttons grow out of the body's left edge (shared edge, no gap)
        SideBump(14, 55, 80, 7.5f, 0x06, "S2"); SideBump(14, 83, 108, 7.5f, 0x05, "S1");
        Add(46, 96, 40, 40, "", 520, 4, "MOVE");
    }

    // Gamepad: real silhouette (shape 10) with grips. Xbox: offset sticks (left stick high, d-pad low), Xbox button,
    // View / Menu. PlayStation: symmetric sticks low, d-pad high, touchpad, Create / Options, PS button.
    void BuildPad(bool ps) {
        if (ps) { BuildPs(); return; }
        Add(0, 40, 300, 190, "", 0, 10, "BODY");
        var logo = ps ? Add(143, 172, 14, 14, "", 0, 8, "BODY") : Add(140, 52, 20, 20, "", 0, 8, "BODY");
        logo.V = 10;
        // shoulders: bumpers grow out of the body's top edge, triggers sit on the bumpers (shared edges, no gap)
        float[] sh = ps ? PsShoulder : XboxShoulder;
        List<PointF> half = ShoulderContour(ps);
        Shoulder(half, false, sh, true, ps ? "L2" : "LT", 500, 2, "LT");
        Shoulder(half, true, sh, true, ps ? "R2" : "RT", 501, 2, "RT");
        Shoulder(half, false, sh, false, ps ? "L1" : "LB", 408, 11, "LB");
        Shoulder(half, true, sh, false, ps ? "R1" : "RB", 409, 11, "RB");
        float lx = ps ? 112 : 76, ly = ps ? 150 : 102, dx = ps ? 74 : 114, dy = ps ? 104 : 152;
        float rx = ps ? 188 : 186, ry = ps ? 150 : 152, fx = 226, fy = ps ? 104 : 102;
        float st = ps ? 44 : 46;
        Add(lx - st / 2, ly - st / 2, st, st, "", 510, 3, "LS");
        // d-pad: a cross of four arms around an empty centre
        // (Xbox: one plus-shaped pad, the arms meet a centre hub; PlayStation: four separate buttons)
        if (!ps) { var hub = Add(dx - 8, dy - 8, 16, 16, "", 0, 8, "BODY"); hub.V = 2; }
        float ag = ps ? 7 : 8, al = ps ? 19 : 18;
        Add(dx - 8, dy - ag - al, 16, al, "#up", 400, 0, "DU"); Add(dx - 8, dy + ag, 16, al, "#dn", 401, 0, "DD");
        Add(dx - ag - al, dy - 8, al, 16, "#lt", 402, 0, "DL"); Add(dx + ag, dy - 8, al, 16, "#rt", 403, 0, "DR");
        Add(rx - st / 2, ry - st / 2, st, st, "", 511, 3, "RS");
        Add(fx - 11, fy - 31, 22, 22, ps ? "#t" : "Y", 415, 1, "Y").Fs = 0.5f;
        Add(fx - 11, fy + 9, 22, 22, ps ? "#x" : "A", 412, 1, "A").Fs = 0.5f;
        Add(fx - 31, fy - 11, 22, 22, ps ? "#s" : "X", 414, 1, "X").Fs = 0.5f;
        Add(fx + 9, fy - 11, 22, 22, ps ? "#o" : "B", 413, 1, "B").Fs = 0.5f;
        if (ps) { Add(92, 56, 8, 18, "", 405, 7, "VIEW"); Add(200, 56, 8, 18, "", 404, 7, "MENU"); }
        else { Add(116, 86, 22, 13, "#view", 405, 7, "VIEW"); Add(162, 86, 22, 13, "#menu", 404, 7, "MENU"); }
        // back paddles, shown on the grips (Elite layout: P1 / P2 right, P3 / P4 left, upper first)
        float gx = ps ? 30 : 34, gy = ps ? 188 : 184;
        Paddle(300 - gx - 26, gy, "P1"); Paddle(300 - gx - 26 + 3, gy + 17, "P2");
        Paddle(gx, gy, "P3"); Paddle(gx - 3, gy + 17, "P4");
        if (ps) { var tp = Add(106, 46, 88, 50, "", 0, 8, "TOUCH"); tp.V = 9; }
    }
    void Paddle(float x, float y, string id) { Add(x, y, 26, 12, id, BindOf(id), 7, id).Fs = 0.62f; }

    // PlayStation (DualSense-like, no logo): long rounded handles that flare out, a wide flat top with the touchpad in
    // the middle (shape 12: a soft trapezoid drawn as firmly as the body), Create / Options as small slanted pills at its
    // top corners, four separate d-pad buttons that point to the centre (shape 11 outlines), the face buttons in a
    // diamond with their glyphs (triangle top, circle right, cross bottom, square left), symmetric sticks low in the
    // middle, L1 / R1 attached to the shoulders with L2 / R2 sitting on them. Same strokes and press drawing as the Xbox pad.
    void BuildPs() {
        Add(0, 40, 300, 190, "", 0, 10, "BODY");
        List<PointF> half = ShoulderContour(true);
        Shoulder(half, false, PsShoulder, true, "L2", 500, 2, "LT");
        Shoulder(half, true, PsShoulder, true, "R2", 501, 2, "RT");
        Shoulder(half, false, PsShoulder, false, "L1", 408, 11, "LB");
        Shoulder(half, true, PsShoulder, false, "R1", 409, 11, "RB");
        var tp = Add(101, 48, 98, 50, "", 0, 12, "TOUCH"); tp.V = 9;
        // Create (left) / Options (right): small pills leaning in, just outside the touchpad's top corners
        PillShell(90, 62, -1, 405, "VIEW"); PillShell(210, 62, 1, 404, "MENU");
        // d-pad: centre (74, 106), four arrow buttons with their tips 6 px from the centre
        float dx = 74, dy = 106;
        DpadArrow(dx, dy, 0, "#up", 400, "DU"); DpadArrow(dx, dy, 2, "#dn", 401, "DD");
        DpadArrow(dx, dy, 3, "#lt", 402, "DL"); DpadArrow(dx, dy, 1, "#rt", 403, "DR");
        // face buttons: diamond around (226, 106)
        float fx = 226, fy = 106, fb = 24, fd = 22;
        Add(fx - fb / 2, fy - fd - fb / 2, fb, fb, "#t", 415, 1, "Y").Fs = 0.5f;
        Add(fx - fb / 2, fy + fd - fb / 2, fb, fb, "#x", 412, 1, "A").Fs = 0.5f;
        Add(fx - fd - fb / 2, fy - fb / 2, fb, fb, "#s", 414, 1, "X").Fs = 0.5f;
        Add(fx + fd - fb / 2, fy - fb / 2, fb, fb, "#o", 413, 1, "B").Fs = 0.5f;
        float st = 46, sy = 154;
        Add(112 - st / 2, sy - st / 2, st, st, "", 510, 3, "LS");
        Add(188 - st / 2, sy - st / 2, st, st, "", 511, 3, "RS");
        float gx = 26, gy = 190;
        Paddle(300 - gx - 26, gy, "P1"); Paddle(300 - gx - 26 + 3, gy + 17, "P2");
        Paddle(gx, gy, "P3"); Paddle(gx - 3, gy + 17, "P4");
    }
    // One d-pad button of a PlayStation pad: a rounded box with its inner end cut to a point (dir 0 up, 1 right, 2 down,
    // 3 left), as a Shell outline so it fills, lights and hits like the bumpers.
    void DpadArrow(float cx, float cy, int dir, string glyph, int src, string id) {
        const float W = 17f, L = 21f, Tip = 6f, Bevel = 6.5f, Rr = 3.2f;
        // built pointing up (outer end at the top), then turned
        var pts = new List<PointF>();
        float top = -(Tip + L), x0 = -W / 2f, x1 = W / 2f, yb = -(Tip + Bevel);
        for (int i = 0; i <= 6; i++) { double a = Math.PI + i * Math.PI / 12; pts.Add(new PointF(x0 + Rr + (float)Math.Cos(a) * Rr, top + Rr + (float)Math.Sin(a) * Rr)); }
        for (int i = 0; i <= 6; i++) { double a = 1.5 * Math.PI + i * Math.PI / 12; pts.Add(new PointF(x1 - Rr + (float)Math.Cos(a) * Rr, top + Rr + (float)Math.Sin(a) * Rr)); }
        pts.Add(new PointF(x1, yb)); pts.Add(new PointF(0, -Tip)); pts.Add(new PointF(x0, yb));
        for (int i = 0; i < pts.Count; i++) {
            PointF p = pts[i]; float x = p.X, y = p.Y;
            if (dir == 1) { x = -p.Y; y = p.X; } else if (dir == 2) { x = -p.X; y = -p.Y; } else if (dir == 3) { x = p.Y; y = -p.X; }
            pts[i] = new PointF(cx + x, cy + y);
        }
        ShellElem(pts, glyph, src, 11, id, dir == 0 || dir == 2 ? new RectangleF(cx - 7, cy + (dir == 0 ? -(Tip + L) + 2 : Tip + Bevel - 1), 14, L - Bevel - 1)
                                                               : new RectangleF(cx + (dir == 3 ? -(Tip + L) + 2 : Tip + Bevel - 1), cy - 7, L - Bevel - 1, 14));
    }
    // Create / Options: a small capsule leaning towards the touchpad (side -1 left, 1 right).
    void PillShell(float cx, float cy, int side, int src, string id) {
        const float H = 15f, Wd = 6.5f; double tilt = side * 0.30;
        var pts = new List<PointF>();
        float r = Wd / 2f, h = H / 2f - r;
        for (int i = 0; i <= 12; i++) { double a = Math.PI + i * Math.PI / 12; pts.Add(new PointF((float)Math.Cos(a) * r, -h + (float)Math.Sin(a) * r)); }
        for (int i = 0; i <= 12; i++) { double a = i * Math.PI / 12; pts.Add(new PointF((float)Math.Cos(a) * r, h + (float)Math.Sin(a) * r)); }
        float c = (float)Math.Cos(tilt), sn = (float)Math.Sin(tilt);
        for (int i = 0; i < pts.Count; i++) { PointF p = pts[i]; pts[i] = new PointF(cx + p.X * c - p.Y * sn, cy + p.X * sn + p.Y * c); }
        ShellElem(pts, "", src, 11, id, RectangleF.Empty);
    }
    // A free-form element from absolute frame points (label box in frame px, Empty = no label).
    OvElem ShellElem(List<PointF> pts, string label, int src, int shape, string id, RectangleF labelBox) {
        float minX = float.MaxValue, minY = float.MaxValue, maxX = float.MinValue, maxY = float.MinValue;
        foreach (PointF q in pts) { minX = Math.Min(minX, q.X); minY = Math.Min(minY, q.Y); maxX = Math.Max(maxX, q.X); maxY = Math.Max(maxY, q.Y); }
        var e = Add(minX, minY, maxX - minX, maxY - minY, label, src, shape, id);
        var loc = new PointF[pts.Count];
        for (int i = 0; i < loc.Length; i++) loc[i] = new PointF(pts[i].X - minX, pts[i].Y - minY);
        e.Shell = loc;
        e.LabelBox = labelBox.IsEmpty ? RectangleF.Empty : new RectangleF(labelBox.X - minX, labelBox.Y - minY, labelBox.Width, labelBox.Height);
        return e;
    }
    // Touchpad outline: wider at the top than at the bottom, soft corners (bigger at the bottom).
    static GraphicsPath TouchPath(RectangleF r, float rad) {
        float inset = r.Width * 0.045f, rt = Math.Min(rad * 0.7f, r.Height / 3f), rb = Math.Min(rad * 1.25f, r.Height / 2.2f);
        var p = new GraphicsPath();
        p.AddArc(r.X, r.Y, rt * 2, rt * 2, 180, 90);
        p.AddArc(r.Right - rt * 2, r.Y, rt * 2, rt * 2, 270, 90);
        p.AddArc(r.Right - inset - rb * 2, r.Bottom - rb * 2, rb * 2, rb * 2, 0, 90);
        p.AddArc(r.X + inset, r.Bottom - rb * 2, rb * 2, rb * 2, 90, 90);
        p.CloseFigure();
        return p;
    }

    // Shoulder bands, measured along the body's top-left edge from the top centre (px of arc length at 100 %):
    // bumper start, end, thickness, end rounding, then trigger start, end, thickness, end rounding, label positions (0..1).
    static readonly float[] XboxShoulder = { 46f, 148f, 10f, 14f,   68f, 142f, 16f, 30f,   0.45f, 0.45f };
    static readonly float[] PsShoulder = { 50f, 132f, 9f, 10f,   58f, 126f, 17f, 28f,   0.45f, 0.45f };

    // The body's top-left edge (frame px at 100 %), resampled every px, from the top centre down to the grip.
    static List<PointF> ShoulderContour(bool ps) {
        var raw = new List<PointF>();
        using (GraphicsPath p = PadBodyPath(new RectangleF(0, 40, 300, 190), ps)) {
            p.Flatten(new Matrix(), 0.05f);
            foreach (PointF q in p.PathPoints) { raw.Add(q); if (q.Y > 40 + 190 * 0.6f) break; }
        }
        var o = new List<PointF>(); o.Add(raw[0]);
        float carry = 0f;
        for (int i = 1; i < raw.Count; i++) {
            PointF a = raw[i - 1], b = raw[i];
            float dx = b.X - a.X, dy = b.Y - a.Y, L = (float)Math.Sqrt(dx * dx + dy * dy);
            if (L < 1e-4f) continue;
            float t = 1f - carry;
            while (t <= L) { o.Add(new PointF(a.X + dx * t / L, a.Y + dy * t / L)); t += 1f; }
            carry = L - (t - 1f);
        }
        return o;
    }
    // Outward normal at sample i (averaged tangent; the contour runs from the top centre to the left, body on the right-hand side).
    static PointF Normal(List<PointF> c, int i) {
        int a = Math.Max(0, i - 4), b = Math.Min(c.Count - 1, i + 4);
        float tx = c[b].X - c[a].X, ty = c[b].Y - c[a].Y, L = (float)Math.Sqrt(tx * tx + ty * ty);
        if (L < 1e-4f) return new PointF(0, -1);
        return new PointF(-ty / L, tx / L);
    }
    // Thickness profile: full in the middle, rounded (quarter circle) to zero at both ends.
    static float Swell(float u, float a0, float a1, float t, float k) {
        if (u <= a0 || u >= a1) return 0f;
        float x = Math.Min(1f, Math.Min(u - a0, a1 - u) / k);
        return t * (float)Math.Sqrt(1.0 - (1.0 - x) * (1.0 - x));
    }
    // One bumper (trigger = false) or trigger as a Shell element. Bumper: from the body edge outwards.
    // Trigger: from the bumper's outer edge outwards, so the two touch along one line.
    void Shoulder(List<PointF> c, bool right, float[] k, bool trigger, string label, int src, int shape, string id) {
        float a0 = trigger ? k[4] : k[0], a1 = trigger ? k[5] : k[1];
        int i0 = Math.Max(0, (int)Math.Floor(a0)), i1 = Math.Min(c.Count - 1, (int)Math.Ceiling(a1));
        var inner = new List<PointF>(); var outer = new List<PointF>();
        for (int i = i0; i <= i1; i++) {
            PointF n = Normal(c, i);
            float tb = Swell(i, k[0], k[1], k[2], k[3]);
            float d0 = trigger ? tb : 0f, d1 = trigger ? tb + Swell(i, k[4], k[5], k[6], k[7]) : tb;
            inner.Add(new PointF(c[i].X + n.X * d0, c[i].Y + n.Y * d0));
            outer.Add(new PointF(c[i].X + n.X * d1, c[i].Y + n.Y * d1));
        }
        var pts = new List<PointF>(inner); outer.Reverse(); pts.AddRange(outer);
        if (right) for (int i = 0; i < pts.Count; i++) pts[i] = new PointF(300f - pts[i].X, pts[i].Y);
        float minX = float.MaxValue, minY = float.MaxValue, maxX = float.MinValue, maxY = float.MinValue;
        foreach (PointF q in pts) { minX = Math.Min(minX, q.X); minY = Math.Min(minY, q.Y); maxX = Math.Max(maxX, q.X); maxY = Math.Max(maxY, q.Y); }
        var e = Add(minX, minY, maxX - minX, maxY - minY, label, src, shape, id);
        for (int i = 0; i < pts.Count; i++) pts[i] = new PointF(pts[i].X - minX, pts[i].Y - minY);
        e.Shell = pts.ToArray();
        // label: centred in the band at the chosen position along it
        int li = Math.Min(c.Count - 1, (int)(a0 + (a1 - a0) * (trigger ? k[9] : k[8])));
        PointF ln = Normal(c, li);
        float lb = Swell(li, k[0], k[1], k[2], k[3]), lt = trigger ? Swell(li, k[4], k[5], k[6], k[7]) : lb;
        float mid = trigger ? lb + lt / 2f : lb / 2f;
        float lx = c[li].X + ln.X * mid, ly = c[li].Y + ln.Y * mid;
        if (right) lx = 300f - lx;
        float bh = trigger ? lt * 0.8f : lb * 0.95f, bw = bh * 2.4f;
        e.LabelBox = new RectangleF(lx - bw / 2f - minX, ly - bh / 2f - minY, bw, bh);
        e.Fs = trigger ? 0.62f : 0.78f;
    }
    // A button bulging out of a straight vertical body edge at x (to the left), from y0 to y1.
    void SideBump(float x, float y0, float y1, float t, int src, string id) {
        var pts = new List<PointF>();
        for (float y = y0; y <= y1 + 0.01f; y += 0.5f) pts.Add(new PointF(x - Swell(y, y0 - 0.01f, y1 + 0.01f, t, t * 1.1f), y));
        var e = Add(x - t, y0, t, y1 - y0, "", src, 11, id);
        for (int i = 0; i < pts.Count; i++) pts[i] = new PointF(pts[i].X - (x - t), pts[i].Y - y0);
        e.Shell = pts.ToArray();
        e.LabelBox = RectangleF.Empty;
    }
    // A Shell element's outline / label box mapped into the drawn rectangle r.
    // (bodyR -> bodyRR: the body is drawn inset by half its line, so the shells follow the same mapping and share its edge exactly)
    RectangleF bodyR, bodyRR;
    GraphicsPath ShellPath(OvElem e, RectangleF r, bool body = true) {
        float kx = e.Cell.Width > 0 ? r.Width / e.Cell.Width : 1f, ky = e.Cell.Height > 0 ? r.Height / e.Cell.Height : 1f;
        bool fit = body && bodyR.Width > 0 && bodyR.Height > 0;
        var q = new PointF[e.Shell.Length];
        for (int i = 0; i < q.Length; i++) {
            float x = r.X + e.Shell[i].X * kx, y = r.Y + e.Shell[i].Y * ky;
            if (fit) { x = bodyRR.X + (x - bodyR.X) * bodyRR.Width / bodyR.Width; y = bodyRR.Y + (y - bodyR.Y) * bodyRR.Height / bodyR.Height; }
            q[i] = new PointF(x, y);
        }
        var p = new GraphicsPath(); p.AddPolygon(q); return p;
    }
    static RectangleF ShellLabel(OvElem e, RectangleF r) {
        float kx = e.Cell.Width > 0 ? r.Width / e.Cell.Width : 1f, ky = e.Cell.Height > 0 ? r.Height / e.Cell.Height : 1f;
        return new RectangleF(r.X + e.LabelBox.X * kx, r.Y + e.LabelBox.Y * ky, e.LabelBox.Width * kx, e.LabelBox.Height * ky);
    }

    // Gamepad outline in r: top edge with rounded shoulders, two grips, inner curve between the grips.
    static readonly float[] XboxHalf = { 0.50f, 0.035f,  0.40f, 0.035f, 0.33f, 0.005f, 0.24f, 0.012f,  0.12f, 0.02f, 0.05f, 0.10f, 0.028f, 0.30f,
        0.005f, 0.50f, 0.012f, 0.78f, 0.07f, 0.94f,  0.105f, 1.025f, 0.21f, 1.035f, 0.272f, 0.955f,  0.318f, 0.885f, 0.352f, 0.795f, 0.42f, 0.772f,  0.46f, 0.76f, 0.48f, 0.76f, 0.50f, 0.76f };
    // PlayStation: flat wide top (touchpad), round shoulders, long handles flaring out and down, high arch between them.
    static readonly float[] PsHalf = { 0.50f, 0.04f,  0.40f, 0.04f, 0.31f, 0.035f, 0.23f, 0.03f,  0.12f, 0.02f, 0.055f, 0.075f, 0.038f, 0.23f,
        0.022f, 0.40f, 0.0f, 0.68f, 0.025f, 0.89f,  0.05f, 1.035f, 0.205f, 1.05f, 0.25f, 0.95f,  0.278f, 0.87f, 0.30f, 0.785f, 0.36f, 0.735f,  0.42f, 0.695f, 0.465f, 0.71f, 0.50f, 0.71f };
    public static GraphicsPath PadBodyPath(RectangleF r, bool ps) {
        float[] h = ps ? PsHalf : XboxHalf;
        int n = (h.Length - 2) / 6;
        var pts = new List<PointF>();
        Func<float, float, PointF> P = (x, y) => new PointF(r.X + x * r.Width, r.Y + y * r.Height);
        pts.Add(P(h[0], h[1]));
        for (int i = 0; i < n; i++) for (int j = 0; j < 3; j++) pts.Add(P(h[2 + i * 6 + j * 2], h[3 + i * 6 + j * 2]));
        // right half: the same curves mirrored, walked back from the bottom centre to the top
        for (int i = n - 1; i >= 0; i--) {
            for (int j = 1; j >= 0; j--) pts.Add(P(1f - h[2 + i * 6 + j * 2], h[3 + i * 6 + j * 2]));
            int e = i * 6;   // end point of the previous segment (start of this one)
            pts.Add(i == 0 ? P(1f - h[0], h[1]) : P(1f - h[e - 2 + 2], h[e - 1 + 2]));
        }
        var p = new GraphicsPath();
        p.AddBeziers(pts.ToArray());
        p.CloseFigure();
        return p;
    }
    // Trigger: rounded on top like a real trigger, nearly square at the bottom.
    static GraphicsPath TriggerPath(RectangleF r, float s) {
        float t = Math.Min(r.Height * 0.62f, r.Width / 2f), b = Math.Min(3f * s, r.Height / 3f);
        var p = new GraphicsPath();
        p.AddArc(r.X, r.Y, t * 2, t * 2, 180, 90);
        p.AddArc(r.Right - t * 2, r.Y, t * 2, t * 2, 270, 90);
        p.AddArc(r.Right - b * 2, r.Bottom - b * 2, b * 2, b * 2, 0, 90);
        p.AddArc(r.X, r.Bottom - b * 2, b * 2, b * 2, 90, 90);
        p.CloseFigure();
        return p;
    }

    // Key picker: id of the element at (x, y), measured from the drawing origin in drawn pixels (scale applied).
    public string HitId(float x, float y) {
        float s = Scale / 100f;
        string body = null, near = null; float best = float.MaxValue;
        for (int i = Elems.Count - 1; i >= 0; i--) {
            OvElem e = Elems[i];
            if (e.Id.Length == 0 || !Shown(e)) continue;
            var r = new RectangleF(e.R.X * s - 1, e.R.Y * s - 1, e.R.Width * s + 2, e.R.Height * s + 2);
            if (!r.Contains(x, y)) continue;
            if (e.Shape == 8 || e.Shape == 10 || e.Shape == 12) { if (body == null) body = e.Id; continue; }   // big decor: only when nothing else is under the mouse
            if (e.Shell != null) {
                // curved shoulder parts: exact outline first, else the closest one whose box is under the mouse
                var dr = new RectangleF(e.R.X * s, e.R.Y * s, e.R.Width * s, e.R.Height * s);
                bool inside;
                using (GraphicsPath p = ShellPath(e, dr, false)) using (var pen = new Pen(Color.Black, 3f)) inside = p.IsVisible(x, y) || p.IsOutlineVisible(x, y, pen);
                if (inside) return e.Id;
                float cx = dr.X + dr.Width / 2f - x, cy = dr.Y + dr.Height / 2f - y, d = cx * cx + cy * cy;
                if (d < best) { best = d; near = e.Id; }
                continue;
            }
            return e.Id;
        }
        if (near != null) return near;
        return body;
    }

    // ----- animation -----
    // Fade when idle (on-screen windows only, set by SetFade): after FadeDelay s with no input on this overlay it eases
    // down to FadeTo opacity; any of its inputs wakes it at once. Driven by Step: no redraw while it rests.
    float fadeDelay, fadeTo, idle, fade = 1f;
    public float FadeDelay { get { return fadeDelay; } }
    public float FadeAmount { get { return fade; } }
    public void SetFade(float delaySec, int toPct) {
        float d = Math.Max(0f, Math.Min(600f, delaySec)), t = C(toPct, 0, 100) / 100f;
        if (d != fadeDelay || t != fadeTo) { fadeDelay = d; fadeTo = t; idle = 0f; fade = 1f; }
    }
    float FadeOpacity { get { if (fadeDelay <= 0f || fade >= 1f) return 1f; float x = fade; return x * x * (3f - 2f * x); } }

    public bool Step(InputSnapshot s, double dt) { lock (Gate) { return StepCore(s, dt); } }
    bool StepCore(InputSnapshot s, double dt) {
        bool ch = false, act = false;
        double rdt = dt;
        // (the press effect is the player's own choice for the overlay: it runs in efficiency mode too, only while keys move)
        float up = (float)(dt / AnimUp[anim]), dn = (float)(dt / AnimDn[anim]), k = (float)Math.Min(1.0, dt * 30);
        float pu = AnimPulse[anim] > 0 ? (float)(dt / AnimPulse[anim]) : 1f;
        foreach (OvElem e in Elems) {
            int src = e.Src; float t = 0;
            if (src <= 0) continue;
            if (src < 256) t = s.Key[src] ? 1 : 0;
            else if (src == 300) t = s.WheelUp > 0 ? 1 : 0;
            else if (src == 301) t = s.WheelDown > 0 ? 1 : 0;
            else if (src >= 400 && src < 416) t = ((s.Buttons >> (src - 400)) & 1) != 0 ? 1 : 0;
            else if (src == 500 || src == 501) {
                float v = src == 500 ? s.LT : s.RT;
                float nv = e.V + (v - e.V) * k; if (Math.Abs(nv - v) < 0.003f) nv = v;
                if (nv != e.V) { e.V = nv; ch = true; }
                if (v > 0.05f && !e.Hidden) act = true;
                continue;
            } else if (src == 510 || src == 511 || src == 520) {
                float tx, ty;
                if (src == 510) { tx = s.LX; ty = s.LY; t = (s.Buttons & 0x40) != 0 ? 1 : 0; }
                else if (src == 511) { tx = s.RX; ty = s.RY; t = (s.Buttons & 0x80) != 0 ? 1 : 0; }
                else { tx = s.MoveX; ty = s.MoveY; }
                if (!e.Hidden && Math.Abs(tx) + Math.Abs(ty) > (src == 520 ? 0.08f : 0.2f)) act = true;
                float nx = e.X + (tx - e.X) * k, ny = e.Y + (ty - e.Y) * k;
                if (Math.Abs(nx - tx) < 0.004f) nx = tx; if (Math.Abs(ny - ty) < 0.004f) ny = ty;
                if (nx != e.X || ny != e.Y) { e.X = nx; e.Y = ny; ch = true; }
            }
            if (t > 0 && !e.Hidden) act = true;
            float a = e.A;
            if (a < t) {
                if (!e.Rising) { e.Rising = true; if (AnimPulse[anim] > 0) e.P = 0f; }   // press starts
                a = Math.Min(t, a + up);
            } else if (a > t) { e.Rising = false; a = Math.Max(t, a - dn); }
            if (a != e.A) { e.A = a; ch = true; }
            if (e.P < 1f) { e.P = Math.Min(1f, e.P + pu); ch = true; }
        }
        if (fadeDelay > 0f) {
            if (act) idle = 0f; else idle = Math.Min(idle + (float)rdt, 1e6f);
            float want = (act || idle < fadeDelay) ? 1f : fadeTo;
            if (fade != want) {
                if (want > fade) fade = Th.LowFx ? want : Math.Min(want, fade + (float)(rdt / 0.09));   // wakes at once
                else fade = Th.LowFx ? want : Math.Max(want, fade - (float)(rdt / 0.7));               // fades softly
                ch = true;
            }
        } else if (fade != 1f) { fade = 1f; ch = true; }
        return ch;
    }

    // Demonstration (apercu dans la page quand rien n'est appuye).
    public void FillDemo(InputSnapshot s, double t) {
        s.Clear(); s.PadOn = true;
        var list = new List<OvElem>();
        foreach (OvElem e in Elems) if (!e.Hidden && ((e.Src > 0 && e.Src < 256) || (e.Src >= 400 && e.Src < 416))) list.Add(e);
        if (list.Count > 0) {
            double p = t / 0.36; int n = list.Count;
            int i = (int)(((long)Math.Floor(p) * 7) % n);
            if (p - Math.Floor(p) < 0.62) { OvElem e = list[i]; if (e.Src < 256) s.Key[e.Src] = true; else s.Buttons |= 1 << (e.Src - 400); }
        }
        double w = t % 3.0;
        s.WheelUp = w < 0.22 ? 1f : 0f; s.WheelDown = (w > 1.5 && w < 1.72) ? 1f : 0f;
        s.MoveX = (float)(Math.Cos(t * 1.6) * 0.75); s.MoveY = (float)(Math.Sin(t * 1.6) * 0.75);
        s.LX = (float)(Math.Cos(t * 1.4) * 0.85); s.LY = (float)(Math.Sin(t * 1.4) * 0.85);
        s.RX = (float)(Math.Sin(t * 0.9) * 0.7); s.RY = (float)(Math.Cos(t * 1.1) * 0.5);
        s.LT = (float)Math.Max(0, Math.Sin(t * 1.2)); s.RT = (float)Math.Max(0, Math.Sin(t * 1.2 + Math.PI));
    }

    // Pose l'etat d'un coup (sans animation) : utile pour les captures.
    public void Snap(InputSnapshot s) { for (int i = 0; i < 20; i++) Step(s, 0.1); }

    public Bitmap RenderBitmap(InputSnapshot s, Color background) { return RenderBitmap(s, background, 0); }
    public Bitmap RenderBitmap(InputSnapshot s, Color background, double clock) {
        Snap(s);
        Size ps = PixelSize;
        var bmp = new Bitmap(ps.Width + 24, ps.Height + 24, PixelFormat.Format32bppArgb);
        using (var g = Graphics.FromImage(bmp)) { g.Clear(background); Draw(g, 12, 12, clock); }
        return bmp;
    }

    // ----- label glyphs: real font outlines, centred on their ink (optical centre), cached -----
    static FontFamily[] fams = new FontFamily[3]; static FontStyle[] famSt = new FontStyle[3]; static Font[] famKeep = new Font[3];
    // Inter Medium / Inter SemiBold / Inter Bold (bundled), else Segoe UI equivalents.
    public static FontFamily LabelFamily(int weight, out FontStyle style) {
        int w = C(weight, 0, 2);
        if (fams[w] == null) {
            string[] names = { "Inter Medium", "Inter SemiBold", "Inter" };
            FontStyle[] sts = { FontStyle.Regular, FontStyle.Regular, FontStyle.Bold };
            FontFamily ff = null; FontStyle st = sts[w];
            try { Font f = Th.Mk(names[w], 10f, sts[w]); if (f.Name == Th.Bundled(names[w])) { famKeep[w] = f; ff = f.FontFamily; } else f.Dispose(); } catch (Exception) { }
            if (ff == null) {
                string[] fb = { "Segoe UI", "Segoe UI Semibold", "Segoe UI" };
                st = w == 2 ? FontStyle.Bold : FontStyle.Regular;
                try { ff = new FontFamily(fb[w]); } catch (Exception) { ff = FontFamily.GenericSansSerif; }
                if (!ff.IsStyleAvailable(st)) st = FontStyle.Regular;
            }
            fams[w] = ff; famSt[w] = st;
        }
        style = famSt[w]; return fams[w];
    }
    public static void ResetFonts() { lock (Gate) ResetFontsCore(); }
    static void ResetFontsCore() { for (int i = 0; i < 3; i++) { fams[i] = null; if (famKeep[i] != null) { famKeep[i].Dispose(); famKeep[i] = null; } } ClearInk(); }
    class LabelInk { public GraphicsPath Path; public float Cx, Cy, W, H; }
    static Dictionary<string, LabelInk> inks = new Dictionary<string, LabelInk>();
    static void ClearInk() { foreach (LabelInk i in inks.Values) i.Path.Dispose(); inks.Clear(); }
    // Outline of 'text' at 'px' with its optical centre: ink box centre; words ignore descenders (cap height to baseline).
    static LabelInk GetInk(string text, float px, int weight) {
        string key = text + "\u0001" + weight + "\u0001" + (int)Math.Round(px * 8);
        LabelInk ink;
        if (inks.TryGetValue(key, out ink)) return ink;
        if (inks.Count > 800) ClearInk();
        FontStyle st; FontFamily ff = LabelFamily(weight, out st);
        var p = new GraphicsPath();
        float em = Math.Max(1f, (float)Math.Round(px * 8) / 8f);
        try { p.AddString(text, ff, (int)st, em, new PointF(0, 0), StringFormat.GenericTypographic); } catch (Exception) { }
        ink = new LabelInk(); ink.Path = p;
        RectangleF b = p.PointCount > 0 ? p.GetBounds() : RectangleF.Empty;
        float baseLine = em * ff.GetCellAscent(st) / (float)Math.Max(1, ff.GetEmHeight(st));
        float top = b.Top, bot = b.Bottom;
        if (text.Length > 1 && top < baseLine - em * 0.3f && bot > baseLine) bot = baseLine;
        ink.Cx = b.X + b.Width / 2f; ink.Cy = (top + bot) / 2f; ink.W = b.Width; ink.H = bot - top;
        inks[key] = ink;
        return ink;
    }
    // Label px for an element of drawn height h / width w (before the fit-to-width step).
    float LabelPx(OvElem e, float w, float h) {
        float px = e.Fs > 0 ? h * e.Fs : (e.Small ? h * 0.30f : h * 0.46f);
        return px * FontPct / 100f;
    }
    GraphicsPath PlacedInk(OvElem e, RectangleF r) {
        float px = LabelPx(e, r.Width, r.Height);
        LabelInk ink = GetInk(e.Label, px, Weight);
        float maxW = r.Width * 0.80f, maxH = r.Height * 0.72f;
        float k = 1f;
        if (ink.W > maxW && ink.W > 0) k = maxW / ink.W;
        if (ink.H * k > maxH && ink.H > 0) k = Math.Min(k, maxH / ink.H);
        if (k < 0.999f) ink = GetInk(e.Label, Math.Max(3f, px * k), Weight);
        string key = e.Label + "|" + Weight + "|" + ink.GetHashCode() + "|" + r.X.ToString("0.00", CultureInfo.InvariantCulture) + "," + r.Y.ToString("0.00", CultureInfo.InvariantCulture)
                   + "," + r.Width.ToString("0.00", CultureInfo.InvariantCulture) + "," + r.Height.ToString("0.00", CultureInfo.InvariantCulture);
        if (e.Ink != null && e.InkKey == key) return e.Ink;
        if (e.Ink != null) e.Ink.Dispose();
        var p = (GraphicsPath)ink.Path.Clone();
        using (var m = new Matrix()) { m.Translate(r.X + r.Width / 2f - ink.Cx, r.Y + r.Height / 2f - ink.Cy); p.Transform(m); }
        e.Ink = p; e.InkKey = key;
        return p;
    }

    // ----- dessin -----
    // '#up', '#x'... are drawn symbols; a lone '#' is the QWERTZ key label.
    static bool IsGlyph(string l) { return l.Length > 1 && l[0] == '#'; }
    static RectangleF Inset(RectangleF r, float d) { return new RectangleF(r.X + d, r.Y + d, Math.Max(0.5f, r.Width - 2 * d), Math.Max(0.5f, r.Height - 2 * d)); }
    // Mix of two colours with alpha (premultiplied): transparent -> white goes through translucent white, never grey.
    public static Color PMix(Color a, Color b, double t) {
        if (t <= 0) return a; if (t >= 1) return b;
        double aa = a.A / 255.0, ba = b.A / 255.0, A = aa + (ba - aa) * t;
        if (A <= 1e-4) return Color.FromArgb(0, b.R, b.G, b.B);
        double wa = aa * (1 - t) / A, wb = ba * t / A;
        return Color.FromArgb((int)Math.Round(A * 255), (int)Math.Round(a.R * wa + b.R * wb), (int)Math.Round(a.G * wa + b.G * wb), (int)Math.Round(a.B * wa + b.B * wb));
    }
    // ----- inks: colours of a slot (plain, gradient across the whole overlay, cycle) for one element, with the slot opacity -----
    RectangleF fr; double clk; float opa;
    static float Lerp(float a, float b, float t) { return a + (b - a) * t; }
    bool Faint(float alpha) { return opa * alpha < 0.004f; }
    Brush One(RectangleF span, ColorSlot a, float alpha) { return FxPaint.SlotBrush(a, fr, span, clk, opa * alpha); }
    // Slot a (opacity aa) fading to slot b (opacity ba) as t goes 0 -> 1.
    Brush Ink(RectangleF span, ColorSlot a, float aa, ColorSlot b, float ba, float t, float fade) {
        if (t <= 0.001f) return One(span, a, aa * fade);
        if (t >= 0.999f) return One(span, b, ba * fade);
        ColorSlot sa = a, sb = b, dom = t < 0.5f ? a : b, oth = t < 0.5f ? b : a; double tt = t, c0 = clk; float fa = aa, fb = ba;
        int dir = dom.Spatial ? dom.Dir : oth.Dir;
        return FxPaint.Make(fr, span, dir, a.Spatial || b.Spatial,
            delegate(double p) { return PMix(ColorFx.Fade(sa.Sample(p, c0), fa), ColorFx.Fade(sb.Sample(p, c0), fb), tt); }, opa * fade);
    }
    bool ghost;
    Pen PenOf(Brush b, float w) {
        var p = new Pen(b, w); b.Dispose();
        if (ghost) p.DashPattern = new float[] { 2.2f, 1.8f };
        return p;
    }
    GraphicsPath ShapePath(int shape, RectangleF r, float s) {
        float m = Math.Min(r.Width, r.Height) / 2f;
        if (shape == 1) { var p = new GraphicsPath(); p.AddEllipse(r); return p; }
        return Th.Round(r, shape == 7 ? m : Math.Min(Radius * s, m));
    }

    // Pop: quick bump that settles (0 at the start and the end of the pulse).
    static float Bump(float p) { if (p >= 1f || p <= 0f) return 0f; return (float)(Math.Sin(p * Math.PI) * (1.0 - 0.35 * p)); }
    // How far a key swells at the top of the bounce: 13 % of its smaller side on each edge (at least 2 px).
    static float BumpPx(RectangleF r) { return Math.Max(2f, Math.Min(r.Width, r.Height) * 0.13f); }
    // Glow: halo rings (width, strength) and Ripple: how far the ring travels, in px at 100 %.
    const float GlowA = 0.42f, GlowStep = 3.2f, RippleD = 17f;
    // The "pressed" colour used by the effects (the outline colour when the pressed fill is see-through).
    ColorSlot FxSlot(out float alpha) {
        float fo = FillOnA / 100f, bo = BorderA / 100f;
        if (fo >= 0.2f) { alpha = fo; return FillOn; }
        alpha = Math.Max(bo, 0.6f); return Border;
    }
    // Glow: soft halo behind a pressed element (only drawn while it is lit).
    void Halo(Graphics g, int shape, RectangleF rr, float a, float s) {
        if (anim != AnimGlow || a < 0.01f) return;
        float fa; ColorSlot c = FxSlot(out fa);
        for (int i = 4; i >= 1; i--) {
            float w = (1.5f + i * GlowStep) * s, k = (1f - (i - 1) / 4f);
            float al = a * fa * GlowA * k * k;
            if (Faint(al)) continue;
            using (GraphicsPath p = ShapePath(shape, rr, s)) using (Pen pen = new Pen(One(Inset(rr, -w), c, al), w * 2f)) { pen.LineJoin = LineJoin.Round; g.DrawPath(pen, p); }
        }
    }
    // Ripple: a ring leaves the element's outline and fades as it spreads.
    void Ring(Graphics g, OvElem e, int shape, RectangleF rr, float s, float lw) {
        if (anim != AnimRipple || e.P >= 1f) return;
        float p = e.P, d = (1f - (1f - p) * (1f - p)) * RippleD * s;   // ease-out spread
        float fa; ColorSlot c = FxSlot(out fa);
        float al = fa * (float)Math.Pow(1f - p, 1.3);
        if (Faint(al)) return;
        RectangleF q = Inset(rr, -d);
        using (GraphicsPath path = shape == 1 || shape == 3 ? Ellipse(q) : Th.Round(q, shape == 7 ? Math.Min(q.Width, q.Height) / 2f : Math.Min(Radius * s + d, Math.Min(q.Width, q.Height) / 2f)))
        using (Pen pen = new Pen(One(q, c, al), Math.Max(1.2f, Math.Max(lw * 1.4f, 2.2f * s) * (1f - 0.55f * p)))) g.DrawPath(pen, path);
    }
    static GraphicsPath Ellipse(RectangleF r) { var p = new GraphicsPath(); p.AddEllipse(r); return p; }
    // Glow / Ripple for free-form outlines (bumpers, triggers).
    void HaloPath(Graphics g, GraphicsPath p, RectangleF rr, float a, float s) {
        if (anim != AnimGlow || a < 0.01f) return;
        float fa; ColorSlot c = FxSlot(out fa);
        for (int i = 4; i >= 1; i--) {
            float w = (1.5f + i * GlowStep) * s, k = (1f - (i - 1) / 4f);
            float al = a * fa * GlowA * k * k;
            if (Faint(al)) continue;
            using (Pen pen = new Pen(One(Inset(rr, -w), c, al), w * 2f)) { pen.LineJoin = LineJoin.Round; g.DrawPath(pen, p); }
        }
    }
    void RingPath(Graphics g, OvElem e, GraphicsPath p, RectangleF rr, float s, float lw) {
        if (anim != AnimRipple || e.P >= 1f) return;
        float pr = e.P, d = (1f - (1f - pr) * (1f - pr)) * RippleD * s;
        float fa; ColorSlot c = FxSlot(out fa);
        float al = fa * (float)Math.Pow(1f - pr, 1.3);
        if (Faint(al)) return;
        using (GraphicsPath q = (GraphicsPath)p.Clone()) using (var m = new Matrix()) {
            float cx = rr.X + rr.Width / 2f, cy = rr.Y + rr.Height / 2f;
            m.Translate(cx, cy); m.Scale((rr.Width + 2 * d) / Math.Max(1f, rr.Width), (rr.Height + 2 * d) / Math.Max(1f, rr.Height)); m.Translate(-cx, -cy);
            q.Transform(m);
            using (Pen pen = new Pen(One(Inset(rr, -d), c, al), Math.Max(1.2f, Math.Max(lw * 1.4f, 2.2f * s) * (1f - 0.55f * pr)))) { pen.LineJoin = LineJoin.Round; g.DrawPath(pen, q); }
        }
    }

    public void Draw(Graphics g, float ox, float oy, double clock) { lock (Gate) { DrawCore(g, ox, oy, clock); } }
    void DrawCore(Graphics g, float ox, float oy, double clock) {
        float s = Scale / 100f, op = Alpha / 100f * FadeOpacity;
        fr = new RectangleF(ox, oy, Math.Max(1f, BaseW * s), Math.Max(1f, BaseH * s)); clk = clock;   // one continuous gradient across the overlay
        g.SmoothingMode = SmoothingMode.AntiAlias; g.TextRenderingHint = TextRenderingHint.AntiAlias; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
        if (art && Kind == KindPad) { PadArt.Draw(this, g, ox, oy, s, clock, op); return; }
        bool bord = BorderW > 0;
        float lw = bord ? Math.Max(0.5f, BorderW * 0.1f * s) : 0f;
        float aF = FillA / 100f, aB = BorderA / 100f, aL = LabelA / 100f, aFo = FillOnA / 100f, aLo = LabelOnA / 100f;
        GraphicsPath body = null, bodyIn = null;
        bodyR = RectangleF.Empty; bodyRR = RectangleF.Empty;
        double c0 = clock;
        try {
            foreach (OvElem e in Elems) {
                if (!Shown(e)) continue;
                ghost = showHidden && e.Hidden;
                opa = op * (ghost ? 0.32f : 1f);
                RectangleF r = new RectangleF(ox + e.R.X * s, oy + e.R.Y * s, e.R.Width * s, e.R.Height * s);
                float a = ghost ? 0f : PressAmt(e);
                switch (e.Shape) {
                    case 0: case 1: case 7: {
                        float pop = (anim == AnimPop && !ghost) ? Bump(e.P) : 0f;
                        RectangleF rr = Inset(r, lw / 2f + a * (anim == AnimPop ? 0f : 1.0f) * s - pop * BumpPx(r));
                        if (!ghost) Halo(g, e.Shape, rr, a, s);
                        if (!ghost) Ring(g, e, e.Shape, rr, s, lw);
                        using (GraphicsPath p = ShapePath(e.Shape, rr, s)) {
                            float fa = ghost ? Math.Max(aF, 0.0f) : Lerp(aF, aFo, a);
                            ColorSlot fOn = e.HasTint ? e.Tint : FillOn, bdr = e.HasTint ? e.Tint : Border;   // free layout: a key can carry its own colour
                            if (!Faint(fa)) using (Brush fb = Ink(rr, Fill, aF, fOn, aFo, a, 1f)) g.FillPath(fb, p);
                            if (bord || ghost) {
                                float ba = ghost ? Math.Max(aB, 0.8f) : Lerp(aB, aFo, a);
                                if (!Faint(ba)) using (Pen pen = PenOf(ghost ? One(rr, Label, ba) : Ink(rr, bdr, aB, fOn, aFo, a, 1f), Math.Max(lw, ghost ? 1f : 0f))) g.DrawPath(pen, p);
                            }
                        }
                        float la = ghost ? Math.Max(aL, 0.8f) : Lerp(aL, aLo, a);
                        if (!Faint(la)) using (Brush lb = ghost ? One(rr, Label, la) : Ink(rr, Label, aL, LabelOn, aLo, a, 1f)) DrawLabel(g, e, rr, lb, s);
                        break;
                    }
                    case 2: {
                        RectangleF rr = e.Shell != null ? r : Inset(r, lw / 2f);
                        RectangleF lr = e.Shell != null ? ShellLabel(e, rr) : rr;
                        if (e.Shell != null && !ghost && e.V > 0.01f) using (GraphicsPath hp = ShellPath(e, rr)) HaloPath(g, hp, rr, e.V, s);
                        using (GraphicsPath p = e.Shell != null ? ShellPath(e, rr) : TriggerPath(rr, s)) {
                            if (!Faint(aF)) using (Brush b = One(rr, Fill, aF)) g.FillPath(b, p);
                            if (e.V > 0.005f && !ghost) {
                                Region old = g.Clip; g.SetClip(p, CombineMode.Intersect);
                                float h = rr.Height * e.V;
                                using (Brush b = One(rr, FillOn, aFo)) g.FillRectangle(b, rr.X - 1, rr.Bottom - h, rr.Width + 2, h + 1);
                                g.Clip = old; old.Dispose();
                            }
                            if (bord || ghost) using (Pen pen = PenOf(Ink(rr, Border, Math.Max(aB, ghost ? 0.8f : 0f), FillOn, aFo, ghost ? 0f : e.V, 1f), Math.Max(lw, ghost ? 1f : 0f))) g.DrawPath(pen, p);
                        }
                        // libelle en deux couleurs : partie remplie / partie vide
                        float fh = ghost ? 0f : rr.Height * e.V;
                        Region keep = g.Clip;
                        g.SetClip(new RectangleF(rr.X - 2, rr.Y - 2, rr.Width + 4, rr.Height - fh + 2), CombineMode.Intersect);
                        using (Brush lb = One(rr, Label, ghost ? Math.Max(aL, 0.8f) : aL)) DrawLabel(g, e, lr, lb, s);
                        g.Clip = keep.Clone();
                        if (fh > 0.5f) {
                            g.SetClip(new RectangleF(rr.X - 2, rr.Bottom - fh, rr.Width + 4, fh + 2), CombineMode.Intersect);
                            using (Brush lb = One(rr, LabelOn, aLo)) DrawLabel(g, e, lr, lb, s);
                        }
                        g.Clip = keep; keep.Dispose();
                        break;
                    }
                    case 3: {
                        RectangleF rr = Inset(r, lw / 2f);
                        using (var p = new GraphicsPath()) {
                            p.AddEllipse(rr);
                            if (!Faint(aF)) using (Brush b = One(rr, Fill, aF)) g.FillPath(b, p);
                            if (bord || ghost) using (Pen pen = PenOf(One(rr, Border, Math.Max(aB, ghost ? 0.8f : 0f)), Math.Max(lw, ghost ? 1f : 0f))) g.DrawPath(pen, p);
                        }
                        float R = rr.Width / 2f, kr = R * 0.56f, reach = R - kr - 1.5f * s;
                        float mx = ghost ? 0 : e.X, my = ghost ? 0 : e.Y, mm = (float)Math.Sqrt(mx * mx + my * my); if (mm > 1) { mx /= mm; my /= mm; }
                        float cx = rr.X + R + mx * reach, cy = rr.Y + R - my * reach;
                        if (anim == AnimPop && !ghost) kr *= 1f + 0.22f * Bump(e.P);
                        var kb = new RectangleF(cx - kr, cy - kr, kr * 2, kr * 2);
                        if (!ghost) { Halo(g, 1, kb, a, s); Ring(g, e, 1, kb, s, lw); }
                        ColorSlot sF = Fill, sL = Label, sO = FillOn; float ta = a, qF = aF, qL = Math.Max(aL, 0.01f), qO = aFo;
                        bool sp = sF.Spatial || sL.Spatial || sO.Spatial; int dir = sF.Spatial ? sF.Dir : (sL.Spatial ? sL.Dir : sO.Dir);
                        using (var p = new GraphicsPath()) {
                            p.AddEllipse(kb);
                            using (Brush b = FxPaint.Make(fr, kb, dir, sp, delegate(double q) {
                                return PMix(PMix(ColorFx.Fade(sF.Sample(q, c0), qF), ColorFx.Fade(sL.Sample(q, c0), qL), 0.3), ColorFx.Fade(sO.Sample(q, c0), qO), ta); }, opa))
                                g.FillPath(b, p);
                            if (bord || ghost) using (Pen pen = PenOf(Ink(kb, Border, Math.Max(aB, ghost ? 0.8f : 0f), FillOn, aFo, a, 1f), Math.Max(lw, ghost ? 1f : 0f))) g.DrawPath(pen, p);
                        }
                        // stick cap: a concave ring on the knob
                        var cap = Inset(kb, kr * 0.36f);
                        float ca = Math.Max(aB, ghost ? 0.8f : 0f) * 0.55f;
                        if (!Faint(ca)) using (Pen pen = PenOf(Ink(cap, Border, ca, LabelOn, aLo * 0.8f, a, 1f), Math.Max(0.8f, lw * 0.75f))) g.DrawEllipse(pen, cap);
                        break;
                    }
                    case 11: {   // bumper grown out of the body's shoulder
                        RectangleF rr = r, lr = ShellLabel(e, rr);
                        using (GraphicsPath p = ShellPath(e, rr)) {
                            // Bounce on free-standing buttons (PlayStation d-pad, Create / Options); bumpers stay attached
                            float pop = (anim == AnimPop && !ghost && e.Id != "LB" && e.Id != "RB") ? Bump(e.P) : 0f;
                            if (pop > 0.001f) using (var m = new Matrix()) {
                                float k2 = 1f + 0.14f * pop, cx = rr.X + rr.Width / 2f, cy = rr.Y + rr.Height / 2f;
                                m.Translate(cx, cy); m.Scale(k2, k2); m.Translate(-cx, -cy); p.Transform(m);
                            }
                            if (!ghost) { HaloPath(g, p, rr, a, s); RingPath(g, e, p, rr, s, lw); }
                            float fa = ghost ? aF : Lerp(aF, aFo, a);
                            if (!Faint(fa)) using (Brush fb = Ink(rr, Fill, aF, FillOn, aFo, a, 1f)) g.FillPath(fb, p);
                            if (bord || ghost) {
                                float ba = ghost ? Math.Max(aB, 0.8f) : Lerp(aB, aFo, a);
                                if (!Faint(ba)) using (Pen pen = PenOf(ghost ? One(rr, Label, ba) : Ink(rr, Border, aB, FillOn, aFo, a, 1f), Math.Max(lw, ghost ? 1f : 0f))) { pen.LineJoin = LineJoin.Round; g.DrawPath(pen, p); }
                            }
                        }
                        float la = ghost ? Math.Max(aL, 0.8f) : Lerp(aL, aLo, a);
                        if (!Faint(la)) using (Brush lb = ghost ? One(rr, Label, la) : Ink(rr, Label, aL, LabelOn, aLo, a, 1f)) DrawLabel(g, e, lr, lb, s);
                        break;
                    }
                    case 10: {   // gamepad body
                        RectangleF rr = Inset(r, lw / 2f);
                        bodyR = r; bodyRR = rr;
                        using (GraphicsPath p = PadBodyPath(rr, Opt == 1)) {
                            if (!Faint(aF * 0.6f)) using (Brush b = One(rr, Fill, aF * 0.6f)) g.FillPath(b, p);
                            if (bord || ghost) using (Pen pen = PenOf(One(rr, Border, Math.Max(aB, ghost ? 0.8f : 0f) * 0.7f), Math.Max(lw, ghost ? 1f : 0f))) { pen.LineJoin = LineJoin.Round; g.DrawPath(pen, p); }
                        }
                        break;
                    }
                    case 4: {
                        RectangleF rr = Inset(r, lw / 2f);
                        if (!Faint(aF * 0.6f)) using (Brush b = One(rr, Fill, aF * 0.6f)) g.FillEllipse(b, rr);
                        using (Pen pen = PenOf(One(rr, Border, Math.Max(aB, ghost ? 0.8f : 0f) * 0.55f), Math.Max(1f, lw))) g.DrawEllipse(pen, rr);
                        float R = rr.Width / 2f, dr = 4.5f * s, reach = R - dr - 2f * s;
                        float mx = ghost ? 0 : e.X, my = ghost ? 0 : e.Y, m = (float)Math.Sqrt(mx * mx + my * my); if (m > 1) { mx /= m; my /= m; m = 1; }
                        float ccx = rr.X + R, ccy = rr.Y + R, cx = ccx + mx * reach, cy = ccy + my * reach;
                        if (m > 0.05f) using (Pen pen = PenOf(Ink(rr, Label, aL, FillOn, aFo, m, 0.5f * m), Math.Max(1f, 1.6f * s))) { pen.StartCap = pen.EndCap = LineCap.Round; g.DrawLine(pen, ccx, ccy, cx, cy); }
                        var dot = new RectangleF(cx - dr, cy - dr, dr * 2, dr * 2);
                        using (Brush b = Ink(dot, Label, Math.Max(aL, ghost ? 0.8f : 0f), FillOn, aFo, m, 1f)) g.FillEllipse(b, dot);
                        break;
                    }
                    case 5: {
                        RectangleF rr = Inset(r, lw / 2f);
                        bodyR = r; bodyRR = rr;
                        if (body != null) body.Dispose(); if (bodyIn != null) bodyIn.Dispose();
                        body = Th.Round(rr, e.V * s);
                        float gap = lw + 1.5f * s;
                        bodyIn = Th.Round(Inset(rr, gap), Math.Max(1f, e.V * s - gap));
                        if (!Faint(aF)) using (Brush b = One(rr, Fill, aF)) g.FillPath(b, body);
                        if (bord) using (Pen pen = PenOf(One(rr, Border, aB), lw)) g.DrawPath(pen, body);
                        break;
                    }
                    case 6: {
                        if (body == null) break;
                        Region old = g.Clip;
                        // keep a ring around the wheel: with a see-through wheel the pressed button / split line would show through it
                        GraphicsPath wheel = null;
                        foreach (OvElem m in Elems) if (m.Id == "M" && !m.Hidden) {
                            var mr = new RectangleF(ox + m.R.X * s, oy + m.R.Y * s, m.R.Width * s, m.R.Height * s);
                            wheel = ShapePath(7, Inset(mr, -(lw + 1.5f * s)), s);
                        }
                        if (anim == AnimGlow && a > 0.01f && !ghost) {   // glow: halo outside the body, along the pressed button
                            float m0 = 24f * s; bool leftBtn = e.Id == "L";
                            g.SetClip(new RectangleF(leftBtn ? r.X - m0 : r.X, r.Y - m0, r.Width + m0, r.Height + m0), CombineMode.Intersect);
                            g.SetClip(body, CombineMode.Exclude);
                            float fg; ColorSlot cg = FxSlot(out fg);
                            for (int i = 4; i >= 1; i--) {
                                float w = (1.5f + i * GlowStep) * s, k = (1f - (i - 1) / 4f), al = a * fg * GlowA * k * k;
                                if (!Faint(al)) using (Pen pen = new Pen(One(Inset(r, -w), cg, al), w * 2f)) { pen.LineJoin = LineJoin.Round; g.DrawPath(pen, body); }
                            }
                            g.Clip = old.Clone();
                        }
                        if (a > 0.005f) {
                            g.SetClip(bodyIn, CombineMode.Intersect);
                            if (wheel != null) g.SetClip(wheel, CombineMode.Exclude);
                            RectangleF fill = Inset(r, 1.5f * s + lw / 2f);
                            using (Brush b = Ink(fill, Fill, aF, FillOn, aFo, a, 1f)) g.FillRectangle(b, fill);
                            g.Clip = old.Clone();
                        }
                        if (anim == AnimRipple && e.P < 1f && !ghost) {   // ripple: a wave crosses the button
                            g.Clip = old.Clone();
                            g.SetClip(bodyIn, CombineMode.Intersect); g.SetClip(r, CombineMode.Intersect);
                            if (wheel != null) g.SetClip(wheel, CombineMode.Exclude);
                            float fa2 = aLo; ColorSlot c2 = LabelOn;   // seen on top of the pressed fill
                            if (a < 0.3f) c2 = FxSlot(out fa2);
                            float rad =(0.25f + 0.9f * (1f - (1f - e.P) * (1f - e.P))) * Math.Max(r.Width, r.Height);
                            float cxm = r.X + r.Width / 2f, cym = r.Y + r.Height * 0.55f;
                            var rc = new RectangleF(cxm - rad, cym - rad, rad * 2, rad * 2);
                            float al2 = fa2 * (float)Math.Pow(1f - e.P, 1.6) * 0.9f;
                            if (!Faint(al2)) using (Pen pen = new Pen(One(rc, c2, al2), Math.Max(1.2f, 1.6f * s))) g.DrawEllipse(pen, rc);
                            g.Clip = old.Clone();
                        }
                        if (bord || ghost) {
                            g.SetClip(body, CombineMode.Intersect);
                            if (wheel != null) g.SetClip(wheel, CombineMode.Exclude);
                            using (Pen pen = PenOf(One(r, Border, Math.Max(aB, ghost ? 0.8f : 0f)), Math.Max(lw, ghost ? 1f : 0f))) g.DrawRectangle(pen, r.X, r.Y, r.Width, r.Height);
                        }
                        g.Clip = old; old.Dispose();
                        if (wheel != null) wheel.Dispose();
                        break;
                    }
                    case 8: {
                        RectangleF rr = Inset(r, lw / 2f);
                        using (GraphicsPath p = Th.Round(rr, Math.Min(e.V * s, Math.Min(rr.Width, rr.Height) / 2f))) {
                            if (!Faint(aF * 0.6f)) using (Brush b = One(rr, Fill, aF * 0.6f)) g.FillPath(b, p);
                            if (bord || ghost) using (Pen pen = PenOf(One(rr, Border, Math.Max(aB, ghost ? 0.8f : 0f) * 0.45f), Math.Max(lw, ghost ? 1f : 0f))) g.DrawPath(pen, p);
                        }
                        break;
                    }
                    case 12: {   // PlayStation touchpad: drawn as firmly as the body (it is part of the pad's shape)
                        RectangleF rr = Inset(r, lw / 2f);
                        using (GraphicsPath p = TouchPath(rr, e.V * s)) {
                            if (!Faint(aF * 0.6f)) using (Brush b = One(rr, Fill, aF * 0.6f)) g.FillPath(b, p);
                            if (bord || ghost) using (Pen pen = PenOf(One(rr, Border, Math.Max(aB, ghost ? 0.8f : 0f) * 0.7f), Math.Max(lw, ghost ? 1f : 0f))) { pen.LineJoin = LineJoin.Round; g.DrawPath(pen, p); }
                        }
                        break;
                    }
                    case 9: {
                        RectangleF gr = Inset(r, -r.Height * 0.25f);
                        ColorSlot sL = Label, sO = FillOn; float ta = a, qL = Math.Max(aL, ghost ? 0.8f : 0f) * 0.45f, qO = aFo;
                        bool sp = sL.Spatial || sO.Spatial; int dir = sL.Spatial ? sL.Dir : sO.Dir;
                        using (Brush b = FxPaint.Make(fr, gr, dir, sp, delegate(double q) { return PMix(ColorFx.Fade(sL.Sample(q, c0), qL), ColorFx.Fade(sO.Sample(q, c0), qO), ta); }, opa))
                            Glyph(g, e.Label, gr, b, s);
                        break;
                    }
                }
                if (showHidden && HoverId != null && e.Id == HoverId && e.Shape != 8 && e.Shape != 12)
                    using (var pen = new Pen(Color.FromArgb(235, Th.Ok), Math.Max(1.5f, 1.5f * s))) using (var hp = Th.Round(Inset(r, -1.5f * s), Math.Min(Radius * s + 1.5f * s, Math.Min(r.Width, r.Height) / 2f))) g.DrawPath(pen, hp);
            }
        } finally { ghost = false; if (body != null) body.Dispose(); if (bodyIn != null) bodyIn.Dispose(); }
    }

    void DrawLabel(Graphics g, OvElem e, RectangleF r, Brush b, float s) {
        if (e.Label.Length == 0) return;
        if (IsGlyph(e.Label)) { Glyph(g, e.Label, r, b, s); return; }
        GraphicsPath p = PlacedInk(e, r);
        if (p.PointCount > 0) g.FillPath(b, p);
    }

    // Symbols: arrows / PlayStation shapes / view / menu, each centred on its bounding box.
    static void Glyph(Graphics g, string id, RectangleF r, Brush b, float s) {
        float cx = r.X + r.Width / 2f, cy = r.Y + r.Height / 2f, m = Math.Min(r.Width, r.Height);
        using (var pen = new Pen(b, Math.Max(1.1f, 1.5f * s))) {
            pen.StartCap = LineCap.Round; pen.EndCap = LineCap.Round; pen.LineJoin = LineJoin.Round;
            float k = m * 0.24f, h = k * 0.875f, w = k * 1.15f;
            switch (id) {
                case "#up": g.FillPolygon(b, new PointF[] { new PointF(cx, cy - h), new PointF(cx + w, cy + h), new PointF(cx - w, cy + h) }); break;
                case "#dn": g.FillPolygon(b, new PointF[] { new PointF(cx, cy + h), new PointF(cx + w, cy - h), new PointF(cx - w, cy - h) }); break;
                case "#lt": g.FillPolygon(b, new PointF[] { new PointF(cx - h, cy), new PointF(cx + h, cy - w), new PointF(cx + h, cy + w) }); break;
                case "#rt": g.FillPolygon(b, new PointF[] { new PointF(cx + h, cy), new PointF(cx - h, cy - w), new PointF(cx - h, cy + w) }); break;
                case "#x": { float d = m * 0.2f; g.DrawLine(pen, cx - d, cy - d, cx + d, cy + d); g.DrawLine(pen, cx - d, cy + d, cx + d, cy - d); break; }
                case "#o": { float d = m * 0.22f; g.DrawEllipse(pen, cx - d, cy - d, d * 2, d * 2); break; }
                case "#s": { float d = m * 0.19f; g.DrawRectangle(pen, cx - d, cy - d, d * 2, d * 2); break; }
                case "#t": { float d = m * 0.25f, th = d * 0.85f; g.DrawPolygon(pen, new PointF[] { new PointF(cx, cy - th), new PointF(cx + d * 1.05f, cy + th), new PointF(cx - d * 1.05f, cy + th) }); break; }
                case "#view": {
                    using (var p2 = new Pen(b, Math.Max(1f, 1.0f * s))) {
                        float ww = m * 0.42f, hh = m * 0.32f;
                        g.DrawRectangle(p2, cx - ww * 0.75f, cy - hh * 0.85f, ww, hh);
                        g.DrawRectangle(p2, cx - ww * 0.25f, cy - hh * 0.15f, ww, hh);
                    }
                    break;
                }
                case "#menu": {
                    using (var p2 = new Pen(b, Math.Max(1f, 1.0f * s))) {
                        float ww = m * 0.42f, hh = m * 0.26f;
                        for (int i = -1; i <= 1; i++) g.DrawLine(p2, cx - ww, cy + i * hh, cx + ww, cy + i * hh);
                    }
                    break;
                }
            }
        }
    }
}

// ---------- Calque en jeu : fenetre sans bordure, toujours devant, insensible aux clics (sauf en mode "deplacer") ----------
public class InputOverlayWindow : OverlayForm {
    [DllImport("user32.dll")] static extern bool UpdateLayeredWindow(IntPtr h, IntPtr dst, ref Point pos, ref Size size, IntPtr src, ref Point srcPos, int key, ref Blend bl, int flags);
    [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr h);
    [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr h, IntPtr dc);
    [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleDC(IntPtr dc);
    [DllImport("gdi32.dll")] static extern bool DeleteDC(IntPtr dc);
    [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr dc, IntPtr o);
    [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr o);
    [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int i);
    [DllImport("user32.dll")] static extern int SetWindowLong(IntPtr h, int i, int v);
    [StructLayout(LayoutKind.Sequential, Pack = 1)] struct Blend { public byte Op, Flags, Alpha, Format; }

    public OverlayRenderer R = new OverlayRenderer();
    public string Title = "";
    public int PermX = 500, PermY = 900;          // position en pour mille de la place libre sur l'ecran principal
    public double LastRender; public long Renders;
    public event EventHandler PositionCommitted;
    bool edit, drag; Point pos, grab;
    const int M = 16;

    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams {
        get { var p = base.CreateParams; p.ExStyle |= 0x80000 | 0x80 | 0x8 | 0x08000000; if (!edit) p.ExStyle |= 0x20; return p; } // layered, toolwindow, topmost, noactivate (+ transparent)
    }
    public InputOverlayWindow() {
        FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual; TopMost = true;
        Size = Box;
        OverlayHost.Register(this);
    }
    public Size Box { get { Size s = R.PixelSize; return new Size(s.Width + 2 * M, s.Height + 2 * M); } }
    public bool EditMode {
        get { return edit; }
        set {
            if (OverlayThread.Hop(delegate { EditMode = value; })) return;
            edit = value;
            if (IsHandleCreated) {
                int ex = GetWindowLong(Handle, -20);
                ex = value ? (ex & ~0x20) : (ex | 0x20);
                SetWindowLong(Handle, -20, ex);
            }
            Cursor = value ? Cursors.SizeAll : Cursors.Default;
            if (!value) drag = false;
            Render();
        }
    }
    Rectangle Scr { get { return ScreenFit.Primary; } }   // working area of the primary monitor
    Size lastBox;
    public Point Spot { get { return pos; } }
    public void Place() {
        if (OverlayThread.Hop(delegate { Place(); })) return;
        Rectangle scr = Scr; Size b = Box;
        PermX = Math.Max(0, Math.Min(1000, PermX)); PermY = Math.Max(0, Math.Min(1000, PermY));
        pos = ScreenFit.At(scr, b, PermX, PermY); lastBox = b;
        Render();
    }
    protected override void ScreenChanged() { if (!drag) Place(); }
    // Resized (scale, keys, font): keep the anchor and stay on screen.
    public Point Refit() { return OverlayThread.Hop<Point>(delegate { return RefitCore(); }, pos); }
    Point RefitCore() { Size b = Box; if (b != lastBox && !drag) { pos = ScreenFit.At(Scr, b, PermX, PermY); lastBox = b; } return pos; }
    public void Render() {
        if (OverlayThread.Hop(delegate { Render(); })) return;
        if (!IsHandleCreated || IsDisposed) return;
        Size b = Box;
        RefitCore();
        LastRender = ColorMode.Clock;
        using (var bmp = new Bitmap(b.Width, b.Height, PixelFormat.Format32bppPArgb))
        using (var g = Graphics.FromImage(bmp)) {
            g.Clear(Color.Transparent);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            if (edit) {
                var rr = new RectangleF(1.5f, 1.5f, b.Width - 3, b.Height - 3);
                using (var p = Th.Round(rr, 12)) {
                    using (var bb = new SolidBrush(Color.FromArgb(120, 0, 0, 0))) g.FillPath(bb, p);
                    using (var pen = new Pen(Color.FromArgb(235, 255, 255, 255), 1.5f)) { pen.DashStyle = DashStyle.Dash; g.DrawPath(pen, p); }
                }
            }
            R.Draw(g, M + 1, M + 1, ColorMode.Clock);
            if (edit && Title.Length > 0) {
                g.TextRenderingHint = TextRenderingHint.AntiAlias;
                using (Font f0 = Th.H(9f)) using (Font f = new Font(f0.FontFamily, 9f, f0.Style, GraphicsUnit.Pixel)) {
                    SizeF ts = g.MeasureString(Title, f);
                    var tr = new RectangleF(10, 1.5f, ts.Width + 10, 13);
                    using (var p = Th.Round(tr, 6.5f)) using (var bb = new SolidBrush(Color.White)) g.FillPath(bb, p);
                    using (var tb = new SolidBrush(Color.Black)) g.DrawString(Title, f, tb, tr.X + 5, tr.Y + 0.5f);
                }
            }
            IntPtr sdc = GetDC(IntPtr.Zero), mdc = CreateCompatibleDC(sdc), hb = bmp.GetHbitmap(Color.FromArgb(0)), old = SelectObject(mdc, hb);
            try {
                var sz = new Size(b.Width, b.Height); var sp = new Point(0, 0);
                var bl = new Blend { Op = 0, Flags = 0, Alpha = 255, Format = 1 };
                UpdateLayeredWindow(Handle, sdc, ref pos, ref sz, mdc, ref sp, 0, ref bl, 2);
                Renders++; OverlayThread.Frame();
            } finally { SelectObject(mdc, old); DeleteObject(hb); DeleteDC(mdc); ReleaseDC(IntPtr.Zero, sdc); }
        }
    }
    protected override void OnShown(EventArgs e) { base.OnShown(e); Place(); }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); OverlayHost.Refresh(); }
    protected override void OnFormClosed(FormClosedEventArgs e) { OverlayHost.Unregister(this); base.OnFormClosed(e); }
    protected override void WndProc(ref Message m) {
        if (m.Msg == 0x21) { m.Result = (IntPtr)3; return; }   // WM_MOUSEACTIVATE -> MA_NOACTIVATE : ne vole jamais le focus
        base.WndProc(ref m);
    }
    protected override void OnMouseDown(MouseEventArgs e) {
        if (edit && e.Button == MouseButtons.Left) { drag = true; grab = new Point(Cursor.Position.X - pos.X, Cursor.Position.Y - pos.Y); Capture = true; }
        base.OnMouseDown(e);
    }
    protected override void OnMouseMove(MouseEventArgs e) {
        if (drag) {
            Rectangle scr = Scr; Size b = Box;
            pos = ScreenFit.Clamp(new Point(Cursor.Position.X - grab.X, Cursor.Position.Y - grab.Y), b, scr); Render();
        }
        base.OnMouseMove(e);
    }
    protected override void OnMouseUp(MouseEventArgs e) {
        if (drag) {
            drag = false; Capture = false;
            Rectangle scr = Scr; Size b = Box;
            ScreenFit.ToPerm(scr, b, pos, out PermX, out PermY);
            OverlayThread.Raise(PositionCommitted, this);   // PowerShell handlers run on the main thread
        }
        base.OnMouseUp(e);
    }
}

// ---------- Pilote commun : un seul sondage des entrees pour tous les calques visibles ----------
public static class OverlayHost {
    class T : IOverlayTick { public void OverlayTick(double dt) { Tick(dt); } }
    static T tick = new T();
    static List<InputOverlayWindow> wins = new List<InputOverlayWindow>();
    static InputSnapshot snap = new InputSnapshot();
    static InputPoller poll = new InputPoller();
    static bool on, mouse;
    static InputOverlayWindow[] Wins() { lock (wins) return wins.ToArray(); }   // the windows are made on the main thread, polled on the overlay thread
    public static void Register(InputOverlayWindow w) { lock (wins) { if (!wins.Contains(w)) wins.Add(w); } }
    public static void Unregister(InputOverlayWindow w) { lock (wins) wins.Remove(w); Refresh(); }
    // Starts / stops the shared poll (and the raw mouse). Runs on the overlay thread: PowerShell calls hop there.
    public static void Refresh() {
        if (OverlayThread.Hop(delegate { Refresh(); })) return;
        bool any = false, m = false;
        foreach (InputOverlayWindow w in Wins()) if (!w.IsDisposed && w.Visible) { any = true; if (w.R.WantMouse) m = true; }
        if (m != mouse) { if (m) RawMouse.Acquire(); else RawMouse.Release(); mouse = m; }
        if (any != on) { if (any) OverlayTicker.Add(tick); else OverlayTicker.Remove(tick); on = any; }
    }
    static void Tick(double dt) {
        var vks = new List<int>(); bool pad = false;
        foreach (InputOverlayWindow w in Wins()) {
            if (w.IsDisposed || !w.Visible) continue;
            foreach (int v in w.R.Vks) if (!vks.Contains(v)) vks.Add(v);
            pad |= w.R.WantPad;
        }
        poll.Poll(snap, vks.ToArray(), pad, mouse, dt);
        double now = ColorMode.Clock;
        foreach (InputOverlayWindow w in Wins()) {
            if (w.IsDisposed || !w.Visible) continue;
            bool ch = w.R.Step(snap, dt);
            if (ch || (w.R.HasRainbow && !Th.LowFx && now - w.LastRender > 1.0 / 30)) w.Render();
        }
    }
}

// ---------- Apercu en direct dans la page (entrees reelles, sinon demonstration) ----------
public class InputPreview : Control, IOverlayTick {
    public OverlayRenderer R = new OverlayRenderer();
    InputSnapshot real = new InputSnapshot(), demo = new InputSnapshot();
    InputPoller poll = new InputPoller();
    double lastReal = -100; bool subscribed, pick;
    float vs = 1f, vx, vy;            // last drawing transform (scale, offset) for hit tests
    // Key picker: every key shown (hidden ones as ghosts), no demo; a click raises Picked with PickedId.
    public string PickedId;
    public event EventHandler Picked;
    public bool PickMode {
        get { return pick; }
        set { pick = value; R.HoverId = null; R.ShowHidden = value; Cursor = Cursors.Default; demo.Clear(); real.Clear(); R.Snap(demo); Invalidate(); }
    }
    public InputPreview() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        Size = new Size(380, 170); ShotButton.Attach(this);
    }
    string HitAt(Point p) { return R.HitId((p.X - vx) / vs - 1f, (p.Y - vy) / vs - 1f); }
    protected override void OnMouseMove(MouseEventArgs e) {
        base.OnMouseMove(e);
        if (!pick) return;
        string id = HitAt(e.Location);
        if (id != R.HoverId) { R.HoverId = id; Cursor = id != null ? Cursors.Hand : Cursors.Default; Invalidate(); }
    }
    protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); if (R.HoverId != null) { R.HoverId = null; Invalidate(); } }
    protected override void OnMouseUp(MouseEventArgs e) {
        base.OnMouseUp(e);
        if (!pick || e.Button != MouseButtons.Left) return;
        string id = HitAt(e.Location);
        if (id == null) return;
        PickedId = id;
        if (Picked != null) Picked(this, EventArgs.Empty);
        Invalidate();
    }
    void SyncTick() {
        bool want = IsHandleCreated && Visible && !IsDisposed;
        if (want && !subscribed) { OverlayTicker.Add(this); subscribed = true; }
        else if (!want && subscribed) { OverlayTicker.Remove(this); subscribed = false; }
    }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); SyncTick(); }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); SyncTick(); }
    protected override void OnHandleDestroyed(EventArgs e) { if (subscribed) { OverlayTicker.Remove(this); subscribed = false; } base.OnHandleDestroyed(e); }
    public void OverlayTick(double dt) {
        if (!Visible || IsDisposed) { SyncTick(); return; }
        if (pick) { demo.Clear(); if (R.Step(demo, dt) || (R.HasRainbow && !Th.LowFx)) Invalidate(); return; }
        bool act = poll.Poll(real, R.Vks, R.WantPad, false, dt);
        double now = ColorMode.Clock;
        if (act) lastReal = now;
        InputSnapshot s = real;
        if (now - lastReal > 2.5) { R.FillDemo(demo, now); s = demo; }
        if (R.Step(s, dt) || (R.HasRainbow && !Th.LowFx)) Invalidate();
    }
    // Plain dark surface (the page theme); Dim 0..1 greys the drawing out (overlay switched off).
    public static Color Surface = Color.FromArgb(19, 19, 23);
    public float Dim;
    public int Pad = 12;              // free space around the drawing, px
    public float MaxScale = 1f;       // largest zoom outside the key picker
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); g.Clear(Th.BgOf(this));
        var rect = new Rectangle(0, 0, Width - 1, Height - 1);
        using (var path = Th.Round(new RectangleF(0.5f, 0.5f, Width - 1, Height - 1), 8)) {
            var old = g.Clip; g.SetClip(path, CombineMode.Replace);
            ScreenPic.Paint(g, rect, Surface, Width < 220 ? 90 : 0);   // the user's own screen behind
            Size ps = R.PixelSize;
            float sc = Math.Min(pick ? 2f : MaxScale, Math.Min((Width - 2f * Pad) / ps.Width, (Height - 2f * Pad) / ps.Height));
            vs = sc; vx = (Width - ps.Width * sc) / 2f; vy = (Height - ps.Height * sc) / 2f;
            var st = g.Save();
            g.TranslateTransform(vx, vy);
            g.ScaleTransform(sc, sc);
            R.Draw(g, 1, 1, ColorMode.Clock);
            g.Restore(st);
            if (Dim > 0.01f) using (var b = new SolidBrush(Color.FromArgb((int)(Math.Min(1f, Dim) * 178), Surface))) g.FillRectangle(b, rect);
            g.Clip = old;
            Th.Hq(g);
            using (var pen = new Pen(Th.Line)) g.DrawPath(pen, path);
        }
    }
}

// ---------- Press effect picker: one live key cap per effect, all pressed together, in the overlay's own colours ----------
// Same API as Segmented (SelectedIndex, SetSelectedSilently, SelectedChanged), so the page binds it the same way.
public class PressFxPicker : Control, IOverlayTick {
    readonly OverlayRenderer[] cells = new OverlayRenderer[OverlayRenderer.AnimNames.Length];
    readonly InputSnapshot snap = new InputSnapshot();
    int sel = OverlayRenderer.AnimFade; bool subscribed; double clock; Font lf; Slider2 slide;
    public const double Period = 1.5, DownAt = 0.25, UpAt = 0.8;   // demo cycle (s): every key goes down at DownAt, up at UpAt
    public event EventHandler SelectedChanged;
    public int Count { get { return cells.Length; } }
    public int SelectedIndex {
        get { return sel; }
        set { int v = Math.Max(0, Math.Min(cells.Length - 1, value)); if (v == sel) return; sel = v; Invalidate(); if (SelectedChanged != null) SelectedChanged(this, EventArgs.Empty); }
    }
    public void SetSelectedSilently(int i) { sel = Math.Max(0, Math.Min(cells.Length - 1, i)); Invalidate(); }
    public OverlayRenderer Cell(int i) { return cells[i]; }
    public PressFxPicker() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        SetStyle(ControlStyles.StandardDoubleClick, false);
        Cursor = Cursors.Hand; Size = new Size(336, 76);
        for (int i = 0; i < cells.Length; i++) {
            var r = new OverlayRenderer(); r.Kind = OverlayRenderer.KindCustom; r.CustomKeys = new int[] { 0x57 }; r.Scale = 75; r.FillA = 35; r.Build(); r.Anim = i;
            cells[i] = r;
        }
    }
    // Colours, outline, roundness and letters of the selected overlay (the demo keys look like its keys).
    public void CopyLook(OverlayRenderer s) {
        foreach (OverlayRenderer r in cells) {
            r.Fill = s.Fill; r.Border = s.Border; r.Label = s.Label; r.FillOn = s.FillOn; r.LabelOn = s.LabelOn;
            r.FillA = Math.Max(s.FillA, 25); r.BorderA = s.BorderA; r.LabelA = s.LabelA; r.FillOnA = s.FillOnA; r.LabelOnA = s.LabelOnA;
            r.Radius = s.Radius; r.BorderW = s.BorderW; r.Weight = s.Weight; r.Speed = s.Speed; r.Layout = s.Layout;
            r.Build();
        }
        Invalidate();
    }
    // Pressed state of the demo at time t (s).
    public static bool DownAt_(double t) { double p = t % Period; return p >= DownAt && p < UpAt; }
    // Moves the demo to time t without a window (tests and shots).
    public void Advance(double dt) { clock += dt; snap.Key[0x57] = DownAt_(clock); bool ch = false; foreach (OverlayRenderer r in cells) ch |= r.Step(snap, dt); if (ch) Invalidate(); }
    void SyncTick() {
        bool want = IsHandleCreated && Visible && !IsDisposed;
        if (want && !subscribed) { OverlayTicker.Add(this); subscribed = true; }
        else if (!want && subscribed) { OverlayTicker.Remove(this); subscribed = false; }
    }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); SyncTick(); }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); SyncTick(); }
    protected override void OnHandleDestroyed(EventArgs e) { if (subscribed) { OverlayTicker.Remove(this); subscribed = false; } base.OnHandleDestroyed(e); }
    public void OverlayTick(double dt) { if (!Visible || IsDisposed) { SyncTick(); return; } Advance(dt); }
    protected override void OnMouseUp(MouseEventArgs e) {
        if (e.Button == MouseButtons.Left && Width > 0) SelectedIndex = Math.Max(0, Math.Min(cells.Length - 1, e.X * cells.Length / Width));
        base.OnMouseUp(e);
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); g.Clear(Th.BgOf(this));
        float cw = Width / (float)cells.Length, labH = 18f, gap = 6f;
        Font f = lf ?? (lf = Th.H(8.5f));
        for (int i = 0; i < cells.Length; i++) {
            var box = new RectangleF(i * cw + gap / 2f, 0.5f, cw - gap, Height - 1f);
            bool on = i == sel;
            using (GraphicsPath p = Th.Round(box, 8)) {
                using (var b = new SolidBrush(InputPreview.Surface)) g.FillPath(b, p);
                var old = g.Clip; g.SetClip(p, CombineMode.Intersect);
                OverlayRenderer r = cells[i]; Size ps = r.PixelSize;
                float area = Height - labH;
                var st = g.Save();
                r.Draw(g, box.X + (box.Width - ps.Width) / 2f + 1, (area - ps.Height) / 2f + 2, ColorMode.Clock);
                g.Restore(st); g.Clip = old;
                Th.Hq(g);
                using (var pen = new Pen(Th.Line)) g.DrawPath(pen, p);
            }
            TextRenderer.DrawText(g, global::L.T(OverlayRenderer.AnimNames[i]), f, Rectangle.Round(new RectangleF(box.X, Height - labH - 2, box.Width, labH)),
                Th.Light ? (on ? Th.Bg : Color.FromArgb(165, 168, 160)) : (on ? Th.Text : Th.Muted), TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding);   // the cell is dark in both themes
        }
        if (slide == null) slide = new Slider2(this);
        if (sel >= 0 && sel < cells.Length) using (var sp = Th.Round(slide.To(sel, new RectangleF(sel * cw + gap / 2f, 0.5f, cw - gap, Height - 1f)), 8)) using (var pen = new Pen(Th.Accent, 2f)) g.DrawPath(pen, sp);
    }
}

// ---------- Tile of the Overlays page: a flat card that can be selected (white outline) ----------
public class OverTile : Panel {
    bool sel;
    FrameTimer tm; Tween w;
    public bool Selected {
        get { return sel; }
        set {
            if (sel == value) return;
            sel = value;
            if (value && HeroPanel.AnimationsOn && IsHandleCreated && Visible) {
                if (tm == null) { tm = new FrameTimer(); tm.Interval = 15; tm.Tick += delegate { if (!w.Running) tm.Stop(); Invalidate(); }; Disposed += delegate { tm.Dispose(); }; }
                w.Start(450f); tm.Start();
            }
            Invalidate();
        }
    }
    public OverTile() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        BackColor = Th.Card; Cursor = Cursors.Hand;
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); g.Clear(Th.BgOf(this));
        using (var path = Th.Round(new RectangleF(0.75f, 0.75f, Width - 1.5f, Height - 1.5f), 12))
        using (var b = new SolidBrush(Th.Card))
        using (var pen = new Pen(sel ? Th.Accent : Th.Line, sel ? 2f : 1f)) { g.FillPath(b, path); g.DrawPath(pen, path); }
        if (!sel) return;
        float p = tm != null && tm.Enabled ? Ease.Sweep(w.P) : 1f;
        var bar = new RectangleF(8, Height - 8, (Width - 16) * p, 5);
        if (bar.Width > 6) using (var ab = new SolidBrush(Th.Accent)) g.FillPolygon(ab, new PointF[] { new PointF(bar.X + 3, bar.Y), new PointF(bar.Right, bar.Y), new PointF(bar.Right - 3, bar.Bottom), new PointF(bar.X, bar.Bottom) });
    }
}

// ---------- Pastilles de couleur : Blanc / Noir / Rainbow / couleurs / perso / Effets (editeur degrade + cycle) ----------
public class ModeSwatches : Control {
    public static string[] Palette = { "#FFFFFF", "#000000", "rainbow", "#FF3B5C", "#FFD60A", "#00FF78", "#00D9FF", "#A66BFF" };
    public bool AllowAuto;           // pastille "auto" en premier (moniteur : couleur selon la charge)
    string val = "#FFFFFF";
    public event EventHandler ValueChanged;
    PickFx pick; int picked = -1;
    public ModeSwatches() {
        pick = new PickFx(this);
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
        Cursor = Cursors.Hand; Size = new Size(300, 32);
    }
    // Chips shrink to fit the control width (30 px each at most).
    int StepW { get { return Math.Max(22, Math.Min(30, Width / Math.Max(1, Chips().Count))); } }
    // "#RRGGBB", "auto" or a canonical effect spec ("fx:...", see ColorFx.cs; old "rainbow" -> Rainbow preset).
    public string Value {
        get { return val; }
        set { val = Norm(value); Invalidate(); }
    }
    public static string Norm(string v) {
        if (v == null) return "#FFFFFF";
        v = v.Trim();
        if (ColorFx.IsRainbowWord(v)) return ColorFx.RainbowSpec;
        if (ColorFx.IsFx(v)) return ColorFx.Normalize(v) ?? "#FFFFFF";
        if (string.Equals(v, "auto", StringComparison.OrdinalIgnoreCase)) return "auto";
        return v.ToUpperInvariant();
    }
    List<string> Chips() { var l = new List<string>(); if (AllowAuto) l.Add("auto"); l.AddRange(Palette); l.Add("custom"); l.Add("effects"); return l; }
    bool IsFxVal() { return ColorFx.IsFx(val); }
    bool IsCustom() { return val != "auto" && !IsFxVal() && Array.IndexOf(Palette, val) < 0; }
    void Set(string v) { val = Norm(v); Invalidate(); if (ValueChanged != null) ValueChanged(this, EventArgs.Empty); }
    // Opens the effects editor for this row (changes apply live).
    public void OpenEffects() {
        if (!IsFxVal()) Set(ColorFx.PresetSpec(1));
        ColorFxPopup.Open(this, val, delegate(string spec) { Set(spec); });
    }
    protected override void OnMouseUp(MouseEventArgs e) {
        var chips = Chips(); int i = e.X / StepW;
        if (e.Button == MouseButtons.Left && i >= 0 && i < chips.Count) {
            string c = chips[i];
            if (c == "effects") { base.OnMouseUp(e); OpenEffects(); return; }
            if (c == "custom") {
                object got = ColorPick.Pick(FindForm(), ColorSlot.Parse(IsCustom() ? val : "#FFFFFF", Color.White).Fixed, null, false);
                if (got == null) { base.OnMouseUp(e); return; }
                c = ColorPick.Hex((Color)got);
            }
            picked = i; pick.Play(); Set(c);
        }
        base.OnMouseUp(e);
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); g.Clear(Th.BgOf(this));
        var chips = Chips(); int st = StepW; float d = Math.Min(22f, st - 6f), off = (st - d) / 2f;
        for (int i = 0; i < chips.Count; i++) {
            string c = chips[i];
            var r = new RectangleF(i * st + off, 16 - d / 2f, d, d);
            bool sel;
            if (c == "rainbow") {
                for (int k = 0; k < 24; k++) using (var b = new SolidBrush(ColorMode.Hue(k / 24.0))) g.FillPie(b, r.X, r.Y, r.Width, r.Height, k * 15f - 90f, 15.5f);
                sel = val == ColorFx.RainbowSpec;
            } else if (c == "auto") {
                using (var b = new SolidBrush(Th.Ok)) g.FillPie(b, r.X, r.Y, r.Width, r.Height, 90, 180);
                using (var b = new SolidBrush(Th.Bad)) g.FillPie(b, r.X, r.Y, r.Width, r.Height, 270, 180);
                sel = val == "auto";
            } else if (c == "custom") {
                sel = IsCustom();
                if (sel) using (var b = new SolidBrush(ColorSlot.Parse(val, Color.White).Fixed)) g.FillEllipse(b, r);
                else {
                    using (var pen = new Pen(Th.Muted, 1.2f)) { pen.DashStyle = DashStyle.Dot; g.DrawEllipse(pen, r); }
                    using (var pen = new Pen(Th.Muted, 1.6f)) { float cx = r.X + d / 2f, cy = r.Y + d / 2f; g.DrawLine(pen, cx - 4.5f, cy, cx + 4.5f, cy); g.DrawLine(pen, cx, cy - 4.5f, cx, cy + 4.5f); }
                }
            } else if (c == "effects") {
                sel = IsFxVal() && val != ColorFx.RainbowSpec;
                ColorSlot s = ColorSlot.Parse(sel ? val : ColorFx.PresetSpec(1), Color.White);
                ColorFx fx = s.Fx.Clone(); fx.Flow = false; fx.Cycle = false;   // still picture of the effect
                if (!s.Fx.Gradient) { fx.Spectrum = false; fx.Stops = s.Fx.Cycle ? s.Fx.Cols : new Color[] { s.Fx.Stops[0], s.Fx.Stops[0] }; }
                fx.Gradient = true;
                using (var b = FxPaint.Make(r, r, 2, true, delegate(double q) { return fx.Eval(q, 0); }, 1f)) {
                    if (sel) g.FillEllipse(b, r);
                    else using (var pen = new Pen(b, 2f)) g.DrawEllipse(pen, r.X + 1, r.Y + 1, r.Width - 2, r.Height - 2);
                }
                // sparkle
                float cx = r.X + d / 2f, cy = r.Y + d / 2f, k = d * 0.26f;
                using (var p = new GraphicsPath()) {
                    p.AddPolygon(new PointF[] { new PointF(cx, cy - k), new PointF(cx + k * 0.28f, cy - k * 0.28f), new PointF(cx + k, cy), new PointF(cx + k * 0.28f, cy + k * 0.28f),
                        new PointF(cx, cy + k), new PointF(cx - k * 0.28f, cy + k * 0.28f), new PointF(cx - k, cy), new PointF(cx - k * 0.28f, cy - k * 0.28f) });
                    using (var b = new SolidBrush(sel ? Color.White : Th.Text)) g.FillPath(b, p);
                }
            } else {
                using (var b = new SolidBrush(ColorSlot.Parse(c, Color.White).Fixed)) g.FillEllipse(b, r);
                if (c == "#000000") using (var pen = new Pen(Color.FromArgb(70, 72, 84))) g.DrawEllipse(pen, r);
                sel = val == c;
            }
            if (sel) using (var pen = new Pen(Th.Text, 2f)) g.DrawEllipse(pen, r.X - 3, r.Y - 3, r.Width + 6, r.Height + 6);
            if (sel && i == picked) pick.Ring(g, r);
        }
    }
}
