using System;
using System.Collections.Generic;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Windows.Forms;

// The main window's frame (0.9.1): a borderless window that can be resized by its edges and corners, maximised,
// snapped (Win + arrows), put in full screen (F11), and that reports when its place is worth saving.
//   WinPlace       pure helpers (saved place text, fitting a saved place to the screens that exist now, edge hit test)
//   EdgeResizer    message filter: the 5 px edges of the window start a system resize, over any child control
//   SizableForm    the form: thick-frame styles with no visible frame, maximise inside the work area, full screen,
//                  settled-place event
// Nothing here draws anything: the title bar (Controls.cs TitleBar) has the maximise button.

public static class WinPlace {
    public const int DesignW = 1040, DesignH = 700;   // the size every page is laid out for = the smallest window
    public const int Grip = 5;                         // edge strip that starts a resize (px)
    public const int Corner = 12;                      // corner square (px)
    public const int TitleH = 44;
    public const int ButtonsW = 138;                   // minimise + maximise + close at the right of the title bar

    // window hit-test codes (WM_NCLBUTTONDOWN wParam)
    public const int HtLeft = 10, HtRight = 11, HtTop = 12, HtTopLeft = 13, HtTopRight = 14, HtBottom = 15, HtBottomLeft = 16, HtBottomRight = 17;

    // The smallest window on a screen: the design size, or the whole work area when the screen is smaller (the page area then scrolls).
    public static Size MinFor(Rectangle work) {
        return new Size(Math.Min(DesignW, Math.Max(320, work.Width)), Math.Min(DesignH, Math.Max(240, work.Height)));
    }

    // Which edge / corner of window bounds b the point p (screen pixels) is on, 0 = none. The top edge and the top right
    // corner stay out of the title bar's buttons.
    public static int Hit(Point p, Rectangle b, int grip, int corner) {
        if (!b.Contains(p)) return 0;
        int dl = p.X - b.Left, dr = b.Right - 1 - p.X, dt = p.Y - b.Top, db = b.Bottom - 1 - p.Y;
        bool l = dl < grip, r = dr < grip, t = dt < grip, bo = db < grip;
        bool cl = dl < corner, cr = dr < corner, ct = dt < corner, cb = db < corner;
        bool overButtons = dr < ButtonsW + 2;   // top edge: not above minimise / maximise / close
        if (cl && ct && (l || t)) return HtTopLeft;
        if (cl && cb && (l || bo)) return HtBottomLeft;
        if (cr && cb && (r || bo)) return HtBottomRight;
        if (cr && ct && (r || (t && !overButtons))) return HtTopRight;
        if (l) return HtLeft;
        if (r) return HtRight;
        if (bo) return HtBottom;
        if (t && !overButtons) return HtTop;
        return 0;
    }

    // "x;y;w;h;max" : the normal (restored) bounds and whether the window was maximised. Old data has no such text.
    public static string Format(Rectangle normal, bool maximised) {
        return normal.X + ";" + normal.Y + ";" + normal.Width + ";" + normal.Height + ";" + (maximised ? 1 : 0);
    }
    public static bool TryParse(string s, out Rectangle r, out bool maximised) {
        r = Rectangle.Empty; maximised = false;
        if (string.IsNullOrEmpty(s)) return false;
        string[] v = s.Split(';');
        if (v.Length < 4) return false;
        int[] n = new int[4];
        for (int i = 0; i < 4; i++) if (!int.TryParse(v[i].Trim(), System.Globalization.NumberStyles.Integer, System.Globalization.CultureInfo.InvariantCulture, out n[i])) return false;
        if (n[2] < 200 || n[3] < 150 || n[2] > 20000 || n[3] > 20000 || Math.Abs(n[0]) > 100000 || Math.Abs(n[1]) > 100000) return false;
        r = new Rectangle(n[0], n[1], n[2], n[3]);
        maximised = v.Length > 4 && v[4].Trim() == "1";
        return true;
    }

