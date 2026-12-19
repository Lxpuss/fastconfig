# Core regressions: preset switch while Tryhard is on (full re-apply), tolerant migrated presets / data,
# startup state repair, every failure = a readable message (no exception).
# Dot-sourced by Run-Tests.ps1 after RestoreTests.ps1 (fake ini, fake screen, fake game process). Real display / game never touched.

Write-Host "Preset switch / tolerant data / state repair" -ForegroundColor Cyan
$origFn2 = ${function:Test-FortniteRunning}
$script:FakeFn = $false
${function:Test-FortniteRunning} = { [bool]$script:FakeFn }
$script:FakeScr = @(1920, 1080); $script:FakeImg = '0/100/100'; $script:FakeImgMod = $false; $script:Launches = 0; $script:WatcherStarts = 0
function Set-ScreenResolution([string]$Res, [bool]$Stretch = $true) { $w, $h = $Res -split 'x'; $script:FakeScr = @([int]$w, [int]$h); [pscustomobject]@{ Ok = $true; Stretched = $Stretch; Message = "screen at $Res" } }
function Test-ScreenModified { $script:FakeScr[0] -ne 1920 -or $script:FakeScr[1] -ne 1080 }
function Restore-ScreenResolution { $script:FakeScr = @(1920, 1080) }
function Set-ImageAdjust([int]$Bri, [int]$Con, [int]$Gam) { $script:FakeImg = "$Bri/$Con/$Gam"; $true }
function Reset-Screen { $script:FakeScr = @(1920, 1080); $script:FakeImg = '0/100/100' }
function Test-ImageModified { $script:FakeImgMod }
${function:Start-RestoreWatcher} = { $script:WatcherStarts++; $true }
${function:Start-FortniteGame} = { $script:Launches++; $true }
${function:Stop-FortniteGame} = { $script:FakeFn = $false }
$script:GameSettleMs = 0; $script:AutoRevertSettleMs = 0; $script:WatcherStarted = $false; $script:PendingApply = $null
function Get-IniKey([string]$K) { Get-IniAnyValue (Read-IniLines $script:App.IniPath) $K }

Reset-Ini
$script:Store = New-DefaultStore
$th = Get-DefaultProfile '1440x1080'
$hq = New-Profile -Name 'High Quality' -Res '' -Bri 1 -Con 119 -Gam 129 -Gq 3 -Rend 'sm6'

