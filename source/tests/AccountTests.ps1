# Account switcher + key presets, on fake files only (never the real launcher ini, never the real Fortnite key file).
# Dot-sourced by Run-Tests.ps1 after CoreTests.ps1.
Write-Host "Accounts and key presets (fake files)" -ForegroundColor Cyan
$ad = Join-Path $tmp 'acc'; New-Item -ItemType Directory -Force $ad | Out-Null
$env:TRYHARD_EPIC_INI = Join-Path $ad 'launcher.ini'; $env:TRYHARD_KEYS_FILE = Join-Path $ad 'ClientSettings.Sav'
$origRun = ${function:Test-FortniteRunning}
$script:FakeFn = $false; ${function:Test-FortniteRunning} = { [bool]$script:FakeFn }
$script:EpicStops = 0; $script:EpicStarts = 0; $script:EpicRunning = $true
${function:Test-EpicLauncherRunning} = { [bool]$script:EpicRunning }
${function:Stop-EpicLauncher} = { $script:EpicStops++; $script:EpicRunning = $false }
${function:Start-EpicLauncher} = { $script:EpicStarts++; $true }
${function:Start-FortniteGame} = { $script:Launches++; $true }

$iniA = ";METADATA=(Diff=true)`r`n[Launcher]`r`nLastActiveTab=Library`r`n`r`n[RememberMe]`r`nEnable=True`r`nData=TOKEN_A`r`n`r`n[Offline]`r`nData=OFF_A`r`n`r`n[Other]`r`nX=1`r`n"
[IO.File]::WriteAllText($env:TRYHARD_EPIC_INI, $iniA)
$keysA = New-Object byte[] 2048; (New-Object Random 1).NextBytes($keysA); [IO.File]::WriteAllBytes($env:TRYHARD_KEYS_FILE, $keysA)

Check 'session detected' (Test-EpicSessionPresent)
$r = Save-EpicAccount 'Main'
Check 'save account A' ($r.Ok -and @(Get-Accounts).Count -eq 1 -and (Get-Accounts)[0].hasKeys)
$blobFile = Join-Path (Get-AccountPaths).AccDir 'main.bin'
Check 'token is not stored in clear text' (([Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($blobFile))) -notmatch 'TOKEN_A')

# second account: launcher now holds B, other keys
$iniB = $iniA.Replace('TOKEN_A', 'TOKEN_B').Replace('OFF_A', 'OFF_B')
[IO.File]::WriteAllText($env:TRYHARD_EPIC_INI, $iniB)
$keysB = New-Object byte[] 2048; (New-Object Random 2).NextBytes($keysB); [IO.File]::WriteAllBytes($env:TRYHARD_KEYS_FILE, $keysB)
$r = Save-EpicAccount 'Alt'
Check 'save account B, now active' ($r.Ok -and @(Get-Accounts).Count -eq 2 -and (Get-ActiveAccountId) -eq 'alt')

