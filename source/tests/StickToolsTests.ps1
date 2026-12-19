# Extra tools table, drift counter model, Fortnite controller buttons, Decor simple animations + video import.
# Dot-sourced by Run-Tests.ps1 after DecorTests.ps1 (Check, $tmp, CrossTests helpers New-KeyRec / New-KeySection / New-SavFStr,
# temporary data folder). No window is ever shown, no browser is started, no real Fortnite file is read.
Write-Host "Stick tools: Extra tools, drift counter, controller buttons, Decor animations / video" -ForegroundColor Cyan
. (Join-Path $script:Root 'plugins\fortnite\core\FortniteKeys.ps1')
. (Join-Path $script:Root 'src\v2\app\ExtraToolsPage.ps1')
$stKeepHeadless = $script:Headless; $script:Headless = $true

# ---------- Extra tools: one table ----------
$ids = @(Get-ExtraTools | ForEach-Object { $_.Id })
Check "extra tools: the table has the drift fixers, Equalizer APO + Peace GUI, ffmpeg ($($ids -join ','))" (($ids -join ',') -eq 'ds4windows,hidhide,rewasd,steaminput,equalizerapo,peace,ffmpeg' -and $ids.Count -eq @($ids | Select-Object -Unique).Count)
Check 'extra tools: every entry says what / steps / per device / risks / price, and its page passes the https whitelist' (@(Get-ExtraTools | Where-Object { -not $_.Name -or -not $_.What -or @($_.Steps).Count -lt 2 -or -not $_.Caveat -or -not $_.Risks -or -not $_.Price -or -not (Test-ExtraToolUrl $_.Url) }).Count -eq 0)
Check 'extra tools: groups Controller, Audio, Video' ((@(Get-ExtraToolGroups) -join ',') -eq 'Controller,Audio,Video' -and @(Get-ExtraTools 'Controller').Count -eq 4 -and @(Get-ExtraTools 'Audio').Count -eq 2)
Check 'extra tools: http, other hosts and addresses outside the table are refused' (-not (Test-ExtraToolUrl 'http://ds4-windows.com/') -and -not (Test-ExtraToolUrl 'https://evil.example/') -and -not (Test-ExtraToolUrl 'https://ds4-windows.com/other') -and -not (Test-ExtraToolUrl 'file:///C:/x.exe') -and (Test-ExtraToolUrl 'https://ds4-windows.com/'))
Check 'extra tools: honest about risks (drivers, anti-cheat) and per device (Equalizer APO)' ((Get-ExtraTool 'ds4windows').Risks -match 'driver' -and (Get-ExtraTool 'equalizerapo').Caveat -match 'device' -and (Get-ExtraTool 'rewasd').Price -match 'Paid')
$script:ExtraToolsFakePaths = @{}
Check 'extra tools: nothing found -> Not found' ((Get-ExtraToolState 'equalizerapo').State -eq 'Not found' -and -not (Test-ExtraToolInstalled 'ds4windows'))
$script:ExtraToolsFakePaths = @{ '%ProgramFiles%\EqualizerAPO\Configurator.exe' = $true; '%ProgramFiles%\reWASD\reWASD.exe' = $true }
Check 'extra tools: an installed copy is seen (fake disk)' ((Get-ExtraToolState 'equalizerapo').State -eq 'Installed' -and (Get-ExtraToolState 'rewasd').State -eq 'Installed' -and (Get-ExtraToolState 'ds4windows').State -eq 'Not found')
Check 'extra tools: a need is met by any of its tools (drift: reWASD counts), a missing one names the tool to show' ($null -eq (Get-ExtraToolMissing 'drift') -and $null -eq (Get-ExtraToolMissing 'bass'))
$script:ExtraToolsFakePaths = @{}
Check 'extra tools: need not met -> the tool to show (drift = DS4Windows, bass = Equalizer APO)' ((Get-ExtraToolMissing 'drift').Id -eq 'ds4windows' -and (Get-ExtraToolMissing 'bass').Id -eq 'equalizerapo' -and $null -eq (Get-ExtraToolMissing 'unknown'))
$script:ExtraToolsFakePaths = $null
$script:ExtraToolsOpened = @(); $script:ExtraToolsPrompted = @()
Check 'extra tools: Open-ExtraToolPage records and never starts the browser while headless' ((Open-ExtraToolPage 'equalizerapo') -and @($script:ExtraToolsOpened) -contains 'equalizerapo' -and -not (Open-ExtraToolPage 'nope'))
$script:ExtraToolsFakePaths = @{}
Check 'extra tools: the gate shows the prompt (recorded, no dialog) and says no when the tool is missing' (-not (Invoke-ExtraToolGate 'bass') -and @($script:ExtraToolsPrompted) -contains 'equalizerapo' -and @($script:ExtraToolsOpened).Count -eq 1)
$script:ExtraToolsFakePaths = $null
$pt = Get-ExtraToolPromptText (Get-ExtraTool 'equalizerapo') 'Bass boost needs it.'
Check 'extra tools: prompt text is short = why, one line on the tool, where the steps and risks are, nothing installed' ($pt -match 'Bass boost needs it' -and $pt -match 'Equalizer' -and $pt -match 'Steps and risks' -and $pt -match 'installs nothing' -and $pt.Length -lt 220)
$srcTools = [IO.File]::ReadAllText((Join-Path $script:Root 'src\v2\core\ExtraTools.ps1')) + [IO.File]::ReadAllText((Join-Path $script:Root 'src\v2\app\ExtraToolsPage.ps1'))
Check 'extra tools: no download or install call anywhere (only Start-Process of the table address on a click)' ($srcTools -notmatch 'Invoke-WebRequest|DownloadFile|DownloadString|Start-BitsTransfer|winget install[^'']*\)\s*\|' -and ([regex]::Matches($srcTools, 'Start-Process')).Count -eq 1)

