// The overlay UI thread.
// Every overlay window (crosshair, input overlays, stats, Decor, Now playing, session) lives on ONE dedicated STA thread
// with its own message loop, so a stall of the main window thread (PowerShell, a page build, a slow tick) can no longer
// freeze them, and an overlay that is busy can no longer freeze the main window.
//   OverlayThread  the thread + its message loop. Invoke (run there and wait, with a time limit), Post (run there, do not
//                  wait), Hop (run the rest of a method there when it was called from another thread), ToMain / Raise
//                  (run something on the main thread: PowerShell scriptblocks must NEVER run on the overlay thread).
//   OverlayForm    base of the overlay windows: creating the handle, showing, hiding and disposing are marshalled to the
//                  overlay thread, so PowerShell can keep calling Show() / Hide() / Close() on them like before.
// Rules for the code on the overlay thread: never wait for the main thread (no Invoke / SendMessage to it), never call a
// PowerShell scriptblock (raise events with OverlayThread.Raise), keep the work per tick small.
// Streamer mode (CaptureGuard): the overlay thread sets the display affinity of its own windows itself (Guard, re-checked
// every 250 ms), so a window shown while the main thread is blocked is still hidden from capture. Default = no affinity.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.ExceptionServices;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;
using Timer = System.Windows.Forms.Timer;

public static class OverlayThread {
    static Thread th; static Control sync; static readonly object gate = new object();
    static readonly ManualResetEvent ready = new ManualResetEvent(false);
    [ThreadStatic] static bool onOver;
    [ThreadStatic] static Job current;
    static readonly Stopwatch sw = Stopwatch.StartNew();
    public static SynchronizationContext MainContext;      // the main window thread (WinForms context): where PowerShell callbacks go
    public static volatile string Where = "";              // what the overlay thread is doing (for the stall logger)
    public static long Jobs, Timeouts, Posted;
    public static double LongestJobMs;
    public static int InvokeLimitMs = 5000;                // the main thread never waits longer than this for the overlay thread

    // True on the overlay thread.
    public static bool IsOverlay { get { return onOver; } }
    public static bool Running { get { return th != null && th.IsAlive; } }
    public static int ThreadId { get { return th == null ? 0 : th.ManagedThreadId; } }

    class Job {
        public Action A; public ManualResetEventSlim Done = new ManualResetEventSlim(false);
        public Exception Err; public List<Action> Events = new List<Action>(); public bool Abandoned; public readonly object Lock = new object();
    }

    // Call on the main thread (UiWatch.Start does): remembers where PowerShell callbacks must run.
    public static void CaptureMain() {
        if (MainContext != null || onOver) return;
        SynchronizationContext c = SynchronizationContext.Current;
        if (!(c is WindowsFormsSynchronizationContext)) { try { c = new WindowsFormsSynchronizationContext(); } catch (Exception) { c = null; } }
        MainContext = c;
    }