# C) preset switch
$r = Switch-ActivePreset $th $true $false @{}
Check 'switch while OFF: nothing applied' (-not $r.Applied -and $script:FakeScr[0] -eq 1920 -and $script:FakeImg -eq '0/100/100' -and (Get-IniKey 'ResolutionSizeX') -eq '1920' -and -not $script:Store.state.active)
[void](Invoke-Activate $hq $true $false @{})
$r = Switch-ActivePreset $th $true $false @{}
Check 'High Quality -> Tryhard while on: stretched screen, colours, in-game res + quality written' ($r.Applied -and $r.Ok -and $script:FakeScr[0] -eq 1440 -and $script:FakeImg -eq '0/110/110' -and (Get-IniKey 'ResolutionSizeX') -eq '1440' -and (Read-GfxSettings).q -eq 0)
$r = Switch-ActivePreset $hq $true $false @{}
Check 'Tryhard -> High Quality while on: native screen, its colours, ORIGINAL in-game res, its quality' ($r.Ok -and $script:FakeScr[0] -eq 1920 -and $script:FakeImg -eq '1/119/129' -and (Get-IniKey 'ResolutionSizeX') -eq '1920' -and (Get-IniKey 'LastUserConfirmedResolutionSizeY') -eq '1080' -and (Read-GfxSettings).q -eq 3 -and $script:Store.state.active)
Check 'snapshot still holds the originals after switching around' ((@($script:Store.snapshot | Where-Object { $_.key -eq 'ResolutionSizeX' })[0].value) -eq '1920')
# game open, quiet (quick menu): screen + colours now, Fortnite settings queued, restart message, never closed
$script:FakeFn = $true; $script:Launches = 0
$r = Switch-ActivePreset $th $true $true @{ ConfirmRestart = { $false } }
Check 'switch with the game open (no restart allowed): screen now, ini untouched, restart needed' ($r.Ok -and $r.RestartNeeded -and $script:FakeScr[0] -eq 1440 -and (Get-IniKey 'ResolutionSizeX') -eq '1920' -and $script:FakeFn -and $script:Launches -eq 0 -and ($r.Messages -join ' ') -match 'restart')
Check 'queued settings: nothing written while the game runs' ($null -eq (Resolve-LeftoverGfx) -and (Get-IniKey 'ResolutionSizeX') -eq '1920')
$script:FakeFn = $false
$m = Resolve-LeftoverGfx
Check 'queued settings written once the game closed' ($m -and (Get-IniKey 'ResolutionSizeX') -eq '1440' -and $null -eq $script:PendingApply)
# game open, restart allowed (dialog "Close and restart"): closed, written, relaunched
[void](Switch-ActivePreset $hq $true $false @{})
$script:FakeFn = $true; $script:Launches = 0
$r = Switch-ActivePreset $th $true $false @{ ConfirmRestart = { $true } }
Check 'switch with the game open (restart allowed): written and relaunched' ($r.Ok -and $r.Relaunched -and -not $r.RestartNeeded -and (Get-IniKey 'ResolutionSizeX') -eq '1440' -and $script:Launches -eq 1)
$script:FakeFn = $false
# game closed + launch after: launched
$script:Launches = 0
$r = Switch-ActivePreset $th $true $true @{}
Check 'same preset again: idempotent, nothing rewritten, game launched (launch after)' ($r.Ok -and ($r.Messages -join ' ') -match 'already set' -and $script:Launches -eq 1)

# B) back to normal: screen fully neutral, only the in-game resolution restored
$script:FakeImg = '9/133/122'
$r = Invoke-Deactivate @{}
Check 'back to normal: native screen + neutral gamma, in-game res and quality original (everything restored)' ($r.Ok -and $script:FakeScr[0] -eq 1920 -and $script:FakeImg -eq '0/100/100' -and (Get-IniKey 'ResolutionSizeX') -eq '1920' -and (Read-GfxSettings).q -ne 0 -and -not $script:Store.state.active -and $null -eq $script:Store.snapshot)
$script:FakeImg = '5/120/90'
[void](Invoke-Deactivate @{})
Check 'back to normal with a native screen still resets the colours' ($script:FakeImg -eq '0/100/100')

# A3/A4) the user's real data: active + pendingRestore, original snapshot
Reset-Ini
$script:Store = New-DefaultStore
[void](Invoke-GfxApply @(Build-GfxChanges $th))
$script:Store.snapshot = @([pscustomobject]@{ section = '*'; key = 'ResolutionSizeX'; value = '1920' }, [pscustomobject]@{ section = '*'; key = 'ResolutionSizeY'; value = '1080' }, [pscustomobject]@{ section = 'ScalabilityGroups'; key = 'sg.ShadowQuality'; value = '3' })
$script:Store.state.active = $true; Set-PendingRestore $true
Check 'active + pending: the tick never restores while Tryhard is on (queue dropped)' ($null -eq (Invoke-PendingRestore) -and -not $script:Store.state.pendingRestore -and (Get-IniKey 'ResolutionSizeX') -eq '1440' -and $script:Store.snapshot)
Set-PendingRestore $true
$script:FakeScr = @(1920, 1080); $script:FakeImgMod = $false
Check 'startup: "on" but screen + colours normal -> state cleared' ((Repair-ActiveState $th) -and -not $script:Store.state.active)
$m = Resolve-LeftoverGfx
Check 'startup: then the stretched in-game res is restored (game closed)' ($m -and (Get-IniKey 'ResolutionSizeX') -eq '1920' -and -not $script:Store.state.pendingRestore -and $null -eq $script:Store.snapshot)
$script:Store.state.active = $true; $script:FakeImgMod = $true
Check 'startup: colours still applied -> state kept' (-not (Repair-ActiveState $hq) -and $script:Store.state.active)
$script:FakeImgMod = $false; $script:FakeScr = @(1440, 1080)
Check 'startup: screen still stretched -> state kept' (-not (Repair-ActiveState $th) -and $script:Store.state.active)
$script:FakeScr = @(1920, 1080)
[void](Invoke-Deactivate @{})
# re-activation must never take already-changed values as originals
Reset-Ini
[void](Invoke-Activate $th $true $false @{})
$script:Store.state.active = $false; Save-Store; Import-Store
[void](Invoke-Activate $th $true $false @{})
Check 'activate twice (and after a reload): snapshot keeps the original 1920' ((@($script:Store.snapshot | Where-Object { $_.key -eq 'ResolutionSizeX' })[0].value) -eq '1920' -and @($script:Store.snapshot | Where-Object { $_.key -eq 'ResolutionSizeX' }).Count -eq 1)
[void](Invoke-Deactivate @{})

