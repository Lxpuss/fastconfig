// Streamer mode: hides FastConfig's own overlay windows (performance monitor, quick menu, session overlays...)
// from screen capture (OBS, Discord, Game Bar) with SetWindowDisplayAffinity(WDA_EXCLUDEFROMCAPTURE).
// The crosshair, input overlays and Decor items can stay visible on stream. The main window and its dialogs are never hidden.
// Needs Windows 10 2004+; on older systems every call fails silently and nothing changes.
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public static class CaptureGuard {
    [DllImport("user32.dll")] static extern bool SetWindowDisplayAffinity(IntPtr h, uint affinity);
    [DllImport("user32.dll")] static extern bool GetWindowDisplayAffinity(IntPtr h, out uint affinity);
    [DllImport("user32.dll")] static extern IntPtr SetWinEventHook(uint min, uint max, IntPtr mod, WinEventProc proc, uint pid, uint tid, uint flags);
    [DllImport("user32.dll")] static extern bool UnhookWinEvent(IntPtr hook);
    delegate void WinEventProc(IntPtr hook, uint ev, IntPtr hwnd, int obj, int child, uint thread, uint time);

    public const uint ExcludeFromCapture = 0x11, NoAffinity = 0;
    const uint EventObjectShow = 0x8002;

    static bool enabled, streamOverlays = true;
    static Form main;
    static IntPtr hook = IntPtr.Zero;
    static WinEventProc proc;          // kept alive: the hook calls it from native code
    static Timer sweep;
    static readonly Dictionary<IntPtr, uint> applied = new Dictionary<IntPtr, uint>();
    static readonly object gate = new object();   // Guard / Sync run on the main thread AND on the overlay thread (OverlayThread.Guard)
    static readonly List<WeakReference> seen = new List<WeakReference>();   // forms guarded once (OpenForms can miss some)

    public static bool Enabled { get { return enabled; } }
    public static bool StreamOverlaysVisible { get { return streamOverlays; } }

    // Per-module choice (settings.streamShow, WP6): the module ids that stay visible on stream. null = the single
    // "overlays on stream" rule below. A module that is not in the list is hidden from capture.
    static HashSet<string> shown = null;
    public static void SetShown(string[] ids) {
        if (ids == null) { shown = null; return; }
        var h = new HashSet<string>(StringComparer.Ordinal);
        foreach (string i in ids) if (!string.IsNullOrEmpty(i)) h.Add(i);
        shown = h;
    }
    public static string KindOf(Form f) {
        if (f is CrossOverlay) return "crosshair";
        if (f is InputOverlayWindow) return "overlays";
        if (f is DecorWindow) return "decor";
        if (f is PerfOverlay) return "stats";
        if (f is NpWindow) return "nowplaying";
        if (f.GetType().Name == "MicWindow") return "mic";   // src\v2\ui\MicOverlay.cs: not in the V1 build
        return null;
    }

    public static void Configure(bool on, bool showStreamOverlays, Form mainWindow) {
        enabled = on; streamOverlays = showStreamOverlays; main = mainWindow;
        if (on) Start();
        Sync();
        if (!on) Stop();
    }

    // Overlays that are meant to be seen by viewers.
    public static bool IsStreamOverlay(Form f) { return f is CrossOverlay || f is InputOverlayWindow || f is DecorWindow; }   // Decor follows "Show overlays on stream" too

    public static bool ShouldHide(Form f) {
        if (!enabled || f == null || f == main) return false;
        if (shown != null) { string k = KindOf(f); if (k != null) return !shown.Contains(k); }
        if (IsStreamOverlay(f)) return !streamOverlays;
        if (f.GetType() == typeof(Form)) return false;          // plain dialogs follow the main window
        if (main != null && f.Owner == main) return false;     // so do windows owned by it
        return true;
    }

    public static void Guard(Form f) {
        try {
            if (f == null || f.IsDisposed || !f.IsHandleCreated) return;
            if (OverlayThread.Running && !OverlayThread.IsOverlay && f.InvokeRequired) return;   // a window of the overlay thread: that thread sets its own (GuardAll)
            Track(f);
            IntPtr h = f.Handle;
            uint want = ShouldHide(f) ? ExcludeFromCapture : NoAffinity;
            // compare with the REAL affinity: windows of the overlay thread are also set by that thread (its own cache), so a cached value
            // here could be stale (the streamer mode switched off would leave them hidden)
            if (Query(h) == want) { lock (gate) applied[h] = want; return; }
            Set(h, want);
            lock (gate) applied[h] = want;                      // even on failure: never retry in a loop
        } catch (Exception) { }
    }

    public static void Sync() {
        var forms = new List<Form>();
        try { foreach (Form f in Application.OpenForms) forms.Add(f); } catch (Exception) { }
        WeakReference[] snap;
        lock (gate) { seen.RemoveAll(delegate(WeakReference w) { Form x = w.Target as Form; return x == null || x.IsDisposed; }); snap = seen.ToArray(); }
        foreach (WeakReference w in snap) { Form x = w.Target as Form; if (x != null && !forms.Contains(x)) forms.Add(x); }
        var live = new HashSet<IntPtr>();
        foreach (Form f in forms) {
            try { if (!f.IsDisposed && f.IsHandleCreated) { live.Add(f.Handle); Guard(f); } } catch (Exception) { }
        }
        OverlayThread.GuardAll();
        var gone = new List<IntPtr>();
        lock (gate) { foreach (IntPtr h in applied.Keys) if (!live.Contains(h)) gone.Add(h); foreach (IntPtr h in gone) applied.Remove(h); }
    }

    static void Track(Form f) {
        lock (gate) {
            foreach (WeakReference w in seen) if (w.Target == f) return;
            seen.Add(new WeakReference(f));
        }
    }

    public static bool Set(IntPtr h, uint affinity) {
        try { return SetWindowDisplayAffinity(h, affinity); } catch (Exception) { return false; }
    }
    public static uint Query(IntPtr h) {
        uint a = 0;
        try { GetWindowDisplayAffinity(h, out a); } catch (Exception) { }
        return a;
    }

    static void Start() {
        if (sweep == null) { sweep = new Timer(); sweep.Interval = 500; sweep.Tick += delegate { Sync(); }; }
        sweep.Start();
        if (hook != IntPtr.Zero) return;
        try {
            proc = OnShow;
            hook = SetWinEventHook(EventObjectShow, EventObjectShow, IntPtr.Zero, proc, (uint)System.Diagnostics.Process.GetCurrentProcess().Id, 0, 0);
        } catch (Exception) { hook = IntPtr.Zero; }
    }
    static void Stop() {
        if (sweep != null) sweep.Stop();
        if (hook != IntPtr.Zero) { try { UnhookWinEvent(hook); } catch (Exception) { } hook = IntPtr.Zero; }
    }
    // A window of this process was just shown: guard it right away instead of waiting for the sweep.
    static void OnShow(IntPtr hk, uint ev, IntPtr hwnd, int obj, int child, uint thread, uint time) {
        if (obj != 0 || hwnd == IntPtr.Zero) return;
        try { Guard(Control.FromHandle(hwnd) as Form); } catch (Exception) { }
    }
}
