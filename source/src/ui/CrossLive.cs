// Crosshair that reacts (grows / shrinks / pulses) and animated GIF layers, for the in-game overlay and the page preview.
// Input: ONLY the current up/down state of a few keys and buttons, polled with GetAsyncKeyState (movement keys by their
// physical WASD position, left / right mouse button) and the controller (left stick, triggers). Nothing is recorded,
// stored or sent anywhere: no keystroke logging, no hook.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Forms;

// The maths: which doc is drawn for a reaction level 0..1 (0 = the crosshair as designed).
public static class CrossReact {
    public static readonly string[] Kinds = { "none", "move", "shoot", "both", "hit", "aim" };
    public static readonly string[] KindNames = { "None", "Grows when you move", "Grows when you shoot", "Grows on both", "Pulses on each shot", "Shrinks when aiming" }; // i18n: keys
    public static readonly string[] KindHints = { "Always the same size", "WASD or left stick", "Hold left click or RT", "Moving or shooting", "Quick kick per click", "Hold right click or LT" }; // i18n: keys
    public static readonly string[] WhatNames = { "Gap", "Size", "Spread" }; // i18n: keys
    public static readonly string[] EaseNames = { "Linear", "Smooth", "Snappy" }; // i18n: keys

    // A list choice sets the triggers and the response; strength, speed, what and curve stay as they are.
    public static void ApplyKind(CrossDoc d, string kind) {
        if (d == null) return;
        d.RKind = Array.IndexOf(Kinds, kind) >= 0 ? kind : "none";
        switch (d.RKind) {
            case "move": d.RMove = true; d.RShoot = false; d.RAim = false; d.RHold = true; d.RShrink = false; break;
            case "shoot": d.RMove = false; d.RShoot = true; d.RAim = false; d.RHold = true; d.RShrink = false; break;
            case "both": d.RMove = true; d.RShoot = true; d.RAim = false; d.RHold = true; d.RShrink = false; break;
            case "hit": d.RMove = false; d.RShoot = true; d.RAim = false; d.RHold = false; d.RShrink = false; break;
            case "aim": d.RMove = false; d.RShoot = false; d.RAim = true; d.RHold = true; d.RShrink = true; break;
            default: d.RMove = false; d.RShoot = false; d.RAim = false; d.RHold = true; d.RShrink = false; break;
        }
    }
    // The list entry matching the fine settings ("custom" when the Editor made something else).
    public static string KindOf(CrossDoc d) {
        if (d == null || !Any(d)) return "none";
        for (int i = 1; i < Kinds.Length; i++) {
            var t = new CrossDoc(); ApplyKind(t, Kinds[i]);
            if (t.RMove == d.RMove && t.RShoot == d.RShoot && t.RAim == d.RAim && t.RHold == d.RHold && t.RShrink == d.RShrink) return Kinds[i];
        }
        return "custom";
    }
    static bool Any(CrossDoc d) { return d.RMove || d.RShoot || d.RAim; }
    public static bool On(CrossDoc d) { return d != null && d.RKind != "none" && Any(d) && d.RStrength > 0; }
    public static float Ease(int e, float x) {
        x = Math.Max(0f, Math.Min(1f, x));
        if (e == 0) return x;
        if (e == 2) { float k = 1f - x; return 1f - k * k * k; }
        return x * x * (3f - 2f * x);
    }
    // Size factor at full reaction: up to 3x when growing, down to 0.4x when shrinking.
    public static float Factor(CrossDoc d, float level) {
        float e = Ease(d.REase, level), s = d.RStrength / 100f;
        return d.RShrink ? 1f - e * 0.6f * s : 1f + e * 2f * s;
    }
    static int R(double v) { return (int)Math.Round(v, MidpointRounding.AwayFromZero); }
    static bool Ring(CrossLayer l) { return l.X == 0 && l.Y == 0 && (l.Type == "circle" || l.Type == "arc" || l.Type == "rect" || l.Type == "triangle" || l.Type == "chevron"); }
    // Grows by an even number of pixels so the shape keeps its exact centre.
    static int Even(double v) { return 2 * R(v / 2.0); }
    public static CrossDoc Apply(CrossDoc d, float level) {
        if (d == null || level <= 0.0005f || !On(d)) return d;
        float f = Factor(d, Math.Min(1f, level)), u = f - 1f;
        var c = d.Clone(); if (c.Mode != 0) c.ToLayers();
        foreach (var L in c.Layers) {
            if (d.RWhat == 1) {                                    // size: the whole crosshair, offsets included
                L.Scale = Math.Max(10, Math.Min(400, R(L.Scale * f))); L.X = R(L.X * f); L.Y = R(L.Y * f);
                continue;
            }
            if (L.Type == "lines") L.Gap = Math.Max(0, L.Gap + R(u * Math.Max(4, L.Length)));
            else if (Ring(L)) { L.Width = Math.Max(2, L.Width + Even(u * Math.Max(8, L.Width))); L.Height = Math.Max(2, L.Height + Even(u * Math.Max(8, L.Height))); }
            if (d.RWhat == 2) { L.X = R(L.X * f); L.Y = R(L.Y * f); }   // spread: off-centre parts move outward too
        }
        c.Clamp();
        return c;
    }
    // What the drawn picture depends on (to redraw only when a pixel can change).
    public static string Signature(CrossDoc d) {
        if (d == null) return "";
        var sb = new StringBuilder(); sb.Append(d.Mode).Append(';');
        foreach (var l in d.Active()) sb.Append(CrossTemplates.Key(l)).Append('#').Append(l.Color.ToArgb()).Append(';');
        if (d.Mode == 1) sb.Append(d.CShape).Append(d.CArm).Append(',').Append(d.CGap).Append(',').Append(d.CRing).Append(',').Append(d.CThick);
        return sb.ToString();
    }
    // GIF layers: which frames are showing now, and when the next one is due (int.MaxValue = never).
    public static string FrameSig(CrossDoc d) {
        if (d == null) return "";
        var sb = new StringBuilder();
        foreach (var l in d.Active()) if (l.Type == "image" && l.Visible) { var b = CrossImages.Get(l.Path); sb.Append(b == null ? 0 : RuntimeHelpers(b)).Append(','); }
        return sb.ToString();
    }
    static int RuntimeHelpers(object o) { return System.Runtime.CompilerServices.RuntimeHelpers.GetHashCode(o); }
    public static int NextFrame(CrossDoc d) {
        int n = int.MaxValue; if (d == null) return n;
        foreach (var l in d.Active()) if (l.Type == "image" && l.Visible) n = Math.Min(n, CrossImages.NextChange(l.Path));
        return n;
    }
    public static bool Animated(CrossDoc d) {
        if (d == null) return false;
        foreach (var l in d.Active()) if (l.Type == "image" && l.Visible && CrossImages.IsAnimated(l.Path)) return true;
        return false;
    }
}