# Fortnite-only preset (screen module off): the state is "on", the leftover logic must not undo it
Reset-Ini
$fo = New-Profile -Name 'FN only' -Res '1440x1080' -MScreen $false
[void](Invoke-Activate $fo $true $false @{})
Check 'screen module off: state on, screen untouched, in-game resolution untouched (stretch off)' ($script:Store.state.active -and $script:FakeScr[0] -eq 1920 -and (Get-IniKey 'ResolutionSizeX') -eq '1920')
[void](Resolve-LeftoverGfx)
Check 'screen module off: leftover logic leaves state on' ((Get-IniKey 'ResolutionSizeX') -eq '1920' -and $script:Store.state.active)
[void](Invoke-Deactivate @{})
Check 'screen module off: back to normal restores the in-game res' ((Get-IniKey 'ResolutionSizeX') -eq '1920' -and -not $script:Store.state.active)

# D) migrated presets with odd fields
$odd = @(
    [pscustomobject]@{ name = 'High Quality'; res = '' },
    [pscustomobject]@{ name = 'A'; res = 1440 },
    [pscustomobject]@{ name = 'B'; res = @('1440x1080', 'x'); mScreen = 'false'; mGfx = 'true'; gvs = 'False'; bri = 'abc'; con = $null; rend = 5 },
    [pscustomobject]@{ name = @('C', 'D'); res = $null; mScreen = 0 },
    @{ name = 'H'; res = '1280x960' }
)
$cv = @($odd | ForEach-Object { ConvertTo-Profile $_ })
Check 'odd presets normalised (res, booleans as text / numbers, bad numbers)' ($cv.Count -eq 5 -and $cv[0].res -eq '' -and $cv[1].res -eq '' -and $cv[2].res -eq '' -and -not $cv[2].mScreen -and $cv[2].mGfx -and -not $cv[2].gvs -and $cv[2].bri -eq 0 -and $cv[2].con -eq 100 -and $cv[2].rend -eq '' -and $cv[3].name -eq 'C' -and -not $cv[3].mScreen -and $cv[4].res -eq '1280x960')
Check 'garbage preset values: no profile, no exception' ($null -eq (ConvertTo-Profile 'texte') -and $null -eq (ConvertTo-Profile 42))
$err = $null
try { foreach ($o in $odd) { $r = Invoke-Activate $o $true $false @{}; if (-not $r) { throw 'no result' } }; $r = Invoke-Activate $null $true $false @{} } catch { $err = $_ }
Check 'activating odd presets / no preset: never throws' ($null -eq $err -and -not $r.Ok -and ($r.Messages -join '') -match 'no preset')
[void](Invoke-Deactivate @{})
$raw = '{"version":2,"presets":[{"name":"High Quality","res":""},{"name":"X","res":7,"mScreen":"no"}],"state":{"active":"false","pendingRestore":"true"},"snapshot":null,"settings":{}}'
[IO.File]::WriteAllText($script:App.DataFile, $raw, (New-Object Text.UTF8Encoding $false))
Import-Store
Check 'data.json with text booleans: read safely' (@(Get-Presets).Count -eq 2 -and (Get-Presets)[1].res -eq '' -and -not (Get-Presets)[1].mScreen -and $script:Store.state.active -eq $false -and $script:Store.state.pendingRestore -eq $true)
Check 'compact data.json reloads (round trip)' ($(Save-Store; Import-Store; @(Get-Presets).Count -eq 2))
[void](Resolve-LeftoverGfx)
Check 'pending flag without snapshot: dropped' (-not $script:Store.state.pendingRestore)

