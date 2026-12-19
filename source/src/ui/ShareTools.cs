// Small pixel tools for the crosshair extras (C# 5): "Generate a crosshair from a picture". Pure functions on bitmaps:
// no file access, no network, nothing kept. PowerShell (src\core\CrossExtras.ps1) checks the file bytes first.
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;

public static class CrossImageGen {
    public const int MaxSource = 4096;

    // Decodes a picture from bytes into a 32 bit ARGB copy (the stream is not kept). Returns null when it is not a picture.
    public static Bitmap Load(byte[] bytes) {
        if (bytes == null || bytes.Length < 8) return null;
        try {
            using (var ms = new MemoryStream(bytes))
            using (Image img = Image.FromStream(ms, false, true)) {
                if (img.Width < 1 || img.Height < 1 || img.Width > MaxSource || img.Height > MaxSource) return null;
                var bmp = new Bitmap(img.Width, img.Height, PixelFormat.Format32bppArgb);
                using (Graphics g = Graphics.FromImage(bmp)) { g.Clear(Color.Transparent); g.DrawImage(img, 0, 0, img.Width, img.Height); }
                return bmp;
            }
        } catch (Exception) { return null; }
    }

    // True when the picture has real transparency (more than 2 % of its pixels are not opaque): then the cut-out follows the
    // alpha channel, otherwise it follows the brightness.
    public static bool HasAlpha(Bitmap src) {
        int w = src.Width, h = src.Height, step = Math.Max(1, (int)Math.Sqrt((double)w * h / 40000.0)), n = 0, t = 0;
        BitmapData d = src.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        try {
            byte[] row = new byte[d.Stride];
            for (int y = 0; y < h; y += step) {
                System.Runtime.InteropServices.Marshal.Copy(new IntPtr(d.Scan0.ToInt64() + (long)y * d.Stride), row, 0, d.Stride);
                for (int x = 0; x < w; x += step) { t++; if (row[x * 4 + 3] < 250) n++; }
            }
        } finally { src.UnlockBits(d); }
        return t > 0 && n * 50 > t;
    }

    // Cuts the picture out: ink = dark pixels (or opaque pixels when the picture has transparency), 'invert' flips it.
    // The result is at most 'size' px on its longer side (even width and height, so the centre stays exact), the ink in
    // the colour 'rgb', everything else transparent; 'outline' adds a crisp 1 px black edge around the ink.
    // 'ink' = number of ink pixels (0 = nothing left: the caller says so).
    public static Bitmap Process(Bitmap src, int threshold, bool invert, bool outline, int size, int rgb, out int ink) {
        ink = 0;
        if (src == null) return null;
        size = Math.Max(8, Math.Min(128, size));
        threshold = Math.Max(1, Math.Min(254, threshold));
        int pad = outline ? 1 : 0, inner = size - 2 * pad;
        if (inner < 4) inner = 4;
        double sc = Math.Min((double)inner / src.Width, (double)inner / src.Height);
        int w = Math.Max(1, (int)Math.Round(src.Width * sc)), h = Math.Max(1, (int)Math.Round(src.Height * sc));
        int ow = w + 2 * pad, oh = h + 2 * pad;
        if ((ow & 1) == 1) ow++; if ((oh & 1) == 1) oh++;
        bool alphaMode = HasAlpha(src);
        // 1) scale on a white / transparent background so the cut-out sees what the player sees
        var small = new Bitmap(w, h, PixelFormat.Format32bppArgb);
        using (Graphics g = Graphics.FromImage(small)) {
            g.Clear(Color.Transparent);
            g.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = System.Drawing.Drawing2D.PixelOffsetMode.HighQuality;
            g.DrawImage(src, new Rectangle(0, 0, w, h), 0, 0, src.Width, src.Height, GraphicsUnit.Pixel);
        }
        bool[,] mask = new bool[ow, oh];
        int offX = (ow - w) / 2, offY = (oh - h) / 2;
        BitmapData d = small.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        try {
            byte[] px = new byte[d.Stride * h];
            System.Runtime.InteropServices.Marshal.Copy(d.Scan0, px, 0, px.Length);
            for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
                int i = y * d.Stride + x * 4; int b = px[i], gr = px[i + 1], r = px[i + 2], a = px[i + 3];
                bool on;
                if (alphaMode) on = a >= threshold;
                else { int lum = (int)(0.299 * r + 0.587 * gr + 0.114 * b); on = a > 127 && lum < threshold; }
                if (invert) on = !on;
                if (on) { mask[x + offX, y + offY] = true; ink++; }
            }
        } finally { small.UnlockBits(d); small.Dispose(); }
        // 2) paint: ink colour, then the crisp outline on the 8 neighbours of the ink
        var res = new Bitmap(ow, oh, PixelFormat.Format32bppArgb);
        int fill = unchecked((int)(0xFF000000u | (uint)(rgb & 0xFFFFFF)));
        int edge = unchecked((int)0xFF000000u);
        BitmapData od = res.LockBits(new Rectangle(0, 0, ow, oh), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
        try {
            int[] outp = new int[(od.Stride / 4) * oh];
            int stride = od.Stride / 4;
            for (int y = 0; y < oh; y++) for (int x = 0; x < ow; x++) {
                if (mask[x, y]) { outp[y * stride + x] = fill; continue; }
                if (!outline) continue;
                bool near = false;
                for (int dy = -1; dy <= 1 && !near; dy++) for (int dx = -1; dx <= 1; dx++) {
                    int nx = x + dx, ny = y + dy;
                    if (nx >= 0 && ny >= 0 && nx < ow && ny < oh && mask[nx, ny]) { near = true; break; }
                }
                if (near) outp[y * stride + x] = edge;
            }
            System.Runtime.InteropServices.Marshal.Copy(outp, 0, od.Scan0, outp.Length);
        } finally { res.UnlockBits(od); }
        return res;
    }

    // Preview helper: the result over a flat background (dark, light or grass), scaled up with hard pixels.
    public static Bitmap Compose(Bitmap cut, int zoom, int bgRgb) {
        if (cut == null) return null;
        zoom = Math.Max(1, Math.Min(8, zoom));
        var bmp = new Bitmap(cut.Width * zoom, cut.Height * zoom, PixelFormat.Format32bppArgb);
        using (Graphics g = Graphics.FromImage(bmp)) {
            g.Clear(Color.FromArgb(255, Color.FromArgb(bgRgb & 0xFFFFFF)));
            g.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.NearestNeighbor; g.PixelOffsetMode = System.Drawing.Drawing2D.PixelOffsetMode.Half;
            g.DrawImage(cut, new Rectangle(0, 0, bmp.Width, bmp.Height), 0, 0, cut.Width, cut.Height, GraphicsUnit.Pixel);
        }
        return bmp;
    }

    // PNG bytes of a bitmap (for saving through the checked path).
    public static byte[] ToPng(Bitmap bmp) {
        using (var ms = new MemoryStream()) { bmp.Save(ms, ImageFormat.Png); return ms.ToArray(); }
    }
}
