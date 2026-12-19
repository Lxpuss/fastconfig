# Export / import everything in one file (.fcbackup): Tryhard presets (with their crosshair and overlay settings),
# "My crosshairs", the stats and session overlay settings, the controller settings and drift history, and the Fortnite
# key presets (file name + bytes, base64). NEVER the saved Epic account logins, never a token, never app paths.
# The file is plain JSON:  { format = 'fastconfig-backup'; version = 1; app; created; presets; crossLibrary;
#                            statsOverlay; sessionOverlay; customOverlays; padTune; padHistory; keyPresets = [{ name; data }];
#                            decorItems; decorImages = [{ file; data }] }   (Decor pictures: base64, 24 MB in all, src\core\Decor.ps1)
# Import is strict: size cap, format + version check, every value rebuilt through the same converters as data.json
# (ConvertTo-Profile, ConvertTo-CrossLibrary, New-StatsConfig, ConvertTo-PadTune...). Nothing in the file is executed.
# Before anything changes, data.json is copied to <data>\backups\. Logic only: the page with the buttons is src\app\BackupPage.ps1 (tool "Backup").

$script:BackupFormat = 'fastconfig-backup'
$script:BackupVersion = 1
$script:BackupMaxBytes = 64MB   # key presets + Decor pictures (base64)
$script:BackupMaxPresets = 200
$script:BackupMaxKeys = 30

function Get-BackupProp($O, [string]$Name) {
    if ($null -eq $O -or $O -is [string] -or $O -is [ValueType]) { return $null }
    $p = $O.PSObject.Properties[$Name]; if ($p) { return $p.Value }; return $null
}

# ---------- Settings inside a backup ----------
# Every key of New-DefaultSettings travels in the backup's "settings" object, except the keys below. A test walks the
# defaults and checks that each key is exported, has its own backup field, or is listed in $script:BackupSettingsSkip.
# Own field (a stricter converter reads them back): the My crosshairs / stats / overlay / controller / Decor parts.
$script:BackupSettingsOwn = @('crossLibrary', 'statsOverlay', 'sessionOverlay', 'customOverlays', 'padTune', 'padHistory', 'decorItems')
# Never exported: Epic account choices, this PC's game list, run state, one-time migration flags, macros switches.
$script:BackupSettingsSkip = @('activeAccount', 'launchAccount', 'activeGame', 'games', 'gameProfiles', 'gamesVersion', 'modulesVersion',
    'modulesActive', 'modulesMemo', 'uiRevision2', 'kbLayoutDone', 'shippedPresets', 'firstRunDone', 'whatsNewSeen', 'autoSwitchV1', 'autoFollowVersion', 'lastPreset',
    'presetsVersion', 'launchWith', 'playtime', 'macrosEnabled', 'macroKeysInGames',
    'startWithWindows', 'startMinimized', 'startOnGame', 'startMethod', 'startVersion', 'startMode', 'reorgVersion', 'gpuVendor', 'epicPath',   # start with Windows (and startMode) is about THIS PC's sign-in (src\core\Startup.ps1)
    'recap', 'rulesWarningHide',   # this PC's own: a file never switches the recap on nor hides the warning at launch
    'netChoice',                   # this player's answer on this PC: a file never opens the internet
    'appVolume',   # this PC's own programs: a file never switches it on or changes a level
    'clips', 'screenRec', 'screenshot')   # capture modules: folders of this PC, and a file from someone else must never switch a recorder on

function Get-BackupSettings {
    $s = $script:Store.settings; $o = [ordered]@{}
    foreach ($p in (New-DefaultSettings).PSObject.Properties) {
        $n = $p.Name
        if ($script:BackupSettingsSkip -contains $n -or $script:BackupSettingsOwn -contains $n) { continue }
        $sp = $s.PSObject.Properties[$n]
        if ($sp -and $null -ne $sp.Value) {
            if ($n -eq 'micOverlay' -and (Test-Path Function:\Get-MicConfigPublic)) { $o[$n] = Get-MicConfigPublic $sp.Value }   # never the Discord secret / tokens
            else { $o[$n] = $sp.Value }
        }
    }
    return [pscustomobject]$o
}

function ConvertTo-BackupText($V, [int]$Max) {
    if ($V -isnot [string]) { return $null }
    $t = ($V -replace '[\x00-\x1F\x7F]', ' ').Trim()
    if ($t.Length -gt $Max) { return $null }
    return $t
}

