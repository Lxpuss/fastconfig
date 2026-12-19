# Overlay thread soak (off-screen only): do the overlays keep animating while the main PowerShell thread is blocked, and does
# the main thread keep running while the overlay thread is blocked?  Run:  powershell -File tests\OverlaySoak.ps1 [-Seconds 3]
# Safety: nothing is ever drawn on a real screen. Input / stats / session / Decor / Now playing windows use the fake working area
# ScreenFit.TestArea at -30000, the crosshair is shifted by CrossOverlay.TestShift (-30000). TRYHARD_DATA points to a fresh temp
# folder; the real %APPDATA% data and tryhard-data.json are never read or written.
param([int]$Seconds = 3, [string]$Dll = '')
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'   # English UI text in this test process (docs\I18N-PLAN.md)
$root = Split-Path $PSScriptRoot -Parent
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('soak-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force -Path $tmp | Out-Null
$env:TRYHARD_DATA = $tmp
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
if (-not $Dll) {
    $src = Get-Content (Join-Path $root 'src\native\Loader.ps1') -Raw
    $files = @(); foreach ($m in [regex]::Matches($src, "'(src\\[^']+\.cs)'")) { $files += (Join-Path $root $m.Groups[1].Value) }
    $Dll = Join-Path $tmp 'Tryhard.soak.dll'
    Add-Type -Path $files -ReferencedAssemblies 'System.Windows.Forms', 'System.Drawing' -OutputAssembly $Dll -OutputType Library
}
Add-Type -Path $Dll
Add-Type -ReferencedAssemblies $Dll, 'System.Windows.Forms', 'System.Drawing' -TypeDefinition @'
using System; using System.Runtime.InteropServices; using System.Threading; using System.Windows.Forms;
public static class SoakDrive {
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
    public static volatile uint OverlayNative;
    public static void Init() { OverlayThread.Post(delegate { OverlayNative = GetCurrentThreadId(); }); }
    public static uint OwnerOf(IntPtr h) { uint pid; return GetWindowThreadProcessId(h, out pid); }
    static System.Windows.Forms.Timer t; public static volatile uint Affinity = 12345; public static volatile bool OnOverlayThread;
    public static void ToggleMove(CrossLive l) { OverlayThread.Post(delegate { t = new System.Windows.Forms.Timer(); t.Interval = 300; bool on = false; t.Tick += delegate { on = !on; l.InMove = on; l.Update(false); }; t.Start(); }); }
    public static void BlockOverlay(int ms) { OverlayThread.Post(delegate { Thread.Sleep(ms); }); }
    public static void RaiseTest(EventHandler h, object sender) { OverlayThread.Post(delegate { OnOverlayThread = OverlayThread.IsOverlay; OverlayThread.Raise(h, sender); }); }
    // makes + shows an input overlay ON the overlay thread (the main thread is blocked meanwhile) and reads its display affinity
    public static void ShowNewAndQuery() {
        OverlayThread.Post(delegate {
            var w = new InputOverlayWindow(); w.Show(); Thread.Sleep(300);
            Affinity = CaptureGuard.Query(w.Handle);
        });
    }
}
'@
[UiWatch]::Start((Join-Path $tmp 'app.log'))          # captures the main-thread context (PowerShell callbacks come back here)
[ScreenFit]::TestArea = New-Object Drawing.Rectangle(-30000, -30000, 1600, 900)
[CrossOverlay]::TestShift = New-Object Drawing.Point(-30000, -30000)
$mainId = [Threading.Thread]::CurrentThread.ManagedThreadId
function Pump([int]$ms) { $sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.ElapsedMilliseconds -lt $ms) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 4 } }
$fails = 0
function T($name, $ok, $info = '') { if ($ok) { Write-Host ("  ok   {0} {1}" -f $name, $info) } else { $script:fails++; Write-Host ("  FAIL {0} {1}" -f $name, $info) -ForegroundColor Red } }

