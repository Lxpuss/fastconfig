# Activate / Back to normal by every route, ticks that change nothing, preset changes with the game open, takeovers and
# restarts, on the real main window (off-screen) with a fake display, a fake Fortnite file and a fake game process.
# Nothing touches the real screen, gamma, Fortnite file, Epic launcher, registry or %APPDATA%\TryhardSwitch.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -STA -File tests\ScenarioTests.ps1      (exit code 0 = all passed)
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { Write-Host 'Run with -STA'; exit 2 }

$data = Join-Path ([IO.Path]::GetTempPath()) ('fastconfig-scen-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $data | Out-Null
$env:TRYHARD_DATA = $data
$script:Root = Split-Path $PSScriptRoot -Parent
foreach ($f in 'Paths', 'Logger', 'Profile', 'Overlays', 'Decor', 'NowPlaying', 'Storage', 'NetChoice', 'Games', 'Modules', 'IniFile', 'FortniteRestore', 'ScreenMode', 'TryhardService', 'CrossLib', 'Share', 'CrossExtras', 'Macros', 'Performance', 'Optimize', 'Boost', 'BoostModules', 'SplitModules', 'Session', 'GameProfiles', 'History', 'Recovery', 'PadDrift', 'DriftFix', 'Backup', 'Rainbow') {
    . (Join-Path $script:Root "src\core\$f.ps1")
}
$script:App.IniPath = Join-Path $data 'fake-fortnite\GameUserSettings.ini'
$script:App.FortniteProc = 'fastconfig-fake-process-never-running'
New-Item -ItemType Directory -Force (Split-Path $script:App.IniPath) | Out-Null
$sec = '[/Script/FortniteGame.FortGameUserSettings]'
$script:IniText = (@($sec, 'FullscreenMode=0', 'LastConfirmedFullscreenMode=0', 'PreferredFullscreenMode=0', 'ResolutionSizeX=1920', 'ResolutionSizeY=1080',
        'LastUserConfirmedResolutionSizeX=1920', 'LastUserConfirmedResolutionSizeY=1080', 'FrameRateLimit=0.000000', 'bUseVSync=False',
        '[ScalabilityGroups]', 'sg.ResolutionQuality=100.000000', 'sg.ShadowQuality=3') -join "`r`n") + "`r`n"
function Reset-Ini { [IO.File]::WriteAllText($script:App.IniPath, $script:IniText, (New-Object Text.UTF8Encoding $false)) }
function Get-Ini([string]$Key) { [string](Get-IniAnyValue (Read-IniLines $script:App.IniPath) $Key) }
function Test-IniOriginal { (Get-Ini 'ResolutionSizeX') -eq '1920' -and (Get-Ini 'ResolutionSizeY') -eq '1080' -and (Get-Ini 'FullscreenMode') -eq '0' -and (Get-Ini 'sg.ShadowQuality') -eq '3' }
Reset-Ini
. (Join-Path $script:Root 'src\native\Loader.ps1')
Import-Native
[Th]::LoadFonts((Join-Path $script:Root 'assets\fonts'))
Import-Store
foreach ($f in 'Product', 'NetPage', 'UiKit', 'Actions', 'MainWindow', 'Pages', 'SettingsPage', 'BackupPage', 'PresetEditorPage', 'SensitivityPage', 'CrosshairPage', 'OverlaysPage', 'OverlayEditorPage', 'SharePage', 'CrossExtrasPage', 'DecorPage', 'NowPlayingPage', 'MacrosPage', 'PerfPage', 'OptimizePage', 'BoostPage', 'BoostModulePage', 'SplitModulePage', 'QuickMenu', 'QuickMenuPage', 'Hotkeys', 'SessionPage', 'GamesPage', 'HistoryPage', 'Streamer', 'FirstRun', 'ModulesPage', 'StartupSettings', 'LaunchPage') {
    $p = Join-Path $script:Root "src\app\$f.ps1"; if (Test-Path $p) { . $p }
}
$script:Headless = $true

$script:FD = @{ Cur = @(1920, 1080, 144); Gamma = 0; Refuse = $false; Changes = 0 }
$script:DisplayIO = @{
    Monitors = { @([pscustomobject]@{ Name = '\\.\DISPLAY1'; Primary = $true; Label = 'Fake monitor' }) }
    Modes    = { param($Dev) foreach ($m in @(@(1920, 1080, 144), @(1440, 1080, 144), @(1280, 960, 60))) { [pscustomobject]@{ W = $m[0]; H = $m[1]; Hz = $m[2] } } }
    Current  = { param($Dev) $script:FD.Cur }
    Native   = { param($Dev) @(1920, 1080, 144) }
    Set      = { param($Dev, $W, $H, $Hz, $Fo) if ($script:FD.Refuse) { return -2 }; $script:FD.Changes++; $script:FD.Cur = @($W, $H, 144); 0 }
    Restore  = { param($Dev) $script:FD.Changes++; $script:FD.Cur = @(1920, 1080, 144); 0 }
    Gamma    = { param($Dev, $Bri, $Con, $Gam) $script:FD.Gamma = $(if ($Bri -eq 0 -and $Con -eq 1 -and $Gam -eq 1) { 0 } else { 9000 }); $true }
    GammaDistance = { param($Dev) $script:FD.Gamma }
}
$script:SysIO.Current = { $script:FD.Cur }
$script:SysIO.Native = { @(1920, 1080, 144) }
$script:SysIO.RestoreRes = { [void](& $script:DisplayIO.Restore '') }
$script:FnFake = $false
function Test-FortniteRunning { $script:FnFake }
function Get-RunningProcessNames { if ($script:FnFake) { , [string[]]@($script:App.FortniteProc) } else { , [string[]]@() } }
function Start-FortniteGame { $false }
function Stop-FortniteGame { }
function Start-RestoreWatcher { $true }
function Get-PerfSample { [pscustomobject]@{ Cpu = 10; Gpu = 20; Ram = 30 } }
$script:GameSettleMs = 0; $script:AutoRevertSettleMs = 0

$script:Pass = 0; $script:Fail = 0
function T([string]$Name, $Cond) { if ($Cond) { $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor Green } else { $script:Fail++; Write-Host "  FAIL $Name" -ForegroundColor Red } }
function Test-On { $script:Store.state.active -and $script:FD.Cur[0] -eq 1440 -and (Get-Ini 'ResolutionSizeX') -eq '1440' -and (Get-Ini 'FullscreenMode') -eq '1' }
function Test-Off { -not $script:Store.state.active -and $script:FD.Cur[0] -eq 1920 -and $script:FD.Gamma -eq 0 -and (Test-IniOriginal) -and -not (Get-PendingGfx) }
function Use-Stretch([bool]$Gfx = $true) { $script:Cur = New-Profile -Name 'S' -Res '1440x1080' -MGfx $Gfx -Con 115; $script:Cur.mStretch = $true; $script:Cur.mColors = $true; $script:Cur.mScreen = $true; $script:Cur.gShadow = 0; Save-Preset $script:Cur; $script:Cur = ConvertTo-Profile $script:Cur }

try {
    Initialize-ProductSettings
    Initialize-GameProfiles
    Initialize-ShippedPresets '1440x1080'
    $script:Cur = ConvertTo-Profile (@(Get-Presets)[0])
    Set-AppAccent $script:Store.settings.accent
    Initialize-DeferredSave
    $script:Store.settings.launchAfter = $false
    foreach ($gp0 in @($script:Store.settings.gameProfiles)) { if ($gp0 -and $gp0.PSObject.Properties['launchAfter']) { $gp0.launchAfter = $false } }
    Build-MainWindow
    Refresh-PresetList
    Use-Stretch

    Write-Host 'Every route' -ForegroundColor Cyan
    $routes = [ordered]@{
        'main button' = { Invoke-MainButton }
        'main hotkey' = { Invoke-HotkeyToggle }
        'module hotkey' = { Invoke-ModuleHotkey 'tryhard' }
        'quick menu' = { Invoke-QuickTryhard }
        'tray menu' = { Invoke-TrayMain }
    }
    foreach ($n in $routes.Keys) {
        & $routes[$n]; $on = Test-On
        & $routes[$n]
        T "$n : on, then everything back" ($on -and (Test-Off))
    }
    $script:ToggleDoneAt = [Environment]::TickCount
    Invoke-MainButton; Invoke-HotkeyToggle; Invoke-TrayMain; Invoke-QuickTryhard
    T 'a click queued right after a change is ignored on every route' (Test-Off)
    $script:ToggleDoneAt = $null
    foreach ($i in 1..10) { Invoke-HotkeyToggle }
    T 'ten toggles in a row end where they started' (Test-Off)

    Write-Host 'Ticks change nothing' -ForegroundColor Cyan
    Invoke-MainButton
    $stamp = (Get-Item $script:App.IniPath).LastWriteTimeUtc; $n0 = $script:FD.Changes
    foreach ($fn in $false, $true, $true, $false, $false) { $script:FnFake = $fn; Invoke-Tick; Invoke-Tick }
    T 'while Active: no screen change, no file write, still on' ((Test-On) -and $script:FD.Changes -eq $n0 -and (Get-Item $script:App.IniPath).LastWriteTimeUtc -eq $stamp)
    Invoke-MainButton
    $stamp = (Get-Item $script:App.IniPath).LastWriteTimeUtc; $n0 = $script:FD.Changes
    foreach ($fn in $false, $true, $false) { $script:FnFake = $fn; Invoke-Tick; Invoke-Tick }
    T 'while Normal: nothing is applied by itself' ((Test-Off) -and $script:FD.Changes -eq $n0 -and (Get-Item $script:App.IniPath).LastWriteTimeUtc -eq $stamp)
    $script:FnFake = $false

    Write-Host 'Preset change with the game open' -ForegroundColor Cyan
    Use-Stretch
    $script:FnFake = $true
    Invoke-UiActivate -Quiet
    $plain = New-Profile -Name 'Plain' -Res '' -MGfx $false; $plain.mStretch = $false
    $script:Cur = $plain
    [void](Invoke-UiSwitchPreset -Quiet)
    $script:FnFake = $false; Invoke-Tick
    T 'native preset picked while the game ran: the old stretched settings are not written afterwards' ($script:FD.Cur[0] -eq 1920 -and (Test-IniOriginal))
    Invoke-UiDeactivate -Quiet
    T '... then Back to normal' (Test-Off)

    Use-Stretch $false
    Invoke-UiActivate -Quiet
    $script:FnFake = $true
    $script:Cur = ConvertTo-Profile $plain
    [void](Invoke-UiSwitchPreset -Quiet)
    $script:FnFake = $false; Invoke-Tick
    T 'stretched in the game, native preset picked while it runs: native size written once it closed' ((Get-Ini 'ResolutionSizeX') -eq '1920' -and (Get-Ini 'ResolutionSizeY') -eq '1080')
    Invoke-UiDeactivate -Quiet
    Reset-Ini

    Write-Host 'Windows refuses the size' -ForegroundColor Cyan
    foreach ($gfx in $true, $false) {
        Use-Stretch $gfx; $script:FD.Refuse = $true
        Invoke-UiActivate -Quiet
        T "refused resolution, graphics $gfx : Fortnite is not set to the stretched size" ((Get-Ini 'ResolutionSizeX') -eq '1920' -and (Get-Ini 'FullscreenMode') -eq '0')
        $script:FD.Refuse = $false
        Invoke-UiDeactivate -Quiet
        T "... back to normal, graphics $gfx" (Test-Off)
    }

    Write-Host 'Quick menu session colours and presets' -ForegroundColor Cyan
    Use-Stretch
    $b = New-Profile -Name 'Other colours' -Res '1440x1080' -Con 130; $b.mColors = $true; Save-Preset $b
    Invoke-UiActivate -Quiet
    Set-QuickImage 'con' 150
    Open-Preset 'Other colours' -Quiet
    Flush-StoreSave
    $saved = Get-PresetByName 'Other colours'
    T "a preset picked in the window keeps its own colours (contrast $($saved.con))" ([int]$saved.con -eq 130 -and [int]$script:Cur.con -eq 130)
    Invoke-UiDeactivate -Quiet
    T '... and keeps them after Back to normal' ([int](Get-PresetByName 'Other colours').con -eq 130 -and [int](Get-PresetByName 'S').con -eq 115)
    Reset-Ini

    Write-Host 'The player takes over an automatic activation' -ForegroundColor Cyan
    Use-Stretch
    $script:PreGameProfile = ConvertTo-Profile $plain; $script:AutoActive = $false   # left by an earlier automatic start
    Invoke-UiActivate -Quiet
    Stop-AutoGameActivate $script:App.FortniteProc
    T "game closes after a manual Activate: nothing is reverted, the player's preset stays" ($script:Store.state.active -and $script:Cur.name -eq 'S')
    Invoke-UiDeactivate -Quiet

    Write-Host 'Quit while busy, restart with leftovers' -ForegroundColor Cyan
    $script:Busy = $true; Invoke-UiQuit; $script:Busy = $false
    T 'tray Quit during Activate / Back to normal is ignored' (-not $script:Quitting)
    Use-Stretch
    Invoke-UiActivate -Quiet; Flush-StoreSave
    Import-Store
    T 'quit as it is, started again (screen still stretched): still Active' (-not (Repair-ActiveState $script:Cur) -and (Test-On))
    $script:FD.Cur = @(1920, 1080, 144); $script:FD.Gamma = 0   # a reboot resets the screen
    Import-Store
    [void](Repair-ActiveState $script:Cur); [void](Resolve-LeftoverGfx)
    T 'started again after a reboot: Normal, Fortnite file back' (Test-Off)

    Write-Host 'Fortnite never installed' -ForegroundColor Cyan
    $keep = $script:App.IniPath; $script:App.IniPath = Join-Path $data 'never\GameUserSettings.ini'
    Use-Stretch
    Invoke-UiActivate -Quiet; $on = $script:Store.state.active -and $script:FD.Cur[0] -eq 1440
    Invoke-UiDeactivate -Quiet
    T 'activate and back, no settings file created' ($on -and -not $script:Store.state.active -and $script:FD.Cur[0] -eq 1920 -and -not (Test-Path (Join-Path $data 'never')))
    $script:App.IniPath = $keep

    Write-Host 'Process killed during Activate' -ForegroundColor Cyan
    Reset-Ini
    $kd = Join-Path $data 'kill'; New-Item -ItemType Directory -Force $kd | Out-Null
    $child = Join-Path $data 'kill.ps1'
    @'
param($Root, $Ini)
$ErrorActionPreference = 'Stop'; $script:Root = $Root
foreach ($f in 'Paths', 'Logger', 'Profile', 'Overlays', 'Decor', 'NowPlaying', 'Macros', 'Storage', 'NetChoice', 'IniFile', 'FortniteRestore', 'ScreenMode', 'TryhardService') { . (Join-Path $Root "src\core\$f.ps1") }
$script:App.IniPath = $Ini; $script:App.FortniteProc = 'QaNoSuchFortniteProcess'
$script:DisplayIO = @{ Monitors = { @() }; Modes = { [pscustomobject]@{ W = 1440; H = 1080; Hz = 144 } }; Current = { if ($script:Sw) { @(1440, 1080, 144) } else { @(1920, 1080, 144) } }; Native = { @(1920, 1080, 144) }
    Set = { $script:Sw = $true; 0 }; Restore = { 0 }; Gamma = { $true }; GammaDistance = { 0 } }
Import-Store
$p = New-Profile -Name 'K' -Res '1440x1080' -MGfx $true; $p.gShadow = 0
[void](Invoke-Activate $p $true $false @{ OnStep = { param($i, $s) if ($i -eq 2 -and $s -eq 2) { [Diagnostics.Process]::GetCurrentProcess().Kill() } } })
'@ | Set-Content -LiteralPath $child -Encoding UTF8
    $env:TRYHARD_DATA = $kd
    $pr = Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$child`"", "`"$($script:Root)`"", "`"$($script:App.IniPath)`"" -WindowStyle Hidden -PassThru
    [void]$pr.WaitForExit(60000)
    $env:TRYHARD_DATA = $data
    $changed = (Get-Ini 'ResolutionSizeX') -eq '1440'
    $script:Store = ConvertFrom-StoreText ([IO.File]::ReadAllText((Join-Path $kd 'data.json')))
    [void](Invoke-CrashRestore)
    T 'killed after the settings were written: the recovery puts the file back' ($changed -and -not $script:Store.state.active -and (Test-IniOriginal))

    Write-Host 'Hidden helper' -ForegroundColor Cyan
    $watch = Join-Path $script:Root 'src\app\RestoreWatcher.ps1'
    $script:Store = New-DefaultStore; Reset-Ini
    Add-PendingGfx @(Get-StretchGameChanges '1440x1080' 1) '1440x1080'   # as Activate does, a moment before "active" is saved
    $pr = Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$watch`"", '-DataFile', "`"$($script:App.DataFile)`"", '-IniPath', "`"$($script:App.IniPath)`"", '-ProcName', 'QaNoSuchFortniteProcess', '-AppMutex', "Local\QaNoSuchApp.$PID", '-SettleMs', '50', '-MaxHours', '0.02' -WindowStyle Hidden -PassThru
    Start-Sleep -Seconds 5
    $waited = -not $pr.HasExited
    Set-ActiveState $true
    [void]$pr.WaitForExit(30000)
    T 'helper started before "active" was saved: it waits, then writes' ($waited -and (Get-Ini 'ResolutionSizeX') -eq '1440')
    $script:Store = New-DefaultStore; Reset-Ini
    $script:Store.snapshot = @([pscustomobject]@{ section = '*'; key = 'ResolutionSizeX'; value = '1920' })
    $script:Store.state | Add-Member -NotePropertyName stretchRes -NotePropertyValue '1440x1080' -Force
    $script:Store.state | Add-Member -NotePropertyName stretchNative -NotePropertyValue '1920x1080' -Force
    Set-PendingRestore $true
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File $watch -DataFile $script:App.DataFile -IniPath $script:App.IniPath -ProcName 'QaNoSuchFortniteProcess' -AppMutex "Local\QaNoSuchApp.$PID" -SettleMs 50 -MaxHours 0.02 | Out-Null
    $after = ConvertFrom-StoreText ([IO.File]::ReadAllText($script:App.DataFile))
    T 'after a helper restore nothing of the stretch is remembered' (-not $after.snapshot -and -not $after.state.PSObject.Properties['stretchRes'])
} catch {
    $script:Fail++; Write-Host "  FAIL exception: $($_.Exception.Message) $($_.InvocationInfo.PositionMessage)" -ForegroundColor Red
    Write-Host "  at $($_.ScriptStackTrace)" -ForegroundColor Red
} finally {
    try { Flush-StoreSave } catch { }
    try { [void](Close-AllOverlayWindows) } catch { }
    try { $script:Quitting = $true; if ($script:UI.Tray) { $script:UI.Tray.Visible = $false; $script:UI.Tray.Dispose() }; if (-not $script:Form.IsDisposed) { $script:Form.Close() } } catch { }
    Remove-Item $data -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host "scenario tests: $($script:Pass) passed, $($script:Fail) failed"
exit $(if ($script:Fail) { 1 } else { 0 })