    // A saved window place fitted to the screens that exist now: the work area where its title strip is most visible
    // (none sufficiently visible = the primary screen, centred); size kept between the minimum and that work area; the
    // whole window inside it. 'works' = the work areas, 'primary' = index of the primary one.
    public static Rectangle Fit(Rectangle saved, Rectangle[] works, int primary) {
        if (works == null || works.Length == 0) return saved;
        if (primary < 0 || primary >= works.Length) primary = 0;
        Rectangle strip = new Rectangle(saved.X, saved.Y, saved.Width, TitleH);
        int best = -1; long bestArea = 0;
        for (int i = 0; i < works.Length; i++) {
            Rectangle x = Rectangle.Intersect(strip, works[i]);
            long a = (long)Math.Max(0, x.Width) * Math.Max(0, x.Height);
            if (x.Width >= 120 && x.Height >= 20 && a > bestArea) { best = i; bestArea = a; }
        }
        bool seen = best >= 0;
        Rectangle wa = works[seen ? best : primary];
        Size min = MinFor(wa);
        int w = Math.Min(wa.Width, Math.Max(min.Width, saved.Width)), h = Math.Min(wa.Height, Math.Max(min.Height, saved.Height));
        int x0, y0;
        if (seen) { x0 = Math.Max(wa.Left, Math.Min(saved.X, wa.Right - w)); y0 = Math.Max(wa.Top, Math.Min(saved.Y, wa.Bottom - h)); }
        else { x0 = wa.Left + (wa.Width - w) / 2; y0 = wa.Top + (wa.Height - h) / 2; }
        return new Rectangle(x0, y0, w, h);
    }

    // The same spot on another screen size: the free room left / right and above / below keeps its proportion (top centre
    // stays top centre, a corner stays a corner), the size is kept as far as it fits. Always fully inside the new work area.
    public static Rectangle Remap(Rectangle win, Rectangle oldWork, Rectangle newWork) {
        Size min = MinFor(newWork);
        int w = Math.Min(newWork.Width, Math.Max(min.Width, win.Width)), h = Math.Min(newWork.Height, Math.Max(min.Height, win.Height));
        double fx = oldWork.Width > win.Width ? (win.X - oldWork.X) / (double)(oldWork.Width - win.Width) : 0.5;
        double fy = oldWork.Height > win.Height ? (win.Y - oldWork.Y) / (double)(oldWork.Height - win.Height) : 0.5;
        fx = Math.Max(0, Math.Min(1, fx)); fy = Math.Max(0, Math.Min(1, fy));
        return new Rectangle(newWork.X + (int)Math.Round((newWork.Width - w) * fx), newWork.Y + (int)Math.Round((newWork.Height - h) * fy), w, h);
    }

    // The first window of a new install (or of data with no saved place): design size, centred on the work area.
    public static Rectangle Default(Rectangle work) {
        Size s = new Size(Math.Min(DesignW, work.Width), Math.Min(DesignH, work.Height));
        return new Rectangle(work.Left + (work.Width - s.Width) / 2, work.Top + (work.Height - s.Height) / 2, s.Width, s.Height);
    }
}

