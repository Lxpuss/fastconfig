// FastConfig - screen capture shared by the Screenshot, Clips and Screen recording modules (docs\CLIPS-STUDY.md).
// Only what Windows ships: Windows.Graphics.Capture (the composed picture of a window or a monitor: nothing is injected
// into, hooked into or read from a game), a D3D11 video processor (scaling, BGRA -> NV12 on the graphics card), the
// graphics card's own H.264 encoder (Media Foundation hardware transform), WASAPI for the sound, the Media Foundation
// MP4 writer (AAC sound). COM is called through the vtables (slot numbers from the Windows SDK headers), so no .winmd
// and no extra reference is needed with the C# 5 compiler of Windows.
// Test lock: with TRYHARD_DATA set (every test run), only windows of the current process can be captured, never a
// monitor, never the PC's sound or a microphone (only the sound of the current process).
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;

// ---------------------------------------------------------------- COM plumbing
public static class Cap
{
    [DllImport("ole32.dll")] static extern int CoCreateInstance(ref Guid clsid, IntPtr outer, int ctx, ref Guid iid, out IntPtr obj);
    [DllImport("ole32.dll")] public static extern void CoTaskMemFree(IntPtr p);
    [DllImport("combase.dll")] static extern int RoInitialize(int type);
    [DllImport("combase.dll", CharSet = CharSet.Unicode)] static extern int WindowsCreateString(string s, int len, out IntPtr h);
    [DllImport("combase.dll")] static extern int WindowsDeleteString(IntPtr h);
    [DllImport("combase.dll")] static extern int RoGetActivationFactory(IntPtr name, ref Guid iid, out IntPtr factory);
    [DllImport("mfplat.dll")] static extern int MFStartup(int version, int flags);
    [DllImport("mfplat.dll")] public static extern int MFCreateAttributes(out IntPtr attrs, int size);
    [DllImport("mfplat.dll")] public static extern int MFCreateMediaType(out IntPtr type);
    [DllImport("mfplat.dll")] public static extern int MFCreateSample(out IntPtr sample);
    [DllImport("mfplat.dll")] public static extern int MFCreateMemoryBuffer(int size, out IntPtr buffer);
    [DllImport("mfplat.dll")] public static extern int MFCreateDXGIDeviceManager(out int token, out IntPtr manager);
    [DllImport("mfplat.dll")] public static extern int MFTEnumEx(Guid category, int flags, IntPtr inType, IntPtr outType, out IntPtr activates, out int count);
    [DllImport("mfplat.dll")] public static extern int MFCreateVideoSampleAllocatorEx(ref Guid iid, out IntPtr allocator);
    [DllImport("mfreadwrite.dll", CharSet = CharSet.Unicode)] public static extern int MFCreateSinkWriterFromURL(string url, IntPtr stream, IntPtr attrs, out IntPtr writer);
    [DllImport("mfreadwrite.dll", CharSet = CharSet.Unicode)] public static extern int MFCreateSourceReaderFromURL(string url, IntPtr attrs, out IntPtr reader);
    [DllImport("d3d11.dll")] static extern int D3D11CreateDevice(IntPtr adapter, int driver, IntPtr software, int flags, IntPtr levels, int nLevels, int sdk, out IntPtr device, out int level, out IntPtr context);
    [DllImport("d3d11.dll")] public static extern int CreateDirect3D11DeviceFromDXGIDevice(IntPtr dxgiDevice, out IntPtr inspectable);
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern IntPtr MonitorFromWindow(IntPtr h, int flags);
    [DllImport("user32.dll")] public static extern int GetWindowThreadProcessId(IntPtr h, out int pid);
    [DllImport("kernel32.dll")] static extern IntPtr CreateWaitableTimerEx(IntPtr attrs, IntPtr name, int flags, int access);
    [DllImport("kernel32.dll")] static extern bool SetWaitableTimer(IntPtr t, ref long due, int period, IntPtr fn, IntPtr arg, bool resume);
    [DllImport("kernel32.dll")] static extern int WaitForSingleObject(IntPtr h, int ms);
    [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);

    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int QiFn(IntPtr self, ref Guid iid, out IntPtr obj);

    // The method at a vtable slot of a COM object, as a delegate.
    public static T F<T>(IntPtr obj, int slot) where T : class
    {
        if (obj == IntPtr.Zero) throw new InvalidOperationException("null COM object (" + typeof(T).Name + ")");
        IntPtr fn = Marshal.ReadIntPtr(Marshal.ReadIntPtr(obj), slot * IntPtr.Size);
        return (T)(object)Marshal.GetDelegateForFunctionPointer(fn, typeof(T));
    }
    public static void Ok(int hr, string what)
    {
        if (hr < 0) throw new InvalidOperationException(what + " failed (0x" + hr.ToString("X8") + ")");
    }
    public static IntPtr Qi(IntPtr obj, string iid)
    {
        Guid g = new Guid(iid); IntPtr o;
        Ok(F<QiFn>(obj, 0)(obj, ref g, out o), "QueryInterface " + iid);
        return o;
    }
    public static bool TryQi(IntPtr obj, string iid, out IntPtr o)
    {
        Guid g = new Guid(iid);
        return F<QiFn>(obj, 0)(obj, ref g, out o) >= 0;
    }
    public static void Release(ref IntPtr p) { if (p != IntPtr.Zero) { Marshal.Release(p); p = IntPtr.Zero; } }
    public static IntPtr Create(string clsid, string iid)
    {
        Guid c = new Guid(clsid), i = new Guid(iid); IntPtr o;
        Ok(CoCreateInstance(ref c, IntPtr.Zero, 1, ref i, out o), "CoCreateInstance " + clsid);
        return o;
    }
    public static IntPtr Factory(string runtimeClass, string iid)
    {
        IntPtr h; Ok(WindowsCreateString(runtimeClass, runtimeClass.Length, out h), "WindowsCreateString");
        try { Guid g = new Guid(iid); IntPtr f; Ok(RoGetActivationFactory(h, ref g, out f), runtimeClass); return f; }
        finally { WindowsDeleteString(h); }
    }

    static readonly object startLock = new object();
    static bool mfStarted;
    // Every thread that touches COM here is a background (MTA) thread: objects move freely between them.
    public static void Enter()
    {
        RoInitialize(1);   // S_FALSE / RPC_E_CHANGED_MODE: already initialised, fine
        lock (startLock) { if (!mfStarted) { Ok(MFStartup(0x00020070, 0), "MFStartup"); mfStarted = true; } }
    }

    // 100 ns units of the performance counter: the clock of the capture frames and of WASAPI.
    public static long Now() { return (long)(Stopwatch.GetTimestamp() * (10000000.0 / Stopwatch.Frequency)); }

    public static bool TestMode { get { return !string.IsNullOrEmpty(Environment.GetEnvironmentVariable("TRYHARD_DATA")); } }

    public static void CreateDevice(out IntPtr device, out IntPtr context)
    {
        int level;
        // BGRA_SUPPORT | VIDEO_SUPPORT
        Ok(D3D11CreateDevice(IntPtr.Zero, 1, IntPtr.Zero, 0x20 | 0x800, IntPtr.Zero, 0, 7, out device, out level, out context), "D3D11CreateDevice");
        IntPtr mt = Qi(device, "9B7E4E00-342C-4106-A19F-4F2704F689F0");   // ID3D10Multithread: Media Foundation uses the device from its own threads
        F<SetBool>(mt, 5)(mt, 1);
        Release(ref mt);
    }
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int SetBool(IntPtr self, int v);

    // How the screen holding a window (or a monitor) is scaled, read only (nothing is ever changed):
    // { desktop width, desktop height, panel width, panel height, DISPLAYCONFIG_SCALING, DEVMODE fixed output }.
    // Scaling: 1 identity, 2 centred, 3 stretched, 4 aspect ratio kept, 0 unknown. Fixed output: 1 stretch, 2 centred, 0 default.
    // null when Windows does not say.
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct MonitorInfo { public int Size; public int L, T, R, B, WL, WT, WR, WB; public int Flags; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string Device; }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool GetMonitorInfoW(IntPtr monitor, ref MonitorInfo info);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool EnumDisplaySettingsW(string device, int mode, byte[] devmode);
    [DllImport("user32.dll")] static extern int GetDisplayConfigBufferSizes(int flags, out int paths, out int modes);
    [DllImport("user32.dll")] static extern int QueryDisplayConfig(int flags, ref int paths, byte[] pathArray, ref int modes, byte[] modeArray, IntPtr topology);
    [DllImport("user32.dll")] static extern int DisplayConfigGetDeviceInfo(byte[] packet);

    // DISPLAYCONFIG_DEVICE_INFO_HEADER (type, size, adapter id, id), the adapter and id taken from a path
    static byte[] Packet(int type, int size, byte[] paths, int at)
    {
        byte[] p = new byte[size];
        BitConverter.GetBytes(type).CopyTo(p, 0); BitConverter.GetBytes(size).CopyTo(p, 4);
        Array.Copy(paths, at, p, 8, 12);
        return p;
    }
    public static int[] ScreenShape(IntPtr window, IntPtr monitor)
    {
        if (monitor == IntPtr.Zero) { if (window == IntPtr.Zero) return null; monitor = MonitorFromWindow(window, 2); }
        MonitorInfo mi = new MonitorInfo(); mi.Size = Marshal.SizeOf(typeof(MonitorInfo));
        if (!GetMonitorInfoW(monitor, ref mi)) return null;
        byte[] dm = new byte[220]; BitConverter.GetBytes((short)220).CopyTo(dm, 68);   // DEVMODEW.dmSize
        if (!EnumDisplaySettingsW(mi.Device, -1, dm)) return null;
        int turned = BitConverter.ToInt32(dm, 84), fixedOutput = BitConverter.ToInt32(dm, 88);
        int[] r = new int[] { BitConverter.ToInt32(dm, 172), BitConverter.ToInt32(dm, 176), 0, 0, 0, fixedOutput };
        int np, nm;
        if (GetDisplayConfigBufferSizes(2, out np, out nm) != 0) return null;   // QDC_ONLY_ACTIVE_PATHS
        byte[] paths = new byte[np * 72], modes = new byte[nm * 64];
        if (QueryDisplayConfig(2, ref np, paths, ref nm, modes, IntPtr.Zero) != 0) return null;
        for (int i = 0; i < np; i++)
        {
            int at = i * 72;
            byte[] name = Packet(1, 84, paths, at);   // GET_SOURCE_NAME
            if (DisplayConfigGetDeviceInfo(name) != 0) continue;
            if (!string.Equals(System.Text.Encoding.Unicode.GetString(name, 20, 64).Split('\0')[0], mi.Device, StringComparison.OrdinalIgnoreCase)) continue;
            byte[] pref = Packet(3, 80, paths, at + 20);   // GET_TARGET_PREFERRED_MODE: the panel's own resolution
            if (DisplayConfigGetDeviceInfo(pref) != 0) return null;
            r[2] = BitConverter.ToInt32(pref, 20); r[3] = BitConverter.ToInt32(pref, 24);
            r[4] = BitConverter.ToInt32(paths, at + 44);
            if (turned == 1 || turned == 3) { int w = r[2]; r[2] = r[3]; r[3] = w; }   // a screen turned on its side
            return r;
        }
        return null;
    }