// Reaction level over time. Hold: rises while a trigger is down, falls back after. Pulse: one quick kick per press.
public class CrossReactor {
    public float Level; bool was, kick;
    public static float RiseMs(int speed) { return 420f - Math.Max(0, Math.Min(100, speed)) * 3.8f; }   // 420 ms .. 40 ms
    public bool Step(CrossDoc d, bool move, bool shoot, bool aim, float dtMs) {
        float old = Level;
        if (!CrossReact.On(d)) { Level = 0; was = false; kick = false; return old != 0; }
        bool on = (d.RMove && move) || (d.RShoot && shoot) || (d.RAim && aim);
        float rise = RiseMs(d.RSpeed), fall = rise * 1.7f;
        if (d.RHold) {
            if (on) Level = Math.Min(1f, Level + dtMs / rise); else Level = Math.Max(0f, Level - dtMs / fall);
        } else {
            if (on && !was) kick = true;
            if (kick) { Level = Math.Min(1f, Level + dtMs / (rise * 0.3f)); if (Level >= 1f) kick = false; }
            else Level = Math.Max(0f, Level - dtMs / fall);
        }
        was = on;
        return Math.Abs(Level - old) > 0.0001f;
    }
    public void Reset() { Level = 0; was = false; kick = false; }
}

// The controller in use (XInput, read only), shared by the crosshair follow, the reactions and the stick indicator.
// It reads the slot that answered last; when that pad goes away it looks at the 4 slots again, at most once a second
// (asking an empty slot is slow, so no slot is asked on every frame when no controller is plugged in).
public static class PadScan {
    [StructLayout(LayoutKind.Sequential)] public struct GP { public ushort Buttons; public byte LT, RT; public short LX, LY, RX, RY; }
    [StructLayout(LayoutKind.Sequential)] struct St { public uint Packet; public GP Pad; }
    [DllImport("xinput1_4.dll", EntryPoint = "XInputGetState")] static extern int G14(int i, out St s);
    [DllImport("xinput9_1_0.dll", EntryPoint = "XInputGetState")] static extern int G91(int i, out St s);
    static int mode;                 // 0 unknown, 1 = xinput1_4, 2 = xinput9_1_0, -1 none on this PC
    static volatile int index = -1; static int nextScan; static bool scanned;
    public static int ScanEveryMs = 1000;
    public static int Index { get { return index; } }
    public static int Scans;         // how many full slot scans were made (tests)
    // Tests: a fake controller (slot -> state, or null = nothing in that slot) and a fake clock.
    public static Func<int, GP?> Fake; public static int Clock = -1;
    static int Now { get { return Clock >= 0 ? Clock : Environment.TickCount; } }
    public static void Reset() { index = -1; nextScan = 0; scanned = false; Scans = 0; }
    static bool Get(int i, out GP g) {
        g = default(GP);
        if (Fake != null) { var f = Fake(i); if (f.HasValue) { g = f.Value; return true; } return false; }
        if (mode < 0) return false;
        St s = default(St); int r;
        try { r = mode == 2 ? G91(i, out s) : G14(i, out s); if (mode == 0) mode = 1; }
        catch (DllNotFoundException) { try { r = G91(i, out s); mode = 2; } catch (Exception) { mode = -1; return false; } }
        catch (Exception) { mode = -1; return false; }
        if (r != 0) return false;
        g = s.Pad; return true;
    }
    // ---- the hub: ONE background thread asks XInput (scanning the 4 slots, reconnecting) and keeps the last state; every
    // reader on the UI thread (crosshair follow, controller page, input overlay, calibration) only copies it. A slow XInput
    // call (an empty slot, a Bluetooth pad coming or going) can no longer stall a window. The thread lives while somebody
    // reads (PollMs apart) and ends by itself 3 s after the last read; Fake (tests) keeps the old synchronous path.
    static readonly object gate = new object();
    static GP snap; static bool snapOk; static int snapAt, lastAsk;
    static System.Threading.Thread poller;
    public static int PollMs = 8;            // pad present: ask every 8 ms (125 Hz); no pad: the scan runs every ScanEveryMs
    public static int ThreadsStarted, Polls; // tests: the hub never starts more than one thread at a time
    static void EnsureThread() {
        lock (gate) {
            if (poller != null && poller.IsAlive) return;
            ThreadsStarted++;
            poller = new System.Threading.Thread(Loop); poller.IsBackground = true; poller.Name = "PadHub";
            poller.Priority = System.Threading.ThreadPriority.AboveNormal; poller.Start();
        }
    }
    static void Loop() {
        try {
            while (unchecked(Environment.TickCount - lastAsk) < 3000) {
                GP g; bool ok;
                try { ok = ReadSync(out g); } catch (Exception) { g = default(GP); ok = false; }
                lock (gate) { snap = g; snapOk = ok; snapAt = Environment.TickCount; }
                Polls++;
                System.Threading.Thread.Sleep(ok ? PollMs : 100);
            }
        } finally { lock (gate) { poller = null; snapOk = false; } }
    }
    public static bool Read(out GP g) {
        if (Fake != null) return ReadSync(out g);
        lastAsk = Environment.TickCount;
        EnsureThread();
        lock (gate) { g = snap; return snapOk && unchecked(Environment.TickCount - snapAt) < 1000; }
    }
    static bool ReadSync(out GP g) {
        g = default(GP);
        if (index >= 0) {
            if (Get(index, out g)) return true;
            index = -1; nextScan = Now;   // it went away: look at the other slots right now, then once a second
            scanned = false;
        }
        int now = Now;
        if (scanned && unchecked(now - nextScan) < 0) return false;
        scanned = true; nextScan = unchecked(now + ScanEveryMs); Scans++;
        for (int i = 0; i < 4; i++) if (Get(i, out g)) { index = i; return true; }
        return false;
    }
    static float Axis(short v) { return Math.Max(-1f, v / 32767f); }
    public static bool ReadRight(out float x, out float y) {
        GP g; x = 0; y = 0;
        if (!Read(out g)) return false;
        x = Axis(g.RX); y = Axis(g.RY); return true;
    }
    public static bool ReadAll(out float lx, out float ly, out float rx, out float ry, out float lt, out float rt) {
        GP g; lx = ly = rx = ry = lt = rt = 0;
        if (!Read(out g)) return false;
        lx = Axis(g.LX); ly = Axis(g.LY); rx = Axis(g.RX); ry = Axis(g.RY); lt = g.LT / 255f; rt = g.RT / 255f; return true;
    }
}

