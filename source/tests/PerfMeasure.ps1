# Perf measure (off-screen, temp data): builds the REAL main window like TickProfile.ps1 and reports
#   - phases of a start (core / native / store / app scripts / init / window), size of the script text loaded
#   - the build time of every page with all modules (first open / second open), and what each page costs in memory
#   - memory (working set, private bytes, managed heap), handles, GDI / USER objects, threads, runspaces, enabled timers
#   - growth after 30 page switches (with and without a forced GC)
#   - idle CPU % and the tick cost over -Idle seconds with the real message loop (Application.Run) and the real timers
#   - how often Import-Store / Save-Store / ConvertFrom-Json / ConvertTo-Json run
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -STA -File tests\PerfMeasure.ps1 [-Idle 60] [-Switches 30] [-Prebuild]
#   -OnlyPages a,b  measure only these pages (default: every page of the build)
#   -Hidden   idle with the window hidden (the tray state: what runs while you play)
#   -NewModules  switch Clips, Screen recording, Screenshot, App volume, Session recap and In-game stats on before the idle
#   -NoTick   idle without the app tick / slice timers (what the window and its controls cost alone)
#   -Eval 'expr1 ;; expr2'  time each expression (5 runs, ms each) once Home is built, then stop (micro-benchmarks of one function)
#   -WrapOnly a,b   with -Functions: wrap only these functions (inclusive times, far less overhead than wrapping all)
#   -Functions wrap every function of the tree and print the costliest ones of the start (init + window build) and of the first open of every page
#   -Prebuild  also start the idle page pre-build timer (the real app does; it builds 7 pages while the window is idle)
# Safety (same rules as TickProfile.ps1 / Click-Harness.ps1): window at -32000, never activated, no tray icon, no hotkey, overlay
# windows only recorded, screen / gamma / registry / power / services / kills stubbed, TRYHARD_DATA = a fresh temp folder.
param([int]$Idle = 60, [int]$Switches = 30, [switch]$Prebuild, [switch]$Functions, [string[]]$WrapOnly = @(), [string[]]$OnlyPages = @(), [string]$Eval = '', [switch]$NoTick, [switch]$Hidden, [switch]$NewModules)
$ErrorActionPreference = 'Stop'
$WrapOnly = @($WrapOnly | ForEach-Object { $_ -split ',' } | Where-Object { $_ }); $OnlyPages = @($OnlyPages | ForEach-Object { $_ -split ',' } | Where-Object { $_ })   # -File passes 'a,b' as one string
$env:TRYHARD_LANG = 'en'
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { Write-Host 'Run with -STA'; exit 2 }
$data = Join-Path ([IO.Path]::GetTempPath()) ('fastconfig-perf-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $data | Out-Null
$env:TRYHARD_DATA = $data
$script:Root = Split-Path $PSScriptRoot -Parent
$script:PM = [ordered]@{}
$t0 = [Diagnostics.Stopwatch]::StartNew()
function Mark([string]$n) { $script:PM[$n] = [int]$t0.ElapsedMilliseconds }
function Get-ProcStats {
    $p = Get-Process -Id $PID; $p.Refresh()
    if (-not ('PmNative' -as [type])) { Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class PmNative { [DllImport("user32.dll")] public static extern uint GetGuiResources(IntPtr h, uint f); }' }
    [pscustomobject]@{ WsMB = [math]::Round($p.WorkingSet64 / 1MB, 1); PrivMB = [math]::Round($p.PrivateMemorySize64 / 1MB, 1); ManagedMB = [math]::Round([GC]::GetTotalMemory($false) / 1MB, 1); Handles = $p.HandleCount; Threads = $p.Threads.Count; Gdi = [PmNative]::GetGuiResources($p.Handle, 0); User = [PmNative]::GetGuiResources($p.Handle, 1); Cpu = $p.TotalProcessorTime.TotalMilliseconds }
}
function Show-Stats([string]$label, $s) { Write-Host ("  {0,-34} WS {1,6} MB  private {2,6} MB  managed {3,6} MB  handles {4,4}  threads {5,3}  GDI {6,4}  USER {7,3}" -f $label, $s.WsMB, $s.PrivMB, $s.ManagedMB, $s.Handles, $s.Threads, $s.Gdi, $s.User) }

$binCache = Join-Path ([IO.Path]::GetTempPath()) 'fastconfig-click-bin'
if (Test-Path $binCache) { Copy-Item $binCache (Join-Path $data 'bin') -Recurse -Force }
$coreList = 'Paths', 'Logger', 'Profile', 'Overlays', 'Decor', 'NowPlaying', 'Captures', 'Recap', 'AppVolume', 'Startup', 'Storage', 'NetChoice', 'Games', 'Modules', 'IniFile', 'FortniteRestore', 'ScreenMode', 'TryhardService', 'CrossLib', 'Share', 'CrossExtras', 'Macros', 'Performance', 'Optimize', 'Boost', 'BoostModules', 'SplitModules', 'Session', 'GameProfiles', 'History', 'Recovery', 'PadDrift', 'DriftFix', 'Backup', 'Rainbow', 'Sensitivity', 'Support'
$appList = 'Product', 'NetPage', 'UiKit', 'Actions', 'MainWindow', 'Pages', 'SettingsPage', 'BackupPage', 'PresetEditorPage', 'PcCheckPage', 'SensitivityPage', 'CrosshairPage', 'OverlaysPage', 'OverlayEditorPage', 'SharePage', 'CrossExtrasPage', 'DecorPage', 'NowPlayingPage', 'CapturePages', 'AppVolumePage', 'RecapPage', 'RulesWarning', 'MicPage', 'NetDiagPage', 'MacrosPage', 'PerfPage', 'StatsPage', 'OptimizePage', 'BoostPage', 'BoostModulePage', 'SplitModulePage', 'ControllerPage', 'SticksPage', 'ExtraToolsPage', 'QuickMenu', 'QuickMenuPage', 'Hotkeys', 'SessionPage', 'GamesPage', 'HistoryPage', 'Streamer', 'FirstRun', 'ModulesPage', 'StartupSettings', 'LaunchPage', 'Updater', 'Support'
$textChars = 0; $textFiles = 0
foreach ($f in $coreList) {
    $p = Join-Path $script:Root "src\core\$f.ps1"; if (-not (Test-Path -LiteralPath $p)) { continue }   # like TryhardSwitch.ps1: the V2 files load only with TRYHARD_V2=1 (below)
    $textChars += (Get-Item $p).Length; $textFiles++; . $p
}
foreach ($p in @(Get-V2Files 'core')) { . $p }
Mark 'core scripts'
. (Join-Path $script:Root 'src\native\Loader.ps1')
Import-Native
Mark 'native dll'
[Th]::LoadFonts((Join-Path $script:Root 'assets\fonts')); [Th]::LoadBrand((Join-Path $script:Root 'assets\brand'))
# the shipped data: what a user with all 40+ modules, 3 presets and a game profile has (the first start creates the defaults)
Import-Store
$script:I18nInfo = Initialize-I18n
Mark 'store + i18n'
foreach ($f in $appList) {
    $p = Join-Path $script:Root "src\app\$f.ps1"; if (Test-Path $p) { $textChars += (Get-Item $p).Length; $textFiles++; . $p }
}
foreach ($p in @(Get-V2Files 'app')) { . $p }
Mark 'app scripts'
$script:Headless = $true
$script:Calls = New-Object Collections.ArrayList
function Set-ScreenResolution { [void]$script:Calls.Add('res'); [pscustomobject]@{ Ok = $true; Stretched = $true; Message = 'stub' } }
function Reset-Screen { [void]$script:Calls.Add('reset') }
function Restore-ScreenResolution { [void]$script:Calls.Add('restore') }
function Start-RestoreWatcher { $true }
function Set-StartWithWindows { }
function Set-StartupEntry { param([bool]$On) }
$script:GamesIO.Start = { param($Path) [void]$script:Calls.Add("launch $Path") }
$script:GammaSync = $true
$script:DisplayIO.Gamma = { param($Dev, $Bri, $Con, $Gam) $true }
foreach ($k in 'RegWrite', 'RegDelete', 'PowerSetAc', 'PowerApply', 'SvcStop', 'SvcStart', 'MouseSet', 'OpenStartup') { if ($script:BoostIO.ContainsKey($k)) { $script:BoostIO[$k] = { $true } } }
foreach ($k in 'CloseWindow', 'Kill', 'Start', 'DnsSet', 'DnsReset') { if ($script:OptIO.ContainsKey($k)) { $script:OptIO[$k] = { $false } } }
foreach ($k in 'PowerSet') { if ($script:PerfIO.ContainsKey($k)) { $script:PerfIO[$k] = { $true } } }
$script:FpsIO.Launch = { param($Exe, $ArgLine, $Elevate) }
$fakeIni = Join-Path $data 'fake-fortnite\GameUserSettings.ini'
New-Item -ItemType Directory -Force (Split-Path $fakeIni) | Out-Null
[IO.File]::WriteAllText($fakeIni, "[/Script/FortniteGame.FortGameUserSettings]`r`nResolutionSizeX=1920`r`nResolutionSizeY=1080`r`nFullscreenMode=0`r`nFrameRateLimit=0.000000`r`n[ScalabilityGroups]`r`nsg.ShadowQuality=3`r`n")
$script:App.IniPath = $fakeIni
$script:App.FortniteProc = 'tryhard-fake-game'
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
# counters: how often the store is read / written and JSON is parsed / produced
$script:GcMiss = New-Object Collections.ArrayList
function Get-Command { [CmdletBinding()] param([Parameter(Position = 0)]$Name, $CommandType, [switch]$All, $Module, [switch]$ListImported, $ArgumentList) $sw = [Diagnostics.Stopwatch]::StartNew(); $r = Microsoft.PowerShell.Core\Get-Command @PSBoundParameters; if ($sw.ElapsedMilliseconds -ge 3) { [void]$script:GcMiss.Add(('{0} {1} ms' -f $Name, $sw.ElapsedMilliseconds)) }; $r }
$script:Cnt = @{ Import = 0; Save = 0; From = 0; To = 0; FromMs = 0.0; ToMs = 0.0 }
$origImport = ${function:Import-Store}; $origSave = ${function:Save-Store}
function Import-Store { $script:Cnt.Import++; & $origImport @args }
function Save-Store { $script:Cnt.Save++; & $origSave @args }
function ConvertFrom-Json { [CmdletBinding()] param([Parameter(ValueFromPipeline = $true)]$InputObject, [switch]$AsHashtable, $Depth) process { $sw = [Diagnostics.Stopwatch]::StartNew(); $r = Microsoft.PowerShell.Utility\ConvertFrom-Json -InputObject $InputObject; $script:Cnt.From++; $script:Cnt.FromMs += $sw.Elapsed.TotalMilliseconds; $r } }


function Enable-FnProfile {
    $global:FnProf = @{}; $global:FnStack = New-Object Collections.Generic.Stack[object]
    foreach ($fi in @(Get-ChildItem function:)) {
        $file = $fi.ScriptBlock.File
        if (-not $file -or -not $file.StartsWith($script:Root, [StringComparison]::OrdinalIgnoreCase) -or $fi.Name -in 'Pump', 'New-Object', 'Mark', 'Enable-FnProfile', 'Show-FnProfile', 'Import-Store', 'Save-Store', 'ConvertFrom-Json') { continue }
        if ($WrapOnly.Count -and $WrapOnly -notcontains $fi.Name) { continue }
        $name = $fi.Name; $orig = $fi.ScriptBlock
        $wrap = {
            $fr = [pscustomobject]@{ Sw = [Diagnostics.Stopwatch]::StartNew(); Child = 0.0 }
            $global:FnStack.Push($fr)
            try { & $orig @args } finally {
                $ms = $fr.Sw.Elapsed.TotalMilliseconds; [void]$global:FnStack.Pop()
                if ($global:FnStack.Count) { $global:FnStack.Peek().Child += $ms }
                $r = $global:FnProf[$name]; if (-not $r) { $r = [pscustomobject]@{ N = 0; Incl = 0.0; Self = 0.0 }; $global:FnProf[$name] = $r }
                $r.N++; $r.Incl += $ms; $r.Self += ($ms - $fr.Child)
            }
        }.GetNewClosure()
        Set-Item -Path "function:script:$name" -Value $wrap
    }
}
function Show-FnProfile([string]$Title, [int]$Top = 25) {
    Write-Host "function profile: $Title (self ms / inclusive ms, calls)"
    $global:FnProf.GetEnumerator() | Sort-Object { $_.Value.Self } -Descending | Select-Object -First $Top | ForEach-Object { Write-Host ("     {0,-36} self {1,8:N1}  incl {2,8:N1}  calls {3,5}" -f $_.Key, $_.Value.Self, $_.Value.Incl, $_.Value.N) }
    $global:FnProf.Clear()
}

function Pump([int]$Ms = 0) { [Windows.Forms.Application]::DoEvents(); if ($Ms) { Start-Sleep -Milliseconds $Ms; [Windows.Forms.Application]::DoEvents() } }
try {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    if ($Functions) { Enable-FnProfile }
    Initialize-ProductSettings; Initialize-GameProfiles; Initialize-ShippedPresets '1440x1080'
    $script:Cur = if ($script:Store.working) { ConvertTo-Profile $script:Store.working } else { ConvertTo-Profile (@(Get-Presets)[0]) }
    Set-AppColours; Set-AppAccent $script:Store.settings.accent
    Initialize-DeferredSave
    $s = $script:Store.settings; $s.autoDetect = $false; $s.autoRevert = $false
    [UiWatch]::Start((Join-Path $data 'app.log'))
    Mark 'init'
    $sw.Restart(); Build-MainWindow; $buildMs = $sw.ElapsedMilliseconds
    Mark 'window built (Home)'
    $u = $script:UI
    Refresh-PresetList; $script:FnWas = $false; Sync-UiFromProfile
    Mark 'synced'
    if ($Functions) { Show-FnProfile 'init + window build + sync' 30 }
    $f = $script:Form; $f.Show(); Pump 300
    if ($Eval) {
        if (Test-Path -LiteralPath $Eval) { $Eval = [IO.File]::ReadAllText($Eval) }   # a file of expressions separated by ;;
        if ($Functions) { $global:FnProf.Clear() }
        foreach ($e in ($Eval -split ';;')) { $sb = [scriptblock]::Create($e.Trim()); $ts = @(); for ($i = 0; $i -lt 5; $i++) { $w = [Diagnostics.Stopwatch]::StartNew(); & $sb | Out-Null; $ts += $w.Elapsed.TotalMilliseconds }; Write-Host ('{0,-70} {1}' -f $e.Trim(), (($ts | ForEach-Object { '{0:N1}' -f $_ }) -join ' ')) }
        if ($Functions) { Show-FnProfile 'the -Eval expressions (5 runs each)' 30 }
        return
    }
    Write-Host ("`nPERF MEASURE  data {0}" -f $data) -ForegroundColor Cyan
    Write-Host ("script text loaded: {0} files, {1:N0} KB of .ps1" -f $textFiles, ($textChars / 1KB))
    $csKB = [int]((Get-ChildItem (Join-Path $script:Root 'src') -Recurse -Filter *.cs | Measure-Object Length -Sum).Sum / 1KB)
    Write-Host ("C# sources compiled into the native DLL: {0} KB (one DLL, loaded in one call)" -f $csKB)
    Write-Host 'phases (ms since the harness start; native DLL from a bin cache):'
    $prev = 0; foreach ($k in $script:PM.Keys) { Write-Host ("  {0,-24} {1,6}  (+{2})" -f $k, $script:PM[$k], ($script:PM[$k] - $prev)); $prev = $script:PM[$k] }
    if ($script:GcMiss.Count) { Write-Host ('slow Get-Command calls (3 ms or more): ' + ($script:GcMiss -join '; ')) }
    $modules = @(Get-ModuleCatalog); Write-Host ("modules in the catalog: {0}" -f $modules.Count)
    $st0 = Get-ProcStats; Show-Stats 'after Home built' $st0
    Write-Host ("runspaces: {0}; enabled Windows.Forms timers (ours): {1}" -f @(Get-Runspace).Count, (@($u.Keys | Where-Object { $u[$_] -is [Windows.Forms.Timer] -and $u[$_].Enabled }) -join ', '))
    Write-Host ("store: Import-Store {0}x, Save-Store {1}x, ConvertFrom-Json {2}x ({3:N0} ms)" -f $script:Cnt.Import, $script:Cnt.Save, $script:Cnt.From, $script:Cnt.FromMs)

    # ---- pages ----
    $script:Headless = $false
    Write-Host 'page build (ms) first open / second open, and memory growth of the build:'
    $names = @($script:AllPages.Keys | Where-Object { (Test-PageAllowed $_) -and (Test-Path ('Function:\' + [string]$script:AllPages[$_])) })
    if ($OnlyPages.Count) { $names = @($names | Where-Object { $OnlyPages -contains $_ }) }
    $pageRows = @()
    foreach ($n in $names) {
        $m0 = (Get-Process -Id $PID).PrivateMemorySize64
        $sw.Restart(); Show-Page $n; Pump; $first = $sw.ElapsedMilliseconds
        $m1 = (Get-Process -Id $PID).PrivateMemorySize64
        Show-Page 'Home'; Pump; $sw.Restart(); Show-Page $n; Pump; $again = $sw.ElapsedMilliseconds
        if ($Functions -and $first -gt 400) { Show-FnProfile "page $n first open ($first ms)" 10 } elseif ($Functions) { $global:FnProf.Clear() }
        $pageRows += [pscustomobject]@{ Page = $n; FirstMs = $first; AgainMs = $again; PrivDeltaMB = [math]::Round(($m1 - $m0) / 1MB, 1) }
    }
    $pageRows | Format-Table -AutoSize | Out-String -Width 120 | Write-Host
    Write-Host ("  Home with {0} modules: first {1} ms (built at start: {2} ms for the whole window)" -f $modules.Count, 0, $buildMs)
    $st1 = Get-ProcStats; Show-Stats 'all pages built' $st1

    # ---- 30 page switches ----
    $cycle = @($names | Where-Object { $_ -notin 'Macros' })
    [GC]::Collect(); [GC]::WaitForPendingFinalizers(); [GC]::Collect()
    $a = Get-ProcStats; Show-Stats 'before switches (after GC)' $a
    $sw.Restart()
    for ($i = 0; $i -lt $Switches; $i++) { Show-Page $cycle[$i % $cycle.Count]; Pump 30 }
    $swMs = $sw.ElapsedMilliseconds
    $b = Get-ProcStats; Show-Stats ("after {0} switches, no GC" -f $Switches) $b
    [GC]::Collect(); [GC]::WaitForPendingFinalizers(); [GC]::Collect()
    $c = Get-ProcStats; Show-Stats ("after {0} switches, GC" -f $Switches) $c
    Write-Host ("  switches took {0} ms ({1:N0} ms each, incl. 30 ms pump); GDI {2} -> {3}; USER {4} -> {5}" -f $swMs, ($swMs / [Math]::Max(1, $Switches)), $a.Gdi, $c.Gdi, $a.User, $c.User)
    Show-Page 'Home'; Pump 100

    # ---- idle: real timers + a real message loop ----
    if ($Idle -gt 0) {
        if ($Prebuild) { $u.Prebuild.Start() }
        if ($Hidden) { $script:Form.Hide(); Pump 200 }
        [UiWatch]::ResetStepStats(); $stall0 = [UiWatch]::Stalls
        $g0 = @([GC]::CollectionCount(0), [GC]::CollectionCount(1), [GC]::CollectionCount(2))
        $imp0 = $script:Cnt.Import; $sav0 = $script:Cnt.Save; $from0 = $script:Cnt.From
        $cpu0 = (Get-Process -Id $PID).TotalProcessorTime.TotalMilliseconds; $wall = [Diagnostics.Stopwatch]::StartNew()
        if (-not $NoTick) { $u.Tick.Start(); $u.Slice.Start() }
        $script:WsSamples = New-Object Collections.ArrayList
        $smp = Microsoft.PowerShell.Utility\New-Object Windows.Forms.Timer; $smp.Interval = 5000; $smp.Add_Tick({ $q = Get-Process -Id $PID; [void]$script:WsSamples.Add(('{0:N0}' -f ($q.WorkingSet64 / 1MB))) }); $smp.Start()
        $stop = Microsoft.PowerShell.Utility\New-Object Windows.Forms.Timer; $stop.Interval = $Idle * 1000; $stop.Add_Tick({ $this.Stop(); [Windows.Forms.Application]::ExitThread() }); $stop.Start()
        [Windows.Forms.Application]::Run()
        $cpu1 = (Get-Process -Id $PID).TotalProcessorTime.TotalMilliseconds
        $smp.Stop(); $u.Tick.Stop(); $u.Slice.Stop(); if ($Prebuild) { $u.Prebuild.Stop() }
        Write-Host ('  working set MB every 5 s during the idle: ' + ($script:WsSamples -join ' '))
        Write-Host ("idle {0} s (window {8}, real timers{1}): CPU {2:N2} % of one core ({3:N0} ms), UI stalls {4}, GC {5}/{6}/{7}" -f $Idle, $(if ($Prebuild) { ', pre-build on' } else { '' }), (($cpu1 - $cpu0) / ($wall.Elapsed.TotalMilliseconds) * 100), ($cpu1 - $cpu0), ([UiWatch]::Stalls - $stall0), ([GC]::CollectionCount(0) - $g0[0]), ([GC]::CollectionCount(1) - $g0[1]), ([GC]::CollectionCount(2) - $g0[2]), $(if ($Hidden) { 'hidden' } else { 'open on Home' }))
        foreach ($l in ([UiWatch]::StepReport() -split "`r?`n")) { if ($l) { Write-Host "     $l" } }
        Write-Host ("  during the idle: Import-Store {0}x, Save-Store {1}x, ConvertFrom-Json {2}x" -f ($script:Cnt.Import - $imp0), ($script:Cnt.Save - $sav0), ($script:Cnt.From - $from0))
        $d = Get-ProcStats; Show-Stats 'after idle' $d
        if ('MemTrim' -as [type]) { Write-Host ('  memory give-back ran {0}x: working set {1} -> {2} MB, last run {3:N0} ms' -f [MemTrim]::Count, [MemTrim]::WsBeforeMB, [MemTrim]::WsAfterMB, [MemTrim]::LastMs) }
        Write-Host ("runspaces now: {0}" -f @(Get-Runspace).Count)
    }
} finally {
    try { $script:Quitting = $true; if ($script:UI.Tick) { $script:UI.Tick.Stop() }; if ($script:UI.Slice) { $script:UI.Slice.Stop() }; if ($script:UI.Prebuild) { $script:UI.Prebuild.Stop() }; if ($script:Form) { $script:Form.Close() } } catch { }
    [UiWatch]::Stop()
    Start-Sleep -Milliseconds 300
    Remove-Item -Recurse -Force $data -ErrorAction SilentlyContinue
}
exit 0