# ---------- build every overlay, rainbow / motion so each one animates ----------
$in = New-Object InputOverlayWindow
$in.R.ConfigureAll(1, 0, 1, '', $false, 100, 100, 6, 4, 3, 12, 1, 100, '#000000', 'rainbow', '#FFFFFF', '#FFFFFF', '#000000', 100, 100, 100, 100, 100)
$in.PermX = 500; $in.PermY = 500
$pf = New-Object PerfOverlay; $pf.R.Style = 3; $pf.R.SetLook('rainbow', 100, 100); $pf.Corner = 0
$se = New-Object SessionOverlay; $se.R.SetLook('rainbow', 100, 100, 4)
$dc = New-Object DecorWindow; $dc.R.Kind = 1; $dc.R.Text = 'SOAK'; $dc.IdleFx = 3
$np = New-Object NpWindow; $ns = New-Object NpStyle; $ns.Motion = 'float'; $ns.Enter = 'none'; $np.Apply($ns, [NpInfo]::Sample())
$cx = New-Object CrossOverlay; $cd = New-Object CrossDoc; [CrossReact]::ApplyKind($cd, 'move'); $cd.RStrength = 80; foreach ($l in [CrossTemplates]::Build('Classic')) { [void]$cd.Layers.Add($l) }; $cx.Doc = $cd
$cl = New-Object CrossLive($cx); $cl.ManualInput = $true; $cl.SetDoc($cd)
$in.Show(); $pf.Show(); $se.Show(); $dc.Show(); $np.SetShown($true); $cx.Show(); $cl.Wake()
[SoakDrive]::ToggleMove($cl)
$wins = [ordered]@{ Input = $in; Stats = $pf; Session = $se; Decor = $dc; NowPlaying = $np; Crosshair = $cx }
Pump 1500
Write-Host "overlay thread running: $([OverlayThread]::Running), overlay thread id $([OverlayThread]::ThreadId), main thread id $mainId"
[SoakDrive]::Init(); Pump 200
$mainNative = [SoakDrive]::GetCurrentThreadId()
foreach ($k in $wins.Keys) { $o = [SoakDrive]::OwnerOf($wins[$k].Handle); T "$k window is owned by the overlay thread" (($o -eq [SoakDrive]::OverlayNative) -and ($o -ne $mainNative)) "(native thread $o)" }

# ---------- cadence helper: frames of every window in a time range ----------
function Snap { $h = @{}; foreach ($k in $wins.Keys) { $h[$k] = [long]$wins[$k].Renders }; $h }
function Cadence([string]$title, $a, $b, [double]$t0, [double]$t1, [bool]$expectFlowing) {
    $ft = [OverlayThread]::FrameTimes() | Where-Object { $_ -ge $t0 -and $_ -le $t1 }
    $gaps = @(); $prev = $null; foreach ($t in $ft) { if ($null -ne $prev) { $gaps += ($t - $prev) }; $prev = $t }
    $dur = $t1 - $t0
    $max = if ($gaps.Count) { ($gaps | Measure-Object -Maximum).Maximum * 1000 } else { $dur * 1000 }
    $fps = if ($dur -gt 0) { $ft.Count / $dur } else { 0 }
    Write-Host ("  {0}: {1} overlay frames in {2:N2} s = {3:N0} fps, longest gap between frames {4:N0} ms" -f $title, $ft.Count, $dur, $fps, $max)
    foreach ($k in $wins.Keys) { Write-Host ("      {0,-11} {1,5} frames ({2:N0} fps)" -f $k, ($wins[$k].Renders - $a[$k]), (($wins[$k].Renders - $a[$k]) / [Math]::Max(0.001, $dur))) }
    if ($expectFlowing) { foreach ($k in $wins.Keys) { T "$title : $k kept drawing" (($wins[$k].Renders - $a[$k]) -ge 5) } }
}
[OverlayThread]::RecordFrames = $true

# ---------- A: block the MAIN thread for $Seconds s (no message pumping at all) ----------
Write-Host "A. main thread blocked for $Seconds s"
[OverlayThread]::ResetFrames(); $a = Snap; $t0 = [ColorMode]::Clock; $b0 = [OverTicker]::Beats
Start-Sleep -Seconds $Seconds
$t1 = [ColorMode]::Clock; Cadence 'blocked main' $a (Snap) $t0 $t1 $true
T 'overlay clock beats kept coming' (([OverTicker]::Beats - $b0) -ge ($Seconds * 20)) "($([OverTicker]::Beats - $b0) beats, longest gap $([int]([OverTicker]::LongestGap * 1000)) ms)"
$gapA = ([OverlayThread]::FrameTimes() | Where-Object { $_ -ge $t0 -and $_ -le $t1 })
Pump 300