# ---------- Drift counter model ----------
$d = New-DefaultSettings
Check 'drift: settings declared (off, zone 5, no pads, no button map)' ($d.padDriftOn -eq $false -and $d.padDriftIgnore -eq 5 -and @($d.padDriftSlots).Count -eq 0 -and $null -eq $d.padButtonMap)
$sl = @(ConvertTo-DriftSlots @([pscustomobject]@{ slot = 1; offX = 9999; offY = -9999; ignore = 99; at = 'x;rm' }, [pscustomobject]@{ slot = 1; offX = 1 }, [pscustomobject]@{ slot = 7 }, 'junk', 5, @{ slot = 0; offX = 20; offY = -10; ignore = 3; at = '2026-01-02T03:04:05' }))
Check "drift: slots rebuilt and clamped, duplicates / bad slots dropped ($($sl.Count))" ($sl.Count -eq 2 -and $sl[0].slot -eq 0 -and $sl[1].slot -eq 1 -and $sl[1].offX -eq 500 -and $sl[1].offY -eq -500 -and $sl[1].ignore -eq 20 -and $sl[1].at -eq '' -and $sl[0].at -eq '2026-01-02T03:04:05')
$rng = New-Object Random 7
$xs = @(1..60 | ForEach-Object { 0.07 + ($rng.NextDouble() - 0.5) * 0.01 }); $ys = @(1..60 | ForEach-Object { -0.03 + ($rng.NextDouble() - 0.5) * 0.01 })
$m = Get-DriftFixFromSamples $xs $ys
Check "drift: measure finds the resting spot (off $($m.OffX)/$($m.OffY), zone $($m.Ignore)%)" ($m -and [Math]::Abs($m.OffX - 70) -le 5 -and [Math]::Abs($m.OffY + 30) -le 5 -and $m.Ignore -ge 2 -and $m.Ignore -le 4 -and -not $m.TooBig -and -not $m.Moved)
Check 'drift: too few readings -> nothing' ($null -eq (Get-DriftFixFromSamples @(0.1) @(0.1)))
$mv = Get-DriftFixFromSamples @(1..30 | ForEach-Object { $_ / 30.0 }) @(1..30 | ForEach-Object { 0 })
Check 'drift: a stick that moved is told to measure again' ($mv.Moved -and (Get-DriftFixSummary $mv) -match 'moved')
$big = Get-DriftFixFromSamples @(1..30 | ForEach-Object { 0.5 }) @(1..30 | ForEach-Object { 0.0 })
Check 'drift: 50% off centre is too much for software' ($big.TooBig -and (Get-DriftFixSummary $big) -match 'repair')
$keepDrift = @{ on = $script:Store.settings.padDriftOn; slots = $script:Store.settings.padDriftSlots }
Set-DriftFixSlot 2 $m -NoSave
Check 'drift: Set-DriftFixSlot stores one entry per controller, Remove forgets it' ((Get-DriftFixSlot 2).offX -eq $m.OffX -and @(Get-DriftFixSlots).Count -eq 1 -and $(Remove-DriftFixSlot 2; @(Get-DriftFixSlots).Count -eq 0))
Set-DriftFixIgnore 99; $z1 = Get-DriftFixIgnore; Set-DriftFixIgnore -4; $z2 = Get-DriftFixIgnore; Set-DriftFixOn $true
Check 'drift: ignore zone clamped 0..20, master switch stored' ($z1 -eq 20 -and $z2 -eq 0 -and (Get-DriftFixOn)); Set-DriftFixIgnore 5; Set-DriftFixOn $false
$script:Store.settings.padDriftOn = $keepDrift.on; $script:Store.settings.padDriftSlots = $keepDrift.slots

