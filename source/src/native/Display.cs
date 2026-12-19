// Tryhard Switch - acces natif a l'affichage Windows (resolution, frequence, etirement, gamma), par ecran.
// Tout est temporaire : aucun changement n'est ecrit dans le registre (pas de CDS_UPDATEREGISTRY),
// un redemarrage de Windows remet donc toujours l'ecran comme avant.
// device = nom Windows de l'ecran ("\\.\DISPLAY2") ; null ou "" = l'ecran principal.
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class Display
{
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
    public struct DEVMODE
    {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
        public short dmSpecVersion; public short dmDriverVersion; public short dmSize; public short dmDriverExtra;
        public int dmFields;
        public int dmPositionX; public int dmPositionY; public int dmDisplayOrientation; public int dmDisplayFixedOutput;
        public short dmColor; public short dmDuplex; public short dmYResolution; public short dmTTOption; public short dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
        public short dmLogPixels;
        public int dmBitsPerPel; public int dmPelsWidth; public int dmPelsHeight; public int dmDisplayFlags; public int dmDisplayFrequency;
        public int dmICMMethod; public int dmICMIntent; public int dmMediaType; public int dmDitherType;
        public int dmReserved1; public int dmReserved2; public int dmPanningWidth; public int dmPanningHeight;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
    public struct DISPLAY_DEVICE
    {
        public int cb;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceString;
        public int StateFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceID;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceKey;
    }

    [DllImport("user32.dll", CharSet = CharSet.Ansi)] static extern bool EnumDisplaySettings(string dev, int mode, ref DEVMODE dm);
    [DllImport("user32.dll", CharSet = CharSet.Ansi)] static extern bool EnumDisplayDevices(string dev, int i, ref DISPLAY_DEVICE dd, int flags);
    [DllImport("user32.dll", EntryPoint = "ChangeDisplaySettingsA", CharSet = CharSet.Ansi)] static extern int ChangeDisplaySettings_(ref DEVMODE dm, int flags);
    [DllImport("user32.dll", EntryPoint = "ChangeDisplaySettingsA")] static extern int ChangeDisplaySettingsNull_(IntPtr dm, int flags);
    [DllImport("user32.dll", EntryPoint = "ChangeDisplaySettingsExA", CharSet = CharSet.Ansi)] static extern int ChangeDisplaySettingsEx_(string dev, ref DEVMODE dm, IntPtr hwnd, int flags, IntPtr lParam);
    [DllImport("user32.dll", EntryPoint = "ChangeDisplaySettingsExA", CharSet = CharSet.Ansi)] static extern int ChangeDisplaySettingsExNull_(string dev, IntPtr dm, IntPtr hwnd, int flags, IntPtr lParam);
    [DllImport("gdi32.dll", EntryPoint = "SetDeviceGammaRamp")] static extern bool SetDeviceGammaRamp_(IntPtr hdc, ushort[] ramp);
    [DllImport("gdi32.dll", EntryPoint = "GetDeviceGammaRamp")] static extern bool GetDeviceGammaRamp_(IntPtr hdc, ushort[] ramp);
    [DllImport("gdi32.dll", CharSet = CharSet.Ansi)] static extern IntPtr CreateDC(string driver, string device, string output, IntPtr init);
    [DllImport("gdi32.dll")] static extern bool DeleteDC(IntPtr dc);
    [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr h);
    [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr h, IntPtr dc);

    // Test lock: a run with its own data folder (TRYHARD_DATA: tests, screenshots) never changes the real screen.
    // Colours are only remembered in memory there. TRYHARD_REAL_DISPLAY=1 lifts the lock for a deliberate real test.
    static readonly bool Locked = !string.IsNullOrEmpty(Environment.GetEnvironmentVariable("TRYHARD_DATA"))
        && Environment.GetEnvironmentVariable("TRYHARD_REAL_DISPLAY") != "1";
    static ushort[] fakeRamp;
    static bool SetDeviceGammaRamp(IntPtr dc, ushort[] r) { if (Locked) { fakeRamp = (ushort[])r.Clone(); return true; } return SetDeviceGammaRamp_(dc, r); }
    static bool GetDeviceGammaRamp(IntPtr dc, ushort[] r) { if (Locked && fakeRamp != null) { Array.Copy(fakeRamp, r, 768); return true; } return GetDeviceGammaRamp_(dc, r); }
    static int ChangeDisplaySettings(ref DEVMODE dm, int flags) { return Locked ? 0 : ChangeDisplaySettings_(ref dm, flags); }
    static int ChangeDisplaySettingsNull(IntPtr dm, int flags) { return Locked ? 0 : ChangeDisplaySettingsNull_(dm, flags); }
    static int ChangeDisplaySettingsEx(string dev, ref DEVMODE dm, IntPtr hwnd, int flags, IntPtr lp) { return Locked ? 0 : ChangeDisplaySettingsEx_(dev, ref dm, hwnd, flags, lp); }
    static int ChangeDisplaySettingsExNull(string dev, IntPtr dm, IntPtr hwnd, int flags, IntPtr lp) { return Locked ? 0 : ChangeDisplaySettingsExNull_(dev, dm, hwnd, flags, lp); }

    const int ENUM_CURRENT = -1;
    const int ENUM_REGISTRY = -2;
    const int DM_PELSWIDTH = 0x80000, DM_PELSHEIGHT = 0x100000, DM_FREQUENCY = 0x400000, DM_FIXEDOUTPUT = 0x20000000;
    const int ATTACHED_TO_DESKTOP = 0x1, PRIMARY_DEVICE = 0x4, MIRRORING_DRIVER = 0x8;

    static DEVMODE New() { var d = new DEVMODE(); d.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE)); return d; }
    static string Dev(string device) { return string.IsNullOrEmpty(device) ? null : device; }

    // Ecrans branches et actifs : { nom Windows, "1" si principal sinon "0", nom du moniteur }
    public static string[][] Monitors()
    {
        var list = new List<string[]>();
        for (int i = 0; i < 32; i++)
        {
            var dd = new DISPLAY_DEVICE(); dd.cb = Marshal.SizeOf(typeof(DISPLAY_DEVICE));
            if (!EnumDisplayDevices(null, i, ref dd, 0)) break;
            if ((dd.StateFlags & ATTACHED_TO_DESKTOP) == 0 || (dd.StateFlags & MIRRORING_DRIVER) != 0) continue;
            var mon = new DISPLAY_DEVICE(); mon.cb = Marshal.SizeOf(typeof(DISPLAY_DEVICE));
            string label = EnumDisplayDevices(dd.DeviceName, 0, ref mon, 0) ? (mon.DeviceString ?? "") : "";
            list.Add(new string[] { dd.DeviceName ?? "", (dd.StateFlags & PRIMARY_DEVICE) != 0 ? "1" : "0", label });
        }
        return list.ToArray();
    }

    // Tous les modes 32 bits proposes par le pilote : { largeur, hauteur, frequence }
    public static int[][] Modes() { return Modes(null); }
    public static int[][] Modes(string device)
    {
        var list = new List<int[]>(); var dm = New(); int i = 0;
        while (EnumDisplaySettings(Dev(device), i++, ref dm))
            if (dm.dmBitsPerPel == 32) list.Add(new int[] { dm.dmPelsWidth, dm.dmPelsHeight, dm.dmDisplayFrequency });
        return list.ToArray();
    }

    static int[] Get(string device, int which)
    {
        var dm = New(); EnumDisplaySettings(Dev(device), which, ref dm);
        return new int[] { dm.dmPelsWidth, dm.dmPelsHeight, dm.dmDisplayFrequency };
    }
    public static int[] Current() { return Get(null, ENUM_CURRENT); }
    public static int[] Current(string device) { return Get(device, ENUM_CURRENT); }
    // Reglage "normal" memorise par Windows (registre) : jamais modifie par l'appli.
    public static int[] Native() { return Get(null, ENUM_REGISTRY); }
    public static int[] Native(string device) { return Get(device, ENUM_REGISTRY); }

    // fixedOutput : 0 = comportement du pilote, 1 = etire plein ecran (DMDFO_STRETCH), 2 = centre
    // Retourne 0 si OK (DISP_CHANGE_SUCCESSFUL), sinon le code d'erreur Windows.
    public static int Set(int w, int h, int hz, int fixedOutput) { return Set(null, w, h, hz, fixedOutput); }
    public static int Set(string device, int w, int h, int hz, int fixedOutput)
    {
        var dm = New(); EnumDisplaySettings(Dev(device), ENUM_CURRENT, ref dm);
        dm.dmPelsWidth = w; dm.dmPelsHeight = h;
        dm.dmFields = DM_PELSWIDTH | DM_PELSHEIGHT;
        if (hz > 0) { dm.dmDisplayFrequency = hz; dm.dmFields |= DM_FREQUENCY; }
        if (fixedOutput > 0) { dm.dmDisplayFixedOutput = fixedOutput; dm.dmFields |= DM_FIXEDOUTPUT; }
        if (Dev(device) == null) return ChangeDisplaySettings(ref dm, 0);
        return ChangeDisplaySettingsEx(device, ref dm, IntPtr.Zero, 0, IntPtr.Zero);
    }

    // Remet le reglage enregistre dans Windows (tous les ecrans).
    public static int Restore() { return ChangeDisplaySettingsNull(IntPtr.Zero, 0); }
    // Remet le reglage enregistre dans Windows pour un seul ecran.
    public static int Restore(string device)
    {
        if (Dev(device) == null) return Restore();
        return ChangeDisplaySettingsExNull(device, IntPtr.Zero, IntPtr.Zero, 0, IntPtr.Zero);
    }

    public static ushort[] Ramp(double bri, double con, double gam)
    {
        var r = new ushort[768];
        for (int i = 0; i < 256; i++)
        {
            double v = Math.Pow(i / 255.0, 1.0 / gam);
            v = (v - 0.5) * con + 0.5 + bri;
            if (v < 0) v = 0; if (v > 1) v = 1;
            ushort s = (ushort)Math.Round(v * 65535);
            r[i] = s; r[256 + i] = s; r[512 + i] = s;
        }
        return r;
    }

    // Rampe de gamma logicielle : bri en [-1..1], con en [0.5..1.5], gam en [0.5..2.0].
    public static bool Gamma(double bri, double con, double gam) { return Gamma(null, bri, con, gam); }
    public static bool Gamma(string device, double bri, double con, double gam)
    {
        var r = Ramp(bri, con, gam);
        if (Dev(device) == null)
        {
            IntPtr dc = GetDC(IntPtr.Zero);
            bool ok = SetDeviceGammaRamp(dc, r);
            ReleaseDC(IntPtr.Zero, dc);
            return ok;
        }
        IntPtr hdc = CreateDC(null, device, null, IntPtr.Zero);
        if (hdc == IntPtr.Zero) return false;
        try { return SetDeviceGammaRamp(hdc, r); } finally { DeleteDC(hdc); }
    }

    // The ramp as it is now (768 values), null when unreadable.
    public static ushort[] GetRamp(string device)
    {
        var r = new ushort[768]; bool ok;
        if (Dev(device) == null) { IntPtr dc = GetDC(IntPtr.Zero); ok = GetDeviceGammaRamp(dc, r); ReleaseDC(IntPtr.Zero, dc); }
        else
        {
            IntPtr hdc = CreateDC(null, device, null, IntPtr.Zero);
            if (hdc == IntPtr.Zero) return null;
            try { ok = GetDeviceGammaRamp(hdc, r); } finally { DeleteDC(hdc); }
        }
        return ok ? r : null;
    }
    public static bool SetRamp(string device, ushort[] r)
    {
        if (r == null || r.Length != 768) return false;
        if (Dev(device) == null) { IntPtr dc = GetDC(IntPtr.Zero); bool ok = SetDeviceGammaRamp(dc, r); ReleaseDC(IntPtr.Zero, dc); return ok; }
        IntPtr hdc = CreateDC(null, device, null, IntPtr.Zero);
        if (hdc == IntPtr.Zero) return false;
        try { return SetDeviceGammaRamp(hdc, r); } finally { DeleteDC(hdc); }
    }

    // Plus grand ecart (0..65535) entre la rampe actuelle et la rampe neutre ; -1 si illisible.
    public static int GammaDistance(string device)
    {
        var r = new ushort[768]; bool ok;
        if (Dev(device) == null) { IntPtr dc = GetDC(IntPtr.Zero); ok = GetDeviceGammaRamp(dc, r); ReleaseDC(IntPtr.Zero, dc); }
        else
        {
            IntPtr hdc = CreateDC(null, device, null, IntPtr.Zero);
            if (hdc == IntPtr.Zero) return -1;
            try { ok = GetDeviceGammaRamp(hdc, r); } finally { DeleteDC(hdc); }
        }
        if (!ok) return -1;
        int worst = 0;
        for (int i = 0; i < 768; i++) { int d = Math.Abs(r[i] - (i % 256) * 257); if (d > worst) worst = d; }
        return worst;
    }
}
