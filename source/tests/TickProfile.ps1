# Tick profile (off-screen): builds the REAL main window on a temporary data folder with the modules on, runs the real 2 s
# tick (Invoke-Tick) and reports what every sub-step costs on the UI thread (UiWatch.Step, src\ui\UiWatch.cs), then a soak:
# the real timer runs for -Soak seconds while this script pumps messages like Application.Run, counting UI stalls.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -STA -File tests\TickProfile.ps1 [-Ticks 30] [-Soak 60] [-Game] [-Active] [-Modules]
#   -Game     a fake game process (a copy of ping.exe named like the tracked game) runs during the test
#   -Active   Tryhard mode "on" with colours (the gamma ramp is re-applied every tick: stubbed here, counted)
#   -Modules  Stats / Crosshair / On-screen keys master switches on (windows are recorded, never shown)
#   -Functions  wraps every app function with a timer and prints the costliest ones (self / inclusive) for the -Ticks ticks
# Safety (same rules as Click-Harness.ps1): window at -32000, never activated, no tray icon, no global hotkey, overlay windows
# are subclasses that only record Show / Hide, screen / gamma / registry / power / services / process kills are stubbed,
# TRYHARD_DATA = a fresh temp folder (the real %APPDATA% data, tryhard-data.json and the real Fortnite files are never touched).
param([int]$Ticks = 30, [int]$Soak = 0, [switch]$Game, [switch]$Active, [switch]$Modules, [int]$StubGammaMs = 0, [switch]$Functions)
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'   # English UI text in this test process (docs\I18N-PLAN.md)
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { Write-Host 'Run with -STA'; exit 2 }