// Controller: left stick and triggers (for the reactions).
public static class CrossPad {
    public static bool Read(out float lx, out float ly, out float lt, out float rt) {
        float rx, ry; return PadScan.ReadAll(out lx, out ly, out rx, out ry, out lt, out rt);
    }
}

// The crosshair follows the right stick (PadMath.Tweak), smoothed over time, and always comes back to the centre when
// the stick is let go, the controller is unplugged or the follow is switched off. Its own timer runs only while the
// overlay is visible and the follow is on (16 ms with a controller, 250 ms without one; stopped otherwise).
// "Fluid movement" (CrossDoc.PadFluid): while the crosshair is off centre, a small thread paced by DwmFlush runs one step
// per screen frame instead of the timer; back at the centre it ends and the timer watches the stick again.
public class CrossFollow : IDisposable {
    public CrossOverlay Overlay; public CrossDoc Doc;
    public float X, Y;                       // smoothed offset (px)
    public int PixelX, PixelY;               // the whole-pixel offset last given to the overlay
    public int Renders; public string LastError = "";
    // Tests: feed the stick instead of reading it.
    public bool ManualInput, InConnected = true; public float InX, InY, InLT;
    Timer tm = new Timer(); int last;
    long lastQpc;
    [DllImport("dwmapi.dll")] static extern int DwmFlush();
    sealed class Pacer { public volatile bool Stopped; public int Pending; }
    Pacer pacer;
    // Time between two steps (ms) from the high resolution clock, 0.1..100 ms; 16 ms for the first one.
    public static float StepMs(long prev, long now, long freq) {
        if (prev == 0 || freq <= 0) return 16f;
        return (float)Math.Max(0.1, Math.Min(100.0, (now - prev) * 1000.0 / freq));
    }
    void StartPacer() {
        if (pacer != null) return;
        var p = new Pacer(); pacer = p;
        // one step in the queue at most: a busy overlay thread skips frames instead of piling them up
        Action step = delegate { System.Threading.Interlocked.Exchange(ref p.Pending, 0); if (!p.Stopped) Tick(); };
        var th = new System.Threading.Thread(delegate() {
            var sw = new System.Diagnostics.Stopwatch(); int fast = 0;
            while (!p.Stopped && OverlayThread.Running) {
                sw.Reset(); sw.Start();
                bool ok; try { ok = DwmFlush() == 0; } catch (Exception) { ok = false; }
                fast = sw.Elapsed.TotalMilliseconds < 0.5 ? fast + 1 : 0;
                if (!ok || fast > 3) System.Threading.Thread.Sleep(4);   // no frame to wait for (screen off): never spin
                if (!p.Stopped && System.Threading.Interlocked.CompareExchange(ref p.Pending, 1, 0) == 0) OverlayThread.Post(step);
            }
        });
        th.IsBackground = true; th.Name = "CrossFollowPacer"; th.Start();
    }
    void StopPacer() { if (pacer != null) { pacer.Stopped = true; pacer = null; } }
    public CrossFollow(CrossOverlay o) { Overlay = o; tm.Interval = 16; tm.Tick += delegate { Tick(); }; }
    public bool Running { get { return tm.Enabled || pacer != null; } }
    // Exponent of the Controller page curve when "Use my Controller curve" is on (only the curve: its dead zone is NOT
    // applied a second time on top of the tweak zone), else 1 (linear).
    public static double CurveExp() { return (PadCurve.CrossUsesCurve && PadCurve.Right.Enabled) ? PadCurve.Exponent(PadCurve.Right.Curve) : 1.0; }
    public static PointF Target(CrossDoc d, float sx, float sy, bool connected, float lt) { return Target(d, sx, sy, connected, lt, 0); }
    // height = the game area's height (px): the max offset is a share of it (PadMaxPct); 0 = PadMax px.
    public static PointF Target(CrossDoc d, float sx, float sy, bool connected, float lt, int height) {
        if (d == null || !d.Pad || !connected) return PointF.Empty;
        if (d.PadAim == 1 && lt < 0.5f) return PointF.Empty;
        return PadMath.Tweak(sx, sy, d.PadInner, d.PadZone, PadMath.MaxPx(d, height), d.PadPast, PadMath.Exp(d));
    }
    // Height of the area the overlay centres on (the game window or the monitor), 1080 before the first frame.
    int AreaHeight() { if (Overlay == null) return 1080; Rectangle r = Overlay.Target; return r.Height > 0 ? r.Height : 1080; }
    // Smoothing 0..100 % = time constant 0..75 ms (50 % = about the old 0.35 per 16 ms frame). Frame-rate independent.
    public static float Ease(float cur, float target, float dtMs, int smooth) {
        float tau = Math.Max(0, Math.Min(100, smooth)) * 0.75f;
        float k = tau < 0.5f ? 1f : (float)(1.0 - Math.Exp(-Math.Max(0f, dtMs) / tau));
        float v = cur + (target - cur) * k;
        if (Math.Abs(target - v) < 0.05f || float.IsNaN(v)) v = target;
        return v;
    }
    static int Px(float v) { return (int)Math.Round(v, MidpointRounding.AwayFromZero); }
    // One step; true when the whole-pixel offset changed (the overlay must be drawn again).
    public bool Advance(float sx, float sy, bool connected, float lt, float dtMs) {
        var t = Target(Doc, sx, sy, connected, lt, AreaHeight());
        int sm = Doc == null ? 50 : Doc.PadSmooth;
        X = Ease(X, t.X, dtMs, sm); Y = Ease(Y, t.Y, dtMs, sm);
        int ix = Px(X), iy = Px(Y);
        if (ix == PixelX && iy == PixelY) return false;
        PixelX = ix; PixelY = iy; return true;
    }
    public bool AtRest { get { return X == 0 && Y == 0 && PixelX == 0 && PixelY == 0; } }
    public void SetDoc(CrossDoc d) { Doc = d; Start(); }
    // The timer and the overlay belong to the overlay thread: calls from PowerShell hop there (OverlayHost.cs).
    public void Start() {
        if (OverlayThread.Hop(delegate { Start(); })) return;
        last = 0; lastQpc = 0;
        bool want = Overlay != null && !Overlay.IsDisposed && Overlay.Visible && ((Doc != null && Doc.Pad) || !AtRest);
        if (want) { if (!tm.Enabled && pacer == null) { tm.Interval = 16; tm.Start(); } } else { tm.Stop(); StopPacer(); }
    }
    public void Stop() {
        if (OverlayThread.Hop(delegate { Stop(); })) return;
        tm.Stop(); StopPacer(); X = Y = 0; PixelX = PixelY = 0; if (Overlay != null && !Overlay.IsDisposed) { Overlay.OffX = 0; Overlay.OffY = 0; }
    }
    public void Tick() {
        if (OverlayThread.Hop(delegate { Tick(); })) return;
        try {
            if (Overlay == null || Overlay.IsDisposed || !Overlay.Visible) { Stop(); return; }
            int now = Environment.TickCount;
            float dt = last == 0 ? 16f : Math.Max(1f, Math.Min(100f, unchecked(now - last))); last = now;
            bool fluid = Doc != null && Doc.PadFluid;
            long qpc = System.Diagnostics.Stopwatch.GetTimestamp();
            if (fluid) dt = StepMs(lastQpc, qpc, System.Diagnostics.Stopwatch.Frequency);   // TickCount moves in 15.6 ms jumps
            lastQpc = qpc;
            float sx = 0, sy = 0, lt = 0; bool ok;
            if (ManualInput) { ok = InConnected; sx = InX; sy = InY; lt = InLT; }
            else { float lx, ly, rt; ok = PadScan.ReadAll(out lx, out ly, out sx, out sy, out lt, out rt); if (ok) DriftFix.Apply(sx, sy, -1, out sx, out sy); }   // drift counter (Controller > Drift fix)
            if (Advance(sx, sy, ok, lt, dt) || Overlay.OffX != PixelX || Overlay.OffY != PixelY) {
                Overlay.OffX = PixelX; Overlay.OffY = PixelY; Overlay.Render(); Renders++;
            }
            bool follow = Doc != null && Doc.Pad;
            if (!follow && AtRest) { tm.Stop(); StopPacer(); return; }
            // off centre on the overlay thread: one step per frame; at rest: the cheap timer only
            if (fluid && !AtRest && OverlayThread.IsOverlay) { tm.Stop(); StartPacer(); return; }
            bool wasPacing = pacer != null; StopPacer();
            int want = (ok || !AtRest) ? 16 : 250;
            if (tm.Interval != want) tm.Interval = want;   // setting it on a running timer restarts it: only when it changes
            if (wasPacing && !tm.Enabled) tm.Start();   // back from the frame pacer
        } catch (Exception ex) { LastError = ex.Message; }
    }
    public void Dispose() { if (OverlayThread.Hop(delegate { Dispose(); })) return; StopPacer(); tm.Dispose(); }
}