    static void EnsureStarted() {
        if (th != null) { if (!ready.WaitOne(0)) ready.WaitOne(5000); return; }
        lock (gate) {
            if (th == null) {
                CaptureMain();
                th = new Thread(Run); th.IsBackground = true; th.Name = "OverlayUI";
                th.SetApartmentState(ApartmentState.STA);
                th.Start();
            }
        }
        ready.WaitOne(5000);
    }
    static void Run() {
        onOver = true;
        try { Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException, true); } catch (Exception) { }
        try {
            sync = new Control(); IntPtr h = sync.Handle;   // the handle (and so the queue) belongs to this thread
            ready.Set();
            Application.Run(new ApplicationContext());
        } catch (Exception e) { UiWatch.Log("ERROR", "Overlay thread died: " + e.GetType().Name + ": " + e.Message); ready.Set(); }
    }

    static void Exec(Job j) {
        long t0 = sw.ElapsedTicks;
        current = j;
        try { j.A(); } catch (Exception e) { j.Err = e; }
        finally {
            current = null;
            double ms = (sw.ElapsedTicks - t0) * 1000.0 / Stopwatch.Frequency;
            Jobs++; if (ms > LongestJobMs) LongestJobMs = ms;
            lock (j.Lock) {
                if (j.Abandoned) {   // the caller stopped waiting: its events go to the main thread now
                    foreach (Action a in j.Events) ToMain(a);
                    if (j.Err != null) UiWatch.Log("WARN", "Overlay job failed after its caller gave up: " + j.Err.GetType().Name + ": " + j.Err.Message);
                }
                j.Done.Set();
            }
        }
    }

    // Runs a on the overlay thread without waiting (order is kept). On the overlay thread itself: runs it at once.
    public static void Post(Action a) {
        if (onOver) { a(); return; }
        EnsureStarted();
        Posted++;
        try {
            sync.BeginInvoke(new Action(delegate {
                try { a(); } catch (Exception e) { UiWatch.Log("ERROR", "Overlay post failed [" + Where + "]: " + e.GetType().Name + ": " + e.Message); }
            }));
        } catch (Exception e) { UiWatch.Log("ERROR", "Overlay post refused: " + e.Message); }
    }

    // Runs a on the overlay thread and waits for it (at most InvokeLimitMs: a stuck overlay thread never hangs the caller).
    // Exceptions are rethrown to the caller. Events raised with Raise inside a are fired on the CALLER after it returns,
    // so a call made from the main thread behaves like the old single-thread code. false = timed out (a still runs later).
    public static bool Invoke(Action a) { return Invoke(a, InvokeLimitMs); }
    public static bool Invoke(Action a, int limitMs) {
        if (onOver) { a(); return true; }
        EnsureStarted();
        var j = new Job(); j.A = a;
        try { sync.BeginInvoke(new Action(delegate { Exec(j); })); }
        catch (Exception e) { UiWatch.Log("ERROR", "Overlay invoke refused: " + e.Message); return false; }
        if (!j.Done.Wait(limitMs)) {
            lock (j.Lock) {
                if (!j.Done.IsSet) { j.Abandoned = true; Timeouts++; UiWatch.Log("WARN", "Overlay thread did not answer within " + limitMs + " ms (doing [" + Where + "]); the call goes on without waiting"); return false; }
            }
        }
        if (j.Err != null) ExceptionDispatchInfo.Capture(j.Err).Throw();
        foreach (Action e in j.Events) { try { e(); } catch (Exception ex) { UiWatch.Log("ERROR", "Overlay event handler failed: " + ex.Message); } }
        return true;
    }

    // For a public method of an overlay window / helper: "if (OverlayThread.Hop(delegate { Foo(x); })) return;" runs Foo on the
    // overlay thread when called from another one. Before the thread exists nothing can be on it: the call just runs in place.
    public static bool Hop(Action a) {
        if (onOver || th == null) return false;
        Invoke(a);
        return true;
    }
    // Same with a result.
    public static T Hop<T>(Func<T> f, T def) {
        if (onOver || th == null) return f();
        T r = def;
        Invoke(delegate { r = f(); });
        return r;
    }

    // Runs a on the main thread (async). The only place PowerShell scriptblocks may be called from.
    public static void ToMain(Action a) {
        SynchronizationContext c = MainContext;
        if (c == null) { try { a(); } catch (Exception) { } return; }
        c.Post(delegate { try { a(); } catch (Exception e) { UiWatch.Log("ERROR", "Main-thread callback failed: " + e.GetType().Name + ": " + e.Message); } }, null);
    }
    // Raises an event whose handlers may be PowerShell scriptblocks. On the overlay thread the handlers run on the main thread
    // (right after the synchronous call that caused it returns, else posted); elsewhere it is a plain call.
    public static void Raise(EventHandler h, object sender) {
        if (h == null) return;
        if (!onOver) { h(sender, EventArgs.Empty); return; }
        Action a = delegate { h(sender, EventArgs.Empty); };
        Job j = current;
        if (j != null) { lock (j.Lock) { if (!j.Abandoned) { j.Events.Add(a); return; } } }
        ToMain(a);
    }

    // ---- frame log (the soak harness reads it: when did overlay frames happen) ----
    public static bool RecordFrames;
    static readonly double[] ring = new double[8192]; static int ringAt; static long frames;
    public static long Frames { get { return frames; } }
    public static void Frame() {
        frames++;
        if (RecordFrames) { ring[ringAt & 8191] = ColorMode.Clock; ringAt++; }
    }
    public static double[] FrameTimes() {
        int n = Math.Min(ringAt, 8192); var r = new double[n]; int start = ringAt > 8192 ? ringAt : 0;
        for (int i = 0; i < n; i++) r[i] = ring[(start + i) & 8191];
        return r;
    }
    public static void ResetFrames() { ringAt = 0; frames = 0; }

    // ---- streamer mode: the overlay thread sets the display affinity of its windows ----
    static readonly List<WeakReference> guarded = new List<WeakReference>();
    static readonly Dictionary<IntPtr, uint> affinity = new Dictionary<IntPtr, uint>();
    static Timer guardTimer;
    // Call on the overlay thread (OverlayForm does, when the handle is created).
    public static void Guard(Form f) {
        try {
            if (f == null || f.IsDisposed || !f.IsHandleCreated) return;
            bool known = false;
            foreach (WeakReference w in guarded) if (w.Target == f) { known = true; break; }
            if (!known) guarded.Add(new WeakReference(f));
            IntPtr h = f.Handle;
            uint want = CaptureGuard.ShouldHide(f) ? CaptureGuard.ExcludeFromCapture : CaptureGuard.NoAffinity;
            if (CaptureGuard.Query(h) != want) CaptureGuard.Set(h, want);   // the real value, not a cache: other code paths set it too
            affinity[h] = want;
            if (guardTimer == null) { guardTimer = new Timer(); guardTimer.Interval = 250; guardTimer.Tick += delegate { GuardSweep(); if (++sweeps % 4 == 0) RaiseSweep(); }; }
            if (!guardTimer.Enabled) guardTimer.Start();
        } catch (Exception) { }
    }
    // ---- staying on top (about once a second) ----
    // TopMost set once is not enough: the taskbar, Start, Alt+Tab or a full screen game that makes its window topmost again
    // can end up ABOVE an overlay, which then stays hidden until it is switched off and on. An overlay is raised (never
    // activated) only when another program's window covers it; our own topmost windows (quick menu, fade cover) stay above.
    [StructLayout(LayoutKind.Sequential)] struct WinRect { public int L, T, R, B; }
    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint cmd);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out WinRect r);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int attr, out int value, int size);
    static int sweeps; static readonly uint ownPid = (uint)Process.GetCurrentProcess().Id;
    public static long Raises;
    static bool Covered(IntPtr h) {
        WinRect me; if (!GetWindowRect(h, out me)) return false;
        bool other = false; IntPtr w = h;
        for (int i = 0; i < 500; i++) {
            w = GetWindow(w, 3);   // GW_HWNDPREV: the next window above
            if (w == IntPtr.Zero) break;
            if (!IsWindowVisible(w) || IsIconic(w)) continue;
            WinRect r; if (!GetWindowRect(w, out r) || r.L >= me.R || r.R <= me.L || r.T >= me.B || r.B <= me.T) continue;
            int cloaked = 0; try { if (DwmGetWindowAttribute(w, 14, out cloaked, 4) != 0) cloaked = 0; } catch (Exception) { }
            if (cloaked != 0) continue;
            uint pid; GetWindowThreadProcessId(w, out pid);
            if (pid != ownPid) { other = true; continue; }
            bool overlay = false;
            foreach (IntPtr o in affinity.Keys) if (o == w) { overlay = true; break; }
            if (!overlay) return false;
        }
        return other;
    }
    static void RaiseSweep() {
        try {
            foreach (WeakReference w in guarded.ToArray()) {   // registration order, so the overlays keep one order among themselves
                Form f = w.Target as Form;
                if (f == null || f.IsDisposed || !f.IsHandleCreated || !f.Visible || !f.TopMost) continue;
                // HWND_TOPMOST; NOSIZE | NOMOVE | NOACTIVATE | NOOWNERZORDER
                if (Covered(f.Handle)) { SetWindowPos(f.Handle, new IntPtr(-1), 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010 | 0x0200); Raises++; }
            }
        } catch (Exception) { }
    }

    // Any thread: re-evaluate the affinity of every overlay window NOW (streamer mode switched on / off). From the main thread this waits
    // (at most 1.5 s) for the overlay thread, so afterwards every window has the right value.
    public static void GuardAll() {
        if (!Running) return;
        if (onOver) GuardSweep(); else Invoke(delegate { GuardSweep(); }, 1500);
    }
    static void GuardSweep() {
        try {
            var live = new HashSet<IntPtr>();
            guarded.RemoveAll(delegate (WeakReference w) { Form x = w.Target as Form; return x == null || x.IsDisposed || !x.IsHandleCreated; });
            foreach (WeakReference w in guarded.ToArray()) { Form x = w.Target as Form; if (x != null) { live.Add(x.Handle); Guard(x); } }
            var gone = new List<IntPtr>();
            foreach (IntPtr h in affinity.Keys) if (!live.Contains(h)) gone.Add(h);
            foreach (IntPtr h in gone) affinity.Remove(h);
            if (guarded.Count == 0 && guardTimer != null) guardTimer.Stop();
        } catch (Exception) { }
    }
}

