# Approved options: refresh rate + monitor choice + stretch method (fake display), detailed Fortnite graphics + window
# mode (fake ini), delay before launching, "activate when the game starts" / "back to normal when the game closes".
# Dot-sourced by Run-Tests.ps1 after CoreTests.ps1. The real display, gamma, game and data are never touched.

Write-Host "Options: refresh rate, monitor, detailed graphics, window mode, launch delay, auto switch" -ForegroundColor Cyan

# ---------- profile fields ----------
$p0 = New-Profile -Name 'P'
Check 'new fields: defaults (normal rate, primary monitor, details = quality, window mode kept)' ($p0.hz -eq 0 -and $p0.mon -eq '' -and $p0.gView -eq 3 -and $p0.gShadow -eq 3 -and $p0.gAA -eq 3 -and $p0.gTex -eq 3 -and $p0.gFx -eq 3 -and $p0.gPost -eq 3 -and $p0.wmode -eq 'keep')
$old = ConvertTo-Profile ([pscustomobject]@{ name = 'Old'; res = '1440x1080'; gq = 1; con = 110 })
Check 'old preset without the new fields: details follow its quality, other values unchanged' ($old.gq -eq 1 -and $old.gView -eq 1 -and $old.gPost -eq 1 -and $old.hz -eq 0 -and $old.mon -eq '' -and $old.wmode -eq 'keep' -and $old.res -eq '1440x1080' -and $old.con -eq 110)
$odd = ConvertTo-Profile ([pscustomobject]@{ name = 'Odd'; gq = 2; hz = 'fast'; mon = 'C:\evil'; gView = 9; gShadow = 'abc'; gAA = $true; gTex = @(1, 2); gFx = '1'; gPost = -4; wmode = 'borderless' })
Check 'odd new values: clamped or defaults' ($odd.hz -eq 0 -and $odd.mon -eq '' -and $odd.gView -eq 3 -and $odd.gShadow -eq 2 -and $odd.gAA -eq 2 -and $odd.gTex -eq 2 -and $odd.gFx -eq 1 -and $odd.gPost -eq 0 -and $odd.wmode -eq 'keep')
Check 'refresh rate: 240 kept, 5 Hz / 99999 refused or capped' ((New-Profile -Hz 240).hz -eq 240 -and (New-Profile -Hz 5).hz -eq 0 -and (New-Profile -Hz 99999).hz -eq 1000)
Check 'monitor name: only \\.\DISPLAYn' ((New-Profile -Mon '\\.\DISPLAY2').mon -eq '\\.\DISPLAY2' -and (New-Profile -Mon '\\server\share').mon -eq '')
$full = New-Profile -Name 'Full' -Res '1440x1080' -Gq 1 -Hz 240 -Mon '\\.\DISPLAY2' -GView 3 -GShadow 0 -GTex 2 -GFoliage 0 -WMode 'wfull'
$back = Import-ProfileCode (Export-ProfileCode $full)
Check 'new fields survive a share code (round trip identical)' ((ConvertTo-Json $back -Compress -Depth 10) -eq (ConvertTo-Json $full -Compress -Depth 10))
$q = ConvertTo-Profile $full
Set-ProfileQuality $q 0
Check 'Quality quick-set: sets the quality and every detailed value' ($q.gq -eq 0 -and $q.gView -eq 0 -and $q.gShadow -eq 0 -and $q.gAA -eq 0 -and $q.gTex -eq 0 -and $q.gFx -eq 0 -and $q.gPost -eq 0 -and -not (Test-ProfileCustomQuality $q))
Check 'custom details detected' ((Test-ProfileCustomQuality $full) -and -not (Test-ProfileCustomQuality $p0))
Check 'foliage: follows Quality by default (old presets unchanged), survives a share code, clamped, quick-set sets it' ($p0.gFoliage -eq 3 -and $old.gFoliage -eq 1 -and $back.gFoliage -eq 0 -and (ConvertTo-Profile ([pscustomobject]@{ gq = 2; gFoliage = 9 })).gFoliage -eq 3 -and (ConvertTo-Profile ([pscustomobject]@{ gq = 2; gFoliage = 'x' })).gFoliage -eq 2 -and $q.gFoliage -eq 0)
Check 'foliage only (others = quality) makes the preset "custom"' (Test-ProfileCustomQuality (New-Profile -Gq 2 -GFoliage 0))
$fq = @(Build-GfxChanges (New-Profile -Gq 1 -GFoliage 3) | Where-Object { $_.key -eq 'sg.FoliageQuality' })
Check 'foliage change: its own value, existing key only; default profile writes the same as before (quality)' ($fq.Count -eq 1 -and $fq[0].value -eq '3' -and $fq[0].only -and (@(Build-GfxChanges (New-Profile -Gq 1) | Where-Object { $_.key -eq 'sg.FoliageQuality' })[0].value -eq '1'))