// Weapon keys -> crosshair: watches ONLY the 5 slot keys (GetAsyncKeyState, press edges, nothing recorded) while the
// overlay is visible; a press raises Pressed with Slot = 0..4. Its timer stops by itself when the overlay goes away.
public class CrossSlots : IDisposable {
    [DllImport("user32.dll")] static extern short GetAsyncKeyState(int vk);
    public CrossOverlay Overlay; public int[] Vk = new int[5]; public bool On;
    public int Slot = -1; public event EventHandler Pressed;
    // Tests: fake key state (vk -> down).
    public Func<int, bool> FakeDown;
    readonly bool[] was = new bool[5]; Timer tm = new Timer();
    public CrossSlots(CrossOverlay o) { Overlay = o; tm.Interval = 30; tm.Tick += delegate { try { Tick(); } catch (Exception) { tm.Stop(); } }; }
    public bool Running { get { return tm.Enabled; } }
    bool Any() { foreach (int v in Vk) if (v > 0) return true; return false; }
    public void Update() {
        if (OverlayThread.Hop(delegate { Update(); })) return;
        bool want = On && Any() && Overlay != null && !Overlay.IsDisposed && Overlay.Visible;
        if (want) { if (!tm.Enabled) { for (int i = 0; i < 5; i++) was[i] = Down(Vk[i]); tm.Start(); } } else tm.Stop();
    }
    bool Down(int vk) { if (vk <= 0) return false; if (FakeDown != null) return FakeDown(vk); return (GetAsyncKeyState(vk) & 0x8000) != 0; }
    // One look at the keys; returns the slot pressed now (first new press), or -1.
    public int Tick() {
        if (!OverlayThread.IsOverlay && OverlayThread.Running) { int rr = -1; OverlayThread.Invoke(delegate { rr = Tick(); }); return rr; }
        if (FakeDown == null && (Overlay == null || Overlay.IsDisposed || !Overlay.Visible || !On)) { tm.Stop(); return -1; }
        int hit = -1;
        for (int i = 0; i < 5; i++) { bool d = Down(Vk[i]); if (d && !was[i] && hit < 0) hit = i; was[i] = d; }
        if (hit >= 0) { Slot = hit; OverlayThread.Raise(Pressed, this); }   // PowerShell handlers run on the main thread
        return hit;
    }
    public void Dispose() { if (OverlayThread.Hop(delegate { Dispose(); })) return; tm.Dispose(); }
}