// Per-thread animation clock of the overlay windows (the main thread keeps its own OverlayTicker for the page previews).
public static class OverTicker {
    static Timer tm; static readonly List<IOverlayTick> subs = new List<IOverlayTick>(); static double last;
    public static long Beats; public static double LastBeat, LongestGap; public static int Restarts;
    public static int Count { get { return subs.Count; } }
    public static void Add(IOverlayTick t) {
        if (!subs.Contains(t)) subs.Add(t);
        if (tm == null) { tm = new Timer(); tm.Interval = Th.FrameMs; tm.Tick += delegate { Fire(); }; }
        if (!tm.Enabled) { last = ColorMode.Clock; LastBeat = last; tm.Start(); }
    }
    public static void Remove(IOverlayTick t) { subs.Remove(t); if (subs.Count == 0 && tm != null) tm.Stop(); }
    // The main thread's slow tick asks (through OverlayTicker.Watchdog): subscribers but a stopped timer = start it again.
    public static bool Watchdog() {
        if (subs.Count == 0 || (tm != null && tm.Enabled)) return false;
        try { if (tm != null) tm.Dispose(); } catch (Exception) { }
        tm = new Timer(); tm.Interval = Th.FrameMs; tm.Tick += delegate { Fire(); };
        last = ColorMode.Clock; LastBeat = last; tm.Start(); Restarts++;
        return true;
    }
    static void Fire() {
        try {
            OverlayThread.Where = "overlay tick"; /*i18n-ok*/
            double now = ColorMode.Clock;
            if (LastBeat > 0 && now - LastBeat > LongestGap) LongestGap = now - LastBeat;
            LastBeat = now; Beats++;
            if (tm != null && tm.Interval != Th.FrameMs) tm.Interval = Th.FrameMs;
            double dt = Math.Min(0.1, Math.Max(0.001, now - last)); last = now;
            foreach (IOverlayTick s in subs.ToArray()) { try { s.OverlayTick(dt); } catch (Exception) { } }
        } catch (Exception) { }
        finally { OverlayThread.Where = ""; }
    }
}