# ---------- detailed graphics + window mode in the Fortnite file ----------
Reset-Ini
$orig = [IO.File]::ReadAllText($script:App.IniPath)
$script:Store = New-DefaultStore
$gp = New-Profile -Name 'Detail' -Gq 1 -GView 3 -GShadow 0 -GAA 2 -GTex 3 -GFx 0 -GPost 1 -WMode 'wfull'
$ch = @(Build-GfxChanges $gp)
$val = { param($k) @($ch | Where-Object { $_.key -eq $k })[0].value }
Check 'changes: each detailed key has its own value, the others follow Quality' ((& $val 'sg.ViewDistanceQuality') -eq '3' -and (& $val 'sg.ShadowQuality') -eq '0' -and (& $val 'sg.AntiAliasingQuality') -eq '2' -and (& $val 'sg.TextureQuality') -eq '3' -and (& $val 'sg.EffectsQuality') -eq '0' -and (& $val 'sg.PostProcessQuality') -eq '1' -and (& $val 'sg.FoliageQuality') -eq '1' -and (& $val 'sg.ShadingQuality') -eq '1')
$gpf = @(Build-GfxChanges (New-Profile -Name 'Fol' -Gq 1 -GFoliage 3 -GTex 0))
Check 'foliage + textures: own values in the changes, shading follows Quality' ((@($gpf | Where-Object { $_.key -eq 'sg.FoliageQuality' })[0].value) -eq '3' -and (@($gpf | Where-Object { $_.key -eq 'sg.TextureQuality' })[0].value) -eq '0' -and (@($gpf | Where-Object { $_.key -eq 'sg.ShadingQuality' })[0].value) -eq '1')
Check 'window mode: FullscreenMode keys, existing keys only' ((& $val 'FullscreenMode') -eq '1' -and @($ch | Where-Object { $_.key -match 'FullscreenMode' -and -not $_.only }).Count -eq 0)
Check 'window mode keep: no FullscreenMode change' (@(Build-GfxChanges (New-Profile) | Where-Object { $_.key -match 'FullscreenMode' }).Count -eq 0)
$snap = @(Get-GfxSnapshot $ch)
$r = Invoke-GfxApply $ch
$g = Read-GfxSettings
Check 'written to the file and read back' ($r.Ok -and $r.Changed -and $g.q -eq 1 -and $g.view -eq 3 -and $g.shadow -eq 0 -and $g.aa -eq 2 -and $g.tex -eq 3 -and $g.fx -eq 0 -and $g.post -eq 1 -and $g.foliage -eq 1 -and $g.wmode -eq 'wfull')
$lines = Read-IniLines $script:App.IniPath
Check 'absent window keys never created (LastConfirmed / Preferred)' ($null -eq (Get-IniAnyValue $lines 'LastConfirmedFullscreenMode') -and $null -eq (Get-IniAnyValue $lines 'PreferredFullscreenMode'))
$rl = @(Get-GfxRestoreChanges $snap -ResolutionOnly)
Check 'resolution-only list: the window mode yes (existing key only), never the details' ($rl.Count -eq 1 -and $rl[0].key -eq 'FullscreenMode' -and $rl[0].value -eq '0')
Check 'back to normal list: every snapshot entry (window mode and the details)' (@(Get-GfxRestoreChanges $snap).Count -eq @($snap | Where-Object { $null -ne $_.value }).Count -and @(Get-GfxRestoreChanges $snap).Count -gt 1)
$r2 = Invoke-GfxApply @(Get-GfxRestoreChanges $snap -All)
Check 'full restore (-All): file identical to the original' ($r2.Ok -and (([IO.File]::ReadAllText($script:App.IniPath) -replace "`r`n", "`n").Trim() -eq ($orig -replace "`r`n", "`n").Trim()))
Reset-Ini
$script:Store = New-DefaultStore
[void](Invoke-GfxApply @(Build-GfxChanges (New-Profile -Name 'Low' -Gq 0)))
Check 'a preset without details (old data) writes its quality everywhere, like before' ((Read-GfxSettings).view -eq 0 -and (Read-GfxSettings).post -eq 0 -and (Read-GfxSettings).q -eq 0)
Reset-Ini

