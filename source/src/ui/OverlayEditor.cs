// Free layout editor canvas for custom input overlays (C# 5). Keys are CustomCell objects (src\ui\InputOverlay.cs): drag to
// move, drag a corner to resize, snap to a grid, Delete removes, arrows nudge, Ctrl+D duplicates. Nothing here reads keys of
// the player: it only edits a list of cells; PowerShell stores the list (src\core\Overlays.ps1) and OverlayRenderer draws it.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;

public class OverlayCanvas : Control {
    public event EventHandler Changed;            // the cells changed (after a drag ends, a delete, an add...)
    public event EventHandler SelectionChanged;
    public event EventHandler Dragging;           // while a cell moves / resizes (live read-out)

    readonly List<CustomCell> cells = new List<CustomCell>();
    readonly List<CustomCell[]> undo = new List<CustomCell[]>();
    int sel = -1;
    float snap = 0.25f;                           // key units; 0 = free
    public float Zoom = 40f;                      // px per key unit
    public const int MaxCells = 48;
    const int HandleSize = 10;

    // mouse state
    int mode;                                     // 0 none, 1 move, 2 resize
    int handle;                                   // 0 TL, 1 TR, 2 BL, 3 BR
    PointF grab;                                  // offset inside the cell (units)
    CustomCell before;                            // cell as it was when the drag began
    bool dirty;

