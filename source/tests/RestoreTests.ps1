# "Back to normal" robustness: in-game resolution restore (deferred while Fortnite runs, watcher, at launch),
# snapshot never overwritten, tolerant old data, preset switch while Tryhard is on = full re-apply.
# Dot-sourced by Run-Tests.ps1 after SystemTests.ps1 (fake ini, fake screen). The real display / game are never touched.

Write-Host "Back to normal / in-game resolution" -ForegroundColor Cyan
$script:FakeFn = $false
$origFn = ${function:Test-FortniteRunning}
${function:Test-FortniteRunning} = { [bool]$script:FakeFn }
$script:FakeScr = @(1920, 1080); $script:FakeImg = '0/100/100'; $script:WatcherStarts = 0; $script:GameSettleMs = 0; $script:WatcherStarted = $false
function Set-ScreenResolution([string]$Res, [bool]$Stretch = $true) { $w, $h = $Res -split 'x'; $script:FakeScr = @([int]$w, [int]$h); [pscustomobject]@{ Ok = $true; Stretched = $Stretch; Message = "screen at $Res" } }
function Test-ScreenModified { $script:FakeScr[0] -ne 1920 -or $script:FakeScr[1] -ne 1080 }
function Restore-ScreenResolution { $script:FakeScr = @(1920, 1080) }
function Set-ImageAdjust([int]$Bri, [int]$Con, [int]$Gam) { $script:FakeImg = "$Bri/$Con/$Gam"; $true }
function Reset-Screen { $script:FakeScr = @(1920, 1080); $script:FakeImg = '0/100/100' }
${function:Start-RestoreWatcher} = { $script:WatcherStarts++; $true }
function Get-IniRes { $l = Read-IniLines $script:App.IniPath; "$(Get-IniAnyValue $l 'ResolutionSizeX')x$(Get-IniAnyValue $l 'ResolutionSizeY')" }

Reset-Ini
$script:Store = New-DefaultStore
$tryhard = Get-DefaultProfile '1440x1080'
$hq = New-Profile -Name 'High Quality' -Res '' -Bri 1 -Con 119 -Gam 129 -Gq 3 -Rend 'sm6'

# 1) a preset without resolution first: the snapshot holds no resolution yet; then Tryhard adds it (merged, from the original file)
$r = Invoke-Activate $hq $true $false @{}
Check 'activate (no resolution): image set, active, no resolution snapshot' ($r.Ok -and $script:Store.state.active -and $script:FakeImg -eq '1/119/129' -and @(@($script:Store.snapshot) | Where-Object { $_ -and $_.key -like 'ResolutionSize*' }).Count -eq 0)
$r = Invoke-Activate $tryhard $true $false @{}
$keys = @(@($script:Store.snapshot) | ForEach-Object { $_.key })
Check 'switch to Tryhard while on: screen stretched + in-game resolution written' ($script:FakeScr[0] -eq 1440 -and (Get-IniRes) -eq '1440x1080')
Check 'snapshot: resolution keys merged with ORIGINAL values, quality keys included' (($keys -contains 'ResolutionSizeX') -and ($keys -contains 'sg.ShadowQuality') -and (@($script:Store.snapshot | Where-Object { $_.key -eq 'ResolutionSizeX' })[0].value -eq '1920'))
# 2) switching back to a preset without resolution while on: native resolution again
$r = Invoke-Activate $hq $true $false @{}
Check 'switch to a preset without resolution while on: native screen, its colours' ($script:FakeScr[0] -eq 1920 -and $script:FakeImg -eq '1/119/129')
Check 'snapshot never overwritten by already-changed values' ((@($script:Store.snapshot | Where-Object { $_.key -eq 'ResolutionSizeX' })[0].value) -eq '1920')
[void](Invoke-Activate $tryhard $true $false @{})

# 3) back to normal while the game runs: screen + colours now, in-game resolution queued (watcher started), quality left as set
$script:FakeFn = $true; $script:WatcherStarts = 0
$r = Invoke-Deactivate @{}
Check 'back to normal (game open): screen native, colours neutral, not active' ($script:FakeScr[0] -eq 1920 -and $script:FakeImg -eq '0/100/100' -and -not $script:Store.state.active)
Check 'back to normal (game open): restore queued + watcher started + clear message' ($script:Store.state.pendingRestore -and $script:WatcherStarts -eq 1 -and $script:Store.snapshot -and ($r.Messages -join ' ') -match 'as soon as you close it')
Check 'tick while the game runs: nothing written yet' ($null -eq (Invoke-PendingRestore) -and (Get-IniRes) -eq '1440x1080')
$script:FakeFn = $false
$m = Invoke-PendingRestore
$gs = Read-GfxSettings
Check 'game closed: in-game resolution restored, queue cleared' ($m -and (Get-IniRes) -eq '1920x1080' -and -not $script:Store.state.pendingRestore -and $null -eq $script:Store.snapshot)
Check 'quality restored to the original too' ($gs.q -ne 0 -and (Get-IniAnyValue (Read-IniLines $script:App.IniPath) 'sg.ShadowQuality') -eq '3')

