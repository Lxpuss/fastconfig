// Two-line list (title + note, optional dot, badge and right-aligned text) and a picker dialog built on it.
// Used by the Games page (game profiles, running processes) and the History page.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.Windows.Forms;

public class RichItem {
    public string Title = "", Note = "", Right = "", Badge = "";
    public Color Dot = Color.Empty;
    public bool Dim;
    public string Exe = "";   // process / file name: the list draws that app's own icon (RichList.Icons)
}

// The real icon of an app, by process name ("discord") or exe name: from the file of a running process, else the
// Windows "App Paths" registration. Only hits are cached (an app that is not open now may be next time).
public static class AppIcons {
    static Dictionary<string, Bitmap> cache = new Dictionary<string, Bitmap>(StringComparer.OrdinalIgnoreCase);
    static Font lf;
    public static string PathOf(string exe) {
        string n = (exe ?? "").Trim();
        if (n.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)) n = n.Substring(0, n.Length - 4);
        if (n.Length == 0) return null;
        if (File.Exists(exe)) return exe;
        try {
            foreach (var p in System.Diagnostics.Process.GetProcessesByName(n)) {
                try { string f = p.MainModule.FileName; if (!string.IsNullOrEmpty(f) && File.Exists(f)) return f; } catch { } finally { p.Dispose(); }
            }
        } catch { }
        foreach (var root in new Microsoft.Win32.RegistryKey[] { Microsoft.Win32.Registry.CurrentUser, Microsoft.Win32.Registry.LocalMachine }) {
            try {
                using (var k = root.OpenSubKey(@"SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\" + n + ".exe")) {
                    string v = k == null ? null : k.GetValue("") as string;
                    if (!string.IsNullOrEmpty(v)) { v = v.Trim('"'); if (File.Exists(v)) return v; }
                }
            } catch { }
        }
        return null;
    }
    // 32 px bitmap of the app icon, or null (no file / no icon): the caller draws a letter tile instead.
    public static Bitmap For(string exe) {
        if (string.IsNullOrEmpty(exe)) return null;
        Bitmap bm;
        lock (cache) { if (cache.TryGetValue(exe, out bm)) return bm; }
        try {
            string path = PathOf(exe); if (path == null) return null;
            using (Icon ic = Icon.ExtractAssociatedIcon(path)) {
                if (ic == null) return null;
                bm = new Bitmap(32, 32, System.Drawing.Imaging.PixelFormat.Format32bppArgb);
                using (var g = Graphics.FromImage(bm)) { g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality; using (var src = ic.ToBitmap()) g.DrawImage(src, new Rectangle(0, 0, 32, 32)); }
                lock (cache) { cache[exe] = bm; }
                return bm;
            }
        } catch { return null; }
    }
    // Icon tile at r: the app icon, else a rounded tile with the first letter.
    public static void Draw(Graphics g, string exe, string name, RectangleF r, bool dim) {
        Bitmap bm = For(exe);
        if (bm != null) {
            var st = g.Save(); g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            if (dim) { var cm = new System.Drawing.Imaging.ColorMatrix(); cm.Matrix33 = 0.45f; using (var ia = new System.Drawing.Imaging.ImageAttributes()) { ia.SetColorMatrix(cm); g.DrawImage(bm, Rectangle.Round(r), 0, 0, bm.Width, bm.Height, GraphicsUnit.Pixel, ia); } }
            else g.DrawImage(bm, r);
            g.Restore(st); return;
        }
        using (var p = Th.Cut(r, 8)) using (var b = new SolidBrush(Th.Card2)) using (var pen = new Pen(Th.Line)) { g.FillPath(b, p); g.DrawPath(pen, p); }
        string l = string.IsNullOrEmpty(name) ? "?" : name.Substring(0, 1).ToUpperInvariant();
        using (var b = new SolidBrush(Th.Muted)) using (var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center }) { if (lf == null) lf = Th.H(10f); g.DrawString(l, lf, b, r, sf); }
    }
}

public class RichList : Control {
    public List<RichItem> Items = new List<RichItem>();
    public int ItemH = 56;
    public bool Selectable = true;
    public bool Icons;   // each row starts with its app icon (RichItem.Exe)
    public string Empty = "";
    int sel = -1, hover = -1, top = 0;
    Font fTitle = Th.F(10f, FontStyle.Regular), fSel = Th.Semi(10f), fNote = Th.F(8.5f, FontStyle.Regular), fBadge = Th.Semi(7.5f);
    public event EventHandler SelectionChangeCommitted;
    public event EventHandler ItemActivated;