# motion blur option (keep | on | off)
Check 'motion blur: default keep, odd / old values tolerated' ((New-Profile).mblur -eq 'keep' -and (ConvertTo-Profile ([pscustomobject]@{ name = 'x' })).mblur -eq 'keep' -and (ConvertTo-Profile ([pscustomobject]@{ mblur = ' ON ' })).mblur -eq 'on' -and (ConvertTo-Profile ([pscustomobject]@{ mblur = 'blur!' })).mblur -eq 'keep' -and (ConvertTo-Profile ([pscustomobject]@{ mblur = $false })).mblur -eq 'off' -and (ConvertTo-Profile ([pscustomobject]@{ mblur = 3 })).mblur -eq 'keep')
Check 'motion blur: survives a share code' ((Import-ProfileCode (Export-ProfileCode (New-Profile -Name 'S' -MBlur 'off'))).mblur -eq 'off')
Check 'motion blur: keep = no change' (@(Build-GfxChanges (New-Profile) | Where-Object { $_.key -eq 'bMotionBlur' }).Count -eq 0)
Reset-Ini
[void](Invoke-GfxApply @(Build-GfxChanges (New-Profile -MBlur 'on')))
Check 'motion blur: key absent from the file -> skipped silently' ($null -eq (Get-IniKey 'bMotionBlur') -and (Read-GfxSettings).mblur -eq 'keep')
[IO.File]::WriteAllText($script:App.IniPath, ($sample -replace 'bUseVSync=False', "bUseVSync=False`r`nbMotionBlur=True"), (New-Object Text.UTF8Encoding $false))
$script:Store = New-DefaultStore
[void](Invoke-Activate (New-Profile -Name 'MB' -Res '1440x1080' -MBlur 'off') $true $false @{})
Check 'motion blur: off written, read back as off' ((Get-IniKey 'bMotionBlur') -eq 'False' -and (Read-GfxSettings).mblur -eq 'off')
[void](Invoke-Deactivate @{})
Check 'motion blur: original value comes back on back to normal' ((Get-IniKey 'bMotionBlur') -eq 'True' -and (Get-IniKey 'ResolutionSizeX') -eq '1920')
$mbSnap = @([pscustomobject]@{ section = '/Script/FortniteGame.FortGameUserSettings'; key = 'bMotionBlur'; value = 'True' })
Check 'motion blur: in the full restore list, not in the resolution-only list' (@(Get-GfxRestoreChanges $mbSnap).Count -eq 1 -and @(Get-GfxRestoreChanges $mbSnap -ResolutionOnly).Count -eq 0)
[IO.File]::WriteAllText($script:App.IniPath, ($sample -replace 'bUseVSync=False', "bUseVSync=False`r`nbMotionBlur=True"), (New-Object Text.UTF8Encoding $false))
$script:Store = New-DefaultStore
$mbp = New-Profile -Name 'MB2' -Res '1440x1080' -MBlur 'off'; $mbp.mGfx = $false
[void](Invoke-Activate $mbp $true $false @{}); [void](Invoke-Deactivate @{})
Check 'motion blur: Fortnite graphics part off = the file is not touched' ((Get-IniKey 'bMotionBlur') -eq 'True')