// Where the crosshair's centre is: the game's own render area (its window client area, in physical pixels) or the
// monitor. The pure choice (Pick) is separate from the Windows calls so it can be tested with fake rectangles.
public static class CrossPlace {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
    [StructLayout(LayoutKind.Sequential)] struct POINT { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)] struct MONITORINFO { public int Size; public RECT Monitor, Work; public uint Flags; }
    delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr l);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsWindow(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint cmd);
    [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] static extern bool ClientToScreen(IntPtr h, ref POINT p);
    [DllImport("user32.dll")] static extern IntPtr MonitorFromWindow(IntPtr h, uint flags);
    [DllImport("user32.dll")] static extern IntPtr MonitorFromPoint(POINT p, uint flags);
    [DllImport("user32.dll")] static extern bool GetMonitorInfo(IntPtr m, ref MONITORINFO mi);

    // Smallest game area trusted as the game picture (a launcher splash or a minimised window is not).
    public const int MinW = 320, MinH = 200;
    public static bool Valid(Rectangle game, Rectangle monitor) {
        if (game.Width < MinW || game.Height < MinH) return false;
        if (monitor.Width > 0 && !game.IntersectsWith(monitor)) return false;
        return true;
    }
    // mode 0 = game window when one is found (else the monitor), 1 = the monitor. source: "game" | "screen".
    // The monitor is its FULL bounds (never the working area: the taskbar does not move the centre).
    public static Rectangle Pick(int mode, Rectangle game, Rectangle monitor, out string source) {
        if (mode == 0 && Valid(game, monitor)) { source = "game"; return game; }
        source = "screen"; return monitor;
    }
    // The exact centre (x.0 = between two pixels on an even size, x.5 = on the middle pixel of an odd size).
    public static PointF Centre(Rectangle r) { return new PointF(r.X + r.Width / 2f, r.Y + r.Height / 2f); }
    // The pixel(s) at the centre: one for an odd size, the two middle ones for an even size (first = left / top).
    public static Point CentrePixel(Rectangle r) { return new Point(r.X + (r.Width - 1) / 2, r.Y + (r.Height - 1) / 2); }
    // Logical (DPI-scaled) rectangle -> physical pixels, for a process that is not DPI aware (scale = dpi / 96).
    public static Rectangle ToPhysical(Rectangle logical, float scale) {
        if (scale <= 0) scale = 1;
        int x = (int)Math.Round(logical.X * scale), y = (int)Math.Round(logical.Y * scale);
        int r = (int)Math.Round(logical.Right * scale), b = (int)Math.Round(logical.Bottom * scale);
        return Rectangle.FromLTRB(x, y, r, b);
    }

    static Rectangle R(RECT r) { return Rectangle.FromLTRB(r.L, r.T, r.R, r.B); }
    public static Rectangle MonitorOf(IntPtr m) {
        var mi = new MONITORINFO(); mi.Size = Marshal.SizeOf(typeof(MONITORINFO));
        try { if (m != IntPtr.Zero && GetMonitorInfo(m, ref mi)) return R(mi.Monitor); } catch (Exception) { }
        return Rectangle.Empty;
    }
    public static Rectangle PrimaryMonitor() { try { return MonitorOf(MonitorFromPoint(new POINT(), 1)); } catch (Exception) { return Rectangle.Empty; } }
    // Cached game window: the process list is read again only every 3 s or when the window is gone.
    static IntPtr lastWnd; static int lastLook;
    public static int ProcessLooks;
    // The game's main window: the largest visible, not minimised, top-level (unowned) window of one of these processes.
    public static bool FindGame(string[] procNames, out Rectangle client, out Rectangle monitor) {
        client = Rectangle.Empty; monitor = Rectangle.Empty;
        try {
            IntPtr h = lastWnd;
            if (h == IntPtr.Zero || !IsWindow(h) || !IsWindowVisible(h)) {
                h = IntPtr.Zero; lastWnd = IntPtr.Zero;
                int now = Environment.TickCount;
                if (lastLook != 0 && unchecked(now - lastLook) < 3000 && unchecked(now - lastLook) >= 0) return false;
                lastLook = now; ProcessLooks++;
                var pids = new HashSet<uint>();
                if (procNames != null) foreach (var n in procNames) {
                    if (string.IsNullOrEmpty(n)) continue;
                    string nm = n.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) ? n.Substring(0, n.Length - 4) : n;
                    foreach (var p in System.Diagnostics.Process.GetProcessesByName(nm)) { try { pids.Add((uint)p.Id); } catch (Exception) { } finally { p.Dispose(); } }
                }
                if (pids.Count == 0) return false;
                long best = 0; IntPtr found = IntPtr.Zero;
                EnumWindows((w, l) => {
                    uint pid; GetWindowThreadProcessId(w, out pid);
                    if (!pids.Contains(pid) || !IsWindowVisible(w) || IsIconic(w) || GetWindow(w, 4) != IntPtr.Zero) return true;
                    RECT rc; if (!GetClientRect(w, out rc)) return true;
                    long a = (long)(rc.R - rc.L) * (rc.B - rc.T);
                    if (a > best) { best = a; found = w; }
                    return true;
                }, IntPtr.Zero);
                h = found; lastWnd = h;
                if (h == IntPtr.Zero) return false;
            }
            if (IsIconic(h)) return false;
            RECT c; if (!GetClientRect(h, out c)) return false;
            var pt = new POINT(); if (!ClientToScreen(h, ref pt)) return false;
            client = new Rectangle(pt.X, pt.Y, c.R - c.L, c.B - c.T);
            monitor = MonitorOf(MonitorFromWindow(h, 2));
            return client.Width > 0 && client.Height > 0;
        } catch (Exception) { lastWnd = IntPtr.Zero; return false; }
    }
}