# ---------- fake display: two monitors ----------
$script:FD = @{
    Mons  = @([pscustomobject]@{ Name = '\\.\DISPLAY1'; Primary = $true; Label = 'Generic PnP Monitor' }, [pscustomobject]@{ Name = '\\.\DISPLAY2'; Primary = $false; Label = 'DELL U2720Q' })
    Modes = @{ '' = @(@(1920, 1080, 60), @(1920, 1080, 144), @(1440, 1080, 60), @(1440, 1080, 144), @(1440, 1080, 240), @(1280, 960, 60), @(1280, 960, 144), @(1024, 768, 60)); '\\.\DISPLAY2' = @(@(2560, 1440, 60), @(2560, 1440, 165), @(1440, 1080, 60), @(1440, 1080, 165), @(1600, 1200, 60)) }
    Cur   = @{ '' = @(1920, 1080, 144); '\\.\DISPLAY2' = @(2560, 1440, 165) }
    Nat   = @{ '' = @(1920, 1080, 144); '\\.\DISPLAY2' = @(2560, 1440, 165) }
    Gamma = @{ '' = 0; '\\.\DISPLAY2' = 0 }
    Log   = New-Object Collections.Generic.List[string]
}
$realDisplayIO = $script:DisplayIO
$script:DisplayIO = @{
    Monitors = { $script:FD.Mons }
    Modes    = { param($Dev) foreach ($m in $script:FD.Modes[[string]$Dev]) { [pscustomobject]@{ W = $m[0]; H = $m[1]; Hz = $m[2] } } }
    Current  = { param($Dev) $script:FD.Cur[[string]$Dev] }
    Native   = { param($Dev) $script:FD.Nat[[string]$Dev] }
    Set      = { param($Dev, $W, $H, $Hz, $Fo)
        $ok = @($script:FD.Modes[[string]$Dev] | Where-Object { $_[0] -eq $W -and $_[1] -eq $H -and ($Hz -eq 0 -or $_[2] -eq $Hz) }).Count -gt 0
        $script:FD.Log.Add("set $Dev ${W}x${H}@$Hz fo$Fo -> $(if ($ok) { 'ok' } else { 'bad' })")
        if (-not $ok) { return -2 }
        $script:FD.Cur[[string]$Dev] = @($W, $H, $(if ($Hz) { $Hz } else { 60 })); return 0 }
    Restore  = { param($Dev) $script:FD.Log.Add("restore $Dev"); if ($Dev) { $script:FD.Cur[[string]$Dev] = $script:FD.Nat[[string]$Dev] } else { $script:FD.Cur[''] = $script:FD.Nat[''] }; 0 }
    Gamma    = { param($Dev, $Bri, $Con, $Gam) $script:FD.Gamma[[string]$Dev] = $(if ($Bri -eq 0 -and $Con -eq 1 -and $Gam -eq 1) { 0 } else { 9000 }); $script:FD.Log.Add("gamma $Dev $Bri/$Con/$Gam"); $true }
    GammaDistance = { param($Dev) $script:FD.Gamma[[string]$Dev] }
}
$origFn3 = ${function:Test-FortniteRunning}
${function:Test-FortniteRunning} = { $false }
${function:Start-RestoreWatcher} = { $true }
$script:Launches = 0; ${function:Start-FortniteGame} = { $script:Launches++; $true }
$script:GameSettleMs = 0; $script:AutoRevertSettleMs = 0; $script:PendingApply = $null; $script:ImageDevice = $null

$sl = @(Get-ScreenList)
Check 'monitors listed, primary first, generic names hidden' ($sl.Count -eq 2 -and $sl[0].Primary -and $sl[0].Label -eq 'Main screen' -and $sl[1].Label -eq 'Screen 2 (DELL U2720Q)' -and $sl[1].Device -eq '\\.\DISPLAY2')
Check 'stretched resolutions per monitor' ((@(Get-StretchCandidates) -join ',') -eq '1440x1080,1280x960,1024x768' -and (@(Get-StretchCandidates '\\.\DISPLAY2') -join ',') -eq '1600x1200,1440x1080')
Check 'refresh rates of a resolution, highest first' ((@(Get-RefreshRates '1440x1080') -join ',') -eq '240,144,60' -and (@(Get-RefreshRates '1440x1080' '\\.\DISPLAY2') -join ',') -eq '165,60' -and @(Get-RefreshRates 'abc').Count -eq 0)
Check 'preset monitor: connected = used, primary or gone = primary' ((Resolve-ScreenDevice '\\.\DISPLAY2') -eq '\\.\DISPLAY2' -and (Resolve-ScreenDevice '\\.\DISPLAY1') -eq '' -and (Resolve-ScreenDevice '\\.\DISPLAY7') -eq '' -and (Resolve-ScreenDevice '') -eq '')

$r = Set-ScreenResolution '1440x1080' $true 240
Check 'refresh rate applied with the resolution (stretched)' ($r.Ok -and $r.Hz -eq 240 -and ($script:FD.Cur[''] -join 'x') -eq '1440x1080x240' -and $script:FD.Log[-1] -match 'fo1')
$r = Set-ScreenResolution '1280x960' $false 240
Check 'rate not offered: normal rate used, said in the message; black bars = driver scaling' ($r.Ok -and $r.Hz -eq 144 -and $r.Message -match 'refused' -and $script:FD.Log[-1] -match '@144 fo0')
$r = Set-ScreenResolution '1440x1080' $true
Check 'no rate chosen: normal rate first (as before)' ($r.Ok -and $r.Hz -eq 144)
[void](& $script:DisplayIO.Restore '')