# One settings value, rebuilt by its default's type (or by a dedicated rule for the list keys). $null = drop it.
function ConvertTo-BackupSettingValue([string]$Name, $Value, $Default) {
    if ($null -eq $Value) { return $null }
    switch ($Name) {
        { @('bgColor', 'textColor', 'accent2', 'accent3') -ccontains $_ } { if ($Value -is [string] -and $Value -cmatch '\A(#[0-9A-Fa-f]{6})?\z') { return $Value }; return $null }
        'accent' { if ($Value -is [string] -and $Value -cmatch '\A(#[0-9A-Fa-f]{6}|[A-Za-z]{1,20})\z') { return $Value }; return $null }
        'userThemes' { return , @(ConvertTo-UserThemes $Value) }   # same rules as Merge-Settings (Storage.ps1)
        'themeAreas' { if ($Value -is [string]) { return (ConvertTo-ThemeAreaText $Value) }; return $null }
        'hotkeys' {
            if ($Value -is [string] -or $Value -is [ValueType]) { return $null }
            $o = [ordered]@{}
            foreach ($p in $Value.PSObject.Properties) {
                if ($p.Name -cnotmatch '^[A-Za-z0-9]{1,12}$' -or $p.Value -isnot [string]) { continue }
                $t = ConvertTo-BackupText $p.Value 60
                if ($null -eq $t -or $t -notmatch '^[A-Za-z0-9 +]*$') { continue }
                if ($t -and (Get-Command ConvertTo-BindingSpec -ErrorAction SilentlyContinue)) { $sp = ConvertTo-BindingSpec $t; $t = if ($sp) { $sp.Text } else { '' } }
                $o[$p.Name] = $t
            }
            return [pscustomobject]$o
        }
        'nowPlaying' {
            if (-not (Get-Command ConvertTo-NowPlayingConfig -ErrorAction SilentlyContinue)) { return $null }
            if ($Value -is [string] -or $Value -is [ValueType]) { return $null }
            return (ConvertTo-NowPlayingConfig $Value)
        }
        'micOverlay' {
            if (-not (Test-Path Function:\Get-MicConfigPublic)) { return $null }
            if ($Value -is [string] -or $Value -is [ValueType]) { return $null }
            return (Get-MicConfigPublic $Value)   # never carries the Discord secret or tokens
        }
        'netDiag' {
            if (-not (Test-Path Function:\ConvertTo-NetDiagConfig)) { return $null }
            if ($Value -is [string] -or $Value -is [ValueType]) { return $null }
            return (ConvertTo-NetDiagConfig $Value)
        }
        'statsProfiles' {
            $out = @()
            foreach ($e in @($Value | Select-Object -First 12)) {
                $n = ConvertTo-BackupText (Get-BackupProp $e 'name') 32; $d = Get-BackupProp $e 'data'
                if (-not $n -or $null -eq $d -or $d -is [string] -or $d -is [ValueType]) { continue }
                if ((ConvertTo-Json -InputObject $d -Depth 8 -Compress).Length -gt 30000) { continue }
                $out += [pscustomobject]@{ name = $n; data = $d }
            }
            return , @($out)
        }
        { $_ -eq 'decorFontFav' -or $_ -eq 'decorFontRecent' } {
            if (-not (Get-Command ConvertTo-DecorFontList -ErrorAction SilentlyContinue)) { return $null }
            return , @(ConvertTo-DecorFontList $Value $(if ($Name -eq 'decorFontFav') { 30 } else { 8 }))
        }
        'padDriftSlots' {
            if (-not (Get-Command ConvertTo-DriftSlots -ErrorAction SilentlyContinue)) { return $null }
            return , @(ConvertTo-DriftSlots $Value)
        }
        'padButtonMap' {
            if (-not (Get-Command ConvertTo-PadButtonMap -ErrorAction SilentlyContinue)) { return $null }
            return (ConvertTo-PadButtonMap $Value)
        }
        'crossSlots' {
            $out = @()
            foreach ($e in @($Value | Select-Object -First 5)) {
                $t = ConvertTo-BackupText (Get-BackupProp $e 'text') 24; $it = ConvertTo-BackupText (Get-BackupProp $e 'item') 80
                $out += [pscustomobject]@{ vk = (Limit-Int (Get-BackupProp $e 'vk') 0 255 0); text = $(if ($null -ne $t) { $t } else { '' }); item = $(if ($null -ne $it) { $it } else { '' }) }
            }
            return , @($out)
        }
        'crossCal' {
            $out = @()
            foreach ($e in @($Value | Select-Object -First 8)) {
                $w = Limit-Int (Get-BackupProp $e 'w') 0 20000 0; $h = Limit-Int (Get-BackupProp $e 'h') 0 20000 0
                if ($w -lt 1 -or $h -lt 1) { continue }
                $at = ConvertTo-BackupText (Get-BackupProp $e 'at') 40
                $out += [pscustomobject]@{ w = $w; h = $h; maxPct = (Limit-Int (Get-BackupProp $e 'maxPct') 0 2000 0); zone = (Limit-Int (Get-BackupProp $e 'zone') -1 100 -1)
                    inner = (Limit-Int (Get-BackupProp $e 'inner') -1 100 -1); exp100 = (Limit-Int (Get-BackupProp $e 'exp100') 0 400 0); smooth = (Limit-Int (Get-BackupProp $e 'smooth') -1 100 -1); at = $(if ($null -ne $at) { $at } else { '' }) }
            }
            return , @($out)
        }
        'optKillApps' {
            return , @(@($Value | Select-Object -First 50 | ForEach-Object { ConvertTo-BackupText $_ 60 } | Where-Object { $_ -and $_ -match '^[A-Za-z0-9._ -]+$' } | Select-Object -Unique))
        }
        'quickMenuHide' {   # same rules as Merge-Settings (Storage.ps1)
            return , @(@($Value | Select-Object -First 60 | Where-Object { $_ -is [string] -and $_ -match '\A[a-z:]{1,32}\z' } | Select-Object -Unique))
        }
        { @('quickMenuOpacity', 'quickMenuSize', 'quickMenuPosition', 'quickMenuScreen') -contains $_ } {
            if ($Value -is [bool] -or $Value -isnot [ValueType]) { return $null }
            $lim = @{ quickMenuOpacity = 50, 100; quickMenuSize = 80, 130; quickMenuPosition = 0, 8; quickMenuScreen = 0, 15 }[$Name]
            return (Limit-Int $Value $lim[0] $lim[1] ([int]$Default))
        }
        'quickMenuOrder' {
            return , @(@($Value | Select-Object -First 60 | Where-Object { $_ -is [string] -and $_ -match '\A[a-z]{1,24}\z' } | Select-Object -Unique))
        }
        { $_ -eq 'hotkey' -or $_ -eq 'quickMenuKey' } {
            # a blocked or unreadable combo in the file is dropped (yours stays)
            if (Get-Command ConvertTo-BindingSpec -ErrorAction SilentlyContinue) { if ($Value -isnot [string]) { return $null }; $sp = ConvertTo-BindingSpec $Value; if ($sp) { return $sp.Text }; return $null }
        }
        'launchDelay' { if ($Value -is [bool] -or $Value -isnot [ValueType]) { return $null }; return (Limit-Int $Value 0 30 ([int]$Default)) }
        'closeAction' { if ($Value -is [string] -and @('tray', 'quit') -ccontains $Value) { return $Value }; return $null }
        'streamShow' {   # only the modules that can be shown on stream (Storage.ps1 $script:StreamShowIds)
            return , @(@($Value | Select-Object -First 40 | ForEach-Object { ConvertTo-BackupText $_ 30 } | Where-Object { $_ -and @($script:StreamShowIds) -ccontains $_ } | Select-Object -Unique))
        }
        { @('modulesOn', 'modulesOff', 'modulesFav', 'modulesSeen', 'menuOrder', 'activateModules') -contains $_ } {
            return , @(@($Value | Select-Object -First 40 | ForEach-Object { ConvertTo-BackupText $_ 30 } | Where-Object { $_ -and $_ -match '^[A-Za-z0-9_-]+$' } | Select-Object -Unique))
        }
    }
    if ($Default -is [bool]) { if ($Value -is [bool]) { return $Value }; return $null }
    if ($Default -is [int] -or $Default -is [long] -or $Default -is [double]) {
        if ($Value -is [bool] -or $Value -isnot [ValueType]) { return $null }
        $d = [double]$Value; if ([double]::IsNaN($d) -or [double]::IsInfinity($d)) { return $null }
        return $(if ($Default -is [double]) { [Math]::Max(-100000.0, [Math]::Min(100000.0, $d)) } else { Limit-Int $Value -100000 100000 ([int]$Default) })
    }
    if ($Default -is [string]) { $t = ConvertTo-BackupText $Value 200; if ($null -ne $t -and $t -match '^[\w #:.,+()/-]*$') { return $t }; return $null }
    return $null   # any other key (objects, lists with no rule): not taken from a file
}