# ---------- Fortnite controller buttons (synthetic ClientSettings.Sav in the temp folder) ----------
$zp = Join-Path $tmp 'padsav'; New-Item -ItemType Directory -Force $zp | Out-Null
$padSav = [byte[]]((New-KeySection 'Invalid') + (New-KeyRec 'Fire' 'LeftMouseButton' 'None') + (New-KeyRec 'Crouch' 'Gamepad_FaceButton_Right' 'None') + (New-KeySection 'Athena') +
    (New-KeyRec 'GamepadJump' 'Gamepad_FaceButton_Bottom' 'None') + (New-KeyRec 'Reload' 'Gamepad_FaceButton_Left' 'None') +
    (New-SavFStr 'CustomGamepadActionBindings') + (New-KeyRec 'Fire' 'Gamepad_RightTrigger' 'None') + (New-KeyRec 'GamepadBuildingSlot1' 'Gamepad_LeftShoulder' 'None') + (New-KeyRec 'Crouch' 'Gamepad_RightThumbstick' 'None') +
    (New-SavFStr 'ControllerSettings') + (New-KeyRec 'Target' 'Gamepad_LeftTrigger' 'None'))
$psav = Join-Path $zp 'ClientSettings.Sav'; [IO.File]::WriteAllBytes($psav, $padSav)
$ph = (Get-FileHash $psav).Hash
$pr = Read-FortniteGamepadBindings $psav
$cmb = { param($id) if ($pr.Buttons.Contains($id)) { @($pr.Buttons[$id].Combat) -join ',' } else { '' } }
Check "pad buttons: read ($($pr.Message))" ($pr.Ok -and $pr.Found -ge 5)
Check 'pad buttons: the player''s own list wins (Fire = RT, Crouch = R3), defaults fill the rest (Jump = bottom, Reload = left)' ((& $cmb 'RT') -eq 'Fire' -and (& $cmb 'R3') -eq 'Crouch' -and (& $cmb 'A') -eq 'Jump' -and (& $cmb 'X') -eq 'Reload' -and (& $cmb 'B') -eq '')
Check 'pad buttons: building actions are kept apart (LB: build Wall)' ($pr.Buttons['LB'].Build -contains 'Wall' -and @($pr.Buttons['LB'].Combat).Count -eq 0)
Check 'pad buttons: the .sav is never written' ((Get-FileHash $psav).Hash -eq $ph)
Check 'pad buttons: layout names (Xbox A / PlayStation Cross / Switch B)' ((Get-PadButtonLabel 'A' 'xbox') -eq 'A' -and (Get-PadButtonLabel 'A' 'playstation') -eq 'Cross' -and (Get-PadButtonLabel 'A' 'switch') -eq 'B' -and (Get-PadButtonLabel 'RT' 'playstation') -eq 'R2')
$pl = @(Get-FortniteGamepadLines $pr 'playstation')
Check "pad buttons: readable lines ($($pl -join ' | '))" ($pl -contains 'Cross: Jump' -and $pl -contains 'R2: Fire')
$pn = Read-FortniteGamepadBindings (Join-Path $zp 'none.Sav')
Check 'pad buttons: no file -> one clear line' (-not $pn.Ok -and $pn.Message -match 'not found')
$keepMap = $script:Store.settings.padButtonMap
$env:TRYHARD_KEYS_FILE = $psav
$cp = Copy-FortnitePadButtons 'playstation'
Remove-Item Env:\TRYHARD_KEYS_FILE
Check 'pad buttons: Copy stores the map (layout PlayStation) and returns lines' ($cp.Ok -and $cp.Map.layout -eq 'playstation' -and (Get-PadButtonMap).combat.RT -eq 'Fire' -and @($cp.Lines).Count -ge 5 -and (Get-PadButtonMapLines) -contains 'R2: Fire')
Check 'pad buttons: layout can change without reading again; overlay style PlayStation = 1, Xbox = 0' ((Set-PadButtonLayout 'xbox').layout -eq 'xbox' -and (Get-PadButtonMapLines) -contains 'RT: Fire' -and (Get-PadOverlayOpt 'playstation') -eq 1 -and (Get-PadOverlayOpt 'xbox') -eq 0 -and (Get-PadOverlayOpt 'switch') -eq 0)
$hm = ConvertTo-PadButtonMap ([pscustomobject]@{ layout = 'evil'; at = 'x;y'; combat = [pscustomobject]@{ A = 'Jump'; B = '<script>'; ZZ = 'x'; RT = ('x' * 200) }; build = $null })
Check 'pad buttons: a hostile map is rebuilt (layout xbox, no markup, unknown buttons dropped)' ($hm.layout -eq 'xbox' -and $hm.at -eq '' -and $hm.combat.A -eq 'Jump' -and -not $hm.combat.PSObject.Properties['B'] -and -not $hm.combat.PSObject.Properties['ZZ'] -and $null -eq (ConvertTo-PadButtonMap 'text') -and $null -eq (ConvertTo-PadButtonMap ([pscustomobject]@{ combat = $null })))
# backup round trip of the two new settings
$script:Store.settings.padDriftSlots = @(ConvertTo-DriftSlots @([pscustomobject]@{ slot = 0; offX = 40; offY = -20; ignore = 4 }))
$bf = Join-Path $zp 'pad.fcbackup'
$ex = Export-AppBackup $bf
$rb = Read-AppBackup $bf
Check "backup: padDriftSlots and padButtonMap are exported and read back ($($rb.Message))" ($ex.Ok -and $rb.Ok -and [IO.File]::ReadAllText($bf) -match 'padDriftSlots' -and [IO.File]::ReadAllText($bf) -match 'padButtonMap')
$script:Store.settings.padDriftSlots = @(); $script:Store.settings.padButtonMap = $null
[void](Import-AppBackup $rb.Backup 'merge')
Check 'backup: import brings the drift measure and the button map back' ((Get-DriftFixSlot 0).offX -eq 40 -and (Get-PadButtonMap).combat.RT -eq 'Fire')
$script:Store.settings.padDriftSlots = @(); $script:Store.settings.padButtonMap = $keepMap; Save-Store