# Force motion blur off: Engine.ini next to the FAKE GameUserSettings.ini in the temp folder (never the real file)
$origRunEng = ${function:Test-FortniteRunning}; ${function:Test-FortniteRunning} = { $false }
$engP = Get-EngineIniPath
Check 'Engine.ini: path is next to the (fake) game ini, inside the temp folder' ($engP -eq (Join-Path (Split-Path $script:App.IniPath) 'Engine.ini') -and $engP.StartsWith($tmp))
Remove-Item -LiteralPath $engP -ErrorAction SilentlyContinue
Get-ChildItem -LiteralPath (Split-Path $engP) -Filter 'Engine.ini.fastconfig-*' -ErrorAction SilentlyContinue | Remove-Item -Force
Check 'Engine.ini: no file = Off' ((Get-EngineMotionBlurState).State -eq 'Off')
$r = Set-EngineMotionBlurOff $true
Check 'Engine.ini: no file -> created with our block only, no backup needed' ($r.Ok -and (Get-EngineMotionBlurState).State -eq 'On' -and -not $r.Backup -and (Get-Content -LiteralPath $engP -Raw) -match 'r\.MotionBlurQuality=0' -and (Get-Content -LiteralPath $engP -Raw) -match 'r\.DefaultFeature\.MotionBlur=0')
$r = Set-EngineMotionBlurOff $false
Check 'Engine.ini: Off -> the file we created is gone again' ($r.Ok -and -not (Test-Path -LiteralPath $engP) -and (Get-EngineMotionBlurState).State -eq 'Off')
$orig = "[Core.System]`r`nPaths=x`r`n`r`n[SystemSettings]`r`nr.Foo=1`r`n`r`n[Other]`r`nA=B`r`n"
[IO.File]::WriteAllText($engP, $orig, (New-Object Text.UTF8Encoding $false))
$r = Set-EngineMotionBlurOff $true
$txt = Get-Content -LiteralPath $engP -Raw
Check 'Engine.ini: lines go under the existing [SystemSettings], other lines kept, timestamped backup of the original' ($r.Ok -and $r.Backup -and (Test-Path -LiteralPath $r.Backup) -and (Get-Content -LiteralPath $r.Backup -Raw) -eq $orig -and $txt -match 'r\.Foo=1' -and $txt -match '\[Other\]' -and ([regex]::Matches($txt, '\[SystemSettings\]')).Count -eq 1 -and (Get-EngineMotionBlurState).State -eq 'On' -and $r.Backup -match 'Engine\.ini\.fastconfig-\d{8}-\d{6}\.bak$')
$r2 = Set-EngineMotionBlurOff $true
Check 'Engine.ini: second On changes nothing, no second backup' ($r2.Ok -and @(Get-ChildItem -LiteralPath (Split-Path $engP) -Filter 'Engine.ini.fastconfig-*').Count -eq 1)
$r = Set-EngineMotionBlurOff $false
Check 'Engine.ini: Off restores byte for byte what was there' ($r.Ok -and (Get-Content -LiteralPath $engP -Raw) -eq $orig)
[IO.File]::WriteAllText($engP, "[Core.System]`r`nPaths=x`r`n", (New-Object Text.UTF8Encoding $false))
$o2 = Get-Content -LiteralPath $engP -Raw
[void](Set-EngineMotionBlurOff $true); $r = Set-EngineMotionBlurOff $false
Check 'Engine.ini: file without [SystemSettings] -> section added, then removed exactly' ($r.Ok -and (Get-Content -LiteralPath $engP -Raw) -eq $o2)
[IO.File]::WriteAllText($engP, "[SystemSettings]`r`nr.MotionBlurQuality=2`r`n", (New-Object Text.UTF8Encoding $false))
$r = Set-EngineMotionBlurOff $true
Check 'Engine.ini: the player''s own motion blur line = Other, refused, file untouched' (-not $r.Ok -and (Get-EngineMotionBlurState).State -eq 'Other' -and (Get-Content -LiteralPath $engP -Raw) -eq "[SystemSettings]`r`nr.MotionBlurQuality=2`r`n")
Remove-Item -LiteralPath $engP -Force
${function:Test-FortniteRunning} = { $true }
$r = Set-EngineMotionBlurOff $true
Check 'Engine.ini: refused while Fortnite runs, nothing written' (-not $r.Ok -and $r.Message -match 'Close Fortnite' -and -not (Test-Path -LiteralPath $engP))
${function:Test-FortniteRunning} = $origRunEng
Get-ChildItem -LiteralPath (Split-Path $engP) -Filter 'Engine.ini.fastconfig-*' -ErrorAction SilentlyContinue | Remove-Item -Force