// The edges of the window, over every child control: a mouse message on the main window's edge strip is answered here
// (cursor, then the system's own resize loop) before the child under the pointer sees it. Idle cost: three message
// numbers compared per message; nothing else runs.
public sealed class EdgeResizer : IMessageFilter {
    const int WM_SETCURSOR = 0x20, WM_MOUSEMOVE = 0x200, WM_LBUTTONDOWN = 0x201, WM_NCLBUTTONDOWN = 0xA1;
    [DllImport("user32.dll")] static extern bool ReleaseCapture();
    [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, int m, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] static extern IntPtr SetCursor(IntPtr c);
    readonly SizableForm f;
    public EdgeResizer(SizableForm form) { f = form; }
    public int HitNow(Point screen) { return f.EdgesActive ? WinPlace.Hit(screen, f.Bounds, WinPlace.Grip, WinPlace.Corner) : 0; }
    static Cursor CursorOf(int ht) {
        switch (ht) {
            case WinPlace.HtLeft: case WinPlace.HtRight: return Cursors.SizeWE;
            case WinPlace.HtTop: case WinPlace.HtBottom: return Cursors.SizeNS;
            case WinPlace.HtTopLeft: case WinPlace.HtBottomRight: return Cursors.SizeNWSE;
            default: return Cursors.SizeNESW;
        }
    }
    public bool PreFilterMessage(ref Message m) {
        int msg = m.Msg;
        if (msg != WM_MOUSEMOVE && msg != WM_LBUTTONDOWN && msg != WM_SETCURSOR) return false;
        if (!f.EdgesActive || f.IsDisposed) return false;
        if (msg != WM_LBUTTONDOWN && Control.MouseButtons != MouseButtons.None) return false;   // a drag that began elsewhere keeps its control
        Control c = Control.FromHandle(m.HWnd);
        if (c == null || c.FindForm() != f) return false;
        int ht = WinPlace.Hit(Control.MousePosition, f.Bounds, WinPlace.Grip, WinPlace.Corner);
        if (ht == 0) return false;
        if (msg == WM_LBUTTONDOWN) {
            ReleaseCapture();
            SendMessage(f.Handle, WM_NCLBUTTONDOWN, (IntPtr)ht, IntPtr.Zero);
            return true;
        }
        SetCursor(CursorOf(ht).Handle);
        if (msg == WM_SETCURSOR) { m.Result = (IntPtr)1; return true; }
        return false;
    }
}

public class SizableForm : Form {
    [StructLayout(LayoutKind.Sequential)] struct PT { public int x, y; }
    [StructLayout(LayoutKind.Sequential)] struct MMI { public PT reserved, maxSize, maxPosition, minTrack, maxTrack; }
    const int WS_THICKFRAME = 0x40000, WS_MAXIMIZEBOX = 0x10000, WS_MINIMIZEBOX = 0x20000, WS_SYSMENU = 0x80000;
    const int WM_NCCALCSIZE = 0x83, WM_GETMINMAXINFO = 0x24, WM_EXITSIZEMOVE = 0x232;
    const int WM_NCPAINT = 0x85, WM_NCACTIVATE = 0x86, WM_NCUAHDRAWCAPTION = 0xAE, WM_NCUAHDRAWFRAME = 0xAF;

    public bool Sizable = true;                  // edges + maximise + full screen
    public bool Simulated;                       // tests: maximise / full screen only compute the bounds, off-screen
    public Rectangle SimWork = Rectangle.Empty;  // Simulated: the work area (default = primary)
    public Rectangle SimScreen = Rectangle.Empty;
    bool fs, fsWasMax, simMax, armed; Rectangle simRestore;
    EdgeResizer edges; System.Windows.Forms.Timer settle;
    public event EventHandler Settled;           // the place stopped changing for 600 ms (Maximised / Normal bounds worth saving)
    public event EventHandler Chrome;            // maximise / full screen state changed (the title bar redraws its button)

    public SizableForm() { }
    protected override CreateParams CreateParams {
        get { var cp = base.CreateParams; if (!Simulated) cp.Style |= WS_THICKFRAME | WS_MAXIMIZEBOX | WS_MINIMIZEBOX | WS_SYSMENU; return cp; }   // (the off-screen test window has no frame styles: Windows would cap its size to the screen)
    }
    public bool EdgesActive { get { return Sizable && !fs && !Maximised && WindowState == FormWindowState.Normal && Visible; } }
    public bool Maximised { get { return Simulated ? simMax : WindowState == FormWindowState.Maximized; } }
    public bool FullScreen { get { return fs; } }
    // the bounds the window returns to ("restored"): valid while maximised, minimised or full screen too
    public Rectangle NormalBounds { get { if (Simulated) return simMax ? simRestore : Bounds; return WindowState == FormWindowState.Normal ? Bounds : RestoreBounds; } }
    public int HitEdge(Point screen) { return edges != null ? edges.HitNow(screen) : 0; }

