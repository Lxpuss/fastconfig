// FastConfig per-user setup and uninstaller (one source, two builds). No admin, no third-party tools.
// Build: tools\Build-Installer.ps1 (csc from .NET Framework 4.x, C# 5).
//   /define:UNINSTALLER  -> uninstall.exe (copied into the install folder by setup)
//   (default)            -> FastConfig-Setup-<ver>.exe, with payload.zip embedded as a resource
//
// Setup switches:     /silent  /dir:<path>  /desktop  /nodesktop  /fortnite (adds the Fortnite plugin)  /testroot:<dir>  /log:<file>
// Uninstall switches: /silent  /removedata  /keepdata  /noreset  /testroot:<dir>  /log:<file>
//   /testroot redirects install folder, Start Menu, Desktop, data folders, registry (HKCU\Software\FastConfigTest),
//   the single-instance mutex name and the emergency reset (a marker file is written instead of running the app).
// Exit codes: 0 ok, 1 error, 2 cancelled, 5 FastConfig is running, 6 bad install folder.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

#if UNINSTALLER
[assembly: AssemblyTitle("FastConfig Uninstall")]
[assembly: AssemblyDescription("FastConfig uninstaller")]
#else
[assembly: AssemblyTitle("FastConfig Setup")]
[assembly: AssemblyDescription("FastConfig setup")]
#endif
[assembly: AssemblyProduct("FastConfig")]
[assembly: AssemblyCompany("FastConfig")]
[assembly: AssemblyCopyright("FastConfig")]
[assembly: AssemblyVersion(Env.VersionNum)]
[assembly: AssemblyFileVersion(Env.VersionNum)]

static partial class Env
{
    // Version is injected by Build-Installer.ps1 through a generated Version.cs (const string Version / VersionNum).
    public const string AppName = "FastConfig";
    public const string RegKeyName = "FastConfig";
    public const string MarkerFile = "FastConfig.install";
    public const string RunValue = "TryhardSwitch";       // HKCU Run value written by the app (Set-StartupEntry)
    public const string DataFolder = "TryhardSwitch";     // %APPDATA%\TryhardSwitch (user data), %LOCALAPPDATA%\TryhardSwitch\bin (cache)

    public static bool Silent;
    public static string TestRoot;   // null = real system
    public static string LogFile;