# activate on the second monitor, then back to normal
$script:Store = New-DefaultStore
$m2 = New-Profile -Name 'M2' -Res '1440x1080' -Hz 165 -Mon '\\.\DISPLAY2' -Con 120 -MGfx $false
$res = Invoke-Activate $m2 $true $false @{}
Check 'preset on screen 2: its resolution + rate there, primary untouched' ($res.Ok -and ($script:FD.Cur['\\.\DISPLAY2'] -join 'x') -eq '1440x1080x165' -and ($script:FD.Cur[''] -join 'x') -eq '1920x1080x144')
Check 'colours on screen 2 only; screen 2 remembered for back to normal' ($script:FD.Gamma['\\.\DISPLAY2'] -gt 0 -and $script:FD.Gamma[''] -eq 0 -and (@(Get-TouchedScreens) -join ',') -eq '\\.\DISPLAY2')
Check 'tick gamma re-apply goes to screen 2' ($(Set-ImageAdjust 0 100 100 | Out-Null; $script:FD.Gamma['\\.\DISPLAY2'] -eq 0 -and $(Set-ImageAdjust 5 120 100 | Out-Null; $script:FD.Gamma['\\.\DISPLAY2'] -gt 0)))
Check 'screen 2 changed: seen as modified (state repair keeps "on")' ((Test-ScreenModified) -and (Test-ImageModified) -and -not (Repair-ActiveState $m2))
$script:Store.state.active = $true; Save-Store; Import-Store
Check 'touched monitors survive a restart (data.json)' ((@(Get-TouchedScreens) -join ',') -eq '\\.\DISPLAY2')
$res = Invoke-Deactivate @{}
Check 'back to normal: screen 2 and primary restored, colours neutral, list cleared' ($res.Ok -and ($script:FD.Cur['\\.\DISPLAY2'] -join 'x') -eq '2560x1440x165' -and $script:FD.Gamma['\\.\DISPLAY2'] -eq 0 -and $script:FD.Gamma[''] -eq 0 -and @(Get-TouchedScreens).Count -eq 0 -and -not (Test-ScreenModified) -and (Test-ImageModified) -eq $false)
# preset switched from screen 2 to the primary while on
[void](Invoke-Activate $m2 $true $false @{})
$p1 = New-Profile -Name 'P1' -Res '1280x960' -Hz 144 -Con 110 -MGfx $false
[void](Switch-ActivePreset $p1 $true $false @{})
Check 'switch to a primary-monitor preset: screen 2 back to normal, primary stretched at 144 Hz' (($script:FD.Cur['\\.\DISPLAY2'] -join 'x') -eq '2560x1440x165' -and $script:FD.Gamma['\\.\DISPLAY2'] -eq 0 -and ($script:FD.Cur[''] -join 'x') -eq '1280x960x144' -and $script:FD.Gamma[''] -gt 0 -and @(Get-TouchedScreens).Count -eq 0)
[void](Switch-ActivePreset $m2 $true $false @{})
Check 'switch back to screen 2: primary back to normal, screen 2 changed' (($script:FD.Cur[''] -join 'x') -eq '1920x1080x144' -and $script:FD.Gamma[''] -eq 0 -and ($script:FD.Cur['\\.\DISPLAY2'] -join 'x') -eq '1440x1080x165')
Reset-Screen
Check 'emergency reset: every touched monitor restored' (($script:FD.Cur['\\.\DISPLAY2'] -join 'x') -eq '2560x1440x165' -and @(Get-TouchedScreens).Count -eq 0)
$script:Store.state.active = $false
# a monitor unplugged since the preset was made: the primary is used
$gone = New-Profile -Name 'Gone' -Res '1440x1080' -Mon '\\.\DISPLAY5' -MGfx $false
$res = Invoke-Activate $gone $true $false @{}
Check 'monitor gone: preset applied to the primary' ($res.Ok -and $script:FD.Cur[''][0] -eq 1440 -and @(Get-TouchedScreens).Count -eq 0)
[void](Invoke-Deactivate @{})

# ---------- choosing the screen: name + number, renumbering, missing screen, one monitor, labels ----------
Write-Host "Options: which screen a preset applies to" -ForegroundColor Cyan
$mn = New-Profile -Name 'Named' -Res '1440x1080' -Hz 165 -Mon '\\.\DISPLAY2' -MonName "DELL U2720Q`r`n" -MGfx $false
Check 'screen name saved with the screen, cleaned; none without a screen' ($mn.monName -eq 'DELL U2720Q' -and (New-Profile -MonName 'DELL').monName -eq '' -and (New-Profile -Mon '\\.\DISPLAY2' -MonName ('x' * 200)).monName.Length -eq 60)
Check 'old preset (no screen name): loads unchanged' ((ConvertTo-Profile ([pscustomobject]@{ name = 'Old'; mon = '\\.\DISPLAY2' })).monName -eq '' -and (ConvertTo-Profile ([pscustomobject]@{ name = 'Old'; monName = 5 })).monName -eq '')
Check 'screen + name survive a share code round trip of the model; a received preset never carries either' ((ConvertTo-Json (ConvertTo-Profile $mn) -Compress) -eq (ConvertTo-Json $mn -Compress) -and -not (ConvertFrom-ShareProfile $mn).mon -and -not (ConvertFrom-ShareProfile $mn).monName)
Check 'same number, same model: found, not moved' ((Find-PresetScreen '\\.\DISPLAY2' 'DELL U2720Q').Device -eq '\\.\DISPLAY2' -and -not (Find-PresetScreen '\\.\DISPLAY2' 'DELL U2720Q').Moved)
Check 'old preset without a name: the number alone decides' ((Get-PresetScreen (ConvertTo-Profile ([pscustomobject]@{ name = 'Old'; mon = '\\.\DISPLAY2' }))).Device -eq '\\.\DISPLAY2')
$res = Invoke-ScreenActivate $mn $true
Check 'chosen screen: the game-resolution restore uses that screen native size (not the main one)' ($res.Ok -and (Get-DesktopSize) -eq '2560x1440' -and ($script:FD.Cur['\\.\DISPLAY2'] -join 'x') -eq '1440x1080x165')
Check 'no fallback note when the screen is there' (-not ($res.Messages -match 'not connected'))
Reset-Screen; $script:Store.state.active = $false