# 4) activating while a restore is still queued and the game is closed: originals first, snapshot stays original
Reset-Ini
[void](Invoke-Activate $tryhard $true $false @{})
$script:FakeFn = $true; [void](Invoke-Deactivate @{}); $script:FakeFn = $false
Check 'queued restore pending' ($script:Store.state.pendingRestore)
[void](Invoke-Activate $tryhard $true $false @{})
Check 'activate with a queued restore (game closed): snapshot = original 1920, queue cleared' (-not $script:Store.state.pendingRestore -and (@($script:Store.snapshot | Where-Object { $_.key -eq 'ResolutionSizeX' })[0].value) -eq '1920' -and (Get-IniRes) -eq '1440x1080')
# activating while queued and the game is running: queue cleared, original snapshot kept
$script:FakeFn = $true; [void](Invoke-Deactivate @{})
[void](Invoke-Activate $tryhard $true $false @{})
Check 'activate with a queued restore (game open): snapshot kept original' (-not $script:Store.state.pendingRestore -and (@($script:Store.snapshot | Where-Object { $_.key -eq 'ResolutionSizeX' })[0].value) -eq '1920')
$script:FakeFn = $false
[void](Invoke-Deactivate @{})
Check 'back to normal (game closed): resolution restored at once' ((Get-IniRes) -eq '1920x1080' -and $null -eq $script:Store.snapshot -and -not $script:Store.state.pendingRestore)
$r = Invoke-Deactivate @{}
Check 'back to normal twice: harmless' ($r.Ok -and -not $script:Store.state.active)

# 5) leftovers (crash, old version, relaunched game): restore now if closed, queue if open
Reset-Ini
[void](Invoke-GfxApply @(Build-GfxChanges $tryhard))
$script:Store.snapshot = @([pscustomobject]@{ section = '*'; key = 'ResolutionSizeX'; value = '1920' }, [pscustomobject]@{ section = '*'; key = 'ResolutionSizeY'; value = '1080' }, [pscustomobject]@{ section = 'ScalabilityGroups'; key = 'sg.ShadowQuality'; value = '3' })
$script:Store.state.active = $false
$script:FakeFn = $true; $script:WatcherStarts = 0; $script:WatcherStarted = $false
[void](Resolve-LeftoverGfx)
Check 'leftover + game open: queued once (watcher)' ($script:Store.state.pendingRestore -and $script:WatcherStarts -eq 1 -and (Get-IniRes) -eq '1440x1080')
[void](Resolve-LeftoverGfx)
Check 'leftover: no duplicate watcher' ($script:WatcherStarts -eq 1)
$script:FakeFn = $false
[void](Resolve-LeftoverGfx)
Check 'leftover + game closed: restored (quality keys too)' ((Get-IniRes) -eq '1920x1080' -and (Get-IniAnyValue (Read-IniLines $script:App.IniPath) 'sg.ShadowQuality') -eq '3' -and $null -eq $script:Store.snapshot)
$script:Store.state.active = $true; $script:Store.snapshot = @([pscustomobject]@{ section = '*'; key = 'ResolutionSizeX'; value = '1920' })
Check 'Tryhard on: leftover logic does nothing' ($null -eq (Resolve-LeftoverGfx) -and $script:Store.snapshot)
$script:Store.state.active = $false; $script:Store.snapshot = $null

# 6) tolerant data: damaged snapshot entries, migrated presets with missing fields
$bad = @($null, 'texte', [pscustomobject]@{ key = 'ResolutionSizeX' }, [pscustomobject]@{ section = '*'; value = '1' }, [pscustomobject]@{ section = '*'; key = 'ResolutionSizeY'; value = '1080' })
Check 'damaged snapshot entries skipped' (@(Get-GfxRestoreChanges $bad).Count -eq 1)
$old = ConvertTo-Profile ([pscustomobject]@{ name = 'High Quality' })
$r = Invoke-Activate $old $true $false @{}
Check 'old preset with missing fields activates without error' ($r.Ok -and $old.res -eq '' -and $script:Store.state.active)
[void](Invoke-Deactivate @{})
$script:Store.snapshot = 'garbage'
$err = $null; try { [void](Invoke-Deactivate @{}); [void](Resolve-LeftoverGfx) } catch { $err = $_ }
Check 'garbage snapshot: no exception, cleared' ($null -eq $err -and -not $script:Store.snapshot)
$script:Store.snapshot = $null