// Base of every overlay window: the handle is created, shown, hidden and disposed on the overlay thread, whoever calls.
// Test runs (TRYHARD_DATA set, TRYHARD_REAL_DISPLAY not 1): the app's windows are created and "visible" as usual, but
// cloaked by the desktop compositor, so nothing ever appears on the real screen. The real app is never affected.
public static class TestShade {
    [System.Runtime.InteropServices.DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int attr, ref int value, int size);
    public static bool On { get { return !string.IsNullOrEmpty(Environment.GetEnvironmentVariable("TRYHARD_DATA")) && Environment.GetEnvironmentVariable("TRYHARD_REAL_DISPLAY") != "1"; } }
    public static void Cloak(IntPtr h) {
        if (!On) return;
        try { int yes = 1; DwmSetWindowAttribute(h, 13, ref yes, 4); } catch (Exception) { }   // 13 = DWMWA_CLOAK
    }
}

public class OverlayForm : Form {
    // The desktop changed size (Activate stretching it, Back to normal, a game, a monitor) or the work area moved: the window
    // is placed again from its saved per mille spot (which is never rewritten here), so it can never stay off screen.
    System.Windows.Forms.Timer screenTimer;
    protected virtual void ScreenChanged() { }
    void Moved() { try { ScreenChanged(); } catch (Exception) { } }   // a half-built window never takes the overlay thread down
    public void ApplyScreenChange() { if (OverlayThread.Hop(delegate { ApplyScreenChange(); })) return; Moved(); }
    protected override void WndProc(ref Message m) {
        base.WndProc(ref m);
        if (m.Msg != 0x7E && !(m.Msg == 0x1A && m.WParam.ToInt64() == 0x2F)) return;   // WM_DISPLAYCHANGE, WM_SETTINGCHANGE / SPI_SETWORKAREA
        Moved();
        // once more a moment later: Screen and the work area may not be up to date yet when the message arrives
        if (screenTimer == null) { screenTimer = new System.Windows.Forms.Timer(); screenTimer.Interval = 700; screenTimer.Tick += delegate { screenTimer.Stop(); if (!IsDisposed) Moved(); }; }
        screenTimer.Stop(); screenTimer.Start();
    }
    // Create the window on the overlay thread (Handle / Show / CreateControl from PowerShell all end up here).
    protected override void CreateHandle() {
        if (!OverlayThread.IsOverlay) { OverlayThread.Invoke(delegate { CreateHandle(); }); return; }
        base.CreateHandle();
    }
    protected override void SetVisibleCore(bool value) {
        if (!OverlayThread.IsOverlay) { OverlayThread.Invoke(delegate { SetVisibleCore(value); }); return; }
        base.SetVisibleCore(value);
    }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); TestShade.Cloak(Handle); OverlayThread.Guard(this); }   // streamer mode
    // Dispose of a window that has a handle happens on its own thread (its timers belong to that thread too).
    protected override void Dispose(bool disposing) {
        if (disposing && OverlayThread.Hop(delegate { Dispose(true); })) return;
        if (disposing && screenTimer != null) { screenTimer.Dispose(); screenTimer = null; }
        base.Dispose(disposing);
    }
}