# Windows renumbered the screens (replug): the model name finds it again
$monsNow = $script:FD.Mons
$script:FD.Mons = @($monsNow[0], [pscustomobject]@{ Name = '\\.\DISPLAY3'; Primary = $false; Label = 'DELL U2720Q' })
foreach ($k in 'Modes', 'Cur', 'Nat') { $script:FD[$k]['\\.\DISPLAY3'] = $script:FD[$k]['\\.\DISPLAY2'] }; $script:FD.Gamma['\\.\DISPLAY3'] = 0
Clear-DisplayModeCache
$f = Find-PresetScreen '\\.\DISPLAY2' 'DELL U2720Q'
Check 'renumbered screen found again by its model name' ($f.Device -eq '\\.\DISPLAY3' -and $f.Moved -and -not $f.Missing)
$res = Invoke-Activate $mn $true $false @{}
Check 'renumbered: the preset is applied on the new number, the main screen untouched' ($res.Ok -and ($script:FD.Cur['\\.\DISPLAY3'] -join 'x') -eq '1440x1080x165' -and ($script:FD.Cur[''] -join 'x') -eq '1920x1080x144' -and (@(Get-TouchedScreens) -join ',') -eq '\\.\DISPLAY3')
[void](Invoke-Deactivate @{})
Check 'renumbered: back to normal puts it back' (($script:FD.Cur['\\.\DISPLAY3'] -join 'x') -eq '2560x1440x165' -and @(Get-TouchedScreens).Count -eq 0)
# the old number now belongs to another model, the saved model is gone: main screen + one line
$script:FD.Mons = @($monsNow[0], [pscustomobject]@{ Name = '\\.\DISPLAY2'; Primary = $false; Label = 'LG 27GL850' })
Clear-DisplayModeCache
$f = Find-PresetScreen '\\.\DISPLAY2' 'DELL U2720Q'
Check 'number reused by another model, saved model gone: not found (never the wrong screen)' ($f.Missing -and $f.Device -eq '' -and $f.Label -eq 'DELL U2720Q')
$res = Invoke-Activate $mn $true $false @{}
Check 'missing screen: applied on the main screen, one plain line says so' ($res.Ok -and $script:FD.Cur[''][0] -eq 1440 -and ($script:FD.Cur['\\.\DISPLAY2'] -join 'x') -eq '2560x1440x165' -and @($res.Messages | Where-Object { $_ -eq 'DELL U2720Q is not connected: using the main screen' }).Count -eq 1 -and @(Get-TouchedScreens).Count -eq 0)
[void](Invoke-Deactivate @{})
Check 'missing screen: back to normal restores the main screen' (($script:FD.Cur[''] -join 'x') -eq '1920x1080x144')
# two identical models: a renumbering cannot be told apart, so nothing is guessed
$script:FD.Mons = @($monsNow[0], [pscustomobject]@{ Name = '\\.\DISPLAY3'; Primary = $false; Label = 'DELL U2720Q' }, [pscustomobject]@{ Name = '\\.\DISPLAY4'; Primary = $false; Label = 'DELL U2720Q' })
Clear-DisplayModeCache
Check 'two identical models, saved number gone: not guessed' ((Find-PresetScreen '\\.\DISPLAY2' 'DELL U2720Q').Missing -and (Find-PresetScreen '\\.\DISPLAY4' 'DELL U2720Q').Device -eq '\\.\DISPLAY4')
# one monitor only
$script:FD.Mons = @($monsNow[0])
Clear-DisplayModeCache
Check 'one monitor: one entry, the drop-down has nothing to choose' (@(Get-ScreenList).Count -eq 1 -and @(Get-ScreenList)[0].Primary)
$res = Invoke-Activate $mn $true $false @{}
Check 'one monitor, preset made with two: main screen used + the line, nothing breaks' ($res.Ok -and $script:FD.Cur[''][0] -eq 1440 -and @($res.Messages | Where-Object { $_ -match 'not connected: using the main screen' }).Count -eq 1)
[void](Invoke-Deactivate @{})
$plain = New-Profile -Name 'Plain' -Res '1440x1080' -MGfx $false
Check 'preset on the main screen: never a fallback line' ((Get-ScreenFallbackNote $plain) -eq '' -and @((Invoke-Activate $plain $true $false @{}).Messages -match 'not connected').Count -eq 0)
[void](Invoke-Deactivate @{})
$script:FD.Mons = $monsNow
Clear-DisplayModeCache
Check 'screen drop-down labels: name and current resolution' ((Get-ScreenChoiceLabel (@(Get-ScreenList)[0])) -eq 'Main screen (1920x1080)' -and (Get-ScreenChoiceLabel (@(Get-ScreenList)[1])) -eq 'Screen 2 (DELL U2720Q, 2560x1440)')
Check 'screen rectangle: unknown without the seam, read through it when there is one' ($null -eq (Get-ScreenBounds '\\.\DISPLAY2') -and $(
    $script:DisplayIO.Bounds = { param($Dev) if ($Dev) { @(1920, 0, 2560, 1440) } else { @(0, 0, 1920, 1080) } }
    $b = Get-ScreenBounds '\\.\DISPLAY2'; $b0 = Get-ScreenBounds ''
    $script:DisplayIO.Remove('Bounds')
    $b.X -eq 1920 -and $b.Width -eq 2560 -and $b0.X -eq 0 -and $b0.Height -eq 1080))
