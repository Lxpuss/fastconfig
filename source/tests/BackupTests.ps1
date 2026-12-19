# Export / import everything (.fcbackup), on the temporary data folder only. Dot-sourced by Run-Tests.ps1 after
# AccountTests.ps1 (which left one saved Epic account "main" and one key preset "friend" in the temp data folder).
Write-Host "Backup: export / import everything" -ForegroundColor Cyan
$bd = Join-Path $tmp 'backup'; New-Item -ItemType Directory -Force $bd | Out-Null
$keep = @{ presets = @($script:Store.presets); lib = $script:Store.settings.crossLibrary; tune = $script:Store.settings.padTune; hist = $script:Store.settings.padHistory }

$pa = ConvertTo-Profile ([pscustomobject]@{ name = 'Alpha'; res = '1440x1080'; bri = 5; con = 110; gam = 100 })
$pb = ConvertTo-Profile ([pscustomobject]@{ name = 'Beta'; res = ''; bri = 0; con = 100; gam = 120 })
$script:Store.presets = @($pa, $pb)
$script:Store.settings.crossLibrary = @(Add-CrossLibraryItem @() 'Mine' (New-CrossConfig $null))
[void](Set-PadTune (Get-PadPresetTune 'Fast turn' (New-PadTune)))
$script:Store.settings.activeAccount = 'main'; Save-Store
$file = Join-Path $bd 'all.fcbackup'
$r = Export-AppBackup $file
$txt = [IO.File]::ReadAllText($file)
Check "export: file written ($($r.Message))" ($r.Ok -and (Test-Path $file))
Check 'export: never the Epic logins or the account choice' ($txt -notmatch 'TOKEN_|OFF_A|activeAccount|launchAccount|"accounts"' -and @(Get-Accounts).Count -ge 1)
$o = ConvertFrom-Json $txt
Check 'export: versioned format with presets, crosshairs, controller, key presets' ($o.format -eq 'fastconfig-backup' -and $o.version -eq 1 -and @($o.presets).Count -eq 2 -and @($o.crossLibrary).Count -eq 1 -and $o.padTune.rCurve -lt 0 -and @($o.keyPresets).Count -eq @(Get-KeyPresets).Count -and @($o.keyPresets)[0].name -eq 'Friend')
$rb = Read-AppBackup $file
Check "read: ok with a summary ($($rb.Summary))" ($rb.Ok -and $rb.Summary -match '^2 presets, 1 crosshair, 1 key preset, controller settings')

# merge: changed preset kept as "Alpha (2)", identical one skipped, own presets kept, key preset added under a new name
$pa2 = ConvertTo-Profile ([pscustomobject]@{ name = 'Alpha'; res = '1440x1080'; bri = -8; con = 110; gam = 100 })
$pe = ConvertTo-Profile ([pscustomobject]@{ name = 'Extra'; bri = 1 })
$script:Store.presets = @($pa2, $pb, $pe); $script:Store.settings.crossLibrary = @()
[void](Set-PadTune (New-PadTune))
Remove-KeyPreset 'friend'; $keysBefore = @(Get-KeyPresets).Count
$m = Import-AppBackup $rb.Backup 'merge'
$names = @($script:Store.presets | ForEach-Object { $_.name })
Check "merge: $($names -join ', ')" ($m.Ok -and $names.Count -eq 4 -and $names -contains 'Alpha (2)' -and $names -contains 'Extra' -and @($names | Where-Object { $_ -eq 'Beta' }).Count -eq 1)
Check 'merge: crosshair back, controller settings taken' (@(ConvertTo-CrossLibrary $script:Store.settings.crossLibrary).Count -eq 1 -and (Get-PadTune).rCurve -lt 0 -and (Get-PadTune).preset -eq 'Fast turn')
Check 'merge: deleted key preset comes back from the file' (@(Get-KeyPresets).Count -eq $keysBefore + 1 -and (@(Get-KeyPresets) | Where-Object { $_.id -eq 'friend' }) -and (Get-Item (Join-Path (Get-AccountPaths).KeyDir 'friend.sav')).Length -eq 2048)
Check 'merge: data.json copied first' ($m.Snapshot -and (Test-Path $m.Snapshot) -and (Split-Path $m.Snapshot -Parent) -eq (Join-Path $script:App.DataDir 'backups'))
$again = Import-AppBackup $rb.Backup 'merge'
Check 'merge twice: nothing duplicated (presets, crosshairs, key presets)' ($again.Ok -and @($script:Store.presets).Count -eq 4 -and @(ConvertTo-CrossLibrary $script:Store.settings.crossLibrary).Count -eq 1 -and @(Get-KeyPresets).Count -eq $keysBefore + 1)
# replace
$rp = Import-AppBackup $rb.Backup 'replace'
Check 'replace: presets are exactly the file''s' ($rp.Ok -and (@($script:Store.presets | ForEach-Object { $_.name }) -join ',') -eq 'Alpha,Beta' -and [int]@($script:Store.presets)[0].bri -eq 5)
Check 'replace: the store on disk matches' ((@((Get-Content -Raw $script:App.DataFile | ConvertFrom-Json).presets | ForEach-Object { $_.name }) -join ',') -eq 'Alpha,Beta')

