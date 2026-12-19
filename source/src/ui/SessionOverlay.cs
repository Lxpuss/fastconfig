// Session overlay: text only, straight over the game (clock, session timer, playtime, FPS, CPU / GPU / RAM, battery).
// No panel, no border, no row labels: each chosen widget shows only its live value ("1:12:04", "144", "76%", "21:42"),
// drawn as Inter SemiBold outlines with tabular digits and a soft shadow so it reads over any picture.
// Optional: tiny muted labels ("Show labels") and green / amber / red values ("Colour by load").
// Borderless, topmost, click-through (except in "Edit position" mode), never activated, per-pixel alpha.
// The data comes from src\core\Session.ps1 every 2 s; the clock and timers tick by themselves every second.
// Colours: "#RRGGBB" (white, black, any colour) or "rainbow" (ColorSlot, InputOverlay.cs). Old "auto" = white.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public class SessionRenderer {
    // widgets
    public bool Clock = true, Clock24 = true, Date, Timer = true, Today = true, Week, Fps = true, Avg, Low, Cpu, Gpu, Ram, Battery;
    public bool Horizontal, Labels, LoadColor;
    public int Align = 2;                        // 0 left, 1 centre, 2 right (follows the position on screen)
    public string Game = "";
    // data (-1 = unknown)
    public long SessionStartUtc;                 // DateTime.ToUniversalTime().Ticks, 0 = no session
    public double FpsNow = -1, FpsAvg = -1, FpsLow = -1, CpuV = -1, GpuV = -1, RamV = -1;
    double today = -1, week = -1; bool counting; DateTime pushedUtc = DateTime.UtcNow;
    // tests: fixed clock / battery (-2 = read the system, -1 = no battery)
    public DateTime FixedNow = DateTime.MinValue;
    public int BatteryTest = -2; public bool ChargingTest;

    string look = "#FFFFFF"; ColorSlot slot; int scale = 100, alpha = 100, speed = 4;
    Font fVal, fLab;
    const float HeroEm = 34f, ValEm = 24f, RowEm = 25f, LabEm = 10f, SufEm = 12.5f;
    const int Pad = 14;

    public SessionRenderer() {
        fVal = LayeredWin.Px(Th.H(10f), 24f); fLab = LayeredWin.Px(Th.H(8f), 10f);
        slot = ColorSlot.Parse("#FFFFFF", Color.White);
    }
    public void SetLook(string color, int sc, int al, int sp) {
        look = string.IsNullOrEmpty(color) || string.Equals(color.Trim(), "auto", StringComparison.OrdinalIgnoreCase) ? "#FFFFFF" : color.Trim();
        slot = ColorSlot.Parse(look, Color.White);
        scale = Math.Max(70, Math.Min(160, sc)); alpha = Math.Max(30, Math.Min(100, al)); speed = Math.Max(1, Math.Min(10, sp));
    }
    public void SetPlaytime(double todaySec, double weekSec, bool isCounting) { today = todaySec; week = weekSec; counting = isCounting; pushedUtc = DateTime.UtcNow; }
    public bool HasRainbow { get { return slot.Rainbow; } }
    public int Scale { get { return scale; } }
    DateTime Now { get { return FixedNow != DateTime.MinValue ? FixedNow : DateTime.Now; } }

    // ---------- cells ----------
    struct Cell { public string L, V, Suffix; public int Tone; public bool Hero; }   // Tone: 0 none, 1 ok, 2 warn, 3 bad

    static int Load(double v) { if (v < 0) return 0; if (v >= 90) return 3; if (v >= 70) return 2; return 1; }
    static int FpsTone(double v, double avg) {
        if (v < 0) return 0;
        if (avg > 0) { double r = v / avg; return r >= 0.9 ? 1 : (r >= 0.72 ? 2 : 3); }
        return v >= 60 ? 1 : (v >= 30 ? 2 : 3);
    }
    public static string Dur(double sec) {
        if (sec < 0) return "--";
        long s = (long)sec;
        if (s < 3600) return (s / 60) + "m";
        return (s / 3600) + "h " + ((s / 60) % 60).ToString("00") + "m";
    }
    public static string Timer3(double sec) {
        if (sec < 0) return "--";
        long s = (long)sec;
        if (s >= 3600) return (s / 3600) + ":" + ((s / 60) % 60).ToString("00") + ":" + (s % 60).ToString("00");
        return (s / 60) + ":" + (s % 60).ToString("00");
    }
    int BatteryPct(out bool charging) {
        charging = ChargingTest;
        if (BatteryTest != -2) return BatteryTest;
        try {
            PowerStatus ps = SystemInformation.PowerStatus;
            if ((ps.BatteryChargeStatus & BatteryChargeStatus.NoSystemBattery) != 0 || ps.BatteryChargeStatus == BatteryChargeStatus.Unknown) return -1;
            charging = ps.PowerLineStatus == PowerLineStatus.Online;
            return (int)Math.Round(ps.BatteryLifePercent * 100);
        } catch (Exception) { return -1; }
    }
    double Extra { get { return counting ? Math.Max(0, Math.Min(10, (DateTime.UtcNow - pushedUtc).TotalSeconds)) : 0; } }

    List<Cell> Cells() {
        var l = new List<Cell>();
        DateTime now = Now;
        CultureInfo en = CultureInfo.InvariantCulture;
        if (Clock) {
            var c = new Cell(); c.Hero = true; c.L = "";
            if (Clock24) { c.V = now.ToString("HH:mm", en); c.Suffix = ""; }
            else { c.V = now.ToString("h:mm", en); c.Suffix = now.ToString("tt", en); }
            l.Add(c);
        }
        if (Date) l.Add(Mk("", now.ToString("ddd d MMM", en).ToUpperInvariant(), 0));
        if (Timer) {
            double s = SessionStartUtc > 0 ? (DateTime.UtcNow - new DateTime(SessionStartUtc, DateTimeKind.Utc)).TotalSeconds : -1;
            if (FixedNow != DateTime.MinValue && SessionStartUtc > 0) s = (FixedNow.ToUniversalTime() - new DateTime(SessionStartUtc, DateTimeKind.Utc)).TotalSeconds;
            l.Add(Mk("SESSION", Timer3(s < 0 ? -1 : s), 0));
        }
        if (Today) l.Add(Mk("TODAY", Dur(today < 0 ? -1 : today + Extra), 0));
        if (Week) l.Add(Mk("WEEK", Dur(week < 0 ? -1 : week + Extra), 0));
        if (Fps && FpsNow >= 0) l.Add(Mk("FPS", Math.Round(FpsNow).ToString("0"), FpsTone(FpsNow, FpsAvg)));
        if (Avg && FpsAvg >= 0) l.Add(Mk("AVG", Math.Round(FpsAvg).ToString("0"), FpsTone(FpsAvg, -1)));
        if (Low && FpsLow >= 0) l.Add(Mk("1% LOW", Math.Round(FpsLow).ToString("0"), FpsAvg > 0 ? (FpsLow / FpsAvg >= 0.6 ? 1 : (FpsLow / FpsAvg >= 0.4 ? 2 : 3)) : FpsTone(FpsLow, -1)));
        if (Cpu) l.Add(Mk("CPU", CpuV < 0 ? "--" : Math.Round(CpuV) + "%", Load(CpuV)));
        if (Gpu) l.Add(Mk("GPU", GpuV < 0 ? "--" : Math.Round(GpuV) + "%", Load(GpuV)));
        if (Ram) l.Add(Mk("RAM", RamV < 0 ? "--" : Math.Round(RamV) + "%", Load(RamV)));
        if (Battery) {
            bool ch; int b = BatteryPct(out ch);
            if (b >= 0) l.Add(Mk(ch ? "CHARGING" : "BATTERY", b + "%", ch ? 1 : (b <= 15 ? 3 : (b <= 30 ? 2 : 1))));
        }
        return l;
    }
    static Cell Mk(string l, string v, int tone) { var c = new Cell(); c.L = l; c.V = v; c.Tone = tone; c.Suffix = ""; return c; }

    static readonly Color Warn = Color.FromArgb(255, 196, 64);
    Color Base(int i) { return slot.At(ColorMode.Clock, i * 0.11, speed); }
    Color ValColor(int i, int tone) {
        Color c = Base(i);
        if (LoadColor && tone > 0) {
            Color t = tone == 1 ? Color.FromArgb(96, 232, 150) : (tone == 2 ? Warn : Color.FromArgb(255, 92, 92));
            c = Th.Mix(c, t, 0.85f);
        }
        return ColorMode.Fade(c, alpha / 100f);
    }
    Color LabColor(int i) { return ColorMode.Fade(Base(i), 0.58f * alpha / 100f); }

    // ---------- layout ----------
    float Em(Cell c) { return Horizontal ? RowEm : (c.Hero ? HeroEm : ValEm); }
    float LineW(Cell c) {
        float em = Em(c), w = TextFx.Width(c.V, fVal, em, true);
        if (c.Suffix.Length > 0) w += 4 + TextFx.Width(c.Suffix, fVal, SufEm, false);
        if (Labels && c.L.Length > 0) w += 7 + LabW(c.L);
        return w;
    }
    float LabW(string s) { return TextFx.Width(s, fLab, LabEm, false) + 0.9f * Math.Max(0, s.Length - 1); }
    float Gap(Cell c) { return c.Hero ? 13 : 11; }

    // Size in pixels at 100 % (before Scale), shadow room included.
    public Size BaseSize {
        get {
            var cells = Cells();
            if (cells.Count == 0) return new Size(2 * Pad + 40, 2 * Pad + 20);
            if (Horizontal) {
                float w = 0;
                for (int i = 0; i < cells.Count; i++) w += LineW(cells[i]) + (i > 0 ? 24 : 0);
                return new Size((int)Math.Ceiling(w + 2 * Pad), (int)Math.Ceiling(TextFx.CapH(fVal, RowEm) + 2 * Pad));
            }
            float mw = 0, h = 0;
            for (int i = 0; i < cells.Count; i++) { mw = Math.Max(mw, LineW(cells[i])); h += TextFx.CapH(fVal, Em(cells[i])) + (i < cells.Count - 1 ? Gap(cells[i]) : 0); }
            return new Size((int)Math.Ceiling(mw + 2 * Pad), (int)Math.Ceiling(h + 2 * Pad));
        }
    }
    public Size PixelSize { get { Size s = BaseSize; return new Size((int)Math.Ceiling(s.Width * scale / 100f), (int)Math.Ceiling(s.Height * scale / 100f)); } }

    // ---------- drawing ----------
    // The whole overlay as one transparent picture (text + soft shadow), PixelSize big.
    public Bitmap Picture() {
        Size ps = PixelSize;
        var text = new Bitmap(Math.Max(1, ps.Width), Math.Max(1, ps.Height), PixelFormat.Format32bppArgb);
        Color shadow = Color.Black;
        using (var g = TextFx.Hq(text)) {
            g.ScaleTransform(scale / 100f, scale / 100f);
            var cells = Cells();
            if (cells.Count > 0) shadow = TextFx.ShadowFor(Base(0));
            Size bs = BaseSize;
            float y = Pad, x = Pad;
            for (int i = 0; i < cells.Count; i++) {
                Cell c = cells[i]; float em = Em(c), capH = TextFx.CapH(fVal, em), lw = LineW(c);
                if (Horizontal) { DrawCell(g, i, c, x, Pad, em); x += lw + 24; }
                else {
                    float lx = Align == 0 ? Pad : (Align == 1 ? (bs.Width - lw) / 2f : bs.Width - Pad - lw);
                    DrawCell(g, i, c, lx, y, em);
                    y += capH + Gap(c);
                }
            }
        }
        var bmp = new Bitmap(text.Width, text.Height, PixelFormat.Format32bppPArgb);
        using (var g = Graphics.FromImage(bmp)) {
            g.Clear(Color.Transparent);
            float k = Math.Max(0.6f, alpha / 100f);
            TextFx.Compose(g, text, null, shadow, (shadow.R > 128 ? 0.75f : 0.95f) * k, 0);
        }
        text.Dispose();
        return bmp;
    }

    // One value (+ AM/PM, + optional label), the top of its figures at capTop.
    void DrawCell(Graphics g, int i, Cell c, float x, float capTop, float em) {
        float capH = TextFx.CapH(fVal, em), baseY = capTop + capH;
        using (var p = new GraphicsPath()) {
            x += TextFx.Add(p, c.V, fVal, em, x, TextFx.TopFor(fVal, em, capTop), true);
            TextFx.Fill(g, p, ValColor(i, c.Tone));
        }
        if (c.Suffix.Length > 0) {
            x += 4;
            using (var p = new GraphicsPath()) {
                x += TextFx.Add(p, c.Suffix, fVal, SufEm, x, TextFx.TopFor(fVal, SufEm, baseY - TextFx.CapH(fVal, SufEm)), false);
                TextFx.Fill(g, p, LabColor(i));
            }
        }
        if (Labels && c.L.Length > 0) {
            x += 7;
            using (var p = new GraphicsPath()) {
                float ty = TextFx.TopFor(fLab, LabEm, baseY - TextFx.CapH(fLab, LabEm));
                foreach (char ch in c.L) x += TextFx.Add(p, ch.ToString(), fLab, LabEm, x, ty, false) + 0.9f;
                TextFx.Fill(g, p, LabColor(i));
            }
        }
    }

    public void Draw(Graphics g, float x, float y) {
        using (var b = Picture()) g.DrawImage(b, x, y, b.Width, b.Height);
    }

    // Text that changes over time (to redraw only when needed).
    public string Signature() {
        var sb = new System.Text.StringBuilder();
        foreach (Cell c in Cells()) { sb.Append(c.V); sb.Append(c.Tone); sb.Append('|'); }
        return sb.ToString();
    }
}

