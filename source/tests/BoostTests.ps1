# Optimization > Boost / Scan / Clean up (src\core\Boost.ps1).
# Dot-sourced by Run-Tests.ps1 (needs Check, $tmp, Performance.ps1 + Optimize.ps1 + Boost.ps1 loaded).
# EVERYTHING is fake: registry = a hashtable, powercfg = a fake plan table, mouse = an array, services = a hashtable.
# No real registry value, power setting, service, process or mouse setting is read or changed. Files go to $tmp.

$realBoostIO = $script:BoostIO.Clone()
$realTargetIO3 = $script:PerfTargetIO.Clone()
$script:BFakeNow = [datetime]'2026-12-05 21:00:00'

function Get-FakePowerText([string]$Scheme, [string]$Sub, [string]$Setting) {
    $v = $script:FakePower["$Scheme|$Setting"]
    if ($null -eq $v) { return 'Paramètres non valides.' }
    # French powercfg output: the words are translated, the numbers are not
    "GUID du mode de gestion de l'alimentation : $Scheme  (Utilisation normale)`n  GUID du sous-groupe : $Sub`n    GUID du paramètre d'alimentation : $Setting  (Etat minimal du processeur)`n      Paramètre minimal possible : 0x00000000`n      Paramètre maximal possible : 0x00000064`n      Incrément des paramètres possibles : 0x00000001`n      Index de paramètres d'alimentation CA actuel : 0x$('{0:x8}' -f $v)`n      Index de paramètres d'alimentation CC actuel : 0x$('{0:x8}' -f ($v + 3))"
}

function Reset-BoostTest {
    $script:Store = New-DefaultStore
    $script:BoostState = $null; $script:BoostTried = @{}; $script:BoostRetryAt = @{}; $script:BoostHold = $false; $script:BoostOn = $false
    $script:PerfSessionOn = $false; $script:Headless = $false
    Remove-Item (Get-BoostFile) -Force -ErrorAction SilentlyContinue
    $script:FakeReg = @{}
    $script:FakeActiveScheme = '381b4222-f694-41f0-9685-ff5bb260df2e'
    $script:FakePower = @{ "381b4222-f694-41f0-9685-ff5bb260df2e|893dee8e-2bef-41e0-89c6-b55d0929964c" = 5; "381b4222-f694-41f0-9685-ff5bb260df2e|0cc5b647-c1df-4637-891a-dec35c318583" = 10; "381b4222-f694-41f0-9685-ff5bb260df2e|48e6b7a6-50f5-4782-a5d4-53bb8f07e226" = 1 }
    $script:FakeMouse = @(6, 10, 1)
    $script:FakeSvc = @{ wuauserv = 'Running'; DoSvc = 'Stopped'; WSearch = 'Running' }
    $script:FakeAdmin = $false
    $script:FakeRunning = $false
    $script:BCalls = New-Object Collections.Generic.List[string]
    $script:BFileAtWrite = $null
    $script:BoostIO = $realBoostIO.Clone()
    foreach ($k in @($script:BoostIO.Keys)) { $script:BoostIO[$k] = [scriptblock]::Create("throw 'real $k called in a test'") }
    $script:BoostIO.IsAdmin = { $script:FakeAdmin }
    $script:BoostIO.Now = { $script:BFakeNow }
    $script:BoostIO.RegRead = { param($k, $n) $script:FakeReg["$k|$n"] }
    $script:BoostIO.RegWrite = { param($k, $n, $v) if (-not $script:BFileAtWrite) { $script:BFileAtWrite = [IO.File]::ReadAllText((Get-BoostFile)) }; $script:BCalls.Add("regw $n=$v"); $script:FakeReg["$k|$n"] = [int]$v }
    $script:BoostIO.RegDelete = { param($k, $n) $script:BCalls.Add("regd $n"); $script:FakeReg.Remove("$k|$n") }
    $script:BoostIO.RegNames = { param($k) @($script:FakeReg.Keys | Where-Object { $_ -like "$k|*" } | ForEach-Object { $_.Substring($k.Length + 1) }) }
    $script:BoostIO.PowerActive = { "GUID du mode de gestion de l'alimentation : $($script:FakeActiveScheme)  (Utilisation normale)" }
    $script:BoostIO.PowerQuery = { param($s, $sub, $set) Get-FakePowerText $s $sub $set }
    $script:BoostIO.PowerSetAc = { param($s, $sub, $set, $v) if (-not $script:BFileAtWrite) { $script:BFileAtWrite = [IO.File]::ReadAllText((Get-BoostFile)) }; $script:BCalls.Add("pset $($set.Substring(0, 8))=$v"); if ($script:FakePowerRefuse) { return $false }; $script:FakePower["$s|$set"] = [int]$v; $true }
    $script:BoostIO.PowerApply = { param($s) $script:BCalls.Add("papply $($s.Substring(0, 8))"); $true }
    $script:BoostIO.MouseGet = { , @($script:FakeMouse) }
    $script:BoostIO.MouseSet = { param($a, $b, $c) $script:BCalls.Add("mouse $a,$b,$c"); $script:FakeMouse = @($a, $b, $c); $true }
    $script:BoostIO.SvcStatus = { param($n) [string]$script:FakeSvc[$n] }
    $script:BoostIO.SvcStop = { param($n) $script:BCalls.Add("stop $n"); if ($n -eq $script:FakeSvcRefuse) { throw 'Access is denied' }; $script:FakeSvc[$n] = 'Stopped'; $true }
    $script:BoostIO.SvcStart = { param($n) $script:BCalls.Add("start $n"); $script:FakeSvc[$n] = 'Running'; $true }
    $script:FakePowerRefuse = $false; $script:FakeSvcRefuse = ''
    $script:PerfTargetIO.Running = { param($n) [bool]$script:FakeRunning }
}