# The "settings" part of a backup file -> { key = clean value }. Unknown keys and the skipped ones are ignored.
function ConvertTo-BackupSettings($Raw) {
    $out = [ordered]@{}
    if ($null -eq $Raw -or $Raw -is [string] -or $Raw -is [ValueType]) { return $out }
    foreach ($p in (New-DefaultSettings).PSObject.Properties) {
        $n = $p.Name
        if ($script:BackupSettingsSkip -contains $n -or $script:BackupSettingsOwn -contains $n) { continue }
        $v = Get-BackupProp $Raw $n
        if ($null -eq $v) { continue }
        try { $c = ConvertTo-BackupSettingValue $n $v $p.Value } catch { Write-Log WARN "Backup setting $n skipped: $($_.Exception.Message)"; continue }
        if ($null -ne $c) { $out[$n] = $c }
    }
    Remove-BackupHotkeyDuplicates $out
    return $out
}

# Two bindings of a file on one combo: the first wins (quick menu, then Screen, then the module keys in order).
function Remove-BackupHotkeyDuplicates($Out) {
    $used = @{}
    $off = { param($n) $Out.Contains($n) -and $Out[$n] -eq $false }
    if ($Out.Contains('quickMenuKey') -and -not (& $off 'quickMenu') -and $Out['quickMenuKey']) { $used[[string]$Out['quickMenuKey']] = $true }
    if ($Out.Contains('hotkey') -and -not (& $off 'hotkeyEnabled') -and $Out['hotkey']) {
        if ($used[[string]$Out['hotkey']]) { if ($Out.Contains('hotkeyEnabled')) { $Out['hotkeyEnabled'] = $false } }
        elseif (-not $Out.Contains('hotkeyEnabled') -or $Out['hotkeyEnabled']) { $used[[string]$Out['hotkey']] = $true }
    }
    if ($Out.Contains('hotkeys') -and $null -ne $Out['hotkeys']) {
        foreach ($p in @($Out['hotkeys'].PSObject.Properties)) {
            if (-not $p.Value) { continue }
            if ($used[[string]$p.Value]) { $p.Value = '' } else { $used[[string]$p.Value] = $true }
        }
    }
}

# ---------- Per-game options inside a backup ----------
# Only the switches of each game's page (never paths, accounts or presets of this PC).
function Get-BackupGameOptions {
    @(@(Get-BackupProp $script:Store.settings 'gameProfiles') | Where-Object { $_ -and $_.id } | ForEach-Object {
        [pscustomobject]@{ id = [string]$_.id; launchAfter = (Get-BackupProp $_ 'launchAfter'); launchDelay = (Get-BackupProp $_ 'launchDelay'); autoActivate = (Get-BackupProp $_ 'autoActivate'); autoRevert = (Get-BackupProp $_ 'autoRevert'); renderer = (Get-BackupProp $_ 'renderer') } })
}
function ConvertTo-BackupGameOptions($Raw) {
    $out = @()
    foreach ($e in @($Raw | Select-Object -First 60)) {
        $id = Get-BackupProp $e 'id'
        if ($id -isnot [string] -or $id -cnotmatch '\A(exe:)?[A-Za-z0-9._ -]{1,64}\z') { continue }
        $o = [pscustomobject]@{ id = $id; launchAfter = $null; launchDelay = $null; autoActivate = $null; autoRevert = $null; renderer = $null }
        $v = Get-BackupProp $e 'renderer'; if ($id -eq 'fortnite' -and $v -is [string] -and @('', 'es31', 'sm6', 'sm5') -ccontains $v) { $o.renderer = $v }
        foreach ($n in 'launchAfter', 'autoActivate', 'autoRevert') { $v = Get-BackupProp $e $n; if ($v -is [bool]) { $o.$n = $v } }
        $d = Get-BackupProp $e 'launchDelay'
        if ($null -ne $d -and $d -isnot [bool] -and $d -is [ValueType]) { $o.launchDelay = Limit-Int $d 0 30 0 }
        $out += $o
    }
    return , @($out)
}
# Replace: the file's choices. Merge: only options never set here. A file made before per-game options (replace): its global
# switches become Fortnite's, as they did then.
function Import-BackupGameOptions($Backup, [bool]$Replace) {
    if (-not (Get-Command Get-GameProfile -ErrorAction SilentlyContinue)) { return }
    $list = @(); if ($Backup.PSObject.Properties['GameOptions']) { $list = @($Backup.GameOptions | Where-Object { $_ }) }
    if (-not $list.Count -and $Replace -and $Backup.PSObject.Properties['Settings'] -and $Backup.Settings) {
        $o = [pscustomobject]@{ id = 'fortnite'; launchAfter = $null; launchDelay = $null; autoActivate = $null; autoRevert = $null }
        foreach ($n in 'launchAfter', 'launchDelay', 'autoRevert') { if ($Backup.Settings.Contains($n)) { $o.$n = $Backup.Settings[$n] } }
        $list = @($o)
    }
    foreach ($o in $list) {
        $p = Get-GameProfile $o.id   # catalog games are made, other games only when they are here
        if (-not $p) { continue }
        foreach ($n in 'launchAfter', 'launchDelay', 'autoActivate', 'autoRevert', 'renderer') {
            if (-not $o.PSObject.Properties[$n] -or -not $p.PSObject.Properties[$n]) { continue }
            if ($null -ne $o.$n -and ($Replace -or $null -eq $p.$n)) { $p.$n = $o.$n }
        }
    }
}

