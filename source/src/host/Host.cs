// FastConfig host: FastConfig.exe. A small .NET Framework 4 program (C# 5, no SDK) that runs the PowerShell app in-process.
//   - no console window (winexe), icon + version info, one instance (named mutex)
//   - one dedicated STA thread with its own runspace (STA, ReuseThread) running TryhardSwitch.ps1 from the folder next to the exe
//   - the native DLL built with the app (bin\Tryhard.<hash>.dll) is dropped into the data bin folder before the script starts, so
//     src\native\Loader.ps1 finds it and skips Add-Type (dev mode, no DLL shipped: the loader compiles it as before)
//   - crash handling: unhandled exception -> app.log, screen put back (app restore path, else the resolution saved at start)
//   - clean exit: leftover overlay windows closed, recovery file marked clean, process ends even if a helper thread lingers
// Command line: everything is forwarded to the script (-Reset, -Shots <dir>, -Minimized). Host-only switches (start with /):
//   /selftest        no message boxes (exit code only)          /appdir:<path>  app folder (default: folder of the exe)
//   /recovery        track the screen even with -Shots (test)    /crashtest      throw on a pool thread 2 s after start (test)
//   /waitpid:<pid>   start once that process has ended (Settings > Restart now)
// Exit codes: 0 ok, 1 crashed / script failed, 2 app files missing, 3 PowerShell host failed, 4 already running.
// Defines: RESETEXE builds the "Emergency reset" variant (adds -Reset).
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Management.Automation;
using System.Management.Automation.Runspaces;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;

static class FastConfigHost
{
    const string Title = "FastConfig";
    const string HostMutexName = "Local\\FastConfig.Host";
    const string AppMutexName = "Local\\TryhardSwitch.SingleInstance";   // created by TryhardSwitch.ps1 itself (also by the old powershell.exe launch)

    static bool selftest, trackScreen, shotsOrReset;
    static string appDir, dataDir, logFile, recoveryFile;
    static volatile bool crashing;
    static Runspace runspace;
    static int exitCode;
    static int threadExceptions;