    public static bool IsTest { get { return TestRoot != null; } }
    public static string RegBase { get { return IsTest ? @"Software\FastConfigTest" : @"Software\Microsoft\Windows\CurrentVersion"; } }
    public static string UninstallKey { get { return RegBase + @"\Uninstall\" + RegKeyName; } }
    public static string RunKey { get { return RegBase + @"\Run"; } }
    public static string MutexName { get { return IsTest ? @"Local\FastConfigTest.SingleInstance" : @"Local\TryhardSwitch.SingleInstance"; } }
    public static string DefaultDir { get { return Path.Combine(IsTest ? Path.Combine(TestRoot, "Programs") : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs"), AppName); } }
    public static string StartMenuDir { get { return Path.Combine(IsTest ? Path.Combine(TestRoot, @"StartMenu\Programs") : Environment.GetFolderPath(Environment.SpecialFolder.Programs), AppName); } }
    public static string DesktopDir { get { return IsTest ? Path.Combine(TestRoot, "Desktop") : Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory); } }
    public static string DataDir { get { return Path.Combine(IsTest ? Path.Combine(TestRoot, "AppData") : Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), DataFolder); } }
    public static string CacheDir { get { return Path.Combine(IsTest ? Path.Combine(TestRoot, "LocalAppData") : Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), DataFolder); } }
    public static string TempDir { get { return IsTest ? Path.Combine(TestRoot, "Temp") : Path.GetTempPath(); } }

    public static void Log(string msg)
    {
        if (LogFile == null) return;
        try { File.AppendAllText(LogFile, DateTime.Now.ToString("HH:mm:ss") + " " + msg + "\r\n", Encoding.UTF8); } catch { }
    }

    public static string Arg(string[] args, string name)
    {
        foreach (string a in args) if (a.StartsWith(name + ":", StringComparison.OrdinalIgnoreCase)) return a.Substring(name.Length + 1).Trim('"');
        return null;
    }
    public static bool Flag(string[] args, string name)
    {
        foreach (string a in args) if (a.Equals(name, StringComparison.OrdinalIgnoreCase)) return true;
        return false;
    }
    public static void ReadCommon(string[] args)
    {
        Silent = Flag(args, "/silent");
        LogFile = Arg(args, "/log");
        string tr = Arg(args, "/testroot");
        if (!string.IsNullOrEmpty(tr)) { TestRoot = Path.GetFullPath(tr); Directory.CreateDirectory(TestRoot); }
    }

    [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
    public static void InitUi()
    {
        try { SetProcessDPIAware(); } catch { }
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
    }

    public static string Norm(string p)
    {
        return Path.GetFullPath(p).TrimEnd('\\', '/');
    }
    public static bool SamePath(string a, string b)
    {
        if (string.IsNullOrEmpty(a) || string.IsNullOrEmpty(b)) return false;
        try { return string.Equals(Norm(a), Norm(b), StringComparison.OrdinalIgnoreCase); } catch { return false; }
    }
}

static class Sys
{
    // ---------- running check (never kills anything) ----------
    public static bool AppRunning(string installDir)
    {
        try
        {
            Mutex m;
            if (Mutex.TryOpenExisting(Env.MutexName, out m)) { m.Dispose(); Env.Log("running: mutex " + Env.MutexName); return true; }
        }
        catch (UnauthorizedAccessException) { return true; }
        catch { }
        if (string.IsNullOrEmpty(installDir)) return false;
        string dir = Env.Norm(installDir) + "\\";
        int self = Process.GetCurrentProcess().Id;
        foreach (Process p in Process.GetProcesses())
        {
            try
            {
                if (p.Id == self) continue;
                string exe = p.MainModule.FileName;
                if (exe != null && exe.StartsWith(dir, StringComparison.OrdinalIgnoreCase)) { Env.Log("running: " + exe); return true; }
            }
            catch { }
            finally { p.Dispose(); }
        }
        // the app itself is powershell.exe -File <dir>\TryhardSwitch.ps1
        try
        {
            using (var s = new System.Management.ManagementObjectSearcher("SELECT CommandLine FROM Win32_Process WHERE Name='powershell.exe'"))
            foreach (System.Management.ManagementObject o in s.Get())
            {
                string cl = o["CommandLine"] as string;
                if (cl != null && cl.IndexOf(dir + "TryhardSwitch.ps1", StringComparison.OrdinalIgnoreCase) >= 0) { Env.Log("running: " + cl); return true; }
            }
        }
        catch { }
        return false;
    }

    // true = go on, false = user cancelled (or silent and still running)
    public static bool IsWatcherCommand(string commandLine, string installDir)
    {
        return commandLine != null && commandLine.IndexOf(Env.Norm(installDir) + "\\src\\app\\StartupWatcher.ps1", StringComparison.OrdinalIgnoreCase) >= 0;
    }
    // The hidden "start when a game starts" watcher of THIS folder (a powershell.exe that would otherwise run on after the
    // folder is gone). Test runs only report it.
    public static void StopWatcher(string installDir)
    {
        try
        {
            using (var s = new System.Management.ManagementObjectSearcher("SELECT ProcessId, CommandLine FROM Win32_Process WHERE Name='powershell.exe'"))
            foreach (System.Management.ManagementObject o in s.Get())
            {
                if (!IsWatcherCommand(o["CommandLine"] as string, installDir)) continue;
                if (Env.IsTest) { Env.Log("test: startup watcher found"); continue; }
                try { using (Process p = Process.GetProcessById(Convert.ToInt32(o["ProcessId"]))) p.Kill(); Env.Log("stopped startup watcher"); }
                catch (Exception e) { Env.Log("startup watcher: " + e.Message); }
            }
        }
        catch (Exception e) { Env.Log("startup watcher: " + e.Message); }
    }

    public static bool WaitAppClosed(string installDir, IWin32Window owner)
    {
        while (AppRunning(installDir))
        {
            if (Env.Silent) return false;
            var r = MessageBox.Show(owner, "FastConfig is running. Close it (tray icon > Quit), then press Retry.", Env.AppName, MessageBoxButtons.RetryCancel, MessageBoxIcon.Warning);
            if (r != DialogResult.Retry) return false;
        }
        return true;
    }

    // ---------- shortcuts (WScript.Shell through late binding, no extra references) ----------
    public static void MakeShortcut(string lnk, string target, string args, string desc)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(lnk));
        Type t = Type.GetTypeFromProgID("WScript.Shell");
        object sh = Activator.CreateInstance(t);
        try
        {
            object sc = t.InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, sh, new object[] { lnk });
            Type st = sc.GetType();
            st.InvokeMember("TargetPath", BindingFlags.SetProperty, null, sc, new object[] { target });
            if (args != null) st.InvokeMember("Arguments", BindingFlags.SetProperty, null, sc, new object[] { args });
            st.InvokeMember("WorkingDirectory", BindingFlags.SetProperty, null, sc, new object[] { Path.GetDirectoryName(target) });
            st.InvokeMember("IconLocation", BindingFlags.SetProperty, null, sc, new object[] { target + ",0" });
            st.InvokeMember("Description", BindingFlags.SetProperty, null, sc, new object[] { desc });
            st.InvokeMember("Save", BindingFlags.InvokeMethod, null, sc, null);
            Marshal.FinalReleaseComObject(sc);
        }
        finally { Marshal.FinalReleaseComObject(sh); }
        Env.Log("shortcut: " + lnk);
    }
    public static string ShortcutTarget(string lnk)
    {
        try
        {
            Type t = Type.GetTypeFromProgID("WScript.Shell");
            object sh = Activator.CreateInstance(t);
            object sc = t.InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, sh, new object[] { lnk });
            string r = (string)sc.GetType().InvokeMember("TargetPath", BindingFlags.GetProperty, null, sc, null);
            Marshal.FinalReleaseComObject(sc); Marshal.FinalReleaseComObject(sh);
            return r;
        }
        catch { return null; }
    }
    // Deletes a shortcut only if it points into installDir (never someone else's FastConfig.lnk).
    public static void RemoveShortcut(string lnk, string installDir)
    {
        if (!File.Exists(lnk)) return;
        string tgt = ShortcutTarget(lnk);
        if (tgt != null && tgt.StartsWith(Env.Norm(installDir) + "\\", StringComparison.OrdinalIgnoreCase)) { TryDelete(lnk); Env.Log("removed shortcut: " + lnk); }
        else Env.Log("kept shortcut (other target): " + lnk + " -> " + tgt);
    }
    public static void TryDelete(string f) { try { if (File.Exists(f)) { File.SetAttributes(f, FileAttributes.Normal); File.Delete(f); } } catch (Exception e) { Env.Log("delete failed: " + f + ": " + e.Message); } }

    // ---------- install folder safety ----------
    // Folders that must never be used as (or deleted as) the install folder.
    public static bool IsProtectedDir(string dir)
    {
        string d;
        try { d = Env.Norm(dir); } catch { return true; }
        if (d.Length <= 3) return true;   // drive root
        var bad = new List<string>();
        foreach (Environment.SpecialFolder f in new[] { Environment.SpecialFolder.UserProfile, Environment.SpecialFolder.Desktop, Environment.SpecialFolder.DesktopDirectory,
            Environment.SpecialFolder.MyDocuments, Environment.SpecialFolder.ApplicationData, Environment.SpecialFolder.LocalApplicationData, Environment.SpecialFolder.Programs,
            Environment.SpecialFolder.StartMenu, Environment.SpecialFolder.ProgramFiles, Environment.SpecialFolder.ProgramFilesX86, Environment.SpecialFolder.Windows,
            Environment.SpecialFolder.System, Environment.SpecialFolder.CommonApplicationData, Environment.SpecialFolder.MyMusic, Environment.SpecialFolder.MyPictures, Environment.SpecialFolder.MyVideos })
        {
            try { string p = Environment.GetFolderPath(f); if (!string.IsNullOrEmpty(p)) bad.Add(p); } catch { }
        }
        try { bad.Add(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads")); } catch { }
        try { bad.Add(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs")); } catch { }
        try { bad.Add(Path.GetTempPath()); } catch { }
        if (Env.IsTest) { bad.Add(Env.TestRoot); bad.Add(Path.Combine(Env.TestRoot, "Programs")); }
        foreach (string b in bad) if (Env.SamePath(b, d)) return true;
        return false;
    }
    public static bool HasMarker(string dir) { return File.Exists(Path.Combine(dir, Env.MarkerFile)); }

    // Recursive delete, only for a folder that carries our marker and is not a protected folder.
    public static bool RemoveInstallDir(string dir)
    {
        if (!Directory.Exists(dir)) return true;
        if (!HasMarker(dir) || IsProtectedDir(dir)) { Env.Log("refused to delete folder: " + dir); return false; }
        bool ok = true;
        foreach (string f in Directory.GetFiles(dir, "*", SearchOption.AllDirectories))
        {
            try { File.SetAttributes(f, FileAttributes.Normal); File.Delete(f); } catch (Exception e) { ok = false; Env.Log("delete failed: " + f + ": " + e.Message); }
        }
        var subs = new List<string>(Directory.GetDirectories(dir, "*", SearchOption.AllDirectories));
        subs.Sort(delegate(string a, string b) { return b.Length.CompareTo(a.Length); });
        foreach (string s in subs) { try { Directory.Delete(s, false); } catch { ok = false; } }
        try { Directory.Delete(dir, false); } catch { ok = false; }
        return ok;
    }
    public static void TryDeleteTree(string dir)
    {
        try { if (Directory.Exists(dir)) Directory.Delete(dir, true); Env.Log("removed: " + dir); } catch (Exception e) { Env.Log("delete failed: " + dir + ": " + e.Message); }
    }
    public static long DirSizeKb(string dir)
    {
        long n = 0;
        foreach (string f in Directory.GetFiles(dir, "*", SearchOption.AllDirectories)) { try { n += new FileInfo(f).Length; } catch { } }
        return (n + 1023) / 1024;
    }

    // ---------- registry ----------
    public static string RegisteredDir()
    {
        using (RegistryKey k = Registry.CurrentUser.OpenSubKey(Env.UninstallKey))
        {
            if (k == null) return null;
            return k.GetValue("InstallLocation") as string;
        }
    }
    public static string RegisteredVersion()
    {
        using (RegistryKey k = Registry.CurrentUser.OpenSubKey(Env.UninstallKey))
        {
            if (k == null) return null;
            return k.GetValue("DisplayVersion") as string;
        }
    }
}

#if UNINSTALLER
// ======================================================================= UNINSTALL
static class Uninstall
{
    [STAThread]
    static int Main(string[] args)
    {
        Env.ReadCommon(args);
        try { return Run(args); }
        catch (Exception e)
        {
            Env.Log("ERROR " + e);
            if (!Env.Silent) MessageBox.Show("Uninstall failed:\n" + e.Message, Env.AppName, MessageBoxButtons.OK, MessageBoxIcon.Error);
            Env.Log("RESULT=1");
            return 1;
        }
    }

    static int Run(string[] args)
    {
        string self = Assembly.GetExecutingAssembly().Location;
        bool stage2 = Env.Flag(args, "/stage2");
        if (!stage2)
        {
            // Running from the install folder: copy to temp and run from there, so the folder (and this exe) can be deleted.
            string dir = Path.GetDirectoryName(self);
            Directory.CreateDirectory(Env.TempDir);
            string tmp = Path.Combine(Env.TempDir, "FastConfig-uninstall-" + Guid.NewGuid().ToString("N").Substring(0, 8) + ".exe");
            File.Copy(self, tmp, true);
            var sb = new StringBuilder("/stage2 \"/dir:" + dir + "\" /parent:" + Process.GetCurrentProcess().Id);
            foreach (string a in args) sb.Append(' ').Append(Quote(a));
            var psi = new ProcessStartInfo(tmp, sb.ToString());
            psi.UseShellExecute = false;
            psi.WorkingDirectory = Env.TempDir;
            Process.Start(psi).Dispose();
            Env.Log("stage1: handed over to " + tmp);
            return 0;
        }

        string installDir = Env.Arg(args, "/dir");
        string parent = Env.Arg(args, "/parent");
        int pid;
        if (parent != null && int.TryParse(parent, out pid))
        {
            try { using (Process p = Process.GetProcessById(pid)) p.WaitForExit(15000); } catch { }
        }
        int code = Work(installDir, args);
        Env.Log("RESULT=" + code);
        ScheduleSelfDelete(self);
        return code;
    }

    static string Quote(string a)
    {
        if (a.Length > 0 && a.IndexOfAny(new[] { ' ', '\t', '"' }) < 0) return a;
        return "\"" + a.Replace("\"", "") + "\"";
    }

    static void ScheduleSelfDelete(string self)
    {
        try
        {
            var psi = new ProcessStartInfo("cmd.exe", "/c ping 127.0.0.1 -n 3 > nul & del /f /q \"" + self + "\"");
            psi.CreateNoWindow = true; psi.UseShellExecute = false; psi.WindowStyle = ProcessWindowStyle.Hidden;
            Process.Start(psi).Dispose();
        }
        catch { }
    }

    static int Work(string installDir, string[] args)
    {
        if (string.IsNullOrEmpty(installDir) || !Sys.HasMarker(installDir) || Sys.IsProtectedDir(installDir))
        {
            Env.Log("not a FastConfig install folder: " + installDir);
            if (!Env.Silent) MessageBox.Show("This folder is not a FastConfig install:\n" + installDir, Env.AppName, MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 6;
        }
        bool keepData = !Env.Flag(args, "/removedata");
        if (!Env.Silent)
        {
            Env.InitUi();
            using (var f = new UninstallForm())
            {
                if (f.ShowDialog() != DialogResult.OK) { Env.Log("cancelled"); return 2; }
                keepData = f.KeepData;
            }
        }
        if (!Sys.WaitAppClosed(installDir, null)) { Env.Log("FastConfig is running"); return 5; }
        Sys.StopWatcher(installDir);

        // 1. screen / colours / Fortnite resolution back to normal (the app's own emergency reset)
        if (!Env.Flag(args, "/noreset")) RunReset(installDir);

        // 2. Windows startup entry (only if it is ours)
        using (RegistryKey run = Registry.CurrentUser.OpenSubKey(Env.RunKey, true))
        {
            if (run != null)
            {
                string v = run.GetValue(Env.RunValue) as string;
                if (v != null && v.IndexOf(Env.Norm(installDir) + "\\", StringComparison.OrdinalIgnoreCase) >= 0) { run.DeleteValue(Env.RunValue, false); Env.Log("removed startup entry"); }
                else if (v != null) Env.Log("kept startup entry (other folder): " + v);
            }
        }

        // 3. shortcuts
        Sys.RemoveShortcut(Path.Combine(Env.StartMenuDir, "FastConfig.lnk"), installDir);
        Sys.RemoveShortcut(Path.Combine(Env.StartMenuDir, "FastConfig - Emergency reset.lnk"), installDir);
        try { if (Directory.Exists(Env.StartMenuDir) && Directory.GetFileSystemEntries(Env.StartMenuDir).Length == 0) Directory.Delete(Env.StartMenuDir); } catch { }
        Sys.RemoveShortcut(Path.Combine(Env.DesktopDir, "FastConfig.lnk"), installDir);

        // 4. files
        bool filesOk = Sys.RemoveInstallDir(installDir);

        // 5. Installed apps entry (only if it points to this folder)
        string reg = Sys.RegisteredDir();
        if (reg == null || Env.SamePath(reg, installDir))
        {
            try { Registry.CurrentUser.DeleteSubKeyTree(Env.UninstallKey, false); Env.Log("removed registry key"); } catch (Exception e) { Env.Log("registry: " + e.Message); }
        }

        // 6. data: compiled cache always, user data only if asked
        Sys.TryDeleteTree(Path.Combine(Env.CacheDir, "bin"));
        try { if (Directory.Exists(Env.CacheDir) && Directory.GetFileSystemEntries(Env.CacheDir).Length == 0) Directory.Delete(Env.CacheDir); } catch { }
        if (!keepData) Sys.TryDeleteTree(Env.DataDir); else Env.Log("kept data: " + Env.DataDir);

        if (!Env.Silent)
        {
            if (filesOk) MessageBox.Show("FastConfig was uninstalled.", Env.AppName, MessageBoxButtons.OK, MessageBoxIcon.Information);
            else MessageBox.Show("FastConfig was uninstalled. Some files could not be deleted:\n" + installDir, Env.AppName, MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
        return filesOk ? 0 : 1;
    }

    // Same command as "FastConfig - Emergency reset": TryhardSwitch.ps1 -Reset (it shows its own result box).
    static void RunReset(string installDir)
    {
        string script = Path.Combine(installDir, "TryhardSwitch.ps1");
        string psArgs = "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File \"" + script + "\" -Reset";
        if (Env.Silent) psArgs += " -Silent";   // uninstall /silent: no result box to wait on
        if (Env.IsTest)
        {
            // Sandbox: never start the app; record what would have run.
            File.WriteAllText(Path.Combine(Env.TestRoot, "reset-invoked.txt"), "powershell.exe " + psArgs);
            Env.Log("test: reset recorded");
            return;
        }
        if (!File.Exists(script)) { Env.Log("reset skipped: no script"); return; }
        try
        {
            var psi = new ProcessStartInfo("powershell.exe", psArgs);
            psi.UseShellExecute = false; psi.CreateNoWindow = true; psi.WindowStyle = ProcessWindowStyle.Hidden;
            psi.WorkingDirectory = installDir;
            using (Process p = Process.Start(psi))
            {
                if (!p.WaitForExit(90000)) Env.Log("reset still running after 90 s, going on");
                else Env.Log("reset exit " + p.ExitCode);
            }
        }
        catch (Exception e) { Env.Log("reset failed: " + e.Message); }
    }
}

class UninstallForm : Form
{
    CheckBox keep;
    public bool KeepData { get { return keep.Checked; } }
    public UninstallForm()
    {
        Text = "Uninstall FastConfig";
        FormBorderStyle = FormBorderStyle.FixedDialog; MaximizeBox = false; MinimizeBox = false;
        StartPosition = FormStartPosition.CenterScreen; AutoScaleMode = AutoScaleMode.Font; Font = new Font("Segoe UI", 9f);
        ClientSize = new Size(360, 120);
        try { Icon = Icon.ExtractAssociatedIcon(Assembly.GetExecutingAssembly().Location); } catch { }
        var lbl = new Label { Text = "Remove FastConfig from this PC.", Location = new Point(16, 16), AutoSize = true };
        keep = new CheckBox { Text = "Keep my settings and presets", Checked = true, Location = new Point(16, 44), AutoSize = true };
        var ok = new Button { Text = "Uninstall", DialogResult = DialogResult.OK, Location = new Point(176, 82), Size = new Size(84, 26) };
        var cancel = new Button { Text = "Cancel", DialogResult = DialogResult.Cancel, Location = new Point(266, 82), Size = new Size(80, 26) };
        Controls.AddRange(new Control[] { lbl, keep, ok, cancel });
        AcceptButton = ok; CancelButton = cancel;
    }
}

#else
// ======================================================================= SETUP
static class Setup
{
    [STAThread]
    static int Main(string[] args)
    {
        Env.ReadCommon(args);
        try { return Run(args); }
        catch (Exception e)
        {
            Env.Log("ERROR " + e);
            if (!Env.Silent) MessageBox.Show("Setup failed:\n" + e.Message, Env.AppName, MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }

    static int Run(string[] args)
    {
        string regDir = Sys.RegisteredDir();
        string existing = (regDir != null && Sys.HasMarker(regDir)) ? Env.Norm(regDir) : null;
        string dir = Env.Arg(args, "/dir");
        bool desktop;
        if (existing != null && dir == null) dir = existing;
        if (dir == null) dir = Env.DefaultDir;
        bool hadDesktop = File.Exists(Path.Combine(Env.DesktopDir, "FastConfig.lnk"));
        desktop = Env.Flag(args, "/desktop") || (existing != null && hadDesktop && !Env.Flag(args, "/nodesktop"));

        WithFortnite = Env.Flag(args, "/fortnite");
        if (Env.Silent)
        {
            int c = Install(dir, desktop, null);
            Env.Log("RESULT=" + c);
            return c;
        }
        Env.InitUi();
        using (var f = new SetupForm(dir, desktop, existing != null ? Sys.RegisteredVersion() : null))
        {
            Application.Run(f);
            return f.Result;
        }
    }

    public static string CheckDir(string dir)
    {
        if (string.IsNullOrWhiteSpace(dir)) return "Choose an install location.";
        try { dir = Env.Norm(dir); } catch { return "This location is not valid."; }
        if (!Path.IsPathRooted(dir)) return "This location is not valid.";
        if (Sys.IsProtectedDir(dir)) return "Choose a folder of its own, for example ...\\FastConfig.";
        if (File.Exists(dir)) return "This location is a file.";
        if (Directory.Exists(dir) && !Sys.HasMarker(dir) && Directory.GetFileSystemEntries(dir).Length > 0) return "This folder is not empty. Choose an empty folder.";
        return null;
    }

    // Returns an exit code. owner == null -> no dialogs except the running check in interactive mode.
    public static int Install(string dir, bool desktop, IWin32Window owner)
    {
        string err = CheckDir(dir);
        if (err != null) { Env.Log("bad folder: " + err); if (owner != null) MessageBox.Show(owner, err, Env.AppName, MessageBoxButtons.OK, MessageBoxIcon.Warning); return 6; }
        dir = Env.Norm(dir);
        bool upgrade = Sys.HasMarker(dir);
        Env.Log((upgrade ? "upgrade: " : "install: ") + dir + " version " + Env.Version);
        if (upgrade && !Sys.WaitAppClosed(dir, owner)) return 5;   // fresh folder: a running portable copy does not matter

        // 1. extract payload to a staging folder first (a broken download fails here, before anything is touched)
        Directory.CreateDirectory(Env.TempDir);
        string stage = Path.Combine(Env.TempDir, "FastConfig-setup-" + Guid.NewGuid().ToString("N").Substring(0, 8));
        Directory.CreateDirectory(stage);
        try
        {
            using (Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream("payload.zip"))
            {
                if (s == null) throw new InvalidOperationException("payload missing from setup");
                using (var z = new ZipArchive(s, ZipArchiveMode.Read))
                {
                    string root = Env.Norm(stage) + "\\";
                    foreach (ZipArchiveEntry e in z.Entries)
                    {
                        string rel = e.FullName.Replace('/', '\\');
                        if (rel.Length == 0) continue;
                        string full = Path.GetFullPath(Path.Combine(stage, rel));
                        if (!full.StartsWith(root, StringComparison.OrdinalIgnoreCase)) throw new InvalidOperationException("bad entry " + e.FullName);
                        if (rel.EndsWith("\\")) { Directory.CreateDirectory(full); continue; }
                        Directory.CreateDirectory(Path.GetDirectoryName(full));
                        e.ExtractToFile(full, true);
                    }
                }
            }

            // The Fortnite plugin, when asked for: staged with the app, replaces an installed copy
            if (WithFortnite) ExtractPlugin(Path.Combine(stage, @"plugins\fortnite"));

            // 2. replace the app files (everything in a marked folder is ours; user data lives in %APPDATA%).
            //    plugins\ is kept: the player installed them; the app itself fetches a new version when it needs one.
            if (upgrade)
            {
                string plugins = Path.Combine(dir, "plugins");
                string old = Path.Combine(plugins, "fortnite");
                if (WithFortnite && Directory.Exists(old)) Directory.Delete(old, true);
                foreach (string f in Directory.GetFiles(dir, "*", SearchOption.AllDirectories)) { if (Under(f, plugins)) continue; File.SetAttributes(f, FileAttributes.Normal); File.Delete(f); }
                var subs = new List<string>(Directory.GetDirectories(dir, "*", SearchOption.AllDirectories));
                subs.Sort(delegate(string a, string b) { return b.Length.CompareTo(a.Length); });
                foreach (string d in subs) { if (Under(d, plugins) || string.Equals(d, plugins, StringComparison.OrdinalIgnoreCase)) continue; Directory.Delete(d, false); }
            }
            Directory.CreateDirectory(dir);
            CopyTree(stage, dir);
            File.WriteAllText(Path.Combine(dir, Env.MarkerFile), "FastConfig install marker. Do not delete: the uninstaller uses it.\r\nversion=" + Env.Version + "\r\n", Encoding.ASCII);
        }
        finally { Sys.TryDeleteTree(stage); }

        // 3. shortcuts
        string exe = Path.Combine(dir, "FastConfig.exe");
        Sys.MakeShortcut(Path.Combine(Env.StartMenuDir, "FastConfig.lnk"), exe, null, "FastConfig");
        Sys.MakeShortcut(Path.Combine(Env.StartMenuDir, "FastConfig - Emergency reset.lnk"), Path.Combine(dir, "FastConfig - Emergency reset.exe"), null, "Screen, colours and Fortnite resolution back to normal");
        string desk = Path.Combine(Env.DesktopDir, "FastConfig.lnk");
        if (desktop) Sys.MakeShortcut(desk, exe, null, "FastConfig");
        else Sys.RemoveShortcut(desk, dir);

        // 4. Installed apps entry
        using (RegistryKey k = Registry.CurrentUser.CreateSubKey(Env.UninstallKey))
        {
            string un = Path.Combine(dir, "uninstall.exe");
            k.SetValue("DisplayName", "FastConfig");
            k.SetValue("DisplayVersion", Env.Version);
            k.SetValue("Publisher", Env.Publisher);
            k.SetValue("InstallLocation", dir);
            k.SetValue("DisplayIcon", exe + ",0");
            k.SetValue("UninstallString", "\"" + un + "\"");
            k.SetValue("QuietUninstallString", "\"" + un + "\" /silent");
            k.SetValue("EstimatedSize", (int)Math.Min(int.MaxValue, Sys.DirSizeKb(dir)), RegistryValueKind.DWord);
            k.SetValue("InstallDate", DateTime.Now.ToString("yyyyMMdd"));
            k.SetValue("NoModify", 1, RegistryValueKind.DWord);
            k.SetValue("NoRepair", 1, RegistryValueKind.DWord);
        }
        Env.Log("done");
        return 0;
    }

    public static bool WithFortnite;
    public static bool HasPlugin { get { return Assembly.GetExecutingAssembly().GetManifestResourceInfo("plugin-fortnite.zip") != null; } }

    static bool Under(string path, string folder) { return path.StartsWith(folder + "\\", StringComparison.OrdinalIgnoreCase); }

    static void ExtractPlugin(string to)
    {
        using (Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream("plugin-fortnite.zip"))
        {
            if (s == null) { Env.Log("no plugin in this setup"); return; }
            using (var z = new ZipArchive(s, ZipArchiveMode.Read))
            {
                string root = Env.Norm(to) + "\\";
                foreach (ZipArchiveEntry e in z.Entries)
                {
                    string full = Path.GetFullPath(Path.Combine(to, e.FullName.Replace('/', '\\')));
                    if (!full.StartsWith(root, StringComparison.OrdinalIgnoreCase)) throw new InvalidOperationException("bad entry " + e.FullName);
                    Directory.CreateDirectory(Path.GetDirectoryName(full));
                    e.ExtractToFile(full, true);
                }
            }
            Env.Log("Fortnite plugin added");
        }
    }

    static void CopyTree(string src, string dst)
    {
        foreach (string d in Directory.GetDirectories(src, "*", SearchOption.AllDirectories))
            Directory.CreateDirectory(Path.Combine(dst, d.Substring(src.Length).TrimStart('\\')));
        foreach (string f in Directory.GetFiles(src, "*", SearchOption.AllDirectories))
            File.Copy(f, Path.Combine(dst, f.Substring(src.Length).TrimStart('\\')), true);
    }
}

class SetupForm : Form
{
    TextBox path; Button browse, ok, cancel; CheckBox desk, open, fortnite; Label status;
    bool done;
    public int Result = 2;

    public SetupForm(string dir, bool desktop, string installedVersion)
    {
        bool upgrade = installedVersion != null;
        Text = "FastConfig " + Env.Version + " Setup";
        FormBorderStyle = FormBorderStyle.FixedDialog; MaximizeBox = false; MinimizeBox = true;
        StartPosition = FormStartPosition.CenterScreen; AutoScaleMode = AutoScaleMode.Font; Font = new Font("Segoe UI", 9f);
        ClientSize = new Size(460, 176);
        try { Icon = Icon.ExtractAssociatedIcon(Assembly.GetExecutingAssembly().Location); } catch { }

        var lbl = new Label { Text = "Install location", Location = new Point(16, 14), AutoSize = true };
        path = new TextBox { Text = dir, Location = new Point(16, 34), Size = new Size(340, 23), ReadOnly = upgrade };
        browse = new Button { Text = "Browse...", Location = new Point(362, 33), Size = new Size(82, 25), Enabled = !upgrade };
        desk = new CheckBox { Text = "Create desktop shortcut", Checked = desktop, Location = new Point(16, 68), AutoSize = true };
        open = new CheckBox { Text = "Open FastConfig", Checked = true, Location = new Point(16, 68), AutoSize = true, Visible = false };
        fortnite = new CheckBox { Text = "Add the Fortnite plugin (for Fortnite players)", Checked = Setup.WithFortnite || Directory.Exists(Path.Combine(dir, @"plugins\fortnite")), Location = new Point(16, 94), AutoSize = true, Visible = Setup.HasPlugin };
        status = new Label { Text = upgrade ? "Installed: " + installedVersion : "", Location = new Point(16, 142), AutoSize = true, ForeColor = SystemColors.GrayText };
        ok = new Button { Text = upgrade ? "Update" : "Install", Location = new Point(270, 136), Size = new Size(84, 27) };
        cancel = new Button { Text = "Cancel", Location = new Point(360, 136), Size = new Size(84, 27) };
        Controls.AddRange(new Control[] { lbl, path, browse, desk, open, fortnite, status, ok, cancel });
        AcceptButton = ok; CancelButton = cancel;

        browse.Click += delegate
        {
            using (var fb = new FolderBrowserDialog())
            {
                fb.Description = "Install location";
                try { string p = Path.GetDirectoryName(path.Text); if (Directory.Exists(p)) fb.SelectedPath = p; } catch { }
                if (fb.ShowDialog(this) == DialogResult.OK)
                {
                    string sel = fb.SelectedPath;
                    // picking a parent folder (e.g. D:\Games) -> install into D:\Games\FastConfig
                    if (!string.Equals(Path.GetFileName(sel.TrimEnd('\\')), "FastConfig", StringComparison.OrdinalIgnoreCase)) sel = Path.Combine(sel, "FastConfig");
                    path.Text = sel;
                }
            }
        };
        cancel.Click += delegate { Close(); };
        ok.Click += delegate { OnOk(); };
    }

    void OnOk()
    {
        if (done)
        {
            if (open.Checked)
            {
                try { Process.Start(new ProcessStartInfo(Path.Combine(Env.Norm(path.Text), "FastConfig.exe")) { UseShellExecute = true, WorkingDirectory = Env.Norm(path.Text) }).Dispose(); } catch { }
            }
            Close();
            return;
        }
        string err = Setup.CheckDir(path.Text);
        if (err != null) { MessageBox.Show(this, err, Env.AppName, MessageBoxButtons.OK, MessageBoxIcon.Warning); return; }
        ok.Enabled = cancel.Enabled = browse.Enabled = desk.Enabled = fortnite.Enabled = false; path.ReadOnly = true;
        Setup.WithFortnite = Setup.HasPlugin && fortnite.Checked;
        status.Text = "Installing..."; Cursor = Cursors.WaitCursor; Refresh();
        int c;
        try { c = Setup.Install(path.Text, desk.Checked, this); }
        catch (Exception e) { Env.Log("ERROR " + e); MessageBox.Show(this, "Setup failed:\n" + e.Message, Env.AppName, MessageBoxButtons.OK, MessageBoxIcon.Error); c = 1; }
        Cursor = Cursors.Default;
        Result = c;
        if (c == 0)
        {
            done = true;
            desk.Visible = false; fortnite.Visible = false; open.Visible = true;
            status.Text = "FastConfig " + Env.Version + " is installed.";
            ok.Text = "Close"; ok.Enabled = true; cancel.Visible = false;
            ok.Location = cancel.Location;
            return;
        }
        status.Text = c == 5 ? "FastConfig is running." : "Not installed.";
        ok.Enabled = cancel.Enabled = true; desk.Enabled = true; fortnite.Enabled = true;
        bool up = Sys.HasMarker(path.Text);
        browse.Enabled = !up; path.ReadOnly = up;
    }
}
#endif
