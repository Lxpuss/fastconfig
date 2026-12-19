// FastConfig - NVIDIA Digital Vibrance, per monitor, through nvapi64.dll (nvapi_QueryInterface).
// device = Windows name of a monitor ("\\.\DISPLAY2"); null or "" = the primary monitor.
// No NVIDIA card / driver / DLL, or a monitor wired to another graphics chip: Info returns null and Set returns false.
// Nothing here ever throws. Levels are the driver's own (usually 0..63 = 50..100 % in the NVIDIA Control Panel).
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class Vibrance
{
    [DllImport("nvapi64.dll", EntryPoint = "nvapi_QueryInterface", CallingConvention = CallingConvention.Cdecl)]
    static extern IntPtr QueryInterface(uint id);

    [StructLayout(LayoutKind.Sequential)]
    struct DvcInfo { public uint version; public int current; public int min; public int max; }

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int InitializeFn();
    [UnmanagedFunctionPointer(CallingConvention.Cdecl, CharSet = CharSet.Ansi)] delegate int HandleFn([MarshalAs(UnmanagedType.LPStr)] string name, out IntPtr handle);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int GetDvcFn(IntPtr handle, uint outputId, ref DvcInfo info);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int SetDvcFn(IntPtr handle, uint outputId, int level);

    // The "Ex" pair counts like the Control Panel (0..100, 50 = default): only used to remember / put back a level under 50 %.
    [StructLayout(LayoutKind.Sequential)]
    struct DvcEx { public uint version; public int current; public int min; public int max; public int def; }
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int GetDvcExFn(IntPtr handle, uint outputId, ref DvcEx info);

    // Test lock, as in Display.cs: a run with its own data folder (TRYHARD_DATA) never changes the real colours.
    // Reading stays real until a level was "written", which is only remembered in memory.
    static readonly bool Locked = !string.IsNullOrEmpty(Environment.GetEnvironmentVariable("TRYHARD_DATA"))
        && Environment.GetEnvironmentVariable("TRYHARD_REAL_DISPLAY") != "1";
    static readonly Dictionary<string, int> fake = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);

    static readonly object gate = new object();
    static bool tried, ready;
    static HandleFn handleOf;
    static GetDvcExFn getEx, setEx;
    static GetDvcFn getDvc;
    static SetDvcFn setDvc;

    static Delegate Fn(uint id, Type t)
    {
        IntPtr p = QueryInterface(id);
        return p == IntPtr.Zero ? null : Marshal.GetDelegateForFunctionPointer(p, t);
    }

    static bool Ready()
    {
        lock (gate)
        {
            if (tried) return ready;
            tried = true;
            try
            {
                var init = (InitializeFn)Fn(0x0150E828, typeof(InitializeFn));
                if (init == null || init() != 0) return false;
                handleOf = (HandleFn)Fn(0x35C29134, typeof(HandleFn));   // GetAssociatedNvidiaDisplayHandle
                getDvc = (GetDvcFn)Fn(0x4085DE45, typeof(GetDvcFn));     // GetDVCInfo
                setDvc = (SetDvcFn)Fn(0x172409B4, typeof(SetDvcFn));     // SetDVCLevel
                getEx = (GetDvcExFn)Fn(0x0E45002D, typeof(GetDvcExFn));  // GetDVCInfoEx
                setEx = (GetDvcExFn)Fn(0x4A82C2B1, typeof(GetDvcExFn));  // SetDVCLevelEx
                ready = handleOf != null && getDvc != null && setDvc != null;
            }
            catch (Exception) { ready = false; }
            return ready;
        }
    }

    static string Name(string device)
    {
        if (!string.IsNullOrEmpty(device)) return device;
        var s = System.Windows.Forms.Screen.PrimaryScreen;
        return s == null ? "" : s.DeviceName;
    }

    // { current, min, max } of the monitor, or null when Digital Vibrance is not available for it.
    public static int[] Info(string device)
    {
        try
        {
            if (!Ready()) return null;
            string name = Name(device); IntPtr h;
            if (handleOf(name, out h) != 0) return null;
            var i = new DvcInfo(); i.version = (uint)(Marshal.SizeOf(typeof(DvcInfo)) | 0x10000);
            if (getDvc(h, 0, ref i) != 0 || i.max <= i.min) return null;
            int cur = i.current, f;
            if (Locked) lock (gate) { if (fake.TryGetValue(name, out f)) cur = f; }
            return new int[] { cur, i.min, i.max };
        }
        catch (Exception) { return null; }
    }

    // Current level as the Control Panel shows it (0..100), -1 when the driver does not say.
    public static int Percent(string device)
    {
        try
        {
            IntPtr h; DvcEx x;
            return ReadEx(device, out h, out x) ? x.current : -1;
        }
        catch (Exception) { return -1; }
    }

    public static bool SetPercent(string device, int percent)
    {
        try
        {
            IntPtr h; DvcEx x;
            if (!ReadEx(device, out h, out x) || setEx == null || percent < x.min || percent > x.max) return false;
            if (Locked) { lock (gate) { fake.Remove(Name(device)); } return true; }
            x.current = percent;
            return setEx(h, 0, ref x) == 0;
        }
        catch (Exception) { return false; }
    }

    static bool ReadEx(string device, out IntPtr h, out DvcEx x)
    {
        h = IntPtr.Zero; x = new DvcEx();
        if (!Ready() || getEx == null || handleOf(Name(device), out h) != 0) return false;
        x.version = (uint)(Marshal.SizeOf(typeof(DvcEx)) | 0x10000);
        return getEx(h, 0, ref x) == 0;
    }

    public static bool Set(string device, int level)
    {
        try
        {
            int[] i = Info(device);
            if (i == null || level < i[1] || level > i[2]) return false;
            string name = Name(device);
            if (Locked) { lock (gate) { fake[name] = level; } return true; }
            IntPtr h;
            if (handleOf(name, out h) != 0) return false;
            return setDvc(h, 0, level) == 0;
        }
        catch (Exception) { return false; }
    }
}
