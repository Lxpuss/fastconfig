// One shared animation clock for every UI animation (docs\looks\animations.html / animations-2.html).
// Why: a WinForms timer is a WM_TIMER on a 15.6 ms grid (15 or 31 ms steps, delivered last, after every other message),
// and per-frame "approach" steps made the speed depend on those steps. Here one background thread per UI thread waits for
// the compositor (DwmFlush), posts one frame, the UI thread runs every running animation and paints at once. Everything is
// time based. Nothing running = the thread sleeps (no CPU).
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

// Same surface as System.Windows.Forms.Timer (Interval, Tick, Start, Stop, Enabled), paced by the display.
// Interval above 20 ms is respected (low effects mode); anything lower means "every frame".
public sealed class FrameTimer : IDisposable {
    public int Interval = 100;
    public event EventHandler Tick;
    bool on, disposed; double last = -1; FrameClock clock;
    public bool Enabled { get { return on; } set { if (value) Start(); else Stop(); } }
    public void Start() { if (on || disposed) return; on = true; last = -1; clock = FrameClock.Current; clock.Add(this); }
    public void Stop() { if (!on) return; on = false; clock.Remove(this); }
    public void Dispose() { Stop(); disposed = true; }
    internal void Fire(double now) {
        if (!on) return;
        if (last >= 0 && Interval > 20 && now - last < Interval - 5) return;
        FrameClock.SetStep(last < 0 ? 15.6f : (float)Math.Min(50.0, now - last));
        last = now;
        FrameClock.Mine = this;
        try { if (Tick != null) Tick(this, EventArgs.Empty); } catch (Exception) { Stop(); }
        finally { FrameClock.SetStep(0f); FrameClock.Mine = null; }
    }
}