    // High resolution wait (Windows 10 1803+), Sleep otherwise.
    public sealed class Waiter : IDisposable
    {
        IntPtr h = CreateWaitableTimerEx(IntPtr.Zero, IntPtr.Zero, 0x2, 0x1F0003);
        public void Wait(long ticks100ns)
        {
            if (ticks100ns <= 0) return;
            if (h == IntPtr.Zero) { Thread.Sleep((int)(ticks100ns / 10000)); return; }
            long due = -ticks100ns;
            if (SetWaitableTimer(h, ref due, 0, IntPtr.Zero, IntPtr.Zero, false)) WaitForSingleObject(h, 1000);
        }
        public void Dispose() { if (h != IntPtr.Zero) { CloseHandle(h); h = IntPtr.Zero; } }
    }
}

// IMFAttributes (media types, samples, activation objects share these first slots).
public static class Mf
{
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int GetU32(IntPtr s, ref Guid k, out int v);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int GetU64(IntPtr s, ref Guid k, out long v);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int SetU32(IntPtr s, ref Guid k, int v);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int SetU64(IntPtr s, ref Guid k, long v);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int SetG(IntPtr s, ref Guid k, ref Guid v);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int SetB(IntPtr s, ref Guid k, byte[] v, int n);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int SetUnk(IntPtr s, ref Guid k, IntPtr v);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int GetBSize(IntPtr s, ref Guid k, out int n);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int GetStrAlloc(IntPtr s, ref Guid k, out IntPtr str, out int n);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int SampleSetLong(IntPtr s, long v);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int SampleGetLong(IntPtr s, out long v);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int SampleAdd(IntPtr s, IntPtr buffer);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int SampleBuf(IntPtr s, out IntPtr buffer);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int BufLock(IntPtr s, out IntPtr data, out int max, out int len);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int BufUnlock(IntPtr s);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int BufSetLen(IntPtr s, int len);

    public static Guid MajorType = new Guid("48eba18e-f8c9-4687-bf11-0a74c9f96a8f");
    public static Guid SubType = new Guid("f7e34c9a-42e8-4714-b74b-cb29d72c35e5");
    public static Guid AvgBitrate = new Guid("20332624-fb0d-4d9e-bd0d-cbf6786c102e");
    public static Guid Interlace = new Guid("e2724bb8-e676-4806-b4b2-a8d6efb44ccd");
    public static Guid FrameSize = new Guid("1652c33d-d6b2-4012-b834-72030849a37d");
    public static Guid FrameRate = new Guid("c459a2e8-3d2c-4e44-b132-fee5156c7bb0");
    public static Guid Par = new Guid("c6376a1e-8d0a-4027-be45-6d9a0ad39bb6");
    public static Guid Profile = new Guid("ad76a80b-2d5c-4e0b-b375-64e520137036");
    public static Guid SequenceHeader = new Guid("3c036de7-3ad0-4c9e-9216-ee6d6ac21cb3");
    public static Guid Channels = new Guid("37e48bf5-645e-4c5b-89de-ada9e29b696a");
    public static Guid SampleRate = new Guid("5faeeae7-0290-4c31-9e8a-c534f68d9dba");
    public static Guid BitsPerSample = new Guid("f2deb57f-40fa-4764-aa33-ed4f2d1ff669");
    public static Guid BytesPerSecond = new Guid("1aab75c8-cfef-451c-ab95-ac034b8e1731");
    public static Guid BlockAlign = new Guid("322de230-9eeb-43bd-ab7a-ff412251541d");
    public static Guid CleanPoint = new Guid("9cdf01d8-a0f0-43ba-b077-eaa06cbd728a");
    public static Guid NominalRange = new Guid("c21b8ee5-b956-4071-8daf-325edf5cab11");
    public static Guid YuvMatrix = new Guid("3e23d450-2c75-4d25-a00e-b91670d12327");
    public static Guid Primaries = new Guid("dbfbe4d7-0740-4ee0-8192-850ab0e21935");
    public static Guid Transfer = new Guid("5fb0fce9-be5c-4935-a811-ec838f8eed93");
    public static Guid Video = new Guid("73646976-0000-0010-8000-00aa00389b71");
    public static Guid Audio = new Guid("73647561-0000-0010-8000-00aa00389b71");
    public static Guid H264 = new Guid("34363248-0000-0010-8000-00aa00389b71");
    public static Guid Nv12 = new Guid("3231564e-0000-0010-8000-00aa00389b71");
    public static Guid Rgb32 = new Guid("00000016-0000-0010-8000-00aa00389b71");
    public static Guid Aac = new Guid("00001610-0000-0010-8000-00aa00389b71");
    public static Guid Pcm = new Guid("00000001-0000-0010-8000-00aa00389b71");

    public static int U32(IntPtr a, Guid k) { int v; return Cap.F<GetU32>(a, 7)(a, ref k, out v) >= 0 ? v : 0; }
    public static long U64(IntPtr a, Guid k) { long v; return Cap.F<GetU64>(a, 8)(a, ref k, out v) >= 0 ? v : 0; }
    public static void Set(IntPtr a, Guid k, int v) { Cap.Ok(Cap.F<SetU32>(a, 21)(a, ref k, v), "SetUINT32"); }
    public static void Set64(IntPtr a, Guid k, long v) { Cap.Ok(Cap.F<SetU64>(a, 22)(a, ref k, v), "SetUINT64"); }
    public static void SetPair(IntPtr a, Guid k, int hi, int lo) { Set64(a, k, ((long)hi << 32) | (uint)lo); }
    public static void SetGuid(IntPtr a, Guid k, Guid v) { Cap.Ok(Cap.F<SetG>(a, 24)(a, ref k, ref v), "SetGUID"); }
    public static void SetBlob(IntPtr a, Guid k, byte[] v) { Cap.Ok(Cap.F<SetB>(a, 26)(a, ref k, v, v.Length), "SetBlob"); }
    public static void SetUnknown(IntPtr a, Guid k, IntPtr v) { Cap.Ok(Cap.F<SetUnk>(a, 27)(a, ref k, v), "SetUnknown"); }
    public static bool HasBlob(IntPtr a, Guid k) { int n; return Cap.F<GetBSize>(a, 14)(a, ref k, out n) >= 0 && n > 0; }
    public static string Text(IntPtr a, Guid k)
    {
        IntPtr p; int n;
        if (Cap.F<GetStrAlloc>(a, 13)(a, ref k, out p, out n) < 0) return "";
        string s = Marshal.PtrToStringUni(p, n); Cap.CoTaskMemFree(p); return s;
    }

    public static void SetTime(IntPtr sample, long time) { Cap.Ok(Cap.F<SampleSetLong>(sample, 36)(sample, time), "SetSampleTime"); }
    public static long Time(IntPtr sample) { long t; return Cap.F<SampleGetLong>(sample, 35)(sample, out t) >= 0 ? t : 0; }
    public static void SetDuration(IntPtr sample, long d) { Cap.Ok(Cap.F<SampleSetLong>(sample, 38)(sample, d), "SetSampleDuration"); }

    // A sample holding a copy of these bytes.
    public static IntPtr Sample(byte[] data, int length, long time, long duration)
    {
        IntPtr buf = IntPtr.Zero, sample = IntPtr.Zero;
        Cap.Ok(Cap.MFCreateMemoryBuffer(length, out buf), "MFCreateMemoryBuffer");
        try
        {
            IntPtr p; int max, len;
            Cap.Ok(Cap.F<BufLock>(buf, 3)(buf, out p, out max, out len), "Lock");
            Marshal.Copy(data, 0, p, length);
            Cap.F<BufUnlock>(buf, 4)(buf);
            Cap.F<BufSetLen>(buf, 6)(buf, length);
            Cap.Ok(Cap.MFCreateSample(out sample), "MFCreateSample");
            Cap.Ok(Cap.F<SampleAdd>(sample, 42)(sample, buf), "AddBuffer");
            SetTime(sample, time); SetDuration(sample, duration);
            return sample;
        }
        finally { Cap.Release(ref buf); }
    }
    public static byte[] Bytes(IntPtr sample)
    {
        IntPtr buf;
        Cap.Ok(Cap.F<SampleBuf>(sample, 41)(sample, out buf), "ConvertToContiguousBuffer");
        try
        {
            IntPtr p; int max, len;
            Cap.Ok(Cap.F<BufLock>(buf, 3)(buf, out p, out max, out len), "Lock");
            byte[] data = new byte[len];
            Marshal.Copy(p, data, 0, len);
            Cap.F<BufUnlock>(buf, 4)(buf);
            return data;
        }
        finally { Cap.Release(ref buf); }
    }
}

// ---------------------------------------------------------------- Windows.Graphics.Capture
[StructLayout(LayoutKind.Sequential)] public struct CapSize { public int W; public int H; }
[StructLayout(LayoutKind.Sequential)] public struct CapTexDesc
{
    public int Width, Height, MipLevels, ArraySize, Format, SampleCount, SampleQuality, Usage, BindFlags, CpuFlags, MiscFlags;
}
[StructLayout(LayoutKind.Sequential)] public struct CapBox { public int Left, Top, Front, Right, Bottom, Back; }

