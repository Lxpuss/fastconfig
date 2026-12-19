# V1 product as it ships (docs\V1-PLAN.md): builds the REAL main window off-screen with the V2 features switched off
# (TRYHARD_V2 not '1', like the public build) and checks that:
#   - Microphone, Extra tools, Controller test / Stick calibration, PC check and Network check are hidden everywhere
#     (Library, sidebar, Home list, + Add a module, features), and saved settings cannot turn them back on;
#   - the Library shows everything else on one page (Activate, On screen, Tools), no tabs;
#   - the UI is English only: no language picker (settings, first run), a saved French choice is ignored;
#   - the public build leaves src\v2 out (tools\Build-Exe.ps1) and the app code loads none of it.
# Nothing touches the real screen, gamma, Fortnite file or %APPDATA%\TryhardSwitch.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -STA -File tests\V1Tests.ps1      (exit code 0 = all passed)
$ErrorActionPreference = 'Stop'
$env:TRYHARD_V2 = '0'                  # the shipped product
Remove-Item Env:TRYHARD_LANG -ErrorAction SilentlyContinue   # the language as the app picks it
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { Write-Host 'Run with -STA'; exit 2 }

$data = Join-Path ([IO.Path]::GetTempPath()) ('fastconfig-v1-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$binCache = Join-Path ([IO.Path]::GetTempPath()) 'fastconfig-home-bin'   # compiled UI shared with HomeTests
New-Item -ItemType Directory -Force $data | Out-Null
if (Test-Path $binCache) { Copy-Item $binCache (Join-Path $data 'bin') -Recurse -Force }
$env:TRYHARD_DATA = $data
$script:Root = Split-Path $PSScriptRoot -Parent
foreach ($f in 'Paths', 'Logger', 'I18n', 'Profile', 'Overlays', 'Decor', 'NowPlaying', 'AppVolume', 'Storage', 'NetChoice', 'Games', 'Modules', 'IniFile', 'FortniteRestore', 'ScreenMode', 'TryhardService', 'CrossLib', 'Share', 'CrossExtras', 'Macros', 'Performance', 'Optimize', 'Boost', 'BoostModules', 'SplitModules', 'Session', 'GameProfiles', 'History', 'Recovery', 'PadDrift', 'DriftFix', 'Backup', 'Rainbow') {
    $p = Join-Path $script:Root "src\core\$f.ps1"; if (Test-Path -LiteralPath $p) { . $p }   # src\v2 never loaded here
}
foreach ($p in @(Get-V2Files 'core')) { . $p }
$script:App.IniPath = Join-Path $data 'fake-fortnite\GameUserSettings.ini'
$script:App.FortniteProc = 'fastconfig-fake-process-never-running'
. (Join-Path $script:Root 'src\native\Loader.ps1')
Import-Native
[Th]::LoadFonts((Join-Path $script:Root 'assets\fonts'))
Import-Store
foreach ($f in 'Product', 'NetPage', 'UiKit', 'Actions', 'MainWindow', 'Pages', 'SettingsPage', 'BackupPage', 'PresetEditorPage', 'SensitivityPage', 'CrosshairPage', 'OverlaysPage', 'OverlayEditorPage', 'SharePage', 'CrossExtrasPage', 'DecorPage', 'NowPlayingPage', 'AppVolumePage', 'MacrosPage', 'PerfPage', 'StatsPage', 'OptimizePage', 'BoostPage', 'BoostModulePage', 'SplitModulePage', 'QuickMenu', 'Hotkeys', 'SessionPage', 'GamesPage', 'HistoryPage', 'Streamer', 'FirstRun', 'ModulesPage', 'LaunchPage', 'KeyPresetsPage') {
    $p = Join-Path $script:Root "src\app\$f.ps1"; if (Test-Path $p) { . $p }
}
foreach ($p in @(Get-V2Files 'app')) { . $p }
$script:Headless = $true
$script:DisplayIO = @{
    Monitors = { @([pscustomobject]@{ Name = '\\.\DISPLAY1'; Primary = $true; Label = 'Fake monitor' }) }
    Modes    = { param($Dev) foreach ($m in @(@(1920, 1080, 144), @(1440, 1080, 144), @(1280, 960, 60))) { [pscustomobject]@{ W = $m[0]; H = $m[1]; Hz = $m[2] } } }
    Current  = { param($Dev) @(1920, 1080, 144) }
    Native   = { param($Dev) @(1920, 1080, 144) }
    Set      = { param($Dev, $W, $H, $Hz, $Fo) throw 'the display must not change in this test' }
    Restore  = { param($Dev) 0 }
    Gamma    = { param($Dev, $Bri, $Con, $Gam) throw 'the gamma must not change in this test' }
    GammaDistance = { param($Dev) 0 }
}
function Start-FortniteGame { $false }
function Start-RestoreWatcher { $true }
function Set-StartWithWindows { }
function Test-FortniteRunning { $false }

$script:Pass = 0; $script:Fail = 0
function T([string]$Name, $Cond) {
    if ($Cond) { $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor Green } else { $script:Fail++; Write-Host "  FAIL $Name" -ForegroundColor Red }
}
function Pump([int]$Ms = 0) { [Windows.Forms.Application]::DoEvents(); if ($Ms) { Start-Sleep -Milliseconds $Ms; [Windows.Forms.Application]::DoEvents() } }
$hidden = @('mic', 'extratools', 'controller', 'sticks', 'pccheck', 'netdiag')

try {
    Write-Host 'V2 features: one switch list, off in the shipped product' -ForegroundColor Cyan
    T "V2 off without TRYHARD_V2=1 (`$script:V2On = $script:V2On)" (-not $script:V2On -and @(Get-V2Files 'app').Count -eq 0 -and @(Get-V2Files 'core').Count -eq 0)
    T "the switch list names every hidden feature ($($script:V2Features -join ', '))" (@($hidden | Where-Object { -not (Test-V2Hidden $_) }).Count -eq 0 -and -not (Test-V2Hidden 'crosshair') -and -not (Test-V2Hidden 'overlays'))
    T 'V2 pages are not loaded (no Mic / PC check / Network / Controller page code)' (-not (Get-Command Build-MicPage -ErrorAction SilentlyContinue) -and -not (Get-Command Build-PcCheckPage -ErrorAction SilentlyContinue) -and -not (Get-Command Build-NetDiagPage -ErrorAction SilentlyContinue) -and -not (Get-Command Build-ControllerPage -ErrorAction SilentlyContinue))

    # saved settings of a hidden feature (an older version, a backup) must not bring it back
    $s = $script:Store.settings
    $s.modulesOn = @('mic', 'pccheck', 'controller'); $s.modulesFav = @('mic', 'netdiag', 'crosshair'); $s.activateModules = @('mic', 'overlays'); $s.homeModules = @('mic', 'decor')
    Save-Store; Import-Store; $s = $script:Store.settings
    Initialize-ProductSettings
    Initialize-GameProfiles
    Initialize-ShippedPresets '1440x1080'
    $script:Cur = if ($script:Store.working) { ConvertTo-Profile $script:Store.working } else { ConvertTo-Profile (@(Get-Presets)[0]) }
    $on = @($hidden | Where-Object { (Test-ModuleEnabled $_) -or (Test-ModuleAvailable $_) -or (Test-Feature $_) })
    T "saved settings do not turn hidden features on ($($on -join ','))" ($on.Count -eq 0)
    T "hidden modules refuse to be switched on (Set-ModuleEnabled mic)" (-not (Set-ModuleEnabled 'mic' $true) -and -not (Test-ModuleEnabled 'mic'))
    T 'In-game stats is part of the product (0.9.3), off until switched on, no FPS helper by itself' (-not (Test-V2Hidden 'stats') -and (Get-Module 'stats').Title -eq 'In-game stats' -and (Get-Command Build-StatsPage -ErrorAction SilentlyContinue) -and -not (Get-ModuleActive 'stats') -and -not (Get-PerfOptions).Monitor -and -not (Test-FpsHelperOn))
    T "hidden modules are not in the menu ($((Get-ModuleFavorites) -join ','))" (@(Get-ModuleFavorites | Where-Object { $hidden -contains $_ }).Count -eq 0)
    T "Library list without them ($(@(Get-StoreModules | ForEach-Object { $_.Id }) -join ','))" (@(Get-StoreModules | Where-Object { $hidden -contains $_.Id }).Count -eq 0)

    Set-AppAccent $script:Store.settings.accent
    Initialize-DeferredSave
    $script:Store.settings.launchAfter = $false
    Build-MainWindow
    $u = $script:UI
    Refresh-PresetList; Sync-UiFromProfile
    $f = $script:Form; $f.Show(); Pump 200
    T "sidebar without hidden pages ($((Get-NavPages) -join ','))" (@(Get-NavPages | Where-Object { @('Mic', 'Stats', 'ExtraTools', 'Controller', 'Sticks', 'PcCheck', 'NetDiag') -contains $_ }).Count -eq 0)

    Write-Host 'Home: the V1 list' -ForegroundColor Cyan
    $ch = @(Get-HomeModuleChoices)
    T "+ Add a module offers only V1 modules ($($ch -join ','))" (@($ch | Where-Object { $hidden -contains $_ }).Count -eq 0 -and $ch -contains 'decor' -and $ch -contains 'nowplaying')   # 0.9.2.1: Decor is one module again
    $rows = @($u.HomeExtra | Where-Object { $_.Visible } | ForEach-Object { $_.AccessibleName })
    T "saved Home modules: hidden ones dropped, Decor kept, Fortnite performance inside the graphics row ($($rows -join ','))" (($rows -join ',') -eq 'decor')
    T "Activate does not count hidden modules ($($u.StateSub.Text))" ((Get-HomeStateLine $false) -match '^\d+ things? ready|^Nothing' -and @(Get-ActivateModuleIds 'fortnite' | Where-Object { (Test-ModuleAvailable $_) -and $hidden -contains $_ }).Count -eq 0)

    Write-Host 'Library: everything on one page' -ForegroundColor Cyan
    Show-Page 'Modules'; Pump 50
    T 'no Modules / Tools tabs' (-not $u.ModTabs)
    $caps = @($u.ModCaps.Keys | Where-Object { $u.ModCaps[$_].Visible })
    T "library groups shown: $($caps -join ', ')" (($caps -join ',') -match '^(Your tools,)?Screen and image,Over the game,PC and sound,Tools$')
    $vis = @($u.ModCards.Keys | Where-Object { $u.ModCards[$_].Card.Visible })
    $want = @(Get-StoreModules | Where-Object { $_.Id -ne 'launch' -and -not (Test-ModuleUnreleased $_.Id) } | ForEach-Object { $_.Id })
    T "every V1 module and tool has a visible card ($($vis -join ','))" ((@($want | Where-Object { $vis -notcontains $_ }).Count -eq 0) -and @($vis | Where-Object { $hidden -contains $_ }).Count -eq 0 -and $vis -contains 'sensitivity' -and $vis -contains 'decor')
    T "no on / off switch in the Library: Added or + Add, and Open" (@($vis | Where-Object { $u.ModCards[$_].Active }).Count -eq 0)

    Write-Host 'English only' -ForegroundColor Cyan
    $script:Store.settings.language = 'fr'
    $lang = Resolve-UiLanguage
    T "a saved French choice is ignored: $($lang.Lang) ($($lang.Source))" ($lang.Lang -eq 'en')
    T 'first run: no language step' (-not (Test-FirstRunLanguageStep))
    Show-Page 'Settings'; Pump 50
    T 'Settings: no language row' (-not $u.SLang -and -not $u.SLangRestart)
    $script:Store.settings.language = ''

    Write-Host 'Public build leaves V2 out' -ForegroundColor Cyan
    $be = [IO.File]::ReadAllText((Join-Path $script:Root 'tools\Build-Exe.ps1'))
    T 'Build-Exe removes src\v2 and checks it is gone' ($be -match "src\\v2" -and $be -match 'throw')
    T 'Build-Exe ships no French' ($be -notmatch "lang\\fr")
    $ld = [IO.File]::ReadAllText((Join-Path $script:Root 'src\native\Loader.ps1'))
    T 'native code: the V2 C# files are optional (compiled only when present)' ($ld -match 'src\\v2\\ui\\MicOverlay.cs' -and $ld -match 'Test-Path')
} catch {
    $script:Fail++; Write-Host "  FAIL exception: $($_.Exception.Message) $($_.InvocationInfo.PositionMessage)" -ForegroundColor Red
} finally {
    try { Flush-StoreSave } catch { }
    try { [void](Close-AllOverlayWindows) } catch { }
    try { $script:Quitting = $true; if ($script:UI.Tray) { $script:UI.Tray.Visible = $false; $script:UI.Tray.Dispose() }; if ($script:Form -and -not $script:Form.IsDisposed) { $script:Form.Close() } } catch { }
    Remove-Item $data -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host "v1 tests: $($script:Pass) passed, $($script:Fail) failed"
exit $(if ($script:Fail) { 1 } else { 0 })