# ---------- A2: while the main thread is blocked, a NEW overlay is shown on the overlay thread: hidden from capture (streamer mode)? ----------
Write-Host 'A2. streamer mode (display affinity) with the main thread blocked'
$dummy = New-Object Windows.Forms.Form
[CaptureGuard]::Configure($true, $false, $dummy)
Pump 600
T 'streamer on: existing input overlay hidden from capture' ([CaptureGuard]::Query($in.Handle) -eq 0x11) "(affinity $([CaptureGuard]::Query($in.Handle)))"
[SoakDrive]::ShowNewAndQuery(); Start-Sleep -Milliseconds 1200      # main thread blocked, not pumping
T 'streamer on: overlay shown while the main thread was blocked is hidden at once' ([SoakDrive]::Affinity -eq 0x11) "(affinity $([SoakDrive]::Affinity))"
[CaptureGuard]::Configure($false, $true, $dummy)
Pump 800
T 'streamer off: affinity back to 0 (default)' ([CaptureGuard]::Query($in.Handle) -eq 0) "(affinity $([CaptureGuard]::Query($in.Handle)))"
$dummy.Dispose()

# ---------- B: block the OVERLAY thread; the main thread must keep its own cadence ----------
Write-Host "B. overlay thread blocked for $Seconds s"
$script:mainTicks = 0
$mt = New-Object Windows.Forms.Timer; $mt.Interval = 15; $mt.Add_Tick({ $script:mainTicks++ }); $mt.Start()
Pump 500; $base = $script:mainTicks
$sw = [Diagnostics.Stopwatch]::StartNew(); $script:mainTicks = 0
[SoakDrive]::BlockOverlay($Seconds * 1000)
$maxGap = 0; $last = $sw.Elapsed.TotalMilliseconds
while ($sw.Elapsed.TotalSeconds -lt $Seconds) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 2; $n = $sw.Elapsed.TotalMilliseconds; if ($n - $last -gt $maxGap) { $maxGap = $n - $last }; $last = $n }
$during = $script:mainTicks; $mt.Stop(); $mt.Dispose()
Write-Host ("  main thread: {0} timer ticks in {1} s while the overlay thread slept ({2:N0}/s; before: {3:N0}/s), longest main loop gap {4:N0} ms" -f $during, $Seconds, ($during / $Seconds), ($base / 0.5), $maxGap)
T 'main thread kept ticking while the overlay thread was blocked' ($during -ge ($Seconds * 20))
T 'main thread loop never stalled' ($maxGap -lt 250) "($([int]$maxGap) ms)"
Pump 600
$r0 = Snap; Pump 500; $r1 = Snap
T 'overlay thread recovered and draws again' ($r1['Input'] -gt $r0['Input'])

# ---------- C: PowerShell callbacks run on the MAIN thread ----------
Write-Host 'C. PowerShell callbacks'
$script:cbThread = -1
$h = [EventHandler]{ param($s, $e) $script:cbThread = [Threading.Thread]::CurrentThread.ManagedThreadId }
[SoakDrive]::RaiseTest($h, $in); Pump 400
T 'event raised on the overlay thread ran its PowerShell handler on the main thread' ($script:cbThread -eq $mainId) "(handler thread $($script:cbThread), main $mainId, raised on overlay thread: $([SoakDrive]::OnOverlayThread))"

# ---------- D: main-thread calls (Show / Hide / Place / Apply) from PowerShell still work and never run PS on the overlay thread ----------
Write-Host 'D. PowerShell-facing API'
$in.Hide(); T 'Hide() from PowerShell' (-not $in.Visible)
$in.Show(); T 'Show() from PowerShell' $in.Visible
$in.Place(); $np.Apply($ns, [NpInfo]::Sample()); $pf.SetFps(144, 90); $dc.Changed(); $se.Place(); $cl.Wake()
T 'overlay API calls returned (no timeout)' ([OverlayThread]::Timeouts -eq 0) "(timeouts $([OverlayThread]::Timeouts), jobs $([OverlayThread]::Jobs), longest job $([int][OverlayThread]::LongestJobMs) ms)"
foreach ($w in $wins.Values) { try { $w.Close() } catch { } }
Pump 200
Write-Host ("log: " + (Join-Path $tmp 'app.log'))
if (Test-Path (Join-Path $tmp 'app.log')) { Get-Content (Join-Path $tmp 'app.log') | Select-Object -Last 8 | ForEach-Object { Write-Host "  $_" } }
Write-Host ("RESULT: {0}" -f $(if ($fails) { "$fails FAILED" } else { 'all passed' }))
Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
exit $fails