# ---------- Decor: simple animations (model) ----------
$di = New-DecorItem ([pscustomobject]@{ kind = 'text'; text = 'hi'; enter = 'slide'; exit = 'fade'; enterMs = 5; exitMs = 99999; slideFrom = 'left' }) 'd1'
Check "decor: enter / exit / durations / side kept and clamped ($($di.enter) $($di.exit) $($di.enterMs) $($di.exitMs) $($di.slideFrom))" ($di.enter -eq 'slide' -and $di.exit -eq 'fade' -and $di.enterMs -eq 100 -and $di.exitMs -eq 2000 -and $di.slideFrom -eq 'left')
$dj = New-DecorItem ([pscustomobject]@{ kind = 'text'; text = 'hi'; enter = 'explode'; exit = 5; slideFrom = 'up' }) 'd2'
Check 'decor: unknown animation names fall back (none, none, bottom, 450 / 350 ms)' ($dj.enter -eq 'none' -and $dj.exit -eq 'none' -and $dj.slideFrom -eq 'bottom' -and $dj.enterMs -eq 450 -and $dj.exitMs -eq 350)
Check 'decor: the simple lists are short (None, Fade, Slide, Pop; 4 sides), the advanced idle effects stay separate' (@($script:DecorEnterModes).Count -eq 4 -and @($script:DecorSlideModes).Count -eq 4 -and @($script:DecorIdleModes) -contains 'rainbow')

# ---------- Decor: video as a Decor picture (real ffmpeg when the PC has it; nothing else is touched) ----------
$vw = Join-Path $tmp 'video'; New-Item -ItemType Directory -Force $vw | Out-Null
$vlines = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File (Join-Path $PSScriptRoot 'StickToolsVideo.ps1') -Root $script:Root -Work $vw 2>&1 | ForEach-Object { [string]$_ })
$vn = 0
foreach ($ln in $vlines) { if ($ln -match '^ok (.+)$') { Check $Matches[1] $true; $vn++ } elseif ($ln -match '^FAIL (.+)$') { Check $Matches[1] $false; $vn++ } }
if ($vn -lt 1) { Check "video tests ran ($vn results): $(($vlines | Select-Object -Last 3) -join ' / ')" $false }
Check 'video: the formats are mp4, webm, wmv handled by one picker, gif / png are not videos' ((Test-DecorVideoPath 'a.MP4') -and (Test-DecorVideoPath 'a.webm') -and (Test-DecorVideoPath 'a.wmv') -and -not (Test-DecorVideoPath 'a.gif') -and -not (Test-DecorVideoPath 'a.png'))
$ffNo = Join-Path $tmp 'no-ffmpeg-here.exe'
$vf0 = Join-Path $tmp 'x.mp4'; [IO.File]::WriteAllBytes($vf0, [byte[]](1..100))
$rno = ConvertFrom-DecorVideo $vf0 $ffNo
Check "video: a missing decoder is said cleanly ($($rno.Message))" (-not $rno.Ok -and $rno.Message -match 'ffmpeg')
Remove-DecorUnusedFiles | Out-Null

$script:Headless = $stKeepHeadless