function New-AppBackup([switch]$NoKeys) {
    $s = $script:Store.settings
    $keys = @()
    if (-not $NoKeys -and (Get-Command Get-KeyPresets -ErrorAction SilentlyContinue)) {
        $dir = (Get-AccountPaths).KeyDir
        foreach ($k in @(Get-KeyPresets)) {
            $f = Join-Path $dir "$(Get-SafeFileId ([string]$k.id)).sav"
            if (-not (Test-Path -LiteralPath $f)) { continue }
            $len = (Get-Item -LiteralPath $f).Length
            if ($len -lt 1024 -or $len -gt 8MB) { continue }
            $keys += [pscustomobject]@{ name = [string]$k.name; data = [Convert]::ToBase64String([IO.File]::ReadAllBytes($f)) }
            if ($keys.Count -ge $script:BackupMaxKeys) { break }
        }
    }
    # My crosshairs pictures as base64 (paths become "img:<n>", src\core\CrossLib.ps1)
    $xb = if (Get-Command Export-CrossBackupImages -ErrorAction SilentlyContinue) { Export-CrossBackupImages @(Get-BackupProp $s 'crossLibrary' | Where-Object { $null -ne $_ }) } else { $null }
    [pscustomobject]@{
        format         = $script:BackupFormat
        version        = $script:BackupVersion
        app            = [string]$script:App.Version
        created        = (Get-Date).ToString('s')
        presets        = @($script:Store.presets | Where-Object { $null -ne $_ })
        crossLibrary   = $(if ($xb) { @($xb.Items) } else { @(Get-BackupProp $s 'crossLibrary' | Where-Object { $null -ne $_ }) })
        crossImages    = $(if ($xb) { @($xb.Images) } else { @() })
        statsOverlay   = (Get-BackupProp $s 'statsOverlay')
        sessionOverlay = (Get-BackupProp $s 'sessionOverlay')
        customOverlays = @(Get-BackupProp $s 'customOverlays' | Where-Object { $null -ne $_ })
        padTune        = $(if (Get-Command Get-PadTune -ErrorAction SilentlyContinue) { Get-PadTune } else { $null })
        padHistory     = @(Get-BackupProp $s 'padHistory' | Where-Object { $null -ne $_ })
        keyPresets     = @($keys)
        settings       = (Get-BackupSettings)
        gameOptions    = @(Get-BackupGameOptions)
        decorItems    = $(if (Get-Command ConvertTo-DecorItems -ErrorAction SilentlyContinue) { @(ConvertTo-DecorItems (Get-BackupProp $s 'decorItems')) } else { @() })
        decorImages    = $(if (Get-Command Get-DecorBackupImages -ErrorAction SilentlyContinue) { @(Get-DecorBackupImages @(ConvertTo-DecorItems (Get-BackupProp $s 'decorItems'))) } else { @() })
    }
}

function Export-AppBackup([string]$Path, [switch]$NoKeys) {
    $res = [pscustomobject]@{ Ok = $false; Message = ''; Summary = '' }
    try {
        $b = New-AppBackup -NoKeys:$NoKeys
        $json = ConvertTo-Json -InputObject $b -Depth 12 -Compress
        $tmp = "$Path.tmp"
        [IO.File]::WriteAllText($tmp, $json, (New-Object Text.UTF8Encoding $false))
        Move-Item -LiteralPath $tmp -Destination $Path -Force
        $res.Ok = $true; $res.Summary = Format-BackupSummary (ConvertTo-AppBackup $b)
        $res.Message = Tx 'Saved: {0}' $res.Summary
    } catch { Write-Log ERROR "Backup export: $($_.Exception.Message)"; $res.Message = (Tx 'Could not write the backup file') }
    return $res
}