    [STAThread]
    static int Main(string[] args)
    {
        var fwd = new List<string>();
        bool crashTest = false;
        int waitPid = 0;
        foreach (string a in args)
        {
            if (a.StartsWith("/waitpid:", StringComparison.OrdinalIgnoreCase)) { int.TryParse(a.Substring(9), out waitPid); continue; }
            if (a.Equals("/selftest", StringComparison.OrdinalIgnoreCase)) selftest = true;
            else if (a.Equals("/recovery", StringComparison.OrdinalIgnoreCase)) trackScreen = true;
            else if (a.Equals("/crashtest", StringComparison.OrdinalIgnoreCase)) crashTest = true;
            else if (a.StartsWith("/appdir:", StringComparison.OrdinalIgnoreCase)) appDir = a.Substring(8);
            else fwd.Add(a);
        }
#if RESETEXE
        if (!fwd.Exists(delegate(string s) { return s.Equals("-Reset", StringComparison.OrdinalIgnoreCase); })) fwd.Insert(0, "-Reset");
#endif
        bool reset = fwd.Exists(delegate(string s) { return s.Equals("-Reset", StringComparison.OrdinalIgnoreCase); });
        bool shots = fwd.Exists(delegate(string s) { return s.Equals("-Shots", StringComparison.OrdinalIgnoreCase); });
        shotsOrReset = reset || shots;

        if (appDir == null) appDir = AppDomain.CurrentDomain.BaseDirectory;
        appDir = Path.GetFullPath(appDir).TrimEnd('\\', '/');
        string script = Path.Combine(appDir, "TryhardSwitch.ps1");
        if (!File.Exists(script) || !Directory.Exists(Path.Combine(appDir, "src")))
            return Fail(2, "FastConfig cannot find its files.\n\nExpected next to this program:\n  TryhardSwitch.ps1\n  src\\\n\nLooked in: " + appDir + "\n\nExtract the whole zip (do not run the .exe from inside the zip) and keep the files together.");

        string env = Environment.GetEnvironmentVariable("TRYHARD_DATA");
        bool custom = !string.IsNullOrEmpty(env);
        dataDir = custom ? env : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "TryhardSwitch");
        string binDir = custom ? Path.Combine(env, "bin") : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "TryhardSwitch\\bin");
        logFile = Path.Combine(dataDir, "app.log");
        recoveryFile = Path.Combine(dataDir, "host-recovery.txt");
        try { Directory.CreateDirectory(dataDir); } catch { }

        // "Restart now" (Restart-FastConfig, src\core\I18n.ps1): wait for the instance that asked to end, then start as
        // usual. The saved language applies: a pin of that process is not kept.
        if (waitPid > 0)
        {
            Environment.SetEnvironmentVariable("TRYHARD_LANG", null);
            try { using (Process old = Process.GetProcessById(waitPid)) old.WaitForExit(60000); } catch { }
        }

        // One instance per data folder: a test run (TRYHARD_DATA set) must never block the user's own FastConfig.
        string tag = custom ? ".test." + (env.ToLowerInvariant().GetHashCode() & 0x7fffffff).ToString() : "";
        string hostMutexName = HostMutexName + tag, appMutexName = AppMutexName + tag;
        // -Reset (rescue) and -Shots (off-screen check) never count, as in the script.
        Mutex hostMutex = null;
        EventWaitHandle showAsk = null, showOk = null;
        if (!shotsOrReset)
        {
            // already running: its window is shown (also from the tray); -Minimized (start with Windows) never asks
            string showName = ShowSignalName(dataDir);
            bool mayAsk = !fwd.Exists(delegate(string s) { return s.Equals("-Minimized", StringComparison.OrdinalIgnoreCase); });
            bool created;
            hostMutex = new Mutex(true, hostMutexName, out created);
            bool other = !created;
            if (!other) { Mutex m; if (Mutex.TryOpenExisting(appMutexName, out m)) { m.Close(); other = true; } }
            if (other)
            {
                int answer = mayAsk ? AskToShow(showName, created ? null : hostMutex, 15000) : 0;
                if (answer != 2)
                {
                    if (!created) hostMutex.Close();
                    else { try { hostMutex.ReleaseMutex(); } catch { } hostMutex.Close(); }
                    if (answer == 1) return 4;
                    return Fail(4, "FastConfig is already running (check the notification area near the clock).");
                }
                // it was closing and has ended: this launch starts
            }
            // created now, so that a launch made while this one is still starting is not lost
            try
            {
                showAsk = new EventWaitHandle(false, EventResetMode.AutoReset, showName);
                showOk = new EventWaitHandle(false, EventResetMode.AutoReset, showName + ".ok");
            }
            catch (Exception ex) { Log("WARN", "Second launch events: " + ex.Message); }
        }

        Application.ThreadException += OnThreadException;
        AppDomain.CurrentDomain.UnhandledException += OnUnhandled;
        Environment.CurrentDirectory = appDir;
        Environment.SetEnvironmentVariable("FASTCONFIG_HOST", "1");
        Environment.SetEnvironmentVariable("FASTCONFIG_EXE", Application.ExecutablePath);

        EnsureHiddenConsole();
        if (!shotsOrReset || trackScreen) TrackScreen();
        if (!shotsOrReset && !fwd.Exists(delegate(string s) { return s.Equals("-Minimized", StringComparison.OrdinalIgnoreCase); })) ShowLoadingCover();
        PlaceNativeDll(binDir);
        if (crashTest) ThreadPool.QueueUserWorkItem(delegate { Thread.Sleep(2000); throw new InvalidOperationException("FastConfig host crash test"); });

        var worker = new Thread(delegate() { RunApp(script, fwd); }, 32 * 1024 * 1024);
        worker.Name = "FastConfig app";
        worker.SetApartmentState(ApartmentState.STA);
        worker.Start();
        worker.Join();
        coverDrop = true;

        // Clean exit (also after a script failure): nothing may stay behind.
        try { if (exitCode == 0) MarkClean(); } catch { }
        if (showAsk != null) showAsk.Close();
        if (showOk != null) showOk.Close();
        if (hostMutex != null) { try { hostMutex.ReleaseMutex(); } catch { } }
        Log("INFO", "Host exit " + exitCode);
        Environment.Exit(exitCode);   // helper threads / timers of the app must not keep the process alive
        return exitCode;
    }

    // ---- loading cover -------------------------------------------------------------------------------------------
    // PowerShell needs a few seconds to load the app: right after the click a window of the same size and place plays the
    // start of the opening animation (src\ui\IntroShapes.cs) and holds it. The app then shows its window underneath, draws
    // the same picture and calls "FastConfig.Cover" to take it away (src\ui\Intro.cs Launch). The colours are the ones the
    // app saved last time (<data>\splash.txt); no file or animations off = no cover.
    static volatile bool coverDrop;

    static void ShowLoadingCover()
    {
        try
        {
            string splash = Path.Combine(dataDir, "splash.txt");
            if (!File.Exists(splash)) return;
            string[] v = File.ReadAllText(splash).Split(';');
            if (v.Length < 5 || v[4].Trim() != "1" || !SystemInformation.UIEffectsEnabled || !SystemInformation.IsMenuAnimationEnabled) return;
            var c = new int[4];
            for (int i = 0; i < 4; i++) c[i] = int.Parse(v[i], CultureInfo.InvariantCulture);
            // where the app's window was left (fields 6-9 of splash.txt: left;top;width;height, written by Intro.SaveSplash): the cover
            // goes there, a maximised window included; unusable or off every screen = the default place below
            Rectangle saved = Rectangle.Empty;
            if (v.Length >= 9)
            {
                int[] b = new int[4]; bool okb = true;
                for (int i = 0; i < 4; i++) { if (!int.TryParse(v[5 + i], NumberStyles.Integer, CultureInfo.InvariantCulture, out b[i])) okb = false; }
                if (okb && b[2] >= 640 && b[3] >= 420)
                {
                    Rectangle r = new Rectangle(b[0], b[1], b[2], b[3]);
                    foreach (Screen s in Screen.AllScreens) { if (s.WorkingArea.Contains(r)) { saved = r; break; } }
                }
            }
            var look = new IntroShapes.Look(Color.FromArgb(c[0]), Color.FromArgb(c[1]), c[2] == 0 ? Color.Empty : Color.FromArgb(c[2]), c[3] == 0 ? Color.Empty : Color.FromArgb(c[3]));
            AppDomain.CurrentDomain.SetData("FastConfig.Cover", new Action(delegate { coverDrop = true; }));
            var t = new Thread(delegate()
            {
                try { using (var f = new LoadingCover(look, saved)) Application.Run(f); }
                catch (Exception ex) { Log("WARN", "Loading cover: " + ex.Message); }
            });
            t.IsBackground = true;
            t.Name = "FastConfig cover";
            t.SetApartmentState(ApartmentState.STA);
            t.Start();
        }
        catch (Exception ex) { Log("WARN", "Loading cover: " + ex.Message); }
    }

    class LoadingCover : Form
    {
        readonly IntroShapes.Look look;
        readonly Stopwatch clock = new Stopwatch();
        readonly System.Windows.Forms.Timer tick = new System.Windows.Forms.Timer();
        bool arrived, marked;

        public LoadingCover(IntroShapes.Look colours, Rectangle saved)
        {
            look = colours;
            Text = "FastConfig loading";
            FormBorderStyle = FormBorderStyle.None;
            ShowInTaskbar = false;
            StartPosition = FormStartPosition.Manual;
            BackColor = look.Bg;
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.Opaque, true);
            // where the app's window will be (MainWindow.ps1: 1040 x 700 centred on the screen of the pointer, or smaller)
            Rectangle wa = Screen.FromPoint(Control.MousePosition).WorkingArea;
            int w = Math.Min(1040, wa.Width), h = Math.Min(700, wa.Height);
            Bounds = saved.IsEmpty ? new Rectangle(wa.X + (wa.Width - w) / 2, wa.Y + (wa.Height - h) / 2, w, h) : saved;
            Opacity = 0;
            tick.Interval = 15;
            tick.Tick += delegate { Step(); };
        }
        protected override void OnShown(EventArgs e) { base.OnShown(e); clock.Start(); tick.Start(); }
        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            // test runs (TRYHARD_DATA set) never put anything on the real screen, like the app's windows (TestShade)
            if (!string.IsNullOrEmpty(Environment.GetEnvironmentVariable("TRYHARD_DATA")) && Environment.GetEnvironmentVariable("TRYHARD_REAL_DISPLAY") != "1")
            {
                try { int yes = 1; DwmSetWindowAttribute(Handle, 13, ref yes, 4); } catch { }
            }
        }
        void Step()
        {
            float t = (float)clock.Elapsed.TotalMilliseconds;
            if (coverDrop || t > 30000f) { tick.Stop(); Close(); return; }   // 30 s: never left on screen
            if (!arrived)
            {
                // the window arrives from depth (0 .. 300 ms): it fades and grows from 94 %
                float p = IntroShapes.Out(t / 300f), sc = 0.94f + 0.06f * p;
                Region old = Region;
                arrived = t >= 300f;
                Region = arrived ? null : new Region(new RectangleF(Width * (1f - sc) / 2f, Height * (1f - sc) / 2f, Width * sc, Height * sc));
                if (old != null) old.Dispose();
                Opacity = arrived ? 0.999 : p * 0.999;
            }
            if (t < IntroShapes.SweepEndMs + 100f) Invalidate();
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            float t = clock.IsRunning ? (float)clock.Elapsed.TotalMilliseconds : 0f;
            Graphics g = e.Graphics;
            g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
            g.Clear(look.Bg);
            IntroShapes.Front(g, ClientSize, Math.Min(t, IntroShapes.PlanesHoldMs), t, Math.Min(t, IntroShapes.LogoHoldMs), PointF.Empty, 22f, look);
            if (!marked) { marked = true; PerfMark("cover"); }
        }
        protected override void Dispose(bool disposing) { if (disposing) tick.Dispose(); base.Dispose(disposing); }
    }

    // TRYHARD_PERF=<file>: same lines as Write-PerfMark in TryhardSwitch.ps1 (docs\PERF.md)
    static void PerfMark(string name)
    {
        try
        {
            string file = Environment.GetEnvironmentVariable("TRYHARD_PERF");
            if (!string.IsNullOrEmpty(file)) File.AppendAllText(file, name + " " + (int)(DateTime.Now - Process.GetCurrentProcess().StartTime).TotalMilliseconds + "\r\n");
        }
        catch { }
    }

    // ---- second launch -------------------------------------------------------------------------------------------
    // Same names as Get-ShowSignalName (src\core\Recovery.ps1): one pair of events per data folder.
    static string ShowSignalName(string folder)
    {
        using (var sha = System.Security.Cryptography.SHA1.Create())
        {
            byte[] h = sha.ComputeHash(Encoding.UTF8.GetBytes(folder.ToLowerInvariant()));
            var sb = new StringBuilder("Local\\TryhardSwitch.Show.");
            for (int i = 0; i < 6; i++) sb.Append(h[i].ToString("x2"));
            return sb.ToString();
        }
    }

    // 1 = the running window answered, 2 = that instance ended meanwhile (running is now ours), 0 = no answer
    static int AskToShow(string name, Mutex running, int ms)
    {
        try
        {
            EventWaitHandle ask, ok;
            if (!EventWaitHandle.TryOpenExisting(name, out ask)) return 0;
            using (ask)
            {
                if (!EventWaitHandle.TryOpenExisting(name + ".ok", out ok)) return 0;
                using (ok)
                {
                    ok.Reset();
                    AllowSetForegroundWindow(-1);   // this process was just started by the user: the running one may take the front
                    ask.Set();
                    if (running == null) return ok.WaitOne(ms) ? 1 : 0;
                    int i = WaitHandle.WaitAny(new WaitHandle[] { ok, running }, ms);
                    return i == 0 ? 1 : (i == 1 ? 2 : 0);
                }
            }
        }
        catch (AbandonedMutexException) { return 2; }
        catch (Exception ex) { Log("WARN", "Second launch: " + ex.Message); return 0; }
    }

    // ---- PowerShell ----------------------------------------------------------------------------------------------
    static void RunApp(string script, List<string> fwd)
    {
        try
        {
            Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException);
            InitialSessionState iss = InitialSessionState.CreateDefault();
            iss.AuthorizationManager = null;   // the scripts ship with the app: execution policy does not apply (same as -ExecutionPolicy Bypass)
            iss.ApartmentState = ApartmentState.STA;
            iss.ThreadOptions = PSThreadOptions.ReuseThread;
            runspace = RunspaceFactory.CreateRunspace(iss);
            runspace.ApartmentState = ApartmentState.STA;
            runspace.ThreadOptions = PSThreadOptions.ReuseThread;
            runspace.Open();
            using (PowerShell ps = PowerShell.Create())
            {
                ps.Runspace = runspace;
                ps.AddCommand(script, false);   // dot-sourced into the global scope: the app's functions stay usable for the cleanup below
                for (int i = 0; i < fwd.Count; i++)
                {
                    string a = fwd[i];
                    if (a.Length > 1 && a[0] == '-' && !char.IsDigit(a[1]))
                    {
                        string name = a.Substring(1);
                        if (i + 1 < fwd.Count && !(fwd[i + 1].Length > 1 && fwd[i + 1][0] == '-' && !char.IsDigit(fwd[i + 1][1]))) { ps.AddParameter(name, fwd[i + 1]); i++; }
                        else ps.AddParameter(name);
                    }
                    else ps.AddArgument(a);
                }
                try
                {
                    ps.Invoke();
                    foreach (ErrorRecord er in ps.Streams.Error) Log("WARN", "Script error: " + er.ToString());
                }
                catch (Exception ex)
                {
                    Log("ERROR", "Host: script ended with an exception: " + ex.ToString());
                    exitCode = 1;
                    HandleCrash(ex, true);
                    return;
                }
            }
            // Normal end: anything still open (overlay windows) goes now.
            RunSnippet("if (Get-Command Close-AllOverlayWindows -ErrorAction SilentlyContinue) { [void](Close-AllOverlayWindows) }", 5000);
        }
        catch (Exception ex)
        {
            Log("ERROR", "Host: PowerShell could not run: " + ex.ToString());
            exitCode = 3;
            Fail(3, "FastConfig could not start its PowerShell engine.\n\n" + ex.Message + "\n\nFastConfig needs Windows PowerShell 5.1 (included with Windows 10/11). Details in: " + logFile);
        }
        finally
        {
            try { if (runspace != null) { runspace.Dispose(); } } catch { }
        }
    }

    // Runs a short snippet in the app's runspace (same thread, runspace idle). Never throws.
    static bool RunSnippet(string code, int timeoutMs)
    {
        try
        {
            if (runspace == null || runspace.RunspaceStateInfo.State != RunspaceState.Opened) return false;
            using (PowerShell ps = PowerShell.Create())
            {
                ps.Runspace = runspace;
                ps.AddScript(code);
                IAsyncResult ar = ps.BeginInvoke();
                if (!ar.AsyncWaitHandle.WaitOne(timeoutMs)) { try { ps.Stop(); } catch { } return false; }
                ps.EndInvoke(ar);
                return true;
            }
        }
        catch (Exception ex) { Log("WARN", "Host cleanup: " + ex.Message); return false; }
    }

    // ---- crashes -------------------------------------------------------------------------------------------------
    static void OnThreadException(object sender, ThreadExceptionEventArgs e)
    {
        // A UI event handler threw: the window stays usable, the error goes to the log (UiWatch logs the PowerShell-side ones).
        if (Interlocked.Increment(ref threadExceptions) <= 100) Log("ERROR", "UI thread exception: " + e.Exception.ToString());
    }

    static void OnUnhandled(object sender, UnhandledExceptionEventArgs e)
    {
        Exception ex = e.ExceptionObject as Exception;
        Log("ERROR", "Unhandled exception" + (e.IsTerminating ? " (fatal)" : "") + ": " + (ex != null ? ex.ToString() : Convert.ToString(e.ExceptionObject)));
        if (!e.IsTerminating) return;
        exitCode = 1;
        HandleCrash(ex, false);
        Environment.Exit(1);
    }

    // Put the screen back, then tell the user. canUseApp = the app's runspace is idle, so its own restore path can run.
    static void HandleCrash(Exception ex, bool canUseApp)
    {
        if (crashing) return;
        crashing = true;
        coverDrop = true;
        string how = "";
        if (canUseApp)
        {
            // the app's own path: screen, colours, in-game resolution, session optimizer, history entry
            // fails (throws) unless the restore really ran and reported success: the box below must not claim more
            bool ok = RunSnippet("$ok = $false; if (Get-Command Invoke-CrashRestore -ErrorAction SilentlyContinue) { $r = Invoke-CrashRestore; $ok = [bool]$r.Ok }; if (Get-Command Close-AllOverlayWindows -ErrorAction SilentlyContinue) { [void](Close-AllOverlayWindows) }; if (-not $ok) { throw 'nothing restored' }; if (Get-Command Clear-RunMarker -ErrorAction SilentlyContinue) { Clear-RunMarker }", 15000);
            if (ok) how = "app";
        }
        // fallback / second check: the resolution saved at start
        string r = null;
        try { r = RestoreSavedScreen(); } catch (Exception e2) { Log("WARN", "Screen restore: " + e2.Message); }
        if (r != null && r.Length > 0) how += (how.Length > 0 ? " + " : "") + "saved resolution (" + r + ")";
        try { MarkState("crashed"); } catch { }
        Log("INFO", "Crash handled, restore: " + (how.Length > 0 ? how : "nothing to restore"));
        if (!selftest)
        {
            try
            {
                MessageBox.Show(CrashMessage(how) + (French() ? "\n\nD\u00e9tails dans\u00a0:\n" : "\n\nDetails in:\n") + logFile, Title, MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
            catch { }
        }
    }

    // The host does not use the app's language table (it may be what failed): English unless TRYHARD_LANG pins French (tests).
    // The Windows language is never used: French only when the player chose it.
    static bool French()
    {
        string e = (Environment.GetEnvironmentVariable("TRYHARD_LANG") ?? "").Trim().ToLowerInvariant();
        return e == "fr";
    }

    // how: what was really put back ("" = nothing).
    static string CrashMessage(string how)
    {
        if (French())
            return "FastConfig a rencontr\u00e9 une erreur inattendue et doit se fermer.\n\n" + (how.Length > 0
                ? "Ton \u00e9cran a \u00e9t\u00e9 remis \u00e0 la normale."
                : "Impossible de v\u00e9rifier ton \u00e9cran ou tes r\u00e9glages. Si quelque chose cloche, lance \u00ab\u202fFastConfig - Emergency reset\u202f\u00bb.");
        return "FastConfig hit an unexpected error and has to close.\n\n" + (how.Length > 0
            ? "Your screen was put back to normal."
            : "It could not check your screen or settings. If something looks wrong, run \"FastConfig - Emergency reset\".");
    }

    // ---- screen recovery file ------------------------------------------------------------------------------------
    // Line 1: "state=running|clean|crashed pid=<n>", then one line per attached display: name|w|h|hz|bpp|x|y.
    static void TrackScreen()
    {
        try
        {
            string old = null;
            if (File.Exists(recoveryFile)) old = File.ReadAllText(recoveryFile);
            if (old != null && old.StartsWith("state=running", StringComparison.Ordinal) && !PidAlive(old))
            {
                // last session ended without a clean exit (killed, power cut) and the screen is not what it was at its start
                string diff = ScreenDiff(ParseModes(old));
                if (diff != null && !selftest &&
                    MessageBox.Show("FastConfig did not close properly last time and your screen is not the way it was.\n\nPut it back to " + diff + "?",
                        Title, MessageBoxButtons.YesNo, MessageBoxIcon.Question) == DialogResult.Yes)
                {
                    RestoreModes(ParseModes(old));
                    Log("INFO", "Screen put back at start from the recovery file: " + diff);
                }
            }
            WriteRecovery("running", CurrentModes());
        }
        catch (Exception ex) { Log("WARN", "Recovery file: " + ex.Message); }
    }

    static bool PidAlive(string content)
    {
        try
        {
            int i = content.IndexOf(" pid=", StringComparison.Ordinal);
            if (i < 0) return false;
            int j = content.IndexOf('\n', i); if (j < 0) j = content.Length;
            int pid = int.Parse(content.Substring(i + 5, j - i - 5).Trim(), CultureInfo.InvariantCulture);
            if (pid == Process.GetCurrentProcess().Id) return false;
            Process p = Process.GetProcessById(pid);
            bool alive = !p.HasExited;
            p.Dispose();
            return alive;
        }
        catch { return false; }
    }

    static void WriteRecovery(string state, List<string> modes)
    {
        var sb = new StringBuilder("state=" + state + " pid=" + Process.GetCurrentProcess().Id + "\n");
        foreach (string m in modes) sb.Append(m).Append('\n');
        File.WriteAllText(recoveryFile, sb.ToString(), new UTF8Encoding(false));
    }

    static void MarkClean() { MarkState("clean"); }

    static void MarkState(string state)
    {
        if (shotsOrReset && !trackScreen) return;
        if (!File.Exists(recoveryFile)) return;
        string t = File.ReadAllText(recoveryFile);
        int nl = t.IndexOf('\n');
        if (nl < 0) return;
        File.WriteAllText(recoveryFile, "state=" + state + " pid=" + Process.GetCurrentProcess().Id + t.Substring(nl), new UTF8Encoding(false));
    }

    // Puts back the resolution saved at start if it differs. Returns a short description, or null when nothing was needed.
    static string RestoreSavedScreen()
    {
        if (shotsOrReset && !trackScreen) return null;
        if (!File.Exists(recoveryFile)) return null;
        string t = File.ReadAllText(recoveryFile);
        List<string> saved = ParseModes(t);
        string diff = ScreenDiff(saved);
        if (diff == null) return null;
        RestoreModes(saved);
        return diff;
    }

    static List<string> ParseModes(string t)
    {
        var l = new List<string>();
        foreach (string line in t.Split('\n')) { string s = line.Trim(); if (s.Length > 0 && !s.StartsWith("state=", StringComparison.Ordinal) && s.Split('|').Length >= 7) l.Add(s); }
        return l;
    }

    static string ScreenDiff(List<string> saved)
    {
        string diff = null;
        foreach (string s in saved)
        {
            string[] p = s.Split('|');
            DEVMODE dm;
            if (!GetMode(p[0], out dm)) continue;
            if (dm.dmPelsWidth.ToString() != p[1] || dm.dmPelsHeight.ToString() != p[2] || dm.dmDisplayFrequency.ToString() != p[3])
            { diff = (diff == null ? "" : diff + ", ") + p[1] + "x" + p[2] + " " + p[3] + " Hz"; }
        }
        return diff;
    }

    static void RestoreModes(List<string> saved)
    {
        foreach (string s in saved)
        {
            string[] p = s.Split('|');
            DEVMODE dm;
            if (!GetMode(p[0], out dm)) continue;
            dm.dmPelsWidth = uint.Parse(p[1]); dm.dmPelsHeight = uint.Parse(p[2]);
            dm.dmDisplayFrequency = uint.Parse(p[3]); dm.dmBitsPerPel = uint.Parse(p[4]);
            dm.dmPositionX = int.Parse(p[5]); dm.dmPositionY = int.Parse(p[6]);
            dm.dmFields = DM_PELSWIDTH | DM_PELSHEIGHT | DM_DISPLAYFREQUENCY | DM_BITSPERPEL | DM_POSITION;
            int rc = ChangeDisplaySettingsExA(p[0], ref dm, IntPtr.Zero, CDS_UPDATEREGISTRY, IntPtr.Zero);
            Log("INFO", "Screen " + p[0] + " back to " + p[1] + "x" + p[2] + " " + p[3] + " Hz: result " + rc);
        }
    }

    static List<string> CurrentModes()
    {
        var l = new List<string>();
        for (uint i = 0; ; i++)
        {
            DISPLAY_DEVICE dd = new DISPLAY_DEVICE(); dd.cb = Marshal.SizeOf(typeof(DISPLAY_DEVICE));
            if (!EnumDisplayDevicesA(null, i, ref dd, 0)) break;
            if ((dd.StateFlags & 1) == 0) continue;   // not attached to the desktop
            DEVMODE dm;
            if (!GetMode(dd.DeviceName, out dm)) continue;
            l.Add(dd.DeviceName + "|" + dm.dmPelsWidth + "|" + dm.dmPelsHeight + "|" + dm.dmDisplayFrequency + "|" + dm.dmBitsPerPel + "|" + dm.dmPositionX + "|" + dm.dmPositionY);
        }
        return l;
    }

    static bool GetMode(string dev, out DEVMODE dm)
    {
        dm = new DEVMODE(); dm.dmSize = (ushort)Marshal.SizeOf(typeof(DEVMODE));
        return EnumDisplaySettingsA(dev, -1, ref dm);
    }

    // ---- native code, console, messages --------------------------------------------------------------------------
    // Dev mode: no bin\ folder next to the exe -> nothing happens and the loader compiles with Add-Type like before.
    static void PlaceNativeDll(string binDir)
    {
        try
        {
            string src = Path.Combine(appDir, "bin");
            if (!Directory.Exists(src)) return;
            string[] dlls = Directory.GetFiles(src, "Tryhard.*.dll");
            if (dlls.Length == 0) return;
            Directory.CreateDirectory(binDir);
            foreach (string d in dlls)
            {
                string dest = Path.Combine(binDir, Path.GetFileName(d));
                if (File.Exists(dest)) { Unblock(dest); continue; }
                string tmp = dest + "." + Process.GetCurrentProcess().Id + ".tmp";
                // bytes only: File.Copy keeps the "downloaded from the internet" mark of an extracted zip, and .NET then
                // refuses the DLL (every launch would compile the C# again)
                File.WriteAllBytes(tmp, File.ReadAllBytes(d));
                try { File.Move(tmp, dest); } catch { try { File.Delete(tmp); } catch { } }
            }
        }
        catch (Exception ex) { Log("WARN", "Native DLL not placed (the app compiles it itself): " + ex.Message); }
    }

    // Removes the Zone.Identifier stream (File.Delete refuses the ':' in .NET Framework). No stream: nothing happens.
    static void Unblock(string file) { DeleteFileW(file + ":Zone.Identifier"); }

    // A GUI process has no console: every console tool the app starts (powercfg ...) would open its own visible window.
    // A hidden console of our own is inherited by those children instead.
    static void EnsureHiddenConsole()
    {
        try
        {
            if (GetConsoleWindow() != IntPtr.Zero) return;
            if (!AllocConsole()) return;
            IntPtr w = GetConsoleWindow();
            if (w != IntPtr.Zero) ShowWindow(w, 0);
        }
        catch { }
    }

    static int Fail(int code, string msg)
    {
        coverDrop = true;
        if (!selftest) { try { MessageBox.Show(msg, Title, MessageBoxButtons.OK, MessageBoxIcon.Error); } catch { } }
        return code;
    }

    static readonly object logLock = new object();
    static void Log(string level, string msg)
    {
        try
        {
            if (logFile == null) return;
            lock (logLock)
            {
                try { FileInfo fi = new FileInfo(logFile); if (fi.Exists && fi.Length > 524288) File.Copy(logFile, logFile + ".old", true); if (fi.Exists && fi.Length > 524288) File.Delete(logFile); } catch { }
                File.AppendAllText(logFile, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture) + " [" + level + "] " + msg + "\r\n", new UTF8Encoding(true));
            }
        }
        catch { }
    }

    // ---- P/Invoke ------------------------------------------------------------------------------------------------
    const uint DM_POSITION = 0x20, DM_BITSPERPEL = 0x40000, DM_PELSWIDTH = 0x80000, DM_PELSHEIGHT = 0x100000, DM_DISPLAYFREQUENCY = 0x400000;
    const uint CDS_UPDATEREGISTRY = 1;

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
    struct DEVMODE
    {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
        public ushort dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra;
        public uint dmFields;
        public int dmPositionX, dmPositionY;
        public uint dmDisplayOrientation, dmDisplayFixedOutput;
        public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
        public ushort dmLogPixels;
        public uint dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
        public uint dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
    struct DISPLAY_DEVICE
    {
        public int cb;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceString;
        public int StateFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceID;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceKey;
    }

    [DllImport("user32.dll", CharSet = CharSet.Ansi)] static extern bool EnumDisplaySettingsA(string dev, int mode, ref DEVMODE dm);
    [DllImport("user32.dll", CharSet = CharSet.Ansi)] static extern bool EnumDisplayDevicesA(string dev, uint i, ref DISPLAY_DEVICE dd, uint flags);
    [DllImport("user32.dll", CharSet = CharSet.Ansi)] static extern int ChangeDisplaySettingsExA(string dev, ref DEVMODE dm, IntPtr hwnd, uint flags, IntPtr lParam);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool DeleteFileW(string path);
    [DllImport("kernel32.dll")] static extern bool AllocConsole();
    [DllImport("kernel32.dll")] static extern IntPtr GetConsoleWindow();
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] static extern bool AllowSetForegroundWindow(int pid);
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int attr, ref int value, int size);
}
