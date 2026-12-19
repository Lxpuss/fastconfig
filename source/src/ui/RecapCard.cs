// The session recap card (module 'recap', src\core\Recap.ps1): shown in a corner when a game closes. A layered window
// that never takes the focus; it slides in, the time counts up, the numbers arrive one after the other, a bar shows how
// long it stays. A click closes it; the pointer over it holds it.
using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Windows.Forms;

// What the card shows. Every text arrives translated (src\app\RecapPage.ps1); a tile only exists when its number is real.
public class RecapInfo {
    public string Kicker = "", Game = "", Caption = "";
    public string HourUnit = "h", MinUnit = "min", SecUnit = "s";
    public int Seconds;
    public string[] TileValues = new string[0];
    public string[] TileLabels = new string[0];
}

// Drawn like the app's own pages: cut corners, the accent tab of its dialogs, italic Bahnschrift headings (sheared as on
// PageTitle), a 2 px rule, slanted accent shapes. No shadow, no glow. Colours: the theme (the dark plate of the notices).
public static class RecapArt {
    public const int Margin = 4, CardW = 400, CardH = 206, TileH = 66, Corner = 20;
    public const int InMs = 420, CountMs = 950, TileStartMs = 560, TileStepMs = 120, SettledMs = 1900;
    const float Lean = 0.2f;   // the slant of every heading of the app
    public static Size SizeOf(RecapInfo d) {
        return new Size(CardW + 2 * Margin, CardH + (d.TileValues.Length > 0 ? TileH : 0) + 2 * Margin);
    }
    static float Clamp(float v) { return v < 0 ? 0 : v > 1 ? 1 : v; }
    static float Out(float v) { v = 1 - Clamp(v); return 1 - v * v * v; }
    static Color A(Color c, float a) { return Color.FromArgb((int)(Clamp(a) * c.A), c); }
    static PointF[] Quad(float x, float y, float w, float h, float s) { return new PointF[] { new PointF(x + s, y), new PointF(x + w + s, y), new PointF(x + w, y + h), new PointF(x, y + h) }; }

    // One line in the italic of the app's headings, its capitals sitting on 'baseline'. Returns nothing drawn past maxW.
    static void Italic(Graphics g, string s, Font f, float x, float baseline, float maxW, Color c) {
        if (string.IsNullOrEmpty(s) || c.A == 0) return;
        using (var path = new GraphicsPath(FillMode.Winding)) using (var sf = Th.Typo(true)) using (var m = new Matrix(1, 0, -Lean, 1, Lean * baseline, 0)) using (var b = new SolidBrush(c)) {
            sf.LineAlignment = StringAlignment.Near;
            float top = TextFx.TopFor(f, f.Size, baseline - TextFx.CapH(f, f.Size));
            path.AddString(s, f.FontFamily, (int)f.Style, f.Size, new RectangleF(x, top, maxW, f.Size * 1.7f), sf);
            path.Transform(m); g.FillPath(b, path);
        }
    }

