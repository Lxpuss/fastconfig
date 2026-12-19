# Wave B: resolution safety net (screen-recovery.json, Keep dialog logic), full Back to normal, preset model (mBoost / game),
# modules + PC boost switched on by Activate and off again, auto game detection decision, "Launch with my settings".
# Fake display, fake Fortnite ini, temporary data folder, no window shown, no game, no launcher, no real registry.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -STA -File tests\WaveBTests.ps1      (exit code 0 = all passed)
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'   # English UI text in this test process (docs\I18N-PLAN.md)
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { Write-Host 'Run with -STA'; exit 2 }
$data = Join-Path ([IO.Path]::GetTempPath()) ('fastconfig-waveb-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$binCache = Join-Path ([IO.Path]::GetTempPath()) 'fastconfig-modstate-bin'
New-Item -ItemType Directory -Force $data | Out-Null
if (Test-Path $binCache) { Copy-Item $binCache (Join-Path $data 'bin') -Recurse -Force }
$env:TRYHARD_DATA = $data
$script:Root = Split-Path $PSScriptRoot -Parent
foreach ($f in 'Paths', 'Logger', 'Profile', 'Overlays', 'Decor', 'NowPlaying', 'MicState', 'NetDiag', 'Startup', 'Storage', 'NetChoice', 'Games', 'Modules', 'IniFile', 'FortniteRestore', 'ScreenMode', 'TryhardService', 'CrossLib', 'Macros', 'Performance', 'Optimize', 'Boost', 'BoostModules', 'SplitModules', 'Session', 'GameProfiles', 'History', 'Recovery', 'PadDrift', 'DriftFix', 'ExtraTools', 'Backup', 'Rainbow') {
    $p = Join-Path $script:Root "src\core\$f.ps1"; if (-not (Test-Path -LiteralPath $p)) { $p = Join-Path $script:Root "src\v2\core\$f.ps1" }; . $p
}
$script:App.IniPath = Join-Path $data 'fake-fortnite\GameUserSettings.ini'
$script:App.FortniteProc = 'fastconfig-fake-process-never-running'
New-Item -ItemType Directory -Force (Split-Path $script:App.IniPath) | Out-Null
$iniText = @'
[/Script/FortniteGame.FortGameUserSettings]
bUseVSync=False
bMotionBlur=True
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
'@
function Reset-WbIni { [IO.File]::WriteAllText($script:App.IniPath, $iniText, (New-Object Text.UTF8Encoding $false)) }
Reset-WbIni
. (Join-Path $script:Root 'src\native\Loader.ps1')
Import-Native
Import-Store
foreach ($f in 'Product', 'NetPage', 'UiKit', 'Actions', 'LaunchPage', 'HistoryPage', 'BoostModulePage', 'SplitModulePage') {
    $p = Join-Path $script:Root "src\app\$f.ps1"; if (-not (Test-Path $p)) { $p = Join-Path $script:Root "src\v2\app\$f.ps1" }; if (Test-Path $p) { . $p }
}
$script:Headless = $true

$script:FD = @{ Cur = @(1920, 1080, 144); Gamma = 0 }
$script:DisplayIO = @{
    Monitors = { @([pscustomobject]@{ Name = '\\.\DISPLAY1'; Primary = $true; Label = 'Fake monitor' }) }
    Modes    = { param($Dev) foreach ($m in @(@(1920, 1080, 144), @(1920, 1080, 60), @(1440, 1080, 144), @(1440, 1080, 60), @(1280, 960, 60))) { [pscustomobject]@{ W = $m[0]; H = $m[1]; Hz = $m[2] } } }
    Current  = { param($Dev) $script:FD.Cur }
    Native   = { param($Dev) @(1920, 1080, 144) }
    Set      = { param($Dev, $W, $H, $Hz, $Fo) $script:FD.Cur = @($W, $H, $(if ($Hz) { $Hz } else { 144 })); 0 }
    Restore  = { param($Dev) $script:FD.Cur = @(1920, 1080, 144); 0 }
    Gamma    = { param($Dev, $Bri, $Con, $Gam) $script:FD.Gamma = $(if ($Bri -eq 0 -and $Con -eq 1 -and $Gam -eq 1) { 0 } else { 9000 }); $true }
    GammaDistance = { param($Dev) $script:FD.Gamma }
}
$script:SysIO.Current = { $script:FD.Cur }
$script:SysIO.Native = { @(1920, 1080, 144) }
$script:SysIO.RestoreRes = { [void](& $script:DisplayIO.Restore '') }
function Test-FortniteRunning { $false }
function Start-RestoreWatcher { $true }
function Set-StartWithWindows { }
$script:GameSettleMs = 0; $script:AutoRevertSettleMs = 0

$script:Pass = 0; $script:Fail = 0
function T([string]$Name, $Cond) { if ($Cond) { $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor Green } else { $script:Fail++; Write-Host "  FAIL $Name" -ForegroundColor Red } }
function Get-WbIni([string]$Key) { $l = @(Get-Content $script:App.IniPath | Where-Object { $_ -match "^$([regex]::Escape($Key))=" }); if ($l.Count) { ($l[0] -split '=', 2)[1] } else { '' } }

try {
    Initialize-ProductSettings
    Initialize-GameProfiles
    Initialize-ShippedPresets '1440x1080'
    $script:Cur = ConvertTo-Profile (@(Get-Presets)[0])
    $script:Store.state.active = $false

    # ---------- 1) resolution safety net ----------
    Write-Host 'Wave B: screen recovery file' -ForegroundColor Cyan
    $rp = Get-ScreenRecoveryPath
    T 'recovery file lives in the data folder' ($rp -eq (Join-Path $data 'screen-recovery.json'))
    Save-ScreenRecovery @('')
    $m = @(Read-ScreenRecovery)
    T 'saved: one monitor at 1920x1080 before any change' ((Test-Path $rp) -and $m.Count -eq 1 -and $m[0].w -eq 1920 -and $m[0].h -eq 1080 -and $m[0].hz -eq 144)
    T 'screen at the saved mode: nothing to restore' (-not (Test-ScreenRecoveryNeeded) -and (Get-ScreenRecoveryText) -eq '')
    $script:FD.Cur = @(1440, 1080, 144)
    Save-ScreenRecovery @('')   # second call while already changed: the ORIGINAL stays
    $m = @(Read-ScreenRecovery)
    T 'second save while stretched keeps the original mode' ($m.Count -eq 1 -and $m[0].w -eq 1920)
    T 'diff + text name the mode to put back' ((Test-ScreenRecoveryNeeded) -and (Get-ScreenRecoveryText) -eq '1920x1080' -and @(Get-ScreenRecoveryDiff)[0].nowW -eq 1440)
    $script:Store.state.active = $false
    T 'Test-ScreenRecoveryLeft: file + changed screen + Tryhard off -> startup question' ((Test-ScreenRecoveryLeft) -and (Test-RecoveryNeeded))
    $r = Restore-ScreenFromRecovery
    T 'Restore my screen: back at 1920x1080, file removed' ($r.Ok -and $r.Restored -eq 1 -and $script:FD.Cur[0] -eq 1920 -and -not (Test-Path $rp))
    Save-ScreenRecovery @('')
    T 'stale file (screen already at the saved mode): no question, cleaned up' (-not (Test-ScreenRecoveryLeft) -and -not (Test-Path $rp))
    [IO.File]::WriteAllText($rp, 'garbage {{{', (New-Object Text.UTF8Encoding $false))
    $err = $null; try { $x = @(Read-ScreenRecovery); [void](Test-ScreenRecoveryNeeded) } catch { $err = $_ }
    T 'damaged file: no exception, nothing to restore' ($null -eq $err -and $x.Count -eq 0)
    [IO.File]::WriteAllText($rp, '{"modes":[{"device":"evil","w":10,"h":10,"hz":5},{"device":"","w":1920,"h":1080,"hz":99999},null]}', (New-Object Text.UTF8Encoding $false))
    $x = @(Read-ScreenRecovery)
    T 'hand-edited file: bad entries dropped, Hz clamped' ($x.Count -eq 1 -and $x[0].hz -eq 1000)
    Write-ScreenRecovery @()
    T 'empty list removes the file' (-not (Test-Path $rp))

    # Activate saves the original mode first; Reset-Screen / Deactivate clears it
    $script:Store = New-DefaultStore; Initialize-GameProfiles; Reset-WbIni
    $tryhard = Get-DefaultProfile '1440x1080'
    $script:Cur = ConvertTo-Profile $tryhard
    $r = Invoke-Activate $tryhard $true $false @{}
    T 'Activate stretches the screen and the recovery file holds the ORIGINAL mode' ($r.Ok -and $script:FD.Cur[0] -eq 1440 -and @(Read-ScreenRecovery).Count -eq 1 -and @(Read-ScreenRecovery)[0].w -eq 1920)
    T 'crash now (Tryhard off in data, screen stretched): the file asks' ((Test-ScreenRecoveryNeeded))
    $r = Invoke-Deactivate @{}
    T 'Back to normal: native screen and the recovery file is gone' ($r.Ok -and $script:FD.Cur[0] -eq 1920 -and -not (Test-Path $rp))

    # Keep dialog logic
    Write-Host 'Wave B: Keep this resolution' -ForegroundColor Cyan
    $script:Asked = 0
    $script:ScreenKeepIO.Ask = { param($Seconds, $Text) $script:Asked++; $true }
    $r = Invoke-ScreenManualApply $tryhard $true
    T 'keep: resolution stays, asked once, Kept' ($r.Ok -and $r.Kept -and $script:Asked -eq 1 -and $script:FD.Cur[0] -eq 1440)
    [void](Invoke-Deactivate @{})
    $script:ScreenKeepIO.Ask = { param($Seconds, $Text) $false }
    $r = Invoke-ScreenManualApply $tryhard $true
    T 'revert (no answer): native screen again, not Kept, message says so' (-not $r.Kept -and $script:FD.Cur[0] -eq 1920 -and $r.Message -match 'not kept' -and -not $script:Store.state.active)
    $script:ScreenKeepIO.Ask = { param($Seconds, $Text) throw 'dialog broke' }
    $r = Invoke-ScreenManualApply $tryhard $true
    T 'dialog error counts as revert' (-not $r.Kept -and $script:FD.Cur[0] -eq 1920)
    $script:ScreenKeepIO.Ask = { param($Seconds, $Text) $true }
    # Tryhard already on at 1440: change to 1280x960 and revert -> back to 1440, still on
    [void](Invoke-Activate $tryhard $true $false @{})
    $p2 = ConvertTo-Profile $tryhard; $p2.res = '1280x960'
    $script:ScreenKeepIO.Ask = { param($Seconds, $Text) $false }
    $r = Invoke-ScreenManualApply $p2 $true
    T 'revert while on: previous stretched mode returns, Tryhard stays on' (-not $r.Kept -and $script:FD.Cur[0] -eq 1440 -and $script:Store.state.active)
    [void](Invoke-Deactivate @{})
    $script:ScreenKeepIO.Ask = { param($Seconds, $Text) $true }
    $r = Invoke-ScreenManualApply (New-Profile -Name 'nores' -Res '') $true
    T 'preset without a resolution: nothing to try' (-not $r.Ok -and $r.Message -match 'nothing to try')

    # ---------- 2) full Back to normal (Fortnite) ----------
    Write-Host 'Wave B: full Back to normal' -ForegroundColor Cyan
    $script:Store = New-DefaultStore; Initialize-GameProfiles; Reset-WbIni
    $big = New-Profile -Name 'Everything' -Res '1440x1080' -Bri 5 -Con 120 -Gam 120 -Gq 0 -Gvs $true -Gfps 144 -MBlur 'off' -Rend 'es31'
    $r = Invoke-Activate $big $true $false @{}
    T 'activate wrote the preset (resolution, quality, vsync, blur)' ($r.Ok -and (Get-WbIni 'ResolutionSizeX') -eq '1440' -and (Get-WbIni 'sg.ShadowQuality') -ne '3' -and (Get-WbIni 'bUseVSync') -eq 'True' -and (Get-WbIni 'bMotionBlur') -eq 'False')
    $keys = @(@($script:Store.snapshot) | ForEach-Object { $_.key })
    T 'snapshot holds every changed key with its original value' (($keys -contains 'sg.ShadowQuality') -and ($keys -contains 'bUseVSync') -and ($keys -contains 'bMotionBlur') -and ($keys -contains 'ResolutionSizeX'))
    $r = Invoke-Deactivate @{}
    # the rendering mode is not part of a preset: nothing differs
    $want = ($iniText -replace "`r`n", "`n").Trim()
    $same = (([IO.File]::ReadAllText($script:App.IniPath) -replace "`r`n", "`n").Trim() -eq $want)
    T 'Back to normal: the ini is the original' ($r.Ok -and $same)
    T 'snapshot cleared, not active, screen native' ($null -eq $script:Store.snapshot -and -not $script:Store.state.active -and $script:FD.Cur[0] -eq 1920)
    T 'Get-GfxRestoreChanges -ResolutionOnly keeps only resolution / window keys' (@(Get-GfxRestoreChanges @([pscustomobject]@{ section = 'ScalabilityGroups'; key = 'sg.ShadowQuality'; value = '3' }, [pscustomobject]@{ section = '*'; key = 'FullscreenMode'; value = '0' }) -ResolutionOnly).Count -eq 1)

    # ---------- 3) preset model ----------
    Write-Host 'Wave B: preset model' -ForegroundColor Cyan
    $old = ConvertTo-Profile ([pscustomobject]@{ name = 'Old'; res = '1440x1080' })
    T 'old preset migrates: mBoost false, game empty' ($old.mBoost -eq $false -and $old.game -eq '')
    $n = New-Profile -Name 'N' -MBoost $true -GameId 'fortnite'
    T 'new preset: mBoost + game kept' ($n.mBoost -eq $true -and $n.game -eq 'fortnite')
    T 'bad game id is dropped' ((New-Profile -Name 'B' -GameId 'Not A Game!').game -eq '')
    T 'share-code roundtrip keeps mBoost' ((ConvertTo-Profile (ConvertTo-Json $n -Depth 6 | ConvertFrom-Json)).mBoost -eq $true)
    $st = New-DefaultStore
    T 'default settings: autoDetectGame on, no activate modules, presetsVersion 0, no launchWith' ($st.settings.autoDetectGame -eq $true -and @($st.settings.activateModules).Count -eq 0 -and $st.settings.presetsVersion -eq 0 -and $null -eq $st.settings.launchWith)
    $ms = Merge-Settings ([pscustomobject]@{ autoDetectGame = 'no'; activateModules = @('crosshair', 'bogus', 'mic', 'crosshair'); presetsVersion = 500 })
    T 'Merge-Settings: flag, module list filtered, version clamped' ($ms.autoDetectGame -eq $false -and ((@($ms.activateModules) -join ',') -match '^crosshair,mic$|^crosshair,mic,crosshair$') -and $ms.presetsVersion -le 99)
    $script:Store = New-DefaultStore; Initialize-GameProfiles
    T 'Initialize-PresetModel is idempotent and sets presetsVersion' ($script:Store.settings.presetsVersion -eq 1)
    T 'backup skips presetsVersion and launchWith' (($script:BackupSettingsSkip -contains 'presetsVersion') -and ($script:BackupSettingsSkip -contains 'launchWith'))
    T 'Get-GameIdForExe: Fortnite is known, an unknown exe is not' ((Get-GameIdForExe 'FortniteClient-Win64-Shipping.exe') -eq 'fortnite' -and (Get-GameIdForExe 'nothing-known.exe') -eq '')
    $np = New-PresetForGame 'fortnite' 'My Fortnite' $null
    T 'New-PresetForGame: saved, tied to the game, unique name' ($np -and $np.game -eq 'fortnite' -and @(Get-PresetsForGame 'fortnite' | Where-Object { $_.name -eq $np.name }).Count -eq 1)
    $np2 = New-PresetForGame 'fortnite' 'My Fortnite' $null
    T 'same name again gets a different name' ($np2.name -ne $np.name)
    T 'Set-GameActivePreset stores the preset name on the game' ((Set-GameActivePreset 'fortnite' $np.name) -and (Get-GameProfile 'fortnite').preset -eq $np.name)
    Set-ActivateModuleIds @('crosshair') -Global
    T 'global module list' ((@(Get-ActivateModuleIds 'fortnite') -join ',') -eq 'crosshair')
    Set-ActivateModuleIds @('overlays', 'stats') 'fortnite'
    T 'per-game list overrides the global one' ((@(Get-ActivateModuleIds 'fortnite') -join ',') -eq 'overlays,stats' -and (@(Get-ActivateModuleIds '') -join ',') -eq 'crosshair')
    Clear-GameActivateModules 'fortnite'
    T 'clearing the override goes back to the global list' ((@(Get-ActivateModuleIds 'fortnite') -join ',') -eq 'crosshair')
    Set-ActivateModuleIds @('overlays', 'stats') 'fortnite'

    # ---------- 4) modules + boost switched on by Activate and off by Back to normal ----------
    Write-Host 'Wave B: modules and PC boost on Activate / Back to normal' -ForegroundColor Cyan
    $script:Cur = ConvertTo-Profile (New-Profile -Name 'Boosted' -Res '' -MBoost $true)
    $wasOverlays = Get-ModuleActive 'overlays'; $wasStats = Get-ModuleActive 'stats'
    if (-not $wasOverlays) { }
    Set-ActivateModuleIds @('overlays', 'stats', 'cpuclocks', 'gamemode') 'fortnite'   # 0.9.2: PC boost parts are modules of the list
    $msgs = @(Start-ActivateModules 'fortnite')
    T 'Start-ActivateModules: the game list is on' ((Get-ModuleActive 'overlays') -and (Get-ModuleActive 'stats'))
    $memo = @(Get-ModuleMemoList 'activated')
    T 'memo lists only what was off before' ((@($memo | Where-Object { $_ -eq 'overlays' }).Count -eq [int](-not $wasOverlays)) -and (@($memo | Where-Object { $_ -eq 'stats' }).Count -eq [int](-not $wasStats)))
    T 'PC boost modules in the list: armed by Activate and remembered' ((Test-BoostModuleOn 'cpuclocks') -and (Test-BoostModuleOn 'gamemode') -and -not (Test-BoostModuleOn 'cpucores') -and $memo -contains 'cpuclocks' -and $memo -contains 'gamemode')
    T 'Get-BackToNormalText names what will be switched off' ((Get-BackToNormalText) -match 'switches off' -and (Get-BackToNormalText) -match 'Keep CPU clocks up')
    $m2 = @(Stop-ActivateModules)
    T 'Stop-ActivateModules: those modules are off again, memo empty' (-not (Get-ModuleActive 'overlays') -and -not (Get-ModuleActive 'stats') -and @(Get-ModuleMemoList 'activated').Count -eq 0 -and @(Get-ModuleMemoList 'boostKeys').Count -eq 0)
    T 'PC boost modules put back (disarmed)' (-not (Test-PcBoostAny))
    T 'nothing to put back: plain text, no exception' ((Get-BackToNormalText) -eq 'Nothing to put back.' -and @(Stop-ActivateModules).Count -eq 0)
    # a module switched on by hand goes off too, and the next Activate brings it back
    Set-ModProp (Get-ModuleMemo) 'restore' @()
    $gl = @(Get-GameSetting 'fortnite' 'withModules'); Set-ActivateModuleIds @() -Global
    [void](Set-ModuleActive 'crosshair' $true); [void](Set-ModuleActive 'overlays' $true)
    [void](Stop-ActivateModules)
    T 'Back to normal: hand-switched crosshair and keys are off' (-not (Get-ModuleActive 'crosshair') -and -not (Get-ModuleActive 'overlays') -and @(Get-ModuleMemoList 'restore') -contains 'crosshair' -and @(Get-ModuleMemoList 'restore') -contains 'overlays')   # 0.9.2: the overlay kind that was showing (overwasd) is remembered too, so the restore list has 3 entries
    [void](Start-ActivateModules 'fortnite')
    T 'next Activate brings the same set back' ((Get-ModuleActive 'crosshair') -and (Get-ModuleActive 'overlays') -and -not @(Get-ModuleMemoList 'restore').Count)
    [void](Stop-ActivateModules); Set-ModProp (Get-ModuleMemo) 'restore' @()
    Set-ActivateModuleIds $gl -Global

    # ---------- 4b) in-game resolution when the screen is stretched with Graphics OFF ----------
    Write-Host 'Wave B: stretched screen, Graphics off' -ForegroundColor Cyan
    $res = { $l = Read-IniLines $script:App.IniPath; '{0}x{1}/{2}x{3}' -f (Get-IniAnyValue $l 'ResolutionSizeX'), (Get-IniAnyValue $l 'ResolutionSizeY'), (Get-IniAnyValue $l 'LastUserConfirmedResolutionSizeX'), (Get-IniAnyValue $l 'LastUserConfirmedResolutionSizeY') }
    $gameSaves = { $t = [IO.File]::ReadAllText($script:App.IniPath) -replace 'ResolutionSizeX=\d+', 'ResolutionSizeX=1440' -replace 'ResolutionSizeY=\d+', 'ResolutionSizeY=1080' -replace 'sg.ShadowQuality=\d', 'sg.ShadowQuality=1'; [IO.File]::WriteAllText($script:App.IniPath, $t) }
    $p = ConvertTo-Profile (New-Profile -Name 'NoGfx' -Res '1440x1080'); $p.mGfx = $false; $p.mScreen = $true
    Reset-WbIni; $script:Store.snapshot = $null; $script:Store.state.active = $false
    [void](Invoke-Activate $p $true); & $gameSaves; [void](Invoke-Deactivate)
    T 'Back to normal puts the in-game resolution back, quality untouched' ((& $res) -eq '1920x1080/1920x1080' -and [IO.File]::ReadAllText($script:App.IniPath) -match 'sg.ShadowQuality=1' -and -not $script:Store.snapshot)
    Reset-WbIni; & $gameSaves
    [void](Invoke-Activate $p $true); [void](Invoke-Deactivate)
    T 'a file already holding the stretched size gets the native one' ((& $res) -eq '1920x1080/1920x1080')
    Reset-WbIni; & $gameSaves; $before = [IO.File]::ReadAllText($script:App.IniPath)
    $q = $p.PSObject.Copy(); $q.mStretch = $false
    [void](Invoke-Activate $q $true); [void](Invoke-Deactivate)
    T 'no stretch by FastConfig: the file is never touched' ([IO.File]::ReadAllText($script:App.IniPath) -ceq $before)
    Reset-WbIni
    [void](Invoke-Activate $p $true); & $gameSaves
    function Test-FortniteRunning { $true }
    [void](Invoke-Deactivate)
    T 'game open: restore pending' ([bool]$script:Store.state.pendingRestore -and (& $res) -eq '1440x1080/1440x1080')
    function Test-FortniteRunning { $false }
    [void](Resolve-LeftoverGfx)
    T 'game closed: restored' ((& $res) -eq '1920x1080/1920x1080' -and -not $script:Store.snapshot)
    [void](Invoke-Activate $p $true); $script:FD.Cur = @(1920, 1080, 144)
    T 'Keep after a crash with a native screen: marked Normal, snapshot kept' ((Repair-KeptState $p) -and -not $script:Store.state.active -and $script:Store.snapshot)
    [void](Invoke-Activate $p $true)
    T 'Keep with the screen still stretched: stays Active' (-not (Repair-KeptState $p) -and $script:Store.state.active)
    [void](Invoke-Deactivate); Reset-WbIni

    # ---------- 5) auto detect decision ----------
    Write-Host 'Wave B: auto game detection' -ForegroundColor Cyan
    $script:Store.settings.autoDetectGame = $true
    $adOn = Test-AutoDetectGame
    $script:Store.settings.autoDetectGame = $false
    $adOff = Test-AutoDetectGame
    T 'Test-AutoDetectGame follows the setting' ($adOn -and -not $adOff)
    $script:Store.settings.autoDetectGame = $true
    $script:AutoSw.Was = $null
    [void](Step-AutoSwitch '' $false $true $true)
    T 'game starts while Tryhard is off, auto detect on: activate' ((Step-AutoSwitch 'fortnite.exe' $false $true $true) -eq 'activate')
    $script:AutoSw.Was = $null
    [void](Step-AutoSwitch '' $false $false $false)
    T 'auto detect off: nothing happens' ((Step-AutoSwitch 'fortnite.exe' $false $false $false) -eq '')

    # ---------- 6) Launch with my settings ----------
    Write-Host 'Wave B: Launch with my settings' -ForegroundColor Cyan
    $script:Store = New-DefaultStore; Initialize-GameProfiles; Initialize-ShippedPresets '1440x1080'; Reset-WbIni
    Set-ActivateModuleIds @() -Global
    $script:Cur = ConvertTo-Profile (@(Get-Presets)[0])
    $script:Uris = New-Object Collections.ArrayList
    $script:GamesIO.StartUri = { param($Uri) [void]$script:Uris.Add($Uri) }
    $l = Start-GameWithLauncher 'fortnite'
    T 'Fortnite starts through the Epic URI, nothing else' ($l.Ok -and $script:Uris.Count -eq 1 -and $script:Uris[0] -match '^com\.epicgames\.launcher://apps/fn%3A4fe75bbc5a674f4f9b356b5c90567da5%3AFortnite\?action=launch' -and $l.Message -match 'Epic Games')
    $script:GamesIO.StartUri = { param($Uri) throw 'no launcher' }
    $l = Start-GameWithLauncher 'fortnite'
    T 'launcher missing: not ok, clear message' (-not $l.Ok -and $l.Message -match 'Could not start')
    T 'unknown game: not ok' (-not (Start-GameWithLauncher 'zzz').Ok)
    $script:Calls = New-Object Collections.ArrayList
    $script:LaunchIO.Activate = { [void]$script:Calls.Add('activate'); $script:Store.state.active = $true }
    $script:LaunchIO.Launch = { param($Id) [void]$script:Calls.Add("launch $Id"); [pscustomobject]@{ Ok = $true; Message = 'Fortnite is starting' } }
    $script:LaunchIO.Running = { param($Info) $false }
    $pn = @(Get-Presets)[0].name
    $r = Invoke-LaunchWithSettings 'fortnite' $pn
    T 'launch: preset applied first, then the game started' ($r.Ok -and $r.Applied -and $r.Launched -and (@($script:Calls) -join ',') -eq 'activate,launch fortnite')
    T 'launch remembers game + preset' ($script:Store.settings.launchWith.game -eq 'fortnite' -and $script:Store.settings.launchWith.preset -eq $pn -and (Get-GameProfile 'fortnite').preset -eq $pn)
    $script:Store.state.active = $false; $script:Calls.Clear()
    $script:LaunchIO.Running = { param($Info) $true }
    $r = Invoke-LaunchWithSettings 'fortnite' $pn
    T 'game already running: settings applied, game NOT launched again' ($r.Ok -and (@($script:Calls) -join ',') -eq 'activate' -and $r.Message -match 'already running')
    $r = Invoke-LaunchWithSettings 'fortnite' 'No such preset'
    T 'unknown preset: not ok, nothing happens' (-not $r.Ok -and $r.Message -match 'preset' -and @($script:Calls).Count -eq 1)
    $r = Invoke-LaunchWithSettings 'nogame' $pn
    T 'unknown game: not ok' (-not $r.Ok -and $r.Message -match 'game')
    $script:Store.state.active = $false
    T 'Launch module is registered as a tool (Utilities)' ((Get-Module 'launch').Group -eq 'Utilities' -and (Get-Module 'launch').Page -eq 'Launch')
} catch {
    $script:Fail++
    Write-Host "  FAIL exception: $($_.Exception.Message)  @ $($_.InvocationInfo.ScriptLineNumber)" -ForegroundColor Red
}

Remove-Item $data -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "wave b tests: $script:Pass passed, $script:Fail failed"
exit $(if ($script:Fail) { 1 } else { 0 })