# A4) failures become short messages, the state never stays "on"
Reset-Ini
[void](Invoke-Activate $th $true $false @{})
function Reset-Screen { throw 'driver exploded' }
$err = $null; try { $r = Invoke-Deactivate @{} } catch { $err = $_ }
Check 'screen reset failing: no exception, readable message, state off, in-game res still restored' ($null -eq $err -and -not $r.Ok -and ($r.Messages -join ' ') -match 'details in the log' -and -not $script:Store.state.active -and (Get-IniKey 'ResolutionSizeX') -eq '1920')
function Reset-Screen { $script:FakeScr = @(1920, 1080); $script:FakeImg = '0/100/100' }
function Set-ScreenResolution([string]$Res, [bool]$Stretch = $true) { throw 'boom' }
$err = $null; try { $r = Invoke-Activate $th $true $false @{} } catch { $err = $_ }
Check 'screen change failing on activate: no exception, readable message' ($null -eq $err -and -not $r.Ok -and ($r.Messages -join ' ') -match 'details in the log')
[void](Invoke-Deactivate @{})
Remove-Item $script:App.IniPath -Force
$err = $null; try { $r = Invoke-Activate $th $true $false @{}; $r2 = Invoke-Deactivate @{} } catch { $err = $_ }
Check 'no Fortnite settings file: short message, no exception' ($null -eq $err -and ($r.Messages -join ' ') -match 'not found' -and $r2.Ok -and -not $script:Store.state.active)
Reset-Ini

# restore the real functions for anything that runs after
${function:Test-FortniteRunning} = $origFn2
foreach ($f in 'Set-ScreenResolution', 'Test-ScreenModified', 'Restore-ScreenResolution', 'Set-ImageAdjust', 'Test-ImageModified', 'Start-RestoreWatcher', 'Start-FortniteGame', 'Stop-FortniteGame') { Remove-Item "Function:\$f" -ErrorAction SilentlyContinue }
foreach ($f in 'ScreenMode', 'FortniteRestore', 'TryhardService') { $p = Join-Path $script:Root "src\core\$f.ps1"; if (-not (Test-Path -LiteralPath $p)) { $p = Join-Path $script:Root "src\v2\core\$f.ps1" }; . $p }