# Clean backup from a parsed file: only known parts, each rebuilt and capped. $null when it is not a FastConfig backup.
function ConvertTo-AppBackup($O) {
    if ($null -eq $O -or $O -is [string] -or $O -is [ValueType] -or $O -is [array]) { return $null }
    if ([string](Get-BackupProp $O 'format') -ne $script:BackupFormat) { return $null }
    $c = [pscustomobject]@{ Presets = @(); CrossLibrary = @(); StatsOverlay = $null; SessionOverlay = $null; CustomOverlays = @(); PadTune = $null; PadHistory = @(); KeyPresets = @(); DecorItems = @(); DecorImages = @(); CrossFiles = @(); GameOptions = @(); Settings = [ordered]@{} }
    # one bad value never loses the file: each part (and each preset) is read on its own, a failing one is left out
    $part = { param($What, $Do) try { . $Do } catch { Write-Log WARN "Backup part '$What' skipped: $($_.Exception.Message)" } }
    . $part 'settings' { $c.Settings = ConvertTo-BackupSettings (Get-BackupProp $O 'settings') }
    . $part 'game options' { $c.GameOptions = ConvertTo-BackupGameOptions (Get-BackupProp $O 'gameOptions') }   # i18n-ok
    if (Get-Command ConvertTo-DecorItems -ErrorAction SilentlyContinue) {
        . $part 'decor pictures' { $c.DecorImages = @(ConvertTo-DecorBackupImages (Get-BackupProp $O 'decorImages')) }   # i18n-ok
        . $part 'decor' { $c.DecorItems = @(ConvertTo-DecorItems (Get-BackupProp $O 'decorItems')) }
    }
    # stretchMode (fill | bars) is per preset and kept as the file has it; a file from before the reorganisation has only the global
    # settings.stretch (false = black bars): its presets get 'bars' so the restore loses nothing
    $oldBars = ((Get-BackupProp (Get-BackupProp $O 'settings') 'stretch') -eq $false)
    $c.Presets = @(@(Get-BackupProp $O 'presets') | Select-Object -First $script:BackupMaxPresets | ForEach-Object {
        $raw = $_
        try {
            $p = ConvertTo-Profile $raw
            if ($p -and $oldBars -and $null -eq (Get-BackupProp $raw 'stretchMode')) { $p.stretchMode = 'bars' }
            $p
        } catch { Write-Log WARN "Backup preset skipped: $($_.Exception.Message)" } } | Where-Object { $_ -and $_.name })
    . $part 'crosshairs' {
        $xlib = Get-BackupProp $O 'crossLibrary'
        if (Get-Command Read-CrossBackupImages -ErrorAction SilentlyContinue) {
            # pictures checked in memory; a bad one drops every picture (the crosshairs come without them), nothing is written here
            $x = Read-CrossBackupImages @($xlib) @(Get-BackupProp $O 'crossImages')
            if ($x.Ok) { $xlib = @($x.Items); $c.CrossFiles = @($x.Files) } else { Write-Log WARN "Backup crosshair pictures: $($x.Message)" }
        }
        if (Get-Command ConvertTo-CrossLibrary -ErrorAction SilentlyContinue) { $c.CrossLibrary = @(ConvertTo-CrossLibrary $xlib) }
    }
    if (Get-Command ConvertTo-CustomOverlays -ErrorAction SilentlyContinue) { . $part 'custom overlays' { $c.CustomOverlays = @(ConvertTo-CustomOverlays (Get-BackupProp $O 'customOverlays')) } }   # i18n-ok
    . $part 'stats overlay' {   # i18n-ok
        $so = Get-BackupProp $O 'statsOverlay'
        if ($null -ne $so -and $so -isnot [string] -and $so -isnot [ValueType] -and (Get-Command New-StatsConfig -ErrorAction SilentlyContinue)) { $c.StatsOverlay = New-StatsConfig $so }
    }
    . $part 'session overlay' {   # i18n-ok
        $se = Get-BackupProp $O 'sessionOverlay'
        if ($null -ne $se -and $se -isnot [string] -and $se -isnot [ValueType] -and (Get-Command New-SessionConfig -ErrorAction SilentlyContinue)) { $c.SessionOverlay = New-SessionConfig $se }
    }
    . $part 'controller' {
        $pt = Get-BackupProp $O 'padTune'
        if ($null -ne $pt -and $pt -isnot [string] -and $pt -isnot [ValueType] -and (Get-Command ConvertTo-PadTune -ErrorAction SilentlyContinue)) { $c.PadTune = ConvertTo-PadTune $pt }
    }
    if (Get-Command ConvertTo-PadHistory -ErrorAction SilentlyContinue) { . $part 'drift history' { $c.PadHistory = @(ConvertTo-PadHistory (Get-BackupProp $O 'padHistory')) } }   # i18n-ok
    . $part 'key presets' {   # i18n-ok
        $keys = New-Object Collections.ArrayList
        foreach ($k in @(Get-BackupProp $O 'keyPresets')) {
            if ($keys.Count -ge $script:BackupMaxKeys) { break }
            $n = (([string](Get-BackupProp $k 'name')) -replace '[\x00-\x1F\x7F]', ' ').Trim(); if ($n.Length -gt 30) { $n = $n.Substring(0, 30).Trim() }
            $d = Get-BackupProp $k 'data'
            if (-not $n -or $d -isnot [string] -or $d.Length -gt 11200000 -or $d -notmatch '^[A-Za-z0-9+/]+={0,2}$') { continue }
            try { $bytes = [Convert]::FromBase64String($d) } catch { continue }
            if ($bytes.Length -lt 1024 -or $bytes.Length -gt 8MB) { continue }
            [void]$keys.Add([pscustomobject]@{ Name = $n; Bytes = $bytes })
        }
        $c.KeyPresets = $keys.ToArray()
    }
    return $c
}

function Format-BackupSummary($C) {
    if (-not $C) { return '' }
    $parts = @((Txn @($C.Presets).Count '{0} preset' '{0} presets'))   # zero counts are left out (only the presets always say how many)
    if (@($C.CrossLibrary).Count) { $parts += (Txn @($C.CrossLibrary).Count '{0} crosshair' '{0} crosshairs') }
    if (@($C.KeyPresets).Count) { $parts += (Txn @($C.KeyPresets).Count '{0} key preset' '{0} key presets') }
    if ($C.PadTune -or @($C.PadHistory).Count) { $parts += (Tx 'controller settings') }
    if (@($C.CustomOverlays).Count) { $parts += (Txn @($C.CustomOverlays).Count '{0} custom overlay' '{0} custom overlays') }
    if ($C.StatsOverlay -or $C.SessionOverlay) { $parts += (Tx 'overlay settings') }
    if (@($C.DecorItems).Count) { $parts += (Txn @($C.DecorItems).Count '{0} decor item' '{0} decor items') }
    if ($C.Settings -and @($C.Settings.Keys).Count) { $parts += (Tx 'settings') }
    return ($parts -join ', ')
}