try {
    Write-Host "Boost: defaults" -ForegroundColor Cyan
    Reset-BoostTest
    $ds = New-DefaultSettings
    Check 'every Boost switch off by default' (-not ($ds.boostCpuMin -or $ds.boostCores -or $ds.boostPointer -or $ds.boostUsb -or $ds.boostGameMode -or $ds.boostCapture -or $ds.boostUpdates -or $ds.boostIndex))
    $m = Merge-Settings ([pscustomobject]@{ boostCpuMin = $true; boostCapture = $true })
    Check 'Boost switches kept on reload (Merge-Settings)' ($m.boostCpuMin -and $m.boostCapture -and -not $m.boostCores)
    Check 'every tweak has a declared setting' (@($script:BoostTweaks.Keys | Where-Object { -not $ds.PSObject.Properties[$script:BoostTweaks[$_].Setting] }).Count -eq 0)
    $r = Sync-Boost $true
    Check 'nothing switched on: nothing touched while playing' ($script:BCalls.Count -eq 0 -and -not (Test-BoostSnapshot) -and $r.Ok)

    Write-Host "Boost: power plan values (fake powercfg, French output)" -ForegroundColor Cyan
    Check 'AC value read from translated output' ((Get-BoostPowerAc '381b4222-f694-41f0-9685-ff5bb260df2e' $script:BoostSubCpu '893dee8e-2bef-41e0-89c6-b55d0929964c') -eq 5)
    Check 'unknown setting: null, not a guess' ($null -eq (Get-BoostPowerAc '381b4222-f694-41f0-9685-ff5bb260df2e' $script:BoostSubCpu '11111111-2222-3333-4444-555555555555'))
    $script:Store.settings.boostCpuMin = $true; $script:Store.settings.boostCores = $true
    $r = Sync-Boost $true
    Check "CPU clocks + cores: AC values set to 100 ($($script:BCalls -join ', '))" ($r.Changed -and $script:FakePower["381b4222-f694-41f0-9685-ff5bb260df2e|893dee8e-2bef-41e0-89c6-b55d0929964c"] -eq 100 -and $script:FakePower["381b4222-f694-41f0-9685-ff5bb260df2e|0cc5b647-c1df-4637-891a-dec35c318583"] -eq 100 -and ($script:BCalls -contains 'papply 381b4222'))
    Check 'saved BEFORE the change (scheme + original value)' ($script:BFileAtWrite -match '381b4222' -and $script:BFileAtWrite -match '"ac":5')
    Check 'only AC (mains power): nothing else written' (@($script:BCalls | Where-Object { $_ -like 'pset*' }).Count -eq 2)
    $n = $script:BCalls.Count; [void](Sync-Boost $true)
    Check 'already applied: nothing done again' ($script:BCalls.Count -eq $n)
    $script:BoostState = $null
    Check 'snapshot found again after a crash (file) and seen by Test-PerfSnapshot' ((Test-BoostSnapshot) -and (Test-PerfSnapshot) -and (Get-BoostPart 'cpuMin').ac -eq 5)
    $r = Stop-PerfSession
    Check "Back to normal: original values back ($($r.Messages -join ' | '))" ($script:FakePower["381b4222-f694-41f0-9685-ff5bb260df2e|893dee8e-2bef-41e0-89c6-b55d0929964c"] -eq 5 -and $script:FakePower["381b4222-f694-41f0-9685-ff5bb260df2e|0cc5b647-c1df-4637-891a-dec35c318583"] -eq 10 -and -not (Test-BoostSnapshot) -and -not (Test-Path (Get-BoostFile)))
    # plan switched meanwhile (High performance on Activate): the original plan's value is restored by its GUID, not applied
    [void](Sync-Boost $true); $script:FakeActiveScheme = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'; $script:BCalls.Clear()
    [void](Restore-BoostAll)
    Check "other plan active now: value restored on the original plan, that plan not re-activated ($($script:BCalls -join ', '))" ($script:FakePower["381b4222-f694-41f0-9685-ff5bb260df2e|893dee8e-2bef-41e0-89c6-b55d0929964c"] -eq 5 -and -not ($script:BCalls -match 'papply'))
    $script:FakeActiveScheme = '381b4222-f694-41f0-9685-ff5bb260df2e'
    # already 100 (High performance plan): nothing saved, nothing written
    Reset-BoostTest; $script:Store.settings.boostCpuMin = $true
    $script:FakePower["381b4222-f694-41f0-9685-ff5bb260df2e|893dee8e-2bef-41e0-89c6-b55d0929964c"] = 100
    $r = Sync-Boost $true
    Check 'already 100 %: left alone, no snapshot' ($script:BCalls.Count -eq 0 -and -not (Test-BoostSnapshot) -and ($r.Messages -join ' ') -match 'already')
    # changed by the user meanwhile
    Reset-BoostTest; $script:Store.settings.boostCpuMin = $true; [void](Sync-Boost $true)
    $script:FakePower["381b4222-f694-41f0-9685-ff5bb260df2e|893dee8e-2bef-41e0-89c6-b55d0929964c"] = 50; $script:BCalls.Clear()
    $r = Sync-Boost $false
    Check 'changed by hand while playing: left as is' ($script:BCalls.Count -eq 0 -and -not (Test-BoostSnapshot) -and ($r.Messages -join ' ') -match 'meanwhile')
    # Windows refuses: no snapshot kept, tried once per session
    Reset-BoostTest; $script:Store.settings.boostCpuMin = $true; $script:FakePowerRefuse = $true
    $r = Sync-Boost $true; [void](Sync-Boost $true); [void](Sync-Boost $true)
    Check "refused: reported, nothing kept, not retried every tick ($(@($script:BCalls | Where-Object { $_ -like 'pset*' }).Count) tries)" (-not $r.Ok -and -not (Test-BoostSnapshot) -and @($script:BCalls | Where-Object { $_ -like 'pset*' }).Count -eq 1)
    [void](Sync-Boost $false); $script:FakePowerRefuse = $false; [void](Sync-Boost $true)
    Check 'new play session: tried again' ((Test-BoostSnapshot))
    # restore refused: kept for later, retried after a minute only
    $script:FakePowerRefuse = $true; $script:BCalls.Clear()
    $r = Sync-Boost $false; [void](Sync-Boost $false)
    Check 'restore refused: kept for later, one try per minute' (-not $r.Ok -and (Test-BoostSnapshot) -and @($script:BCalls | Where-Object { $_ -like 'pset*' }).Count -eq 1)
    $script:FakePowerRefuse = $false; $script:BFakeNow = $script:BFakeNow.AddSeconds(61); [void](Sync-Boost $false)
    Check 'a minute later: restored' (-not (Test-BoostSnapshot) -and $script:FakePower["381b4222-f694-41f0-9685-ff5bb260df2e|893dee8e-2bef-41e0-89c6-b55d0929964c"] -eq 5)
    # tampered file: never reaches powercfg
    Reset-BoostTest
    [IO.File]::WriteAllText((Get-BoostFile), '{"cpuMin":{"scheme":"x; calc.exe","ac":5},"cores":{"scheme":"381b4222-f694-41f0-9685-ff5bb260df2e","ac":"lots"},"usb":{"scheme":"381b4222-f694-41f0-9685-ff5bb260df2e","ac":999},"evil":{"scheme":"381b4222-f694-41f0-9685-ff5bb260df2e","ac":1}}')
    $script:BoostState = $null
    Check 'tampered boost.json: bad GUID, bad numbers, unknown keys dropped' (-not (Test-BoostSnapshot))
    [void](Restore-BoostAll)
    Check 'tampered boost.json: nothing passed to powercfg' ($script:BCalls.Count -eq 0)

    Write-Host "Boost: registry values (fake registry)" -ForegroundColor Cyan
    Reset-BoostTest; $script:Store.settings.boostGameMode = $true; $script:Store.settings.boostCapture = $true
    $r = Sync-Boost $true
    Check 'Game Mode missing (= on) and recording missing (= off): Windows defaults, nothing written' ($script:BCalls.Count -eq 0 -and -not (Test-BoostSnapshot))
    Reset-BoostTest; $script:Store.settings.boostGameMode = $true; $script:Store.settings.boostCapture = $true
    $script:FakeReg["$($script:BoostBarKey)|AutoGameModeEnabled"] = 0; $script:FakeReg["$($script:BoostDvrKey)|HistoricalCaptureEnabled"] = 1
    $r = Sync-Boost $true
    Check "Game Mode turned on, recording off ($($script:BCalls -join ', '))" ($script:FakeReg["$($script:BoostBarKey)|AutoGameModeEnabled"] -eq 1 -and $script:FakeReg["$($script:BoostDvrKey)|HistoricalCaptureEnabled"] -eq 0)
    Check 'saved before writing' ($script:BFileAtWrite -match 'gameMode' -and $script:BFileAtWrite -match '"existed":true')
    [void](Sync-Boost $false)
    Check 'game closed: both values back' ($script:FakeReg["$($script:BoostBarKey)|AutoGameModeEnabled"] -eq 0 -and $script:FakeReg["$($script:BoostDvrKey)|HistoricalCaptureEnabled"] -eq 1 -and -not (Test-BoostSnapshot))
    # missing value before: deleted again
    Reset-BoostTest; $script:Store.settings.boostGameMode = $true
    $script:FakeReg["$($script:BoostBarKey)|AutoGameModeEnabled"] = 0; [void](Sync-Boost $true)
    (Get-BoostState)['gameMode'] = [pscustomobject]@{ existed = $false; value = 1 }; [void](Sync-Boost $false)
    Check 'value that did not exist: removed again' (-not $script:FakeReg.ContainsKey("$($script:BoostBarKey)|AutoGameModeEnabled") -and ($script:BCalls -contains 'regd AutoGameModeEnabled'))
    # changed meanwhile
    Reset-BoostTest; $script:Store.settings.boostCapture = $true
    $script:FakeReg["$($script:BoostDvrKey)|HistoricalCaptureEnabled"] = 1; [void](Sync-Boost $true)
    $script:FakeReg["$($script:BoostDvrKey)|HistoricalCaptureEnabled"] = 1; $script:BCalls.Clear(); [void](Sync-Boost $false)
    Check 'turned back on by hand while playing: left as is' ($script:BCalls.Count -eq 0 -and -not (Test-BoostSnapshot))

    Write-Host "Boost: mouse acceleration (fake, in memory)" -ForegroundColor Cyan
    Reset-BoostTest; $script:Store.settings.boostPointer = $true
    [void](Sync-Boost $true)
    Check "acceleration off, thresholds kept ($($script:BCalls -join ', '))" (($script:FakeMouse -join ',') -eq '6,10,0' -and (Get-BoostPart 'pointer'))
    [void](Sync-Boost $false)
    Check 'restored exactly' (($script:FakeMouse -join ',') -eq '6,10,1' -and -not (Test-BoostSnapshot))
    $script:FakeMouse = @(0, 0, 0); $script:BCalls.Clear(); [void](Sync-Boost $true)
    Check 'already off: nothing changed' ($script:BCalls.Count -eq 0 -and -not (Test-BoostSnapshot))
    $script:FakeMouse = @(6, 10, 1); $script:BoostTried = @{}; [void](Sync-Boost $true); $script:FakeMouse = @(6, 10, 1); $script:BCalls.Clear(); [void](Sync-Boost $false)
    Check 'turned on by hand meanwhile: left as is' ($script:BCalls.Count -eq 0 -and -not (Test-BoostSnapshot))
    Check 'tampered mouse snapshot refused' ($null -eq (ConvertTo-BoostPart 'pointer' ([pscustomobject]@{ orig = @(6, 99, 1) })) -and $null -eq (ConvertTo-BoostPart 'pointer' ([pscustomobject]@{ orig = @(6, 10, 0) })))

    Write-Host "Boost: services (fake, admin only)" -ForegroundColor Cyan
    Reset-BoostTest; $script:Store.settings.boostUpdates = $true; $script:Store.settings.boostIndex = $true
    $r = Sync-Boost $true
    Check 'not admin: no service touched, said once' ($script:BCalls.Count -eq 0 -and ($r.Messages -join ' ') -match 'administrator')
    Check 'not admin: rows locked for the page' (@(Get-BoostRows | Where-Object { $_.Locked }).Count -eq 2)
    $script:FakeAdmin = $true; $script:BoostTried = @{}; [void](Sync-Boost $true)
    Check "admin: only the running services stopped ($($script:BCalls -join ', '))" (($script:BCalls -join ',') -eq 'stop wuauserv,stop WSearch' -and $script:FakeSvc.DoSvc -eq 'Stopped' -and ((@((Get-BoostPart 'updates').stopped)) -join ',') -eq 'wuauserv')
    $script:BCalls.Clear(); [void](Sync-Boost $false)
    Check "game closed: exactly those started again ($($script:BCalls -join ', '))" (($script:BCalls -join ',') -eq 'start wuauserv,start WSearch' -and $script:FakeSvc.DoSvc -eq 'Stopped' -and -not (Test-BoostSnapshot))
    $script:FakeSvc.DoSvc = 'Running'; $script:FakeSvcRefuse = 'DoSvc'; $script:BCalls.Clear(); $script:Store.settings.boostIndex = $false
    $r = Sync-Boost $true
    Check 'one service refused: the other one paused, refusal reported, refused one never restarted' (-not $r.Ok -and ((@((Get-BoostPart 'updates').stopped)) -join ',') -eq 'wuauserv')
    $script:FakeSvc.wuauserv = 'Running'; $script:BCalls.Clear(); [void](Sync-Boost $false)
    Check 'service already back on its own: not started twice' ($script:BCalls.Count -eq 0 -and -not (Test-BoostSnapshot))
    $script:FakeSvcRefuse = ''; $script:FakeSvc.wuauserv = 'Running'; $script:BoostTried = @{}; [void](Sync-Boost $true); $script:FakeAdmin = $false
    $r = Restore-BoostAll
    Check 'restore without admin: kept for later' ((Test-BoostSnapshot) -and -not $r.Ok)
    $script:FakeAdmin = $true; [void](Restore-BoostAll)
    Check 'restore with admin: done' (-not (Test-BoostSnapshot))
    Check 'tampered service list: unknown names dropped' ($null -eq (ConvertTo-BoostPart 'updates' ([pscustomobject]@{ stopped = @('WinDefend', 'x; y') })))

    Write-Host "Boost: play session (Tryhard on / game running / Back to normal / quit)" -ForegroundColor Cyan
    Reset-BoostTest; $script:Store.settings.boostCpuMin = $true
    Invoke-BoostTick
    Check 'not playing: nothing applied' (-not (Test-BoostSnapshot))
    $script:FakeRunning = $true; Invoke-BoostTick
    Check 'P1-2: the game alone (not Active with PC boost) applies nothing' (-not (Test-BoostSnapshot))
    $script:FakeRunning = $false; Invoke-BoostTick
    $script:PerfSessionOn = $true; Invoke-BoostTick
    Check 'PC boost session on: applied' (Test-BoostSnapshot)
    $script:PerfSessionOn = $false; Invoke-BoostTick
    Check 'PC boost session off: restored' (-not (Test-BoostSnapshot) -and $script:FakePower["381b4222-f694-41f0-9685-ff5bb260df2e|893dee8e-2bef-41e0-89c6-b55d0929964c"] -eq 5)
    $oldCur = $script:Cur; $script:Store.state.active = $true
    $script:Cur = New-Profile -Name 'bt'
    $pbOn = Test-BoostPlaying $false   # boostCpuMin is armed (the CPU clocks module)
    $script:Store.settings.boostCpuMin = $false
    Check "0.9.2: Active + a PC boost module armed is the master (restart while Active); none armed = nothing" ($pbOn -and -not (Test-BoostPlaying $true))
    $script:Store.settings.boostCpuMin = $true
    $script:Store.state.active = $false; $script:Cur = $oldCur
    $r = Start-PerfSession
    Check 'Tryhard mode on (Start-PerfSession): applied, said in the result' ((Test-BoostSnapshot) -and ($r.Messages -join ' ') -match 'Keep CPU clocks up')
    $script:FakeRunning = $true
    [void](Stop-PerfSession)
    Check 'Back to normal while the game runs: restored' (-not (Test-BoostSnapshot) -and $script:BoostHold)
    Invoke-BoostTick
    Check '... and not re-applied until the game closes' (-not (Test-BoostSnapshot))
    $script:FakeRunning = $false; Invoke-BoostTick; $script:FakeRunning = $true; [void](Start-PerfSession)
    Check 'next Activate: applied again' (Test-BoostSnapshot)
    Close-BoostSession
    Check 'FastConfig quits: restored' (-not (Test-BoostSnapshot))
    $script:FakeRunning = $false
    $script:Headless = $true; $script:BCalls.Clear(); $script:PerfSessionOn = $true
    [void](Sync-Boost $true); [void](Update-BoostNow); Invoke-BoostTick
    Check 'preview / click harness (Headless): never touches anything' ($script:BCalls.Count -eq 0 -and -not (Test-BoostSnapshot))
    $script:Headless = $false; $script:PerfSessionOn = $false

    Write-Host "Boost: Recommended / Undo all" -ForegroundColor Cyan
    Reset-BoostTest
    $script:FakeReg["$($script:BoostBarKey)|AutoGameModeEnabled"] = 0
    $r = Invoke-BoostRecommended
    $on = @(Get-BoostRows | Where-Object { $_.On } | ForEach-Object { $_.Key })
    Check "Recommended: the safe set only ($($on -join ','))" (($on -join ',') -eq 'cpuMin,cores,gameMode,capture')
    Check 'Recommended while not playing: nothing changed yet' (-not (Test-BoostSnapshot) -and $script:BCalls.Count -eq 0)
    $script:PerfSessionOn = $true; [void](Update-BoostNow)
    Check 'then playing: applied' ((Get-BoostPart 'cpuMin') -and (Get-BoostPart 'gameMode'))
    $script:Store.settings.boostPointer = $true; [void](Update-BoostNow)
    $r = Invoke-BoostUndoAll
    Check "Undo all: every switch off, everything back ($($r.Messages.Count) messages)" (@(Get-BoostRows | Where-Object { $_.On }).Count -eq 0 -and -not (Test-BoostSnapshot) -and $script:FakeReg["$($script:BoostBarKey)|AutoGameModeEnabled"] -eq 0 -and ($script:FakeMouse -join ',') -eq '6,10,1' -and $script:FakePower["381b4222-f694-41f0-9685-ff5bb260df2e|893dee8e-2bef-41e0-89c6-b55d0929964c"] -eq 5)
    $script:PerfSessionOn = $false

    Write-Host "Scan: what slows me down (fake data, read only)" -ForegroundColor Cyan
    Reset-BoostTest
    $procs = @(
        [pscustomobject]@{ Name = 'chrome'; Cpu = 6.0; Ram = 400MB; Title = 'Tab' }, [pscustomobject]@{ Name = 'chrome'; Cpu = 4.0; Ram = 300MB; Title = '' },
        [pscustomobject]@{ Name = 'Discord'; Cpu = 2.5; Ram = 250MB; Title = 'Discord' }, [pscustomobject]@{ Name = 'Idle'; Cpu = 90; Ram = 0; Title = '' },
        [pscustomobject]@{ Name = 'svchost'; Cpu = 0.2; Ram = 900MB; Title = '' }, [pscustomobject]@{ Name = 'bad|name'; Cpu = 50; Ram = 1; Title = '' })
    $rows = @(Get-BoostProcRows $procs 8)
    Check "heaviest apps grouped by name, Idle and odd names out ($(($rows | ForEach-Object { "$($_.Name):$([Math]::Round($_.Cpu))" }) -join ' '))" ($rows[0].Name -eq 'chrome' -and $rows[0].Count -eq 2 -and [Math]::Round($rows[0].Cpu) -eq 10 -and -not ($rows | Where-Object { $_.Name -eq 'Idle' -or $_.Name -like 'bad*' }) -and ($rows | Where-Object { $_.Name -eq 'svchost' }))
    $data = [pscustomobject]@{ Procs = $procs; Plan = [pscustomobject]@{ Guid = '381b4222-f694-41f0-9685-ff5bb260df2e'; Name = 'Balanced' }; GameMode = 0; Recording = 1; Mouse = @(6, 10, 1)
        Startup = @(1..9 | ForEach-Object { "app$_" }); Disk = [pscustomobject]@{ Name = 'C:'; Free = 9GB; Total = 500GB }; Memory = [pscustomobject]@{ FreeKb = 1GB / 1KB; TotalKb = 16GB / 1KB }; Hags = 2; Fso = $false; At = $script:BFakeNow }
    $c = @(Get-BoostChecks $data); $byKey = @{}; foreach ($x in $c) { $byKey[$x.Key] = $x }
    Check 'checks: balanced plan, Game Mode off, recording on, 9 startup apps, low disk, low RAM flagged' ($byKey.power.Level -eq 'warn' -and $byKey.gameMode.Level -eq 'warn' -and $byKey.capture.Level -eq 'warn' -and $byKey.startup.Level -eq 'warn' -and $byKey.disk.Level -eq 'warn' -and $byKey.ram.Level -eq 'warn')
    Check 'checks: a fix for each one that has a safe fix, GPU scheduling info only' ($byKey.power.Fix -eq 'power' -and $byKey.gameMode.Fix -eq 'gameMode' -and $byKey.capture.Fix -eq 'capture' -and $byKey.pointer.Fix -eq 'pointer' -and $byKey.disk.Fix -eq 'clean' -and -not $byKey.hags.Fix -and $byKey.hags.Value -eq 'On' -and -not $byKey.ram.Fix)
    Check 'checks: at most 9 rows (fits the card)' ($c.Count -le 9)
    [void](Invoke-BoostFix 'gameMode'); [void](Invoke-BoostFix 'capture'); [void](Invoke-BoostFix 'power')
    $c = @(Get-BoostChecks $data); $byKey = @{}; foreach ($x in $c) { $byKey[$x.Key] = $x }
    Check 'after Fix: the matching switches are on, rows turn green, no fix left' ((Test-BoostSetting 'gameMode') -and (Test-BoostSetting 'capture') -and $script:Store.settings.perfPower -and $byKey.gameMode.Level -eq 'good' -and -not $byKey.gameMode.Fix -and $byKey.power.Level -eq 'good')
    Check 'Fix only flips switches: nothing written while not playing' ($script:BCalls.Count -eq 0)
    $data2 = [pscustomobject]@{ Procs = @(); Plan = [pscustomobject]@{ Guid = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'; Name = 'High performance' }; GameMode = $null; Recording = $null; Mouse = @(0, 0, 0); Startup = @(); Disk = [pscustomobject]@{ Name = 'C:'; Free = 200GB; Total = 500GB }; Memory = [pscustomobject]@{ FreeKb = 8GB / 1KB; TotalKb = 16GB / 1KB }; Hags = $null; Fso = $true; At = $script:BFakeNow }
    $c = @(Get-BoostChecks $data2)
    Check 'healthy PC: all green or info, no fix but Startup apps' (@($c | Where-Object { $_.Level -eq 'warn' }).Count -eq 0 -and (($c | Where-Object { $_.Fix } | ForEach-Object { $_.Key }) -join ',') -eq 'startup' -and @($c | Where-Object { $_.Key -eq 'hags' })[0].Value -eq 'Not set')
    $script:Store.settings.optKill = $false
    $r1 = Add-BoostCloseApp 'Discord'; $r2 = Add-BoostCloseApp 'svchost'
    Check 'heavy app -> closes while playing (Apps list, closing turned on); Windows refused' ($r1.Ok -and (Get-OptKillList) -contains 'Discord' -and $script:Store.settings.optKill -and -not $r2.Ok)
    $script:FakeReg["$($script:BoostLayersKey)|C:\Games\$(Get-PerfTargetProc).exe"] = '~ DISABLEDXMAXIMIZEDWINDOWEDMODE'
    $script:BoostIO.ProcSample = { @() }; $script:BoostIO.Startup = { , @('a', 'b') }; $script:BoostIO.Disk = { $null }; $script:BoostIO.Memory = { $null }
    $script:PerfIO_Saved = $script:PerfIO.PowerActive; $script:PerfIO.PowerActive = { 'GUID : 381b4222-f694-41f0-9685-ff5bb260df2e  (Balanced)' }
    $d = Get-BoostScanData
    $script:PerfIO.PowerActive = $script:PerfIO_Saved
    Check 'scan data through the fake readers only (startup count, fullscreen optimizations flag, plan)' (@($d.Startup).Count -eq 2 -and $d.Fso -and $d.Plan.Name -eq 'Balanced' -and ($d.Mouse -join ',') -eq '6,10,1')

    Write-Host "Clean up: temp + shader caches (temporary folders)" -ForegroundColor Cyan
    Reset-BoostTest
    $script:BFakeNow = Get-Date; $script:BoostIO.Now = { $script:BFakeNow }
    $cr = Join-Path $tmp 'clean'
    $tempDir = Join-Path $cr 'Temp'; $shDir = Join-Path $cr 'D3DSCache'; $outside = Join-Path $cr 'Outside'; $wrong = Join-Path $cr 'Documents'
    foreach ($d in $tempDir, $shDir, $outside, $wrong, (Join-Path $tempDir 'sub')) { New-Item -ItemType Directory -Force $d | Out-Null }
    $old = (Get-Date).AddDays(-3)
    $mk = { param($p, $len, $date) [IO.File]::WriteAllBytes($p, (New-Object byte[] $len)); if ($date) { (Get-Item $p).LastWriteTime = $date } }
    & $mk (Join-Path $tempDir 'old.tmp') 1000 $old
    & $mk (Join-Path $tempDir 'sub\old2.tmp') 500 $old
    & $mk (Join-Path $tempDir 'new.tmp') 700 $null
    & $mk (Join-Path $shDir 'a.bin') 2000 $null
    & $mk (Join-Path $outside 'keep.txt') 300 $old
    & $mk (Join-Path $wrong 'mine.docx') 300 $old
    (Get-Item (Join-Path $tempDir 'sub')).CreationTime = $old
    $junction = Join-Path $tempDir 'link'
    $null = cmd /c mklink /J "$junction" "$outside" 2>&1
    $script:BoostIO.CleanRoots = { @([pscustomobject]@{ Kind = 'temp'; Path = $tempDir }, [pscustomobject]@{ Kind = 'shader'; Path = $shDir }, [pscustomobject]@{ Kind = 'temp'; Path = $wrong }, [pscustomobject]@{ Kind = 'shader'; Path = 'C:\' }) }.GetNewClosure()
    $plan = Get-BoostCleanPlan
    Check "plan: old temp files + shader cache, new temp files kept, wrong folders refused ($($plan.TempBytes) + $($plan.ShaderBytes))" ($plan.TempBytes -eq 1500 -and $plan.ShaderBytes -eq 2000 -and $plan.Files -eq 3 -and @($plan.Groups).Count -eq 2)
    $script:FakeRunning = $true
    $p2 = Get-BoostCleanPlan
    Check 'game running: shader caches left out' ($p2.ShaderSkipped -and $p2.ShaderBytes -eq 0 -and $p2.TempBytes -eq 1500)
    $script:FakeRunning = $false
    $script:Headless = $true; $r = Invoke-BoostClean $plan; $script:Headless = $false
    Check 'preview mode: nothing deleted' ($r.Deleted -eq 0 -and (Test-Path (Join-Path $tempDir 'old.tmp')))
    $r = Invoke-BoostClean $plan
    Check "cleaned: $($r.Message)" ($r.Freed -eq 3500 -and -not (Test-Path (Join-Path $tempDir 'old.tmp')) -and -not (Test-Path (Join-Path $shDir 'a.bin')) -and (Test-Path (Join-Path $tempDir 'new.tmp')) -and (Test-Path $shDir) -and (Test-Path $tempDir))
    Check 'never through a junction, never outside, never a refused folder' ((Test-Path (Join-Path $outside 'keep.txt')) -and (Test-Path (Join-Path $wrong 'mine.docx')))
    Check 'old empty sub-folder removed' (-not (Test-Path (Join-Path $tempDir 'sub')))
    (Get-Item (Join-Path $tempDir 'new.tmp')).LastWriteTime = $old
    $fh = [IO.File]::Open((Join-Path $tempDir 'new.tmp'), 'Open', 'Read', 'None')
    try { $r = Invoke-BoostClean (Get-BoostCleanPlan) } finally { $fh.Close() }
    Check "file in use: skipped, no error ($($r.Message))" ($r.Skipped -ge 1 -and (Test-Path (Join-Path $tempDir 'new.tmp')) -and $r.Message -match 'in use')
    if (Test-Path $junction) { cmd /c rmdir "$junction" | Out-Null }

    Write-Host "PC boost: restart as admin, background scan, target follows the active game (WP4)" -ForegroundColor Cyan
    Reset-BoostTest
    $script:ElevCalls = New-Object Collections.Generic.List[string]
    $script:BoostIO.Elevate = { param($e, $a) $script:ElevCalls.Add("$e|$a") }
    $r = Start-BoostAdminRestart
    $enc = if ($script:ElevCalls.Count) { ($script:ElevCalls[0] -split 'EncodedCommand ')[1] } else { '' }
    $dec = if ($enc) { [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($enc)) } else { '' }
    Check 'restart as admin: one hidden elevated helper, it waits for this process then starts the app' ($r.Ok -and $script:ElevCalls.Count -eq 1 -and $dec -match "Wait-Process -Id $PID" -and $dec -match 'TryhardSwitch\.ps1' -and $script:ElevCalls[0] -match 'WindowStyle Hidden')
    $script:ElevCalls.Clear(); $script:FakeAdmin = $true
    $r = Start-BoostAdminRestart
    Check 'restart as admin: nothing to do when already admin' (-not $r.Ok -and $script:ElevCalls.Count -eq 0)
    $script:FakeAdmin = $false; $script:Store.state.active = $true
    $r = Start-BoostAdminRestart
    Check 'restart as admin: refused while a preset is active' (-not $r.Ok -and -not $r.Cancelled -and $script:ElevCalls.Count -eq 0 -and $r.Message -match 'back to normal')
    $script:Store.state.active = $false; $script:Headless = $true
    $r = Start-BoostAdminRestart
    Check 'restart as admin: never in preview mode (headless)' (-not $r.Ok -and $script:ElevCalls.Count -eq 0)
    $script:Headless = $false
    $script:BoostIO.Elevate = { param($e, $a) throw (New-Object ComponentModel.Win32Exception 1223) }
    $r = Start-BoostAdminRestart
    Check 'restart as admin: a refused Windows prompt is a clean cancel' ((-not $r.Ok) -and $r.Cancelled -and $r.Message -match 'not granted')

    $script:BoostIO.ProcSample = { @([pscustomobject]@{ Name = 'AsyncApp'; Cpu = 5.0; Ram = 50MB; Title = '' }) }
    $script:BoostIO.Memory = { [pscustomobject]@{ FreeKb = 1000; TotalKb = 2000 } }
    $job = Start-BoostScanAsync
    $got = $null
    for ($i = 0; $i -lt 100 -and $null -eq $got; $i++) { Start-Sleep -Milliseconds 100; $got = Receive-BoostScanAsync $job }
    Check 'background scan: the slow parts come back from another thread' ($got -and @($got.Procs).Count -eq 1 -and $got.Procs[0].Name -eq 'AsyncApp' -and $got.Memory.TotalKb -eq 2000)
    $d = Get-BoostScanData $got.Procs $got.Memory
    Check 'scan data uses what the thread measured, nothing measured twice' ($d.Procs[0].Name -eq 'AsyncApp' -and $d.Memory.TotalKb -eq 2000)

    function Get-ActiveGame { [pscustomobject]@{ Id = 'cs2'; Name = 'Counter-Strike 2'; Exes = @('cs2.exe') } }
    $t = Get-PerfTarget
    Check 'target: no app picked by hand = the active game (cs2)' ($t.Proc -eq 'cs2' -and $t.Name -eq 'Counter-Strike 2' -and $t.Mode -eq 'custom')
    Check 'target: an explicit settings object is not touched by the active game' ((Get-PerfTarget ([pscustomobject]@{ perfTarget = 'fortnite' })).Mode -eq 'fortnite')
    $script:Store.settings.perfTarget = 'custom'; $script:Store.settings.perfFpsProcess = 'handpicked'
    Check 'target: an app picked by hand (older version) still wins until reset' ((Get-PerfTarget).Proc -eq 'handpicked')
    [void](Set-PerfTarget 'fortnite')
    Check 'target: Set-PerfTarget fortnite hands back to the active game' ((Get-PerfTarget).Proc -eq 'cs2')
    function Get-ActiveGame { [pscustomobject]@{ Id = 'fortnite'; Name = 'Fortnite'; Exes = @('FortniteClient-Win64-Shipping.exe') } }
    Check 'target: Fortnite active = Fortnite' ((Get-PerfTarget).Mode -eq 'fortnite' -and (Get-PerfTarget).Proc -eq $script:App.FortniteProc)
    Remove-Item function:Get-ActiveGame

    Write-Host "PC boost modules (0.9.2): one module per tweak" -ForegroundColor Cyan
    Reset-BoostTest
    $ids = @(Get-BoostModuleIds)
    Check "13 tweaks, each with its own switch, shown as lines of 3 modules and not as modules of their own ($($ids.Count))" ($ids.Count -eq 13 -and @($ids | Where-Object { $m = Get-Module $_; -not ($m -and $m.Master -and $m.PartOf -eq 'boost') }).Count -eq 0 -and @(Get-StoreModules | Where-Object { $ids -contains $_.Id }).Count -eq 0 -and ((@(Get-SplitGroupIds 'boost') | ForEach-Object { (Get-SplitGroup $_).Parts }) | Sort-Object) -join ',' -eq (($ids | Sort-Object) -join ','))
    Check 'every module has what it does, what it changes, how it comes back, the risk and a Why line' (@($ids | Where-Object { $d = Get-BoostModuleDef $_; -not ($d.Desc -and $d.Changes -and $d.Back -and $d.Risk -and $d.Why) }).Count -eq 0)
    Check 'every module sets a key the engine reads (no new setting)' (@($ids | Where-Object { $k = (Get-BoostModuleDef $_).Key; -not (New-DefaultSettings).PSObject.Properties[$k] }).Count -eq 0)
    Check 'every module is an Activate-list id (the list keeps it, ConvertTo-ActivateModuleList)' (@(ConvertTo-ActivateModuleList $ids).Count -eq 13)
    Check 'a fresh store: nothing armed' (-not (Test-PcBoostAny) -and @($ids | Where-Object { Get-ModuleActive $_ }).Count -eq 0)
    $r = Set-ModuleActive 'cpuclocks' $true
    Check "Set-ModuleActive arms the tweak's own setting ($($r.Message))" ($r.Ok -and $r.Active -and $script:Store.settings.boostCpuMin -eq $true -and (Get-ModuleActive 'cpuclocks') -and (Test-PcBoostAny))
    Check 'only that one: the others stay off' (@($ids | Where-Object { $_ -ne 'cpuclocks' -and (Get-ModuleActive $_) }).Count -eq 0)
    $script:Headless = $false; $script:PerfSessionOn = $true; $script:BCalls.Clear()
    [void](Set-ModuleActive 'cpuclocks' $true)
    Check 'armed while a session runs: applied at once (saved before the change)' ((Get-BoostPart 'cpuMin') -and $script:BFileAtWrite -match '"ac":5')
    [void](Set-ModuleActive 'cpuclocks' $false)
    Check 'disarmed while a session runs: put back at once, nothing left' (-not (Test-BoostSnapshot) -and -not (Test-PcBoostAny))
    $script:PerfSessionOn = $false
    # admin-only modules refuse to arm without admin, and say why
    $script:FakeAdmin = $false
    $r = Set-ModuleActive 'winupdate' $true
    Check "needs admin: refused with a reason, nothing armed ($($r.Message))" (-not $r.Ok -and $r.Message -match 'administrator' -and -not $script:Store.settings.boostUpdates)
    $script:FakeAdmin = $true; $r = Set-ModuleActive 'winupdate' $true
    Check 'with admin: armed' ($r.Ok -and $script:Store.settings.boostUpdates); [void](Set-ModuleActive 'winupdate' $false); $script:FakeAdmin = $false
    # fast DNS: arming restores the last choice, disarming remembers it
    $script:FakeAdmin = $true; $script:Store.settings.optDnsLast = 'google'
    [void](Set-ModuleActive 'fastdns' $true)
    Check 'Fast DNS armed = the last provider chosen' ($script:Store.settings.optDns -eq 'google' -and (Get-ModuleActive 'fastdns'))
    $script:Store.settings.optDns = 'quad9'; [void](Set-ModuleActive 'fastdns' $false)
    Check 'Fast DNS off = automatic, the provider is remembered' ($script:Store.settings.optDns -eq 'auto' -and $script:Store.settings.optDnsLast -eq 'quad9' -and -not (Get-ModuleActive 'fastdns'))
    $script:FakeAdmin = $false
    [void](Set-ModuleActive 'dnd' $true); [void](Set-ModuleActive 'closeapps' $true); [void](Set-ModuleActive 'cpupriority' $true); [void](Set-ModuleActive 'power' $true)
    Check 'Do not disturb / close apps / priority / power plan modules arm their own settings' ($script:Store.settings.perfDnd -and $script:Store.settings.optKill -and $script:Store.settings.perfPriority -and $script:Store.settings.perfPower)
    foreach ($i in $ids) { [void](Set-ModuleActive $i $false) }
    Check 'every module off again' (-not (Test-PcBoostAny))

    Write-Host "PC boost modules: 0.9.1 -> 0.9.2 migration (saved presets and settings)" -ForegroundColor Cyan
    Reset-BoostTest
    $st = $script:Store
    # a 0.9.1 store: preset A had PC boost with cores + game mode + DND on, preset B had no PC boost, the working preset is A
    $pa = New-Profile -Name 'A' -MBoost $true; $pb = New-Profile -Name 'B' -MBoost $false
    $st.presets = @($pa, $pb); $st.working = ConvertTo-Profile $pa
    $st.settings.boostCores = $true; $st.settings.boostGameMode = $true; $st.settings.perfDnd = $true; $st.settings.optDns = 'cloudflare'
    $st.settings.activateModules = @('crosshair')
    $st.settings.presetModules = @([pscustomobject]@{ name = 'A'; ids = @('crosshair') })
    $st.settings.homeHidden = @('boost')
    Check 'the migration did not run yet' ($null -eq $st.settings.boostLegacy)
    Check 'it runs' (Invoke-BoostModulesMigration)
    $la = @(@($st.settings.presetModules | Where-Object { $_.name -eq 'A' })[0].ids)
    Check "preset A: its parts become the modules cpucores, gamemode, dnd, fastdns (others off): $($la -join ',')" (($la | Sort-Object) -join ',' -eq ((@('crosshair', 'cpucores', 'gamemode', 'dnd', 'fastdns') | Sort-Object) -join ','))
    Check 'preset B (no PC boost): untouched, no boost module' (-not (@($st.settings.presetModules | Where-Object { $_.name -eq 'B' })) -or -not (Test-PresetHasBoost $pb))
    Check 'the working list (global Activate list) has them too' ((@($st.settings.activateModules) | Sort-Object) -join ',' -eq ((@('crosshair', 'cpucores', 'gamemode', 'dnd', 'fastdns') | Sort-Object) -join ','))
    Check 'the old switches are kept in boostLegacy and cleared so nothing runs by itself' ($st.settings.boostLegacy.boostCores -eq $true -and $st.settings.boostLegacy.optDns -eq 'cloudflare' -and -not $st.settings.boostCores -and -not $st.settings.perfDnd -and $st.settings.optDns -eq 'auto' -and $st.settings.optDnsLast -eq 'cloudflare' -and -not (Test-PcBoostAny))
    Check "'PC boost' un-hearted on Home: the parts stay un-hearted" (@($st.settings.homeHidden) -notcontains 'boost' -and @($st.settings.homeHidden) -contains 'cpucores' -and @($st.settings.homeHidden) -contains 'fastdns')
    Check 'older builds still read it: mBoost stays on preset A' ($pa.mBoost -eq $true -and $st.presets[0].mBoost -eq $true)
    Check 'Test-PresetHasBoost: A yes' (Test-PresetHasBoost $pa)
    $snap = ($st.settings | ConvertTo-Json -Depth 8 -Compress)
    Check 'idempotent: a second run changes nothing and returns false' (-not (Invoke-BoostModulesMigration) -and (($st.settings | ConvertTo-Json -Depth 8 -Compress) -eq $snap))
    # round trip through the file: Merge-Settings keeps the new list and the legacy copy
    $m = Merge-Settings ($st.settings | ConvertTo-Json -Depth 8 | ConvertFrom-Json)
    Check 'saved and read back: modules and legacy copy survive' (@($m.activateModules) -contains 'cpucores' -and $m.boostLegacy.boostGameMode -eq $true)
    # no preset had PC boost: nothing joins any list, but the old switches are still kept
    Reset-BoostTest; $st = $script:Store
    $st.presets = @((New-Profile -Name 'C' -MBoost $false)); $st.working = ConvertTo-Profile $st.presets[0]; $st.settings.boostUsb = $true
    [void](Invoke-BoostModulesMigration)
    Check 'no preset with PC boost: no list changes, old switches kept in boostLegacy' (@($st.settings.activateModules).Count -eq 0 -and $st.settings.boostLegacy.boostUsb -eq $true -and -not $st.settings.boostUsb)
    # a 0.9.1 file with nothing at all
    Reset-BoostTest; $st = $script:Store; [void](Invoke-BoostModulesMigration)
    Check 'clean store: migrates quietly (boostLegacy set, nothing armed)' ($null -ne $st.settings.boostLegacy -and -not (Test-PcBoostAny))
    Check 'a preset without a saved list uses the Activate list for Test-PresetHasBoost' ($(Set-ActivateModuleIds @('cpuclocks') -Global; Test-PresetHasBoost ([pscustomobject]@{ name = 'Z' })) -and $(Set-ActivateModuleIds @() -Global; -not (Test-PresetHasBoost ([pscustomobject]@{ name = 'Z' }))))
    Set-PresetBoostIncluded ([pscustomobject]@{ name = 'Z' }) $true
    Check 'Presets > Boost "Use in Activate": adds the recommended four to that preset only' ((@(@($st.settings.presetModules | Where-Object { $_.name -eq 'Z' })[0].ids) | Sort-Object) -join ',' -eq 'bgrecording,cpuclocks,cpucores,gamemode')
    Set-PresetBoostIncluded ([pscustomobject]@{ name = 'Z' }) $false
    Check '... and off removes every PC boost module from it' (@(@($st.settings.presetModules | Where-Object { $_.name -eq 'Z' })[0].ids).Count -eq 0)
} finally {
    $script:BoostIO = $realBoostIO; $script:PerfTargetIO = $realTargetIO3
    $script:Headless = $false; $script:PerfSessionOn = $false; $script:BoostState = $null; $script:BoostHold = $false
    Remove-Item (Get-BoostFile) -Force -ErrorAction SilentlyContinue
    $script:Store = New-DefaultStore; $script:OptPlaying = $null; $script:OptState = $null
}
