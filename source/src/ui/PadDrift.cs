// Controller page: reads the sticks and triggers of the first XInput pad (nothing is sent to the game) and draws them;
// an optional short vibration test (XInputSetState, always stopped after at most 1 s).
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public static class PadProbe {
    [StructLayout(LayoutKind.Sequential)] struct Gp { public ushort Buttons; public byte LT, RT; public short LX, LY, RX, RY; }
    [StructLayout(LayoutKind.Sequential)] struct St { public uint Packet; public Gp Pad; }
    [StructLayout(LayoutKind.Sequential)] struct Vib { public ushort Left, Right; }
    [DllImport("xinput1_4.dll", EntryPoint = "XInputGetState")] static extern int Get14(int i, out St s);
    [DllImport("xinput9_1_0.dll", EntryPoint = "XInputGetState")] static extern int Get91(int i, out St s);
    [DllImport("xinput1_4.dll", EntryPoint = "XInputSetState")] static extern int Set14(int i, ref Vib v);
    [DllImport("xinput9_1_0.dll", EntryPoint = "XInputSetState")] static extern int Set91(int i, ref Vib v);
    static int mode = 0;      // 0 unknown, 1 xinput1_4, 2 xinput9_1_0, -1 none
    static int slot = -1;     // pad found last time
    static DateTime nextScan = DateTime.MinValue;
    public static int Slot { get { return slot; } }
    public static float LastLT, LastRT;   // triggers of the last successful Read, 0..1

    static int Get(int i, out St s) {
        s = default(St);
        if (mode == -1) return 1167;
        try {
            if (mode == 2) return Get91(i, out s);
            int r = Get14(i, out s); mode = 1; return r;
        } catch (DllNotFoundException) {
            try { int r = Get91(i, out s); mode = 2; return r; } catch (Exception) { mode = -1; return 1167; }
        } catch (EntryPointNotFoundException) { mode = -1; return 1167; }
    }

    // Sticks from -1 to 1 (up and right are positive). False when no pad is connected.
    // Read from the shared pad hub (PadScan, src/ui/CrossLive.cs): no XInput call and no slot scan on the UI thread.
    public static bool Read(out float lx, out float ly, out float rx, out float ry) {
        float lt, rt;
        bool ok = PadScan.ReadAll(out lx, out ly, out rx, out ry, out lt, out rt);
        if (ok) { LastLT = lt; LastRT = rt; slot = PadScan.Index; } else slot = -1;
        return ok;
    }
    static float N(short v) { return Math.Max(-1f, Math.Min(1f, v / 32767f)); }
    static void Fill(St s, out float lx, out float ly, out float rx, out float ry) {
        lx = N(s.Pad.LX); ly = N(s.Pad.LY); rx = N(s.Pad.RX); ry = N(s.Pad.RY);
        LastLT = s.Pad.LT / 255f; LastRT = s.Pad.RT / 255f;
    }

    // ---- vibration: never left running (auto stop timer, process exit, explicit Stop) ----
    static Timer stopTimer; static bool rumbling; static int rumbleSlot = -1; static bool exitHooked;
    public static bool Rumbling { get { return rumbling; } }
    static int SetVib(int i, ushort l, ushort r) {
        var v = new Vib { Left = l, Right = r };
        try { return mode == 2 ? Set91(i, ref v) : Set14(i, ref v); }
        catch (Exception) { try { return Set91(i, ref v); } catch (Exception) { return 1167; } }
    }
    // left / right motor 0..100 %, at most 1000 ms. False when no pad is connected.
    public static bool Rumble(int leftPct, int rightPct, int ms) {
        if (slot < 0) { float a, b, c, d; if (!Read(out a, out b, out c, out d)) return false; }
        ushort l = (ushort)(Math.Max(0, Math.Min(100, leftPct)) * 655), r = (ushort)(Math.Max(0, Math.Min(100, rightPct)) * 655);
        if (SetVib(slot, l, r) != 0) return false;
        rumbling = true; rumbleSlot = slot;
        if (!exitHooked) { exitHooked = true; AppDomain.CurrentDomain.ProcessExit += delegate { StopRumble(); }; }
        if (stopTimer == null) { stopTimer = new Timer(); stopTimer.Tick += delegate { StopRumble(); }; }
        stopTimer.Stop(); stopTimer.Interval = Math.Max(50, Math.Min(1000, ms)); stopTimer.Start();
        return true;
    }
    public static void StopRumble() {
        if (stopTimer != null) stopTimer.Stop();
        if (!rumbling) return;
        rumbling = false;
        int s = rumbleSlot >= 0 ? rumbleSlot : slot; if (s >= 0) SetVib(s, 0, 0);
    }
}