public class SessionOverlay : OverlayForm, IOverlayTick {
    [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int i);
    [DllImport("user32.dll")] static extern int SetWindowLong(IntPtr h, int i, int v);
    public SessionRenderer R = new SessionRenderer();
    public int PermX = 985, PermY = 15;          // per mille of the free room on the primary screen
    public event EventHandler PositionCommitted;
    public long Renders;                         // frames pushed (soak test)
    bool edit, drag; Point pos, grab; Timer sec = new Timer(); string lastSig = ""; double lastR; Size lastBox;
    const int M = 6;

    public SessionOverlay() {
        FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual; TopMost = true;
        Size = Box;
        sec.Interval = 250;
        sec.Tick += delegate { if (!Visible || IsDisposed) return; string s = R.Signature(); if (s != lastSig) Render(); };
    }
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams {
        get { var p = base.CreateParams; p.ExStyle |= 0x80000 | 0x80 | 0x8 | 0x08000000; if (!edit) p.ExStyle |= 0x20; return p; }
    }
    public Size Box { get { Size s = R.PixelSize; return new Size(s.Width + 2 * M, s.Height + 2 * M); } }
    Rectangle Scr { get { return ScreenFit.Primary; } }   // working area of the primary monitor
    public static int AlignFor(int permX) { return permX < 334 ? 0 : (permX > 666 ? 2 : 1); }
    public bool EditMode {
        get { return edit; }
        set {
            if (OverlayThread.Hop(delegate { EditMode = value; })) return;
            edit = value;
            if (IsHandleCreated) { int ex = GetWindowLong(Handle, -20); ex = value ? (ex & ~0x20) : (ex | 0x20); SetWindowLong(Handle, -20, ex); }
            Cursor = value ? Cursors.SizeAll : Cursors.Default;
            if (!value) drag = false;
            Render();
        }
    }
    protected override void ScreenChanged() { if (!drag) Place(); }
    public void Place() {
        if (OverlayThread.Hop(delegate { Place(); })) return;
        Rectangle scr = Scr;
        PermX = Math.Max(0, Math.Min(1000, PermX)); PermY = Math.Max(0, Math.Min(1000, PermY));
        R.Align = AlignFor(PermX);
        Size b = Box;
        pos = ScreenFit.At(scr, b, PermX, PermY); lastBox = b;
        Render();
    }
    // Look changed (colour mode): subscribe to the shared animation clock only for rainbow.
    public void SyncTick() { if (OverlayThread.Hop(delegate { SyncTick(); })) return; if (Visible && !IsDisposed && R.HasRainbow) OverlayTicker.Add(this); else OverlayTicker.Remove(this); }
    public void OverlayTick(double dt) { if (!Visible || IsDisposed) { OverlayTicker.Remove(this); return; } if (ColorMode.Clock - lastR > 1.0 / 30) Render(); }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); if (Visible) sec.Start(); else sec.Stop(); SyncTick(); }

    public Bitmap Snapshot() { return Compose(); }
    public void SaveSnapshot(string path) { using (var b = Compose()) b.Save(path, ImageFormat.Png); }
    Bitmap Compose() {
        Size b = Box;
        var bmp = new Bitmap(b.Width, b.Height, PixelFormat.Format32bppPArgb);
        using (var g = Graphics.FromImage(bmp)) {
            g.Clear(Color.Transparent); g.SmoothingMode = SmoothingMode.AntiAlias;
            if (edit) {
                // only while moving it: a faint frame so there is something to grab
                using (var p = Th.Round(new RectangleF(1.5f, 1.5f, b.Width - 3, b.Height - 3), 12)) {
                    using (var bb = new SolidBrush(Color.FromArgb(90, 0, 0, 0))) g.FillPath(bb, p);
                    using (var pen = new Pen(Color.FromArgb(220, 255, 255, 255), 1.5f)) { pen.DashStyle = DashStyle.Dash; g.DrawPath(pen, p); }
                }
            }
            R.Draw(g, M, M);
        }
        return bmp;
    }
    public void Render() {
        if (OverlayThread.Hop(delegate { Render(); })) return;
        if (!IsHandleCreated || IsDisposed || !Visible) return;
        lastSig = R.Signature(); lastR = ColorMode.Clock;
        Size b = Box;
        if (b != lastBox && !drag) { pos = ScreenFit.At(Scr, b, PermX, PermY); lastBox = b; }   // grew: keep the anchor, stay on screen
        if (Size != b) Size = b;
        using (var bmp = Compose()) LayeredWin.Push(Handle, bmp, pos, 255);
        Renders++; OverlayThread.Frame();
    }
    protected override void OnShown(EventArgs e) { base.OnShown(e); Place(); }
    protected override void WndProc(ref Message m) { if (m.Msg == 0x21) { m.Result = (IntPtr)3; return; } base.WndProc(ref m); }
    protected override void OnMouseDown(MouseEventArgs e) {
        if (edit && e.Button == MouseButtons.Left) { drag = true; grab = new Point(Cursor.Position.X - pos.X, Cursor.Position.Y - pos.Y); Capture = true; }
        base.OnMouseDown(e);
    }
    protected override void OnMouseMove(MouseEventArgs e) {
        if (drag) {
            Rectangle scr = Scr; Size b = Box;
            pos = ScreenFit.Clamp(new Point(Cursor.Position.X - grab.X, Cursor.Position.Y - grab.Y), b, scr);
            Render();
        }
        base.OnMouseMove(e);
    }
    protected override void OnMouseUp(MouseEventArgs e) {
        if (drag) {
            drag = false; Capture = false;
            Rectangle scr = Scr; Size b = Box;
            int fw = scr.Width - b.Width, fh = scr.Height - b.Height;
            PermX = fw > 0 ? (int)Math.Round((pos.X - scr.X) * 1000.0 / fw) : 0;
            PermY = fh > 0 ? (int)Math.Round((pos.Y - scr.Y) * 1000.0 / fh) : 0;
            PermX = Math.Max(0, Math.Min(1000, PermX)); PermY = Math.Max(0, Math.Min(1000, PermY));
            R.Align = AlignFor(PermX); Render();
            OverlayThread.Raise(PositionCommitted, this);   // PowerShell handlers run on the main thread
        }
        base.OnMouseUp(e);
    }
    protected override void Dispose(bool disposing) {
        if (disposing && OverlayThread.Hop(delegate { Dispose(true); })) return;   // the timers belong to the overlay thread
        if (disposing) { sec.Stop(); sec.Dispose(); OverlayTicker.Remove(this); }
        base.Dispose(disposing);
    }
}

