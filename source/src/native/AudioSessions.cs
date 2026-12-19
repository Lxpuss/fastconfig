// Volume and mute per application: the Windows Core Audio sessions, the same ones the Windows volume mixer shows.
// No administrator rights, nothing loaded into any app. Windows itself remembers a session's volume for that program.
// One row per program (process name): all its sessions on every active output device move together.
// C# 5 only (compiled by Add-Type in Windows PowerShell 5.1). Used through src\core\AppVolume.ps1.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;

public sealed class AudioApp {
    public string Key = "";      // process name in lower case, "system" for the Windows sounds
    public string Name = "";     // the program's own description ("Discord"), "" for the Windows sounds
    public float Volume = 1f;    // 0..1, of its first playing session (else its first session)
    public bool Muted;           // every session muted
    public bool Playing;         // sound running now
    public bool System;
    public int[] Pids = new int[0];
}

public static class AudioSessions {
    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class DeviceEnumeratorClass { }

    [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMMDeviceEnumerator {
        [PreserveSig] int EnumAudioEndpoints(int flow, int stateMask, out IMMDeviceCollection devices);
    }
    [ComImport, Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMMDeviceCollection {
        [PreserveSig] int GetCount(out int count);
        [PreserveSig] int Item(int index, out IMMDevice device);
    }
    [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMMDevice {
        [PreserveSig] int Activate(ref Guid iid, int clsCtx, IntPtr prms, [MarshalAs(UnmanagedType.IUnknown)] out object o);
    }
    // IAudioSessionManager2 (the two IAudioSessionManager methods come first in the table)
    [ComImport, Guid("77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAudioSessionManager2 {
        [PreserveSig] int GetAudioSessionControl(IntPtr guid, int flags, out IntPtr control);
        [PreserveSig] int GetSimpleAudioVolume(IntPtr guid, int flags, out IntPtr volume);
        [PreserveSig] int GetSessionEnumerator(out IAudioSessionEnumerator sessions);
    }
    [ComImport, Guid("E2F5BB11-0570-40CA-ACDD-3AA01277DEE8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAudioSessionEnumerator {
        [PreserveSig] int GetCount(out int count);
        [PreserveSig] int GetSession(int index, [MarshalAs(UnmanagedType.IUnknown)] out object session);
    }
    // IAudioSessionControl2 (the nine IAudioSessionControl methods come first in the table)
    [ComImport, Guid("BFB7FF88-7239-4FC9-8FA2-07C950BE9C6D"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAudioSessionControl2 {
        [PreserveSig] int GetState(out int state);
        [PreserveSig] int GetDisplayName(out IntPtr name);
        [PreserveSig] int SetDisplayName(IntPtr name, IntPtr context);
        [PreserveSig] int GetIconPath(out IntPtr path);
        [PreserveSig] int SetIconPath(IntPtr path, IntPtr context);
        [PreserveSig] int GetGroupingParam(out Guid grouping);
        [PreserveSig] int SetGroupingParam(IntPtr grouping, IntPtr context);
        [PreserveSig] int RegisterAudioSessionNotification(IntPtr events);
        [PreserveSig] int UnregisterAudioSessionNotification(IntPtr events);
        [PreserveSig] int GetSessionIdentifier(out IntPtr id);
        [PreserveSig] int GetSessionInstanceIdentifier(out IntPtr id);
        [PreserveSig] int GetProcessId(out uint pid);
        [PreserveSig] int IsSystemSoundsSession();
    }
    [ComImport, Guid("87CE5498-68D6-44E5-9215-6DA47EF883D8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface ISimpleAudioVolume {
        [PreserveSig] int SetMasterVolume(float level, ref Guid context);
        [PreserveSig] int GetMasterVolume(out float level);
        [PreserveSig] int SetMute([MarshalAs(UnmanagedType.Bool)] bool mute, ref Guid context);
        [PreserveSig] int GetMute([MarshalAs(UnmanagedType.Bool)] out bool mute);
    }

    [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(int access, bool inherit, int pid);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool QueryFullProcessImageName(IntPtr h, int flags, StringBuilder name, ref int size);

    static Guid context = new Guid("7A1C3F52-9B0E-4E7B-A7C1-4A2F0D6B9E31");
    static readonly Dictionary<string, string> names = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);

    // The program's own description ("Discord", "Spotify"), else its process name. Cached per exe.
    static string Describe(int pid, string processName) {
        IntPtr h = OpenProcess(0x1000, false, pid);   // query limited information: works on elevated processes too
        if (h == IntPtr.Zero) return processName;
        try {
            var sb = new StringBuilder(1024); int size = sb.Capacity;
            if (!QueryFullProcessImageName(h, 0, sb, ref size)) return processName;
            string path = sb.ToString(), name;
            lock (names) {
                if (names.TryGetValue(path, out name)) return name;
                name = processName;
                try {
                    string d = FileVersionInfo.GetVersionInfo(path).FileDescription;
                    if (d != null && d.Trim().Length > 0 && d.Trim().Length <= 60) name = d.Trim();
                } catch { }
                names[path] = name;
            }
            return name;
        } finally { CloseHandle(h); }
    }

    delegate void Visit(string key, int pid, bool system, string processName, int state, ISimpleAudioVolume volume);

    static void Release(object o) { if (o != null) { try { Marshal.ReleaseComObject(o); } catch { } } }

    // Every session of every active playback device. A device or session that disappears meanwhile is skipped.
    static void ForEach(Visit visit) {
        object enumObj = null; IMMDeviceCollection devices = null;
        try {
            enumObj = new DeviceEnumeratorClass();
            if (((IMMDeviceEnumerator)enumObj).EnumAudioEndpoints(0 /* render */, 1 /* active */, out devices) != 0 || devices == null) return;
            int count; if (devices.GetCount(out count) != 0) return;
            for (int d = 0; d < count; d++) {
                IMMDevice device = null; object managerObj = null; IAudioSessionEnumerator sessions = null;
                try {
                    if (devices.Item(d, out device) != 0 || device == null) continue;
                    Guid iid = typeof(IAudioSessionManager2).GUID;
                    if (device.Activate(ref iid, 23 /* CLSCTX_ALL */, IntPtr.Zero, out managerObj) != 0 || managerObj == null) continue;
                    if (((IAudioSessionManager2)managerObj).GetSessionEnumerator(out sessions) != 0 || sessions == null) continue;
                    int n; if (sessions.GetCount(out n) != 0) continue;
                    for (int i = 0; i < n; i++) {
                        object s = null;
                        try {
                            if (sessions.GetSession(i, out s) != 0 || s == null) continue;
                            var c = (IAudioSessionControl2)s;
                            int state; if (c.GetState(out state) != 0 || state == 2 /* expired */) continue;
                            bool system = c.IsSystemSoundsSession() == 0;
                            uint pid; c.GetProcessId(out pid);
                            string proc = "";
                            if (!system) {
                                if (pid == 0) continue;
                                try { using (Process p = Process.GetProcessById((int)pid)) proc = p.ProcessName; } catch { continue; }   // the program is gone
                            }
                            string key = system ? "system" : proc.ToLowerInvariant(); /*i18n-ok*/
                            visit(key, system ? 0 : (int)pid, system, proc, state, (ISimpleAudioVolume)s);
                        } catch { }
                        finally { Release(s); }
                    }
                } catch { }
                finally { Release(sessions); Release(managerObj); Release(device); }
            }
        }
        catch { }
        finally { Release(devices); Release(enumObj); }
    }

    public static AudioApp[] List() {
        var map = new Dictionary<string, AudioApp>(StringComparer.Ordinal);
        var list = new List<AudioApp>();
        ForEach(delegate(string key, int pid, bool system, string proc, int state, ISimpleAudioVolume v) {
            float level; bool mute;
            if (v.GetMasterVolume(out level) != 0 || v.GetMute(out mute) != 0) return;
            AudioApp a;
            if (!map.TryGetValue(key, out a)) {
                a = new AudioApp(); a.Key = key; a.System = system; a.Volume = level; a.Muted = mute;
                if (!system) a.Name = Describe(pid, proc);
                map[key] = a; list.Add(a);
            }
            if (state == 1 && !a.Playing) { a.Playing = true; a.Volume = level; }
            a.Muted = a.Muted && mute;
            if (pid != 0 && Array.IndexOf(a.Pids, pid) < 0) { var p = new int[a.Pids.Length + 1]; a.Pids.CopyTo(p, 0); p[a.Pids.Length] = pid; a.Pids = p; }
        });
        return list.ToArray();
    }

    // Both return the number of sessions changed (0 = the program has none). onlyPid != 0 limits it to that process.
    public static int SetVolume(string key, float level, int onlyPid) {
        float l = Math.Max(0f, Math.Min(1f, level));
        int done = 0;
        ForEach(delegate(string k, int pid, bool system, string proc, int state, ISimpleAudioVolume v) {
            if (k == key && (onlyPid == 0 || pid == onlyPid) && v.SetMasterVolume(l, ref context) == 0) done++;
        });
        return done;
    }
    public static int SetMute(string key, bool mute, int onlyPid) {
        int done = 0;
        ForEach(delegate(string k, int pid, bool system, string proc, int state, ISimpleAudioVolume v) {
            if (k == key && (onlyPid == 0 || pid == onlyPid) && v.SetMute(mute, ref context) == 0) done++;
        });
        return done;
    }
}