// One stick drawn as a round field: live dot, the resting average after a test (hollow ring marker), the dead zone
// (dashed) and, on the response view, the outer limit and the shaped position (filled) next to the raw one (hollow).
public class DriftStick : Control {
    public float X, Y;            // live position, -1..1 (y up)
    public bool HasMean; public float MeanX, MeanY;
    public float DeadZone;        // 0..1, drawn as a dashed circle
    public float Outer = 1f;      // 0..1, drawn as a dashed circle when < 1
    public bool HasShaped; public float SX, SY;   // shaped position (response view)
    public string Title = "";
    public Color MeanColor = Color.FromArgb(240, 88, 88);

    public DriftStick() { SetStyle(ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true); Size = new Size(150, 170); }
    public void SetLive(float x, float y) { if (Math.Abs(x - X) < 0.0005f && Math.Abs(y - Y) < 0.0005f) return; X = x; Y = y; Invalidate(); }
    public void SetShaped(float x, float y) { HasShaped = true; if (Math.Abs(x - SX) < 0.0005f && Math.Abs(y - SY) < 0.0005f) return; SX = x; SY = y; Invalidate(); }

    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; g.SmoothingMode = SmoothingMode.AntiAlias; g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
        g.Clear(Th.BgOf(this));
        int d = Math.Min(Width, Height - 28) - 4; if (d < 20) return;
        float cx = Width / 2f, cy = 2 + d / 2f, r = d / 2f;
        using (var b = new SolidBrush(Th.Card2)) g.FillEllipse(b, cx - r, cy - r, d, d);
        using (var p = new Pen(Th.Line, 1.5f)) g.DrawEllipse(p, cx - r, cy - r, d, d);
        using (var p = new Pen(Color.FromArgb(40, 255, 255, 255), 1f)) { g.DrawLine(p, cx - r, cy, cx + r, cy); g.DrawLine(p, cx, cy - r, cx, cy + r); }
        if (DeadZone > 0.001f) {
            float z = r * Math.Min(1f, DeadZone);
            using (var p = new Pen(Color.FromArgb(150, 90, 200, 140), 1.5f)) { p.DashStyle = DashStyle.Dash; g.DrawEllipse(p, cx - z, cy - z, z * 2, z * 2); }
        }
        if (Outer < 0.995f) {
            float z = r * Math.Max(0.05f, Outer);
            using (var p = new Pen(Color.FromArgb(120, 230, 180, 80), 1.5f)) { p.DashStyle = DashStyle.Dot; g.DrawEllipse(p, cx - z, cy - z, z * 2, z * 2); }
        }
        if (HasMean) {
            float mx = cx + MeanX * r, my = cy - MeanY * r;
            using (var p = new Pen(MeanColor, 2f)) g.DrawEllipse(p, mx - 6, my - 6, 12, 12);
        }
        float px = cx + X * r, py = cy - Y * r;
        if (HasShaped) {
            using (var p = new Pen(Th.Muted, 1.5f)) g.DrawEllipse(p, px - 6, py - 6, 12, 12);
            float sx = cx + SX * r, sy = cy - SY * r;
            using (var b = new SolidBrush(Th.Accent)) g.FillEllipse(b, sx - 6, sy - 6, 12, 12);
        } else {
            using (var b = new SolidBrush(Th.Accent)) g.FillEllipse(b, px - 6, py - 6, 12, 12);
        }
        using (var f = Th.Semi(9.5f)) using (var b = new SolidBrush(Th.Muted)) {
            var sf = new StringFormat(); sf.Alignment = StringAlignment.Center;
            g.DrawString(Title, f, b, new RectangleF(0, Height - 22, Width, 20), sf);
        }
    }
}