# switch to A: launcher closed, ini values swapped, rest of the file untouched, keys follow
$script:EpicRunning = $true
$r = Switch-EpicAccount 'main' $false
$t = [IO.File]::ReadAllText($env:TRYHARD_EPIC_INI)
Check 'switch to A: ok, launcher closed then reopened' ($r.Ok -and $script:EpicStops -eq 1 -and $script:EpicStarts -eq 1)
Check 'switch to A: tokens swapped' ($t -match 'Data=TOKEN_A' -and $t -match 'Data=OFF_A' -and $t -notmatch 'TOKEN_B')
Check 'switch to A: rest of the file kept' ($t -match 'LastActiveTab=Library' -and $t -match '\[Other\]' -and $t.StartsWith(';METADATA') -and (Test-Path "$($env:TRYHARD_EPIC_INI).accounts-backup"))
Check 'switch to A: its keys restored' ([Convert]::ToBase64String([IO.File]::ReadAllBytes($env:TRYHARD_KEYS_FILE)) -eq [Convert]::ToBase64String($keysA) -and (Get-ActiveAccountId) -eq 'main')
# back to B: B's keys were kept
$r = Switch-EpicAccount 'alt' $true
Check 'switch to B with game launch' ($r.Ok -and $script:Launches -ge 1 -and ([IO.File]::ReadAllText($env:TRYHARD_EPIC_INI) -match 'Data=TOKEN_B') -and [Convert]::ToBase64String([IO.File]::ReadAllBytes($env:TRYHARD_KEYS_FILE)) -eq [Convert]::ToBase64String($keysB))
# Epic rotates the token while B is in use: switching away and back must bring the fresh token back, not the saved one
[IO.File]::WriteAllText($env:TRYHARD_EPIC_INI, ([IO.File]::ReadAllText($env:TRYHARD_EPIC_INI).Replace('Data=TOKEN_B', 'Data=TOKEN_B2_refreshed').Replace('Data=OFF_B', 'Data=OFF_B2')))
$r1 = Switch-EpicAccount 'main' $false; $t1 = [IO.File]::ReadAllText($env:TRYHARD_EPIC_INI)
$r2 = Switch-EpicAccount 'alt' $false; $t2 = [IO.File]::ReadAllText($env:TRYHARD_EPIC_INI)
Check 'token rotation: leaving B saves its fresh login, coming back restores it' ($r1.Ok -and $r2.Ok -and $t1 -match 'Data=TOKEN_A' -and $t2 -match 'Data=TOKEN_B2_refreshed' -and $t2 -match 'Data=OFF_B2' -and $t2 -notmatch 'Data=TOKEN_B\r')
[IO.File]::WriteAllText($env:TRYHARD_EPIC_INI, $t2.Replace('TOKEN_B2_refreshed', 'TOKEN_B3'))
$r3 = Switch-EpicAccount 'alt' $false
Check 'token rotation: switching to the account in use keeps its newest login' ($r3.Ok -and ([IO.File]::ReadAllText($env:TRYHARD_EPIC_INI) -match 'Data=TOKEN_B3'))
# a login that visibly belongs to another account (signed in by hand) never overwrites a saved one
$idJ = { param($m, $tok) [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("[{`"Email`":`"$m`",`"Token`":`"$tok`"}]")) }
$keepIni = [IO.File]::ReadAllText($env:TRYHARD_EPIC_INI)
[IO.File]::WriteAllText($env:TRYHARD_EPIC_INI, "[RememberMe]`r`nEnable=True`r`nData=$(& $idJ 'g@x.test' 'T1')`r`n")
[void](Save-EpicAccount 'Guard')
Check 'login identity read from the launcher data' ((Get-EpicLoginIdentity (& $idJ 'G@x.test' 'T9')) -eq 'g@x.test' -and (Get-EpicLoginIdentity 'TOKEN_A') -eq '')
Check 'other account in the launcher: saved login left alone' (-not (Update-SavedAccountLogin 'guard' @('[RememberMe]', "Data=$(& $idJ 'other@x.test' 'T2')")))
Check 'same account, new token: saved login refreshed' (Update-SavedAccountLogin 'guard' @('[RememberMe]', "Data=$(& $idJ 'g@x.test' 'T3')"))
Remove-EpicAccount 'guard'; Set-ActiveAccountId 'alt'; [IO.File]::WriteAllText($env:TRYHARD_EPIC_INI, $keepIni)

# refusals
$script:FakeFn = $true
$r = Switch-EpicAccount 'main' $false
Check 'switch refused while Fortnite runs, nothing changed' (-not $r.Ok -and ([IO.File]::ReadAllText($env:TRYHARD_EPIC_INI) -match 'Data=TOKEN_B'))
$script:FakeFn = $false
# a launcher that will not close (admin / updating) would rewrite its file on exit: nothing is written, the player is told
${function:Stop-EpicLauncher} = { $script:EpicStops++ }
$script:EpicRunning = $true
$r = Switch-EpicAccount 'main' $false
Check 'launcher that does not close: switch refused, launcher file untouched' (-not $r.Ok -and $r.Message -match 'did not close' -and ([IO.File]::ReadAllText($env:TRYHARD_EPIC_INI) -match 'Data=TOKEN_B') -and (Get-ActiveAccountId) -eq 'alt')
${function:Stop-EpicLauncher} = { $script:EpicStops++; $script:EpicRunning = $false }
Check 'unknown account: readable message' (-not (Switch-EpicAccount 'nope' $false).Ok)
[IO.File]::WriteAllText($env:TRYHARD_EPIC_INI, "[Launcher]`r`nA=1`r`n")
Check 'no saved login: readable message' (-not (Save-EpicAccount 'X').Ok -and -not (Test-EpicSessionPresent))
# switching into an ini with no RememberMe section creates it
$r = Switch-EpicAccount 'main' $false
Check 'sections created when missing' ($r.Ok -and ([IO.File]::ReadAllText($env:TRYHARD_EPIC_INI) -match '\[RememberMe\]\r\nEnable=True\r\nData=TOKEN_A'))
Remove-EpicAccount 'alt'
Check 'remove account' (@(Get-Accounts).Count -eq 1 -and -not (Test-Path (Join-Path (Get-AccountPaths).AccDir 'alt.bin')))

# key presets
[IO.File]::WriteAllBytes($env:TRYHARD_KEYS_FILE, $keysA)
Check 'save key preset' ((Save-KeyPreset 'My keys').Ok -and @(Get-KeyPresets).Count -eq 1)
[IO.File]::WriteAllBytes($env:TRYHARD_KEYS_FILE, $keysB)
$script:FakeFn = $true; Check 'restore refused while Fortnite runs' (-not (Restore-KeyPreset 'my-keys').Ok); $script:FakeFn = $false
Check 'restore key preset' ((Restore-KeyPreset 'my-keys').Ok -and [Convert]::ToBase64String([IO.File]::ReadAllBytes($env:TRYHARD_KEYS_FILE)) -eq [Convert]::ToBase64String($keysA))
$shared = Join-Path $ad 'share.fckeys'
Check 'export' ((Export-KeyPreset 'my-keys' $shared).Ok -and (Test-Path $shared))
Remove-KeyPreset 'my-keys'
Check 'import shared file' ((Import-KeyPreset $shared 'Friend').Ok -and (Get-KeyPresets)[0].id -eq 'friend' -and (Get-Item (Join-Path (Get-AccountPaths).KeyDir 'friend.sav')).Length -eq 2048)
[IO.File]::WriteAllBytes((Join-Path $ad 'bad.fckeys'), $keysB)
Check 'import rejects a file without the magic' (-not (Import-KeyPreset (Join-Path $ad 'bad.fckeys') 'Bad').Ok)
[IO.File]::WriteAllBytes((Join-Path $ad 'tiny.fckeys'), [byte[]](1..20))
Check 'import rejects a tiny file' (-not (Import-KeyPreset (Join-Path $ad 'tiny.fckeys') 'Tiny').Ok)
Remove-Item Env:TRYHARD_EPIC_INI, Env:TRYHARD_KEYS_FILE -ErrorAction SilentlyContinue
${function:Test-FortniteRunning} = $origRun

Write-Host "Controller drift statistics" -ForegroundColor Cyan
$rnd = New-Object Random 7
$xs = 1..300 | ForEach-Object { 0.01 + ($rnd.NextDouble() - 0.5) * 0.01 }
$ys = 1..300 | ForEach-Object { 0.12 + ($rnd.NextDouble() - 0.5) * 0.02 }
$st = Get-DriftStats $xs $ys
Check 'drift: magnitude about 12% pointing up' ($st.Percent -ge 11 -and $st.Percent -le 13 -and $st.Direction -eq 'up' -and $st.Verdict -eq 'Strong drift')
Check 'drift: dead zone covers the worst resting sample' ($st.DeadZone -ge [Math]::Ceiling($st.PeakPercent) -and $st.DeadZone -le 20)
$z = Get-DriftStats (1..100 | % { 0.0 }) (1..100 | % { 0.0 })
Check 'healthy stick: no dead zone needed' ($z.Verdict -eq 'Healthy' -and $z.DeadZone -eq 0 -and $z.Direction -eq 'centred')
Check 'too few samples: null, readable advice' ($null -eq (Get-DriftStats @(0, 0) @(0, 0)) -and (Get-DriftAdvice $null 'Right') -match 'not enough')
Check 'direction names' ((Get-DirectionName 1 0) -eq 'right' -and (Get-DirectionName -1 0) -eq 'left' -and (Get-DirectionName 0 -1) -eq 'down' -and (Get-DirectionName 0.7 0.7) -eq 'up-right')
Add-PadHistory $null $st; Start-Sleep -Milliseconds 20
$st2 = Get-DriftStats (1..100 | % { 0.0 }) (1..100 | % { 0.2 }); Add-PadHistory $null $st2
Check 'history keeps measures and describes the trend' (@(Get-PadHistory).Count -eq 2 -and (Get-DriftTrend 'Right') -match 'getting worse' -and (Get-DriftAdvice $st 'Right') -match 'Dead Zone')
$v0 = Get-DriftVerdict $null $null; $v1 = Get-DriftVerdict $z $z; $v2 = Get-DriftVerdict $z $st
Check 'verdict: not tested / none (no change, nothing to copy)' ($v0.Level -eq 'unknown' -and $null -eq $v0.Zone -and $v1.Title -eq 'Drift: none' -and $v1.Zone -eq 0 -and -not $v1.Copy)
Check "verdict: strong, right stick, direction, one dead zone to copy ($($v2.Copy))" ($v2.Title -eq 'Drift: strong' -and $v2.ZoneFor -eq 'Right stick' -and $v2.Line -match '^Right stick pulls up' -and $v2.Zone -eq $st.DeadZone -and $v2.Copy -eq "Right stick dead zone: $($st.DeadZone)%")
$sm = Get-DriftStats (1..100 | % { 0.05 }) (1..100 | % { 0.0 }); $v3 = Get-DriftVerdict $sm $st
Check 'verdict: both sticks, worst level, the larger dead zone' ($v3.Level -eq 'strong' -and $v3.ZoneFor -eq 'Both sticks' -and $v3.Zone -eq [Math]::Max($sm.DeadZone, $st.DeadZone) -and (Get-DriftVerdict $sm $null).Level -eq 'small')
Check 'verdict: very strong drift says a dead zone is not enough' ((Get-DriftVerdict $null (Get-DriftStats (1..100 | % { 0.0 }) (1..100 | % { 0.4 }))).Note -match 'repair' -and -not $v2.Note)

Write-Host "Controller response curves" -ForegroundColor Cyan
if (-not ('PadCurve' -as [type])) { Add-Type -Path (Join-Path $script:Root 'src\ui\PadCurve.cs') -ReferencedAssemblies System.Drawing -ErrorAction Stop }
$near = { param($a, $b) [Math]::Abs([double]$a - [double]$b) -lt 0.001 }
Check 'curve: inside the dead zone gives 0' ([PadCurve]::Shape1(0.08, 0.1, 1, 0) -eq 0 -and [PadCurve]::Shape1(0.1, 0.1, 1, 40) -eq 0)
Check 'curve: full deflection gives 1 for every curve' ((& $near ([PadCurve]::Shape1(1, 0.1, 1, 0)) 1) -and (& $near ([PadCurve]::Shape1(1, 0.1, 1, 100)) 1) -and (& $near ([PadCurve]::Shape1(1, 0.1, 1, -100)) 1))
Check 'curve: linear is rescaled past the dead zone (0.55 -> 0.5)' (& $near ([PadCurve]::Shape1(0.55, 0.1, 1, 0)) 0.5)
Check 'curve: outer limit reaches 1 early (0.9 of 0.9)' ((& $near ([PadCurve]::Shape1(0.9, 0.1, 0.9, 0)) 1) -and (& $near ([PadCurve]::Shape1(0.97, 0.1, 0.9, 0)) 1))
$mid = [PadCurve]::Shape1(0.55, 0.1, 1, 40); $fast = [PadCurve]::Shape1(0.55, 0.1, 1, -40)
Check "curve: Smooth is slower at mid travel ($([Math]::Round($mid, 3))), Aggressive faster ($([Math]::Round($fast, 3)))" ($mid -lt 0.45 -and $fast -gt 0.55)
$mono = $true
foreach ($cv in -100, -40, 0, 40, 100) { $prev = -1.0; for ($i = 0; $i -le 50; $i++) { $o = [PadCurve]::Shape1($i / 50.0, 0.12, 0.9, $cv); if ($o -lt $prev - 1e-6 -or $o -lt 0 -or $o -gt 1) { $mono = $false }; $prev = $o } }
Check 'curve: output always 0..1 and never decreases' $mono
Check 'curve exponent: 0 = 1, +50 = 2, -50 = 0.5' ((& $near ([PadCurve]::Exponent(0)) 1) -and (& $near ([PadCurve]::Exponent(50)) 2) -and (& $near ([PadCurve]::Exponent(-50)) 0.5))
$lin = New-Object StickTune 0, 100, 0
$p = [PadCurve]::Shape(0.6, -0.8, $lin)
Check 'stick shape keeps the direction' ((& $near $p.X 0.6) -and (& $near $p.Y -0.8))
$p = [PadCurve]::Shape(0.03, 0.02, (New-Object StickTune 10, 100, 0))
Check 'stick shape: resting inside the dead zone = centre' ($p.X -eq 0 -and $p.Y -eq 0)
$bad = New-Object StickTune 60, 30, 500
Check 'stick tune clamps: dead zone 40, outer 50 (10 above), curve 100' ((& $near $bad.Inner 0.4) -and (& $near $bad.Outer 0.5) -and $bad.Curve -eq 100)
Check 'trigger: dead zone, rescale, full press' ([PadCurve]::Trigger(0.04, 0.05) -eq 0 -and (& $near ([PadCurve]::Trigger(0.525, 0.05)) 0.5) -and (& $near ([PadCurve]::Trigger(1, 0.05)) 1))
[PadCurve]::Right.Set(10, 100, 40); [PadCurve]::CrossUsesCurve = $false
$p = [PadCurve]::ForCrosshair(0.5, 0.0)
Check 'crosshair: stick untouched while the curve is not used there' (& $near $p.X 0.5)
[PadCurve]::CrossUsesCurve = $true; $p = [PadCurve]::ForCrosshair(0.5, 0.0)
Check 'crosshair: right stick curve applied when switched on' ($p.X -lt 0.4 -and $p.X -gt 0)
[PadCurve]::CrossUsesCurve = $false

$t = ConvertTo-PadTune ([pscustomobject]@{ lIn = 99; lOut = 20; rCurve = 'abc'; tDead = 30; tPress = 10; preset = 'Hack'; cross = 'yes'; evil = '$(calc)' })
Check 'tune from bad data: clamped, unknown keys dropped' ($t.lIn -eq 40 -and $t.lOut -eq 50 -and $t.rCurve -eq 0 -and $t.tPress -eq 35 -and $t.preset -eq 'Custom' -and $t.cross -eq $true -and -not $t.PSObject.Properties['evil'])
Check 'tune from nothing / text: defaults' ((ConvertTo-PadTune $null).rIn -eq 10 -and (ConvertTo-PadTune 'x').preset -eq 'Default' -and -not (ConvertTo-PadTune 1).cross)
# the drift history above advised a 22% dead zone on the right stick
$pt = Get-PadPresetTune 'Precise aim' (New-PadTune)
Check "preset Precise aim: curve +40, right dead zone raised to the drift test ($($pt.rIn))" ($pt.rCurve -eq 40 -and $pt.rOut -eq 95 -and $pt.rIn -eq (Get-PadDriftZone 'Right') -and $pt.preset -eq 'Precise aim')
Check 'preset Fast turn: aggressive right curve' ((Get-PadPresetTune 'Fast turn' (New-PadTune)).rCurve -lt 0)
$sum = Get-PadGameSummary $pt
Check 'game summary: dead zones from the drift test, curve, triggers' ($sum -match 'Right stick dead zone: \d+%' -and $sum -match 'Aim curve: Smooth' -and $sum -match 'Triggers: dead zone 5%, press at 50%')
$gv = @(Get-PadGameValues $pt); $gd = @(Get-PadGameValues (New-PadTune))
Check 'game tiles: four values, drift test noted, curve hint' ($gv.Count -eq 4 -and $gv[1].Label -eq 'Right stick dead zone' -and $gd[1].Sub -eq 'from drift test' -and $gd[1].Value -eq "$(Get-PadDriftZone 'Right')%" -and $gd[0].Sub -eq '' -and $gv[2].Value -eq 'Smooth' -and $gv[3].Value -eq '5% / 50%')
$saved = Set-PadTune $pt
Check 'tune saved in the settings and read back' ((Get-PadTune).rCurve -eq 40 -and (Merge-Settings $script:Store.settings).padTune.rCurve -eq 40)
Check 'tune pushed to the crosshair maths' ([PadCurve]::Ready -and (& $near ([PadCurve]::Right.Outer) 0.95) -and [PadCurve]::Right.Curve -eq 40)
Check 'curve names' ((Format-PadCurve 0) -eq 'Linear' -and (Format-PadCurve 40) -eq 'Smooth +40' -and (Format-PadCurve -40) -eq 'Aggressive -40' -and (Format-PadCurve 5) -eq '+5')
$h = @(ConvertTo-PadHistory @([pscustomobject]@{ date = '2026-01-02T10:00:00'; l = 500; r = 'x'; ld = 'evil'; rd = 'up' }, 'junk', [pscustomobject]@{ date = 'not a date'; l = 1 }))
Check 'drift history from bad data: clamped, bad entries dropped' ($h.Count -eq 1 -and $h[0].l -eq 100 -and $null -eq $h[0].r -and $h[0].ld -eq '' -and $h[0].rd -eq 'up')
