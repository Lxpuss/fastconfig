// Optimization > Boost: the one Windows setting PowerShell cannot reach on its own (mouse acceleration).
// Changed in memory only (no SPIF_UPDATEINIFILE): a sign-out or a restart always brings the saved value back.
using System;
using System.Runtime.InteropServices;

public static class BoostNative {
    [DllImport("user32.dll", SetLastError = true)]
    static extern bool SystemParametersInfo(int action, int param, int[] vparam, int winIni);
    const int SPI_GETMOUSE = 0x0003, SPI_SETMOUSE = 0x0004;

    // { threshold1, threshold2, acceleration }; acceleration 0 = "Enhance pointer precision" off. null if unreadable.
    public static int[] GetMouse() {
        int[] v = new int[3];
        return SystemParametersInfo(SPI_GETMOUSE, 0, v, 0) ? v : null;
    }
    public static bool SetMouse(int t1, int t2, int accel) {
        if (t1 < 0 || t1 > 20 || t2 < 0 || t2 > 20 || accel < 0 || accel > 2) return false;
        return SystemParametersInfo(SPI_SETMOUSE, 0, new int[] { t1, t2, accel }, 0);
    }
}
