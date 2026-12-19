// Stick drift counter for FastConfig's OWN stick-follow crosshair (it never changes what a game receives from the pad).
// The right stick is read, the resting offset measured for that controller is taken away, and whatever is left inside
// the ignore zone counts as zero; outside it the travel is stretched back to the full 0..1. Per controller (XInput slot).
using System;

public static class DriftFix {
    public static bool On;                                   // master switch (settings.padDriftOn)
    public static float DefaultIgnore = 0.05f;               // used for a controller with no measure of its own
    public static readonly float[] OffX = new float[4], OffY = new float[4], Ignore = new float[4];
    public static readonly bool[] Has = new bool[4];
    public static void Reset() { On = false; DefaultIgnore = 0.05f; for (int i = 0; i < 4; i++) { OffX[i] = OffY[i] = Ignore[i] = 0; Has[i] = false; } }
    public static void Set(int slot, float offX, float offY, float ignore) {
        if (slot < 0 || slot > 3) return;
        OffX[slot] = Math.Max(-0.5f, Math.Min(0.5f, offX)); OffY[slot] = Math.Max(-0.5f, Math.Min(0.5f, offY));
        Ignore[slot] = Math.Max(0f, Math.Min(0.2f, ignore)); Has[slot] = true;
    }
    public static void Clear(int slot) { if (slot >= 0 && slot <= 3) { OffX[slot] = OffY[slot] = Ignore[slot] = 0; Has[slot] = false; } }
    // slot < 0 = the pad PadScan reads now (0 when none).
    public static void Apply(float x, float y, int slot, out float ox, out float oy) {
        ox = x; oy = y;
        if (!On) return;
        int s = slot < 0 ? PadScan.Index : slot; if (s < 0 || s > 3) s = 0;
        float cx = Has[s] ? OffX[s] : 0f, cy = Has[s] ? OffY[s] : 0f, ig = Has[s] ? Ignore[s] : DefaultIgnore;
        float dx = x - cx, dy = y - cy, m = (float)Math.Sqrt(dx * dx + dy * dy);
        if (m <= ig || m < 1e-6f) { ox = 0; oy = 0; return; }
        // travel left in that direction from the resting spot to the rim (a pad resting off-centre reaches 1 on one side sooner)
        float ux = dx / m, uy = dy / m, b = cx * ux + cy * uy, disc = b * b - (cx * cx + cy * cy) + 1f;
        float reach = disc > 0 ? -b + (float)Math.Sqrt(disc) : 1f;
        float o = Math.Min(1f, (m - ig) / Math.Max(0.05f, reach - ig));
        ox = ux * o; oy = uy * o;
    }
}