$data = Join-Path ([IO.Path]::GetTempPath()) ('fastconfig-tick-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$binCache = Join-Path ([IO.Path]::GetTempPath()) 'fastconfig-click-bin'
New-Item -ItemType Directory -Force $data | Out-Null
if (Test-Path $binCache) { Copy-Item $binCache (Join-Path $data 'bin') -Recurse -Force }
$env:TRYHARD_DATA = $data
$script:Root = Split-Path $PSScriptRoot -Parent
foreach ($f in 'Paths', 'Logger', 'Profile', 'Overlays', 'Decor', 'NowPlaying', 'Storage', 'NetChoice', 'Games', 'Modules', 'IniFile', 'FortniteRestore', 'ScreenMode', 'TryhardService', 'CrossLib', 'Share', 'CrossExtras', 'Macros', 'Performance', 'Optimize', 'Boost', 'BoostModules', 'SplitModules', 'Session', 'GameProfiles', 'History', 'Recovery', 'PadDrift', 'DriftFix', 'ExtraTools', 'Backup', 'Rainbow') {
    $p = Join-Path $script:Root "src\core\$f.ps1"; if (-not (Test-Path -LiteralPath $p)) { $p = Join-Path $script:Root "src\v2\core\$f.ps1" }; . $p
}
# fake Fortnite: a settings file in the temp folder and a process name nothing real uses
$fakeIni = Join-Path $data 'fake-fortnite\GameUserSettings.ini'
New-Item -ItemType Directory -Force (Split-Path $fakeIni) | Out-Null
[IO.File]::WriteAllText($fakeIni, "[/Script/FortniteGame.FortGameUserSettings]`r`nResolutionSizeX=1920`r`nResolutionSizeY=1080`r`nFullscreenMode=0`r`nFrameRateLimit=0.000000`r`n[ScalabilityGroups]`r`nsg.ShadowQuality=3`r`n")
$script:App.IniPath = $fakeIni
$script:App.FortniteProc = 'tryhard-fake-game'
. (Join-Path $script:Root 'src\native\Loader.ps1')
Import-Native
[Th]::LoadFonts((Join-Path $script:Root 'assets\fonts'))
Import-Store
foreach ($f in 'Product', 'NetPage', 'UiKit', 'Actions', 'MainWindow', 'Pages', 'SettingsPage', 'BackupPage', 'PresetEditorPage', 'PcCheckPage', 'SensitivityPage', 'CrosshairPage', 'OverlaysPage', 'OverlayEditorPage', 'SharePage', 'CrossExtrasPage', 'DecorPage', 'NowPlayingPage', 'MacrosPage', 'PerfPage', 'StatsPage', 'OptimizePage', 'BoostPage', 'BoostModulePage', 'SplitModulePage', 'ControllerPage', 'SticksPage', 'ExtraToolsPage', 'QuickMenu', 'Hotkeys', 'SessionPage', 'GamesPage', 'HistoryPage', 'Streamer', 'FirstRun', 'ModulesPage') {
    $p = Join-Path $script:Root "src\app\$f.ps1"; if (-not (Test-Path $p)) { $p = Join-Path $script:Root "src\v2\app\$f.ps1" }; if (Test-Path $p) { . $p }
}
$script:Headless = $true
# ---- nothing here may change the real system ----
$script:Calls = New-Object Collections.ArrayList
function Set-ScreenResolution { [void]$script:Calls.Add('res'); [pscustomobject]@{ Ok = $true; Stretched = $true; Message = 'stub' } }
function Reset-Screen { [void]$script:Calls.Add('reset') }
function Restore-ScreenResolution { [void]$script:Calls.Add('restore') }
function Start-RestoreWatcher { $true }
function Set-StartWithWindows { }
function Set-StartupEntry { param([bool]$On) }
$script:GamesIO.Start = { param($Path) [void]$script:Calls.Add("launch $Path") }
$script:GammaCalls = 0
$script:GammaSync = $true   # the real GammaWorker thread would call the real SetDeviceGammaRamp: the harness keeps the PowerShell stub below
$script:DisplayIO.Gamma = { param($Dev, $Bri, $Con, $Gam) $script:GammaCalls++; if ($StubGammaMs -gt 0) { Start-Sleep -Milliseconds $StubGammaMs }; $true }
foreach ($k in 'RegWrite', 'RegDelete', 'PowerSetAc', 'PowerApply', 'SvcStop', 'SvcStart', 'MouseSet', 'OpenStartup') { if ($script:BoostIO.ContainsKey($k)) { $script:BoostIO[$k] = { $true } } }
foreach ($k in 'CloseWindow', 'Kill', 'Start', 'DnsSet', 'DnsReset') { if ($script:OptIO.ContainsKey($k)) { $script:OptIO[$k] = { $false } } }
foreach ($k in 'PowerSet') { if ($script:PerfIO.ContainsKey($k)) { $script:PerfIO[$k] = { $true } } }
$script:FpsIO.Launch = { param($Exe, $ArgLine, $Elevate) }

# overlay windows are recorded, never shown
$refs = @([InputOverlayWindow].Assembly.Location, [PerfOverlay].Assembly.Location, [Windows.Forms.Form].Assembly.Location, [Drawing.Point].Assembly.Location, [ComponentModel.Component].Assembly.Location) | Select-Object -Unique
Add-Type -ReferencedAssemblies $refs -TypeDefinition @'
public class HarnessOverlayWindow : InputOverlayWindow { public bool Wanted; protected override void SetVisibleCore(bool v) { Wanted = v; } public new bool Visible { get { return Wanted; } set { SetVisibleCore(value); } } }
public class HarnessPerfOverlay : PerfOverlay { public bool Wanted; protected override void SetVisibleCore(bool v) { Wanted = v; } public new bool Visible { get { return Wanted; } set { SetVisibleCore(value); } } }
public class HarnessAlertOverlay : AlertOverlay { public bool Wanted; protected override void SetVisibleCore(bool v) { Wanted = v; } public new bool Visible { get { return Wanted; } set { SetVisibleCore(value); } } }
public class HarnessDecorWindow : DecorWindow { public bool Wanted; protected override void SetVisibleCore(bool v) { Wanted = v; } public new void HideAnimated() { Wanted = false; } public new bool Visible { get { return Wanted; } set { SetVisibleCore(value); } } }
'@
function New-Object {
    param([Parameter(Position = 0)][string]$TypeName, [Parameter(Position = 1)][object[]]$ArgumentList, [hashtable]$Property)
    $map = @{ InputOverlayWindow = 'HarnessOverlayWindow'; PerfOverlay = 'HarnessPerfOverlay'; AlertOverlay = 'HarnessAlertOverlay'; DecorWindow = 'HarnessDecorWindow' }
    if ($map.ContainsKey($TypeName)) { $TypeName = $map[$TypeName] }
    $p = @{ TypeName = $TypeName }; if ($ArgumentList) { $p.ArgumentList = $ArgumentList }; if ($Property) { $p.Property = $Property }
    Microsoft.PowerShell.Utility\New-Object @p
}
[ScreenFit]::TestArea = [Drawing.Rectangle]::new(-30000, -30000, 1600, 900)
[CrossOverlay]::TestShift = [Drawing.Point]::new(-30000, -30000)

function Pump([int]$Ms = 0) { [Windows.Forms.Application]::DoEvents(); if ($Ms) { Start-Sleep -Milliseconds $Ms; [Windows.Forms.Application]::DoEvents() } }
$fakeProc = $null
try {
    if ($Game) {
        $exe = Join-Path $data 'tryhard-fake-game.exe'
        Copy-Item (Join-Path $env:SystemRoot 'System32\PING.EXE') $exe
        $fakeProc = Start-Process $exe -ArgumentList '-n 900 127.0.0.1' -WindowStyle Hidden -PassThru
    }
    Initialize-ProductSettings
    Initialize-GameProfiles
    Initialize-ShippedPresets '1440x1080'
    $script:Cur = if ($script:Store.working) { ConvertTo-Profile $script:Store.working } else { ConvertTo-Profile (@(Get-Presets)[0]) }
    $script:StartShot = $null
    Set-AppAccent $script:Store.settings.accent
    Initialize-DeferredSave
    $s = $script:Store.settings; $s.autoDetect = $false; $s.autoRevert = $false   # never act on a real game that runs
    [UiWatch]::Start((Join-Path $data 'app.log'))
    Build-MainWindow
    $u = $script:UI
    Refresh-PresetList
    $script:FnWas = $false
    Sync-UiFromProfile
    $f = $script:Form
    $f.Show(); Pump 200    # HeadlessForm: off-screen, never activated
    $script:Headless = $false   # the tick now runs everything it runs for real (Optimize / Boost / game detect are skipped while headless)
    if ($Active) { $script:Store.state.active = $true; $script:Cur.mColors = $true; $script:Cur.mScreen = $true; $script:Cur.bri = 4; $script:Cur.con = 125; $script:Cur.gam = 128 }
    if ($Modules) {
        foreach ($m in 'stats', 'crosshair', 'overlays') { try { $r = Set-ModuleActive $m $true; Write-Host ("  module {0}: ok={1} active={2} {3}" -f $m, $r.Ok, $r.Active, $r.Message) } catch { Write-Host "  module $m : $($_.Exception.Message)" } }
        Pump 300
    }
    Write-Host ("tick profile: data {0}, game={1} active={2} modules={3}" -f $data, [bool]$Game, [bool]$Active, [bool]$Modules) -ForegroundColor Cyan

    # ---- A. N ticks called directly ----
    Invoke-Tick; Pump 50   # first tick (one-off work: ProcCache first read, first-tick toasts)
    [UiWatch]::ResetStepStats()
    if ($Functions) {   # function-level profile: every app function wrapped (self time = inclusive minus the wrapped functions it calls)
        $script:FnProf = @{}; $script:FnStack = New-Object Collections.Generic.Stack[object]
        foreach ($fi in @(Get-ChildItem function:)) {
            $file = $fi.ScriptBlock.File
            if (-not $file -or -not $file.StartsWith($script:Root, [StringComparison]::OrdinalIgnoreCase) -or $fi.Name -in 'Pump', 'New-Object', 'Step-Tick') { continue }
            $name = $fi.Name; $orig = $fi.ScriptBlock
            $wrap = {
                $fr = [pscustomobject]@{ Sw = [Diagnostics.Stopwatch]::StartNew(); Child = 0.0 }
                $script:FnStack.Push($fr)
                try { & $orig @args } finally {
                    $ms = $fr.Sw.Elapsed.TotalMilliseconds; [void]$script:FnStack.Pop()
                    if ($script:FnStack.Count) { $script:FnStack.Peek().Child += $ms }
                    $r = $script:FnProf[$name]; if (-not $r) { $r = [pscustomobject]@{ N = 0; Incl = 0.0; Self = 0.0; Max = 0.0 }; $script:FnProf[$name] = $r }
                    $r.N++; $r.Incl += $ms; $r.Self += ($ms - $fr.Child); if ($ms -gt $r.Max) { $r.Max = $ms }
                }
            }.GetNewClosure()
            Set-Item -Path "function:script:$name" -Value $wrap
        }
    }
    $times = New-Object Collections.Generic.List[double]
    for ($i = 0; $i -lt $Ticks; $i++) {
        $sw = [Diagnostics.Stopwatch]::StartNew(); Invoke-Tick; $times.Add($sw.Elapsed.TotalMilliseconds); Pump 20
    }
    $sorted = @($times | Sort-Object)
    Write-Host ("A. {0} ticks: mean {1:N1} ms, median {2:N1} ms, p90 {3:N1} ms, max {4:N1} ms, over 50 ms: {5}" -f $Ticks, ($times | Measure-Object -Average).Average, $sorted[[int]($sorted.Count / 2)], $sorted[[int]($sorted.Count * 0.9)], $sorted[-1], @($times | Where-Object { $_ -gt 50 }).Count)
    Write-Host '   per step (UI thread):'
    foreach ($l in ([UiWatch]::StepReport() -split "`r?`n")) { if ($l) { Write-Host "     $l" } }
    if ($Functions -and $script:FnProf) {
        Write-Host '   per function (self ms / inclusive ms per tick, calls per tick):'
        $script:FnProf.GetEnumerator() | Sort-Object { $_.Value.Self } -Descending | Select-Object -First 25 | ForEach-Object { Write-Host ("     {0,-34} self {1,7:N2}  incl {2,7:N2}  calls {3,5:N1}  max {4,7:N2}" -f $_.Key, ($_.Value.Self / $Ticks), ($_.Value.Incl / $Ticks), ($_.Value.N / $Ticks), $_.Value.Max) }
    }
    Write-Host ("   gamma ramps applied: {0}; ProcCache reads {1} (last {2:N1} ms)" -f $script:GammaCalls, [ProcCache]::Reads, [ProcCache]::LastReadMs)

    # ---- B. soak: the real 2 s timer, a message pump like Application.Run, every pump gap counted ----
    if ($Soak -gt 0) {
        [UiWatch]::ResetStepStats(); $st0 = [UiWatch]::Stalls
        $mem0 = [GC]::GetTotalMemory($false) / 1MB; $ws0 = (Get-Process -Id $PID).WorkingSet64 / 1MB
        $g0 = @([GC]::CollectionCount(0), [GC]::CollectionCount(1), [GC]::CollectionCount(2))
        $gaps50 = 0; $gaps250 = 0; $worst = 0.0
        $u.Tick.Start(); $u.Slice.Start()
        $t = [Diagnostics.Stopwatch]::StartNew(); $last = $t.Elapsed.TotalMilliseconds
        while ($t.Elapsed.TotalSeconds -lt $Soak) {
            [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 4
            $now = $t.Elapsed.TotalMilliseconds; $g = $now - $last; $last = $now
            if ($g -gt 50) { $gaps50++ }; if ($g -gt 250) { $gaps250++ }; if ($g -gt $worst) { $worst = $g }
        }
        $u.Tick.Stop(); $u.Slice.Stop()
        Write-Host ("B. soak {0} s (real timer): UI stalls over 250 ms (UiWatch) {1}, pump gaps over 50 ms {2}, over 250 ms {3}, worst gap {4:N0} ms, slow ticks (>{5} ms) {6}" -f $Soak, ([UiWatch]::Stalls - $st0), $gaps50, $gaps250, $worst, [UiWatch]::SlowTickMs, [UiWatch]::SlowTicks)
        Write-Host ("   GC counts during the soak: {0}/{1}/{2}; managed {3:N1} -> {4:N1} MB; working set {5:N0} -> {6:N0} MB" -f ([GC]::CollectionCount(0) - $g0[0]), ([GC]::CollectionCount(1) - $g0[1]), ([GC]::CollectionCount(2) - $g0[2]), $mem0, ([GC]::GetTotalMemory($false) / 1MB), $ws0, ((Get-Process -Id $PID).WorkingSet64 / 1MB))
        foreach ($l in ([UiWatch]::StepReport() -split "`r?`n")) { if ($l) { Write-Host "     $l" } }
    }
    Write-Host ("log: {0}" -f (Join-Path $data 'app.log'))
    $lg = Join-Path $data 'app.log'
    if (Test-Path $lg) { Get-Content $lg | Where-Object { $_ -match 'WARN|ERROR' } | Select-Object -Last 8 | ForEach-Object { Write-Host "   $_" } }
} finally {
    if ($fakeProc -and -not $fakeProc.HasExited) { try { $fakeProc.Kill() } catch { } }
    try { $script:Quitting = $true; if ($script:UI.Tick) { $script:UI.Tick.Stop() }; if ($script:UI.Slice) { $script:UI.Slice.Stop() }; if ($script:Form) { $script:Form.Close() } } catch { }
    [UiWatch]::Stop()
    Start-Sleep -Milliseconds 300
    Remove-Item -Recurse -Force $data -ErrorAction SilentlyContinue
}
exit 0