# Reads and checks a file. Ok = $false with a readable message when anything is wrong; nothing is changed here.
function Read-AppBackup([string]$Path) {
    $res = [pscustomobject]@{ Ok = $false; Message = ''; Backup = $null; Summary = '' }
    try {
        if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { $res.Message = (Tx 'File not found'); return $res }
        $len = (Get-Item -LiteralPath $Path).Length
        if ($len -gt $script:BackupMaxBytes) { $res.Message = (Tx 'This file is too large to be a FastConfig backup'); return $res }
        if ($len -lt 20) { $res.Message = (Tx 'This is not a FastConfig backup'); return $res }
        try { $o = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)) } catch { $res.Message = (Tx 'This is not a FastConfig backup (unreadable)'); return $res }
        if ($null -eq $o -or $o -is [array] -or [string](Get-BackupProp $o 'format') -ne $script:BackupFormat) { $res.Message = (Tx 'This is not a FastConfig backup'); return $res }
        $v = 0
        if (-not [int]::TryParse([string](Get-BackupProp $o 'version'), [ref]$v) -or $v -lt 1) { $res.Message = (Tx 'This backup has no valid version'); return $res }
        if ($v -gt $script:BackupVersion) { $res.Message = (Tx 'This backup comes from a newer FastConfig. Update FastConfig first.'); return $res }
        $c = ConvertTo-AppBackup $o
        if (-not $c) { $res.Message = (Tx 'This is not a FastConfig backup'); return $res }
        $res.Backup = $c; $res.Summary = Format-BackupSummary $c; $res.Ok = $true
    } catch { Write-Log ERROR "Backup read: $($_.Exception.Message)"; $res.Message = (Tx 'Could not read the backup file') }
    return $res
}

# Copy of data.json taken before an import (the 10 newest are kept).
function Save-DataSnapshot([string]$Reason = 'before-import') {
    $file = $script:App.DataFile
    if (-not (Test-Path -LiteralPath $file)) { Save-Store }
    $dir = Join-Path $script:App.DataDir 'backups'
    [void](New-Item -ItemType Directory -Force -Path $dir)
    $dst = Join-Path $dir ("data-$Reason-" + (Get-Date).ToString('yyyyMMdd-HHmmss-fff') + '.json')
    Copy-Item -LiteralPath $file -Destination $dst -Force
    $old = @(Get-ChildItem -LiteralPath $dir -Filter 'data-*.json' | Sort-Object Name)
    if ($old.Count -gt 10) { $old[0..($old.Count - 11)] | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue } }
    return $dst
}

# A preset's content without its name, for "same preset?" (backup merge). Both sides go through ConvertTo-Profile first: a stored
# preset may be an older entry (fields missing, other order or number types) while the file's ones are rebuilt, so the raw JSON
# differed and every merge of your own backup added "Name (2)", "(3)"... (docs\REVIEW-usability-final.md P2-7). The crosshair and
# input overlay copies are left out: they are on-screen modules that travel between presets, not preset content.
function Get-PresetBody($P) {
    $c = $null
    try { $c = ConvertTo-Profile $P } catch { $c = $null }
    if (-not $c) { $c = $P.PSObject.Copy() }
    $c.name = ''
    foreach ($f in 'mCross', 'cross', 'mOver', 'over') { if ($c.PSObject.Properties[$f]) { $c.PSObject.Properties.Remove($f) } }
    return (ConvertTo-Json $c -Depth 10 -Compress)
}

function Set-StoreSetting([string]$Name, $Value) {
    $s = $script:Store.settings
    if ($null -eq $s.PSObject.Properties[$Name]) { $s | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force } else { $s.$Name = $Value }
}

# Settings of a backup (ConvertTo-BackupSettings). Replace: every one becomes the file's. Merge: only what can be added
# without overwriting a choice you made (stats looks by name, font favourites, calibrations of other game sizes, weapon
# keys when none is set, hotkeys that are empty here and not used by another binding); plain switches stay yours.
function Import-BackupSettings($Clean, [bool]$Replace) {
    if ($null -eq $Clean -or @($Clean.Keys).Count -eq 0) { return }
    if ($Replace) { foreach ($k in @($Clean.Keys)) { Set-StoreSetting $k $Clean[$k] }; Sync-ImportedMirrors $Clean; return }
    $s = $script:Store.settings
    $mine = { param($n) $p = $s.PSObject.Properties[$n]; if ($p -and $null -ne $p.Value) { @($p.Value) } else { @() } }
    foreach ($k in @($Clean.Keys)) {
        $v = $Clean[$k]
        switch ($k) {
            'statsProfiles' {
                $have = @(& $mine $k); $names = @($have | ForEach-Object { [string](Get-BackupProp $_ 'name') })
                $add = @(@($v) | Where-Object { $names -notcontains [string]$_.name })
                if ($add.Count) { Set-StoreSetting $k @(@($have + $add) | Select-Object -First 12) }
            }
            'decorFontFav' { Set-StoreSetting $k @(@(@(& $mine $k) + @($v)) | Select-Object -Unique | Select-Object -First 30) }
            'decorFontRecent' { Set-StoreSetting $k @(@(@(& $mine $k) + @($v)) | Select-Object -Unique | Select-Object -First 8) }
            'padDriftSlots' {
                $have = @(& $mine $k)
                $new = @(@($v) | Where-Object { $e = $_; -not @($have | Where-Object { [int](Get-BackupProp $_ 'slot') -eq [int]$e.slot }).Count })
                if ($new.Count) { Set-StoreSetting $k @(@($have + $new) | Select-Object -First 4) }
            }
            'crossCal' {
                $have = @(& $mine $k)
                $new = @(@($v) | Where-Object { $e = $_; -not @($have | Where-Object { [int](Get-BackupProp $_ 'w') -eq [int]$e.w -and [int](Get-BackupProp $_ 'h') -eq [int]$e.h }).Count })
                if ($new.Count) { Set-StoreSetting $k @(@($have + $new) | Select-Object -Last 8) }
            }
            'padButtonMap' { if ($null -ne $v -and -not $script:Store.settings.padButtonMap) { Set-StoreSetting $k $v } }
            'crossSlots' {
                if (@(@(& $mine $k) | Where-Object { [int](Get-BackupProp $_ 'vk') -gt 0 }).Count -eq 0 -and @(@($v) | Where-Object { $_.vk -gt 0 }).Count) {
                    Set-StoreSetting $k @($v)
                    if ($Clean.Contains('crossSlotsOn')) { Set-StoreSetting 'crossSlotsOn' $Clean['crossSlotsOn'] }
                }
            }
            'hotkeys' {
                $cur = $s.PSObject.Properties['hotkeys']; $o = [ordered]@{}
                if ($cur -and $null -ne $cur.Value -and $cur.Value -isnot [string] -and $cur.Value -isnot [ValueType]) { foreach ($p in $cur.Value.PSObject.Properties) { $o[$p.Name] = [string]$p.Value } }
                $used = @($o.Values | Where-Object { $_ })
                if ((Get-BackupProp $s 'hotkeyEnabled') -eq $true) { $used += [string](Get-BackupProp $s 'hotkey') }
                if ((Get-BackupProp $s 'quickMenu') -eq $true) { $used += [string](Get-BackupProp $s 'quickMenuKey') }
                foreach ($p in $v.PSObject.Properties) {
                    if ($p.Value -and -not $o[$p.Name] -and $used -notcontains $p.Value) { $o[$p.Name] = $p.Value; $used += $p.Value }
                }
                Set-StoreSetting 'hotkeys' ([pscustomobject]$o)
            }
        }
    }
}