// The frames of one window or one monitor, copied into a texture of ours (Texture, W x H).
public sealed class WgcSource : IDisposable
{
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int ForHandle(IntPtr self, IntPtr handle, ref Guid iid, out IntPtr item);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int GetSize(IntPtr self, out CapSize size);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int CreatePool(IntPtr self, IntPtr device, int format, int buffers, CapSize size, out IntPtr pool);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int RecreatePool(IntPtr self, IntPtr device, int format, int buffers, CapSize size);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int OutPtr(IntPtr self, out IntPtr value);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int CreateSession(IntPtr self, IntPtr item, out IntPtr session);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int Simple(IntPtr self);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int PutBool(IntPtr self, byte value);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int GetBool(IntPtr self, out byte value);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int GetIface(IntPtr self, ref Guid iid, out IntPtr value);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int CreateTex(IntPtr self, ref CapTexDesc desc, IntPtr data, out IntPtr texture);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate void CopyRegion(IntPtr self, IntPtr dst, int dstSub, int x, int y, int z, IntPtr src, int srcSub, ref CapBox box);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate void TexDesc(IntPtr self, out CapTexDesc desc);

    IntPtr device, context, winrtDevice, item, pool, session;
    public IntPtr Texture;
    public int W, H;
    public long Frames;
    public bool HasFrame;
    public bool BorderHidden;
    CapSize poolSize;

    public static IntPtr CreateTexture(IntPtr device, int w, int h, int format, int usage, int bind, int cpu)
    {
        CapTexDesc d = new CapTexDesc { Width = w, Height = h, MipLevels = 1, ArraySize = 1, Format = format, SampleCount = 1, Usage = usage, BindFlags = bind, CpuFlags = cpu };
        IntPtr t;
        Cap.Ok(Cap.F<CreateTex>(device, 5)(device, ref d, IntPtr.Zero, out t), "CreateTexture2D " + w + "x" + h);
        return t;
    }

    public WgcSource(IntPtr device, IntPtr context, IntPtr window, IntPtr monitor, bool cursor)
    {
        if (window == IntPtr.Zero && monitor == IntPtr.Zero) throw new InvalidOperationException("Nothing to capture");
        if (Cap.TestMode)   // test lock: never the desktop, never another program's window
        {
            int pid = 0;
            if (window != IntPtr.Zero) Cap.GetWindowThreadProcessId(window, out pid);
            if (monitor != IntPtr.Zero || pid != Process.GetCurrentProcess().Id) throw new InvalidOperationException("Test lock: only a window of this process can be captured");
        }
        this.device = device; this.context = context;
        IntPtr dxgi = Cap.Qi(device, "54ec77fa-1377-44e6-8c32-88fd5f44c84c");
        try { Cap.Ok(Cap.CreateDirect3D11DeviceFromDXGIDevice(dxgi, out winrtDevice), "Direct3D device"); }
        finally { Cap.Release(ref dxgi); }
        IntPtr interop = Cap.Factory("Windows.Graphics.Capture.GraphicsCaptureItem", "3628E81B-3CAC-4C60-B7F4-23CE0E0C3356");
        try
        {
            Guid iid = new Guid("79c3f95b-31f7-4ec2-a464-632ef5d30760");
            if (window != IntPtr.Zero) Cap.Ok(Cap.F<ForHandle>(interop, 3)(interop, window, ref iid, out item), "Capture of the window");
            else Cap.Ok(Cap.F<ForHandle>(interop, 4)(interop, monitor, ref iid, out item), "Capture of the screen");
        }
        finally { Cap.Release(ref interop); }
        CapSize size; Cap.Ok(Cap.F<GetSize>(item, 7)(item, out size), "Capture size");
        if (size.W < 1 || size.H < 1) throw new InvalidOperationException("The window has no picture");
        poolSize = size; W = size.W; H = size.H;
        Texture = CreateTexture(device, W, H, 87, 0, 0x8 | 0x20, 0);
        IntPtr statics = Cap.Factory("Windows.Graphics.Capture.Direct3D11CaptureFramePool", "589b103f-6bbc-5df5-a991-02e28b3b66d5");
        try { Cap.Ok(Cap.F<CreatePool>(statics, 6)(statics, winrtDevice, 87, 2, poolSize, out pool), "Capture frame pool"); }
        finally { Cap.Release(ref statics); }
        Cap.Ok(Cap.F<CreateSession>(pool, 10)(pool, item, out session), "Capture session");
        IntPtr s2;
        if (Cap.TryQi(session, "2c39ae40-7d2e-5044-804e-8b6799d4cf9e", out s2)) { Cap.F<PutBool>(s2, 7)(s2, (byte)(cursor ? 1 : 0)); Cap.Release(ref s2); }
        IntPtr s3;
        if (Cap.TryQi(session, "f2cdd966-22ae-5ea1-9596-3a289344c3be", out s3))   // Windows 11: no yellow border around what is captured
        {
            Cap.F<PutBool>(s3, 7)(s3, 0);
            byte on; BorderHidden = Cap.F<GetBool>(s3, 6)(s3, out on) >= 0 && on == 0;
            Cap.Release(ref s3);
        }
        Cap.Ok(Cap.F<Simple>(session, 6)(session), "StartCapture");
    }

    static void Close(ref IntPtr o)
    {
        if (o == IntPtr.Zero) return;
        IntPtr c;
        if (Cap.TryQi(o, "30D5A829-7FA4-4026-83BB-D75BAE4EA99E", out c)) { Cap.F<Simple>(c, 6)(c); Cap.Release(ref c); }
        Cap.Release(ref o);
    }

    // Takes the frames waiting and keeps the newest one. $true when the texture holds a new picture. A window that does
    // not change sends nothing (the texture keeps the last picture).
    public bool Poll()
    {
        IntPtr last = IntPtr.Zero;
        while (true)
        {
            IntPtr f;
            if (Cap.F<OutPtr>(pool, 7)(pool, out f) < 0 || f == IntPtr.Zero) break;
            Close(ref last); last = f;
        }
        if (last == IntPtr.Zero) return false;
        try
        {
            CapSize content; Cap.Ok(Cap.F<GetSize>(last, 8)(last, out content), "ContentSize");
            IntPtr surface; Cap.Ok(Cap.F<OutPtr>(last, 6)(last, out surface), "Surface");
            IntPtr access = IntPtr.Zero, tex = IntPtr.Zero;
            try
            {
                access = Cap.Qi(surface, "A9B3D012-3DF2-4EE3-B8D1-8695F457D3C1");
                Guid iid = new Guid("6f15aaf2-d208-4e89-9ab4-489535d34f9c");
                Cap.Ok(Cap.F<GetIface>(access, 3)(access, ref iid, out tex), "Frame texture");
                CapTexDesc d; Cap.F<TexDesc>(tex, 10)(tex, out d);
                int cw = Math.Max(1, Math.Min(content.W, d.Width)), ch = Math.Max(1, Math.Min(content.H, d.Height));
                if (content.W > 0 && content.H > 0 && (content.W != W || content.H != H) && content.W <= d.Width && content.H <= d.Height)
                {
                    IntPtr nt = CreateTexture(device, content.W, content.H, 87, 0, 0x8 | 0x20, 0);
                    Cap.Release(ref Texture); Texture = nt; W = content.W; H = content.H;
                }
                CapBox box = new CapBox { Right = Math.Min(cw, W), Bottom = Math.Min(ch, H), Back = 1 };
                Cap.F<CopyRegion>(context, 46)(context, Texture, 0, 0, 0, 0, tex, 0, ref box);
            }
            finally
            {
                Cap.Release(ref tex); Cap.Release(ref access);
                IntPtr sf = surface; Close(ref sf);
            }
            // the window grew: bigger frames from now on
            if (content.W > 0 && content.H > 0 && (content.W != poolSize.W || content.H != poolSize.H))
            {
                poolSize = content;
                Cap.F<RecreatePool>(pool, 6)(pool, winrtDevice, 87, 2, poolSize);
            }
            Frames++; HasFrame = true;
            return true;
        }
        finally { Close(ref last); }
    }

    public void Dispose()
    {
        Close(ref session); Close(ref pool);
        Cap.Release(ref item); Cap.Release(ref winrtDevice); Cap.Release(ref Texture);
    }
}

// ---------------------------------------------------------------- Screenshot
public class CaptureEvent
{
    public string Kind;      // shot | clip | recording | error
    public string Path = "";
    public string Message = "";
    public double Seconds;
    public long Bytes;
}

public static class ScreenGrab
{
    [StructLayout(LayoutKind.Sequential)] struct Mapped { public IntPtr Data; public int RowPitch; public int DepthPitch; }
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int Map(IntPtr self, IntPtr res, int sub, int type, int flags, out Mapped m);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate void Unmap(IntPtr self, IntPtr res, int sub);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate void Copy(IntPtr self, IntPtr dst, IntPtr src);

    static readonly Queue<CaptureEvent> events = new Queue<CaptureEvent>();
    static int pending;
    public static int Pending { get { return pending; } }
    public static CaptureEvent NextEvent() { lock (events) { return events.Count > 0 ? events.Dequeue() : null; } }

    // One picture to a PNG file, on its own thread; the result comes through NextEvent.
    // pixelAspect: how much wider the screen shows a pixel than the game drew it (stretched screen), 1 = as captured.
    public static void SaveAsync(IntPtr window, IntPtr monitor, string path, bool cursor) { SaveAsync(window, monitor, path, cursor, 1.0); }
    public static void SaveAsync(IntPtr window, IntPtr monitor, string path, bool cursor, double pixelAspect)
    {
        Interlocked.Increment(ref pending);
        Thread t = new Thread(delegate ()
        {
            CaptureEvent e = new CaptureEvent { Kind = "shot", Path = path };
            try { Save(window, monitor, path, cursor, pixelAspect); e.Bytes = new FileInfo(path).Length; }
            catch (Exception ex) { e.Kind = "error"; e.Message = ex.Message; }
            lock (events) { events.Enqueue(e); }
            Interlocked.Decrement(ref pending);
        });
        t.IsBackground = true; t.Name = "FastConfig screenshot";
        t.Start();
    }