// Global key / button state (up or down right now). Movement keys = the keys at the W, A, S, D positions of the
// player's own keyboard layout (Z Q S D on AZERTY).
public static class CrossInput {
    [DllImport("user32.dll")] static extern short GetAsyncKeyState(int vk);
    [DllImport("user32.dll")] static extern uint MapVirtualKey(uint code, uint type);
    [DllImport("user32.dll")] static extern int GetSystemMetrics(int i);
    static int[] moveVk; static int mapAt;
    static bool Down(int vk) { return vk > 0 && (GetAsyncKeyState(vk) & 0x8000) != 0; }
    public static bool UsePad = true;
    public static void Read(out bool move, out bool shoot, out bool aim) {
        int now = Environment.TickCount;
        if (moveVk == null || now - mapAt > 2000 || now - mapAt < 0) {
            uint[] sc = { 0x11, 0x1E, 0x1F, 0x20 };   // W A S D positions
            var vk = new int[sc.Length];
            for (int i = 0; i < sc.Length; i++) vk[i] = (int)MapVirtualKey(sc[i], 1);
            moveVk = vk; mapAt = now;
        }
        move = false; foreach (int k in moveVk) if (Down(k)) { move = true; break; }
        bool l = Down(0x01), r = Down(0x02);
        if (GetSystemMetrics(23) != 0) { bool t = l; l = r; r = t; }   // swapped buttons: logical left is the right one
        shoot = l; aim = r;
        float lx, ly, lt, rt;
        if (UsePad && CrossPad.Read(out lx, out ly, out lt, out rt)) {
            if (lx * lx + ly * ly > 0.35f * 0.35f) move = true;
            if (rt > 0.5f) shoot = true;
            if (lt > 0.5f) aim = true;
        }
    }
}

