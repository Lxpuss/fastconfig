// Stick and trigger response shaping (pure maths, no UI, no controller access). Used by the Controller page graph and
// live view, and by the crosshair "follow the right stick" loop (Update-PadFollow). Mirrors nothing in the game:
// FastConfig only reads the pad, so a game never receives these shaped values.
//
// Stick (radial):  m = |(x, y)|;  m <= inner -> 0;  t = clamp01((m - inner) / (outer - inner));  out = t ^ E(curve)
//   E(curve) = 2 ^ (curve / 50), curve -100..100: 0 = linear, > 0 = slow near the centre (precise), < 0 = fast start.
// Trigger:  v <= dead -> 0;  out = clamp01((v - dead) / (1 - dead));  pressed = v >= threshold.
using System;
using System.Drawing;

public class StickTune {
    public float Inner = 0.10f, Outer = 1f; public int Curve = 0; public bool Enabled = true;
    public StickTune() { }
    public StickTune(int innerPct, int outerPct, int curve) { Set(innerPct, outerPct, curve); }
    // Values are clamped: inner 0..40 %, outer 50..100 % and at least 10 points above inner, curve -100..100.
    public void Set(int innerPct, int outerPct, int curve) {
        int i = Math.Max(0, Math.Min(40, innerPct));
        int o = Math.Max(50, Math.Min(100, outerPct)); if (o < i + 10) o = i + 10;
        Inner = i / 100f; Outer = o / 100f; Curve = Math.Max(-100, Math.Min(100, curve));
    }
}

public static class PadCurve {
    public static StickTune Left = new StickTune(), Right = new StickTune();
    public static bool Ready;            // set once the saved settings were pushed (Sync-PadTune)
    public static bool CrossUsesCurve;   // crosshair follow uses the right stick curve

    public static double Exponent(int curve) { return Math.Pow(2.0, Math.Max(-100, Math.Min(100, curve)) / 50.0); }

    // Magnitude 0..1 in, 0..1 out.
    public static float Shape1(float m, float inner, float outer, int curve) {
        if (m <= inner || m <= 0f) return 0f;
        float span = Math.Max(0.01f, outer - inner);
        double t = Math.Min(1.0, (m - inner) / span);
        return (float)Math.Pow(t, Exponent(curve));
    }
    public static float Shape1(float m, StickTune s) { return Shape1(m, s.Inner, s.Outer, s.Curve); }

    // Both axes, direction kept.
    public static PointF Shape(float x, float y, StickTune s) {
        double m = Math.Sqrt(x * x + y * y);
        if (m < 1e-6) return PointF.Empty;
        float o = Shape1((float)Math.Min(1.0, m), s);
        return new PointF((float)(x / m * o), (float)(y / m * o));
    }
    // Right stick for the crosshair: unchanged when the curve is not used there.
    public static PointF ForCrosshair(float x, float y) {
        if (!CrossUsesCurve || !Right.Enabled) return new PointF(x, y);
        return Shape(x, y, Right);
    }
    public static PointF ApplyLeft(float x, float y) { return Left.Enabled ? Shape(x, y, Left) : new PointF(x, y); }
    public static PointF ApplyRight(float x, float y) { return Right.Enabled ? Shape(x, y, Right) : new PointF(x, y); }

    public static float Trigger(float v, float dead) {
        if (v <= dead) return 0f;
        return (float)Math.Min(1.0, (v - dead) / Math.Max(0.01, 1.0 - dead));
    }
}