// Live preview in the Session page: the text over a busy game-like picture, at its real place on the screen.
public class SessionPreview : Control, IOverlayTick {
    public SessionRenderer R = new SessionRenderer();
    public int PermX = 985, PermY = 15;
    Timer sec = new Timer(); string lastSig = ""; bool sub;
    public SessionPreview() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        Size = new Size(388, 170); ShotButton.Attach(this);
        sec.Interval = 250; sec.Tick += delegate { if (!Visible || IsDisposed) { SyncTick(); return; } string s = R.Signature(); if (s != lastSig) Invalidate(); };   // hidden: stop the timer instead of ticking forever
    }
    public void SyncTick() {
        bool want = IsHandleCreated && Visible && !IsDisposed;
        if (want) sec.Start(); else sec.Stop();
        bool rb = want && R.HasRainbow;
        if (rb && !sub) { OverlayTicker.Add(this); sub = true; } else if (!rb && sub) { OverlayTicker.Remove(this); sub = false; }
    }
    public void OverlayTick(double dt) { if (!Visible || IsDisposed) { SyncTick(); return; } Invalidate(); }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); SyncTick(); }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); SyncTick(); }
    protected override void OnHandleDestroyed(EventArgs e) { sec.Stop(); if (sub) { OverlayTicker.Remove(this); sub = false; } base.OnHandleDestroyed(e); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); g.Clear(Th.BgOf(this));
        lastSig = R.Signature();
        R.Align = SessionOverlay.AlignFor(PermX);
        using (var path = Th.Round(new RectangleF(0.5f, 0.5f, Width - 1, Height - 1), 10)) {
            var old = g.Clip; g.SetClip(path, CombineMode.Replace);
            ScreenPic.PaintScreen(g, new Rectangle(0, 0, Width, Height), InputPreview.Surface);
            using (var pic = R.Picture()) {
                // the real screen is much bigger: the text is shown smaller, placed like on the screen
                float sc = Math.Min(0.75f, Math.Min((Width - 12f) / pic.Width, (Height - 12f) / pic.Height));
                float w = pic.Width * sc, h = pic.Height * sc;
                float x = 4 + (Width - 8 - w) * Math.Max(0, Math.Min(1000, PermX)) / 1000f, y = 4 + (Height - 8 - h) * Math.Max(0, Math.Min(1000, PermY)) / 1000f;
                g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.DrawImage(pic, x, y, w, h);
            }
            g.Clip = old;
            Th.Hq(g);
            using (var pen = new Pen(Th.Line)) g.DrawPath(pen, path);
        }
    }
    protected override void Dispose(bool disposing) { if (disposing) { sec.Stop(); sec.Dispose(); } base.Dispose(disposing); }
}

