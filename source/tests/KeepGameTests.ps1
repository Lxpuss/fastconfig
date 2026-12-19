# Fortnite keeps its settings after an AUTOMATIC return to normal (state.gameKept, "Activate when it starts" on), and the
# rendering mode choice is written. Automatic return only after an automatic activation. Fake display, fake vibrance, fake Fortnite file and game
# process: no window, nothing real is read or changed.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File tests\KeepGameTests.ps1   (exit code 0 = all passed)
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'
$script:Root = Split-Path $PSScriptRoot -Parent
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('fastconfig-keep-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force (Join-Path $tmp 'data') | Out-Null
$env:TRYHARD_DATA = Join-Path $tmp 'data'
foreach ($f in 'Paths', 'Logger', 'Profile', 'Overlays', 'Decor', 'NowPlaying', 'Storage', 'NetChoice', 'Games', 'Modules', 'IniFile', 'FortniteRestore', 'ScreenMode', 'TryhardService', 'Performance', 'Optimize', 'Boost', 'BoostModules', 'SplitModules', 'Macros', 'GameProfiles', 'History', 'Recovery') {
    . (Join-Path $script:Root "src\core\$f.ps1")
}
. (Join-Path $script:Root 'src\app\Actions.ps1')   # functions only: the automatic return and the exit restore

$script:App.IniPath = Join-Path $tmp 'GameUserSettings.ini'
$script:App.FortniteProc = 'fastconfig-fake-process-never-running'
$script:FD = @{ Cur = @(1920, 1080, 144); Gamma = '' }
$script:DisplayIO = @{
    Monitors = { @([pscustomobject]@{ Name = '\\.\DISPLAY1'; Primary = $true; Label = 'Fake' }) }
    Modes    = { param($Dev) foreach ($m in @(@(1920, 1080, 144), @(1440, 1080, 144))) { [pscustomobject]@{ W = $m[0]; H = $m[1]; Hz = $m[2] } } }
    Current  = { param($Dev) $script:FD.Cur }
    Native   = { param($Dev) @(1920, 1080, 144) }
    Set      = { param($Dev, $W, $H, $Hz, $Fo) $script:FD.Cur = @($W, $H, 144); 0 }
    Restore  = { param($Dev) $script:FD.Cur = @(1920, 1080, 144); 0 }
    Gamma    = { param($Dev, $Bri, $Con, $Gam) $script:FD.Gamma = "$Bri/$Con/$Gam"; $true }
    GammaDistance = { param($Dev) 0 }
}
$script:VibranceIO = @{ Info = { param($Dev) }; Set = { param($Dev, $Level) $true }; Percent = { param($Dev) 0 }; SetPercent = { param($Dev, $Pct) $true } }
$script:FnFake = $false; $script:Watchers = 0; $script:Toasts = New-Object Collections.Generic.List[string]
function Test-FortniteRunning { [bool]$script:FnFake }
function Start-FortniteGame { $false }
function Stop-FortniteGame { }
function Start-RestoreWatcher { $script:Watchers++; $true }
function Show-Toast([string]$Text, $Kind) { $script:Toasts.Add($Text) }
function Update-Ui { }
function Set-ToggleDone { }
function Update-CrossAuto([switch]$Force) { }
function Sync-ModuleWindows { }
function Stop-ActivateModules { }
function Stop-PerfSession { [pscustomobject]@{ Ok = $true; Messages = @() } }
function Test-PerfSnapshot { $false }
function Flush-StoreSave { Save-Store }
$script:GameSettleMs = 0
$script:AutoRevertSettleMs = 0

$script:Pass = 0; $script:Fail = 0
function Check([string]$Name, $Condition) { if ($Condition) { $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor DarkGreen } else { $script:Fail++; Write-Host "  FAIL $Name" -ForegroundColor Red } }

$sec = '[/Script/FortniteGame.FortGameUserSettings]'
$script:Sample = (@($sec, 'FullscreenMode=0', 'LastConfirmedFullscreenMode=0', 'PreferredFullscreenMode=0', 'ResolutionSizeX=1920', 'ResolutionSizeY=1080',
        'LastUserConfirmedResolutionSizeX=1920', 'LastUserConfirmedResolutionSizeY=1080', 'FrameRateLimit=0.000000', 'bUseVSync=False', '',
        '[ScalabilityGroups]', 'sg.ResolutionQuality=100.000000', 'sg.ViewDistanceQuality=3', 'sg.ShadowQuality=3') -join "`r`n") + "`r`n"
function Reset-Ini([string]$Text = $script:Sample) { [IO.File]::WriteAllText($script:App.IniPath, $Text, (New-Object Text.UTF8Encoding $false)) }
function Get-Ini { [IO.File]::ReadAllText($script:App.IniPath) }
function Get-Key([string]$K) { [string](Get-IniAnyValue (Read-IniLines $script:App.IniPath) $K) }
function Test-Stretched { (Get-Key 'ResolutionSizeX') -eq '1440' -and (Get-Key 'FullscreenMode') -eq '1' -and (Get-Key 'sg.ShadowQuality') -eq '0' }
function Test-Kept { [bool]($script:Store.state.PSObject.Properties['gameKept'] -and $script:Store.state.gameKept) }
function New-Preset([string]$Res = '1440x1080', [string]$Rend = '', $Parts = $null) {
    $p = New-Profile -Name 'S' -Res $Res -Con 115 -Gq 0 -Rend $Rend
    $p.mStretch = $true; $p.mColors = $true; $p.mScreen = $true; $p.mGfx = $true
    if ($Parts) { $p | Add-Member -NotePropertyName gfxParts -NotePropertyValue $Parts -Force }
    return $p
}
function Reset-All {
    $script:FnFake = $false; $script:Watchers = 0; $script:WatcherStarted = $false; $script:PendingApply = $null; $script:Toasts.Clear()
    $script:FD.Cur = @(1920, 1080, 144); $script:Store = New-DefaultStore; Reset-Ini
    Initialize-GameProfiles
    $script:Store.settings.autoDetectGame = $true
    $script:Cur = New-Preset
}
function Start-Auto { [void](Invoke-Activate $script:Cur $true $false @{}); $script:AutoActive = $true }

Write-Host 'Automatic return: the game file is kept' -ForegroundColor Cyan
Reset-All
Check 'setup: Fortnite activates by itself' (Test-GameKeepWanted)
Start-Auto
Check 'activate: screen stretched, file stretched' ($script:FD.Cur[0] -eq 1440 -and (Test-Stretched))
$set = Get-Ini
Stop-AutoGameActivate $script:App.FortniteProc
Check 'auto close: screen and colours normal, not active' ($script:FD.Cur[0] -eq 1920 -and $script:FD.Gamma -eq '0/1/1' -and -not $script:Store.state.active)
Check 'auto close: the game file is untouched' ((Get-Ini) -ceq $set)
Check 'auto close: kept, snapshot holds the originals, nothing pending' ((Test-Kept) -and -not $script:Store.state.pendingRestore -and (@($script:Store.snapshot | Where-Object { $_.key -eq 'ResolutionSizeX' })[0].value) -eq '1920')
Check "auto close: the toast says so ($($script:Toasts[-1]))" ($script:Toasts[-1] -match 'Fortnite keeps its settings')
foreach ($i in 1..3) { [void](Resolve-LeftoverGfx) }
Check 'ticks afterwards: nothing restored' ((Get-Ini) -ceq $set -and (Test-Kept))
Save-Store; Import-Store
Check 'gameKept survives a restart of FastConfig' (Test-Kept)
Check 'not a leftover: no recovery question, startup repair does nothing' (-not (Test-LeftoverState) -and -not (Repair-ActiveState $script:Cur))
[void](Resolve-LeftoverGfx)
Check 'startup: still kept' ((Get-Ini) -ceq $set)
$stamp = (Get-Item -LiteralPath $script:App.IniPath).LastWriteTimeUtc
$script:FnFake = $true
Start-Auto
Check 'next launch: no rewrite needed, nothing waits for a restart, flag cleared' ((Get-Item -LiteralPath $script:App.IniPath).LastWriteTimeUtc -eq $stamp -and -not (Get-PendingGfx) -and -not (Test-Kept) -and $script:FD.Cur[0] -eq 1440)
Check 'next launch: the originals are still the real ones' ((@($script:Store.snapshot | Where-Object { $_.key -eq 'FullscreenMode' })[0].value) -eq '0')
$script:FnFake = $false

Write-Host 'Manual Back to normal and reset: everything restored' -ForegroundColor Cyan
Invoke-UiDeactivate -Quiet
Check 'manual Back to normal while on: original file, snapshot and flag gone' ((Get-Ini) -ceq $script:Sample -and -not $script:Store.snapshot -and -not (Test-Kept))
Reset-All; Start-Auto; Stop-AutoGameActivate $script:App.FortniteProc
[void](Invoke-Deactivate @{})
Check 'Back to normal / reset after an automatic close: original file' ((Get-Ini) -ceq $script:Sample -and -not $script:Store.snapshot -and -not (Test-Kept))

Write-Host 'Turning auto-activate off restores' -ForegroundColor Cyan
Reset-All; Start-Auto; Stop-AutoGameActivate $script:App.FortniteProc
$script:Store.settings.autoDetectGame = $false
[void](Resolve-LeftoverGfx)
Check 'app-wide switch off: original file on the next tick' ((Get-Ini) -ceq $script:Sample -and -not $script:Store.snapshot -and -not (Test-Kept))
Reset-All; Start-Auto; Stop-AutoGameActivate $script:App.FortniteProc
[void](Set-GameSetting 'fortnite' 'autoActivate' $false)
$script:FnFake = $true
[void](Resolve-LeftoverGfx)
Check 'Fortnite''s own switch off while the game runs: queued, not written yet' ($script:Store.state.pendingRestore -and (Test-Stretched) -and $script:Watchers -ge 1)
$script:FnFake = $false
[void](Resolve-LeftoverGfx)
Check '...then restored once it closed' ((Get-Ini) -ceq $script:Sample -and -not (Test-Kept))
Reset-All; $script:Store.settings.autoDetectGame = $false; Start-Auto
Stop-AutoGameActivate $script:App.FortniteProc
Check 'auto-activate off: the automatic return restores as before' ((Get-Ini) -ceq $script:Sample -and -not (Test-Kept))

Write-Host 'Waiting changes are written once the game is closed' -ForegroundColor Cyan
Reset-All
$script:FnFake = $true
[void](Invoke-Activate $script:Cur $true $false @{ ConfirmRestart = { $false } })
Check 'game open: changes wait' ((Get-PendingGfx) -and (Get-Ini) -ceq $script:Sample)
[void](Invoke-ExitRestore)   # Windows shutting down while the game is still open
Check 'exit while the game runs: kept, still waiting, nothing written, helper started' ((Test-Kept) -and (Get-PendingGfx) -and (Get-Ini) -ceq $script:Sample -and $script:Watchers -ge 1 -and -not $script:Store.state.active)
$script:FnFake = $false
[void](Resolve-LeftoverGfx)
Check 'game closed: written while inactive, still not restored' ((Test-Stretched) -and -not (Get-PendingGfx) -and (Test-Kept) -and -not $script:Store.state.active)

Write-Host 'Hidden helper (run in this process, no child process)' -ForegroundColor Cyan
$wdir = Join-Path $tmp 'watch'; New-Item -ItemType Directory -Force $wdir | Out-Null
$wini = Join-Path $wdir 'GameUserSettings.ini'; $wdata = Join-Path $wdir 'data.json'
[IO.File]::WriteAllText($wini, $script:Sample, (New-Object Text.UTF8Encoding $false))
$wd = [pscustomobject]@{ version = 2; state = [pscustomobject]@{ active = $false; gameKept = $true; pendingGfx = [pscustomobject]@{ res = '1440x1080'; changes = @([pscustomobject]@{ section = '*'; key = 'ResolutionSizeX'; value = '1440'; only = $true }) } }; snapshot = @([pscustomobject]@{ section = '*'; key = 'ResolutionSizeX'; value = '1920' }) }
[IO.File]::WriteAllText($wdata, (ConvertTo-Json $wd -Depth 6), (New-Object Text.UTF8Encoding $false))
$keepEnv = $env:TRYHARD_DATA
& (Join-Path $script:Root 'src\app\RestoreWatcher.ps1') -DataFile $wdata -IniPath $wini -ProcName 'fastconfig-fake-process-never-running' -AppMutex "Local\FastConfigTest.$([guid]::NewGuid().ToString('N'))" -SettleMs 0 -MaxHours 0.005
$env:TRYHARD_DATA = $keepEnv
$wj = Get-Content -Raw -LiteralPath $wdata | ConvertFrom-Json
Check 'helper: waiting change written, nothing restored, snapshot and flag kept' ((Get-IniAnyValue (Read-IniLines $wini) 'ResolutionSizeX') -eq '1440' -and -not $wj.state.pendingGfx -and $wj.state.gameKept -and @($wj.snapshot).Count -eq 1)

Write-Host 'Exit restore and emergency reset' -ForegroundColor Cyan
Reset-All; Start-Auto; $set = Get-Ini
[void](Invoke-ExitRestore)
Check 'window / Windows closing: screen normal, game file kept' ($script:FD.Cur[0] -eq 1920 -and (Get-Ini) -ceq $set -and (Test-Kept))
Reset-All; Start-Auto
[void](Invoke-ExitRestore -Full)
Check 'emergency reset while on: original file' ((Get-Ini) -ceq $script:Sample -and -not (Test-Kept))
Reset-All; Start-Auto; Stop-AutoGameActivate $script:App.FortniteProc
[void](Invoke-ExitRestore -Full)
Check 'emergency reset after an automatic close: original file' ((Get-Ini) -ceq $script:Sample -and -not (Test-Kept))
Reset-All
Start-Auto; $script:FD.Cur = @(1920, 1080, 144)
Check 'unclean exit while on: still offered for recovery' (Test-LeftoverState)

Write-Host 'Automatic return: only after an automatic activation, not on a restart or update' -ForegroundColor Cyan
Reset-All
[void](Invoke-Activate $script:Cur $true $false @{}); $script:AutoActive = $false
Check 'manual Activate: not an automatic one' (-not (Test-AutoActivation))
Stop-AutoGameActivate $script:App.FortniteProc
Check 'manual Activate: closing the game reverts nothing' ($script:Store.state.active -and $script:FD.Cur[0] -eq 1440 -and (Test-Stretched))
[void](Invoke-Deactivate @{})
Check 'family: launcher / bootstrapper / anti-cheat count, Epic launcher does not' ((Test-FortniteFamily @('x', 'fortnitelauncher')) -and (Test-FortniteFamily @('FortniteBootstrapper')) -and (Test-FortniteFamily @('FortniteClient-Win64-Shipping_EAC_EOS')) -and -not (Test-FortniteFamily @('EpicGamesLauncher', 'explorer')))

Write-Host 'The 2 s tick (fake process list, real clock shortened)' -ForegroundColor Cyan
$keepProc = $script:App.FortniteProc; $keepNames = $script:GameIO.Names
$script:App.FortniteProc = 'FortniteClient-Win64-Shipping'
$script:GameIO.Names = { @($script:Names) }
$script:AutoRevertSettleMs = 400
function Step-Tick0([string[]]$N) { $script:Names = $N; $script:FnFake = $N -contains 'FortniteClient-Win64-Shipping'; $script:Tk = @{}; Invoke-TickPhase 0 }
function Start-TickRun { Reset-All; $script:GameWas = $null; $script:LastGameExe = ''; $script:AutoActive = $false; Reset-AutoSwitch; $script:AutoSw.Seen = $false; Step-Tick0 @('explorer') }
Start-TickRun
Step-Tick0 @('FortniteLauncher', 'FortniteClient-Win64-Shipping')
Check 'game starts: activated automatically' ($script:Store.state.active -and (Test-AutoActivation))
Step-Tick0 @('FortniteLauncher', 'FortniteClient-Win64-Shipping')   # it keeps running for a while
Step-Tick0 @('FortniteLauncher'); Start-Sleep -Milliseconds 600; Step-Tick0 @('FortniteLauncher')
Check 'game gone but the launcher stays (restart, update): still active' ($script:Store.state.active)
Step-Tick0 @('explorer')
Check 'everything closed: waits before going back' ($script:Store.state.active)
Start-Sleep -Milliseconds 600; Step-Tick0 @('explorer')
Check 'after the wait: back to normal' (-not $script:Store.state.active -and $script:FD.Cur[0] -eq 1920)
Start-TickRun
[void](Invoke-Activate $script:Cur $true $false @{}); $script:AutoActive = $false
Step-Tick0 @('FortniteClient-Win64-Shipping'); Step-Tick0 @('FortniteClient-Win64-Shipping'); Step-Tick0 @('explorer'); Start-Sleep -Milliseconds 600; Step-Tick0 @('explorer')
Check 'manual Activate then the game closes: stays active and stretched' ($script:Store.state.active -and $script:FD.Cur[0] -eq 1440)
[void](Invoke-Deactivate @{})
Start-TickRun
Step-Tick0 @('FortniteClient-Win64-Shipping')
Save-Store; Import-Store; $script:AutoActive = $false
Check 'restart of FastConfig: the automatic activation is still known' (Test-AutoActivation)
[void](Invoke-Activate $script:Cur $true $false @{})
Check 'a later Activate by hand takes over' (-not (Test-AutoActivation))
[void](Invoke-Deactivate @{})
$script:App.FortniteProc = $keepProc; $script:GameIO.Names = $keepNames; $script:AutoRevertSettleMs = 0; $script:FnFake = $false

Write-Host 'Vibrance put back' -ForegroundColor Cyan
Reset-All
$keepVib = $script:VibranceIO
$script:Vib = @{ Level = 0; Sets = 0 }
$script:VibranceIO = @{ Info = { param($Dev) @($script:Vib.Level, 0, 63) }; Set = { param($Dev, $Level) $script:Vib.Level = [int]$Level; $script:Vib.Sets++; $true }; Percent = { param($Dev) 50 }; SetPercent = { param($Dev, $Pct) $true } }
[void](Set-Vibrance 80 '\\.\DISPLAY1'); $want = $script:Vib.Level; $script:Vib.Sets = 0
Check 'vibrance in place: nothing written' ((Repair-Vibrance) -eq 0 -and $script:Vib.Sets -eq 0)
$script:Vib.Level = 0
Check 'vibrance reset by something: set again' ((Repair-Vibrance) -eq 1 -and $script:Vib.Level -eq $want)
[void](Restore-AllVibrance); $script:Vib.Sets = 0
Check 'after Back to normal: left alone' ((Repair-Vibrance) -eq 0 -and $script:Vib.Sets -eq 0)
$script:VibranceIO = $keepVib

Write-Host 'Rendering mode (its own choice)' -ForegroundColor Cyan
function Get-Rend { [string](Get-IniValue (Read-IniLines $script:App.IniPath) 'D3DRHIPreference' 'PreferredFeatureLevel') }
function Get-Choice { (Get-GameProfile 'fortnite').renderer }
$script:Blocked = $false
function Test-GameConfigBlocked { [bool]$script:Blocked }
$withRend = { param($v) $script:Sample + "[D3DRHIPreference]`r`nPreferredFeatureLevel=$v`r`n" }
function Reset-Rend([string]$Text = $script:Sample, [string]$Rend = '') {
    Reset-All; $script:Blocked = $false; $script:RendSawGame = $false; $script:RendGoneAt = $null; $script:RendWatcher = $false
    $script:Store.settings.firstRunDone = $true; $script:Store.settings.homeModules = @('gfx'); $script:Cur = New-Preset '1440x1080' $Rend; Reset-Ini $Text
}
Reset-Rend (& $withRend 'es31') 'es31'; $script:Store.settings.firstRunDone = $false
Check 'first run not over: nothing decided, nothing written' ((Get-RendererChoice) -eq '' -and $null -eq (Get-Choice))
Reset-Rend (& $withRend 'es31') 'sm6'
Check 'first time: the file says Performance, so the choice starts as Performance' ((Get-RendererChoice) -eq 'es31' -and (Get-Choice) -eq 'es31')
Reset-Rend $script:Sample 'es31'
Check 'first time: else what Activate did before (preset on Performance mode)' ((Get-RendererChoice) -eq 'es31')
Reset-Rend (& $withRend 'sm5') ''
Check 'first time: else leave as in game' ((Get-RendererChoice) -eq '' -and (Get-Choice) -eq '' -and (Sync-RendererChoice) -eq 'off' -and (Get-Rend) -eq 'sm5')
Reset-Rend $script:Sample
$r = Set-RendererChoice 'es31'
Check "not Active, preset untouched: written at once, line created ($r)" ($r -eq 'written' -and (Get-Rend) -eq 'es31' -and -not $script:Store.state.active)
Check 'no line before = DirectX 12 remembered as the original' ((Get-GameProfile 'fortnite').rendererOriginal -eq 'sm6')
Check 'the status line says what the next launch uses' ((Get-RendererStatusText) -match 'says Performance: the next launch uses it')
$script:Cur.rend = 'sm5'; $script:Cur.mGfx = $true
[void](Invoke-Activate $script:Cur $true $false @{})
Check 'Activate with a preset naming another renderer: the choice holds' ((Get-Rend) -eq 'es31' -and (Test-Stretched))
[void](Invoke-Deactivate @{})
Check 'Back to normal: quality and resolution back, rendering mode kept' ((Get-Rend) -eq 'es31' -and (Get-Key 'ResolutionSizeX') -eq '1920' -and (Get-Key 'sg.ShadowQuality') -eq '3')
[void](Invoke-Activate $script:Cur $true $false @{})
Check 'never locked while Active' ((Set-RendererChoice 'sm5') -eq 'written' -and (Get-Rend) -eq 'sm5' -and $script:Store.state.active)
[void](Invoke-Deactivate @{})
Check 'an old snapshot entry for the renderer is not restored by Back to normal' (@(Get-GfxRestoreChanges @([pscustomobject]@{ section = 'D3DRHIPreference'; key = 'PreferredFeatureLevel'; value = 'sm6' })).Count -eq 0)
$script:FnFake = $true
$r = Set-RendererChoice 'es31'
Check "game running: waits, file untouched, helper started ($r)" ($r -eq 'waiting' -and (Get-Rend) -eq 'sm5' -and $script:Store.state.pendingRenderer -eq 'es31' -and $script:Watchers -ge 1)
Check 'status while running' ((Get-RendererStatusText $true) -match 'says DirectX 11\. Performance is written when the game closes')
Save-Store; Import-Store; Initialize-GameProfiles
Check 'choice and waiting value survive a restart of FastConfig' ((Get-Choice) -eq 'es31' -and $script:Store.state.pendingRenderer -eq 'es31')
$script:FnFake = $false
Check 'game closed: written' ((Sync-RendererChoice) -eq 'written' -and (Get-Rend) -eq 'es31' -and -not $script:Store.state.PSObject.Properties['pendingRenderer'])
Reset-Ini (& $withRend 'sm6')
Check 'the game wrote another mode on exit: put back before the next launch' ((Sync-RendererChoice) -eq 'written' -and (Get-Rend) -eq 'es31')
Reset-Ini (& $withRend 'sm6'); $script:Blocked = $true
Check 'game safety: the file is not written' ((Sync-RendererChoice) -eq 'blocked' -and (Get-Rend) -eq 'sm6' -and (Set-RendererChoice 'es31') -eq 'blocked' -and (Get-Rend) -eq 'sm6')
$script:Blocked = $false

$env:TRYHARD_EPIC_INSTALLED = '1'; $keepUri = $script:GamesIO.StartUri; $script:AtLaunch = $null
$script:GamesIO.StartUri = { param($Uri) $script:AtLaunch = [string](Get-IniValue (Read-IniLines $script:App.IniPath) 'D3DRHIPreference' 'PreferredFeatureLevel') }
[void](Start-GameWithLauncher 'fortnite')
Check "Launch Fortnite: the mode is in the file before the game starts ($($script:AtLaunch))" ($script:AtLaunch -eq 'es31')
$script:GamesIO.StartUri = $keepUri

Reset-Rend (& $withRend 'sm5'); [void](Set-RendererChoice 'es31')
Reset-RendererChoice; [void](Invoke-Deactivate @{})
Check 'emergency reset: the original mode back, choice cleared' ((Get-Rend) -eq 'sm5' -and (Get-Choice) -eq '' -and (Sync-RendererChoice) -eq 'off')
Reset-Rend (& $withRend 'sm5'); [void](Set-RendererChoice 'es31')
[void](Invoke-ExitRestore -Full)
Check 'full exit restore (settings reset): the original mode back' ((Get-Rend) -eq 'sm5')
Reset-Rend (& $withRend 'sm5'); [void](Set-RendererChoice 'es31')
[void](Restore-FortniteBackup { $true })
Check '"Restore original file": not written over again' ((Get-Choice) -eq '' -and (Sync-RendererChoice) -eq 'off')

[IO.File]::WriteAllText($wini, $script:Sample, (New-Object Text.UTF8Encoding $false))
$wd = [pscustomobject]@{ version = 2; state = [pscustomobject]@{ active = $false; pendingRenderer = 'es31' }; snapshot = $null }
[IO.File]::WriteAllText($wdata, (ConvertTo-Json $wd -Depth 6), (New-Object Text.UTF8Encoding $false))
$keepEnv = $env:TRYHARD_DATA
& (Join-Path $script:Root 'src\app\RestoreWatcher.ps1') -DataFile $wdata -IniPath $wini -ProcName 'fastconfig-fake-process-never-running' -AppMutex "Local\FastConfigTest.$([guid]::NewGuid().ToString('N'))" -SettleMs 0 -MaxHours 0.005
$env:TRYHARD_DATA = $keepEnv
$wj = Get-Content -Raw -LiteralPath $wdata | ConvertFrom-Json
Check 'hidden helper (FastConfig closed): the waiting mode is written' ((Get-IniValue (Read-IniLines $wini) 'D3DRHIPreference' 'PreferredFeatureLevel') -eq 'es31' -and -not $wj.state.pendingRenderer)

Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "keep game tests: $($script:Pass) passed, $($script:Fail) failed"
exit $(if ($script:Fail) { 1 } else { 0 })