public sealed class FrameClock : NativeWindow {
    [DllImport("dwmapi.dll")] static extern int DwmFlush();
    [DllImport("winmm.dll")] static extern uint timeBeginPeriod(uint ms);
    [DllImport("winmm.dll")] static extern uint timeEndPeriod(uint ms);
    [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h, int msg, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] static extern bool RedrawWindow(IntPtr h, IntPtr rect, IntPtr rgn, uint flags);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumThreadWindows(uint thread, EnumProc f, IntPtr l);
    [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
    const int WM_FRAME = 0x8000 + 0x3A1;

    [ThreadStatic] static FrameClock current;
    [ThreadStatic] static float step;
    [ThreadStatic] public static FrameTimer Mine;   // the timer whose Tick is running now
    public static float StepMs { get { return step > 0f ? step : 15.6f; } }
    internal static void SetStep(float ms) { step = ms; }
    static readonly Stopwatch sw = Stopwatch.StartNew();
    public static double Now { get { return sw.Elapsed.TotalMilliseconds; } }
    public static FrameClock Current { get { return current ?? (current = new FrameClock()); } }

    readonly List<FrameTimer> list = new List<FrameTimer>();
    readonly AutoResetEvent wake = new AutoResetEvent(false);
    volatile int count; volatile bool pending;
    Thread pump; readonly EnumProc paint;

    FrameClock() {
        CreateHandle(new CreateParams());
        paint = delegate(IntPtr h, IntPtr l) { if (IsWindowVisible(h)) RedrawWindow(h, IntPtr.Zero, IntPtr.Zero, 0x100u | 0x80u); return true; };   // UPDATENOW | ALLCHILDREN
    }
    internal void Add(FrameTimer t) {
        if (!list.Contains(t)) list.Add(t);
        count = list.Count;
        if (pump == null) { pump = new Thread(Pump); pump.IsBackground = true; pump.Priority = ThreadPriority.AboveNormal; pump.Name = "FrameClock"; pump.Start(); }
        wake.Set();
    }
    internal void Remove(FrameTimer t) { list.Remove(t); count = list.Count; }
    public int Running { get { return list.Count; } }

    void Pump() {
        IntPtr h = Handle; bool fine = false; double posted = 0;
        while (true) {
            if (count == 0) { if (fine) { timeEndPeriod(1); fine = false; } wake.WaitOne(); continue; }
            if (!fine) { timeBeginPeriod(1); fine = true; }
            // the UI thread still has the last frame (busy): never queue a second one
            if (pending && Now - posted < 1000) { wake.WaitOne(8); continue; }
            try { if (DwmFlush() != 0) Thread.Sleep(8); } catch (Exception) { Thread.Sleep(8); }
            while (Now - posted < 6.0) Thread.Sleep(1);   // no compositor wait: at most ~160 frames a second
            posted = Now; pending = true;
            if (!PostMessage(h, WM_FRAME, IntPtr.Zero, IntPtr.Zero)) { pending = false; Thread.Sleep(100); }
        }
    }
    protected override void WndProc(ref Message m) {
        if (m.Msg != WM_FRAME) { base.WndProc(ref m); return; }
        try { Frame(); } finally { pending = false; wake.Set(); }
    }
    void Frame() {
        if (list.Count == 0) return;
        double now = Now;
        FrameTimer[] a = list.ToArray();
        for (int i = 0; i < a.Length; i++) a[i].Fire(now);
        EnumThreadWindows(GetCurrentThreadId(), paint, IntPtr.Zero);   // paint this frame now, not after the next ones
        if (measuring) Note(now);
    }

    // Measurement (tests): the gaps between frames and the time each frame took, UI thread of the caller.
    bool measuring; double prev; readonly List<double> gaps = new List<double>(), cost = new List<double>();
    void Note(double start) { if (prev > 0) gaps.Add(start - prev); prev = start; cost.Add(Now - start); }
    public void Measure() { gaps.Clear(); cost.Clear(); prev = 0; measuring = true; }
    public string Report() {
        measuring = false;
        return "frames=" + cost.Count + " gap " + Stat(gaps) + " work " + Stat(cost);
    }
    static string Stat(List<double> v) {
        if (v.Count == 0) return "none";
        var s = new List<double>(v); s.Sort(); double sum = 0; foreach (var x in s) sum += x;
        var c = System.Globalization.CultureInfo.InvariantCulture;
        return "avg=" + (sum / s.Count).ToString("0.0", c) + " p95=" + s[(int)((s.Count - 1) * 0.95)].ToString("0.0", c) + " max=" + s[s.Count - 1].ToString("0.0", c) + " ms";
    }
}

// The switch knob of animations.html: 260 ms from where it is to the new side, with the small overshoot (v may pass 0..1:
// colours must clamp it). Step() returns false once it has arrived.
public struct Knob {
    Tween w; float from, to; bool on;
    public bool Step(ref float v, bool chk) {
        float t = chk ? 1f : 0f;
        if (Th.LowFx) { v = t; on = false; return false; }
        if (!on || to != t) {
            if (Math.Abs(v - t) < 0.001f) { v = t; on = false; return false; }
            from = v; to = t; on = true; w.Start(260f);
        }
        float p = w.P;
        v = from + (to - from) * Ease.Back(p);
        if (p >= 1f) { v = to; on = false; return false; }
        return true;
    }
}

// Demo 4: a selection block that slides (with a small overshoot) to the new choice. Call To() while painting.
public class Slider2 {
    readonly System.Windows.Forms.Control host; FrameTimer tm; Tween w; int at = -1; System.Drawing.RectangleF from, now;
    public Slider2(System.Windows.Forms.Control c) { host = c; }
    public System.Drawing.RectangleF To(int index, System.Drawing.RectangleF r) {
        if (index != at) {
            if (at >= 0 && now.Width > 0 && HeroPanel.AnimationsOn && host.IsHandleCreated && host.Visible) {
                if (tm == null) { tm = new FrameTimer(); tm.Interval = 15; tm.Tick += delegate { if (!w.Running) tm.Stop(); host.Invalidate(); }; host.Disposed += delegate { tm.Dispose(); }; }
                from = now; w.Start(320f); tm.Start();
            }
            at = index;
        }
        if (tm == null || !tm.Enabled) return now = r;
        float p = Ease.Bez(0.5f, 1.4f, 0.4f, 1f, w.P);
        return now = new System.Drawing.RectangleF(from.X + (r.X - from.X) * p, from.Y + (r.Y - from.Y) * p, from.Width + (r.Width - from.Width) * p, r.Height);
    }
}

// Easing: CSS cubic-bezier curves, so the app moves exactly like the approved pages.
public static class Ease {
    public static float Clamp(float x) { return x < 0f ? 0f : (x > 1f ? 1f : x); }
    public static float Bez(float x1, float y1, float x2, float y2, float x) {
        if (x <= 0f) return 0f; if (x >= 1f) return 1f;
        float lo = 0f, hi = 1f, t = x;
        for (int i = 0; i < 20; i++) { t = (lo + hi) / 2f; float u = 1f - t; if (3f * u * u * t * x1 + 3f * u * t * t * x2 + t * t * t < x) lo = t; else hi = t; }
        float v = 1f - t; return 3f * v * v * t * y1 + 3f * v * t * t * y2 + t * t * t;
    }
    public static float Sweep(float x) { return Bez(0.7f, 0f, 0.2f, 1f, x); }     // the Activate block
    public static float Out(float x) { return Bez(0.2f, 0.9f, 0.2f, 1f, x); }     // things sliding in
    public static float Pop(float x) { return Bez(0.3f, 1.8f, 0.5f, 1f, x); }     // overshoots: tiles, badges
    public static float Back(float x) { return Bez(0.3f, 1.6f, 0.5f, 1f, x); }    // the switch knob
}

// One timed run. The clock starts at the first frame that reads it, so work done between Start() and the first frame
// (a page being built) never eats the beginning of the animation.
public struct Tween {
    double t0; bool on; float dur, delay;
    public void Start(float ms) { Start(ms, 0f); }
    public void Start(float ms, float delayMs) { dur = ms; delay = delayMs; t0 = -1; on = true; }
    public void Stop() { on = false; }
    // (also starts the clock: a control that is never painted, on a page not on screen, must still let its timer stop)
    public bool Running { get { if (!on) return false; if (t0 < 0) t0 = FrameClock.Now - 1.0; return FrameClock.Now - t0 < dur + delay; } }
    // raw progress 0..1 (1 when never started)
    public float P {
        get {
            if (!on) return 1f;
            if (t0 < 0) t0 = FrameClock.Now - 1.0;
            float p = Ease.Clamp((float)(FrameClock.Now - t0 - delay) / dur);
            if (p >= 1f) on = false;
            return p;
        }
    }
    public float Ms { get { if (!on) return 1e6f; if (t0 < 0) t0 = FrameClock.Now - 1.0; float m = (float)(FrameClock.Now - t0); if (m >= dur + delay) on = false; return m; } }
}
