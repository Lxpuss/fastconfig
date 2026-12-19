# Stretch screen: what happens when the driver does not offer the resolution, says OK but keeps the old mode, or
# refuses stretching. Fake display only: the real screen is never touched.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File tests\ScreenStretchTests.ps1   (exit code 0 = all passed)
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'   # English UI text in this test process (docs\I18N-PLAN.md)
$script:Root = Split-Path $PSScriptRoot -Parent
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('tryhard-stretch-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $tmp | Out-Null
$env:TRYHARD_DATA = Join-Path $tmp 'data'
foreach ($f in 'Paths', 'Logger', 'Profile', 'Overlays', 'Decor', 'NowPlaying', 'Storage', 'NetChoice', 'IniFile', 'FortniteRestore', 'ScreenMode', 'TryhardService') { $p = Join-Path $script:Root "src\core\$f.ps1"; if (-not (Test-Path -LiteralPath $p)) { $p = Join-Path $script:Root "src\v2\core\$f.ps1" }; . $p }
# a fake Fortnite settings file: the real one is never read or written by this test
$script:App.IniPath = Join-Path $tmp 'GameUserSettings.ini'
$script:App.FortniteProc = 'QaNoSuchFortniteProcess'
$script:NoRestoreWatcher = $true
$iniSample = "[/Script/FortniteGame.FortGameUserSettings]`r`nFullscreenMode=0`r`nLastConfirmedFullscreenMode=0`r`nPreferredFullscreenMode=0`r`nResolutionSizeX=1920`r`nResolutionSizeY=1080`r`nLastUserConfirmedResolutionSizeX=1920`r`nLastUserConfirmedResolutionSizeY=1080`r`nDesiredScreenWidth=1920`r`nDesiredScreenHeight=1080`r`nLastUserConfirmedDesiredScreenWidth=1920`r`nLastUserConfirmedDesiredScreenHeight=1080`r`nFrameRateLimit=0.000000`r`nbUseVSync=False`r`nbMotionBlur=True`r`n[ScalabilityGroups]`r`nsg.ResolutionQuality=100.000000`r`nsg.ViewDistanceQuality=3`r`nsg.ShadowQuality=3`r`n"
[IO.File]::WriteAllText($script:App.IniPath, $iniSample, (New-Object Text.UTF8Encoding $false))
function Get-FakeIniRes { $l = Read-IniLines $script:App.IniPath; "$(Get-IniAnyValue $l 'ResolutionSizeX')x$(Get-IniAnyValue $l 'ResolutionSizeY')" }
$script:Pass = 0; $script:Fail = 0
function T([string]$Name, $Cond) { if ($Cond) { $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor Green } else { $script:Fail++; Write-Host "  FAIL $Name" -ForegroundColor Red } }

$script:FD = @{ Cur = @(1920, 1080, 144); Modes = @(@(1920, 1080, 144), @(1920, 1080, 60), @(1440, 1080, 60), @(1280, 960, 60)); Mode = 'normal'; Log = New-Object Collections.Generic.List[string] }
$script:DisplayIO = @{
    Monitors = { @([pscustomobject]@{ Name = '\.\DISPLAY1'; Primary = $true; Label = 'Fake' }) }
    Modes    = { param($Dev) foreach ($m in $script:FD.Modes) { [pscustomobject]@{ W = $m[0]; H = $m[1]; Hz = $m[2] } } }
    Current  = { param($Dev) $script:FD.Cur }
    Native   = { param($Dev) if ($script:FD.Nat) { $script:FD.Nat } else { @(1920, 1080, 144) } }
    Set      = { param($Dev, $W, $H, $Hz, $Fo)
        $script:FD.Log.Add("set ${W}x${H}@$Hz fo$Fo")
        $listed = @($script:FD.Modes | Where-Object { $_[0] -eq $W -and $_[1] -eq $H -and ($Hz -eq 0 -or $_[2] -eq $Hz) }).Count -gt 0
        switch ($script:FD.Mode) {
            'liar'    { return 0 }                                  # OK, nothing changes
            'nostretch' { if ($Fo -gt 0) { return -4 } }          # refuses the stretch flag
        }
        if (-not $listed) { return -2 }
        $script:FD.Cur = @($W, $H, $(if ($Hz) { $Hz } else { 60 })); return 0 }
    Restore  = { param($Dev) $script:FD.Cur = @(1920, 1080, 144); 0 }
    Gamma    = { param($Dev, $Bri, $Con, $Gam) $true }
    GammaDistance = { param($Dev) 0 }
}

$r = Set-ScreenResolution '1440x1080' $true
T 'listed mode: applied, verified, stretched' ($r.Ok -and $r.Verified -and $r.Stretched -and $r.Listed -and $script:FD.Cur[0] -eq 1440)
[void](& $script:DisplayIO.Restore '')

$r = Set-ScreenResolution '1440x1080' $true 144
T 'rate not offered: normal rate kept, said' ($r.Ok -and $r.Message -match '144 Hz refused')
[void](& $script:DisplayIO.Restore '')

$r = Set-ScreenResolution '1600x1200' $true
T 'resolution the driver does not list: NOT ok, message names the driver and the custom resolution' (-not $r.Ok -and -not $r.Listed -and $r.Message -match 'driver does not offer 1600x1200' -and $r.Message -match 'custom resolution' -and $script:FD.Cur[0] -eq 1920)

$script:FD.Mode = 'liar'
$r = Set-ScreenResolution '1440x1080' $true
T 'Windows says OK but the screen did not change: reported as a failure, not as success' (-not $r.Ok -and $r.Message -match 'did not change' -and $script:FD.Cur[0] -eq 1920)

$script:FD.Mode = 'nostretch'
$r = Set-ScreenResolution '1440x1080' $true
T 'driver refuses the stretch flag: resolution still set, message explains scaling' ($r.Ok -and -not $r.Stretched -and $r.StretchRefused -and $r.Message -match 'refuses stretching' -and $r.Message -match 'Intel' -and $script:FD.Cur[0] -eq 1440)
[void](& $script:DisplayIO.Restore '')
$script:Store = New-DefaultStore
$res = Invoke-Activate (New-Profile -Name 'T' -Res '1440x1080' -MGfx $false) $true $false @{}
T 'stretch refused: the activate result keeps the black-bars warning' ($res.Ok -and $res.StretchRefused)
$null = Invoke-Deactivate @{}
$script:FD.Mode = 'normal'; [void](& $script:DisplayIO.Restore '')

# full flow: Invoke-ScreenActivate puts the failure in the result so the UI can say it
$script:Store = New-DefaultStore
$p = New-Profile -Name 'T' -Res '1600x1200' -MGfx $false
$res = Invoke-ScreenActivate $p $true @{}
T 'activate with an unlisted resolution: result not Ok and the message says why' (-not $res.Ok -and (($res.Messages -join ' ') -match 'driver does not offer'))
$p = New-Profile -Name 'T' -Res '1440x1080' -MGfx $false
$res = Invoke-Activate $p $true $false @{}
T 'activate: stretched resolution on screen' ($res.Ok -and $script:FD.Cur[0] -eq 1440 -and $script:Store.state.active)
$null = Invoke-Deactivate @{}
T 'back to normal' ($script:FD.Cur[0] -eq 1920 -and -not $script:Store.state.active)

# preset switch while on, to a preset that neither stretches nor writes the Fortnite settings: the stretched in-game
# resolution the first preset wrote must not stay on the native screen (user report: in-game resolution left stretched)
$script:Store = New-DefaultStore
[IO.File]::WriteAllText($script:App.IniPath, $iniSample, (New-Object Text.UTF8Encoding $false))
$pa = New-Profile -Name 'A' -Res '1440x1080' -MGfx $true
$pb = New-Profile -Name 'B' -Res '' -Bri 5 -Con 110 -Gam 120 -MGfx $false
[void](Invoke-Activate $pa $true $false @{})
T 'stretched preset with graphics: in-game resolution 1440x1080' ((Get-FakeIniRes) -eq '1440x1080' -and $script:FD.Cur[0] -eq 1440)
$r = Invoke-Activate $pb $true $false @{}
T 'switch to a colours-only preset (graphics off): screen native AND in-game resolution back to 1920x1080' ($r.Ok -and $script:FD.Cur[0] -eq 1920 -and (Get-FakeIniRes) -eq '1920x1080' -and $script:Store.state.active)
$null = Invoke-Deactivate @{}
T 'then back to normal: original file again, snapshot cleared' ([IO.File]::ReadAllText($script:App.IniPath) -eq $iniSample -and -not $script:Store.snapshot)
# graphics off from the start, stretched screen: the game saves the stretched size itself; switching to a preset without
# stretch puts the original back, Back to normal leaves the original file
$script:Store = New-DefaultStore
[IO.File]::WriteAllText($script:App.IniPath, $iniSample, (New-Object Text.UTF8Encoding $false))
$pc = New-Profile -Name 'C' -Res '1440x1080' -MGfx $false
[void](Invoke-Activate $pc $true $false @{})
[IO.File]::WriteAllText($script:App.IniPath, ($iniSample -replace '=1920', '=1440'), (New-Object Text.UTF8Encoding $false))   # the game wrote the stretched size on exit
[void](Invoke-Activate $pb $true $false @{})
T 'graphics off, the game saved the stretched size: a preset without stretch puts 1920 back' ((Get-FakeIniRes) -eq '1920x1080')
$null = Invoke-Deactivate @{}
T 'graphics off: back to normal leaves the original file' ([IO.File]::ReadAllText($script:App.IniPath) -eq $iniSample)
# the game is open: nothing is written while it runs
$script:Store = New-DefaultStore
[IO.File]::WriteAllText($script:App.IniPath, $iniSample, (New-Object Text.UTF8Encoding $false))
[void](Invoke-Activate $pa $true $false @{})
$script:App.FortniteProc = 'powershell'   # a process that is surely running = "game open"
[void](Invoke-Activate $pb $true $false @{})
T 'game open: a colours-only preset writes nothing to the game file' ((Get-FakeIniRes) -eq '1440x1080')
$script:App.FortniteProc = 'QaNoSuchFortniteProcess'
$null = Invoke-Deactivate @{}
T 'game closed again: back to normal restores the original file' ([IO.File]::ReadAllText($script:App.IniPath) -eq $iniSample)

# ---------- Stretch guard: the screen goes back to the Windows mode by itself while Active (owner report 2026-12-09) ----------
# Fake display + fake clock. Nothing real is touched; the guard only acts with a game running, never against the player.
function Get-GuardSets { @($script:FD.Log | Where-Object { $_ -like 'set *' }).Count }
function Set-GuardRevert { $script:FD.Cur = @(1920, 1080, 144) }   # what the game / the system does: back to the Windows mode
$script:Store = New-DefaultStore
$script:FD.Mode = 'normal'; $script:FD.Nat = $null; [void](& $script:DisplayIO.Restore '')
$pg = New-Profile -Name 'G' -Res '1440x1080' -MGfx $false
[void](Invoke-Activate $pg $true $false @{})
T 'guard: Activate with a stretched size sets what it holds' ($script:StretchGuard.Expect -and $script:StretchGuard.Expect.W -eq 1440 -and $script:StretchGuard.Expect.NW -eq 1920)
$a = Step-StretchGuard $true $true $false 1000.0
T 'guard: screen at the stretched size = ok, nothing done' ($a.Action -eq 'ok')
$script:FD.Log.Clear()
Set-GuardRevert
$a = Step-StretchGuard $true $true $false 1000.0
T 'guard: first sighting of the revert only waits (seen twice before acting)' ($a.Action -eq 'wait' -and (Get-GuardSets) -eq 0)
$a = Step-StretchGuard $true $true $false 1002.0
T 'guard: second sighting stretches again' ($a.Action -eq 'reapplied' -and $script:FD.Cur[0] -eq 1440 -and $script:StretchGuard.Count -eq 1 -and (Get-GuardSets) -ge 1)
$lg = Get-Content -Raw -LiteralPath (Join-Path $env:TRYHARD_DATA 'app.log')
T 'guard: one INFO line says what happened' ($lg -match 'Screen guard: the screen went back to 1920x1080 \(game running: True')
$a = Step-StretchGuard $true $true $false 1004.0
T 'guard: stays quiet once the stretch holds' ($a.Action -eq 'ok')
# no game (display change, wake, the game closed after a manual Activate): stretched again, after a few looks
$script:FD.Log.Clear(); Set-GuardRevert
$a = Step-StretchGuard $false $true $false 1100.0; $a2 = Step-StretchGuard $false $true $false 1102.0
T 'guard: no game running = waits a few looks first' ($a.Action -eq 'nogame' -and $a2.Action -eq 'nogame' -and (Get-GuardSets) -eq 0)
$a = Step-StretchGuard $false $true $false 1104.0
T 'guard: no game running = stretched again about 5 s later' ($a.Action -eq 'reapplied' -and $script:FD.Cur[0] -eq 1440)
$script:FD.Log.Clear(); Set-GuardRevert
# paused while an Activate / Back to normal runs or just ended
$a = Step-StretchGuard $true $true $true 1110.0; $a2 = Step-StretchGuard $true $true $true 1112.0
T 'guard: Busy / a click just done = nothing re-applied' ($a.Action -eq 'blocked' -and (Get-GuardSets) -eq 0)
# not Active
$a = Step-StretchGuard $true $false $false 1120.0; $a = Step-StretchGuard $true $false $false 1122.0
T 'guard: not Active = idle' ($a.Action -eq 'idle' -and (Get-GuardSets) -eq 0)
# Back to normal ends it, even with the game still reverting
[void](Invoke-Deactivate @{}); $script:FD.Log.Clear(); Set-GuardRevert
$a = Step-StretchGuard $true $true $false 1200.0; $a = Step-StretchGuard $true $true $false 1202.0
T 'guard: Back to normal clears it, never stretches again behind it' ($null -eq $script:StretchGuard.Expect -and $a.Action -eq 'idle' -and (Get-GuardSets) -eq 0)

# a game that reverts after every re-apply: spaced out (0, 5, 15, then 60 s), never stops for the session
[void](Invoke-Activate $pg $true $false @{}); $script:FD.Log.Clear()
$at = @(); $t = 2000.0
foreach ($i in 0..99) { Set-GuardRevert; $r = Step-StretchGuard $true $true $false $t; if ($r.Action -eq 'reapplied') { $at += [int]($t - 2000) }; $t += 2.0 }
$gaps = @(for ($i = 1; $i -lt $at.Count; $i++) { $at[$i] - $at[$i - 1] })
T "guard: a game that always reverts: re-applies spaced out, at most one a minute ($($gaps -join ','))" ($at.Count -ge 4 -and $at.Count -le 7 -and $gaps[0] -ge 5 -and $gaps[1] -ge 15 -and @($gaps | Select-Object -Skip 2 | Where-Object { $_ -lt 60 }).Count -eq 0 -and -not $script:StretchGuard.GaveUp)
$before = $script:StretchGuard.Count
Set-GuardRevert; $null = Step-StretchGuard $true $true $false ($t + 100); $null = Step-StretchGuard $true $true $false ($t + 102)
T 'guard: still working later in the session' ($script:StretchGuard.Count -eq ($before + 1) -and $script:FD.Cur[0] -eq 1440 -and (Get-StretchGuardNote) -eq '')

# a re-apply that fails three times pauses it, then it tries again
[void](Invoke-Activate $pg $true $false @{}); $script:FD.Log.Clear()
$script:FD.Mode = 'liar'; Set-GuardRevert; $t = 4000.0; $acts = @()
foreach ($i in 0..60) { $r = Step-StretchGuard $true $true $false $t; $acts += $r.Action; $t += 2.0; if ($r.Action -eq 'giveup') { break } }
T "guard: re-apply fails three times = paused with the calm line" ($acts[-1] -eq 'giveup' -and @($acts | Where-Object { $_ -eq 'failed' }).Count -eq 2 -and (Get-StretchGuardNote) -match 'tries again')
$n = Get-GuardSets
$a = Step-StretchGuard $true $true $false ($t + 5)
T 'guard: nothing is touched during the pause' ($a.Action -eq 'gaveup' -and (Get-GuardSets) -eq $n)
$script:FD.Mode = 'normal'; Set-GuardRevert
$null = Step-StretchGuard $true $true $false ($t + 301); $a = Step-StretchGuard $true $true $false ($t + 303)
T 'guard: after the pause it stretches again and the line goes' ($a.Action -eq 'reapplied' -and $script:FD.Cur[0] -eq 1440 -and (Get-StretchGuardNote) -eq '')

# never against the player: Windows' own setting changed, a third size
[void](Invoke-Activate $pg $true $false @{}); $script:FD.Log.Clear()
$script:FD.Nat = @(1600, 900, 60); $script:FD.Cur = @(1600, 900, 60)   # the player picked another resolution in Windows
$a = Step-StretchGuard $true $true $false 5000.0
T 'guard: the saved Windows mode changed = the player did it: left alone and cleared' ($a.Action -eq 'user' -and $null -eq $script:StretchGuard.Expect -and (Get-GuardSets) -eq 0)
$script:FD.Nat = $null; [void](& $script:DisplayIO.Restore '')
[void](Invoke-Activate $pg $true $false @{}); $script:FD.Log.Clear()
$script:FD.Cur = @(1280, 960, 60)   # a size that is neither the stretched one nor the Windows one
$a = Step-StretchGuard $true $true $false 5100.0
T 'guard: a third size is left alone, and still watched' ($a.Action -eq 'other' -and $script:StretchGuard.Expect -and (Get-GuardSets) -eq 0)
[void](& $script:DisplayIO.Restore '')

# preset switch while Active
[void](Invoke-Activate $pg $true $false @{})
$r = Invoke-Activate $pb $true $false @{}
T 'guard: switch to a preset without a stretched size clears it' ($null -eq $script:StretchGuard.Expect)
[void](Invoke-Activate $pg $true $false @{})
$pg2 = New-Profile -Name 'G2' -Res '1280x960' -MGfx $false
[void](Invoke-Activate $pg2 $true $false @{})
T 'guard: switch to another stretched size holds the new one' ($script:StretchGuard.Expect.W -eq 1280)
Set-StretchGuardExpect '' 1920 1080 0 $true
T 'guard: a size equal to the Windows mode is not held' ($null -eq $script:StretchGuard.Expect)
$null = Invoke-Deactivate @{}

# ---------- Focus loss / regain: ZERO display changes by the app (owner report 2026-12-11) ----------
[void](Invoke-Activate $pg $true $false @{}); $script:FD.Log.Clear()
$moved = 0
foreach ($i in 0..20) {   # Alt+Tab away: the game (exclusive) puts the Windows mode back; the game is NOT in front
    Set-GuardRevert; $a = Step-StretchGuard $true $true $false (7000.0 + 2 * $i) $false
    if ($a.Action -ne 'background') { $moved++ }
}
T 'focus loss: 21 looks with the game in the background = zero mode changes' ($moved -eq 0 -and (Get-GuardSets) -eq 0 -and $script:StretchGuard.Count -eq 0 -and -not $script:StretchGuard.GaveUp)
$script:FD.Cur = @(1440, 1080, 60)
$a = Step-StretchGuard $true $true $false 7100.0 $true
T 'focus regain with the stretched mode intact: ok, zero changes' ($a.Action -eq 'ok' -and (Get-GuardSets) -eq 0)
Set-GuardRevert
$a = Step-StretchGuard $true $true $false 7200.0 $true; $a = Step-StretchGuard $true $true $false 7202.0 $true
T 'real revert with the game in front: one re-apply' ($a.Action -eq 'reapplied' -and (Get-GuardSets) -ge 1 -and (Get-GuardSets) -le 2)  # 1 or 2 driver calls (the fake has no 144 Hz at 1440x1080: rate fallback)
$nSets = Get-GuardSets
$d = $null; $script:FadeSuppress = $true; try { $d = Get-ScreenFadeDecision '' 1440 1080 60 } finally { $script:FadeSuppress = $false }
T 'guard re-apply: never a fade cover' ($d.Reason -ne 'fade')
Set-GuardRevert; $r1 = Step-StretchGuard $true $true $false 7203.0 $true; $r2 = Step-StretchGuard $true $true $false 7204.0 $true
T 'game fights back at once: not before the wait' ($r2.Action -eq 'wait' -and (Get-GuardSets) -eq $nSets)
$script:GameFocusProbe = { $false }; T 'Test-GameInFront honours the probe (false)' (-not (Test-GameInFront))
$script:GameFocusProbe = { $true }; T 'Test-GameInFront honours the probe (true)' (Test-GameInFront)
$script:GameFocusProbe = $null
$null = Invoke-Deactivate @{}; $script:FD.Log.Clear()
[void](Invoke-Activate $pg $true $false @{})
T 'one Activate = exactly one mode switch (one size, rate fallback aside)' ((Get-GuardSets) -le 2 -and @($script:FD.Log | ForEach-Object { ($_ -split '@')[0] } | Sort-Object -Unique).Count -eq 1)
$null = Invoke-Deactivate @{}

# exclusive fullscreen Fortnite: never fought, the screen must not flip back and forth
[void](Invoke-Activate $pg $true $false @{})
$script:StretchGuard.GameName = 'Fortnite'; $script:GameWindowProbe = { 'exclusive' }; $script:FD.Log.Clear()
Set-GuardRevert; $r1 = Step-StretchGuard $true $true $false 9000.0 $true; $r2 = Step-StretchGuard $true $true $false 9002.0 $true
T 'exclusive Fortnite: left as it is, no mode switch' ($r1.Action -eq 'exclusive' -and $r2.Action -eq 'exclusive' -and (Get-GuardSets) -eq 0)
$script:GameWindowProbe = $null; $script:StretchGuard.GameName = ''
$null = Invoke-Deactivate @{}

Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "stretch tests: $($script:Pass) passed, $($script:Fail) failed"
exit $(if ($script:Fail) { 1 } else { 0 })