    protected override void OnHandleCreated(EventArgs e) {
        base.OnHandleCreated(e);
        TestShade.Cloak(Handle);   // test runs: never on the real screen
        if (edges == null) { edges = new EdgeResizer(this); Application.AddMessageFilter(edges); }
    }
    protected override void OnHandleDestroyed(EventArgs e) {
        if (edges != null) { Application.RemoveMessageFilter(edges); edges = null; }
        base.OnHandleDestroyed(e);
    }
    protected override void Dispose(bool disposing) {
        if (disposing && settle != null) { settle.Dispose(); settle = null; }
        base.Dispose(disposing);
    }
    protected override void OnShown(EventArgs e) { base.OnShown(e); armed = true; }

    Rectangle ScreenBoundsNow(bool full) {
        if (Simulated) {
            Rectangle s = SimScreen.IsEmpty ? Screen.PrimaryScreen.Bounds : SimScreen;
            Rectangle w = SimWork.IsEmpty ? Screen.PrimaryScreen.WorkingArea : SimWork;
            return full ? s : w;
        }
        Screen sc = Screen.FromHandle(Handle);
        return full ? sc.Bounds : sc.WorkingArea;
    }

    protected override void WndProc(ref Message m) {
        if (m.Msg == WM_NCCALCSIZE && m.WParam != IntPtr.Zero) { m.Result = IntPtr.Zero; return; }   // no frame: the client area is the whole window
        // There is no frame to draw. Left to Windows, a maximised window gets the old caption and borders painted over the
        // page when it is activated or deactivated (seen by the owner on 0.9.2.1, 2026-12-12).
        if (m.Msg == WM_NCPAINT || m.Msg == WM_NCUAHDRAWCAPTION || m.Msg == WM_NCUAHDRAWFRAME) { m.Result = IntPtr.Zero; return; }
        if (m.Msg == WM_NCACTIVATE && WindowState != FormWindowState.Minimized) m.LParam = new IntPtr(-1);   // -1: activate, repaint no frame
        if (m.Msg == WM_GETMINMAXINFO) {
            base.WndProc(ref m);
            try {
                MMI mmi = (MMI)Marshal.PtrToStructure(m.LParam, typeof(MMI));
                Screen sc = Screen.FromHandle(Handle);
                Rectangle r = fs ? sc.Bounds : sc.WorkingArea;   // maximised = the work area (never under the taskbar); full screen = the monitor
                mmi.maxPosition.x = r.X - sc.Bounds.X; mmi.maxPosition.y = r.Y - sc.Bounds.Y;
                mmi.maxSize.x = r.Width; mmi.maxSize.y = r.Height;
                Rectangle vs = SystemInformation.VirtualScreen;
                mmi.maxTrack.x = Simulated ? 16384 : Math.Max(vs.Width, r.Width); mmi.maxTrack.y = Simulated ? 16384 : Math.Max(vs.Height, r.Height);   // tests draw windows bigger than this PC's screen
                Marshal.StructureToPtr(mmi, m.LParam, false);
            } catch (Exception) { }
            return;
        }
        base.WndProc(ref m);
        if (m.Msg == WM_EXITSIZEMOVE) Touch();
    }

    protected override void OnResize(EventArgs e) { base.OnResize(e); Touch(); }
    protected override void OnLocationChanged(EventArgs e) { base.OnLocationChanged(e); Touch(); }
    protected override void OnSizeChanged(EventArgs e) {
        base.OnSizeChanged(e);
        if (Chrome != null && IsHandleCreated) Chrome(this, EventArgs.Empty);
    }
    // restart the quiet timer: Settled fires 600 ms after the last change, never while the window is hidden / minimised
    void Touch() {
        if (!armed || !IsHandleCreated || IsDisposed) return;
        if (settle == null) {
            settle = new System.Windows.Forms.Timer(); settle.Interval = 600;
            settle.Tick += delegate {
                settle.Stop();
                if (!IsDisposed && Settled != null && Visible && WindowState != FormWindowState.Minimized) Settled(this, EventArgs.Empty);
            };
        }
        settle.Stop(); settle.Start();
    }
    public void FlushSettled() { if (settle != null) settle.Stop(); if (Settled != null && !IsDisposed && WindowState != FormWindowState.Minimized) Settled(this, EventArgs.Empty); }