    public OverlayCanvas() {
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.Selectable | ControlStyles.StandardClick, true);
        TabStop = true; DoubleBuffered = true; BackColor = Color.FromArgb(18, 18, 22); Cursor = Cursors.Default;
    }

    // ----- model access -----
    public int Count { get { return cells.Count; } }
    public int Selected { get { return sel; } set { int v = (value >= 0 && value < cells.Count) ? value : -1; if (v != sel) { sel = v; Invalidate(); RaiseSel(); } } }
    public CustomCell Current { get { return (sel >= 0 && sel < cells.Count) ? cells[sel] : null; } }
    public float SnapStep { get { return snap; } set { snap = (value < 0f) ? 0f : Math.Min(2f, value); Invalidate(); } }
    public float ViewW { get { return Math.Max(1f, Width / Zoom); } }
    public float ViewH { get { return Math.Max(1f, Height / Zoom); } }

    public void SetCells(CustomCell[] list) {
        cells.Clear(); undo.Clear(); sel = -1; mode = 0;
        if (list != null) foreach (CustomCell c in list) { if (c == null || cells.Count >= MaxCells) continue; CustomCell k = c.Copy(); k.Clamp(); cells.Add(k); }
        Invalidate(); RaiseSel();
    }
    public CustomCell[] GetCells() {
        var r = new CustomCell[cells.Count];
        for (int i = 0; i < r.Length; i++) r[i] = cells[i].Copy();
        return r;
    }
    void Push() {
        var s = new CustomCell[cells.Count];
        for (int i = 0; i < s.Length; i++) s[i] = cells[i].Copy();
        undo.Add(s); if (undo.Count > 30) undo.RemoveAt(0);
    }
    public bool CanUndo { get { return undo.Count > 0; } }
    public void Undo() {
        if (undo.Count == 0) return;
        CustomCell[] s = undo[undo.Count - 1]; undo.RemoveAt(undo.Count - 1);
        cells.Clear(); foreach (CustomCell c in s) cells.Add(c);
        if (sel >= cells.Count) sel = cells.Count - 1;
        Invalidate(); RaiseSel(); RaiseChanged();
    }
    // Adds a cell (snapped, kept inside the view, placed on a free spot when x / y are negative). Returns its index or -1 when full.
    public int AddCell(CustomCell c) {
        if (c == null || cells.Count >= MaxCells) return -1;
        Push();
        CustomCell k = c.Copy(); k.Clamp();
        if (c.X < 0f || c.Y < 0f) { PointF p = FreeSpot(k.W, k.H); k.X = p.X; k.Y = p.Y; }
        FitInside(k);
        cells.Add(k); sel = cells.Count - 1;
        Invalidate(); RaiseSel(); RaiseChanged();
        return sel;
    }
    public void DeleteSelected() {
        if (sel < 0 || sel >= cells.Count) return;
        Push(); cells.RemoveAt(sel);
        if (sel >= cells.Count) sel = cells.Count - 1;
        Invalidate(); RaiseSel(); RaiseChanged();
    }
    public int DuplicateSelected() {
        CustomCell c = Current; if (c == null || cells.Count >= MaxCells) return -1;
        Push();
        CustomCell k = c.Copy(); float st = snap > 0f ? Math.Max(snap, 0.5f) : 0.5f;
        k.X += st; k.Y += st; FitInside(k);
        cells.Add(k); sel = cells.Count - 1;
        Invalidate(); RaiseSel(); RaiseChanged();
        return sel;
    }
    public void MoveToFront() { if (sel < 0 || sel >= cells.Count - 1) return; Push(); CustomCell c = cells[sel]; cells.RemoveAt(sel); cells.Add(c); sel = cells.Count - 1; Invalidate(); RaiseChanged(); }
    public void ClearAll() { if (cells.Count == 0) return; Push(); cells.Clear(); sel = -1; Invalidate(); RaiseSel(); RaiseChanged(); }
    // Call after PowerShell edited Current's properties (label, colour, shape, size...).
    public void Touch(bool undoable) {
        CustomCell c = Current; if (c == null) return;
        if (undoable) Push();
        c.Clamp(); FitInside(c); Invalidate(); RaiseChanged();
    }
    // Moves the whole drawing so its top-left corner sits at the origin.
    public void Normalize() {
        if (cells.Count == 0) return;
        float mx = float.MaxValue, my = float.MaxValue;
        foreach (CustomCell c in cells) { mx = Math.Min(mx, c.X); my = Math.Min(my, c.Y); }
        if (mx == 0f && my == 0f) return;
        Push();
        foreach (CustomCell c in cells) { c.X -= mx; c.Y -= my; }
        Invalidate(); RaiseChanged();
    }
    // Straightens the cell onto the grid (also used by "Snap all").
    public void SnapAll() {
        if (cells.Count == 0) return;
        float st = snap > 0f ? snap : 0.25f; Push();
        foreach (CustomCell c in cells) { c.X = CustomCell.Snap(c.X, st); c.Y = CustomCell.Snap(c.Y, st); c.W = Math.Max(0.5f, CustomCell.Snap(c.W, st)); c.H = Math.Max(0.5f, CustomCell.Snap(c.H, st)); c.Clamp(); }
        Invalidate(); RaiseChanged();
    }
    void RaiseChanged() { if (Changed != null) Changed(this, EventArgs.Empty); }
    void RaiseSel() { if (SelectionChanged != null) SelectionChanged(this, EventArgs.Empty); }

    // ----- geometry -----
    RectangleF Px(CustomCell c) { return new RectangleF(c.X * Zoom, c.Y * Zoom, c.W * Zoom, c.H * Zoom); }
    void FitInside(CustomCell c) {
        float vw = ViewW, vh = ViewH;
        if (c.W > vw) c.W = Math.Max(0.5f, vw); if (c.H > vh) c.H = Math.Max(0.5f, vh);
        c.X = Math.Max(0f, Math.Min(vw - c.W, c.X)); c.Y = Math.Max(0f, Math.Min(vh - c.H, c.Y));
    }
    PointF FreeSpot(float w, float h) {
        float vw = ViewW, vh = ViewH;
        for (float y = 0f; y + h <= vh + 0.01f; y += 0.5f)
            for (float x = 0f; x + w <= vw + 0.01f; x += 0.5f) {
                var r = new RectangleF(x, y, w, h); bool hit = false;
                foreach (CustomCell c in cells) if (r.IntersectsWith(new RectangleF(c.X + 0.05f, c.Y + 0.05f, c.W - 0.1f, c.H - 0.1f))) { hit = true; break; }
                if (!hit) return new PointF(x, y);
            }
        return new PointF(0f, 0f);
    }
    int HitCell(Point p) {
        for (int i = cells.Count - 1; i >= 0; i--) if (Px(cells[i]).Contains(p)) return i;
        return -1;
    }
    int HitHandle(Point p) {
        CustomCell c = Current; if (c == null) return -1;
        RectangleF r = Px(c); float h = HandleSize;
        var pts = new PointF[] { new PointF(r.Left, r.Top), new PointF(r.Right, r.Top), new PointF(r.Left, r.Bottom), new PointF(r.Right, r.Bottom) };
        for (int i = 0; i < 4; i++) if (Math.Abs(p.X - pts[i].X) <= h * 0.8f && Math.Abs(p.Y - pts[i].Y) <= h * 0.8f) return i;
        return -1;
    }
    bool NoSnap { get { return (Control.ModifierKeys & Keys.Alt) == Keys.Alt; } }
    float S(float v) { return (snap > 0f && !NoSnap) ? CustomCell.Snap(v, snap) : v; }

    // ----- mouse -----
    protected override void OnMouseDown(MouseEventArgs e) {
        base.OnMouseDown(e); Focus();
        if (e.Button != MouseButtons.Left) return;
        int hh = HitHandle(e.Location);
        if (hh >= 0) { StartDrag(2, hh, e.Location); return; }
        int i = HitCell(e.Location);
        if (i >= 0) { Selected = i; StartDrag(1, 0, e.Location); }
        else Selected = -1;
    }
    void StartDrag(int m, int h, Point p) {
        CustomCell c = Current; if (c == null) return;
        mode = m; handle = h; before = c.Copy(); dirty = false;
        grab = new PointF(p.X / Zoom - c.X, p.Y / Zoom - c.Y);
        Capture = true;
    }
    protected override void OnMouseMove(MouseEventArgs e) {
        base.OnMouseMove(e);
        CustomCell c = Current;
        if (mode == 0 || c == null) {
            int hh = HitHandle(e.Location);
            Cursor = hh == 0 || hh == 3 ? Cursors.SizeNWSE : (hh == 1 || hh == 2 ? Cursors.SizeNESW : (HitCell(e.Location) >= 0 ? Cursors.SizeAll : Cursors.Default));
            return;
        }
        if (!dirty) { Push(); dirty = true; }
        float px = e.X / Zoom, py = e.Y / Zoom;
        if (mode == 1) {
            c.X = S(px - grab.X); c.Y = S(py - grab.Y);
            c.X = Math.Max(0f, Math.Min(ViewW - c.W, c.X)); c.Y = Math.Max(0f, Math.Min(ViewH - c.H, c.Y));
        } else {
            float l = before.X, t = before.Y, r = before.X + before.W, b = before.Y + before.H;
            float sx = S(px), sy = S(py), min = 0.5f;
            if (handle == 0 || handle == 2) l = Math.Max(0f, Math.Min(r - min, sx)); else r = Math.Min(ViewW, Math.Max(l + min, sx));
            if (handle == 0 || handle == 1) t = Math.Max(0f, Math.Min(b - min, sy)); else b = Math.Min(ViewH, Math.Max(t + min, sy));
            c.X = l; c.Y = t; c.W = r - l; c.H = b - t;
        }
        Invalidate();
        if (Dragging != null) Dragging(this, EventArgs.Empty);
    }
    protected override void OnMouseUp(MouseEventArgs e) {
        base.OnMouseUp(e);
        if (mode != 0) {
            mode = 0; Capture = false;
            if (dirty) { CustomCell c = Current; if (c != null) c.Clamp(); RaiseChanged(); }
            dirty = false;
        }
    }
    protected override bool IsInputKey(Keys keyData) {
        Keys k = keyData & Keys.KeyCode;
        return k == Keys.Left || k == Keys.Right || k == Keys.Up || k == Keys.Down || base.IsInputKey(keyData);
    }
    protected override void OnKeyDown(KeyEventArgs e) {
        base.OnKeyDown(e);
        CustomCell c = Current;
        if (e.KeyCode == Keys.Delete || e.KeyCode == Keys.Back) { DeleteSelected(); e.Handled = true; return; }
        if (e.Control && e.KeyCode == Keys.D) { DuplicateSelected(); e.Handled = true; return; }
        if (e.Control && e.KeyCode == Keys.Z) { Undo(); e.Handled = true; return; }
        if (c == null) return;
        float st = e.Shift ? 1f : (snap > 0f ? snap : 0.25f); float dx = 0f, dy = 0f;
        if (e.KeyCode == Keys.Left) dx = -st; else if (e.KeyCode == Keys.Right) dx = st; else if (e.KeyCode == Keys.Up) dy = -st; else if (e.KeyCode == Keys.Down) dy = st; else return;
        Push(); c.X += dx; c.Y += dy; c.Clamp(); FitInside(c);
        e.Handled = true; Invalidate(); RaiseChanged();
    }

    // ----- drawing -----
    static string Pretty(string lab) {
        switch (lab) { case "#up": return "↑"; case "#dn": return "↓"; case "#lt": return "←"; case "#rt": return "→"; }
        return lab;
    }
    static GraphicsPath RoundRect(RectangleF r, float rad) {
        var p = new GraphicsPath();
        float d = Math.Max(0.1f, Math.Min(rad * 2f, Math.Min(r.Width, r.Height)));
        p.AddArc(r.X, r.Y, d, d, 180, 90); p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90); p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        p.CloseFigure(); return p;
    }
    static Color Hex(string h, Color def) {
        if (string.IsNullOrEmpty(h) || h.Length != 7 || h[0] != '#') return def;
        try { return Color.FromArgb(Convert.ToInt32(h.Substring(1, 2), 16), Convert.ToInt32(h.Substring(3, 2), 16), Convert.ToInt32(h.Substring(5, 2), 16)); } catch (FormatException) { return def; }
    }
    protected override void OnPaint(PaintEventArgs pe) {
        Graphics g = pe.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias; g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
        g.Clear(BackColor);
        // grid: a line per key unit, dots on the snap step
        using (var pen = new Pen(Color.FromArgb(34, 255, 255, 255), 1f)) {
            for (float x = 0f; x <= Width; x += Zoom) g.DrawLine(pen, x, 0, x, Height);
            for (float y = 0f; y <= Height; y += Zoom) g.DrawLine(pen, 0, y, Width, y);
        }
        if (snap > 0f && snap < 1f && Zoom * snap >= 6f) {
            using (var b = new SolidBrush(Color.FromArgb(40, 255, 255, 255))) {
                for (float x = 0f; x <= Width; x += Zoom * snap) for (float y = 0f; y <= Height; y += Zoom * snap) g.FillRectangle(b, x - 0.5f, y - 0.5f, 1.5f, 1.5f);
            }
        }
        using (var font = Th.Semi(9f))
        using (var small = Th.Mk("Inter Medium", 7.5f, FontStyle.Regular)) {
            for (int i = 0; i < cells.Count; i++) {
                CustomCell c = cells[i]; RectangleF r = Px(c); r.Inflate(-1.5f, -1.5f);
                Color edge = Hex(c.Color, Color.FromArgb(235, 235, 240));
                GraphicsPath path;
                if (c.Shape == 1) { path = new GraphicsPath(); path.AddEllipse(r); }
                else if (c.Shape == 7) path = RoundRect(r, Math.Min(r.Width, r.Height) / 2f);
                else path = RoundRect(r, 5f);
                using (path) {
                    using (var f = new SolidBrush(Color.FromArgb(i == sel ? 54 : 34, edge.R, edge.G, edge.B))) g.FillPath(f, path);
                    using (var pn = new Pen(edge, 1.6f)) g.DrawPath(pn, path);
                }
                string lab = c.Label.Length > 0 ? c.Label : (c.Code == 0 ? "" : Pretty(OverlayRenderer.CustomLabel(c.Code, 0)));
                if (lab.Length > 0) {
                    Font ff = (lab.Length > 3 || r.Width < 30f) ? small : font;
                    using (var br = new SolidBrush(Color.FromArgb(240, 240, 245)))
                    using (var sf = new StringFormat()) { sf.Alignment = StringAlignment.Center; sf.LineAlignment = StringAlignment.Center; sf.Trimming = StringTrimming.None; sf.FormatFlags = StringFormatFlags.NoWrap; g.DrawString(lab, ff, br, r, sf); }
                }
            }
            // selection: accent outline + four corner handles
            CustomCell s = Current;
            if (s != null) {
                RectangleF r = Px(s);
                using (var pn = new Pen(Color.FromArgb(0, 217, 255), 1.6f) { DashStyle = DashStyle.Dash }) g.DrawRectangle(pn, r.X, r.Y, r.Width, r.Height);
                var pts = new PointF[] { new PointF(r.Left, r.Top), new PointF(r.Right, r.Top), new PointF(r.Left, r.Bottom), new PointF(r.Right, r.Bottom) };
                foreach (PointF p in pts) {
                    var hr = new RectangleF(p.X - HandleSize / 2f, p.Y - HandleSize / 2f, HandleSize, HandleSize);
                    using (var b = new SolidBrush(Color.White)) g.FillRectangle(b, hr);
                    using (var pn = new Pen(Color.FromArgb(0, 217, 255), 1.6f)) g.DrawRectangle(pn, hr.X, hr.Y, hr.Width, hr.Height);
                }
                string info = s.X.ToString("0.##") + ", " + s.Y.ToString("0.##") + "   " + s.W.ToString("0.##") + " x " + s.H.ToString("0.##");
                using (var br = new SolidBrush(Color.FromArgb(150, 255, 255, 255))) g.DrawString(info, small, br, 6f, Height - 18f);
            } else if (cells.Count == 0) {
                using (var br = new SolidBrush(Color.FromArgb(120, 255, 255, 255)))
                using (var sf = new StringFormat()) { sf.Alignment = StringAlignment.Center; sf.LineAlignment = StringAlignment.Center; g.DrawString(global::L.T("Add a key, or pick a template"), font, br, new RectangleF(0, 0, Width, Height), sf); }
            }
        }
        using (var pn = new Pen(Color.FromArgb(60, 255, 255, 255), 1f)) g.DrawRectangle(pn, 0, 0, Width - 1, Height - 1);
    }
}