// Simple on / off chip (Session page widgets): white and glowing when on, outlined when off.
public class SessionChip : Control {
    bool on, hover;
    public event EventHandler CheckedChanged;
    public SessionChip() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        Cursor = Cursors.Hand; Font = Th.F(9f, FontStyle.Regular); Size = new Size(80, 34);
    }
    public bool Checked {
        get { return on; }
        set { if (on == value) return; on = value; Invalidate(); if (CheckedChanged != null) CheckedChanged(this, EventArgs.Empty); }
    }
    public int PreferredW {
        get { using (var bm = new Bitmap(1, 1)) using (var g = Graphics.FromImage(bm)) using (var f = Th.Semi(9f)) return (int)Math.Ceiling(g.MeasureString(Text ?? "", f, 400, StringFormat.GenericTypographic).Width) + 34; }
    }
    protected override void OnTextChanged(EventArgs e) { base.OnTextChanged(e); Invalidate(); }
    protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { hover = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseUp(MouseEventArgs e) { if (e.Button == MouseButtons.Left && ClientRectangle.Contains(e.Location)) Checked = !on; base.OnMouseUp(e); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); g.Clear(Th.BgOf(this));
        var r = new RectangleF(4.5f, 4.5f, Width - 9, Height - 9);
        using (var p = Th.Round(r, r.Height / 2f)) {
            if (on) {
                Th.Glow(g, p, Th.Accent, 4, 0.4f);
                using (var b = new SolidBrush(Th.Accent)) g.FillPath(b, p);
            } else {
                using (var b = new SolidBrush(hover ? Th.Mix(Th.Card2, Th.Line, 0.5f) : Th.Card2)) g.FillPath(b, p);
                using (var pen = new Pen(hover ? Th.Mix(Th.Line, Th.Muted, 0.45f) : Th.Line)) g.DrawPath(pen, p);
            }
        }
        using (var f = on ? Th.Semi(9f) : Th.F(9f, FontStyle.Regular))
        using (var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap })
        using (var b = new SolidBrush(on ? Th.OnAccent : (hover ? Th.Text : Th.Mix(Th.Muted, Th.Text, 0.35f)))) g.DrawString(Text ?? "", f, b, new RectangleF(0, 0.5f, Width, Height), sf);
    }
}