# 7) the hidden watcher, end to end: waits for a (fake) game process, then writes the originals and clears data.json
Write-Host "Restore watcher (hidden helper)" -ForegroundColor Cyan
$wdir = Join-Path $tmp 'watch'; New-Item -ItemType Directory -Force $wdir | Out-Null
$wini = Join-Path $wdir 'GameUserSettings.ini'; $wdata = Join-Path $wdir 'data.json'
[IO.File]::WriteAllText($wini, ($sample -replace 'ResolutionSizeX=1920', 'ResolutionSizeX=1440'), (New-Object Text.UTF8Encoding $false))
$wd = [pscustomobject]@{ version = 2; state = [pscustomobject]@{ active = $false; pendingRestore = $true }; snapshot = @([pscustomobject]@{ section = '*'; key = 'ResolutionSizeX'; value = '1920' }); presets = @() }
[IO.File]::WriteAllText($wdata, (ConvertTo-Json $wd -Depth 6), (New-Object Text.UTF8Encoding $false))
$game = Start-Process ping.exe -ArgumentList '-n', '4', '127.0.0.1' -WindowStyle Hidden -PassThru   # stands in for the game (~3 s)
$watch = Join-Path $script:Root 'src\app\RestoreWatcher.ps1'
$sw = [Diagnostics.Stopwatch]::StartNew()
$wp = Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$watch`"", '-DataFile', "`"$wdata`"", '-IniPath', "`"$wini`"", '-ProcName', 'PING', '-AppMutex', "Local\TryhardTest.$([guid]::NewGuid().ToString('N'))", '-SettleMs', '300' -WindowStyle Hidden -PassThru
Start-Sleep -Milliseconds 1200
$early = (Get-IniAnyValue (Read-IniLines $wini) 'ResolutionSizeX')
$wp2 = Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$watch`"", '-DataFile', "`"$wdata`"", '-IniPath', "`"$wini`"", '-ProcName', 'PING', '-AppMutex', 'Local\TryhardTest.x' -WindowStyle Hidden -PassThru
[void]$wp.WaitForExit(30000); [void]$wp2.WaitForExit(10000)
$after = (Get-IniAnyValue (Read-IniLines $wini) 'ResolutionSizeX')
$wj = Get-Content -Raw $wdata | ConvertFrom-Json
Check "watcher: nothing written while the game runs ($early)" ($early -eq '1440')
Check "watcher: game closed -> original resolution written, data.json cleared ($after, $([int]$sw.Elapsed.TotalSeconds) s)" ($game.HasExited -and $after -eq '1920' -and -not $wj.state.pendingRestore -and $null -eq $wj.snapshot -and $null -ne $wj.PSObject.Properties['presets'])
Check 'watcher: a second watcher on the same data exits on its own' ($wp2.HasExited)

# game relaunched before the restore ran (inside the settle window): the watcher waits for the NEXT exit
[IO.File]::WriteAllText($wini, ($sample -replace 'ResolutionSizeX=1920', 'ResolutionSizeX=1440'), (New-Object Text.UTF8Encoding $false))
[IO.File]::WriteAllText($wdata, (ConvertTo-Json $wd -Depth 6), (New-Object Text.UTF8Encoding $false))
$g1 = Start-Process ping.exe -ArgumentList '-n', '2', '127.0.0.1' -WindowStyle Hidden -PassThru   # ~1 s
$wp = Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$watch`"", '-DataFile', "`"$wdata`"", '-IniPath', "`"$wini`"", '-ProcName', 'PING', '-AppMutex', "Local\TryhardTest.$([guid]::NewGuid().ToString('N'))", '-SettleMs', '2500' -WindowStyle Hidden -PassThru
[void]$g1.WaitForExit(5000); Start-Sleep -Milliseconds 600
$g2 = Start-Process ping.exe -ArgumentList '-n', '5', '127.0.0.1' -WindowStyle Hidden -PassThru   # relaunch, ~4 s
Start-Sleep -Milliseconds 3000
$mid = (Get-IniAnyValue (Read-IniLines $wini) 'ResolutionSizeX')
[void]$wp.WaitForExit(30000)
$end = (Get-IniAnyValue (Read-IniLines $wini) 'ResolutionSizeX')
Check "watcher: game relaunched before the restore -> waits for its next exit ($mid then $end)" ($mid -eq '1440' -and $end -eq '1920' -and $g2.HasExited)

${function:Test-FortniteRunning} = $origFn
Remove-Item Function:\Start-RestoreWatcher -ErrorAction SilentlyContinue
. (Join-Path $script:Root 'src\core\TryhardService.ps1')
