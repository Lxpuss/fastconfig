# One test per fix of docs\REVIEW-bugs-3.md (and the still open items of REVIEW-bugs-2.md): preset references, hotkey blocklist,
# startup watcher, backup import, [ ] in the data folder, Activate memo, Games-list games, last preset, .corrupt, nothing to apply.
# Fake display / startup entry / key file / Fortnite ini, a temporary data folder with [ ] in its name, no window, no process started.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -STA -File tests\ReviewFixTests.ps1      (exit code 0 = all passed)
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'   # English UI text in this test process (docs\I18N-PLAN.md)
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { Write-Host 'Run with -STA'; exit 2 }
$data = Join-Path ([IO.Path]::GetTempPath()) ('fastconfig-review [1] ' + [guid]::NewGuid().ToString('N').Substring(0, 8))
[void](New-Item -ItemType Directory -Force -Path $data)
$env:TRYHARD_DATA = $data
$env:TRYHARD_KEYS_FILE = Join-Path $data 'fake-keys\ClientSettings.Sav'
$script:Root = Split-Path $PSScriptRoot -Parent
foreach ($f in 'Paths', 'Logger', 'Profile', 'Overlays', 'Decor', 'NowPlaying', 'MicState', 'NetDiag', 'Startup', 'Storage', 'NetChoice', 'Games', 'Modules', 'IniFile', 'FortniteRestore', 'ScreenMode', 'TryhardService', 'CrossLib', 'Macros', 'Performance', 'Optimize', 'Boost', 'BoostModules', 'SplitModules', 'Session', 'GameProfiles', 'History', 'Recovery', 'PadDrift', 'DriftFix', 'ExtraTools', 'Backup', 'Rainbow') {
    $p = Join-Path $script:Root "src\core\$f.ps1"; if (-not (Test-Path -LiteralPath $p)) { $p = Join-Path $script:Root "src\v2\core\$f.ps1" }; . $p
}
$script:App.IniPath = Join-Path $data 'fake-fortnite\GameUserSettings.ini'
$script:App.FortniteProc = 'fastconfig-fake-process-never-running'
[void](New-Item -ItemType Directory -Force -Path (Split-Path $script:App.IniPath))
$iniText = "[/Script/FortniteGame.FortGameUserSettings]`r`nbUseVSync=False`r`nbMotionBlur=True`r`nResolutionSizeX=1920`r`nResolutionSizeY=1080`r`nFullscreenMode=0`r`n`r`n[ScalabilityGroups]`r`nsg.ViewDistanceQuality=3`r`nsg.ShadowQuality=3`r`n"
[IO.File]::WriteAllText($script:App.IniPath, $iniText, (New-Object Text.UTF8Encoding $false))
. (Join-Path $script:Root 'src\native\Loader.ps1')
Import-Native
Import-Store
foreach ($f in 'Product', 'NetPage', 'UiKit', 'Actions', 'Hotkeys', 'StartupSettings', 'LaunchPage') { . (Join-Path $script:Root "src\app\$f.ps1") }
$script:Headless = $true

$script:FD = @{ Cur = @(1920, 1080, 144); Gamma = 0 }
$script:DisplayIO = @{
    Monitors = { @([pscustomobject]@{ Name = '\\.\DISPLAY1'; Primary = $true; Label = 'Fake monitor' }) }
    Modes    = { param($Dev) foreach ($m in @(@(1920, 1080, 144), @(1440, 1080, 144), @(1280, 960, 60))) { [pscustomobject]@{ W = $m[0]; H = $m[1]; Hz = $m[2] } } }
    Current  = { param($Dev) $script:FD.Cur }
    Native   = { param($Dev) @(1920, 1080, 144) }
    Set      = { param($Dev, $W, $H, $Hz, $Fo) $script:FD.Cur = @($W, $H, $(if ($Hz) { $Hz } else { 144 })); 0 }
    Restore  = { param($Dev) $script:FD.Cur = @(1920, 1080, 144); 0 }
    Gamma    = { param($Dev, $Bri, $Con, $Gam) $true }
    GammaDistance = { param($Dev) 0 }
}
$script:SysIO.Current = { $script:FD.Cur }
$script:SysIO.Native = { @(1920, 1080, 144) }
$script:SysIO.RestoreRes = { [void](& $script:DisplayIO.Restore '') }
$script:Reg = @{}; $script:Watch = New-Object Collections.Generic.List[string]
$script:StartupIO = @{
    GetRun = { param($Name) [string]$script:Reg[$Name] }; SetRun = { param($Name, $Value) $script:Reg[$Name] = $Value }; RemoveRun = { param($Name) $script:Reg.Remove($Name) }
    FolderDir = { Join-Path $data 'startup-folder' }; WriteLnk = { param($a, $b, $c, $d) }; ReadLnk = { param($a) $null }; Procs = { @() }
    StopWatcher = { $script:Watch.Add('stop') }; StartWatcher = { param($C) $script:Watch.Add('start ' + $C.Args) }
}
$script:Toasts = New-Object Collections.Generic.List[string]
function Show-Toast([string]$Text, [int]$Kind = 0) { $script:Toasts.Add($Text) }
function Update-Ui { }
function Sync-UiFromProfile { }
function Refresh-PresetList { }
function Test-FortniteRunning { $false }
function Start-RestoreWatcher { $true }
$script:GameSettleMs = 0; $script:AutoRevertSettleMs = 0