# The reorganised keys (closeAction, streamShow) and the older ones they replace (closeToTray, streamOverlays) travel together in a
# backup. A file made before the reorganisation holds only the old ones: the new keys follow them (and the other way round), so a
# restored backup never leaves the two out of step. startMode never comes from a file (it is about this PC's sign-in).
function Sync-ImportedMirrors($Clean) {
    if ($null -eq $Clean) { return }
    if ($Clean.Contains('closeAction')) { Set-StoreSetting 'closeToTray' ([string]$Clean['closeAction'] -ceq 'tray') }
    elseif ($Clean.Contains('closeToTray')) { Set-StoreSetting 'closeAction' $(if ([bool]$Clean['closeToTray']) { 'tray' } else { 'quit' }) }
    $three = @('crosshair', 'overlays', 'decor')
    if ($Clean.Contains('streamShow')) {
        # the list is the truth; when the file also says streamOverlays differently (hand-made file) the old yes / no is rebuilt from the list
        Set-StoreSetting 'streamOverlays' ([bool]@(@($Clean['streamShow']) | Where-Object { $_ -in $three }).Count)
    } elseif ($Clean.Contains('streamOverlays')) {
        if ([bool]$Clean['streamOverlays']) { Set-StoreSetting 'streamShow' ([string[]]@('crosshair', 'overlays', 'stats', 'decor', 'nowplaying', 'mic')) }
        else { Set-StoreSetting 'streamShow' ([string[]]@()) }
    }
}

# Files a backup import may write (crosshair pictures, Decor pictures, key presets), so a failed import can take them out again.
function Get-BackupFileSet {
    $set = @{}
    $dirs = @((Join-Path $script:App.DataDir 'crosshairs'))
    if (Get-Command Get-DecorDir -ErrorAction SilentlyContinue) { $dirs += (Get-DecorDir) }
    if (Get-Command Get-AccountPaths -ErrorAction SilentlyContinue) { $dirs += (Get-AccountPaths).KeyDir }
    foreach ($d in $dirs) {
        if (-not (Test-Path -LiteralPath $d)) { continue }
        foreach ($f in @(Get-ChildItem -LiteralPath $d -File -ErrorAction SilentlyContinue)) { $set[$f.FullName] = $true }
    }
    return $set
}
function Restore-BackupFileSet($Before, $KeyIndexBytes) {
    try {
        $now = Get-BackupFileSet
        foreach ($f in @($now.Keys)) { if (-not $Before.ContainsKey($f)) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue } }
        if (Get-Command Get-AccountPaths -ErrorAction SilentlyContinue) {
            $ki = (Get-AccountPaths).KeyIndex
            if ($null -ne $KeyIndexBytes) { [IO.File]::WriteAllBytes($ki, $KeyIndexBytes) } elseif (Test-Path -LiteralPath $ki) { Remove-Item -LiteralPath $ki -Force -ErrorAction SilentlyContinue }
        }
    } catch { Write-Log WARN "Backup rollback files: $($_.Exception.Message)" }
}

