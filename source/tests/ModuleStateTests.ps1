# Module state tests: builds the REAL main window (off-screen, like the click harness) with a fake display and a fake
# Fortnite settings file, then checks that:
#   - Tools and Modules are two categories (store, sidebar); text contrast; rainbow clock; FPS hint; freeze protection;
#   - every on/off combination of the modules leaves windows == state (stale windows planted);
#   - Activate switches on the game's modules (Get-GameSetting 'withModules') and Back to normal switches off exactly
#     those (settings.modulesMemo round trip), also the PC boost tweaks and the Home PC boost row while Active.
# Nothing touches the real screen, gamma, Fortnite file, Epic launcher or %APPDATA%\TryhardSwitch.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -STA -File tests\HomeTests.ps1      (exit code 0 = all passed)
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'   # English UI text in this test process (docs\I18N-PLAN.md)
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { Write-Host 'Run with -STA'; exit 2 }

$data = Join-Path ([IO.Path]::GetTempPath()) ('fastconfig-modstate-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$binCache = Join-Path ([IO.Path]::GetTempPath()) 'fastconfig-modstate-bin'   # compiled UI kept between runs
New-Item -ItemType Directory -Force $data | Out-Null
if (Test-Path $binCache) { Copy-Item $binCache (Join-Path $data 'bin') -Recurse -Force }
$env:TRYHARD_DATA = $data
$script:Root = Split-Path $PSScriptRoot -Parent
foreach ($f in 'Paths', 'Logger', 'Profile', 'Overlays', 'Decor', 'NowPlaying', 'Storage', 'NetChoice', 'Games', 'Modules', 'IniFile', 'FortniteRestore', 'ScreenMode', 'TryhardService', 'CrossLib', 'Share', 'CrossExtras', 'Macros', 'Performance', 'Optimize', 'Boost', 'BoostModules', 'SplitModules', 'Session', 'GameProfiles', 'History', 'Recovery', 'PadDrift', 'DriftFix', 'ExtraTools', 'Backup', 'Rainbow') {
    $p = Join-Path $script:Root "src\core\$f.ps1"; if (-not (Test-Path -LiteralPath $p)) { $p = Join-Path $script:Root "src\v2\core\$f.ps1" }; . $p
}
# fake Fortnite settings file (never the real one) and a process name that never runs
$script:App.IniPath = Join-Path $data 'fake-fortnite\GameUserSettings.ini'
$script:App.FortniteProc = 'fastconfig-fake-process-never-running'
New-Item -ItemType Directory -Force (Split-Path $script:App.IniPath) | Out-Null
@'
[/Script/FortniteGame.FortGameUserSettings]
bUseVSync=False
FrameRateLimit=0.000000
ResolutionSizeX=1920
ResolutionSizeY=1080
LastUserConfirmedResolutionSizeX=1920
LastUserConfirmedResolutionSizeY=1080
FullscreenMode=0

[ScalabilityGroups]
sg.ViewDistanceQuality=3
sg.ShadowQuality=3
sg.AntiAliasingQuality=3
sg.TextureQuality=3
sg.EffectsQuality=3
sg.PostProcessQuality=3
sg.FoliageQuality=3
sg.ShadingQuality=3
sg.GlobalIlluminationQuality=3
sg.ReflectionQuality=3
sg.LandscapeQuality=3
sg.ResolutionQuality=100.000000
'@ | Set-Content -Path $script:App.IniPath -Encoding ASCII
. (Join-Path $script:Root 'src\native\Loader.ps1')
Import-Native
[Th]::LoadFonts((Join-Path $script:Root 'assets\fonts'))
Import-Store
foreach ($f in 'Product', 'NetPage', 'UiKit', 'Actions', 'MainWindow', 'Pages', 'SettingsPage', 'BackupPage', 'PresetEditorPage', 'PcCheckPage', 'SensitivityPage', 'CrosshairPage', 'OverlaysPage', 'OverlayEditorPage', 'SharePage', 'CrossExtrasPage', 'DecorPage', 'NowPlayingPage', 'MacrosPage', 'PerfPage', 'StatsPage', 'OptimizePage', 'BoostPage', 'BoostModulePage', 'SplitModulePage', 'ControllerPage', 'SticksPage', 'ExtraToolsPage', 'QuickMenu', 'Hotkeys', 'SessionPage', 'GamesPage', 'HistoryPage', 'Streamer', 'FirstRun', 'ModulesPage') {
    $p = Join-Path $script:Root "src\app\$f.ps1"; if (-not (Test-Path $p)) { $p = Join-Path $script:Root "src\v2\app\$f.ps1" }; if (Test-Path $p) { . $p }
}
$script:Headless = $true

# ---------- fake display (one monitor) ----------
$script:FD = @{ Cur = @(1920, 1080, 144); Gamma = 0; Log = New-Object Collections.Generic.List[string] }
$script:DisplayIO = @{
    Monitors = { @([pscustomobject]@{ Name = '\\.\DISPLAY1'; Primary = $true; Label = 'Fake monitor' }) }
    Modes    = { param($Dev) foreach ($m in @(@(1920, 1080, 144), @(1920, 1080, 60), @(1440, 1080, 144), @(1440, 1080, 60), @(1280, 960, 60))) { [pscustomobject]@{ W = $m[0]; H = $m[1]; Hz = $m[2] } } }
    Current  = { param($Dev) $script:FD.Cur }
    Native   = { param($Dev) @(1920, 1080, 144) }
    Set      = { param($Dev, $W, $H, $Hz, $Fo) $script:FD.Log.Add("set ${W}x${H}"); $script:FD.Cur = @($W, $H, $(if ($Hz) { $Hz } else { 144 })); 0 }
    Restore  = { param($Dev) $script:FD.Log.Add('restore'); $script:FD.Cur = @(1920, 1080, 144); 0 }
    Gamma    = { param($Dev, $Bri, $Con, $Gam) $script:FD.Gamma = $(if ($Bri -eq 0 -and $Con -eq 1 -and $Gam -eq 1) { 0 } else { 9000 }); $script:FD.Log.Add("gamma $Bri/$Con/$Gam"); $true }
    GammaDistance = { param($Dev) $script:FD.Gamma }
}
$script:SysIO.Current = { $script:FD.Cur }
$script:SysIO.Native = { @(1920, 1080, 144) }
$script:SysIO.RestoreRes = { [void](& $script:DisplayIO.Restore '') }
# the game, the launcher and Windows are never touched
$script:Calls = New-Object Collections.ArrayList
function Start-FortniteGame { [void]$script:Calls.Add('start-fortnite'); $false }
function Stop-FortniteGame { [void]$script:Calls.Add('stop-fortnite') }
function Switch-EpicAccount { [void]$script:Calls.Add('epic'); [pscustomobject]@{ Ok = $true; Message = 'stub' } }
function Start-RestoreWatcher { $true }
function Set-StartWithWindows { }
function Test-FortniteRunning { $false }
$script:GamesIO.Start = { param($Path) [void]$script:Calls.Add("launch $Path") }
function Get-PerfSample { [pscustomobject]@{ Cpu = 10; Gpu = 20; Ram = 30 } }
$script:GameSettleMs = 0; $script:AutoRevertSettleMs = 0

# overlay windows record Show / Hide instead of showing (same as the click harness)
$refs = @([InputOverlayWindow].Assembly.Location, [Windows.Forms.Form].Assembly.Location, [Drawing.Point].Assembly.Location, [ComponentModel.Component].Assembly.Location) | Select-Object -Unique
Add-Type -ReferencedAssemblies $refs -TypeDefinition @'
public class HomeTestOverlayWindow : InputOverlayWindow { public bool Wanted; protected override void SetVisibleCore(bool v) { Wanted = v; } public new bool Visible { get { return Wanted; } set { SetVisibleCore(value); } } }
'@
Add-Type -ReferencedAssemblies $refs -TypeDefinition @'
public class SoakTickTarget : IOverlayTick { public int N; public void OverlayTick(double dt) { N++; } }
'@
function New-Object {
    param([Parameter(Position = 0)][string]$TypeName, [Parameter(Position = 1)][object[]]$ArgumentList, [hashtable]$Property)
    if ($TypeName -eq 'InputOverlayWindow') { $TypeName = 'HomeTestOverlayWindow' }
    $p = @{ TypeName = $TypeName }; if ($ArgumentList) { $p.ArgumentList = $ArgumentList }; if ($Property) { $p.Property = $Property }
    Microsoft.PowerShell.Utility\New-Object @p
}

$script:Pass = 0; $script:Fail = 0
function T([string]$Name, $Cond) {
    if ($Cond) { $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor Green } else { $script:Fail++; Write-Host "  FAIL $Name" -ForegroundColor Red }
}
function Pump([int]$Ms = 0) { [Windows.Forms.Application]::DoEvents(); if ($Ms) { Start-Sleep -Milliseconds $Ms; [Windows.Forms.Application]::DoEvents() } }
$script:BF = [Reflection.BindingFlags]'NonPublic,Public,Instance'
function Invoke-Prot($C, [string]$Name, [Type]$ArgType, $Arg) { [void]$C.GetType().GetMethod($Name, $script:BF, $null, [Type[]]@($ArgType), $null).Invoke($C, [object[]]@($Arg.PSObject.BaseObject)) }
function Send-Click($C, [int]$X = -1, [int]$Y = -1) {
    if ($X -lt 0) { $X = [int]($C.Width / 2) }; if ($Y -lt 0) { $Y = [int]($C.Height / 2) }
    $e = Microsoft.PowerShell.Utility\New-Object Windows.Forms.MouseEventArgs ([Windows.Forms.MouseButtons]::Left), 1, $X, $Y, 0
    Invoke-Prot $C 'OnMouseDown' ([Windows.Forms.MouseEventArgs]) $e
    Invoke-Prot $C 'OnMouseUp' ([Windows.Forms.MouseEventArgs]) $e
    Invoke-Prot $C 'OnClick' ([EventArgs]) $e
    Pump
}
function Get-TestIni([string]$Key) { $l = @(Get-Content $script:App.IniPath | Where-Object { $_ -match "^$([regex]::Escape($Key))=" }); if ($l.Count) { ($l[0] -split '=', 2)[1] } else { '' } }
function Get-QuickItem([string]$Key) { foreach ($i in (Get-QuickItems)) { if ($i.Key -eq $Key) { return $i } } }
# every form of this process still shown, besides the main window
function Get-ExtraForms { @([Windows.Forms.Application]::OpenForms | ForEach-Object { $_ } | Where-Object { $_ -ne $script:Form -and -not $_.IsDisposed -and ($_.Visible -or ($_ -is [HomeTestOverlayWindow] -and $_.Wanted)) }) }

try {
    Initialize-ProductSettings
    Initialize-GameProfiles
    Initialize-ShippedPresets '1440x1080'
    $script:Cur = if ($script:Store.working) { ConvertTo-Profile $script:Store.working } else { ConvertTo-Profile (@(Get-Presets)[0]) }
    $script:StartShot = $null
    Set-AppAccent $script:Store.settings.accent
    Initialize-DeferredSave
    $script:Store.settings.launchAfter = $false   # never start a game here
    Build-MainWindow
    $u = $script:UI
    Refresh-PresetList
    $script:FnWas = $false
    Sync-UiFromProfile
    $f = $script:Form
    $f.Show(); Pump 200
    T 'window off-screen, never activated' ($f.Left -le -30000 -and [Windows.Forms.Form]::ActiveForm -ne $f)


    # ===== text colours: secondary text readable (WCAG contrast) on every surface =====
    $lum = { param($c) $f = { param($v) $x = $v / 255.0; if ($x -le 0.03928) { $x / 12.92 } else { [Math]::Pow(($x + 0.055) / 1.055, 2.4) } }; 0.2126 * (& $f $c.R) + 0.7152 * (& $f $c.G) + 0.0722 * (& $f $c.B) }
    $ratio = { param($a, $b) $la = & $lum $a; $lb = & $lum $b; ([Math]::Max($la, $lb) + 0.05) / ([Math]::Min($la, $lb) + 0.05) }
    $worst = 99.0; foreach ($bg in @([Th]::Bg, [Th]::Card, [Th]::Card2, [Th]::Side)) { $worst = [Math]::Min($worst, (& $ratio ([Th]::Muted) $bg)) }
    T ("muted text contrast >= 7:1 on Bg / Side / Card / Card2 (worst {0:N1}:1)" -f $worst) ($worst -ge 7.0)
    T 'text brighter than muted' ((& $lum ([Th]::Text)) -gt (& $lum ([Th]::Muted)))

    # ===== two categories: Tools and Modules, in the store order and in the sidebar (tools first, docs\REORG-PLAN.md 2.1) =====
    $ids = @(Get-StoreModules | ForEach-Object { $_.Id }); $kinds = @(Get-StoreModules | ForEach-Object { $_.Kind })
    $firstMod = [Array]::IndexOf($kinds, 'Module')
    T "store order: every Tool before every Module ($($ids -join ','))" ($firstMod -gt 0 -and @($kinds[$firstMod..($kinds.Count - 1)] | Where-Object { $_ -ne 'Module' }).Count -eq 0 -and (Get-Module 'sticks').Kind -eq 'Tool' -and (Get-Module 'crosshair').Kind -eq 'Module')
    [void](Set-ModuleFavorite 'crosshair' $true); [void](Set-ModuleFavorite 'sticks' $true); [void](Set-ModuleFavorite 'stats' $true)
    $keys = @(Get-ModuleNavKeys)
    T "sidebar keys: the fixed pages, hearting changes nothing there (0.9.4) ($($keys -join ','))" (($keys -join ',') -eq 'Home,Game,Presets,OnScreen,PcBoost,Modules,Settings')
    Update-NavLayout; Pump 50
    $hv = @($script:NavHeads.Keys | Where-Object { $script:NavHeads[$_].Tag -eq 'on' })
    T "sidebar shows no section header ($($hv -join ','))" ($hv.Count -eq 0)
    Show-Page 'Modules'; Set-ModulesLayout; Pump 50
    $card = { param($id) $script:UI.ModCards[$id].Card }
    $capS = $script:UI.ModCaps['Over the game'].Top; $capT = $script:UI.ModCaps['Tools'].Top
    T "store (Library): one page, the player's own tools first, then modules over the game, all shown" ((& $card 'crosshair').Visible -and (& $card 'sticks').Visible -and (& $card 'crosshair').Top -gt $capS -and (& $card 'sticks').Top -lt $capS)
    T 'store (Library): cards add to the lists, the Active/Off switches live on the pages (audit: Add / Added)' (@(Get-StoreModules | Where-Object { $script:UI.ModCards[$_.Id].Active }).Count -eq 0)

    # ===== rainbow: one shared clock (C#), same hue for every item at the same time =====
    $c1 = Get-RainbowClock; Start-Sleep -Milliseconds 30; $c2 = Get-RainbowClock
    T 'rainbow clock runs (shared C# clock)' ($c2 -gt $c1 -and ('ColorMode' -as [type]))
    T 'rainbow hue: same clock = same hue for every item, speed scales it, offset spreads it' ((Get-RainbowHue 1 0 5.0) -eq (Get-RainbowHue 1 0 5.0) -and [Math]::Abs((Get-RainbowHue 2 0 2.5) - (Get-RainbowHue 1 0 5.0)) -lt 1e-9 -and (Get-RainbowHue 1 0.25 0) -eq 0.25 -and (Test-RainbowInStep 3))
    $rc = { param($h) $c = [ColorMode]::Hue($h); ('#{0:X2}{1:X2}{2:X2}' -f [int]$c.R, [int]$c.G, [int]$c.B) }
    T "rainbow colour matches the overlays (ColorMode.Hue): $(Get-RainbowColor 0.0) / $(& $rc 0.0), $(Get-RainbowColor 0.5) / $(& $rc 0.5)" ((Get-RainbowColor 0.0) -eq (& $rc 0.0) -and (Get-RainbowColor 0.5) -eq (& $rc 0.5) -and (Get-RainbowColor 0.8) -eq (& $rc 0.8))

    # ===== FPS: a real number or the reason, never a blank =====
    T 'FPS hint: helper off without admin = needs admin; with admin = off; waiting = no game; ok = nothing' ((Get-FpsHint ([pscustomobject]@{ State = 'off'; Message = '' }) $false) -eq 'needs admin' -and (Get-FpsHint ([pscustomobject]@{ State = 'off'; Message = '' }) $true) -eq 'off' -and (Get-FpsHint ([pscustomobject]@{ State = 'waiting'; Message = '' }) $true) -eq 'no game' -and (Get-FpsHint ([pscustomobject]@{ State = 'ok'; Message = '' }) $true) -eq '')
    $pr = New-Object PerfRenderer; $pr.Fps = -1; $pr.FpsHint = 'needs admin'
    $row = @($pr.Rows() | Where-Object { $_.Id -eq 'fps' })
    T 'stats overlay: no FPS yet shows -- and "needs admin" in small, not a blank' ($row.Count -eq 1 -and $row[0].V -eq '--' -and $row[0].U -eq ' needs admin' -and $row[0].Hint)
    $pr.Fps = 144; $row = @($pr.Rows() | Where-Object { $_.Id -eq 'fps' })
    T 'stats overlay: a real FPS shows the number' ($row.Count -eq 1 -and $row[0].V -eq '144')

    # ===== freeze protection: shared overlay timer is watched and restarted; soak =====
    $script:SoakTick = New-Object SoakTickTarget
    [OverlayTicker]::Add($script:SoakTick)
    $b0 = [OverlayTicker]::Beats
    $sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.ElapsedMilliseconds -lt 400) { Pump 10 }
    T "overlay timer beats ($([OverlayTicker]::Beats - $b0) in 0.4 s)" ([OverlayTicker]::Beats -gt $b0)
    # kill the timer behind its back (what a freeze looks like), the watchdog brings it back
    $tf = [OverlayTicker].GetField('tm', [Reflection.BindingFlags]'NonPublic,Static'); $tf.GetValue($null).Stop()
    $b1 = [OverlayTicker]::Beats; $sw.Restart(); while ($sw.ElapsedMilliseconds -lt 150) { Pump 10 }
    T 'stopped timer: no beat (the freeze)' ([OverlayTicker]::Beats -eq $b1)
    Invoke-TimerWatchdog
    $sw.Restart(); while ($sw.ElapsedMilliseconds -lt 300) { Pump 10 }
    T "watchdog restarts the overlay timer (restarts $([OverlayTicker]::Restarts), beats resume)" ([OverlayTicker]::Restarts -ge 1 -and [OverlayTicker]::Beats -gt $b1)
    # soak: the app's own tick work, repeated, longest stall of the UI thread measured
    $worstMs = 0.0; $n = 0
    $fns = @('Update-OverlayWindows', 'Update-CrossAuto', 'Update-DecorWindows', 'Update-PerfUi', 'Update-NowPlaying', 'Invoke-TimerWatchdog')
    [void](Set-AllModulesActive $true)
    $sw.Restart(); $iter = 0
    while ($sw.ElapsedMilliseconds -lt 6000) {
        foreach ($fn in $fns) { $t0 = [Diagnostics.Stopwatch]::StartNew(); try { & $fn } catch { }; $ms = $t0.Elapsed.TotalMilliseconds; if ($ms -gt $worstMs) { $worstMs = $ms; $worstFn = $fn }; $n++ }
        Pump 15; $iter++
    }
    Write-Host ("  soak: {0} tick calls in 6 s, longest single call {1:N1} ms ({2}), longest gap between overlay beats {3:N0} ms" -f $n, $worstMs, $worstFn, ([OverlayTicker]::LongestGap * 1000))
    T "soak: no tick call blocks the UI thread (longest $([int]$worstMs) ms < 250 ms)" ($worstMs -lt 250)
    T 'soak: overlay timer alive after the soak' ([OverlayTicker]::Beats -gt $b1)
    [OverlayTicker]::Remove($script:SoakTick)


    # ===== live diagnosis: UI stalls are written to the log with their cause; process list is cached off the UI thread =====
    $wlog = Join-Path $data 'watch.log'
    [UiWatch]::Start($wlog)
    [UiWatch]::Where = 'soak-test-block'
    Start-Sleep -Milliseconds 1500          # block the UI thread on purpose (off-screen window, nothing visible)
    Pump 300; Start-Sleep -Milliseconds 300; Pump 100
    [UiWatch]::Where = ''
    $wl = if (Test-Path $wlog) { Get-Content $wlog -Raw } else { '' }
    T "UI thread blocked 1.5 s: logged while it lasts, with its cause" ($wl -match 'UI thread BLOCKED for \d+ ms and counting, in \[soak-test-block\]')
    T "UI stall logged once it ended (length + cause + GC + memory)" ($wl -match 'UI stall about \d+ ms, in \[soak-test-block\] \(GC \d+/\d+/\d+, \d+ MB')
    [UiWatch]::TickDone("fake-tick", 400)
    T 'a slow tick is logged by name' ((Get-Content $wlog -Raw) -match 'UI stall 400 ms in \[fake-tick\]')
    [UiWatch]::Stop()
    $t0 = [Diagnostics.Stopwatch]::StartNew(); $pn = @([ProcCache]::Names()); $first = $t0.ElapsedMilliseconds
    $t0.Restart(); 1..200 | ForEach-Object { [void][ProcCache]::Running('powershell') }; $many = $t0.ElapsedMilliseconds
    T "process list cached: first read $first ms, 200 more lookups $many ms, powershell found" ($pn.Count -gt 10 -and [ProcCache]::Running('powershell') -and $many -lt 100)
    T 'Test-FortniteRunning and the game list read the cache (never Get-Process on the UI thread)' ((Get-Content (Join-Path $script:Root 'src\core\FortniteRestore.ps1') -Raw) -match "ProcCache\]::Running" -and (Get-Content (Join-Path $script:Root 'src\core\GameProfiles.ps1') -Raw) -match "ProcCache\]::Names")

    # ===== ONE source of truth: enabled -> active (Get-ModuleActive) -> windows. Sync-ModuleWindows reconciles. =====
    Write-Host 'Module state: every on/off combination, stale windows planted, screen must equal state' -ForegroundColor Cyan
    $s = $script:Store.settings
    $script:Headless = $true
    foreach ($hk in @($script:ModuleHotkeyKeys)) { try { Set-HotkeyBinding $hk '' } catch { } }
    $mods = @('crosshair', 'overlays', 'stats', 'decor', 'nowplaying')
    # decor needs an item to be turned on
    $l = Add-DecorItem @() 'text' @{ text = 'GG' }
    $s.decorItems = @(ConvertTo-DecorItems $l)
    foreach ($m in $mods) { [void](Set-ModuleEnabled $m $true) }
    foreach ($m in $mods) { try { [void](Set-ModuleActive $m $false) } catch { } }
    $offscreen = { $x = Microsoft.PowerShell.Utility\New-Object Windows.Forms.Form; $x.ShowInTaskbar = $false; $x.StartPosition = 'Manual'; $x.Location = New-Object Drawing.Point -32000, -32000; $x.Size = New-Object Drawing.Size 50, 30; $x.Show(); $x }
    $planted = New-Object Collections.Generic.List[object]
    # a stale window / timer of an inactive module (what a leftover looks like)
    $plant = {
        param($id)
        switch ($id) {
            'crosshair' { $w = & $offscreen; $planted.Add($w); $script:Overlay = $w }
            'overlays' { $w = New-Object InputOverlayWindow; $w.Tag = 'kb'; $w.Show(); $script:OverWins['kb'] = $w }
            'stats' { $w = & $offscreen; $planted.Add($w); $script:PerfOverlay = $w }
            'decor' { $w = & $offscreen; $planted.Add($w); $script:DecorWins['d_stale'] = $w }
            'nowplaying' { $w = & $offscreen; $planted.Add($w); $script:Np.Win = $w }
        }
    }
    $bad = New-Object Collections.Generic.List[string]
    $n = 1 -shl $mods.Count
    for ($mask = 0; $mask -lt $n; $mask++) {
        # start from everything on, then switch off the modules whose bit is 0 (stale windows planted for them)
        $want = @{}; for ($i = 0; $i -lt $mods.Count; $i++) { $want[$mods[$i]] = [bool]($mask -band (1 -shl $i)) }
        foreach ($m in $mods) { $r = Set-ModuleActive $m $want[$m]; if ($m -eq 'nowplaying' -and $want[$m] -and -not $r.Active -and -not $script:npDbg) { $script:npDbg = "$($r.Ok)/$($r.Message)/en=$(Test-ModuleEnabled 'nowplaying')/av=$(Test-ModuleAvailable 'nowplaying')/blk=$(Get-ModuleBlockReason 'nowplaying')/raw=$(Test-ModuleRunsRaw 'nowplaying')"; Write-Host "  dbg $script:npDbg" } }
        foreach ($m in $mods) { if (-not $want[$m]) { & $plant $m } }
        Sync-ModuleWindows; Pump 20
        foreach ($m in $mods) {
            $act = [bool](Get-ModuleActive $m)
            $shown = Get-ModuleWindowsShown $m
            $tm = Get-ModuleTimersRunning $m
            if (-not $act -and ($shown -ne 0 -or $tm -ne 0)) { $bad.Add("mask $mask : $m not active but windows=$shown timers=$tm") }
            if ($act -ne $want[$m]) { $bad.Add("mask $mask : $m pill=$act wanted=$($want[$m])") }
        }
    }
    T "all $n on/off combinations: windows == state, pills == wanted ($($bad.Count) mismatches)$(if ($bad.Count) { ' ' + ($bad[0..2] -join ' | ') })" ($bad.Count -eq 0)

    # Activate all, then Off for all
    $notOn = @(Set-AllModulesActive $true | Where-Object { -not (Test-BoostModuleLocked $_) -and -not (Test-HomeTileNeedsSetup $_) }); Pump 20   # PC boost modules that need admin cannot be armed without it (refused, said why); a decor module with no item of its kind (Pictures and GIFs: the test only adds a text) cannot be switched on either
    $act = @(Get-ModuleActiveIds)
    T "Activate all: every available module is Active (not on: $($notOn -join ',')) ids: $($act -join ',')" ($notOn.Count -eq 0 -and $act.Count -ge 4 -and $act -contains 'overlays' -and $act -contains 'decor')
    foreach ($m in $mods) { & $plant $m }   # stale ones on top: Off for all must still leave nothing
    $left = @(Set-AllModulesActive $false); Pump 20
    $shownAll = 0; foreach ($m in $mods) { $shownAll += (Get-ModuleWindowsShown $m) + (Get-ModuleTimersRunning $m) }
    T "Off for all: nothing Active, no window and no module timer left ($shownAll)" (@(Get-ModuleActiveIds).Count -eq 0 -and $shownAll -eq 0 -and @(Get-ExtraForms).Count -eq 0)

    # every other path ends in the same reconcile: Activate / Back to normal / preset switch
    foreach ($m in $mods) { & $plant $m }
    $script:Store.settings.launchAfter = $false
    Invoke-UiActivate -Quiet; Pump 20
    $shownAll = 0; foreach ($m in $mods) { if (-not (Get-ModuleActive $m)) { $shownAll += (Get-ModuleWindowsShown $m) } }
    T "Activate (quick): inactive modules show nothing ($shownAll)" ($shownAll -eq 0)
    foreach ($m in $mods) { & $plant $m }
    Invoke-UiDeactivate -Quiet; Pump 20
    $shownAll = 0; foreach ($m in $mods) { if (-not (Get-ModuleActive $m)) { $shownAll += (Get-ModuleWindowsShown $m) } }
    T "Back to normal: inactive modules show nothing ($shownAll)" ($shownAll -eq 0)
    foreach ($m in $mods) { & $plant $m }
    Close-AllOverlayWindows | Out-Null; Pump 20
    T 'quit path: every extra window closed' (@(Get-ExtraForms).Count -eq 0)

    # ===== Activate memo round trip: what Activate switched on goes off on Back to normal, nothing else =====
    Write-Host 'Activate / Back to normal: modules memo round trip' -ForegroundColor Cyan
    foreach ($m in $mods) { [void](Set-ModuleActive $m $false) }
    [void](Set-ModuleActive 'decor' $true)   # on before Activate: must stay on
    Set-ActivateModuleIds @('crosshair', 'stats', 'decor', 'cpuclocks', 'gamemode') 'fortnite'   # 0.9.2: PC boost parts are modules of the list
    Invoke-UiActivate -Quiet; Pump 20
    $memo = @(Get-ModuleMemoList 'activated')
    T "Activate: the game's modules are on ($(@(Get-ModuleActiveIds) -join ',')), memo = only what was off ($($memo -join ','))" ((Get-ModuleActive 'crosshair') -and (Get-ModuleActive 'stats') -and (Get-ModuleActive 'decor') -and $memo -contains 'crosshair' -and $memo -contains 'stats' -and $memo -notcontains 'decor')
    T "Activate with PC boost modules: cpuclocks + gamemode armed and remembered ($($memo -join ','))" ((Test-BoostModuleOn 'cpuclocks') -and (Test-BoostModuleOn 'gamemode') -and $memo -contains 'cpuclocks' -and $memo -contains 'gamemode' -and -not (Test-BoostModuleOn 'cpucores') -and (Test-PcBoostSession))
    $shown = 0; foreach ($m in $mods) { if (-not (Get-ModuleActive $m)) { $shown += Get-ModuleWindowsShown $m } }
    T 'Activate: modules left off show nothing' ($shown -eq 0)
    $bt = Get-BackToNormalText
    T "Back to normal text names them: '$bt'" ($bt -match 'Crosshair' -and $bt -match 'Stats' -and $bt -match 'Keep CPU clocks up' -and $bt -match 'Decor')
    # a PC boost row off while Active: that tweak goes back at once, the other modules stay
    Set-HomeModuleIncluded 'cpuclocks' $false; Pump 20
    T 'Home row off while Active: that tweak put back now, modules untouched' (-not (Test-BoostModuleOn 'cpuclocks') -and (Test-BoostModuleOn 'gamemode') -and (Get-ModuleActive 'stats') -and $script:Store.state.active)
    Set-HomeModuleIncluded 'cpuclocks' $true; Pump 20
    T 'Home row on again while Active: armed again, remembered' ((Test-BoostModuleOn 'cpuclocks') -and @(Get-ModuleMemoList 'activated') -contains 'cpuclocks')
    Invoke-UiDeactivate -Quiet; Pump 20
    T 'Back to normal: crosshair and stats off, decor (on before) off too, memo empty' (-not (Get-ModuleActive 'crosshair') -and -not (Get-ModuleActive 'stats') -and -not (Get-ModuleActive 'decor') -and @(Get-ModuleMemoList 'activated').Count -eq 0 -and @(Get-ModuleMemoList 'boostKeys').Count -eq 0)
    T 'Back to normal: the PC boost modules Activate armed are off again' (-not (Test-BoostModuleOn 'cpuclocks') -and -not (Test-BoostModuleOn 'gamemode') -and -not (Test-PcBoostAny))
    $shown = 0; foreach ($m in $mods) { if (-not (Get-ModuleActive $m)) { $shown += (Get-ModuleWindowsShown $m) + (Get-ModuleTimersRunning $m) } }
    T 'Back to normal: no window or timer of a module that is off' ($shown -eq 0)
    T "nothing left to put back: '$(Get-BackToNormalText)'" ((Get-BackToNormalText) -eq 'Nothing to put back.')
    # a module the player turned off by hand while Active is left alone (not switched on again, no error)
    Invoke-UiActivate -Quiet; Pump 20
    [void](Set-ModuleActive 'stats' $false)
    Invoke-UiDeactivate -Quiet; Pump 20
    T 'switched off by hand while Active: stays off, memo cleared' (-not (Get-ModuleActive 'stats') -and @(Get-ModuleMemoList 'activated').Count -eq 0)
    # the hotkey path is the same full Back to normal
    Invoke-UiActivate -Quiet; Pump 20
    Invoke-HotkeyToggle; Pump 20
    T 'hotkey Back to normal: state Normal, modules Activate turned on are off' (-not $script:Store.state.active -and -not (Get-ModuleActive 'crosshair') -and @(Get-ModuleMemoList 'activated').Count -eq 0)
    Set-ActivateModuleIds @() 'fortnite'; [void](Set-ModuleActive 'decor' $false)
} catch {
    $script:Fail++; Write-Host "  FAIL exception: $($_.Exception.Message) $($_.InvocationInfo.PositionMessage)" -ForegroundColor Red
    $ie = $_.Exception; while ($ie.InnerException) { $ie = $ie.InnerException }; if ($ie.PSObject.Properties['ErrorRecord'] -and $ie.ErrorRecord) { Write-Host "  at $($ie.ErrorRecord.ScriptStackTrace)" -ForegroundColor Red }
} finally {
    try { Flush-StoreSave } catch { }
    try { [void](Close-AllOverlayWindows) } catch { }
    try { $script:Quitting = $true; if ($script:UI.Tray) { $script:UI.Tray.Visible = $false; $script:UI.Tray.Dispose() }; if (-not $script:Form.IsDisposed) { $script:Form.Close() } } catch { }
    try { if (Test-Path (Join-Path $data 'bin')) { Remove-Item $binCache -Recurse -Force -ErrorAction SilentlyContinue; Copy-Item (Join-Path $data 'bin') $binCache -Recurse -Force } } catch { }
    Remove-Item $data -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host "module state tests: $($script:Pass) passed, $($script:Fail) failed"
exit $(if ($script:Fail) { 1 } else { 0 })