$script:Pass = 0; $script:Fail = 0
function T([string]$Name, $Cond) { if ($Cond) { $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor Green } else { $script:Fail++; Write-Host "  FAIL $Name" -ForegroundColor Red } }
function Reset-RfStore {
    Remove-Item -LiteralPath $script:App.DataFile -Force -ErrorAction SilentlyContinue
    Import-Store
    Initialize-ProductSettings
    Initialize-GameProfiles
    foreach ($n in 'Alpha', 'Beta') { Save-Preset (New-Profile -Name $n -Res '1440x1080' -MScreen $true -MGfx $true) }
    Initialize-ReorgSettings
    $script:Cur = ConvertTo-Profile (@(Get-Presets)[0])
    $script:Cur.mScreen = $true; $script:Cur.mStretch = $true; $script:Cur.mGfx = $true
    $script:Store.working = $script:Cur
}

try {
    T '[ ] folder: native code compiled and cached there' ([bool]('Display' -as [type]) -and @(Get-ChildItem -LiteralPath $script:App.BinDir -Filter 'Tryhard.*.dll').Count -eq 1)
    Write-Log INFO 'bracket folder line'
    T '[ ] folder: the log is written and rotates' ((Get-Content -LiteralPath $script:App.LogFile -Raw) -match 'bracket folder line')
    Reset-RfStore
    Save-Store; Import-Store
    T '[ ] folder: data.json saved and read back' (@(Get-Presets | Where-Object { $_.name -eq 'Alpha' }).Count -eq 1)

    # ---- preset rename / delete ----
    Reset-RfStore
    [void](Add-Game 'cs2.exe' 'Alpha')
    $fn = Get-GameProfile 'fortnite'; $fn.preset = 'Alpha'
    $script:Store.settings.lastPreset = 'Alpha'; $script:Store.settings.launchWith = [pscustomobject]@{ game = 'fortnite'; preset = 'Alpha' }
    [void](Update-PresetRefs 'Alpha' 'Gamma')
    T 'rename: game profile, Games list, lastPreset and launchWith follow' ($fn.preset -eq 'Gamma' -and (Find-Game 'cs2').preset -eq 'Gamma' -and $script:Store.settings.lastPreset -eq 'Gamma' -and $script:Store.settings.launchWith.preset -eq 'Gamma')
    [void](Update-PresetRefs 'Gamma' 'Alpha')
    [void](Remove-Preset 'Alpha')
    T 'delete: every reference cleared' ($fn.preset -eq '' -and (Find-Game 'cs2').preset -eq '' -and $script:Store.settings.lastPreset -eq '' -and $script:Store.settings.launchWith.preset -eq '')
    $pe = Get-Content -LiteralPath (Join-Path $script:Root 'src\app\PresetEditorPage.ps1') -Raw
    T 'rename of a non-selected preset (editor) updates references' ($pe -match 'Update-PresetRefs \$n \$new')
    foreach ($n in @(Get-Presets | ForEach-Object { $_.name } | Select-Object -Skip 1)) { [void](Remove-Preset $n) }
    $last = @(Get-Presets)[0].name
    T 'delete: the last preset is never removed' (-not (Remove-Preset $last) -and @(Get-Presets).Count -eq 1)

    # ---- hotkeys ----
    Reset-RfStore
    $bad = 'Alt + F4', 'Ctrl + C', 'Ctrl + V', 'Ctrl + Z', 'Win + L', 'Win + D', 'Shift + Win + S', 'Home', 'End', 'Shift + End', 'Insert', 'PageUp', 'Shift + A', 'Ctrl + F4'
    T 'hotkeys: system / editing combos are refused' (@($bad | Where-Object { ConvertTo-BindingSpec $_ }).Count -eq 0)
    $good = 'F1', 'Ctrl + Alt + T', 'Ctrl + Shift + C', 'Alt + F5', 'Ctrl + Home', 'Alt + X', 'Ctrl + Win + K'
    T 'hotkeys: ordinary combos still work' (@($good | Where-Object { ConvertTo-BindingSpec $_ }).Count -eq $good.Count)
    Set-HotkeyBinding 'tryhard' 'Ctrl + Alt + 7'; Set-HotkeyBinding 'tryhard' 'Ctrl + C'
    T 'hotkeys: a blocked combo changes nothing' ((Get-HotkeyBinding 'tryhard') -eq 'Ctrl + Alt + 7')
    Set-HotkeyBinding 'session' 'Ctrl + Alt + 7'
    T 'hotkeys: a duplicate is rejected' ((Get-HotkeyBinding 'session') -eq '' -and (Get-HotkeyBinding 'tryhard') -eq 'Ctrl + Alt + 7')
    $clean = ConvertTo-BackupSettings ([pscustomobject]@{ hotkey = 'Alt + F4'; hotkeyEnabled = $true; quickMenu = $true; quickMenuKey = 'F6'
            hotkeys = [pscustomobject]@{ tryhard = 'F6'; session = 'F7'; perf = 'F7'; crosshair = 'Win + L' } })
    T 'backup: blocked combos dropped, duplicates emptied' (-not $clean.Contains('hotkey') -and $clean['quickMenuKey'] -eq 'F6' -and $clean['hotkeys'].tryhard -eq '' -and $clean['hotkeys'].session -eq 'F7' -and $clean['hotkeys'].perf -eq '' -and $clean['hotkeys'].crosshair -eq '')

    # ---- startup watcher ----
    Reset-RfStore
    $script:Watch.Clear(); [void](Set-StartupOptions @{ startMode = 'game' })
    T 'watcher: game mode starts it at once' (@($script:Watch | Where-Object { $_ -like 'start *StartupWatcher.ps1*' }).Count -eq 1)
    $script:Watch.Clear(); [void](Set-StartupOptions @{ startMode = 'off' })
    T 'watcher: mode off stops it' (($script:Watch -join ',') -eq 'stop')
    [void](Set-StartupOptions @{ startMode = 'game' }); $script:Watch.Clear(); [void](Sync-StartupEntry)
    T 'watcher: app start with an unchanged entry still (re)starts it' (@($script:Watch | Where-Object { $_ -like 'start *' }).Count -eq 1)
    $script:Watch.Clear(); Set-StartupEntry $false
    T 'watcher: uninstall path stops it and leaves no entry' ($script:Watch -contains 'stop' -and $script:Reg.Count -eq 0)
    T 'watcher: only a -File ...\src\app\StartupWatcher.ps1 command line is it' ((Test-StartupWatcherLine 'powershell.exe -NoProfile -File "C:\x [1]\src\app\StartupWatcher.ps1" -Root "C:\x [1]"') -and -not (Test-StartupWatcherLine 'powershell.exe -Command "notepad src\app\StartupWatcher.ps1"'))
    $sw = Get-Content -LiteralPath (Join-Path $script:Root 'src\app\StartupWatcher.ps1') -Raw
    T 'watcher: one at a time (mutex), uninstaller stops it' ($sw -match 'TryhardSwitch\.StartupWatcher' -and (Get-Content -LiteralPath (Join-Path $script:Root 'installer\Setup.cs') -Raw) -match 'Sys\.StopWatcher\(installDir\)')

    # ---- backup import ----
    Reset-RfStore
    $file = Join-Path $data 'bad.fcbackup'
    $o = [ordered]@{ format = 'fastconfig-backup'; version = 1
        presets = @([ordered]@{ name = "Tab`tName"; res = '1440x1080'; bri = 1e99; con = 'zzz'; hz = -1e99 }, [ordered]@{ name = 'Fine' })
        settings = [ordered]@{ launchDelay = 99999; accent = @(1, 2) }
        crossLibrary = 12345; padTune = 'x' }
    [IO.File]::WriteAllText($file, (ConvertTo-Json $o -Depth 6))
    $r = Read-AppBackup $file
    T 'backup: bad values are clamped or skipped, the file is read' ($r.Ok -and @($r.Backup.Presets).Count -eq 2 -and $r.Backup.Settings['launchDelay'] -eq 30)
    T 'preset names lose control characters' (@($r.Backup.Presets)[0].name -eq 'Tab Name')
    T 'Limit-Int clamps huge numbers instead of failing' ((Limit-Int 1e99 0 10 5) -eq 10 -and (Limit-Int -1e99 0 10 5) -eq 0 -and (Limit-Int ([double]::NaN) 0 10 5) -eq 5)
    $p = Get-GameProfile 'fortnite'; $p.launchAfter = $true; $p.launchDelay = 12; $p.autoRevert = $false; $p.preset = 'Alpha'
    $bk = Join-Path $data 'games.fcbackup'; [void](Export-AppBackup $bk -NoKeys)
    $p.launchAfter = $false; $p.launchDelay = 0; $p.autoRevert = $true
    $r = Read-AppBackup $bk; [void](Import-AppBackup $r.Backup 'replace'); $p = Get-GameProfile 'fortnite'
    T 'backup: per-game options travel and come back' ($p.launchAfter -eq $true -and $p.launchDelay -eq 12 -and $p.autoRevert -eq $false)
    $p.preset = 'Beta'; $r.Backup.Presets = @(@($r.Backup.Presets) | Where-Object { $_.name -ne 'Beta' }); [void](Import-AppBackup $r.Backup 'replace')
    T 'backup replace: no game keeps a preset that is gone' ((Get-GameProfile 'fortnite').preset -eq '')

    # ---- Games-list games ----
    Reset-RfStore
    [void](Add-Game 'valo.exe' '')
    $gp = Find-GameProfile 'exe:valo'
    T 'Add-Game: the game gets its own profile, outside the 4-games cap' ($gp -and $gp.listOnly -and $gp.autoActivate -eq $true -and (Get-GameIdForExe 'valo') -eq 'exe:valo')
    Save-Store; Import-Store; Initialize-GameProfiles
    T 'Add-Game: the profile survives a reload' ([bool](Find-GameProfile 'exe:valo'))
    $script:Cur = ConvertTo-Profile (@(Get-Presets | Where-Object { $_.name -eq 'Alpha' })[0]); $script:Cur.mScreen = $true; $script:Cur.mStretch = $true; $script:Cur.mGfx = $true; $script:Store.working = $script:Cur
    $before = [IO.File]::ReadAllText($script:App.IniPath)
    Start-AutoGameActivate (Find-Game 'valo')
    T 'Games-list game: screen applied, Fortnite settings never written' ($script:Store.state.active -and $script:FD.Cur[0] -eq 1440 -and [IO.File]::ReadAllText($script:App.IniPath) -ceq $before)
    Stop-AutoGameActivate 'valo'
    T 'Games-list game: closing it goes back to normal' (-not $script:Store.state.active -and $script:FD.Cur[0] -eq 1920)
    [void](Remove-Game 'valo')
    T 'Remove-Game: its profile goes too' (-not (Find-GameProfile 'exe:valo'))

    # ---- nothing to apply ----
    Reset-RfStore
    foreach ($f in 'mScreen', 'mStretch', 'mColors', 'mGfx', 'mCross', 'mOver', 'mBoost') { $script:Cur.$f = $false }
    [void](Set-GameSetting 'fortnite' 'withModules' @()); (Get-GameProfile 'fortnite').modules = @(); $script:Store.settings.activateModules = @()
    $script:Toasts.Clear(); Invoke-UiActivate -Quiet
    T 'Activate with every part off: stays Normal and says so' (-not $script:Store.state.active -and $script:TryhardNothing -and ($script:Toasts -join ' ') -match 'Nothing to apply')

    # ---- Activate memo ----
    Reset-RfStore
    $script:Cur.mCross = $true
    Set-ModProp (Get-ModuleMemo) 'activated' @('crosshair'); $script:Store.state.active = $true
    $script:Cur.mScreen = $false; $script:Cur.mGfx = $false; $script:Store.snapshot = $null
    [void](Repair-ActiveState $script:Cur)
    T 'startup state repair: memo cleared, what it switched on goes off' (-not $script:Store.state.active -and @(Get-ModuleMemoList 'activated').Count -eq 0 -and -not $script:Cur.mCross)
    $boot = Get-Content -LiteralPath (Join-Path $script:Root 'TryhardSwitch.ps1') -Raw
    T '-Reset clears the memo too' ($boot -match '(?s)if \(\$Reset\) \{.*?Clear-ActivateMemo.*?MessageBox')
    $act = Get-Content -LiteralPath (Join-Path $script:Root 'src\app\Actions.ps1') -Raw
    T 'quit "Back to normal" restores quick-menu colours; a running PC scan is stopped' ($act -match '(?s)function Invoke-UiQuit.*?Restore-QuickColours.*?Invoke-Deactivate' -and $act -match '(?s)function Invoke-UiQuit.*?PcScanTimer')

    # ---- smaller ones ----
    Reset-RfStore
    [IO.File]::WriteAllText($script:App.DataFile, '{ broken'); Import-Store
    [IO.File]::WriteAllText($script:App.DataFile, '{ broken again'); Import-Store
    $c = @(Get-ChildItem -LiteralPath $data -Filter 'data.json.corrupt*')
    T '.corrupt: an earlier damaged copy is kept' ($c.Count -eq 2 -and @($c | Where-Object { (Get-Content -LiteralPath $_.FullName -Raw) -eq '{ broken' }).Count -eq 1)

    Reset-RfStore
    foreach ($id in @(Get-SelectedGameIds)) { [void](Set-GameSetting $id 'autoActivate' $false) }
    Repair-AutoDetectChoice
    T 'Auto-activate switched on: games all switched off come back on' (@(Get-SelectedGameIds | Where-Object { -not (Get-GameSetting $_ 'autoActivate') }).Count -eq 0)

    $s = $script:Store.settings; $s.stretch = $true
    $bars = ConvertTo-Profile (@(Get-Presets)[0]); $bars.stretchMode = 'bars'
    T "stretch / black bars: the preset's own choice is used" ((Get-Command Get-PresetStretch -ErrorAction SilentlyContinue) -and -not (Test-PresetStretchFill $bars))

    T 'playtime: the active game has a name' ((Get-ActiveGameName) -eq 'Fortnite')

    $script:Pumped = 0; $old = $script:UiPump; $script:UiPump = { $script:Pumped++ }
    $script:Busy = $true; Wait-AccountMs 100; $script:Busy = $false
    T 'long waits let the window paint while an activation runs' ($script:Pumped -ge 1)
    $script:UiPump = $old

    $keys = $env:TRYHARD_KEYS_FILE; [void](New-Item -ItemType Directory -Force -Path (Split-Path $keys))
    $gvas = New-Object byte[] 2048; [Text.Encoding]::ASCII.GetBytes('GVAS').CopyTo($gvas, 0)
    [IO.File]::WriteAllBytes($keys, $gvas)
    $mz = New-Object byte[] 2048; [Text.Encoding]::ASCII.GetBytes('MZ').CopyTo($mz, 0)
    $noise = New-Object byte[] 2048; for ($i = 0; $i -lt 2048; $i++) { $noise[$i] = 7 }
    T 'key presets: a program, an empty block or another format is refused' (-not (Test-KeyFileBytes $mz $keys) -and -not (Test-KeyFileBytes (New-Object byte[] 2048) $keys) -and -not (Test-KeyFileBytes $noise $keys) -and (Test-KeyFileBytes $gvas $keys) -and (Test-KeyFileBytes $noise ''))

    $script:FD.Cur = @(1920, 1080, 144)
    Write-ScreenRecovery @([pscustomobject]@{ device = ''; w = 1920; h = 1080; hz = 144 })
    $script:FD.Cur = @(1440, 1080, 144); Set-ScreenRecoveryApplied ''
    Remove-UserChangedScreenRecovery
    T 'screen recovery: our own leftover mode is still restored' (@(Read-ScreenRecovery).Count -eq 1)
    $script:FD.Cur = @(1280, 960, 60); Remove-UserChangedScreenRecovery
    T 'screen recovery: a resolution the user picked since is left alone' (@(Read-ScreenRecovery).Count -eq 0)
    $script:FD.Cur = @(1920, 1080, 144)

    $mw = Get-Content -LiteralPath (Join-Path $script:Root 'src\app\MainWindow.ps1') -Raw
    T 'menu editor is closed when another page opens' ($mw -match '(?s)function Show-Page.*?Close-MenuEditor')
} catch {
    $script:Fail++
    Write-Host "  FAIL exception: $($_.Exception.Message)  @ $($_.InvocationInfo.ScriptLineNumber) $($_.InvocationInfo.ScriptName)" -ForegroundColor Red
}

Remove-Item -LiteralPath $data -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "review fix tests: $script:Pass passed, $script:Fail failed"
exit $(if ($script:Fail) { 1 } else { 0 })
