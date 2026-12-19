// FastConfig launcher: starts TryhardSwitch.ps1 with a hidden PowerShell, no console window.
// Build: csc /target:winexe (see Build-Exe.ps1). Define RESETEXE to build the "emergency reset" variant.
// Switches (consumed here, not forwarded): /selftest  -> no MessageBox, exit code only.
//   /appdir:<path> -> override app folder (testing).
// Exit codes: 0 ok, 2 app folder missing, 3 PowerShell failed to start.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyTitle("FastConfig")]
[assembly: AssemblyProduct("FastConfig")]
[assembly: AssemblyDescription("FastConfig launcher")]
[assembly: AssemblyCompany("FastConfig")]
[assembly: AssemblyCopyright("FastConfig")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]

static class Launcher
{
    [STAThread]
    static int Main(string[] args)
    {
        bool selftest = false;
        string appDir = null;
        var fwd = new List<string>();
        foreach (string a in args)
        {
            if (a.Equals("/selftest", StringComparison.OrdinalIgnoreCase)) selftest = true;
            else if (a.StartsWith("/appdir:", StringComparison.OrdinalIgnoreCase)) appDir = a.Substring(8);
            else fwd.Add(a);
        }
#if RESETEXE
        if (!fwd.Exists(delegate(string s) { return s.Equals("-Reset", StringComparison.OrdinalIgnoreCase); })) fwd.Insert(0, "-Reset");
#endif
        if (appDir == null) appDir = AppDomain.CurrentDomain.BaseDirectory;
        appDir = appDir.TrimEnd('\\', '/');
        string script = Path.Combine(appDir, "TryhardSwitch.ps1");
        if (!File.Exists(script) || !Directory.Exists(Path.Combine(appDir, "src")))
            return Fail(selftest, 2, "FastConfig cannot find its files.\n\nExpected next to this program:\n  TryhardSwitch.ps1\n  src\\\n\nLooked in: " + appDir + "\n\nExtract the whole zip (do not run the .exe from inside the zip) and keep the files together.");

        var sb = new System.Text.StringBuilder("-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File \"" + script + "\"");
        foreach (string a in fwd) sb.Append(' ').Append(Quote(a));
        var psi = new ProcessStartInfo("powershell.exe", sb.ToString());
        psi.WorkingDirectory = appDir;
        psi.UseShellExecute = false;
        psi.CreateNoWindow = true;
        psi.WindowStyle = ProcessWindowStyle.Hidden;
        try
        {
            using (Process p = Process.Start(psi))
            {
                if (p == null) return Fail(selftest, 3, "Windows PowerShell could not be started.");
                if (selftest) { p.WaitForExit(30000); }
            }
        }
        catch (Exception ex)
        {
            return Fail(selftest, 3, "Windows PowerShell could not be started.\n\n" + ex.Message + "\n\nFastConfig needs Windows PowerShell 5.1 (included with Windows 10/11).");
        }
        return 0;
    }

    static string Quote(string a)
    {
        if (a.Length > 0 && a.IndexOfAny(new[] { ' ', '\t', '"' }) < 0) return a;
        return "\"" + a.Replace("\"", "\\\"") + "\"";
    }

    static int Fail(bool silent, int code, string msg)
    {
        if (!silent) MessageBox.Show(msg, "FastConfig", MessageBoxButtons.OK, MessageBoxIcon.Error);
        return code;
    }
}