# $Mode 'merge': the file's presets, crosshairs and drift tests are added to yours (same name: kept as "Name (2)",
# identical ones skipped). 'replace': your presets, crosshairs and drift tests become the file's.
# Both modes: the overlay and controller settings in the file are taken; key presets are always added, never deleted.
function Import-AppBackup($Backup, [string]$Mode = 'merge') {
    $res = [pscustomobject]@{ Ok = $false; Message = ''; Snapshot = ''; Reload = $false }
    if (-not $Backup) { $res.Message = (Tx 'Nothing to import'); return $res }
    $replace = ($Mode -eq 'replace')
    # Replace with a file that holds no preset would leave the app with none: refused before anything is touched
    if ($replace -and @(@($Backup.Presets) | Where-Object { $_ }).Count -eq 0) { $res.Message = (Tx 'This backup has no presets: nothing was replaced'); return $res }
    try { $res.Snapshot = Save-DataSnapshot } catch { Write-Log ERROR "Backup snapshot: $($_.Exception.Message)"; $res.Message = (Tx 'Could not save a copy of your data first: nothing was imported'); return $res }
    # files written by this import (pictures, key presets) are taken out again if it fails half way
    $filesBefore = Get-BackupFileSet
    $keyIdxBytes = $null; if (Get-Command Get-AccountPaths -ErrorAction SilentlyContinue) { $ki = (Get-AccountPaths).KeyIndex; if (Test-Path -LiteralPath $ki) { $keyIdxBytes = [IO.File]::ReadAllBytes($ki) } }
    try {
        # presets
        if ($replace) { $script:Store.presets = @(@($Backup.Presets) | ForEach-Object { $_.PSObject.Copy() }); $script:Store.working = $null }   # the working copy belonged to the old presets (the window reloads it)
        else {
            foreach ($src in @($Backup.Presets)) {
                $p = $src.PSObject.Copy()   # the backup object itself is never changed (it can be imported again)
                # already here (same values, under its name or an earlier "Name (2)" copy): skipped
                $body = Get-PresetBody $p; $rx = '^' + [regex]::Escape([string]$p.name) + ' \(\d+\)$'
                if (@(@($script:Store.presets) | Where-Object { ($_.name -eq $p.name -or $_.name -match $rx) -and (Get-PresetBody $_) -eq $body }).Count) { continue }
                if (@(@($script:Store.presets) | Where-Object { $_.name -eq $p.name }).Count) { $p.name = Get-UniquePresetName $p.name }
                $script:Store.presets = @($script:Store.presets) + $p
            }
        }
        # my crosshairs
        $lib = if ($replace) { @($Backup.CrossLibrary) } else {
            $have = @(@(ConvertTo-CrossLibrary $script:Store.settings.crossLibrary) | ForEach-Object { $_.json })
            @(ConvertTo-CrossLibrary $script:Store.settings.crossLibrary) + @(@($Backup.CrossLibrary) | Where-Object { $have -notcontains $_.json })
        }
        if (@($Backup.CrossFiles).Count -and (Get-Command Save-CrossBackupImages -ErrorAction SilentlyContinue)) { Save-CrossBackupImages @($Backup.CrossFiles) }
        Set-StoreSetting 'crossLibrary' @(ConvertTo-CrossLibrary $lib)
        # overlays and controller
        if ($Backup.StatsOverlay) { Set-StoreSetting 'statsOverlay' $Backup.StatsOverlay }
        if ($Backup.SessionOverlay) { Set-StoreSetting 'sessionOverlay' $Backup.SessionOverlay }
        # custom key overlays: replace = the file's; merge = yours + the file's new ones (same name and keys = skipped), 6 at most
        if (Get-Command ConvertTo-CustomOverlays -ErrorAction SilentlyContinue) {
            $mine = @(ConvertTo-CustomOverlays (Get-BackupProp $script:Store.settings 'customOverlays'))
            $co = if ($replace) { @($Backup.CustomOverlays) } else {
                $sig = @($mine | ForEach-Object { "$($_.name)|$(@($_.keys) -join ',')" })   # i18n-ok
                @($mine) + @(@($Backup.CustomOverlays) | Where-Object { $sig -notcontains "$($_.name)|$(@($_.keys) -join ',')" } | ForEach-Object { $x = $_.PSObject.Copy(); $x.id = ''; $x })   # i18n-ok
            }
            Set-StoreSetting 'customOverlays' @(ConvertTo-CustomOverlays @($co))
            $script:OverCustomClean = $false
        }
        if ($Backup.PadTune) { Set-StoreSetting 'padTune' $Backup.PadTune; if (Get-Command Sync-PadTune -ErrorAction SilentlyContinue) { Sync-PadTune $Backup.PadTune } }
        $hist = if ($replace) { @($Backup.PadHistory) } else {
            $seen = @{}; @(@(Get-PadHistory) + @($Backup.PadHistory) | Where-Object { $k = [string]$_.date; if ($seen[$k]) { $false } else { $seen[$k] = 1; $true } })
        }
        Set-StoreSetting 'padHistory' @(ConvertTo-PadHistory $hist)
        # Decor: pictures written (each checked again), items replaced / merged (12 at most)
        if ((Get-Command Import-DecorBackup -ErrorAction SilentlyContinue) -and ($replace -or @($Backup.DecorItems).Count)) {
            Set-StoreSetting 'decorItems' @(Import-DecorBackup @($Backup.DecorItems) @($Backup.DecorImages) $replace)
        }
        # the other settings: stats looks, font favourites, hotkeys, weapon keys, calibration, modules, switches
        if ($Backup.PSObject.Properties['Settings']) { Import-BackupSettings $Backup.Settings $replace }
        Import-BackupGameOptions $Backup $replace
        if ($replace) { Repair-PresetRefs }   # games / lastPreset / launchWith never point at a preset that is gone
        # (the Decor windows / UI are refreshed by the caller once the whole import has worked)
        Save-Store
        # key presets: written next to the others, a name already used gets " (2)"
        $nk = 0
        if (@($Backup.KeyPresets).Count -and (Get-Command Get-KeyPresets -ErrorAction SilentlyContinue)) {   # Fortnite plugin
            $p = Get-AccountPaths
            [void](New-Item -ItemType Directory -Force -Path $p.KeyDir)
            $items = @(Get-KeyPresets)
            $sha = [Security.Cryptography.SHA1]::Create()
            $have = @(@(Get-ChildItem -LiteralPath $p.KeyDir -Filter '*.sav' -ErrorAction SilentlyContinue) | ForEach-Object { [Convert]::ToBase64String($sha.ComputeHash([IO.File]::ReadAllBytes($_.FullName))) })
            foreach ($k in @($Backup.KeyPresets)) {
                if ($have -contains [Convert]::ToBase64String($sha.ComputeHash([byte[]]$k.Bytes))) { continue }   # the same keys are already saved
                $name = $k.Name; $i = 2
                while (@($items | Where-Object { $_.id -eq (Get-SafeFileId $name) }).Count) { $name = "$($k.Name) ($i)"; $i++ }
                $id = Get-SafeFileId $name
                [IO.File]::WriteAllBytes((Join-Path $p.KeyDir "$id.sav"), [byte[]]$k.Bytes)
                $items = @($items) + [pscustomobject]@{ id = $id; name = $name; savedAt = (Get-Date).ToString('s'); size = $k.Bytes.Length }
                $nk++
            }
            Write-JsonList $p.KeyIndex $items
        }
        $res.Ok = $true; $res.Reload = $true
        $res.Message = Tx 'Imported: {0}' (Format-BackupSummary $Backup)
    } catch {
        Write-Log ERROR "Backup import: $($_.Exception.Message)"
        # put the data back exactly as it was before the import: data.json, and the files this import wrote
        try { Copy-Item -LiteralPath $res.Snapshot -Destination $script:App.DataFile -Force; Import-Store } catch { }
        Restore-BackupFileSet $filesBefore $keyIdxBytes
        $res.Message = Tx 'Import failed: nothing was changed'
    }
    return $res
}