$raw = '{"version":2,"presets":[],"state":{"active":false,"screens":["\\\\.\\DISPLAY2","C:\\x",5]},"settings":{"launchDelay":99,"autoRevert":"yes"}}'
[IO.File]::WriteAllText($script:App.DataFile, $raw, (New-Object Text.UTF8Encoding $false))
Import-Store
Check 'data.json: odd monitor list filtered, delay clamped, text booleans read' ((@(Get-TouchedScreens) -join ',') -eq '\\.\DISPLAY2' -and $script:Store.settings.launchDelay -eq 30 -and $script:Store.settings.autoRevert -eq $true)
$script:Store = New-DefaultStore
Check 'defaults: no delay, auto detect off, back to normal when the game closes on (P1-1)' ($script:Store.settings.launchDelay -eq 0 -and -not $script:Store.settings.autoDetect -and $script:Store.settings.autoRevert)

# ---------- window mode with a stretched screen (Windowed leaves a strip: Windowed fullscreen by default) ----------
Write-Host "Window mode with a stretched screen" -ForegroundColor Cyan
$wsec = '/Script/FortniteGame.FortGameUserSettings'
$wini = $sample -replace 'FullscreenMode=0', "FullscreenMode=2`r`nLastConfirmedFullscreenMode=2`r`nPreferredFullscreenMode=1"
function Reset-WIni { [IO.File]::WriteAllText($script:App.IniPath, $wini, (New-Object Text.UTF8Encoding $false)) }
function Get-WModes { $l = Read-IniLines $script:App.IniPath; "$(Get-IniValue $l $wsec 'FullscreenMode')/$(Get-IniValue $l $wsec 'LastConfirmedFullscreenMode')/$(Get-IniValue $l $wsec 'PreferredFullscreenMode')" }
$wkeys = { param($c) (@($c | Where-Object { $_.key -match 'FullscreenMode$' } | Sort-Object key | ForEach-Object { "$($_.key)=$($_.value)" }) -join ',') }
Check 'new Tryhard preset: Windowed fullscreen; other new presets keep' ((Get-DefaultProfile '1440x1080').wmode -eq 'wfull' -and (New-Profile -Name 'N').wmode -eq 'keep')
$kp = ConvertTo-Profile ([pscustomobject]@{ name = 'Old keep'; res = '1440x1080'; wmode = 'keep' })
Check 'existing preset with keep: read as keep (never rewritten)' ($kp.wmode -eq 'keep')
$script:Store = New-DefaultStore
$c = @(Get-ProfileGfxChanges $kp)
Check 'stretched + keep: Windowed fullscreen on the 3 keys (existing keys only)' ((& $wkeys $c) -eq 'FullscreenMode=1,LastConfirmedFullscreenMode=1,PreferredFullscreenMode=1' -and @($c | Where-Object { $_.key -match 'FullscreenMode$' -and -not $_.only }).Count -eq 0)
Check 'the preset object itself stays keep' ($kp.wmode -eq 'keep' -and (Get-EffectiveWMode $kp) -eq 'wfull')
$ks = ConvertTo-Profile $kp; $ks.mStretch = $false
Check 'stretch off + keep: window mode untouched' ((& $wkeys @(Get-ProfileGfxChanges $ks)) -eq '' -and (Get-EffectiveWMode $ks) -eq 'keep')
Check 'no resolution + keep: window mode untouched' ((& $wkeys @(Get-ProfileGfxChanges (New-Profile -Name 'NR'))) -eq '')
$wp = New-Profile -Name 'Win' -Res '1440x1080' -WMode 'win'
$fp = New-Profile -Name 'Full' -Res '1440x1080' -WMode 'full'
Check 'stretched screen: explicit Windowed kept, Fullscreen written as Windowed fullscreen' ((& $wkeys @(Get-ProfileGfxChanges $wp)) -eq 'FullscreenMode=2,LastConfirmedFullscreenMode=2' -and (& $wkeys @(Get-ProfileGfxChanges $fp)) -eq 'FullscreenMode=1,LastConfirmedFullscreenMode=1,PreferredFullscreenMode=1')
Check 'warning: one exact line for Windowed + stretched only' ((Get-WModeWarning $wp) -eq 'Windowed leaves a strip with stretched screens: use Windowed fullscreen' -and (Get-WModeWarning $fp) -eq '' -and (Get-WModeWarning $kp) -eq '' -and (Get-WModeWarning (New-Profile -WMode 'win')) -eq '')
$wq = ConvertTo-Profile $wp; $wq.mStretch = $false
$wg = ConvertTo-Profile $wp; $wg.mGfx = $false
Check 'Home warning (-Applied): only when it really stretches and writes the Fortnite settings' ((Get-WModeWarning $wp -Applied) -ne '' -and (Get-WModeWarning $wq -Applied) -eq '' -and (Get-WModeWarning $wg -Applied) -eq '' -and (Get-WModeWarning $wq) -ne '')
# activation + back to normal on a fake ini (Windowed 2/2/1 before FastConfig)
Reset-WIni
$script:Store = New-DefaultStore
$r = Invoke-Activate $kp $true $false @{}
$sk = @(@($script:Store.snapshot) | Where-Object { $_.key -match 'FullscreenMode$' } | Sort-Object key | ForEach-Object { "$($_.key)=$($_.value)" }) -join ','
Check "activate (stretched, keep): Windowed fullscreen written ($(Get-WModes))" ($r.Ok -and (Get-WModes) -eq '1/1/1' -and (Read-GfxSettings).wmode -eq 'wfull')
Check "snapshot holds the ORIGINAL window mode ($sk)" ($sk -eq 'FullscreenMode=2,LastConfirmedFullscreenMode=2,PreferredFullscreenMode=1')
$r = Invoke-Activate $kp $true $false @{}
Check 'activate again: snapshot not overwritten' ((@($script:Store.snapshot | Where-Object { $_.key -eq 'FullscreenMode' })[0].value) -eq '2' -and @($script:Store.snapshot | Where-Object { $_.key -eq 'FullscreenMode' }).Count -eq 1)
$r = Invoke-Deactivate @{}
Check "back to normal: window mode restored to what it was ($(Get-WModes)), resolution too" ($r.Ok -and (Get-WModes) -eq '2/2/1' -and (Get-IniAnyValue (Read-IniLines $script:App.IniPath) 'ResolutionSizeX') -eq '1920' -and $null -eq $script:Store.snapshot)
# preset switch while on: a preset without resolution gets the original mode back, an explicit mode wins over the snapshot
[void](Invoke-Activate $kp $true $false @{})
[void](Switch-ActivePreset (New-Profile -Name 'NRfull' -WMode 'full') $true $false @{})
Check "switch to a preset without resolution but with Fullscreen: its own mode ($(Get-WModes))" ((Get-WModes) -eq '0/0/0')
[void](Switch-ActivePreset (New-Profile -Name 'NRkeep') $true $false @{})
Check "switch to a preset without resolution, keep: original mode back ($(Get-WModes))" ((Get-WModes) -eq '2/2/1')
[void](Switch-ActivePreset $wp $true $false @{})
Check "switch to explicit Windowed (stretched): kept as chosen ($(Get-WModes))" ((Get-WModes) -eq '2/2/1')
[void](Invoke-Deactivate @{})
Check "back to normal after switching around: original mode ($(Get-WModes))" ((Get-WModes) -eq '2/2/1' -and $null -eq $script:Store.snapshot)
# game open at back to normal: written once it closes (same queue as the resolution)
${function:Test-FortniteRunning} = { [bool]$script:FakeFnW }
$script:FakeFnW = $false
[void](Invoke-Activate $kp $true $false @{})
$script:FakeFnW = $true
[void](Invoke-Deactivate @{})
Check "back to normal with the game open: nothing written yet ($(Get-WModes))" ((Get-WModes) -eq '1/1/1' -and $script:Store.state.pendingRestore)
$script:FakeFnW = $false
$m = Invoke-PendingRestore
Check "game closed: original window mode written ($(Get-WModes))" ((Get-WModes) -eq '2/2/1' -and -not $script:Store.state.pendingRestore -and $null -eq $script:Store.snapshot)
${function:Test-FortniteRunning} = { $false }
# snapshot from an older version (resolution keys only), Tryhard still on: the window keys are merged from the file
Reset-WIni
$script:Store = New-DefaultStore
$script:Store.snapshot = @([pscustomobject]@{ section = '*'; key = 'ResolutionSizeX'; value = '1920' }); $script:Store.state.active = $true
[void](Invoke-Activate $kp $true $false @{})
Check 'old snapshot: window keys merged with the values FastConfig never changed' ((@($script:Store.snapshot | Where-Object { $_.key -eq 'FullscreenMode' })[0].value) -eq '2' -and (Get-WModes) -eq '1/1/1')
[void](Invoke-Deactivate @{})
Check 'old snapshot: back to normal restores the window mode too' ((Get-WModes) -eq '2/2/1')
Check 'resolution-only restore list: window keys in, quality keys out' (@(Get-GfxRestoreChanges -ResolutionOnly @([pscustomobject]@{ section = $wsec; key = 'FullscreenMode'; value = '2' }, [pscustomobject]@{ section = 'ScalabilityGroups'; key = 'sg.ShadowQuality'; value = '3' })).Count -eq 1)
Reset-Ini
$script:Store = New-DefaultStore