    public void ToggleMaximise() { if (Sizable && !fs) SetMaximised(!Maximised); else if (fs) SetFullScreen(false); }
    public void SetMaximised(bool on) {
        if (!Sizable || on == Maximised) return;
        if (Simulated) {
            if (on) { simRestore = Bounds; simMax = true; ForceBounds(new Rectangle(-32000, -32000, ScreenBoundsNow(false).Width, ScreenBoundsNow(false).Height)); }
            else { simMax = false; ForceBounds(simRestore); }
            if (Chrome != null) Chrome(this, EventArgs.Empty);
            Touch(); return;
        }
        SuspendLayout();
        try { WindowState = on ? FormWindowState.Maximized : FormWindowState.Normal; } finally { ResumeLayout(true); }
    }
    // F11: the window covers the whole monitor (taskbar included); F11 again goes back to what it was (normal or maximised)
    public void ToggleFullScreen() { SetFullScreen(!fs); }
    public void SetFullScreen(bool on) {
        if (!Sizable || on == fs) return;
        if (Simulated) {
            if (on) { fsWasMax = simMax; if (!simMax) simRestore = Bounds; simMax = true; fs = true; Rectangle b = ScreenBoundsNow(true); ForceBounds(new Rectangle(-32000, -32000, b.Width, b.Height)); }
            else { fs = false; if (fsWasMax) { Rectangle b = ScreenBoundsNow(false); ForceBounds(new Rectangle(-32000, -32000, b.Width, b.Height)); } else { simMax = false; ForceBounds(simRestore); } }
            if (Chrome != null) Chrome(this, EventArgs.Empty);
            Touch(); return;
        }
        SuspendLayout();
        try {
            if (on) {
                fsWasMax = WindowState == FormWindowState.Maximized; fs = true;
                if (fsWasMax) WindowState = FormWindowState.Normal;   // the new maximum (the monitor) is read when it maximises again
                WindowState = FormWindowState.Maximized;
            } else {
                fs = false;
                WindowState = FormWindowState.Normal;
                if (fsWasMax) WindowState = FormWindowState.Maximized;
            }
        } finally { ResumeLayout(true); }
        if (Chrome != null) Chrome(this, EventArgs.Empty);
    }
    // the lowest the window may go: the design size, or the work area of a smaller screen
    public void UpdateMinimum() {
        try {
            Rectangle wa = Simulated ? ScreenBoundsNow(false) : Screen.FromHandle(Handle).WorkingArea;
            Size m = WinPlace.MinFor(wa);
            if (MinimumSize != m) MinimumSize = m;
        } catch (Exception) { }
    }

    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int hh, uint flags);
    // Tests: Form.Size / Bounds are capped by WinForms at this PC's largest window (its screen + 20 px); this is not, so a test can
    // lay the window out as a 2560 x 1440 monitor would, off-screen.
    public void ForceBounds(Rectangle b) {
        if (!IsHandleCreated) { Bounds = b; return; }
        SetWindowPos(Handle, IntPtr.Zero, b.X, b.Y, b.Width, b.Height, 0x14);   // NOZORDER | NOACTIVATE
    }
    // From the taskbar / tray: back to what it was before (a maximised window comes back maximised; WindowState = Normal would shrink it)
    public void RestoreWindow() {
        if (Simulated || !IsHandleCreated) { if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal; return; }
        if (WindowState == FormWindowState.Minimized) ShowWindow(Handle, 9);   // SW_RESTORE
    }

    // F11 anywhere in the window (a dialog is another form: it never sees this)
    protected override bool ProcessCmdKey(ref Message msg, Keys keyData) {
        if (keyData == Keys.F11 && Sizable) { ToggleFullScreen(); return true; }
        return base.ProcessCmdKey(ref msg, keyData);
    }
}