# Quick-menu key: F8 (no modifier: Crouch / Sprint often sit on Alt / Ctrl / Shift). Old defaults Alt + F1 (NVIDIA's
# screenshot key) and Alt + Q (crouch-strafe on AZERTY) move once to F8; a key picked later is kept.
Check 'quick-menu default is F8' ((New-DefaultSettings).quickMenuKey -eq 'F8')
$qm1 = Merge-Settings ([pscustomobject]@{ quickMenuKey = 'Alt + F1' }); $qm4 = Merge-Settings ([pscustomobject]@{ quickMenuKey = 'Alt + Q'; quickMenuKeyVersion = 1 })
$qm2 = Merge-Settings ([pscustomobject]@{ quickMenuKey = 'Ctrl + F1' }); $qm3 = Merge-Settings ([pscustomobject]@{ quickMenuKey = 'Alt + Q'; quickMenuKeyVersion = 2 })
Check 'old defaults Alt + F1 / Alt + Q moved once to F8; another key kept; a key picked after the move kept' ($qm1.quickMenuKey -eq 'F8' -and $qm1.quickMenuKeyVersion -eq 2 -and $qm4.quickMenuKey -eq 'F8' -and $qm2.quickMenuKey -eq 'Ctrl + F1' -and $qm3.quickMenuKey -eq 'Alt + Q')
# the square quick menu: top left by default; the old default (3 = middle left) moves once, a place picked after is kept
$qp1 = Merge-Settings ([pscustomobject]@{ quickMenuPosition = 3 }); $qp2 = Merge-Settings ([pscustomobject]@{ quickMenuPosition = 8 }); $qp3 = Merge-Settings ([pscustomobject]@{ quickMenuPosition = 3; quickMenuLayout = 2 })
Check 'quick menu: top left by default, old middle-left default moved once' ((New-DefaultSettings).quickMenuPosition -eq 0 -and $qp1.quickMenuPosition -eq 0 -and $qp1.quickMenuLayout -eq 2 -and $qp2.quickMenuPosition -eq 8 -and $qp3.quickMenuPosition -eq 3)
# clash with the player's own Fortnite keys (a made-up reading: Crouch on Left Alt, strafe left on Q, wall on F1)
. (Join-Path $script:Root 'plugins\fortnite\core\FortniteKeys.ps1')
$fkR = [pscustomobject]@{ Ok = $true; Layout = 'azerty'; Raw = @(
    [pscustomobject]@{ Action = 'Crouch'; Key1 = 'LeftAlt'; Key2 = 'None'; Section = 'Athena'; Scale = 1 }, [pscustomobject]@{ Action = 'MoveRight'; Key1 = 'Q'; Key2 = 'None'; Section = 'Invalid'; Scale = -1 },
    [pscustomobject]@{ Action = 'HotbarKeyF1'; Key1 = 'F1'; Key2 = 'None'; Section = 'Invalid'; Scale = 1 }, [pscustomobject]@{ Action = 'PadOnly'; Key1 = 'F8'; Key2 = 'None'; Section = 'CustomGamepad'; Scale = 1 }) }
$cl1 = @(Find-FortniteKeyClash ([pscustomobject]@{ Mods = 1; Vk = 0x51 }) $fkR); $cl2 = @(Find-FortniteKeyClash ([pscustomobject]@{ Mods = 0; Vk = 0x77 }) $fkR); $cl3 = @(Find-FortniteKeyClash ([pscustomobject]@{ Mods = 1; Vk = 0x70 }) $fkR)
Check "Fortnite clash: Alt + Q hits Crouch and strafe ($($cl1 -join ',')), F8 nothing (gamepad list ignored), Alt + F1 hits Crouch and Wall ($($cl3 -join ','))" (($cl1 -join ',') -eq 'Crouch,MoveRight' -and $cl2.Count -eq 0 -and ($cl3 -join ',') -eq 'Crouch,HotbarKeyF1')
Check 'Fortnite clash: unreadable bindings = no warning' (@(Find-FortniteKeyClash ([pscustomobject]@{ Mods = 0; Vk = 0x77 }) ([pscustomobject]@{ Ok = $false })).Count -eq 0)
# Bundled font: family 'Inter FC' in files InterFC-*.ttf (an installed Inter, often the blurry variable font, can never be
# picked by GDI instead; a new file path, because Windows caches font names by path). src\ui\Controls.cs Th.Bundled
Add-Type -AssemblyName System.Drawing
$fcFiles = @(Get-ChildItem (Join-Path $script:Root 'assets\fonts') -Filter *.ttf)
$fcPfc = New-Object Drawing.Text.PrivateFontCollection; foreach ($f in $fcFiles) { $fcPfc.AddFontFile($f.FullName) }
$fcNames = @($fcPfc.Families | ForEach-Object { $_.Name }); $fcPfc.Dispose()
Check "bundled fonts: 4 files InterFC-*.ttf, families Inter FC / Medium / SemiBold only ($($fcNames -join ', '))" ($fcFiles.Count -eq 4 -and @($fcFiles | Where-Object { $_.Name -notlike 'InterFC-*.ttf' }).Count -eq 0 -and ($fcNames -join ',') -eq 'Inter FC,Inter FC Medium,Inter FC SemiBold')