// Drives the in-game overlay: reaction and GIF frames. The timer only runs while the overlay is visible and something
// can change (a reaction or an animated picture); otherwise it is stopped (no idle cost).
public class CrossLive : IDisposable {
    public CrossOverlay Overlay; public CrossDoc Base = new CrossDoc();
    public readonly CrossReactor Reactor = new CrossReactor();
    // Tests: feed the input instead of reading it.
    public bool ManualInput, InMove, InShoot, InAim;
    Timer tm = new Timer(); string lastSig; int lastTick;
    public int Renders; public string LastError = "";
    // A failing frame (bad picture, disposed overlay) stops this timer and is remembered; it never reaches the window.
    public CrossLive(CrossOverlay o) { Overlay = o; tm.Tick += delegate { try { Update(false); } catch (Exception ex) { LastError = ex.Message; tm.Stop(); } }; }
    public bool Running { get { return tm.Enabled; } }
    public void SetDoc(CrossDoc d) { Base = d ?? new CrossDoc(); Update(true); }   // (Update hops)
    public void Wake() { lastTick = 0; Update(true); }
    public void Stop() { if (OverlayThread.Hop(delegate { Stop(); })) return; tm.Stop(); Reactor.Reset(); }
    public void Update(bool force) {
        if (OverlayThread.Hop(delegate { Update(force); })) return;
        if (Overlay == null || Overlay.IsDisposed) { tm.Stop(); return; }
        bool react = CrossReact.On(Base);
        int now = Environment.TickCount;
        float dt = lastTick == 0 ? 16f : Math.Max(1f, Math.Min(100f, now - lastTick)); lastTick = now;
        bool m = false, s = false, a = false;
        if (react && Overlay.Visible) { if (ManualInput) { m = InMove; s = InShoot; a = InAim; } else CrossInput.Read(out m, out s, out a); }
        if (react) Reactor.Step(Base, m, s, a, dt); else Reactor.Reset();
        var doc = CrossReact.Apply(Base, Reactor.Level);
        string sig = CrossReact.Signature(doc) + "|" + CrossReact.FrameSig(doc);
        if (force || sig != lastSig) { lastSig = sig; Overlay.Doc = doc; if (Overlay.Visible) { Overlay.Render(); Renders++; } }
        if (!Overlay.Visible) { tm.Stop(); Reactor.Reset(); return; }
        int next = int.MaxValue;
        if (react) next = (Reactor.Level > 0 || m || s || a) ? Th.FrameMs + 1 : 33;
        next = Math.Min(next, CrossReact.NextFrame(doc));
        if (next == int.MaxValue) { tm.Stop(); return; }
        tm.Interval = Math.Max(10, Math.Min(1000, next)); tm.Start();
    }
    public void Dispose() { if (OverlayThread.Hop(delegate { Dispose(); })) return; tm.Dispose(); }
}
