# Fortnite follows the stretched screen, starting from a windowed 1920x1080 settings file (user report: picture cut off
# on the right at 1440x1080). Fake display, fake settings file, fake game process: nothing real is read or written.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File tests\FortniteScreenTests.ps1   (exit code 0 = all passed)
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'
$script:Root = Split-Path $PSScriptRoot -Parent
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('tryhard-fnscreen-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $tmp | Out-Null
$env:TRYHARD_DATA = Join-Path $tmp 'data'
New-Item -ItemType Directory -Force $env:TRYHARD_DATA | Out-Null
foreach ($f in 'Paths', 'Logger', 'Profile', 'Overlays', 'Decor', 'NowPlaying', 'Macros', 'Storage', 'NetChoice', 'IniFile', 'FortniteRestore', 'ScreenMode', 'TryhardService') { $p = Join-Path $script:Root "src\core\$f.ps1"; if (-not (Test-Path -LiteralPath $p)) { $p = Join-Path $script:Root "src\v2\core\$f.ps1" }; . $p }
$script:App.IniPath = Join-Path $tmp 'GameUserSettings.ini'
$script:App.FortniteProc = 'QaNoSuchFortniteProcess'
$script:NoRestoreWatcher = $true
$script:GameSettleMs = 0
$script:FnFake = $false
function Test-FortniteRunning { return $script:FnFake }
$script:GameWindowProbe = { 'exclusive' }   # the running game's window kind (fake); the borderless cases below switch it
$sec = '[/Script/FortniteGame.FortGameUserSettings]'
$ini = (@($sec, 'FullscreenMode=2', 'LastConfirmedFullscreenMode=2', 'PreferredFullscreenMode=1',
        'ResolutionSizeX=1920', 'ResolutionSizeY=1080', 'LastUserConfirmedResolutionSizeX=1920', 'LastUserConfirmedResolutionSizeY=1080',
        'DesiredScreenWidth=1777776', 'DesiredScreenHeight=1080', 'LastUserConfirmedDesiredScreenWidth=1777776', 'LastUserConfirmedDesiredScreenHeight=1080',
        'FrameRateLimit=0.000000', 'bUseVSync=False', '[ScalabilityGroups]', 'sg.ResolutionQuality=100.000000', 'sg.ShadowQuality=3') -join "`r`n") + "`r`n"
function Reset-Ini { [IO.File]::WriteAllText($script:App.IniPath, $ini, (New-Object Text.UTF8Encoding $false)) }
function Get-Ini([string]$Key) { Get-IniAnyValue (Read-IniLines $script:App.IniPath) $Key }
function Test-IniAt([int]$W, [int]$H, [string]$Mode) {
    foreach ($k in 'ResolutionSizeX', 'LastUserConfirmedResolutionSizeX', 'DesiredScreenWidth', 'LastUserConfirmedDesiredScreenWidth') { if ((Get-Ini $k) -ne "$W") { return $false } }
    foreach ($k in 'ResolutionSizeY', 'LastUserConfirmedResolutionSizeY', 'DesiredScreenHeight', 'LastUserConfirmedDesiredScreenHeight') { if ((Get-Ini $k) -ne "$H") { return $false } }
    return ((Get-Ini 'FullscreenMode') -eq $Mode -and (Get-Ini 'LastConfirmedFullscreenMode') -eq $Mode)
}
function Test-IniOriginal { return ([IO.File]::ReadAllText($script:App.IniPath) -eq $ini) }
$script:Pass = 0; $script:Fail = 0
function T([string]$Name, $Cond) { if ($Cond) { $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor Green } else { $script:Fail++; Write-Host "  FAIL $Name" -ForegroundColor Red } }

$script:FD = @{ Cur = @(1920, 1080, 144) }
$script:DisplayIO = @{
    Monitors = { @([pscustomobject]@{ Name = '\.\DISPLAY1'; Primary = $true; Label = 'Fake' }) }
    Modes    = { param($Dev) foreach ($m in @(@(1920, 1080, 144), @(1440, 1080, 60), @(1280, 960, 60))) { [pscustomobject]@{ W = $m[0]; H = $m[1]; Hz = $m[2] } } }
    Current  = { param($Dev) $script:FD.Cur }
    Native   = { param($Dev) @(1920, 1080, 144) }
    Set      = { param($Dev, $W, $H, $Hz, $Fo) $script:FD.Cur = @($W, $H, 60); 0 }
    Restore  = { param($Dev) $script:FD.Cur = @(1920, 1080, 144); 0 }
    Gamma    = { param($Dev, $Bri, $Con, $Gam) $true }
    GammaDistance = { param($Dev) 0 }
}
$x = [string][char]0x00D7
$stretch = New-Profile -Name 'Tryhard' -Res '1440x1080' -MGfx $false

# game closed, Graphics part off
$script:Store = New-DefaultStore; Reset-Ini
$r = Invoke-Activate $stretch $true $false @{}
T 'closed, graphics off: Fortnite opens at 1440x1080, windowed fullscreen' ($r.Ok -and (Test-IniAt 1440 1080 '1'))
T 'closed: nothing to tell the player, nothing waiting' (-not $r.GameScreenHint -and -not (Get-PendingGfx))
[void](Invoke-Deactivate @{})
T 'back to normal: the settings file is exactly as before' (Test-IniOriginal)

# game running: untouched, plain words, written once it closed
$script:Store = New-DefaultStore; Reset-Ini; $script:FnFake = $true
$r = Invoke-Activate $stretch $true $false @{}
T 'running: the file is not touched' (Test-IniOriginal)
T 'running: says to close Fortnite' ($r.GameScreenHint -eq "Close Fortnite to use 1440${x}1080: it is in exclusive fullscreen and keeps its own size until it restarts. To avoid this, set Windowed Fullscreen in Fortnite video settings once.")
T 'running: kept in the state' ([string](Get-PendingGfx).res -eq '1440x1080')
$loaded = ConvertFrom-StoreText ([IO.File]::ReadAllText($script:App.DataFile))
T 'running: the waiting values are on disk and survive a restart' (@($loaded.state.pendingGfx.changes).Count -ge 10 -and [string]$loaded.state.pendingGfx.res -eq '1440x1080')
T 'running: nothing happens while it runs' ($null -eq (Resolve-LeftoverGfx) -and (Test-IniOriginal))
Reset-Ini; $script:FnFake = $false   # the game rewrote its file with its own values and closed
$m = Resolve-LeftoverGfx
T 'closed: written now, with a message' ((Test-IniAt 1440 1080 '1') -and $m -eq "Fortnite will open at 1440${x}1080." -and -not (Get-PendingGfx))
[void](Invoke-Deactivate @{})
T 'back to normal after a deferred write: original file' (Test-IniOriginal)

# running + Back to normal before it closed: nothing of the stretch is written
$script:Store = New-DefaultStore; Reset-Ini; $script:FnFake = $true
[void](Invoke-Activate $stretch $true $false @{})
[void](Invoke-Deactivate @{})
$script:FnFake = $false; [void](Resolve-LeftoverGfx)
T 'back to normal while running: the waiting size is dropped' (-not (Get-PendingGfx) -and (Test-IniOriginal))

# FastConfig closed while the game runs: the hidden helper writes the file
$script:Store = New-DefaultStore; Reset-Ini; $script:FnFake = $true
[void](Invoke-Activate $stretch $true $false @{})
$w = Join-Path $script:Root 'src\app\RestoreWatcher.ps1'
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $w -DataFile $script:App.DataFile -IniPath $script:App.IniPath -ProcName 'QaNoSuchFortniteProcess' -AppMutex "Local\QaNoSuchApp.$PID" -SettleMs 50 -MaxHours 0.01 | Out-Null
$after = ConvertFrom-StoreText ([IO.File]::ReadAllText($script:App.DataFile))
T 'FastConfig closed: the helper writes 1440x1080 once the game is gone' ((Test-IniAt 1440 1080 '1') -and -not $after.state.PSObject.Properties['pendingGfx'])
$script:Store = $after; $script:FnFake = $false
[void](Invoke-Deactivate @{})
T 'then back to normal: original file' (Test-IniOriginal)

# preset change and the screen-only path (hotkey, "when the game starts", Start with Windows)
$script:Store = New-DefaultStore; Reset-Ini
[void](Invoke-Activate $stretch $true $false @{})
[void](Switch-ActivePreset (New-Profile -Name 'B' -Res '1280x960' -MGfx $false) $true $false @{})
T 'preset change: the game follows the new size' (Test-IniAt 1280 960 '1')
[void](Switch-ActivePreset (New-Profile -Name 'C' -Res '' -MGfx $false) $true $false @{})
T 'preset without stretch: the original in-game resolution is back' ((Get-Ini 'ResolutionSizeX') -eq '1920' -and (Get-Ini 'DesiredScreenWidth') -eq '1777776')
[void](Invoke-Deactivate @{})
Reset-Ini; $script:Store = New-DefaultStore
[void](Invoke-ScreenActivate $stretch $true @{})
T 'screen-only activate also sets the game' (Test-IniAt 1440 1080 '1')
[void](Invoke-Deactivate @{})

# Graphics part on, game open and left open: the preset's graphics wait too
$script:Store = New-DefaultStore; Reset-Ini; $script:FnFake = $true
$g = New-Profile -Name 'G' -Res '1440x1080' -MGfx $true; $g.gq = 0; $g.gShadow = 0
$r = Invoke-Activate $g $true $false @{ ConfirmRestart = { $false } }
T 'graphics on, game left open: close-Fortnite sentence' ($r.RestartNeeded -and $r.GameScreenHint -like 'Close Fortnite*')
$loaded = ConvertFrom-StoreText ([IO.File]::ReadAllText($script:App.DataFile))
T 'graphics on: the quality values wait on disk too' (@($loaded.state.pendingGfx.changes | Where-Object { $_.key -eq 'sg.ShadowQuality' }).Count -eq 1)
$script:Store = $loaded; $script:PendingApply = $null; Reset-Ini; $script:FnFake = $false   # FastConfig restarted meanwhile
[void](Resolve-LeftoverGfx)
T 'after a restart of FastConfig: resolution and quality written' ((Test-IniAt 1440 1080 '1') -and (Get-Ini 'sg.ShadowQuality') -eq '0')
[void](Invoke-Deactivate @{})

# Exclusive fullscreen (user report: mode 0 left at 1440x1080, every click on the game switched the display)
function Set-IniText([string]$Text) { [IO.File]::WriteAllText($script:App.IniPath, $Text, (New-Object Text.UTF8Encoding $false)) }
$excl = $ini.Replace("`r`nFullscreenMode=2", "`r`nFullscreenMode=0").Replace('LastConfirmedFullscreenMode=2', 'LastConfirmedFullscreenMode=0').Replace('PreferredFullscreenMode=1', 'PreferredFullscreenMode=0')
$broken = $excl.Replace('ResolutionSizeX=1920', 'ResolutionSizeX=1280').Replace('ResolutionSizeY=1080', 'ResolutionSizeY=720')
$script:Store = New-DefaultStore; Set-IniText $excl; $script:FnFake = $false
[void](Invoke-Activate $stretch $true $false @{})
T 'file in exclusive fullscreen: the stretched size is written with mode 1' ((Test-IniAt 1440 1080 '1') -and (Get-Ini 'PreferredFullscreenMode') -eq '1')
[void](Invoke-Deactivate @{})
T 'back to normal: the original mode and size (exclusive at the desktop size is fine)' ([IO.File]::ReadAllText($script:App.IniPath) -eq $excl)
foreach ($gfx in $false, $true) {
    $script:Store = New-DefaultStore; Reset-Ini
    $f = New-Profile -Name 'F' -Res '1440x1080' -MGfx $gfx; $f.wmode = 'full'
    [void](Invoke-Activate $f $true $false @{})
    T "preset set to Fullscreen, graphics $gfx : mode 1 at the stretched size" (Test-IniAt 1440 1080 '1')
    [void](Invoke-Deactivate @{})
}
function Test-BrokenRepaired { return ((Get-Ini 'FullscreenMode') -eq '1' -and (Get-Ini 'LastConfirmedFullscreenMode') -eq '1' -and (Get-Ini 'PreferredFullscreenMode') -eq '1' -and (Get-Ini 'ResolutionSizeX') -eq '1280' -and (Get-Ini 'ResolutionSizeY') -eq '720') }
$script:Store = New-DefaultStore; Set-IniText $broken
[void](Invoke-Activate $stretch $true $false @{})
[void](Invoke-Deactivate @{})
T 'original = exclusive at another size than the desktop: back to normal uses mode 1' (Test-BrokenRepaired)
$script:Store = New-DefaultStore; Set-IniText $broken
[void](Invoke-Activate $stretch $true $false @{})
[void](Switch-ActivePreset (New-Profile -Name 'N' -Res '' -MGfx $false) $true $false @{})
T 'same on a switch to a preset without stretch' (Test-BrokenRepaired)
[void](Invoke-Deactivate @{})
$script:Store = New-DefaultStore; Set-IniText $broken
[void](Invoke-Activate $stretch $true $false @{})
$script:FnFake = $true; [void](Invoke-Deactivate @{})
& powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File $w -DataFile $script:App.DataFile -IniPath $script:App.IniPath -ProcName 'QaNoSuchFortniteProcess' -AppMutex "Local\QaNoSuchApp.$PID" -SettleMs 50 -MaxHours 0.01 | Out-Null
T 'same when the hidden helper restores after the game closed' (Test-BrokenRepaired)
$script:FnFake = $false

# ---- Live toggle of the stretch switch while Tryhard is on (Home row, quick menu row: Switch-ActivePreset), colours stay on ----
function New-LiveProfile([bool]$Stretch) {
    $p = New-Profile -Name 'L' -Res '1440x1080' -MGfx $false -Con 115
    $p.mStretch = $Stretch; $p.mColors = $true; $p.mScreen = $true
    return $p
}
function Switch-Live([bool]$Stretch) { return (Switch-ActivePreset (New-LiveProfile $Stretch) $true $false @{ ConfirmRestart = { $false } }) }
function Get-StoreSnapCount { @($script:Store.snapshot).Count }
$bakPath = { Get-BackupFilePath $script:App.IniPath }
Remove-Item -LiteralPath (& $bakPath) -Force -ErrorAction SilentlyContinue
$script:Store = New-DefaultStore; Reset-Ini; $script:FnFake = $false; $script:FD.Cur = @(1920, 1080, 144)
[void](Invoke-Activate (New-LiveProfile $false) $true $false @{})
T 'live: Active without stretch leaves the game file alone, no backup' ((Test-IniOriginal) -and -not (Test-Path -LiteralPath (& $bakPath)) -and $script:FD.Cur[0] -eq 1920)
$r = Switch-Live $true
T 'live ON: screen stretched and the game file written (resolution + window mode)' ($r.Ok -and $script:FD.Cur[0] -eq 1440 -and (Test-IniAt 1440 1080 '1'))
T 'live ON: nothing to wait for' (-not $r.GameScreenHint -and -not (Get-PendingGfx))
T 'live ON: one-time backup of the original file' ((Test-Path -LiteralPath (& $bakPath)) -and [IO.File]::ReadAllText((& $bakPath)) -eq $ini)
$n0 = Get-StoreSnapCount
$r = Switch-Live $false
T 'live OFF: screen back and the game file back (resolution AND window mode)' ($r.Ok -and $script:FD.Cur[0] -eq 1920 -and (Test-IniOriginal))
T 'live OFF: still Active, nothing waiting' ($script:Store.state.active -and -not (Get-PendingGfx))
foreach ($i in 1..3) { [void](Switch-Live $true); [void](Switch-Live $false) }
T 'repeated toggling: original again, backup untouched, snapshot not growing' ((Test-IniOriginal) -and [IO.File]::ReadAllText((& $bakPath)) -eq $ini -and (Get-StoreSnapCount) -eq $n0)
[void](Switch-Live $true); [void](Switch-Live $true)
T 'ON twice: same result, no extra change' ((Test-IniAt 1440 1080 '1') -and $script:FD.Cur[0] -eq 1440 -and (Get-StoreSnapCount) -eq $n0)
[void](Switch-Live $false); [void](Switch-Live $false)
T 'OFF twice: original' ((Test-IniOriginal) -and $script:FD.Cur[0] -eq 1920)
[void](Switch-Live $true)
[void](Invoke-Deactivate @{})
T 'live ON then Back to normal: original file and screen' ((Test-IniOriginal) -and $script:FD.Cur[0] -eq 1920 -and -not $script:Store.snapshot)

# the player changed the game file meanwhile (window mode / size in the game's own menu): not overwritten by OFF
$script:Store = New-DefaultStore; Reset-Ini; $script:FD.Cur = @(1920, 1080, 144)
[void](Invoke-Activate (New-LiveProfile $true) $true $false @{})
$l = Read-IniLines $script:App.IniPath; Set-IniAnywhere $l 'ResolutionSizeX' '1600'; Set-IniAnywhere $l 'FullscreenMode' '2'; Save-IniLines $script:App.IniPath $l
[void](Switch-Live $false)
T 'user changed the file meanwhile: his own values stay' ((Get-Ini 'ResolutionSizeX') -eq '1600' -and (Get-Ini 'FullscreenMode') -eq '2')
T 'user changed the file meanwhile: the keys he did not touch are back' ((Get-Ini 'ResolutionSizeY') -eq '1080' -and (Get-Ini 'DesiredScreenWidth') -eq '1777776' -and $script:FD.Cur[0] -eq 1920)
[void](Invoke-Deactivate @{})

# game running: the screen follows now, the game file waits (written once it closed), said plainly
$script:Store = New-DefaultStore; Reset-Ini; $script:FD.Cur = @(1920, 1080, 144); $script:FnFake = $true
[void](Invoke-Activate (New-LiveProfile $false) $true $false @{})
$r = Switch-Live $true
T 'running, ON: the Windows screen is stretched now' ($script:FD.Cur[0] -eq 1440)
T 'running, ON: the game file is not touched, the line says what waits' ((Test-IniOriginal) -and $r.GameScreenHint -eq "Close Fortnite to use 1440${x}1080: it is in exclusive fullscreen and keeps its own size until it restarts. To avoid this, set Windowed Fullscreen in Fortnite video settings once." -and (Get-PendingStretchText) -eq $r.GameScreenHint)
$r = Switch-Live $false
T 'running, ON then OFF: screen back, nothing left waiting, no line' ($script:FD.Cur[0] -eq 1920 -and (Test-IniOriginal) -and -not (Get-PendingGfx) -and -not $r.GameScreenHint)
[void](Switch-Live $true)
$script:FnFake = $false; Reset-Ini; [void](Resolve-LeftoverGfx)   # game closed (it rewrote its file with its own values), then the tick
T 'running, ON, game closes: written (resolution + mode)' ((Test-IniAt 1440 1080 '1') -and -not (Get-PendingGfx))
$script:FnFake = $true   # game started again at the stretched size
$r = Switch-Live $false
T 'running, file stretched, OFF: screen back now, the original file waits for the close' ($script:FD.Cur[0] -eq 1920 -and (Test-IniAt 1440 1080 '1') -and $r.GameScreenHint -like 'Close Fortnite:*' -and (Get-PendingGfx))
$script:FnFake = $false; $m = Resolve-LeftoverGfx
T 'running, OFF, game closes: original file back' ((Test-IniOriginal) -and -not (Get-PendingGfx))
[void](Invoke-Deactivate @{})
T 'then Back to normal: original file' (Test-IniOriginal)

# a preset without a stretched size never touches the game file
$script:Store = New-DefaultStore; Reset-Ini; $script:FD.Cur = @(1920, 1080, 144); Remove-Item -LiteralPath (& $bakPath) -Force -ErrorAction SilentlyContinue
$none = New-Profile -Name 'NoStretch' -Res '' -MGfx $false -Con 115; $none.mStretch = $false; $none.mColors = $true; $none.mScreen = $true
[void](Invoke-Activate $none $true $false @{})
[void](Switch-ActivePreset $none $true $false @{})
T 'preset without stretch: screen, file and backup untouched' ($script:FD.Cur[0] -eq 1920 -and (Test-IniOriginal) -and -not (Test-Path -LiteralPath (& $bakPath)) -and -not (Get-PendingGfx))
[void](Invoke-Deactivate @{})

# Game safety: config edits blocked for Fortnite = only explain
. (Join-Path $script:Root 'src\core\Games.ps1')
$script:SafetyDataPath = Join-Path $tmp 'safety.json'
[IO.File]::WriteAllText($script:SafetyDataPath, '[{"id":"fortnite","name":"Fortnite","processNames":["QaFortnite.exe"],"block":["configEdit"],"warn":[]}]')
$script:SafetyData = $null
$script:Store = New-DefaultStore; Reset-Ini; $script:FnFake = $false
$r = Invoke-Activate $stretch $true $false @{}
T 'config edits blocked: the file is not touched, the reason is said' ((Test-IniOriginal) -and $r.GameScreenHint -like 'Game safety:*')
[void](Invoke-Deactivate @{})

# ---------- Owner report 2026-12-11: a running game in a borderless / windowed window follows the screen, no restart ----------
$script:GameWindowProbe = { 'borderless' }
[IO.File]::WriteAllText($script:SafetyDataPath, '[]'); $script:SafetyData = $null   # game safety off again
$script:Store = New-DefaultStore; Reset-Ini; $script:FD.Cur = @(1920, 1080, 144); $script:FnFake = $true
$script:SetCalls = 0
$script:DisplayIO.Set = { param($Dev, $W, $H, $Hz, $Fo) $script:SetCalls++; $script:FD.Cur = @($W, $H, 60); 0 }
$r = Invoke-Activate $stretch $true $false @{}
T 'borderless running: the Windows screen is stretched, by ONE mode switch' ($script:FD.Cur[0] -eq 1440 -and $script:SetCalls -eq 1)
T 'borderless running: no restart line, no hint, no restart flag' (-not $r.GameScreenHint -and -not $r.RestartNeeded -and (Get-PendingStretchText) -eq '')
T 'borderless running: the positive line is there' (@($r.Messages) -contains 'Stretched: Fortnite follows your screen.')
T 'borderless running: the file waits silently for the game to close (written for next launch)' ((Test-IniOriginal) -and [string](Get-PendingGfx).res -eq '1440x1080')
$script:FnFake = $false; Reset-Ini; [void](Resolve-LeftoverGfx)
T 'borderless: once closed the next launch is at 1440x1080' (Test-IniAt 1440 1080 '1')
[void](Invoke-Deactivate @{})
$script:GameWindowProbe = $null; $script:FnFake = $true; $script:GameWindowFacts = { @($true, $false, $false, $false) }   # the game window (fake): minimized
Reset-Ini; T 'window kind: minimized and the file not exclusive = unknown, nothing claimed' ((Get-GameWindowKind) -eq 'unknown')
$script:GameWindowFacts = { @($false, $true, $false, $false) }
T 'window kind: a framed window is never exclusive' ((Get-GameWindowKind) -eq 'borderless')
$script:GameWindowFacts = { @($true, $false, $false, $false) }
[IO.File]::WriteAllText($script:App.IniPath, $ini.Replace('FullscreenMode=2', 'FullscreenMode=0'), (New-Object Text.UTF8Encoding $false))
T 'window kind: minimized and the file says exclusive = exclusive' ((Get-GameWindowKind) -eq 'exclusive')
$script:Store = New-DefaultStore; $script:FD.Cur = @(1920, 1080, 144)
$r = Invoke-Activate $stretch $true $false @{}
T 'exclusive running: honest hint with the way to avoid it' ($r.GameScreenHint -match 'exclusive fullscreen' -and $r.GameScreenHint -match 'Windowed Fullscreen' -and $script:FD.Cur[0] -eq 1440)
[void](Invoke-Deactivate @{})
$script:DisplayIO.Set = { param($Dev, $W, $H, $Hz, $Fo) $script:FD.Cur = @($W, $H, 60); 0 }
$script:FnFake = $false; $script:GameWindowProbe = { 'exclusive' }

Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "Fortnite screen: $script:Pass ok, $script:Fail failed"
exit $(if ($script:Fail) { 1 } else { 0 })
