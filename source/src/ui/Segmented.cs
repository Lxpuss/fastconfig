// Selecteur a segments (une seule valeur choisie), dessine a la main comme le reste de l'interface.
// Liquid glass (Th.GlassOn): the selection is a glass pill that glides on a spring, stretches while it moves and
// magnifies the labels it passes over (src\ui\Glass.cs). Off: the flat white segment.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;

public class Segmented : Control {
    // Liquid glass is reserved for switches, sliders and the sidebar: selectors keep the flat indicator unless asked.
    public bool UseGlass = false;
    bool GlassFx { get { return Th.GlassOn && UseGlass; } }
    public List<string> Items = new List<string>();
    int sel = -1, hover = -1; float[] anim = new float[0]; FrameTimer tm = new FrameTimer();
    Spring ix = new Spring(220f, 0.46f, 0.05f), iw = new Spring(340f, 0.4f, 0.05f), iv = new Spring(300f, 0.8f, 0.002f);
    float shim = -1f;   // resting highlight sweep
    bool posed; GlassLayer layer; LensStyle st = new LensStyle();
    public event EventHandler SelectedChanged;
    public Segmented() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        SetStyle(ControlStyles.StandardDoubleClick, false);
        Cursor = Cursors.Hand; Font = Th.H(9f); Size = new Size(400, 44);
        st.Magnify = 1.14f; st.Refract = 6f; st.Chroma = 0.4f; st.Tint = 0.06f; st.Spec = 1f; st.Glow = 0.12f; st.Shadow = 0.35f; st.Rim = 1f; st.Pad = 5;
        tm.Interval = 15;
        tm.Tick += delegate {
            bool a = false;
            for (int i = 0; i < anim.Length; i++) a |= Th.Approach(ref anim[i], (i == sel) ? 1f : ((i == hover) ? 0.25f : 0f), 0.25f);
            if (GlassFx && sel >= 0) {
                ix.Target = SegCentre(sel); iw.Target = SegW(sel) - 4f; iv.Target = 1f;
                bool m = ix.Step(FrameClock.StepMs / 1000f); m |= iw.Step(FrameClock.StepMs / 1000f); m |= iv.Step(FrameClock.StepMs / 1000f);
                if (!m && shim == -1f && !Th.LowFx) shim = 0f;
                if (shim >= 0f) { shim += 0.03f * FrameClock.StepMs / 15.6f; if (shim > 1f) shim = -2f; else m = true; }
                a |= m;
            }
            Invalidate(); if (!a) tm.Stop();
        };
    }
    // Segment widths follow their labels (text + 28 px, docs\REVIEW-v1-beauty.md 18): the spare width is shared out evenly,
    // so a long option ("When a game starts") is never squeezed between two short ones.
    float[] segX = new float[0], segW = new float[0]; string segKey;
    void LayoutSegs() {
        string k = Width + "|" + Font.Name + Font.Size + "|" + string.Join("\u0001", Items.ToArray());
        if (k == segKey && segW.Length == Items.Count) return;
        segKey = k; int n = Items.Count; segX = new float[n]; segW = new float[n];
        if (n == 0) return;
        float avail = Width - 8f, sum = 0f; float[] need = new float[n];
        for (int i = 0; i < n; i++) { need[i] = TextRenderer.MeasureText(Items[i] ?? "", Font).Width + 28f; sum += need[i]; }
        float x = 4f;
        for (int i = 0; i < n; i++) {
            float w = sum <= avail ? need[i] + (avail - sum) / n : need[i] * avail / sum;
            segX[i] = x; segW[i] = w; x += w;
        }
    }
    // Page-level tabs (docs\REVIEW-v1-beauty.md 18): plain text with a 2 px underline under the chosen one, not a pill,
    // so they never read as a toggle.
    public bool Tabs;
    void PaintTabs(Graphics g) {
        Th.Back(g, this);
        using (var pen = new Pen(Th.Line)) g.DrawLine(pen, 4, Height - 1, Width - 4, Height - 1);
        var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap };
        for (int i = 0; i < Items.Count; i++) {
            float a = i < anim.Length ? anim[i] : 0f;
            var r = new RectangleF(SegLeft(i), 0, SegW(i), Height - 3);
            Color tc = Th.Mix(Th.Muted, Th.Text, Math.Min(1f, a * (i == sel ? 1f : 2.5f)));
            using (var b = new SolidBrush(Enabled ? tc : Th.Muted)) Th.DrawText(g, Items[i], Font, b, r, sf);
            if (i == sel && a > 0.01f) {
                float tw = Math.Min(SegW(i) - 8f, TextRenderer.MeasureText(Items[i] ?? "", Font).Width + 8f);
                if (slide == null) slide = new Slider2(this);
                var q = slide.To(sel, new RectangleF(r.X + (r.Width - tw) / 2f, Height - 3, tw, 2));
                using (var b = Th.AccentBrush(q)) g.FillRectangle(b, q);
            }
        }
        sf.Dispose();
    }
    float SegW() { return SegW(sel); }
    float SegW(int i) { LayoutSegs(); if (Items.Count == 0) return 0f; if (i < 0 || i >= segW.Length) return (Width - 8f) / Items.Count; return segW[i]; }
    float SegLeft(int i) { LayoutSegs(); return (i >= 0 && i < segX.Length) ? segX[i] : 4f; }
    float SegCentre(int i) { return SegLeft(i) + SegW(i) / 2f; }
    public int SelectedIndex {
        get { return sel; }
        set { if (value == sel) return; Moved(sel, value); sel = value; Sync(); tm.Start(); Invalidate(); if (SelectedChanged != null) SelectedChanged(this, EventArgs.Empty); }
    }
    // Change la valeur sans declencher l'evenement (chargement d'un profil).
    public void SetSelectedSilently(int v) { Moved(sel, v); sel = v; Sync(); if (IsHandleCreated && Visible) tm.Start(); else SnapAnim(); Invalidate(); }
    // shown (page opened): the selection is drawn at once, no fade-in from nothing
    void SnapAnim() { Sync(); for (int i = 0; i < anim.Length; i++) anim[i] = (i == sel) ? 1f : 0f; }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); if (Visible && !tm.Enabled) { SnapAnim(); Invalidate(); } }
    void Moved(int from, int to) {
        posed = false;
        if (to < 0) return;
        bool live = GlassFx && IsHandleCreated && Visible && from >= 0;
        if (!live) { ix.Snap(SegCentre(to)); iw.Snap(SegW(to) - 4f); iv.Snap(1f); return; }
        // the pill pops slightly as it leaves (wider), then settles
        iw.V += 320f; shim = -1f;
    }
    // Preview / tests: pill centre x (px) and its speed (px/s).
    public void Pose(float centreX, float velocity) { Pose(centreX, velocity, -1f); }
    public void Pose(float centreX, float velocity, float shimmer) { posed = true; shim = shimmer; ix.X = centreX; ix.V = velocity; iw.X = SegW() - 4f; iv.X = 1f; Invalidate(); }
    void Sync() { if (anim.Length != Items.Count) { float[] n = new float[Items.Count]; Array.Copy(anim, n, Math.Min(anim.Length, n.Length)); anim = n; } }
    int Hit(int x) { LayoutSegs(); for (int i = 0; i < segX.Length; i++) if (x >= segX[i] && x < segX[i] + segW[i]) return i; return -1; }
    protected override void OnMouseMove(MouseEventArgs e) { int h = Hit(e.X); if (h != hover) { hover = h; Sync(); tm.Start(); } base.OnMouseMove(e); }
    protected override void OnMouseLeave(EventArgs e) { hover = -1; tm.Start(); base.OnMouseLeave(e); }
    protected override void OnEnabledChanged(EventArgs e) { Invalidate(); base.OnEnabledChanged(e); }
    protected override void OnMouseUp(MouseEventArgs e) { int i = Hit(e.X); if (e.Button == MouseButtons.Left && i >= 0 && Enabled) SelectedIndex = i; base.OnMouseUp(e); }
    protected override void Dispose(bool disposing) { if (disposing) { tm.Dispose(); if (layer != null) layer.Dispose(); } base.Dispose(disposing); }

    void PaintGlass(Graphics g, Color bg) {
        if (!tm.Enabled && !posed && sel >= 0) { ix.Snap(SegCentre(sel)); iw.Snap(SegW() - 4f); iv.Snap(1f); }
        if (layer == null) { layer = new GlassLayer(); layer.Frost = 0.2f; }
        Graphics b0 = layer.Begin(Width, Height);
        b0.Clear(bg);
        using (var p = Th.Slant(new RectangleF(0.5f, 0.5f, Width - 1, Height - 1))) {   // capsule track
            using (var b = new SolidBrush(Th.Mix(Th.Bg, Th.Card2, 0.7f))) b0.FillPath(b, p);
            using (var pen = new Pen(Th.Mix(Th.Line, Th.Bg, 0.3f))) b0.DrawPath(pen, p);
        }
        if (Items.Count > 0) {
            var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap };
            for (int i = 0; i < Items.Count; i++) {
                var r = new RectangleF(SegLeft(i) + 2, 5, SegW(i) - 4, Height - 10);
                float a = i < anim.Length ? anim[i] : 0f;
                if (i != sel && i == hover && a > 0.01f) using (var p = Th.Slant(r)) using (var b = new SolidBrush(Th.Mix(Th.Mix(Th.Bg, Th.Card2, 0.7f), Th.Card2, a * 4))) b0.FillPath(b, p);
                // labels light up as the glass passes over them
                float prox = sel >= 0 ? Math.Max(0f, 1f - Math.Abs(SegCentre(i) - ix.X) / Math.Max(1f, SegW(i))) : 0f;
                Color tc = Th.Mix(Th.Muted, Th.Text, Math.Max(prox, Math.Min(1f, a * 2.5f)));
                using (var b = new SolidBrush(Enabled ? tc : Th.Muted)) Th.DrawText(b0, Items[i], Font, b, r, sf);
            }
            sf.Dispose();
        }
        layer.End();
        layer.DrawBackdrop(g);
        if (sel < 0 || Items.Count == 0) return;
        float vs = Math.Min(0.55f, Math.Abs(ix.V) / 1500f);
        float lw = iw.X * (1f + vs), lh = (Height - 10f) * (1f - vs * 0.22f) * (0.92f + 0.08f * iv.X);
        RectangleF L = new RectangleF(ix.X - lw / 2f, Height / 2f - lh / 2f, lw, lh);
        if (L.X < 3f) { L.Width -= 3f - L.X; L.X = 3f; }                       // stay inside the track
        if (L.Right > Width - 3f) L.Width = Width - 3f - L.X;
        st.Shimmer = shim >= 0f ? shim : -1f;
        layer.DrawLens(g, L, L.Height / 2f, st, 0, 0);
    }

    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g); Sync();
        if (GlassFx) { PaintGlass(g, Th.BgOf(this)); return; }
        if (Tabs) { PaintTabs(g); return; }
        Th.Back(g, this);
        // angular (docs\looks\v2.html): a flat track, the selected choice a slanted lime block a little bigger than the others
        using (var b = Th.PanelBrush(new RectangleF(0, 3, Width, Height - 6), Th.Mix(Th.Bg, Th.Card2, 0.7f))) g.FillRectangle(b, 0, 3, Width, Height - 6);
        if (Items.Count == 0) return;
        if (slide == null) slide = new Slider2(this);
        if (sel >= 0 && sel < Items.Count) {   // the lime block: one block that slides to the choice
            var q = slide.To(sel, new RectangleF(SegLeft(sel) - 1, 3, SegW(sel) + 2, Height - 6));
            float qs = Math.Min(7f, q.Height * 0.28f);
            using (var b = Enabled ? Th.AccentBrush(q) : new SolidBrush(Th.Mix(Th.Card2, Th.Line, 0.6f))) g.FillPolygon(b, new PointF[] { new PointF(q.X + qs, q.Y), new PointF(q.Right, q.Y), new PointF(q.Right - qs, q.Bottom), new PointF(q.X, q.Bottom) });
        }
        for (int i = 0; i < Items.Count; i++) {
            float a = i < anim.Length ? anim[i] : 0f;
            float grow = (i == sel) ? 3f * a : 0f;
            var r = new RectangleF(SegLeft(i) + 2 - grow, 6 - grow, SegW(i) - 4 + 2 * grow, Height - 12 + 2 * grow);
            float s = Math.Min(7f, r.Height * 0.28f);
            if (a > 0.01f && i == hover && i != sel) {
                Color f = Th.Mix(Th.Mix(Th.Bg, Th.Card2, 0.7f), Th.Card2, a * 4);
                using (var b = new SolidBrush(f)) g.FillPolygon(b, new PointF[] { new PointF(r.X + s, r.Y), new PointF(r.Right, r.Y), new PointF(r.Right - s, r.Bottom), new PointF(r.X, r.Bottom) });
            }
            Color tc = Th.Mix(Th.Muted, Th.Text, Math.Min(1f, a * (i == sel ? 1f : 2.5f)));
            if (i == sel) tc = Th.Mix(Th.Text, Th.OnAccent, a);
            if (i == sel && (selF == null || Math.Abs(selF.SizeInPoints - Font.SizeInPoints - 1f) > 0.01f)) selF = Th.H(Font.SizeInPoints + 1f);
            using (var b = new SolidBrush(Enabled ? tc : Th.Muted))
                Th.DrawText(g, Items[i], i == sel ? selF : Font, b, new RectangleF(r.X - 2, r.Y, r.Width + 4, r.Height), new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap });
        }
    }
    Font selF; Slider2 slide;
}