    // The picture t milliseconds after the card appeared; left = what remains of its stay (1 to 0, below 0 = stays).
    public static Bitmap Render(RecapInfo d, int t, float left) {
        Size sz = SizeOf(d);
        var bmp = new Bitmap(sz.Width, sz.Height, PixelFormat.Format32bppArgb);
        using (var g = Graphics.FromImage(bmp)) {
            g.SmoothingMode = SmoothingMode.AntiAlias; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
            var card = new RectangleF(Margin, Margin, sz.Width - 2 * Margin, sz.Height - 2 * Margin);
            Color accentInk = Th.Custom ? Th.AccLine : Th.Accent, muted = Th.NPlate(170, 174, 164), line = Th.NPlate(52, 55, 48);
            using (var p = Th.Cut(card, Corner)) using (var b = new SolidBrush(Color.FromArgb(252, Th.PlateBg))) using (var pen = new Pen(Th.NPlate(62, 66, 58))) {
                g.FillPath(b, p); g.DrawPath(pen, p);
            }
            // the accent tab on the top edge, as on the app's dialogs
            using (var p = Th.Slash(card.X + 22, card.Y, 56f * Out(t / 500f), 5f, 3f)) using (var b = Th.AccentBrush(new RectangleF(card.X + 22, card.Y, 60f, 5f))) g.FillPath(b, p);

            float x = card.X + 24, w = card.Width - 48;
            using (var fKick = LayeredWin.Px(Th.H(10f), 13f))
            using (var fGame = LayeredWin.Px(Th.H(10f), 32f))
            using (var fBig = LayeredWin.Px(Th.H(10f), 62f))
            using (var fUnit = LayeredWin.Px(Th.H(10f), 24f))
            using (var fSmall = LayeredWin.Px(Th.Reg(10f), 13f))
            using (var fVal = LayeredWin.Px(Th.H(10f), 22f))
            using (var fFit = LayeredWin.Px(Th.H(10f), 16f))
            using (var fLab = LayeredWin.Px(Th.Reg(10f), 11.5f))
            using (var near = LayeredWin.Fmt(StringAlignment.Near, StringAlignment.Near)) {
                // "SESSION OVER" on a slanted accent block
                float a1 = Out((t - 80) / 320f);
                string kick = d.Kicker.ToUpperInvariant();
                float kw = Math.Min(w - 40, LayeredWin.Measure(g, kick, fKick) + 24);
                var chip = new RectangleF(x, card.Y + 19, kw * a1, 23);
                if (chip.Width > 8) using (var b = Th.AccentBrush(new RectangleF(x, chip.Y, kw, chip.Height), 0f, 0f, (int)(255 * a1))) g.FillPolygon(b, Quad(chip.X, chip.Y, chip.Width - 5, chip.Height, 5f));
                Italic(g, kick, fKick, x + 10, chip.Y + 16, kw - 12, A(Th.OnAccent, a1));
                // the close cross
                float cx = card.Right - 24, cy = card.Y + 30;
                using (var pen = new Pen(A(muted, a1), 1.6f)) { g.DrawLine(pen, cx - 5, cy - 5, cx + 5, cy + 5); g.DrawLine(pen, cx + 5, cy - 5, cx - 5, cy + 5); }
                // the game, like a page title: slides in, 2 px rule under it
                float a2 = Out((t - 160) / 360f);
                Italic(g, d.Game, fGame, x - 24 * (1 - a2), card.Y + 77, w - 8, A(Th.PlateInk, a2));
                using (var b = new SolidBrush(Th.PlateInk)) g.FillRectangle(b, x, card.Y + 87, w * Out((t - 220) / 520f), 2);
                DrawTime(g, d, fBig, fUnit, x + 2, card.Y + 104, Out((t - 220) / (float)CountMs), Out((t - 220) / 300f), accentInk);
                using (var b = new SolidBrush(A(muted, Out((t - 420) / 360f)))) g.DrawString(d.Caption, fSmall, b, new RectangleF(x, card.Y + 163, w, 20), near);
                int n = d.TileValues.Length;
                if (n > 0) {
                    float tw = w / n, ty = card.Y + 192;
                    using (var b = new SolidBrush(line)) g.FillRectangle(b, x, ty, w * Out((t - TileStartMs + 200) / 400f), 1);
                    for (int i = 0; i < n; i++) {
                        float k = Out((t - TileStartMs - i * TileStepMs) / 360f);
                        if (k <= 0) continue;
                        float cxl = x + i * tw + (i > 0 ? 10 : 0), room = tw - 14, up = (1 - k) * 12;
                        if (i > 0) using (var pen = new Pen(A(line, k), 2f)) g.DrawLine(pen, x + i * tw + 4, ty + 10, x + i * tw - 4, ty + 50);
                        // a long value ("3 h 17 min" in a narrow column) is written smaller rather than cut
                        bool wide = LayeredWin.Measure(g, d.TileValues[i], fVal) > room - 6;
                        Italic(g, d.TileValues[i], wide ? fFit : fVal, cxl, ty + 29 + up, room, A(Th.PlateInk, k));
                        using (var b = new SolidBrush(A(muted, k))) g.DrawString(d.TileLabels[i], fLab, b, new RectangleF(cxl, ty + 35 + up, room + 4, 17), near);
                    }
                }
                // how long it stays: a slanted bar, like the steps of the first run
                if (left >= 0) {
                    float show = Out((t - 300) / 400f), by = card.Bottom - 12;
                    using (var b = new SolidBrush(A(line, show))) g.FillPolygon(b, Quad(x, by, w - 3, 4, 3f));
                    if (left > 0.005f) using (var b = Th.AccentBrush(new RectangleF(x, by, w, 4), 0f, 0f, (int)(255 * show))) g.FillPolygon(b, Quad(x, by, (w - 3) * Clamp(left), 4, 3f));
                }
            }
        }
        return bmp;
    }