# ---------- delay before launching the game ----------
$script:Waits = New-Object Collections.Generic.List[int]
$hk = @{ Pause = { param($ms) $script:Waits.Add([int]$ms) } }
Reset-Ini
$script:Launches = 0
[void](Invoke-Activate (New-Profile -Name 'D' -MScreen $false) $true $true $hk 5)
Check 'delay: 5 s wait right before the launch' ($script:Waits -contains 5000 -and $script:Launches -eq 1)
$script:Waits.Clear(); $script:Launches = 0
[void](Invoke-Activate (New-Profile -Name 'D' -MScreen $false) $true $true $hk 99)
Check 'delay capped at 30 s' ($script:Waits -contains 30000 -and $script:Waits -notcontains 99000 -and $script:Launches -eq 1)
$script:Waits.Clear(); $script:Launches = 0
[void](Invoke-Activate (New-Profile -Name 'D' -MScreen $false) $true $false $hk 10)
Check 'no launch: no wait' ($script:Waits -notcontains 10000 -and $script:Launches -eq 0)
[void](Invoke-Deactivate @{})

# ---------- activate when the game starts / back to normal when the game closes ----------
$fn = 'FortniteClient-Win64-Shipping'
$t0 = Get-Date
Reset-AutoSwitch
Check 'auto: first look with the game already running = nothing' ((Step-AutoSwitch $fn $false $true $true $t0) -eq '')
Check 'auto: game keeps running = nothing (no loop)' ((Step-AutoSwitch $fn $false $true $true $t0) -eq '')
Reset-AutoSwitch; [void](Step-AutoSwitch '' $false $true $true $t0)
Check 'auto: game starts, Tryhard off, switch on = activate' ((Step-AutoSwitch $fn $false $true $true $t0) -eq 'activate')
Check 'auto: once only' ((Step-AutoSwitch $fn $true $true $true $t0) -eq '')
Check 'auto: game closes after running while on = revert' ((Step-AutoSwitch '' $true $true $true $t0) -eq 'revert')
Check 'auto: closed stays closed = nothing' ((Step-AutoSwitch '' $false $true $true $t0) -eq '')
Reset-AutoSwitch; [void](Step-AutoSwitch '' $false $false $true $t0)
Check 'auto: activate switch off = nothing when the game starts' ((Step-AutoSwitch $fn $false $false $true $t0) -eq '')
Check 'auto: game closed while Tryhard off = nothing' ((Step-AutoSwitch '' $false $false $true $t0) -eq '')
Reset-AutoSwitch; [void](Step-AutoSwitch '' $true $false $true $t0)   # manual activate (+ launch): FastConfig re-syncs, game not up yet
[void](Step-AutoSwitch $fn $true $false $true $t0)
Check 'auto: manual activate, game ran, closes = revert' ((Step-AutoSwitch '' $true $false $true $t0) -eq 'revert')
Reset-AutoSwitch; [void](Step-AutoSwitch $fn $true $false $false $t0)
Check 'auto: back-to-normal switch off = nothing' ((Step-AutoSwitch '' $true $false $false $t0) -eq '')
Reset-AutoSwitch; [void](Step-AutoSwitch $fn $false $false $true $t0)   # user pressed Back to normal while playing
Check 'auto: back to normal by hand while playing, then close = nothing' ((Step-AutoSwitch '' $false $false $true $t0) -eq '')
$script:AutoRevertSettleMs = 30000
Reset-AutoSwitch; [void](Step-AutoSwitch $fn $true $false $true $t0)
Check 'auto: game gone 10 s = wait (restart, update)' ((Step-AutoSwitch '' $true $false $true $t0) -eq '' -and (Step-AutoSwitch '' $true $false $true $t0.AddSeconds(10)) -eq '')
Check 'auto: quick restart cancels the revert' ((Step-AutoSwitch $fn $true $false $true $t0.AddSeconds(15)) -eq '' -and (Step-AutoSwitch '' $true $false $true $t0.AddSeconds(20)) -eq '')
Check 'auto: launcher still there = not closed' ((Step-AutoSwitch '' $true $false $true $t0.AddSeconds(60) $true) -eq '' -and (Step-AutoSwitch '' $true $false $true $t0.AddSeconds(61)) -eq '')
Check 'auto: gone for 30 s = revert' ((Step-AutoSwitch '' $true $false $true $t0.AddSeconds(92)) -eq 'revert')
$script:AutoRevertSettleMs = 0

# autoSwitchV1 no longer turns autoRevert off (P1-1: an automatic activation goes back to normal when the game closes)
. (Join-Path $script:Root 'src\app\Product.ps1')
$script:Store = New-DefaultStore; $script:Store.settings.autoRevert = $true
Initialize-ProductSettings
$a1 = $script:Store.settings.autoRevert
$script:Store.settings.autoRevert = $false; Initialize-ProductSettings
Check 'migration: autoSwitchV1 keeps autoRevert on, and a later off is kept' ($a1 -and -not $script:Store.settings.autoRevert -and $script:Store.settings.autoSwitchV1)

# restore the real functions
$script:DisplayIO = $realDisplayIO; $script:ImageDevice = $null
${function:Test-FortniteRunning} = $origFn3
foreach ($f in 'Start-RestoreWatcher', 'Start-FortniteGame') { Remove-Item "Function:\$f" -ErrorAction SilentlyContinue }
foreach ($f in 'ScreenMode', 'FortniteRestore', 'TryhardService') { $p = Join-Path $script:Root "src\core\$f.ps1"; if (-not (Test-Path -LiteralPath $p)) { $p = Join-Path $script:Root "src\v2\core\$f.ps1" }; . $p }
$script:Store = New-DefaultStore