    static void Save(IntPtr window, IntPtr monitor, string path, bool cursor, double pixelAspect)
    {
        Cap.Enter();
        IntPtr device = IntPtr.Zero, context = IntPtr.Zero, staging = IntPtr.Zero;
        try
        {
            Cap.CreateDevice(out device, out context);
            using (WgcSource src = new WgcSource(device, context, window, monitor, cursor))
            {
                Stopwatch sw = Stopwatch.StartNew();
                while (!src.Poll())
                {
                    if (sw.ElapsedMilliseconds > 3000) throw new InvalidOperationException("No picture came from Windows");
                    Thread.Sleep(5);
                }
                staging = WgcSource.CreateTexture(device, src.W, src.H, 87, 3, 0, 0x20000);
                Cap.F<Copy>(context, 47)(context, staging, src.Texture);
                Mapped m;
                Cap.Ok(Cap.F<Map>(context, 14)(context, staging, 0, 1, 0, out m), "Map");
                try
                {
                    // 32bppRgb: what is behind a see-through part of a window does not become a see-through PNG
                    using (Bitmap bmp = new Bitmap(src.W, src.H, PixelFormat.Format32bppRgb))
                    {
                        BitmapData bd = bmp.LockBits(new Rectangle(0, 0, src.W, src.H), ImageLockMode.WriteOnly, PixelFormat.Format32bppRgb);
                        byte[] row = new byte[src.W * 4];
                        for (int y = 0; y < src.H; y++)
                        {
                            Marshal.Copy(new IntPtr(m.Data.ToInt64() + (long)y * m.RowPitch), row, 0, row.Length);
                            Marshal.Copy(row, 0, new IntPtr(bd.Scan0.ToInt64() + (long)y * bd.Stride), row.Length);
                        }
                        bmp.UnlockBits(bd);
                        Directory.CreateDirectory(System.IO.Path.GetDirectoryName(path));
                        int wide = CaptureEngine.ShownWidth(src.W, pixelAspect);
                        if (wide == src.W) bmp.Save(path, ImageFormat.Png);
                        else
                            using (Bitmap shown = new Bitmap(wide, src.H, PixelFormat.Format32bppRgb))
                            using (Graphics g = Graphics.FromImage(shown))
                            using (ImageAttributes edges = new ImageAttributes())
                            {
                                g.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.HighQualityBicubic;
                                g.PixelOffsetMode = System.Drawing.Drawing2D.PixelOffsetMode.Half;
                                edges.SetWrapMode(System.Drawing.Drawing2D.WrapMode.TileFlipXY);   // no dark line on the sides
                                g.DrawImage(bmp, new Rectangle(0, 0, wide, src.H), 0, 0, src.W, src.H, GraphicsUnit.Pixel, edges);
                                shown.Save(path, ImageFormat.Png);
                            }
                    }
                }
                finally { Cap.F<Unmap>(context, 15)(context, staging, 0); }
            }
        }
        finally { Cap.Release(ref staging); Cap.Release(ref context); Cap.Release(ref device); }
    }
}

// ---------------------------------------------------------------- Sound
// Sound placed on the capture clock: frame N = N / 48000 s after the start. Holes (nothing played) stay silent.
public sealed class PcmRing
{
    readonly short[] data;
    readonly long capacity;   // in stereo frames
    long head;
    public PcmRing(int seconds) { capacity = seconds * 48000L; data = new short[capacity * 2]; }
    public void Write(long pos, short[] src, int frames)
    {
        lock (data)
        {
            if (pos < 0) return;
            if (pos > head)
            {
                long from = Math.Max(head, pos - capacity);
                for (long p = from; p < pos; p++) { long i = (p % capacity) * 2; data[i] = 0; data[i + 1] = 0; }
            }
            for (int f = 0; f < frames; f++)
            {
                long i = ((pos + f) % capacity) * 2;
                data[i] = src[f * 2]; data[i + 1] = src[f * 2 + 1];
            }
            if (pos + frames > head) head = pos + frames;
        }
    }
    public void AddTo(long from, int[] mix, int frames)
    {
        lock (data)
        {
            for (int f = 0; f < frames; f++)
            {
                long p = from + f;
                if (p < 0 || p >= head || p < head - capacity) continue;
                long i = (p % capacity) * 2;
                mix[f * 2] += data[i]; mix[f * 2 + 1] += data[i + 1];
            }
        }
    }
}