// Small outlined pill with a coloured dot ("Preview and crosshair only"): says at a glance what a panel does.
// Width follows the text (call FitWidth after setting Text / Font).
public class InfoPill : Control {
    public Color Dot = Color.FromArgb(240, 184, 80);
    public InfoPill() { SetStyle(ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.SupportsTransparentBackColor, true); Font = Th.Semi(8.5f); Size = new Size(200, 26); }
    public void FitWidth() { Width = TextRenderer.MeasureText(Text ?? "", Font).Width + 40; }
    protected override void OnTextChanged(EventArgs e) { base.OnTextChanged(e); Invalidate(); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); g.Clear(Th.BgOf(this));
        var R = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
        using (var p = Th.Round(R, R.Height / 2f)) {
            using (var b = new SolidBrush(Th.Mix(Th.BgOf(this), Dot, 0.10f))) g.FillPath(b, p);
            using (var pen = new Pen(Th.Mix(Th.Line, Dot, 0.55f))) g.DrawPath(pen, p);
        }
        float cy = Height / 2f;
        using (var b = new SolidBrush(Dot)) g.FillEllipse(b, 12, cy - 3.5f, 7, 7);
        using (var b = new SolidBrush(Th.Text)) {
            var sf = new StringFormat(); sf.LineAlignment = StringAlignment.Center;
            g.DrawString(Text ?? "", Font, b, new RectangleF(25, 0, Width - 27, Height), sf);
        }
    }
}

// Response graph: stick input (x) -> output (y), dead zone and outer limit shaded, the straight line for reference and
// the live input as a dot on the curve.
public class CurveGraph : Control {
    public float Inner = 0.1f, Outer = 1f; public int Curve = 0;
    public float Live = -1f;      // live input magnitude 0..1 (< 0: hidden)
    public CurveGraph() { SetStyle(ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint, true); Size = new Size(328, 140); }
    public void SetTune(float inner, float outer, int curve) { Inner = inner; Outer = outer; Curve = curve; Invalidate(); }
    public void SetLive(float m) { if (Math.Abs(m - Live) < 0.002f) return; Live = m; Invalidate(); }

    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); g.Clear(Th.BgOf(this));
        var R = new RectangleF(26.5f, 6.5f, Width - 34, Height - 28);
        using (var p = Th.Round(R, 8)) using (var b = new SolidBrush(Th.Card2)) g.FillPath(b, p);
        // dead zone and the part past the outer limit
        using (var b = new SolidBrush(Color.FromArgb(38, 90, 200, 140))) g.FillRectangle(b, R.X, R.Y, R.Width * Inner, R.Height);
        if (Outer < 0.995f) using (var b = new SolidBrush(Color.FromArgb(30, 230, 180, 80))) g.FillRectangle(b, R.X + R.Width * Outer, R.Y, R.Width * (1 - Outer), R.Height);
        using (var p = new Pen(Color.FromArgb(28, 255, 255, 255))) {
            for (int i = 1; i < 4; i++) { float x = R.X + R.Width * i / 4f, y = R.Y + R.Height * i / 4f; g.DrawLine(p, x, R.Y, x, R.Bottom); g.DrawLine(p, R.X, y, R.Right, y); }
        }
        using (var p = new Pen(Color.FromArgb(70, 255, 255, 255), 1f)) { p.DashStyle = DashStyle.Dash; g.DrawLine(p, R.X, R.Bottom, R.Right, R.Y); }
        var pts = new PointF[81];
        for (int i = 0; i <= 80; i++) {
            float m = i / 80f, o = PadCurve.Shape1(m, Inner, Outer, Curve);
            pts[i] = new PointF(R.X + R.Width * m, R.Bottom - R.Height * o);
        }
        using (var p = new Pen(Th.Accent, 2.2f)) { p.LineJoin = LineJoin.Round; g.DrawLines(p, pts); }
        if (Live >= 0f) {
            float m = Math.Min(1f, Live), o = PadCurve.Shape1(m, Inner, Outer, Curve);
            float x = R.X + R.Width * m, y = R.Bottom - R.Height * o;
            using (var b = new SolidBrush(Th.Accent)) g.FillEllipse(b, x - 5, y - 5, 10, 10);
            using (var p = new Pen(Th.BgOf(this), 1.5f)) g.DrawEllipse(p, x - 5, y - 5, 10, 10);
        }
        using (var f = Th.F(8f, FontStyle.Regular)) using (var b = new SolidBrush(Th.Muted)) {
            string tin = L.T("In", "graph");
            g.DrawString(tin, f, b, Math.Min(R.Right - 14, Width - g.MeasureString(tin, f).Width), R.Bottom + 3);
            g.DrawString(L.T("Out", "graph"), f, b, 0, R.Y - 1);
            g.DrawString("0", f, b, R.X - 2, R.Bottom + 3);
        }
    }
}