    // "2 h 14 min": big italic figures of equal width (counting up never shakes), small accent units on the same base line.
    static void DrawTime(Graphics g, RecapInfo d, Font big, Font unit, float x, float top, float count, float alpha, Color accentInk) {
        int s = (int)Math.Round(d.Seconds * count);
        string[] nums, units;
        if (d.Seconds >= 3600) { nums = new string[] { (s / 3600).ToString(), ((s % 3600) / 60).ToString("00") }; units = new string[] { d.HourUnit, d.MinUnit }; }
        else if (d.Seconds >= 60) { nums = new string[] { (s / 60).ToString() }; units = new string[] { d.MinUnit }; }
        else { nums = new string[] { s.ToString() }; units = new string[] { d.SecUnit }; }
        float bigTop = TextFx.TopFor(big, big.Size, top), baseLine = top + TextFx.CapH(big, big.Size);
        float unitTop = TextFx.TopFor(unit, unit.Size, baseLine - TextFx.CapH(unit, unit.Size));
        float xx = x;
        using (var m = new Matrix(1, 0, -Lean, 1, Lean * baseLine, 0))
        for (int i = 0; i < nums.Length; i++) {
            using (var p = new GraphicsPath(FillMode.Winding)) { xx += TextFx.Add(p, nums[i], big, big.Size, xx, bigTop, true) + 4; p.Transform(m); TextFx.Fill(g, p, A(Th.PlateInk, alpha)); }
            using (var p = new GraphicsPath(FillMode.Winding)) { xx += TextFx.Add(p, units[i], unit, unit.Size, xx, unitTop, false) + 20; p.Transform(m); TextFx.Fill(g, p, A(accentInk, alpha)); }
        }
    }
}

public class RecapCard : Form {
    RecapInfo info; int holdMs, lastTick, lastDraw; float shownMs, heldMs, outMs = -1f; bool over, still;
    Point home; readonly Stopwatch clock = new Stopwatch(); readonly System.Windows.Forms.Timer timer = new System.Windows.Forms.Timer();
    public RecapCard() {
        FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual; TopMost = true;
        Cursor = Cursors.Hand;
        timer.Interval = 15; timer.Tick += delegate { Step(); };
    }
    protected override bool ShowWithoutActivation { get { return true; } }
    // layered, toolwindow, topmost, noactivate (not click-through: it can be held and closed)
    public const int ExCard = 0x80000 | 0x80 | 0x8 | 0x08000000;
    protected override CreateParams CreateParams { get { var p = base.CreateParams; p.ExStyle |= ExCard; return p; } }
    protected override void WndProc(ref Message m) { if (m.Msg == 0x21) { m.Result = (IntPtr)3; return; } base.WndProc(ref m); }   // WM_MOUSEACTIVATE: never
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); TestShade.Cloak(Handle); try { CaptureGuard.Guard(this); } catch (Exception) { } }
    protected override void OnMouseEnter(EventArgs e) { over = true; base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { over = false; base.OnMouseLeave(e); }
    protected override void OnMouseUp(MouseEventArgs e) { base.OnMouseUp(e); Dismiss(); }
    public RecapInfo Info { get { return info; } }

    // Bottom right of the work area. seconds = 0: stays until clicked.
    public void ShowCard(RecapInfo d, int seconds, Rectangle work) {
        info = d; holdMs = seconds * 1000; shownMs = heldMs = 0; outMs = -1f; over = still = false;
        Size = RecapArt.SizeOf(d);
        home = new Point(work.Right - Width - 6, work.Bottom - Height - 6);
        Location = home;
        if (!HeroPanel.AnimationsOn) shownMs = RecapArt.SettledMs;
        if (!IsHandleCreated) CreateHandle();
        Draw();
        if (!Visible) Show();
        clock.Reset(); clock.Start(); lastTick = lastDraw = 0;
        timer.Start();
    }
    public void Dismiss() {
        if (!Visible) return;
        if (!HeroPanel.AnimationsOn) { End(); return; }
        if (outMs < 0) { outMs = 0; timer.Start(); }
    }
    void End() { timer.Stop(); clock.Stop(); outMs = -1f; Hide(); }
    void Step() {
        int now = (int)clock.ElapsedMilliseconds, dt = Math.Max(0, Math.Min(100, now - lastTick)); lastTick = now;
        shownMs += dt;
        if (outMs >= 0) { outMs += dt; if (outMs >= 280) { End(); return; } Draw(); return; }
        if (holdMs > 0 && !over) { heldMs += dt; if (heldMs >= holdMs) { Dismiss(); return; } }
        bool moving = shownMs < RecapArt.SettledMs;
        // once everything has arrived only the countdown bar moves: 30 pictures a second, none when it stays for good
        if (!moving) {
            if (still || now - lastDraw < 32) return;
            still = holdMs == 0;
        }
        lastDraw = now;
        Draw();
    }
    void Draw() {
        if (info == null) return;
        float inK = Math.Min(1f, shownMs / RecapArt.InMs), ease = 1 - (1 - inK) * (1 - inK) * (1 - inK);
        float alpha = ease, dx = (1 - ease) * 90f;
        if (outMs >= 0) { float k = Math.Min(1f, outMs / 280f); alpha *= 1 - k; dx += k * k * 90f; }
        float left = holdMs > 0 ? Math.Max(0f, 1f - heldMs / holdMs) : -1f;
        using (var bmp = RecapArt.Render(info, (int)shownMs, left))
            LayeredWin.Push(Handle, bmp, new Point(home.X + (int)dx, home.Y), (int)(255 * alpha));
    }
    protected override void Dispose(bool disposing) { if (disposing) timer.Dispose(); base.Dispose(disposing); }
}