[ComImport, Guid("94ea2b94-e9cc-49e0-c0ff-ee64ca8f5b90"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface ICapAgile { }
[ComImport, Guid("41D949AB-9862-444A-80F6-C261334DA5EB"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface ICapActivateHandler { [PreserveSig] int ActivateCompleted(IntPtr operation); }

[ComVisible(true), ClassInterface(ClassInterfaceType.None)]
public sealed class CapActivateHandler : ICapActivateHandler, ICapAgile
{
    public readonly ManualResetEvent Done = new ManualResetEvent(false);
    public int ActivateCompleted(IntPtr operation) { Done.Set(); return 0; }
}

// One WASAPI capture stream: what the PC plays ("pc"), what one program and its children play ("process"), or the microphone.
public sealed class SoundSource : IDisposable
{
    [StructLayout(LayoutKind.Sequential, Pack = 1)] struct WaveFormat { public short Tag, Channels; public int Rate, Bytes; public short Align, Bits, Extra; }
    [StructLayout(LayoutKind.Sequential)] struct ActivationParams { public int Type; public int ProcessId; public int Mode; }
    [StructLayout(LayoutKind.Sequential)] struct BlobVariant { public ushort Vt, R1, R2, R3; public int Size; public IntPtr Data; }
    [DllImport("mmdevapi.dll", CharSet = CharSet.Unicode, PreserveSig = true)]
    static extern int ActivateAudioInterfaceAsync(string path, ref Guid iid, ref BlobVariant p, ICapActivateHandler handler, out IntPtr operation);

    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int GetEndpoint(IntPtr self, int flow, int role, out IntPtr device);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int Activate(IntPtr self, ref Guid iid, int ctx, IntPtr p, out IntPtr o);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int GetId(IntPtr self, out IntPtr id);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int Init(IntPtr self, int mode, int flags, long buffer, long period, ref WaveFormat f, IntPtr session);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int Simple(IntPtr self);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int SetEvent(IntPtr self, IntPtr h);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int Service(IntPtr self, ref Guid iid, out IntPtr o);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int GetBuffer(IntPtr self, out IntPtr data, out int frames, out int flags, out long devicePos, out long qpc);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int ReleaseBuffer(IntPtr self, int frames);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int PacketSize(IntPtr self, out int frames);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int ActivateResult(IntPtr self, out int hr, out IntPtr o);

    readonly string kind;
    readonly int processId;
    readonly PcmRing ring;      // null: frames are only counted (probe)
    readonly long epoch;
    readonly Thread thread;
    volatile bool stop;
    public volatile string State = "starting";   // on | failed: ...
    public long Frames;

    public SoundSource(string kind, int processId, PcmRing ring, long epoch)
    {
        if (Cap.TestMode && !(kind == "process" && processId == Process.GetCurrentProcess().Id)) throw new InvalidOperationException("Test lock: only the sound of this process can be captured");
        this.kind = kind; this.processId = processId; this.ring = ring; this.epoch = epoch;
        thread = new Thread(Run); thread.IsBackground = true; thread.Name = "FastConfig sound " + kind;
        thread.Priority = ThreadPriority.AboveNormal;
        thread.Start();
    }

    static IntPtr DefaultDevice(bool microphone)
    {
        IntPtr en = Cap.Create("BCDE0395-E52F-467C-8E3D-C4579291692E", "A95664D2-9614-4F35-A746-DE8DB63617E6");
        try
        {
            IntPtr dev;
            Cap.Ok(Cap.F<GetEndpoint>(en, 4)(en, microphone ? 1 : 0, 0, out dev), microphone ? "No microphone" : "No sound output");
            return dev;
        }
        finally { Cap.Release(ref en); }
    }
    static string DeviceId(IntPtr dev)
    {
        IntPtr p;
        if (Cap.F<GetId>(dev, 5)(dev, out p) < 0) return "";
        string s = Marshal.PtrToStringUni(p); Cap.CoTaskMemFree(p); return s;
    }

    IntPtr OpenProcessClient()
    {
        ActivationParams ap = new ActivationParams { Type = 1, ProcessId = processId, Mode = 0 };
        IntPtr mem = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(ActivationParams)));
        IntPtr op = IntPtr.Zero;
        try
        {
            Marshal.StructureToPtr(ap, mem, false);
            BlobVariant v = new BlobVariant { Vt = 65, Size = Marshal.SizeOf(typeof(ActivationParams)), Data = mem };
            Guid iid = new Guid("1CB9AD4C-DBFA-4c32-B178-C2F568A703B2");
            CapActivateHandler h = new CapActivateHandler();
            Cap.Ok(ActivateAudioInterfaceAsync(@"VAD\Process_Loopback", ref iid, ref v, h, out op), "Sound of the game");
            if (!h.Done.WaitOne(3000)) throw new InvalidOperationException("Sound of the game: no answer from Windows");
            int hr; IntPtr o;
            Cap.Ok(Cap.F<ActivateResult>(op, 3)(op, out hr, out o), "Sound of the game");
            Cap.Ok(hr, "Sound of the game");
            GC.KeepAlive(h);
            try { return Cap.Qi(o, "1CB9AD4C-DBFA-4c32-B178-C2F568A703B2"); }
            finally { Cap.Release(ref o); }
        }
        finally { Cap.Release(ref op); Marshal.FreeHGlobal(mem); }
    }

    void Run()
    {
        try { Cap.Enter(); }
        catch (Exception ex) { State = "failed: " + ex.Message; return; }
        while (!stop)
        {
            try { Session(); }
            catch (Exception ex) { State = "failed: " + ex.Message; }
            for (int i = 0; i < 20 && !stop; i++) Thread.Sleep(50);   // unplugged headset, new default device: opened again
        }
    }

    void Session()
    {
        IntPtr device = IntPtr.Zero, client = IntPtr.Zero, capture = IntPtr.Zero;
        AutoResetEvent ready = null;
        try
        {
            string id = "";
            // shared mode; Windows converts to 48 kHz 16-bit stereo (AUTOCONVERTPCM | SRC_DEFAULT_QUALITY)
            int flags = unchecked((int)0x80000000) | 0x08000000;
            if (kind == "process") { client = OpenProcessClient(); flags |= 0x00020000 | 0x00040000; }
            else
            {
                bool mic = kind == "mic";
                device = DefaultDevice(mic);
                id = DeviceId(device);
                Guid iid = new Guid("1CB9AD4C-DBFA-4c32-B178-C2F568A703B2");
                Cap.Ok(Cap.F<Activate>(device, 3)(device, ref iid, 23, IntPtr.Zero, out client), "Sound device");
                if (!mic) flags |= 0x00020000;
            }
            WaveFormat f = new WaveFormat { Tag = 1, Channels = 2, Rate = 48000, Bits = 16, Align = 4, Bytes = 192000 };
            Cap.Ok(Cap.F<Init>(client, 3)(client, 0, flags, 2000000, 0, ref f, IntPtr.Zero), "Sound stream");
            if (kind == "process") { ready = new AutoResetEvent(false); Cap.Ok(Cap.F<SetEvent>(client, 13)(client, ready.SafeWaitHandle.DangerousGetHandle()), "Sound event"); }
            Guid cid = new Guid("C8ADBD64-E71E-48a0-A4DE-185C395CD317");
            Cap.Ok(Cap.F<Service>(client, 14)(client, ref cid, out capture), "Sound capture");
            Cap.Ok(Cap.F<Simple>(client, 10)(client), "Sound start");
            State = "on";
            short[] buf = new short[48000 * 2];
            long next = -1;
            Stopwatch check = Stopwatch.StartNew();
            GetBuffer get = Cap.F<GetBuffer>(capture, 3);
            ReleaseBuffer release = Cap.F<ReleaseBuffer>(capture, 4);
            PacketSize size = Cap.F<PacketSize>(capture, 5);
            while (!stop)
            {
                if (ready != null) ready.WaitOne(20); else Thread.Sleep(10);
                int n;
                Cap.Ok(size(capture, out n), "Sound packet");
                while (n > 0)
                {
                    IntPtr data; int frames, bf; long devPos, qpc;
                    Cap.Ok(get(capture, out data, out frames, out bf, out devPos, out qpc), "Sound buffer");
                    if (ring != null && frames > 0 && frames <= buf.Length / 2)
                    {
                        if ((bf & 2) != 0) Array.Clear(buf, 0, frames * 2);   // AUDCLNT_BUFFERFLAGS_SILENT
                        else Marshal.Copy(data, buf, 0, frames * 2);
                        long now = Cap.Now();
                        if (qpc <= 0 || Math.Abs(now - qpc) > 20000000) qpc = now - frames * 10000000L / 48000;
                        long pos = (long)((qpc - epoch) * 0.0048);
                        if (next >= 0 && Math.Abs(pos - next) < 1920) pos = next;   // small jitter: kept continuous (no clicks)
                        ring.Write(pos, buf, frames);
                        next = pos + frames;
                    }
                    Interlocked.Add(ref Frames, frames);
                    release(capture, frames);
                    Cap.Ok(size(capture, out n), "Sound packet");
                }
                if (kind != "process" && check.ElapsedMilliseconds > 2000)
                {
                    check.Restart();
                    IntPtr now = DefaultDevice(kind == "mic");
                    string nid = DeviceId(now); Cap.Release(ref now);
                    if (nid != id) return;   // the default device changed: follow it
                }
            }
            Cap.F<Simple>(client, 11)(client);
        }
        finally
        {
            Cap.Release(ref capture); Cap.Release(ref client); Cap.Release(ref device);
            if (ready != null) ready.Dispose();
        }
    }

    public void Dispose() { stop = true; thread.Join(3000); }
}

// ---------------------------------------------------------------- MP4 file
public sealed class Packet
{
    public long Time;       // 100 ns since the capture started
    public bool Key;
    public byte[] Data;
}

// H.264 packets written as they are (no second encode), sound encoded to AAC by Windows.
public sealed class Mp4Writer : IDisposable
{
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int AddStream(IntPtr self, IntPtr type, out int index);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int SetInput(IntPtr self, int index, IntPtr type, IntPtr attrs);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int Simple(IntPtr self);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int Write(IntPtr self, int index, IntPtr sample);

    IntPtr writer;
    int video, audio = -1;
    readonly long frame;
    long audioDone;   // 100 ns of sound written
    bool finished;
    public readonly string Path;
    public long FirstTime = -1;
    public long LastEnd;   // file time where the picture ends

    public Mp4Writer(string path, IntPtr videoType, int fps, bool sound)
    {
        Path = path;
        frame = 10000000L / fps;
        Directory.CreateDirectory(System.IO.Path.GetDirectoryName(path));
        IntPtr attrs = IntPtr.Zero, at = IntPtr.Zero, pt = IntPtr.Zero;
        try
        {
            Cap.Ok(Cap.MFCreateAttributes(out attrs, 1), "attributes");
            Mf.Set(attrs, new Guid("08b845d8-2b74-4afe-9d53-be16d2d5ae4f"), 1);   // MF_SINK_WRITER_DISABLE_THROTTLING
            Cap.Ok(Cap.MFCreateSinkWriterFromURL(path, IntPtr.Zero, attrs, out writer), "Creating the file");
            Cap.Ok(Cap.F<AddStream>(writer, 3)(writer, videoType, out video), "MP4 video stream");
            Cap.Ok(Cap.F<SetInput>(writer, 4)(writer, video, videoType, IntPtr.Zero), "MP4 video input");
            if (sound)
            {
                Cap.Ok(Cap.MFCreateMediaType(out at), "type");
                Mf.SetGuid(at, Mf.MajorType, Mf.Audio); Mf.SetGuid(at, Mf.SubType, Mf.Aac);
                Mf.Set(at, Mf.BitsPerSample, 16); Mf.Set(at, Mf.SampleRate, 48000); Mf.Set(at, Mf.Channels, 2); Mf.Set(at, Mf.BytesPerSecond, 20000);
                Cap.Ok(Cap.F<AddStream>(writer, 3)(writer, at, out audio), "MP4 sound stream");
                Cap.Ok(Cap.MFCreateMediaType(out pt), "type");
                Mf.SetGuid(pt, Mf.MajorType, Mf.Audio); Mf.SetGuid(pt, Mf.SubType, Mf.Pcm);
                Mf.Set(pt, Mf.BitsPerSample, 16); Mf.Set(pt, Mf.SampleRate, 48000); Mf.Set(pt, Mf.Channels, 2); Mf.Set(pt, Mf.BlockAlign, 4); Mf.Set(pt, Mf.BytesPerSecond, 192000);
                Cap.Ok(Cap.F<SetInput>(writer, 4)(writer, audio, pt, IntPtr.Zero), "MP4 sound input");
            }
            Cap.Ok(Cap.F<Simple>(writer, 5)(writer), "BeginWriting");
        }
        catch { Cap.Release(ref writer); Delete(); throw; }
        finally { Cap.Release(ref attrs); Cap.Release(ref at); Cap.Release(ref pt); }
    }

    public bool HasSound { get { return audio >= 0; } }

    // The first packet must be a key frame: it is time 0 of the file.
    public void Video(Packet p)
    {
        if (FirstTime < 0) { if (!p.Key) return; FirstTime = p.Time; }
        IntPtr s = Mf.Sample(p.Data, p.Data.Length, p.Time - FirstTime, frame);
        try
        {
            if (p.Key) Mf.Set(s, Mf.CleanPoint, 1);
            Cap.Ok(Cap.F<Write>(writer, 6)(writer, video, s), "Writing the picture");
            LastEnd = p.Time - FirstTime + frame;
        }
        finally { Cap.Release(ref s); }
    }

    // Sound up to this file time (100 ns), mixed from the rings.
    public void Sound(long until, PcmRing[] rings, long epochOffset)
    {
        if (audio < 0 || FirstTime < 0) return;
        while (audioDone < until)
        {
            long end = Math.Min(until, audioDone + 1000000);   // 100 ms at a time
            long f0 = audioDone * 48 / 10000, f1 = end * 48 / 10000;
            int frames = (int)(f1 - f0);
            if (frames <= 0) break;
            int[] mix = new int[frames * 2];
            long from = (FirstTime - epochOffset) * 48 / 10000 + f0;
            foreach (PcmRing r in rings) if (r != null) r.AddTo(from, mix, frames);
            byte[] bytes = new byte[frames * 4];
            for (int i = 0; i < mix.Length; i++)
            {
                int v = mix[i] > 32767 ? 32767 : (mix[i] < -32768 ? -32768 : mix[i]);
                bytes[i * 2] = (byte)v; bytes[i * 2 + 1] = (byte)(v >> 8);
            }
            IntPtr s = Mf.Sample(bytes, bytes.Length, audioDone, end - audioDone);
            try { Cap.Ok(Cap.F<Write>(writer, 6)(writer, audio, s), "Writing the sound"); }
            finally { Cap.Release(ref s); }
            audioDone = end;
        }
    }

    public void Finish()
    {
        if (finished) return;
        if (FirstTime < 0) throw new InvalidOperationException("Nothing was recorded");
        Cap.Ok(Cap.F<Simple>(writer, 11)(writer), "Closing the file");
        finished = true;
    }
    void Delete() { try { if (File.Exists(Path)) File.Delete(Path); } catch (Exception) { } }
    public void Dispose()
    {
        Cap.Release(ref writer);
        if (!finished) Delete();   // a file that could not be closed cannot be played: not left behind
    }
}

// ---------------------------------------------------------------- Video engine (replay buffer and recording)
public class CaptureOptions
{
    public IntPtr Window;
    public IntPtr Monitor;
    public int Fps = 60;
    public int MaxHeight;          // 0 = as captured
    public int Quality = 1;        // 0 low, 1 medium, 2 high
    public int ReplaySeconds;      // 0 = no replay buffer
    public bool Cursor = true;
    public string Sound = "off";   // off | pc | process
    public int SoundProcessId;
    public bool Microphone;
    public string RecordTo = "";   // record to this file as soon as the capture runs
    public double PixelAspect = 1.0;   // stretched screen: how much wider a pixel is shown (1 = the game's own format)
}

public sealed class CaptureEngine : IDisposable
{
    [StructLayout(LayoutKind.Sequential)] struct Rational { public int Num, Den; }
    [StructLayout(LayoutKind.Sequential)] struct ContentDesc { public int Format; public Rational InRate; public int InW, InH; public Rational OutRate; public int OutW, OutH; public int Usage; }
    [StructLayout(LayoutKind.Sequential)] struct InViewDesc { public int FourCC; public int Dimension; public int Mip; public int Slice; }
    [StructLayout(LayoutKind.Sequential)] struct OutViewDesc { public int Dimension; public int Mip; public int FirstSlice; public int Slices; }
    [StructLayout(LayoutKind.Sequential)] struct VpStream { public int Enable; public int OutputIndex; public int InputFrame; public int Past; public int Future; public IntPtr PastPtr; public IntPtr Input; public IntPtr FuturePtr; public IntPtr PastRight; public IntPtr InputRight; public IntPtr FutureRight; }
    [StructLayout(LayoutKind.Sequential)] struct Rect { public int L, T, R, B; }
    [StructLayout(LayoutKind.Sequential)] struct RegisterType { public Guid Major; public Guid Sub; }
    [StructLayout(LayoutKind.Sequential)] struct OutputBuffer { public int StreamId; public IntPtr Sample; public int Status; public IntPtr Events; }
    [StructLayout(LayoutKind.Sequential)] struct Variant { public ushort Vt, R1, R2, R3; public long Value; public IntPtr Extra; }

    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int ResetDevice(IntPtr self, IntPtr device, int token);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int ActivateObject(IntPtr self, ref Guid iid, out IntPtr o);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int Simple(IntPtr self);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int OutPtr(IntPtr self, out IntPtr o);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int ProcessMessage(IntPtr self, int message, IntPtr param);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int SetType(IntPtr self, int stream, IntPtr type, int flags);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int AvailableType(IntPtr self, int stream, int index, out IntPtr type);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int CurrentType(IntPtr self, int stream, out IntPtr type);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int ProcessInput(IntPtr self, int stream, IntPtr sample, int flags);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int ProcessOutput(IntPtr self, int flags, int count, ref OutputBuffer buffer, out int status);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int GetEvent(IntPtr self, int flags, out IntPtr ev);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int EventType(IntPtr self, out int type);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int CodecSet(IntPtr self, ref Guid api, ref Variant v);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int SetManager(IntPtr self, IntPtr manager);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int InitAllocator(IntPtr self, int min, int max, IntPtr attrs, IntPtr type);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int Allocate(IntPtr self, out IntPtr sample);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int BufferByIndex(IntPtr self, int index, out IntPtr buffer);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int DxgiResource(IntPtr self, ref Guid iid, out IntPtr resource);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int DxgiIndex(IntPtr self, out int index);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int CreateEnumerator(IntPtr self, ref ContentDesc desc, out IntPtr e);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int CreateProcessor(IntPtr self, IntPtr e, int index, out IntPtr p);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int CreateInView(IntPtr self, IntPtr resource, IntPtr e, ref InViewDesc d, out IntPtr view);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int CreateOutView(IntPtr self, IntPtr resource, IntPtr e, ref OutViewDesc d, out IntPtr view);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate void SetColour(IntPtr self, IntPtr p, ref int space);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate void SetStreamColour(IntPtr self, IntPtr p, int stream, ref int space);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate void SetDestRect(IntPtr self, IntPtr p, int stream, int enable, ref Rect r);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int Blt(IntPtr self, IntPtr p, IntPtr outView, int frame, int count, ref VpStream stream);

    const long Second = 10000000L;
    const long MaxBufferBytes = 1500L * 1024 * 1024;

    readonly CaptureOptions o;
    readonly Thread thread;
    readonly ManualResetEvent started = new ManualResetEvent(false);
    volatile bool stop;
    public volatile string State = "starting";   // running | failed | stopped
    public volatile string Error = "";
    public int Width, Height, SourceWidth, SourceHeight;
    public string EncoderName = "";
    public long FramesEncoded, FramesNew, FramesDropped;
    public long BytesEncoded;
    public volatile bool TargetLost, SizeChanged, BorderHidden;

    IntPtr device, context, manager, encoder, events, codec, allocator, videoDevice, videoContext, enumerator, processor, videoType;
    int inW, inH, needInput, frameNo;
    volatile int aspectNow;   // PixelAspect in millionths: may change while running (the screen's mode changed)
    int aspectUsed;
    public double PixelAspect { get { return aspectNow / 1e6; } }
    public void SetPixelAspect(double a) { aspectNow = (int)Math.Round((a > 0.25 && a < 4 ? a : 1.0) * 1e6); }
    long epoch;
    PcmRing pcRing, micRing;
    SoundSource pc, mic;

    readonly object bufferLock = new object();
    readonly Queue<Packet> buffer = new Queue<Packet>();
    readonly Queue<long> keys = new Queue<long>();
    long bufferBytes, lastTime;

    // recording
    readonly object recordLock = new object();
    Thread recorder;
    Queue<Packet> recordQueue;
    volatile bool recordStop;
    volatile bool forceKey;
    public volatile bool Recording;
    public string RecordingPath = "";
    long recordFirst = -1, recordLast;
    int saving;

    readonly Queue<CaptureEvent> results = new Queue<CaptureEvent>();

    public CaptureEngine(CaptureOptions options)
    {
        o = options;
        SetPixelAspect(o.PixelAspect);
        thread = new Thread(Run); thread.IsBackground = true; thread.Name = "FastConfig capture";
        thread.Priority = ThreadPriority.AboveNormal;
        thread.Start();
    }

    public bool Wait(int ms) { started.WaitOne(ms); return State == "running"; }
    public CaptureEvent NextEvent() { lock (results) { return results.Count > 0 ? results.Dequeue() : null; } }
    void Raise(string kind, string path, string message, double seconds)
    {
        CaptureEvent e = new CaptureEvent { Kind = kind, Path = path, Message = message, Seconds = seconds };
        try { if (kind != "error" && File.Exists(path)) e.Bytes = new FileInfo(path).Length; } catch (Exception) { }
        lock (results) { results.Enqueue(e); }
    }
    public bool Saving { get { return saving > 0; } }
    public string SystemSoundState { get { return pc == null ? "off" : pc.State; } }
    public string MicState { get { return mic == null ? "off" : mic.State; } }
    public long SystemSoundFrames { get { return pc == null ? 0 : Interlocked.Read(ref pc.Frames); } }
    public long MicFrames { get { return mic == null ? 0 : Interlocked.Read(ref mic.Frames); } }
    public double BufferedSeconds { get { lock (bufferLock) { return buffer.Count == 0 ? 0 : (lastTime - buffer.Peek().Time) / (double)Second; } } }
    public long BufferedBytes { get { return Interlocked.Read(ref bufferBytes); } }
    public double RecordingSeconds { get { long f = Interlocked.Read(ref recordFirst); return f < 0 ? 0 : (Interlocked.Read(ref recordLast) - f) / (double)Second; } }

    public static int Bitrate(int w, int h, int fps, int quality)
    {
        double bpp = quality <= 0 ? 0.06 : (quality == 1 ? 0.10 : 0.17);
        return (int)Math.Max(1000000, Math.Min(50000000, w * (double)h * fps * bpp));
    }
    // The width the screen shows for a picture of this width (stretched screen), even.
    public static int ShownWidth(int srcW, double pixelAspect)
    {
        if (!(pixelAspect > 0.25 && pixelAspect < 4) || Math.Abs(pixelAspect - 1) < 0.001) return srcW;
        return (int)Math.Round(srcW * pixelAspect / 2) * 2;
    }
    public static void OutputSize(int srcW, int srcH, int maxHeight, out int w, out int h)
    {
        h = srcH; w = srcW;
        if (maxHeight > 0 && srcH > maxHeight) { h = maxHeight; w = (int)Math.Round(srcW * (double)maxHeight / srcH); }
        // the H.264 encoders stop at 4096 wide
        if (w > 4096) { h = (int)Math.Round(h * 4096.0 / w); w = 4096; }
        w = Math.Max(160, w & ~1); h = Math.Max(96, h & ~1);
    }

    void Run()
    {
        WgcSource source = null;
        try
        {
            Cap.Enter();
            Cap.CreateDevice(out device, out context);
            int token;
            Cap.Ok(Cap.MFCreateDXGIDeviceManager(out token, out manager), "Device manager");
            Cap.Ok(Cap.F<ResetDevice>(manager, 7)(manager, device, token), "Device manager");
            source = new WgcSource(device, context, o.Window, o.Monitor, o.Cursor);
            BorderHidden = source.BorderHidden;
            Stopwatch first = Stopwatch.StartNew();
            while (!source.Poll())
            {
                if (first.ElapsedMilliseconds > 3000 || stop) throw new InvalidOperationException("No picture came from Windows (window minimised?)");
                Thread.Sleep(5);
            }
            SourceWidth = source.W; SourceHeight = source.H;
            OutputSize(ShownWidth(source.W, PixelAspect), source.H, o.MaxHeight, out Width, out Height);
            OpenEncoder();
            OpenAllocator();
            videoDevice = Cap.Qi(device, "10EC4D5B-975A-4689-B9E4-D0AAC30FE333");
            videoContext = Cap.Qi(context, "61F21C45-3C0E-4a74-9CEA-67100D9AD5E4");
            epoch = Cap.Now();
            int ringSeconds = o.ReplaySeconds > 0 ? o.ReplaySeconds + 10 : 15;
            if (o.Sound == "pc" || o.Sound == "process")
            {
                pcRing = new PcmRing(ringSeconds);
                pc = new SoundSource(o.Sound, o.SoundProcessId, pcRing, epoch);
            }
            if (o.Microphone) { micRing = new PcmRing(ringSeconds); mic = new SoundSource("mic", 0, micRing, epoch); }
            State = "running";
            if (!string.IsNullOrEmpty(o.RecordTo)) StartRecording(o.RecordTo);
            started.Set();
            Loop(source);
        }
        catch (Exception ex)
        {
            Error = ex.Message; State = "failed";
            Raise("error", "", ex.Message, 0);
        }
        finally
        {
            try { EndRecording(); } catch (Exception) { }
            Stopwatch s = Stopwatch.StartNew();
            while (saving > 0 && s.ElapsedMilliseconds < 20000) Thread.Sleep(20);   // a clip being written is finished first
            if (pc != null) pc.Dispose();
            if (mic != null) mic.Dispose();
            if (source != null) source.Dispose();
            CloseVideo();
            if (State != "failed") State = "stopped";
            started.Set();
        }
    }

    void Loop(WgcSource source)
    {
        long frame = Second / o.Fps;
        long next = Cap.Now();
        using (Cap.Waiter waiter = new Cap.Waiter())
        {
            Stopwatch check = Stopwatch.StartNew();
            while (!stop)
            {
                waiter.Wait(next - Cap.Now());
                if (source.Poll())
                {
                    FramesNew++;
                    if (Math.Abs(source.W - SourceWidth) > 8 || Math.Abs(source.H - SourceHeight) > 8) SizeChanged = true;
                }
                Drain();
                long now = Cap.Now();
                if (needInput > 0) Encode(source, now - epoch, frame); else FramesDropped++;
                Drain();
                next += frame;
                if (Cap.Now() - next > 4 * frame) { FramesDropped += (Cap.Now() - next) / frame; next = Cap.Now(); }
                if (check.ElapsedMilliseconds > 500)
                {
                    check.Restart();
                    if (o.Window != IntPtr.Zero && !Cap.IsWindow(o.Window)) { TargetLost = true; break; }
                }
            }
        }
    }

    void Encode(WgcSource source, long time, long duration)
    {
        IntPtr sample;
        if (Cap.F<Allocate>(allocator, 6)(allocator, out sample) < 0 || sample == IntPtr.Zero) { FramesDropped++; return; }   // the encoder still holds them all
        IntPtr buf = IntPtr.Zero, dxgi = IntPtr.Zero, tex = IntPtr.Zero, inView = IntPtr.Zero, outView = IntPtr.Zero;
        try
        {
            Cap.Ok(Cap.F<BufferByIndex>(sample, 40)(sample, 0, out buf), "Frame buffer");
            dxgi = Cap.Qi(buf, "e7174cfa-1c9e-48b1-8866-626226bfc258");
            Guid iid = new Guid("6f15aaf2-d208-4e89-9ab4-489535d34f9c");
            Cap.Ok(Cap.F<DxgiResource>(dxgi, 3)(dxgi, ref iid, out tex), "Frame texture");
            int slice; Cap.Ok(Cap.F<DxgiIndex>(dxgi, 4)(dxgi, out slice), "Frame index");
            if (processor == IntPtr.Zero || inW != source.W || inH != source.H || aspectUsed != aspectNow) OpenProcessor(source.W, source.H);
            InViewDesc id = new InViewDesc { Dimension = 1 };
            Cap.Ok(Cap.F<CreateInView>(videoDevice, 8)(videoDevice, source.Texture, enumerator, ref id, out inView), "Video input");
            OutViewDesc od = slice == 0 ? new OutViewDesc { Dimension = 1 } : new OutViewDesc { Dimension = 2, FirstSlice = slice, Slices = 1 };
            Cap.Ok(Cap.F<CreateOutView>(videoDevice, 9)(videoDevice, tex, enumerator, ref od, out outView), "Video output");
            VpStream st = new VpStream { Enable = 1, Input = inView };
            Cap.Ok(Cap.F<Blt>(videoContext, 53)(videoContext, processor, outView, frameNo++, 1, ref st), "Video conversion");
            Mf.SetTime(sample, time); Mf.SetDuration(sample, duration);
            if (forceKey)
            {
                forceKey = false;
                SetCodec("398c1b98-8353-475a-9ef2-8f265d260345", 19, 1);   // CODECAPI_AVEncVideoForceKeyFrame
            }
            Cap.Ok(Cap.F<ProcessInput>(encoder, 24)(encoder, 0, sample, 0), "Encoder input");
            needInput--;
        }
        finally
        {
            Cap.Release(ref outView); Cap.Release(ref inView); Cap.Release(ref tex); Cap.Release(ref dxgi); Cap.Release(ref buf);
            Cap.Release(ref sample);
        }
    }

    // The source size changed, or first frame: the converter from that size to the fixed output size (black bars keep the shape).
    void OpenProcessor(int w, int h)
    {
        Cap.Release(ref processor); Cap.Release(ref enumerator);
        ContentDesc d = new ContentDesc { InRate = new Rational { Num = o.Fps, Den = 1 }, InW = w, InH = h, OutRate = new Rational { Num = o.Fps, Den = 1 }, OutW = Width, OutH = Height };
        Cap.Ok(Cap.F<CreateEnumerator>(videoDevice, 10)(videoDevice, ref d, out enumerator), "Video processor");
        Cap.Ok(Cap.F<CreateProcessor>(videoDevice, 4)(videoDevice, enumerator, 0, out processor), "Video processor");
        int rgbFull = 2 << 4;              // input: RGB 0-255
        int bt709 = (1 << 2) | (1 << 4);   // output: BT.709, 16-235
        Cap.F<SetStreamColour>(videoContext, 28)(videoContext, processor, 0, ref rgbFull);
        Cap.F<SetColour>(videoContext, 15)(videoContext, processor, ref bt709);
        aspectUsed = aspectNow;
        double shown = w * (aspectUsed / 1e6);   // stretched screen: wider than drawn
        double k = Math.Min(Width / shown, Height / (double)h);
        int dw = Math.Min(Width, (int)Math.Round(shown * k)), dh = Math.Min(Height, (int)Math.Round(h * k));
        if (Width - dw <= 2) dw = Width;   // rounding must not leave a black line
        if (Height - dh <= 2) dh = Height;
        Rect r = new Rect { L = (Width - dw) / 2 & ~1, T = (Height - dh) / 2 & ~1 };
        r.R = r.L + dw; r.B = r.T + dh;
        Cap.F<SetDestRect>(videoContext, 31)(videoContext, processor, 0, 1, ref r);
        inW = w; inH = h;
    }

    void SetCodec(string api, int vt, long value)
    {
        if (codec == IntPtr.Zero) return;
        Guid g = new Guid(api);
        Variant v = new Variant { Vt = (ushort)vt, Value = value };
        Cap.F<CodecSet>(codec, 9)(codec, ref g, ref v);   // a setting an encoder does not know is not fatal
    }

    IntPtr VideoType(Guid sub)
    {
        IntPtr t;
        Cap.Ok(Cap.MFCreateMediaType(out t), "type");
        Mf.SetGuid(t, Mf.MajorType, Mf.Video); Mf.SetGuid(t, Mf.SubType, sub);
        Mf.SetPair(t, Mf.FrameSize, Width, Height);
        Mf.SetPair(t, Mf.FrameRate, o.Fps, 1);
        Mf.SetPair(t, Mf.Par, 1, 1);
        Mf.Set(t, Mf.Interlace, 2);
        Mf.Set(t, Mf.NominalRange, 2); Mf.Set(t, Mf.YuvMatrix, 1); Mf.Set(t, Mf.Primaries, 2); Mf.Set(t, Mf.Transfer, 5);
        return t;
    }

    // The graphics card's H.264 encoder. No software fallback: it would cost the game a lot of CPU.
    void OpenEncoder()
    {
        RegisterType rt = new RegisterType { Major = Mf.Video, Sub = Mf.H264 };
        IntPtr mem = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(RegisterType)));
        IntPtr list = IntPtr.Zero; int count = 0;
        string last = "no H.264 hardware encoder on this PC";
        try
        {
            Marshal.StructureToPtr(rt, mem, false);
            // HARDWARE | SORTANDFILTER
            Cap.Ok(Cap.MFTEnumEx(new Guid("f79eac7d-e545-4387-bdee-d647d7bde42a"), 0x44, IntPtr.Zero, mem, out list, out count), "Encoder list");
            for (int i = 0; i < count; i++)
            {
                IntPtr act = Marshal.ReadIntPtr(list, i * IntPtr.Size);
                try
                {
                    if (encoder == IntPtr.Zero)
                    {
                        string name = Mf.Text(act, new Guid("314ffbae-5b41-4c95-9c19-4e7d586face3"));
                        try { TryEncoder(act); EncoderName = name; }
                        catch (Exception ex) { last = name + ": " + ex.Message; DropEncoder(); }
                    }
                }
                finally { Marshal.Release(act); }
            }
        }
        finally { Marshal.FreeHGlobal(mem); if (list != IntPtr.Zero) Cap.CoTaskMemFree(list); }
        if (encoder == IntPtr.Zero) throw new InvalidOperationException("No usable video encoder (" + last + ")");
    }

    void TryEncoder(IntPtr act)
    {
        Guid iid = new Guid("bf94c121-5b05-4e6f-8000-ba598961414d");
        Cap.Ok(Cap.F<ActivateObject>(act, 33)(act, ref iid, out encoder), "Encoder");
        IntPtr attrs;
        Cap.Ok(Cap.F<OutPtr>(encoder, 8)(encoder, out attrs), "Encoder attributes");
        try { Mf.Set(attrs, new Guid("e5666d6b-3422-4eb6-a421-da7db1f8e207"), 1); }   // MF_TRANSFORM_ASYNC_UNLOCK
        finally { Cap.Release(ref attrs); }
        Cap.Ok(Cap.F<ProcessMessage>(encoder, 23)(encoder, 2, manager), "Encoder device");
        Cap.TryQi(encoder, "901db4c7-31ce-41a2-85dc-8fa0bf41b8da", out codec);
        int rate = Bitrate(Width, Height, o.Fps, o.Quality);
        SetCodec("1c0608e9-370c-4710-8a58-cb6181c42423", 19, 1);                 // rate control: peak constrained VBR
        SetCodec("f7222374-2144-4815-b550-a37f8e12ee52", 19, rate);              // mean bitrate
        SetCodec("9651eae4-39b9-4ebf-85ef-d7f444ec7465", 19, rate + rate / 2);   // max bitrate
        SetCodec("95f31b26-95a4-41aa-9303-246a7fc6eef1", 19, o.Fps);             // a key frame every second (where a clip can start)
        SetCodec("8d390aac-dc5c-4200-b57f-814d04babab2", 19, 0);                 // no B frames: packets come out in order
        IntPtr ot = VideoType(Mf.H264), it = VideoType(Mf.Nv12);
        try
        {
            Mf.Set(ot, Mf.AvgBitrate, rate); Mf.Set(ot, Mf.Profile, 100);
            Cap.Ok(Cap.F<SetType>(encoder, 16)(encoder, 0, ot, 0), "Encoder output format " + Width + "x" + Height + " " + o.Fps + " fps");
            Cap.Ok(Cap.F<SetType>(encoder, 15)(encoder, 0, it, 0), "Encoder input format");
        }
        finally { Cap.Release(ref ot); Cap.Release(ref it); }
        events = Cap.Qi(encoder, "2CD0BD52-BCD5-4B89-B62C-EADC0C031E7D");
        Cap.Ok(Cap.F<ProcessMessage>(encoder, 23)(encoder, 0x10000000, IntPtr.Zero), "Encoder start");
        Cap.Ok(Cap.F<ProcessMessage>(encoder, 23)(encoder, 0x10000003, IntPtr.Zero), "Encoder start");
    }
    void DropEncoder()
    {
        IntPtr down;
        // IMFShutdown: frees the graphics card's encoder session now (there are only a few on a PC)
        if (encoder != IntPtr.Zero && Cap.TryQi(encoder, "97ec2ea4-0e42-4937-97ac-9d6d328824e1", out down)) { Cap.F<Simple>(down, 3)(down); Cap.Release(ref down); }
        Cap.Release(ref events); Cap.Release(ref codec); Cap.Release(ref encoder);
    }

    void OpenAllocator()
    {
        Guid iid = new Guid("545b3a48-3283-4f62-866f-a62d8f598f9f");
        Cap.Ok(Cap.MFCreateVideoSampleAllocatorEx(ref iid, out allocator), "Frame memory");
        Cap.Ok(Cap.F<SetManager>(allocator, 3)(allocator, manager), "Frame memory");
        IntPtr attrs = IntPtr.Zero, type = VideoType(Mf.Nv12);
        try
        {
            Cap.Ok(Cap.MFCreateAttributes(out attrs, 1), "attributes");
            Mf.Set(attrs, new Guid("eacf97ad-065c-4408-bee3-fdcbfd128be2"), 0x20 | 0x400);   // render target, video encoder
            if (Cap.F<InitAllocator>(allocator, 7)(allocator, 4, 16, attrs, type) < 0)
            {
                Mf.Set(attrs, new Guid("eacf97ad-065c-4408-bee3-fdcbfd128be2"), 0x20);
                Cap.Ok(Cap.F<InitAllocator>(allocator, 7)(allocator, 4, 16, attrs, type), "Frame memory");
            }
        }
        finally { Cap.Release(ref attrs); Cap.Release(ref type); }
    }

    // Encoder events: it asks for frames and tells when packets are ready.
    void Drain()
    {
        while (true)
        {
            IntPtr ev;
            if (Cap.F<GetEvent>(events, 3)(events, 1, out ev) < 0) return;   // MF_EVENT_FLAG_NO_WAIT
            int type = 0;
            try { Cap.F<EventType>(ev, 33)(ev, out type); }
            finally { Cap.Release(ref ev); }
            if (type == 601) needInput++;
            else if (type == 602) Output();
        }
    }

    void Output()
    {
        OutputBuffer b = new OutputBuffer();
        int status;
        int hr = Cap.F<ProcessOutput>(encoder, 25)(encoder, 0, 1, ref b, out status);
        IntPtr sample = b.Sample, ev = b.Events;
        try
        {
            if (hr == unchecked((int)0xC00D6D61))   // MF_E_TRANSFORM_STREAM_CHANGE
            {
                IntPtr t;
                Cap.Ok(Cap.F<AvailableType>(encoder, 14)(encoder, 0, 0, out t), "Encoder format");
                try { Cap.Ok(Cap.F<SetType>(encoder, 16)(encoder, 0, t, 0), "Encoder format"); }
                finally { Cap.Release(ref t); }
                return;
            }
            if (hr < 0 || sample == IntPtr.Zero) return;
            Packet p = new Packet { Time = Mf.Time(sample), Data = Mf.Bytes(sample) };
            p.Key = Mf.U32(sample, Mf.CleanPoint) != 0;
            if (videoType == IntPtr.Zero)
            {
                // the encoder's own description of the stream, with the SPS / PPS the MP4 header needs
                IntPtr t;
                Cap.Ok(Cap.F<CurrentType>(encoder, 18)(encoder, 0, out t), "Encoder format");
                if (!Mf.HasBlob(t, Mf.SequenceHeader))
                {
                    byte[] head = SequenceHeader(p.Data);
                    if (head == null) { Cap.Release(ref t); return; }
                    Mf.SetBlob(t, Mf.SequenceHeader, head);
                }
                videoType = t;
            }
            FramesEncoded++;
            BytesEncoded += p.Data.Length;
            Store(p);
        }
        finally { Cap.Release(ref sample); Cap.Release(ref ev); }
    }

    // SPS and PPS of an Annex B key frame (00 00 01 start codes; NAL types 7 and 8).
    public static byte[] SequenceHeader(byte[] d)
    {
        List<byte> head = new List<byte>();
        bool sps = false, pps = false;
        int i = 0;
        while (i + 3 < d.Length)
        {
            if (!(d[i] == 0 && d[i + 1] == 0 && d[i + 2] == 1)) { i++; continue; }
            int start = i + 3, end = start;
            while (end + 2 < d.Length && !(d[end] == 0 && d[end + 1] == 0 && (d[end + 2] == 1 || d[end + 2] == 0))) end++;
            if (end + 2 >= d.Length) end = d.Length;
            int type = d[start] & 0x1F;
            if (type == 7 || type == 8)
            {
                head.Add(0); head.Add(0); head.Add(0); head.Add(1);
                for (int j = start; j < end; j++) head.Add(d[j]);
                if (type == 7) sps = true; else pps = true;
            }
            i = end;
        }
        return sps && pps ? head.ToArray() : null;
    }

    void Store(Packet p)
    {
        if (o.ReplaySeconds > 0)
        {
            lock (bufferLock)
            {
                if (buffer.Count > 0 || p.Key)
                {
                    buffer.Enqueue(p); if (p.Key) keys.Enqueue(p.Time);
                    Interlocked.Add(ref bufferBytes, p.Data.Length);
                    lastTime = p.Time;
                    long want = p.Time - o.ReplaySeconds * Second;
                    // whole groups of pictures leave: the buffer always starts on a key frame and covers the length asked
                    while (keys.Count > 1 && (SecondKey() <= want || bufferBytes > MaxBufferBytes))
                    {
                        keys.Dequeue();
                        long from = keys.Peek();
                        while (buffer.Peek().Time < from) Interlocked.Add(ref bufferBytes, -buffer.Dequeue().Data.Length);
                    }
                }
            }
        }
        lock (recordLock) { if (recordQueue != null && !recordStop) recordQueue.Enqueue(p); }
    }
    long SecondKey()
    {
        int i = 0;
        foreach (long k in keys) { if (i++ == 1) return k; }
        return long.MaxValue;
    }

    // Writes what the replay buffer holds (the last N seconds) to an MP4, on its own thread.
    public bool SaveReplay(string path)
    {
        List<Packet> copy;
        long want;
        lock (bufferLock)
        {
            if (State != "running" || buffer.Count < 2 || videoType == IntPtr.Zero) { Raise("error", path, "Nothing recorded yet", 0); return false; }
            copy = new List<Packet>(buffer);
            want = lastTime - o.ReplaySeconds * Second;
        }
        // from the key frame just before "N seconds ago"
        int from = 0;
        for (int i = 0; i < copy.Count; i++) { if (copy[i].Key && copy[i].Time <= want) from = i; }
        IntPtr type = videoType; Marshal.AddRef(type);
        Interlocked.Increment(ref saving);
        Thread t = new Thread(delegate ()
        {
            try
            {
                Cap.Enter();
                Thread.Sleep(250);   // the sound of the last moments is still on its way
                using (Mp4Writer w = new Mp4Writer(path, type, o.Fps, pcRing != null || micRing != null))
                {
                    PcmRing[] rings = new PcmRing[] { pcRing, micRing };
                    for (int i = from; i < copy.Count; i++)
                    {
                        w.Video(copy[i]);
                        w.Sound(w.LastEnd, rings, 0);
                    }
                    w.Finish();
                    Raise("clip", path, "", w.LastEnd / (double)Second);
                }
            }
            catch (Exception ex) { Raise("error", path, ex.Message, 0); }
            finally { Marshal.Release(type); Interlocked.Decrement(ref saving); }
        });
        t.IsBackground = true; t.Name = "FastConfig clip";
        t.Start();
        return true;
    }

    public bool StartRecording(string path)
    {
        lock (recordLock)
        {
            if (Recording || State != "running" || (recorder != null && recorder.IsAlive)) return false;
            recordQueue = new Queue<Packet>(); recordStop = false;
            Interlocked.Exchange(ref recordFirst, -1); Interlocked.Exchange(ref recordLast, 0);
            RecordingPath = path; Recording = true;
            forceKey = true;
            recorder = new Thread(Record); recorder.IsBackground = true; recorder.Name = "FastConfig recording";
            recorder.Start(path);
        }
        return true;
    }
    // Returns at once; the "recording" event says when the file is closed.
    public void StopRecording() { lock (recordLock) { recordStop = true; } }

    void EndRecording()
    {
        StopRecording();
        Thread t = recorder;
        if (t != null) t.Join(20000);
    }

    void Record(object arg)
    {
        string path = (string)arg;
        Mp4Writer w = null;
        try
        {
            Cap.Enter();
            PcmRing[] rings = new PcmRing[] { pcRing, micRing };
            while (true)
            {
                bool last = recordStop || stop || State != "running";
                Packet[] batch;
                lock (recordLock) { batch = recordQueue.ToArray(); recordQueue.Clear(); }
                foreach (Packet p in batch)
                {
                    if (w == null)
                    {
                        if (!p.Key || videoType == IntPtr.Zero) continue;
                        w = new Mp4Writer(path, videoType, o.Fps, pcRing != null || micRing != null);
                        Interlocked.Exchange(ref recordFirst, p.Time);
                    }
                    w.Video(p);
                    Interlocked.Exchange(ref recordLast, p.Time);
                }
                if (w != null)
                {
                    if (last) { Thread.Sleep(250); w.Sound(w.LastEnd, rings, 0); }
                    // behind by half a second: sound that has not arrived yet is not written as silence
                    else w.Sound(Math.Min(w.LastEnd, Cap.Now() - epoch - w.FirstTime - Second / 2), rings, 0);
                }
                if (last) break;
                Thread.Sleep(50);
            }
            if (w == null) throw new InvalidOperationException("Nothing was recorded");
            w.Finish();
            Raise("recording", path, "", w.LastEnd / (double)Second);
        }
        catch (Exception ex)
        {
            // full disk, unplugged drive...: what was written so far is closed and kept when Windows can
            bool kept = false;
            if (w != null) { try { w.Finish(); kept = true; } catch (Exception) { } }
            if (kept) Raise("recording", path, ex.Message, w.LastEnd / (double)Second);
            else Raise("error", path, ex.Message, 0);
        }
        finally
        {
            if (w != null) w.Dispose();
            lock (recordLock) { recordQueue = null; Recording = false; }
        }
    }

    void CloseVideo()
    {
        if (encoder != IntPtr.Zero)
        {
            try { Cap.F<ProcessMessage>(encoder, 23)(encoder, 0x10000001, IntPtr.Zero); } catch (Exception) { }
        }
        DropEncoder();
        if (saving == 0) Cap.Release(ref videoType);
        Cap.Release(ref allocator); Cap.Release(ref processor); Cap.Release(ref enumerator);
        Cap.Release(ref videoContext); Cap.Release(ref videoDevice);
        Cap.Release(ref manager); Cap.Release(ref context); Cap.Release(ref device);
        lock (bufferLock) { buffer.Clear(); keys.Clear(); bufferBytes = 0; }
    }

    // Stops everything and waits until the files are closed.
    public void Dispose() { stop = true; if (thread.IsAlive) thread.Join(30000); }
    // Stops without waiting (the window thread stays free).
    public void BeginStop() { stop = true; }
    public bool Stopped { get { return !thread.IsAlive; } }
}