    public RichList() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        Size = new Size(300, 300);
    }
    public void Add(string title, string note, string right, string badge, int dotArgb, bool dim) {
        var it = new RichItem(); it.Title = title ?? ""; it.Note = note ?? ""; it.Right = right ?? ""; it.Badge = badge ?? ""; it.Dim = dim;
        it.Dot = dotArgb == 0 ? Color.Empty : Color.FromArgb(dotArgb);
        Items.Add(it);
    }
    public void AddApp(string title, string note, string exe, string badge, bool dim) {
        Add(title, note, "", badge, 0, dim); Items[Items.Count - 1].Exe = exe ?? title; Icons = true;
    }
    public void Clear() { Items.Clear(); hover = -1; Invalidate(); }
    public void MarkSelected() { if (sel >= top && sel < Items.Count) Fx.Mark(this, new Rectangle(0, (sel - top) * ItemH, Width, ItemH)); }
    public void Done() { top = Math.Max(0, Math.Min(top, MaxTop)); if (sel >= Items.Count) sel = Items.Count - 1; Invalidate(); }
    public int SelectedIndex {
        get { return sel; }
        set { sel = (value >= -1 && value < Items.Count) ? value : -1; if (sel >= 0) Reveal(sel); Invalidate(); }
    }
    int Rows { get { return Math.Max(1, Height / ItemH); } }
    int MaxTop { get { return Math.Max(0, Items.Count - Rows); } }
    void Reveal(int i) { if (i < top) top = i; else if (i >= top + Rows) top = i - Rows + 1; top = Math.Max(0, Math.Min(top, MaxTop)); }
    int At(int y) { int i = y / ItemH + top; return (i >= 0 && i < Items.Count) ? i : -1; }

    protected override void OnMouseMove(MouseEventArgs e) { int h = Selectable ? At(e.Y) : -1; if (h != hover) { hover = h; Cursor = h >= 0 ? Cursors.Hand : Cursors.Default; Invalidate(); } base.OnMouseMove(e); }
    protected override void OnMouseLeave(EventArgs e) { hover = -1; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseWheel(MouseEventArgs e) { top = Math.Max(0, Math.Min(MaxTop, top + (e.Delta < 0 ? 1 : -1))); Invalidate(); base.OnMouseWheel(e); }
    protected override void OnMouseUp(MouseEventArgs e) {
        int i = At(e.Y);
        if (Selectable && e.Button == MouseButtons.Left && i >= 0) { sel = i; Invalidate(); if (SelectionChangeCommitted != null) SelectionChangeCommitted(this, EventArgs.Empty); }
        base.OnMouseUp(e);
    }
    protected override void OnMouseDoubleClick(MouseEventArgs e) {
        if (Selectable && At(e.Y) >= 0 && ItemActivated != null) ItemActivated(this, EventArgs.Empty);
        base.OnMouseDoubleClick(e);
    }

    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics; Th.Hq(g);
        Th.Back(g, this);
        if (Items.Count == 0) {
            if (Empty.Length > 0) using (var b = new SolidBrush(Th.Muted)) using (var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
                g.DrawString(Empty, fNote, b, new RectangleF(0, 0, Width, Math.Min(Height, 120)), sf);
            return;
        }
        bool bar = Items.Count > Rows;
        float w = Width - (bar ? 10 : 0);
        var noWrap = new StringFormat { FormatFlags = StringFormatFlags.NoWrap, Trimming = StringTrimming.EllipsisCharacter, LineAlignment = StringAlignment.Center };
        for (int i = top; i < Items.Count; i++) {
            float y = (i - top) * ItemH; if (y > Height) break;
            RichItem it = Items[i];
            bool s = Selectable && i == sel;
            RectangleF r = new RectangleF(0, y + 2, w, ItemH - 4);
            if (s || i == hover) using (var p = Th.Slant(r)) using (var b = new SolidBrush(s ? Th.Card2 : Th.Mix(Th.Card, Th.Card2, 0.5f))) g.FillPath(b, p);
            if (s) using (var p = Th.Slash(r.X, r.Y, 4f, r.Height, Math.Min(10f, r.Height * 0.2f))) using (var b = Th.AccentBrush(r)) g.FillPath(b, p);
            else if (!Selectable && i > top) using (var pen = new Pen(Th.Line)) g.DrawLine(pen, 14, y, w - 14, y);
            float x = 16;
            if (Icons) { AppIcons.Draw(g, it.Exe, it.Title, new RectangleF(14, y + (ItemH - 28) / 2f, 28, 28), it.Dim); x += 40; }
            if (it.Dot.A > 0) {
                float cy = y + ItemH / 2f;
                using (var gp = new GraphicsPath()) {
                    gp.AddEllipse(x, cy - 4.5f, 9, 9);
                    if (!it.Dim) Th.Glow(g, gp, it.Dot, 4, 0.55f);
                    using (var b = new SolidBrush(it.Dim ? Th.Mix(it.Dot, Th.Card, 0.55f) : it.Dot)) g.FillPath(b, gp);
                }
                x += 22;
            }
            // right side: text, then badge to its left
            float right = w - 14;
            if (it.Right.Length > 0) {
                SizeF rs = g.MeasureString(it.Right, fNote);
                using (var b = new SolidBrush(Th.Muted)) g.DrawString(it.Right, fNote, b, new RectangleF(right - rs.Width, y, rs.Width + 2, ItemH), noWrap);
                right -= rs.Width + 10;
            }
            if (it.Badge.Length > 0) {
                SizeF bs = g.MeasureString(it.Badge, fBadge);
                RectangleF br = new RectangleF(right - bs.Width - 12, y + (ItemH - 20) / 2f, bs.Width + 12, 20);
                using (var p = Th.Slant(br)) using (var b = new SolidBrush(Th.Card2)) using (var pen = new Pen(Th.Line)) { g.FillPath(b, p); g.DrawPath(pen, p); }
                using (var b = new SolidBrush(Th.Mix(Th.Muted, Th.Text, 0.4f))) using (var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
                    g.DrawString(it.Badge, fBadge, b, br, sf);
                right = br.X - 8;
            }
            float tw = Math.Max(20, right - x);
            bool two = it.Note.Length > 0;
            using (var b = new SolidBrush(it.Dim ? Th.Muted : (s ? Th.Text : Th.Mix(Th.Muted, Th.Text, 0.85f))))
                g.DrawString(it.Title, s ? fSel : fTitle, b, new RectangleF(x, two ? y + 8 : y, tw, two ? 22 : ItemH), noWrap);
            if (two) using (var b = new SolidBrush(Th.Mix(Th.Muted, Th.Card, it.Dim ? 0.35f : 0f)))
                g.DrawString(it.Note, fNote, b, new RectangleF(x, y + 29, tw, 18), noWrap);
        }
        if (bar) {
            float h = Height * Rows / (float)Items.Count, ty = (Height - h) * top / (float)Math.Max(1, MaxTop);
            using (var p = Th.Round(new RectangleF(Width - 4, ty + 2, 3, h - 4), 1.5f)) using (var b = new SolidBrush(Th.Line)) g.FillPath(b, p);
        }
    }
}

// Pick one row from a list (double-click or the confirm button). Returns the index, or -1.
public static class Picker {
    public static int Pick(Form owner, string title, string sub, string[] titles, string[] notes, string[] badges, string ok, string empty) { return Pick(owner, title, sub, titles, notes, badges, ok, empty, null); }
    // exes: process names, one per row, to draw each app's own icon (null = no icons)
    public static int Pick(Form owner, string title, string sub, string[] titles, string[] notes, string[] badges, string ok, string empty, string[] exes) {
        int result = -1;
        using (var f = new ThemedDialog()) {
            f.FormBorderStyle = FormBorderStyle.None; f.ShowInTaskbar = false; f.KeyPreview = true;
            f.StartPosition = (owner != null && owner.Visible) ? FormStartPosition.CenterParent : FormStartPosition.CenterScreen;
            f.BackColor = Th.Card; f.Font = Th.F(9.5f, FontStyle.Regular); f.ClientSize = new Size(500, 470);
            var t = new Label(); t.Text = title; t.Font = ThemedDialog.TitleFont; t.ForeColor = Th.Text; t.BackColor = Th.Card; t.UseMnemonic = false; t.SetBounds(22, 18, 456, 26); f.Controls.Add(t);
            var m = new Label(); m.Text = sub; m.ForeColor = Th.Muted; m.BackColor = Th.Card; m.UseMnemonic = false; m.SetBounds(22, 48, 456, 20); f.Controls.Add(m);
            var list = new RichList(); list.SetBounds(14, 80, 472, 316); list.Empty = empty ?? ""; f.Controls.Add(list);
            for (int i = 0; i < titles.Length; i++) {
                list.Add(titles[i], notes != null && i < notes.Length ? notes[i] : "", "", badges != null && i < badges.Length ? badges[i] : "", 0, false);
                if (exes != null && i < exes.Length) { list.Items[i].Exe = exes[i]; list.Icons = true; }
            }
            if (titles.Length > 0) list.SelectedIndex = 0;
            var yes = new TButton(); yes.Text = ok; yes.Primary = true; yes.Enabled = titles.Length > 0;
            int yw = TextRenderer.MeasureText(ok, f.Font).Width + 44; yes.SetBounds(478 - yw, 414, yw, 36); f.Controls.Add(yes);
            var no = new TButton(); no.Text = L.T("Cancel"); no.SetBounds(478 - yw - 8 - 100, 414, 100, 36); f.Controls.Add(no);
            yes.Click += delegate { if (list.SelectedIndex >= 0) { result = list.SelectedIndex; f.DialogResult = DialogResult.OK; } };
            no.Click += delegate { f.DialogResult = DialogResult.Cancel; };
            list.ItemActivated += delegate { if (list.SelectedIndex >= 0) { result = list.SelectedIndex; f.DialogResult = DialogResult.OK; } };
            f.KeyDown += delegate(object s, KeyEventArgs e) { if (e.KeyCode == Keys.Escape) { result = -1; f.DialogResult = DialogResult.Cancel; } };
            f.ShowOver(owner);
        }
        return result;
    }
}