// Both triggers as bars: live value, dead zone (shaded), press threshold (tick) and "pressed" once past it.
public class TriggerBars : Control {
    public float LT, RT;          // raw 0..1
    public float Dead = 0.05f, Threshold = 0.5f;
    public TriggerBars() { SetStyle(ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint, true); Size = new Size(328, 52); }
    public void SetLive(float lt, float rt) { if (Math.Abs(lt - LT) < 0.002f && Math.Abs(rt - RT) < 0.002f) return; LT = lt; RT = rt; Invalidate(); }
    public void SetTune(float dead, float threshold) { Dead = dead; Threshold = threshold; Invalidate(); }

    void Bar(Graphics g, Font f, string name, float v, float y, float h) {
        float x0 = 30, w = Width - x0 - 70;
        using (var b = new SolidBrush(Th.Muted)) g.DrawString(name, f, b, 0, y + h / 2f - 8);
        var R = new RectangleF(x0, y, w, h);
        using (var p = Th.Round(R, h / 2f)) using (var b = new SolidBrush(Th.Card2)) g.FillPath(b, p);
        using (var b = new SolidBrush(Color.FromArgb(46, 90, 200, 140))) g.FillRectangle(b, R.X + 2, R.Y, Math.Max(0, R.Width * Dead - 2), R.Height);
        float o = PadCurve.Trigger(v, Dead);
        bool pressed = v >= Threshold && v > 0.001f;
        if (v > 0.002f) {
            var F = new RectangleF(R.X, R.Y, Math.Max(h, R.Width * v), R.Height);
            using (var p = Th.Round(F, h / 2f)) using (var b = new SolidBrush(pressed ? Th.Accent : Th.Mix(Th.Card2, Th.Accent, 0.45f))) g.FillPath(b, p);
        }
        float tx = R.X + R.Width * Threshold;
        using (var p = new Pen(Th.Text, 2f)) g.DrawLine(p, tx, R.Y - 3, tx, R.Bottom + 3);
        string t = pressed ? L.T("Pressed") : L.Pct((int)Math.Round(o * 100));
        using (var b = new SolidBrush(pressed ? Th.Text : Th.Muted)) g.DrawString(t, f, b, R.Right + 10, y + h / 2f - 8);
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); g.Clear(Th.BgOf(this));
        float h = 12;
        using (var f = Th.F(8.5f, FontStyle.Regular)) {
            Bar(g, f, "LT", LT, 6, h);
            Bar(g, f, "RT", RT, Height - h - 8, h);
        }
    }
}
