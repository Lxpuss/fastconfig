// A picture of the user's own screen behind every preview (docs\looks\v3.html). Taken locally, kept in memory only (never
// written, never sent), without the app's windows in it: they are excluded from capture for the moment of the shot
// (SetWindowDisplayAffinity), then put back exactly as they were, so recorders see the app again. Fallback: the wallpaper,
// then the caller's flat colour. Allowed stays false in headless runs (screenshots, tests): flat colour only.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public static class ScreenPic {
    delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr l);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool SetWindowDisplayAffinity(IntPtr h, uint a);
    [DllImport("user32.dll")] static extern bool GetWindowDisplayAffinity(IntPtr h, out uint a);
    [DllImport("dwmapi.dll")] static extern int DwmFlush();
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool SystemParametersInfo(uint a, uint b, System.Text.StringBuilder s, uint c);
    public static bool Allowed = false;
    static Bitmap pic; static bool tried, light;
    static readonly Dictionary<Size, Bitmap> fitted = new Dictionary<Size, Bitmap>();   // whole picture scaled to a preview size
    public static event EventHandler Changed;
    public static Bitmap Picture { get { if (pic == null && !tried && Allowed) { tried = true; Take(); } return pic; } }
    public static bool IsLight { get { var p = Picture; return p != null && light; } }
    static bool chosen;   // the player took this picture (shutter): kept
    // Window thread, window hidden (MemTrim): the scaled copies go, and the automatic screen picture too (about 8 MB at
    // 1080p); the next preview that paints takes it again.
    public static void Release() {
        foreach (var c in fitted.Values) c.Dispose();
        fitted.Clear();
        if (chosen || pic == null) return;
        pic.Dispose(); pic = null; tried = false;
    }

    public static void Take() {
        if (!Allowed) return;
        Bitmap shot = Grab() ?? Wallpaper();
        if (shot != null) Set(shot);
    }
    // The screen without any window of this process; null when one of them cannot be left out (old Windows) or on error.
    static Bitmap Grab() {
        Bitmap shot = null;
        var saved = new List<KeyValuePair<IntPtr, uint>>();
        bool clean = true;
        try {
            uint me = (uint)System.Diagnostics.Process.GetCurrentProcess().Id;
            EnumWindows(delegate(IntPtr h, IntPtr l) {
                uint pid; GetWindowThreadProcessId(h, out pid);
                if (pid != me || !IsWindowVisible(h)) return true;
                uint a; if (!GetWindowDisplayAffinity(h, out a)) a = 0;
                if (a == 0x11) return true;
                if (SetWindowDisplayAffinity(h, 0x11)) saved.Add(new KeyValuePair<IntPtr, uint>(h, a));
                else foreach (Form f in Application.OpenForms) if (f.Visible && f.IsHandleCreated && !f.InvokeRequired && f.Handle == h) clean = false;
                return true;
            }, IntPtr.Zero);
            if (clean) {
                if (saved.Count > 0) { DwmFlush(); DwmFlush(); System.Threading.Thread.Sleep(40); }
                var b = Screen.PrimaryScreen.Bounds;
                shot = new Bitmap(b.Width, b.Height, PixelFormat.Format32bppPArgb);
                using (var g = Graphics.FromImage(shot)) g.CopyFromScreen(b.Location, Point.Empty, b.Size);
            }
        } catch { if (shot != null) shot.Dispose(); shot = null; }
        finally { foreach (var kv in saved) { try { SetWindowDisplayAffinity(kv.Key, kv.Value); } catch { } } }
        return shot;
    }
    static Bitmap Wallpaper() {
        try {
            var sb = new System.Text.StringBuilder(520);
            if (!SystemParametersInfo(0x73, 520, sb, 0)) return null;
            string f = sb.ToString(); if (f.Length == 0 || !System.IO.File.Exists(f)) return null;
            using (var ms = new System.IO.MemoryStream(System.IO.File.ReadAllBytes(f))) using (var img = Image.FromStream(ms)) return new Bitmap(img);
        } catch { return null; }
    }
    // Uses 'b' as the picture from now on (the service owns it and disposes it). Also: tests (a generated picture).
    public static void Set(Bitmap b) {
        if (b == null) return;
        var old = pic; pic = b; tried = true; if (old != null && old != b) old.Dispose();
        foreach (var c in fitted.Values) c.Dispose();
        fitted.Clear();
        long sum = 0; int n = 0;
        for (int y = b.Height / 3; y < b.Height * 2 / 3; y += Math.Max(1, b.Height / 24)) for (int x = b.Width / 3; x < b.Width * 2 / 3; x += Math.Max(1, b.Width / 24)) { var c = b.GetPixel(x, y); sum += c.R * 3 + c.G * 6 + c.B; n++; }
        light = n > 0 && sum / n / 10 > 150;
        if (Changed != null) Changed(null, EventArgs.Empty);
        foreach (Form f in Application.OpenForms) { try { if (!f.InvokeRequired) f.Invalidate(true); } catch { } }
    }
    // The centre of the picture at 1:1 (where a crosshair sits), filling r; scaled up only when the picture is smaller.
    public static bool Fill(Graphics g, Rectangle r, float zoom) {
        var p = Picture; if (p == null || r.Width <= 0 || r.Height <= 0) return false;
        float z = Math.Max(1f, Math.Max(zoom, Math.Max(r.Width / (float)p.Width, r.Height / (float)p.Height)));
        float sw = r.Width / z, sh = r.Height / z;
        var src = new RectangleF((float)Math.Floor((p.Width - sw) / 2f), (float)Math.Floor((p.Height - sh) / 2f), sw, sh);
        var im = g.InterpolationMode; var po = g.PixelOffsetMode;
        g.InterpolationMode = (z == 1f || zoom > 1.5f) ? InterpolationMode.NearestNeighbor : InterpolationMode.HighQualityBilinear;
        g.PixelOffsetMode = PixelOffsetMode.Half;
        g.DrawImage(p, r, src, GraphicsUnit.Pixel);
        g.InterpolationMode = im; g.PixelOffsetMode = po;
        return true;
    }
    // Preview background at 1:1 (what an overlay sits on), else the flat colour. veil 0..255 darkens (small thumbnails).
    public static void Paint(Graphics g, Rectangle r, Color flat, int veil) {
        if (!Fill(g, r, 1f)) { using (var b = new SolidBrush(flat)) g.FillRectangle(b, r); return; }
        if (veil > 0) using (var b = new SolidBrush(Color.FromArgb(Math.Min(255, veil), 0, 0, 0))) g.FillRectangle(b, r);
    }
    // The whole screen scaled to cover r (previews that place something "in a corner of the screen"), else the flat colour.
    public static void PaintScreen(Graphics g, Rectangle r, Color flat) {
        var b = Fitted(r.Size);
        if (b == null) { using (var br = new SolidBrush(flat)) g.FillRectangle(br, r); return; }
        g.DrawImage(b, new Rectangle(r.X, r.Y, b.Width, b.Height));
    }
    // A copy of the whole picture covering 'size' (centre cut), cached until the next picture. Do not dispose. Null: none.
    public static Bitmap Fitted(Size size) {
        var p = Picture; if (p == null || size.Width <= 0 || size.Height <= 0) return null;
        Bitmap b;
        if (fitted.TryGetValue(size, out b)) return b;
        b = new Bitmap(size.Width, size.Height, PixelFormat.Format32bppPArgb);
        float k = Math.Max(size.Width / (float)p.Width, size.Height / (float)p.Height);
        float sw = size.Width / k, sh = size.Height / k;
        using (var g = Graphics.FromImage(b)) {
            g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.Half;
            g.DrawImage(p, new Rectangle(0, 0, size.Width, size.Height), new RectangleF((p.Width - sw) / 2f, (p.Height - sh) / 2f, sw, sh), GraphicsUnit.Pixel);
        }
        if (fitted.Count > 8) { foreach (var c in fitted.Values) c.Dispose(); fitted.Clear(); }
        fitted[size] = b;
        return b;
    }

    // ---------- shutter (docs\looks\animations-2.html, number 6) ----------
    static bool shooting;
    // Two dark curtains close over 'stage' (0.42 s), the picture is taken while they are shut, then they open.
    public static void Shoot(Control stage) { if (Allowed) Shutter(stage, null); }
    // Same shutter around a picture already taken ('next', then owned by the service); null = take one now.
    public static void Shutter(Control stage, Bitmap next) {
        if (Allowed) chosen = true;
        if (shooting || stage == null || !stage.IsHandleCreated || !stage.Visible || !HeroPanel.AnimationsOn) { if (next != null) Set(next); else if (!shooting) Take(); return; }
        shooting = true;
        var ink = Th.PlateBg;
        var top = new Panel { BackColor = ink, Bounds = new Rectangle(0, 0, stage.Width, 0) };
        var bottom = new Panel { BackColor = ink, Bounds = new Rectangle(0, stage.Height, stage.Width, 0) };
        stage.Controls.Add(top); stage.Controls.Add(bottom); top.BringToFront(); bottom.BringToFront();
        var clock = System.Diagnostics.Stopwatch.StartNew(); bool taken = false; long pause = 0;
        var tm = new FrameTimer { Interval = 15 };
        tm.Tick += delegate {
            float t = (clock.ElapsedMilliseconds - pause) / 420f;
            if (!taken && t >= 0.45f) {
                taken = true; Place(stage, top, bottom, 1f); stage.Update();
                long a = clock.ElapsedMilliseconds; if (next != null) Set(next); else Take(); pause = clock.ElapsedMilliseconds - a;
                return;
            }
            if (t >= 1f || stage.IsDisposed) {
                tm.Stop(); tm.Dispose(); top.Dispose(); bottom.Dispose(); shooting = false; return;
            }
            float c = t < 0.45f ? t / 0.45f : (t > 0.55f ? (1f - t) / 0.45f : 1f);
            Place(stage, top, bottom, c * c * (3f - 2f * c));
        };
        tm.Start();
    }
    static void Place(Control stage, Control top, Control bottom, float closed) {
        int h = (int)Math.Ceiling(stage.Height / 2f * Math.Max(0f, Math.Min(1f, closed)));
        top.Bounds = new Rectangle(0, 0, stage.Width, h);
        bottom.Bounds = new Rectangle(0, stage.Height - h, stage.Width, h);
    }
}