# strict reading
$w = { param($n, $s) $p = Join-Path $bd $n; [IO.File]::WriteAllText($p, $s); $p }
Check 'refuses a missing file' (-not (Read-AppBackup (Join-Path $bd 'nope.fcbackup')).Ok)
Check 'refuses text that is not JSON' (-not (Read-AppBackup (& $w 'a.fcbackup' 'hello, this is not json at all')).Ok)
Check 'refuses another JSON format' (-not (Read-AppBackup (& $w 'b.fcbackup' '{"format":"other","version":1,"presets":[]}')).Ok)
Check 'refuses a JSON array' (-not (Read-AppBackup (& $w 'c.fcbackup' '[{"format":"fastconfig-backup","version":1}]')).Ok)
$nv = Read-AppBackup (& $w 'd.fcbackup' '{"format":"fastconfig-backup","version":99,"presets":[]}')
Check 'refuses a newer version with a clear message' (-not $nv.Ok -and $nv.Message -match 'newer')
Check 'refuses a missing / bad version' (-not (Read-AppBackup (& $w 'e.fcbackup' '{"format":"fastconfig-backup","version":"abc"}')).Ok)
$capWas = $script:BackupMaxBytes; $script:BackupMaxBytes = 200
Check 'refuses a file over the size cap' (-not (Read-AppBackup $file).Ok)
$script:BackupMaxBytes = $capWas
$hostile = @{
    format = 'fastconfig-backup'; version = 1
    presets = @(@{ name = '$(Remove-Item C:\x)'; bri = 9999; gam = -5 }, 'junk', 42, $null)
    crossLibrary = @(@{ name = 'X'; json = 'not json' }, @{ name = 'ok'; json = '{}' })
    padTune = @{ rIn = 500; rCurve = -900; tPress = 'x' }
    padHistory = @(@{ date = '2026-01-01T00:00:00'; l = 3.3 }, @{ date = 'never'; l = 1 })
    keyPresets = @(@{ name = 'Bad'; data = '!!!notbase64' }, @{ name = 'Tiny'; data = [Convert]::ToBase64String([byte[]](1..10)) }, @{ name = "Ok`nkeys"; data = [Convert]::ToBase64String((New-Object byte[] 2048)) })
}
$hb = Read-AppBackup (& $w 'h.fcbackup' (ConvertTo-Json $hostile -Depth 6))
$c = $hb.Backup
Check 'hostile file: values rebuilt and clamped, nothing executed' ($hb.Ok -and @($c.Presets).Count -eq 1 -and $c.Presets[0].name -eq '$(Remove-Item C:\x)' -and [int]$c.Presets[0].bri -eq 30 -and (Test-Path $tmp))
Check 'hostile file: bad crosshair skipped, tune clamped, bad history dropped' (@($c.CrossLibrary).Count -eq 1 -and $c.PadTune.rIn -eq 40 -and $c.PadTune.rCurve -eq -100 -and $c.PadTune.tPress -eq 50 -and @($c.PadHistory).Count -eq 1)
Check 'hostile file: bad / tiny key data skipped, name cleaned' (@($c.KeyPresets).Count -eq 1 -and $c.KeyPresets[0].Name -eq 'Ok keys' -and $c.KeyPresets[0].Bytes.Length -eq 2048)