// "Take a new picture", in the bottom-right corner of a preview big enough to hold it.
public class ShotButton : Control {
    bool over;
    ShotButton() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
        SetStyle(ControlStyles.Selectable, true);
        Cursor = Cursors.Hand; Font = Th.H(8.5f); TabStop = true;
        Text = L.T("Take a new picture"); AccessibleName = Text; AccessibleRole = AccessibleRole.PushButton;
    }
    // One call in a preview's constructor. Hidden in headless runs and on thumbnails.
    public static void Attach(Control host) {
        ShotButton b = null;
        EventHandler sync = delegate {
            if (!ScreenPic.Allowed || host.Width < 220 || host.Height < 90 || (host is InputPreview && ((InputPreview)host).PickMode)) { if (b != null) b.Visible = false; return; }
            if (b == null) { b = new ShotButton(); host.Controls.Add(b); }
            var s = TextRenderer.MeasureText(b.Text, b.Font);
            b.Bounds = new Rectangle(host.Width - s.Width - 22, host.Height - 32, s.Width + 14, 24);
            b.Visible = true; b.BringToFront();
        };
        host.HandleCreated += sync; host.SizeChanged += sync; host.VisibleChanged += sync;
    }
    protected override void OnMouseEnter(EventArgs e) { over = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { over = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
    protected override void OnClick(EventArgs e) { base.OnClick(e); ScreenPic.Shoot(Parent); }
    protected override bool IsInputKey(Keys k) { return k == Keys.Space || k == Keys.Enter || base.IsInputKey(k); }
    protected override void OnKeyDown(KeyEventArgs e) { if (e.KeyCode == Keys.Space || e.KeyCode == Keys.Enter) OnClick(EventArgs.Empty); base.OnKeyDown(e); }
    protected override void OnPaint(PaintEventArgs e) {
        bool hot = over || (Focused && ShowFocusCues);
        e.Graphics.Clear(hot ? Th.Accent : Th.PlateBg);
        TextRenderer.DrawText(e.Graphics, Text, Font, ClientRectangle, hot ? Th.OnAccent : Th.PlateInk,
            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding);
    }
}