# a backup made without key presets
$nk = Join-Path $bd 'nokeys.fcbackup'
Check 'export without key presets' ((Export-AppBackup $nk -NoKeys).Ok -and @((ConvertFrom-Json ([IO.File]::ReadAllText($nk))).keyPresets).Count -eq 0)

$script:Store.presets = $keep.presets; $script:Store.settings.crossLibrary = $keep.lib; $script:Store.settings.padTune = $keep.tune; $script:Store.settings.padHistory = $keep.hist
$script:Store.settings.activeAccount = ''; Save-Store

# ---------- settings inside the backup (P1-1), Replace safety (P1-3) ----------
Write-Host "Backup: settings, hotkeys, Replace safety" -ForegroundColor Cyan
$sv0 = $script:Store.settings.PSObject.Copy(); $pr0 = @($script:Store.presets); $wk0 = $script:Store.working; $cur0 = $script:Cur
$defKeys = @((New-DefaultSettings).PSObject.Properties | ForEach-Object { $_.Name })
$lost = @($defKeys | Where-Object { $_ -notin $script:BackupSettingsOwn -and $_ -notin $script:BackupSettingsSkip -and -not (Get-BackupSettings).PSObject.Properties[$_] -and $null -ne $script:Store.settings.PSObject.Properties[$_] -and $null -ne $script:Store.settings.$_ })
Check "settings walk: every default key is exported, has its own field or is skipped on purpose ($($lost -join ','))" ($lost.Count -eq 0)
$script:Store.presets = @((ConvertTo-Profile ([pscustomobject]@{ name = 'RtA'; bri = 3 })), (ConvertTo-Profile ([pscustomobject]@{ name = 'RtB'; bri = 4 })))
$script:Store.settings.statsProfiles = @([pscustomobject]@{ name = 'MyStats'; data = [pscustomobject]@{ style = 'mono'; size = 12 } })
$script:Store.settings.decorFontFav = @('Arial', 'Segoe UI')
$script:Store.settings.hotkeys = [pscustomobject]@{ crosshair = 'Ctrl + Alt + 7' }
Save-Store
$rf = Join-Path $bd 'rt.fcbackup'
$rr = Export-AppBackup $rf
$rtxt = [IO.File]::ReadAllText($rf)
Check 'round trip: export carries statsProfiles, decor fonts, hotkeys' ($rr.Ok -and $rtxt -match 'MyStats' -and $rtxt -match 'Segoe UI' -and $rtxt -match 'Ctrl \+ Alt \+ 7')
$script:Store.settings.statsProfiles = @(); $script:Store.settings.decorFontFav = @(); $script:Store.settings.hotkeys = [pscustomobject]@{}
$script:Store.presets = @((ConvertTo-Profile ([pscustomobject]@{ name = 'Other' })))
$rrb = Read-AppBackup $rf
Check 'round trip: summary mentions the settings' ($rrb.Ok -and $rrb.Summary -match 'settings')
$ri = Import-AppBackup $rrb.Backup 'replace'
Check "Replace: ok, asks the window to reload ($($ri.Message))" ($ri.Ok -and $ri.Reload -and @($script:Store.presets).Count -eq 2 -and $null -eq $script:Store.working)
Check 'Replace: statsProfiles, decor fonts and hotkeys come back' (@($script:Store.settings.statsProfiles).Count -eq 1 -and @($script:Store.settings.decorFontFav) -contains 'Segoe UI' -and (Get-HotkeyBinding 'crosshair') -eq 'Ctrl + Alt + 7')
$ph = [pscustomobject]@{ format = 'fastconfig-backup'; version = 1; presets = @(); settings = [pscustomobject]@{ hotkeyEnabled = $true } }
$emptyFile = Join-Path $bd 'nopresets.fcbackup'; [IO.File]::WriteAllText($emptyFile, (ConvertTo-Json $ph -Depth 5))
$er = Read-AppBackup $emptyFile
$before = @($script:Store.presets).Count
$ei = if ($er.Ok) { Import-AppBackup $er.Backup 'replace' } else { [pscustomobject]@{ Ok = $false } }
Check 'Replace with a file that has no presets is refused (nothing wiped)' (-not $ei.Ok -and @($script:Store.presets).Count -eq $before)
# preset stretchMode survives a restore; an older file (global stretch = false, no stretchMode) gives its presets black bars
$sm = Join-Path $bd 'stretch.fcbackup'
[IO.File]::WriteAllText($sm, (ConvertTo-Json @{ format = 'fastconfig-backup'; version = 1; presets = @(@{ name = 'SmBars'; stretchMode = 'bars' }, @{ name = 'SmFill'; stretchMode = 'fill' }) } -Depth 5))
$null = Import-AppBackup (Read-AppBackup $sm).Backup 'replace'
Check 'restore keeps each preset''s stretchMode' ((@($script:Store.presets | Where-Object { $_.name -eq 'SmBars' })[0].stretchMode) -eq 'bars' -and (@($script:Store.presets | Where-Object { $_.name -eq 'SmFill' })[0].stretchMode) -eq 'fill')
$sm2 = Join-Path $bd 'stretch-old.fcbackup'
[IO.File]::WriteAllText($sm2, (ConvertTo-Json @{ format = 'fastconfig-backup'; version = 1; presets = @(@{ name = 'SmOld' }); settings = @{ stretch = $false } } -Depth 5))
$null = Import-AppBackup (Read-AppBackup $sm2).Backup 'replace'
Check 'restore of an older file (global stretch off): presets get black bars' ((@($script:Store.presets | Where-Object { $_.name -eq 'SmOld' })[0].stretchMode) -eq 'bars')
# the reorganised keys (closeAction, streamShow) travel with the older ones they replace; startMode stays on this PC (WP6)
$script:Store.settings.closeAction = 'quit'; $script:Store.settings.closeToTray = $false
$script:Store.settings.streamShow = @('crosshair', 'mic'); $script:Store.settings.streamOverlays = $true; $script:Store.settings.startMode = 'login'
$kf = Join-Path $bd 'keys.fcbackup'; [void](Export-AppBackup $kf); $ktxt = [IO.File]::ReadAllText($kf); $ko = ConvertFrom-Json $ktxt
Check 'export: closeAction and streamShow go out, startMode and reorgVersion stay on this PC' ($ko.settings.closeAction -eq 'quit' -and (@($ko.settings.streamShow) -join ',') -eq 'crosshair,mic' -and -not $ko.settings.PSObject.Properties['startMode'] -and -not $ko.settings.PSObject.Properties['reorgVersion'])
Check 'export: no token, password or cookie anywhere in the file' ($ktxt -notmatch '(?i)"[a-z_]*(access_?token|refresh_?token|password|cookie|deviceauth|client_?secret)[a-z_]*"\s*:\s*"[^"]+')
$old = Join-Path $bd 'old-style.fcbackup'
[IO.File]::WriteAllText($old, (ConvertTo-Json @{ format = 'fastconfig-backup'; version = 1; presets = @(@{ name = 'RzOld' }); settings = @{ closeToTray = $false; streamOverlays = $false } } -Depth 5))
$ro = Read-AppBackup $old; $null = Import-AppBackup $ro.Backup 'replace'
Check 'restore of an older file (closeToTray / streamOverlays only): the new keys follow' ($script:Store.settings.closeAction -eq 'quit' -and -not $script:Store.settings.closeToTray -and @($script:Store.settings.streamShow).Count -eq 0 -and -not $script:Store.settings.streamOverlays)
$new = Join-Path $bd 'new-style.fcbackup'
[IO.File]::WriteAllText($new, (ConvertTo-Json @{ format = 'fastconfig-backup'; version = 1; presets = @(@{ name = 'RzNew' }); settings = @{ closeAction = 'tray'; streamShow = @('stats', 'bogus', 'mic'); startMode = 'game' } } -Depth 5))
$rn = Read-AppBackup $new; $null = Import-AppBackup $rn.Backup 'replace'
Check 'restore of a new file: closeAction sets closeToTray, streamShow cleaned and sets streamOverlays, startMode ignored' ($script:Store.settings.closeAction -eq 'tray' -and $script:Store.settings.closeToTray -and (@($script:Store.settings.streamShow) -join ',') -eq 'stats,mic' -and -not $script:Store.settings.streamOverlays -and $script:Store.settings.startMode -eq 'login')
$script:Store.settings = $sv0; $script:Store.presets = $pr0; $script:Store.working = $wk0; $script:Cur = $cur0; Save-Store
