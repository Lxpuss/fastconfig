# Decor module: pictures, GIFs and text drawn on top of the screen (src\ui\DecorOverlay.cs, page src\app\DecorPage.ps1).
#   settings.decorItems = up to 12 items, global (not per preset). Every field is rebuilt and clamped here:
#     id 'd1'..'d12', kind 'image' | 'text', name (1..24 chars), on, x / y (0..1000 = per mille of the free room on the main
#     screen, like the other overlays), scale 10..400 %, alpha 10..100 %, rot -180..180 degrees,
#     show 'always' | 'playing' (only while the game runs or Tryhard mode is on) | 'hotkey' (hidden until its hotkey shows it)
#     image: file = name of the COPY in <data>\decor ('img-<hash>.png|jpg|gif', never a path), w / h / frames (info only)
#     text : text (1..4 lines of 1..60 chars), font (Inter or any installed family name, by name; missing = drawn in Inter),
#            bold / italic / underline, spacing -4..40 px (letters), lineSpacing 60..250 %, align left|center|right,
#            color / outlineColor '#RRGGBB', gradient (color -> color2 at gradAngle 0..359), outline 0..8 px (crisp,
#            default 1), pill (flat background: pillColor, pillAlpha 10..100, pillRadius 0..40, pillPad 0..40, default off),
#            live 'none'|'clock'|'session'|'fps'|'ping'|'stopwatch'|'countdown' (the words are a template: '{}' = the value);
#            stopwatch counts up and countdown counts down from liveSecs (5..5999 s, default 300) to 0:00, both starting
#            each time the item appears (with 'hotkey' items: the hotkey starts it)
#     image: flipH / flipV, mask 'none'|'rounded'|'circle', tint '#RRGGBB' + tintAmt 0..100 (0 = none), border 0..12 px +
#            borderColor, gifSpeed 25..400 %
#     both : shadow (soft blurred shadow, default off), enter 'none'|'fade'|'slide'|'pop', idle 'none'|'pulse'|'float'|
#            'rainbow', locked (Move on screen leaves it where it is)
#     rainbow (idle 'rainbow'): rainbowSpeed 10..400 %, rainbowSat 0..100 %, rainbowSpread 0..100 (hues across the letters, text),
#            rainbowSync (one shared clock: rainbow items stay in step)
#     simple animations: enter / exit 'none'|'fade'|'slide'|'pop' (default enter none, exit none) with enterMs / exitMs
#            100..2000 (defaults 450 / 350), slideFrom 'bottom'|'top'|'left'|'right' (which side a slide comes from / goes to)
#            (idle above = the advanced one); video items are GIFs made at import (fromVideo = info only)
#   settings.decorFontFav (up to 30 family names) / decorFontRecent (up to 8, newest first): the font picker's top rows.
# Pictures are checked from their bytes (PNG / JPG / GIF / WebP signature), at most 8 MB and 4096 px, decoded once with
# System.Drawing before they are kept (WebP: first frame converted to PNG by the Windows codec). Nothing is executed.

$script:DecorMax = 12
$script:DecorMaxBytes = 8MB
$script:DecorMaxSide = 4096
$script:DecorMaxFrames = 600
$script:DecorTextMax = 60
$script:DecorShowModes = @('always', 'playing', 'hotkey')
$script:DecorNameKeys = @('None', 'Fade', 'Slide', 'Pop', 'From below', 'From above', 'From left', 'From right', 'Pulse', 'Float', 'Rainbow', 'Clock', 'Session', 'FPS', 'Ping', 'Stopwatch', 'Countdown', 'As is', 'Rounded', 'Circle')   # i18n: keys
$script:DecorLiveOffKeys = @('Off', 'None')   # i18n: keys#decor
$script:DecorShowNames = @('Always', 'While playing', 'Shortcut')   # 3 equal segments: 'Only while playing' (the glossary word) is cut at this width   # i18n: keys
$script:DecorColors = @('#FFFFFF', '#000000', '#FF3B5C', '#FFD60A', '#00FF78', '#00D9FF', '#A66BFF', '#FF8A00')
$script:DecorTextLines = 4
$script:DecorEnterModes = @('none', 'fade', 'slide', 'pop'); $script:DecorEnterNames = @('None', 'Fade', 'Slide', 'Pop')   # i18n-ok
$script:DecorExitModes = $script:DecorEnterModes; $script:DecorExitNames = $script:DecorEnterNames
$script:DecorSlideModes = @('bottom', 'top', 'left', 'right'); $script:DecorSlideNames = @('From below', 'From above', 'From left', 'From right')   # i18n-ok
$script:DecorIdleModes = @('none', 'pulse', 'float', 'rainbow'); $script:DecorIdleNames = @('None', 'Pulse', 'Float', 'Rainbow')   # i18n-ok
$script:DecorLiveModes = @('none', 'clock', 'session', 'fps', 'ping', 'stopwatch', 'countdown'); $script:DecorLiveNames = @('Off', 'Clock', 'Session', 'FPS', 'Ping', 'Stopwatch', 'Countdown')   # i18n-ok
$script:DecorCountdownMin = 5; $script:DecorCountdownMax = 5999   # liveSecs: 5 s .. 99:59
$script:DecorMasks = @('none', 'rounded', 'circle'); $script:DecorMaskNames = @('As is', 'Rounded', 'Circle')   # i18n-ok
$script:DecorAligns = @('left', 'center', 'right')
$script:DecorFontFavMax = 30
$script:DecorFontRecentMax = 8

function Get-DecorDir { Join-Path $script:App.DataDir 'decor' }
function Test-DecorFileName([string]$Name) { [bool]($Name -match '\Aimg-[a-f0-9]{8,40}\.(png|jpg|gif)\z') }
function Get-DecorFilePath([string]$Name) { if (Test-DecorFileName $Name) { Join-Path (Get-DecorDir) $Name } else { $null } }

function Get-DecorProp($O, [string]$Name) {
    if ($null -eq $O -or $O -is [string] -or $O -is [ValueType] -or $O -is [array]) { return $null }
    if ($O -is [Collections.IDictionary]) { if ($O.Contains($Name)) { return $O[$Name] }; return $null }
    $p = $O.PSObject.Properties[$Name]; if ($p) { return $p.Value }; return $null
}
function ConvertTo-DecorLine($Value, [int]$Max, [string]$Default) {
    if ($Value -isnot [string]) { return $Default }
    $s = (($Value -replace '[\x00-\x1F\x7F]', ' ') -replace '\s+', ' ').Trim()
    if ($s.Length -gt $Max) { $s = $s.Substring(0, $Max).Trim() }
    if (-not $s) { return $Default }
    return $s
}
# Up to 4 lines (each cleaned like one line, at most 60 chars); empty lines at the ends dropped.
function ConvertTo-DecorText($Value, [string]$Default = (Tx 'Your text')) {
    if ($Value -isnot [string]) { return $Default }
    $lines = @(($Value -replace "`r`n", "`n" -replace "`r", "`n") -split "`n" | ForEach-Object { ConvertTo-DecorLine $_ $script:DecorTextMax '' })
    while ($lines.Count -and -not $lines[0]) { $lines = @($lines | Select-Object -Skip 1) }
    while ($lines.Count -and -not $lines[-1]) { $lines = @($lines | Select-Object -First ($lines.Count - 1)) }
    $lines = @($lines | Select-Object -First $script:DecorTextLines)
    if (-not $lines.Count) { return $Default }
    return ($lines -join "`n")
}
function ConvertTo-DecorChoice($Value, [string[]]$List) {
    if ($Value -is [string]) { foreach ($m in $List) { if ($Value.Trim() -ieq $m) { return $m } } }
    return $List[0]
}
function ConvertTo-DecorHex($Value, [string]$Default) {
    if ($Value -is [string] -and $Value.Trim() -match '\A#[0-9A-Fa-f]{6}\z') { return $Value.Trim().ToUpperInvariant() }
    return $Default
}
# Font family name: letters, digits, spaces, a few signs; anything else = Inter.
function ConvertTo-DecorFont($Value) {
    if ($Value -is [string] -and $Value.Trim() -match '\A[A-Za-z0-9][A-Za-z0-9 ._&+-]{0,47}\z') { return $Value.Trim() }
    return 'Inter'
}
function ConvertTo-DecorShow($Value) {
    if ($Value -is [string]) { foreach ($m in $script:DecorShowModes) { if ($Value.Trim() -ieq $m) { return $m } } }
    return 'always'
}
function ConvertTo-DecorBool($Value, [bool]$Default) {
    if ($Value -is [bool]) { return $Value }
    if ($Value -is [string]) { if ($Value -ieq 'true') { return $true }; if ($Value -ieq 'false') { return $false } }
    return $Default
}
function Limit-DecorInt($Value, [int]$Min, [int]$Max, [int]$Default) {
    if ($null -eq $Value -or $Value -is [bool] -or $Value -is [array]) { return $Default }
    $d = 0.0
    if (-not [double]::TryParse([string]$Value, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d) -or [double]::IsNaN($d) -or [double]::IsInfinity($d)) { return $Default }
    return [int][Math]::Max([double]$Min, [Math]::Min([double]$Max, [Math]::Round($d)))
}

# One clean item ($null when it cannot be one: unknown kind, picture without a valid file name).
function New-DecorItem($O = $null, [string]$Id = 'd1') {
    if ($O -is [hashtable]) { $O = [pscustomobject]$O }
    $kind = [string](Get-DecorProp $O 'kind'); if ($kind -ne 'image' -and $kind -ne 'text') { return $null }
    $file = ''
    if ($kind -eq 'image') { $file = [string](Get-DecorProp $O 'file'); if (-not (Test-DecorFileName $file)) { return $null } }
    $g = { param($n) Get-DecorProp $O $n }
    $text = ConvertTo-DecorText (& $g 'text') (Tx 'Your text')
    $defName = if ($kind -eq 'text') { ($text -split "`n")[0] } else { (Tx 'Picture') }
    [pscustomobject]@{
        id           = $Id
        kind         = $kind
        name         = ConvertTo-DecorLine (& $g 'name') 24 $(if ($defName.Length -gt 24) { $defName.Substring(0, 24).Trim() } else { $defName })
        on           = ConvertTo-DecorBool (& $g 'on') $true
        x            = Limit-DecorInt (& $g 'x') 0 1000 500
        y            = Limit-DecorInt (& $g 'y') 0 1000 500
        scale        = Limit-DecorInt (& $g 'scale') 10 400 100
        alpha        = Limit-DecorInt (& $g 'alpha') 10 100 100
        rot          = Limit-DecorInt (& $g 'rot') -180 180 0
        show         = ConvertTo-DecorShow (& $g 'show')
        file         = $file
        w            = Limit-DecorInt (& $g 'w') 0 $script:DecorMaxSide 0
        h            = Limit-DecorInt (& $g 'h') 0 $script:DecorMaxSide 0
        frames       = Limit-DecorInt (& $g 'frames') 0 $script:DecorMaxFrames 1
        text         = $text
        font         = ConvertTo-DecorFont (& $g 'font')
        bold         = ConvertTo-DecorBool (& $g 'bold') $true
        color        = ConvertTo-DecorHex (& $g 'color') '#FFFFFF'
        outline      = Limit-DecorInt (& $g 'outline') 0 8 1   # crisp 1 px edge by default
        outlineColor = ConvertTo-DecorHex (& $g 'outlineColor') '#000000'
        shadow       = ConvertTo-DecorBool (& $g 'shadow') $false   # soft shadow: opt-in only
        italic       = ConvertTo-DecorBool (& $g 'italic') $false
        underline    = ConvertTo-DecorBool (& $g 'underline') $false
        spacing      = Limit-DecorInt (& $g 'spacing') -4 40 0
        lineSpacing  = Limit-DecorInt (& $g 'lineSpacing') 60 250 100
        align        = ConvertTo-DecorChoice (& $g 'align') @('center', 'left', 'right')
        gradient     = ConvertTo-DecorBool (& $g 'gradient') $false
        color2       = ConvertTo-DecorHex (& $g 'color2') '#00D9FF'
        gradAngle    = Limit-DecorInt (& $g 'gradAngle') 0 359 90
        pill         = ConvertTo-DecorBool (& $g 'pill') $false   # flat background: opt-in only
        pillColor    = ConvertTo-DecorHex (& $g 'pillColor') '#0E0E11'
        pillAlpha    = Limit-DecorInt (& $g 'pillAlpha') 10 100 70
        pillRadius   = Limit-DecorInt (& $g 'pillRadius') 0 40 12
        pillPad      = Limit-DecorInt (& $g 'pillPad') 0 40 10
        live         = ConvertTo-DecorChoice (& $g 'live') $script:DecorLiveModes
        liveSecs     = Limit-DecorInt (& $g 'liveSecs') $script:DecorCountdownMin $script:DecorCountdownMax 300
        enter        = ConvertTo-DecorChoice (& $g 'enter') $script:DecorEnterModes
        idle         = ConvertTo-DecorChoice (& $g 'idle') $script:DecorIdleModes
        rainbowSpeed  = Limit-DecorInt (& $g 'rainbowSpeed') 10 400 100
        rainbowSat    = Limit-DecorInt (& $g 'rainbowSat') 0 100 100
        rainbowSpread = Limit-DecorInt (& $g 'rainbowSpread') 0 100 0
        rainbowSync   = ConvertTo-DecorBool (& $g 'rainbowSync') $false
        enterMs      = Limit-DecorInt (& $g 'enterMs') 100 2000 450
        exit         = ConvertTo-DecorChoice (& $g 'exit') $script:DecorExitModes
        exitMs       = Limit-DecorInt (& $g 'exitMs') 100 2000 350
        slideFrom    = ConvertTo-DecorChoice (& $g 'slideFrom') $script:DecorSlideModes
        fromVideo    = ConvertTo-DecorBool (& $g 'fromVideo') $false
        locked       = ConvertTo-DecorBool (& $g 'locked') $false
        flipH        = ConvertTo-DecorBool (& $g 'flipH') $false
        flipV        = ConvertTo-DecorBool (& $g 'flipV') $false
        mask         = ConvertTo-DecorChoice (& $g 'mask') $script:DecorMasks
        tint         = ConvertTo-DecorHex (& $g 'tint') '#FF3B5C'
        tintAmt      = Limit-DecorInt (& $g 'tintAmt') 0 100 0
        border       = Limit-DecorInt (& $g 'border') 0 12 0
        borderColor  = ConvertTo-DecorHex (& $g 'borderColor') '#FFFFFF'
        gifSpeed     = Limit-DecorInt (& $g 'gifSpeed') 25 400 100
    }
}

# Whatever was stored -> at most 12 clean items with unique ids d1..d12 (a known id is kept, others get a free one).
function ConvertTo-DecorItems($Value) {
    $src = if ($Value -is [array]) { @($Value) } elseif ($null -ne $Value -and ($Value -is [pscustomobject] -or $Value -is [hashtable])) { @($Value) } else { @() }
    $used = @{}; $out = @()
    foreach ($o in ($src | Select-Object -First 200)) {
        if ($out.Count -ge $script:DecorMax) { break }
        if ($o -is [hashtable]) { $o = [pscustomobject]$o }
        if ($o -isnot [pscustomobject]) { continue }
        $id = [string](Get-DecorProp $o 'id')
        if ($id -notmatch '\Ad([1-9]|1[0-2])\z' -or $used.ContainsKey($id)) { $id = $null }
        if (-not $id) { foreach ($n in 1..$script:DecorMax) { if (-not $used.ContainsKey("d$n")) { $id = "d$n"; break } } }
        $it = New-DecorItem $o $id
        if (-not $it) { continue }
        $used[$id] = $true
        $out += $it
    }
    return $out   # (callers wrap it in @())
}
function Get-DecorItem($List, [string]$Id) { @(@($List) | Where-Object { $_ -and $_.id -eq $Id })[0] }
function Get-DecorFreeId($List) {
    $ids = @(@($List) | ForEach-Object { $_.id })
    foreach ($n in 1..$script:DecorMax) { if ($ids -notcontains "d$n") { return "d$n" } }
    return $null
}
# Where a new item lands (and 'Reset position'): on the sides, away from the crosshair and from the corners where games
# keep their map / health / items, each id at its own spot so new items do not hide each other.
# Default slots (per-mille of the screen), shared plan: stats top left, Now playing top centre, controller overlay bottom
# right, WASD / mouse bottom left, crosshair in the middle; Decor items take free side slots (see Get-OverlayReserved).
$script:DecorSpots = @(@(30, 330), @(970, 560), @(30, 640), @(970, 330), @(250, 180), @(750, 180), @(30, 480), @(970, 780), @(250, 820), @(750, 820), @(30, 800), @(970, 445))
# Spots other overlays already use (x, y, half-width, half-height, all per-mille): stats, Now playing, input overlays that are on,
# the crosshair. Defaults when the settings are not loaded (tests, first start).
function Get-OverlayReserved {
    $r = New-Object Collections.Generic.List[object]
    $r.Add(@(500, 500, 150, 150))
    $corner = @{ tl = @(0, 0); tr = @(1000, 0); bl = @(0, 1000); br = @(1000, 1000); tc = @(500, 0); bc = @(500, 1000) }
    try {
        if (Get-Command Get-StatsConfig -ErrorAction SilentlyContinue) {
            $c = Get-StatsConfig; $p = if ($corner.ContainsKey([string]$c.anchor)) { $corner[[string]$c.anchor] } else { @([int]$c.x, [int]$c.y) }
            $r.Add(@($p[0], $p[1], 150, 140))
        } else { $r.Add(@(0, 0, 150, 140)) }
    } catch { $r.Add(@(0, 0, 150, 140)) }
    try {
        if (Get-Command Get-NowPlayingConfig -ErrorAction SilentlyContinue) {
            $c = Get-NowPlayingConfig; $p = if ($corner.ContainsKey([string]$c.anchor)) { $corner[[string]$c.anchor] } else { @([int]$c.x, [int]$c.y) }
            $r.Add(@($p[0], $p[1], 200, 120))
        } else { $r.Add(@(500, 0, 200, 120)) }
    } catch { $r.Add(@(500, 0, 200, 120)) }
    try {
        $ov = if ($script:Cur) { $script:Cur.over } else { $null }
        if ($ov) { foreach ($k in 'kb', 'wasd', 'mouse', 'pad') { $o = $ov.PSObject.Properties[$k]; if ($o -and $o.Value -and $o.Value.on -and $null -ne $o.Value.x) { $r.Add(@([int]$o.Value.x, [int]$o.Value.y, 150, 100)) } } }
    } catch { }
    return $r.ToArray()
}
function Test-SpotFree([int]$X, [int]$Y, $Taken) {
    foreach ($t in @($Taken)) { if ($t -and [Math]::Abs($X - [int]$t[0]) -lt [int]$t[2] -and [Math]::Abs($Y - [int]$t[1]) -lt [int]$t[3]) { return $false } }
    return $true
}
# Slot of an item: its own number first, then the next free ones; $Avoid = extra taken rectangles (other Decor items).
function Get-DecorDefaultSpot([string]$Id, $Avoid = $null) {
    $n = if ($Id -match '\Ad(\d+)\z') { [int]$Matches[1] } else { 1 }
    $taken = @(@(Get-OverlayReserved) + @($Avoid))
    $cnt = $script:DecorSpots.Count
    for ($k = 0; $k -lt $cnt; $k++) {
        $s = $script:DecorSpots[($n - 1 + $k) % $cnt]
        if (Test-SpotFree $s[0] $s[1] $taken) { return [pscustomobject]@{ x = $s[0]; y = $s[1] } }
    }
    $s = $script:DecorSpots[($n - 1) % $cnt]
    [pscustomobject]@{ x = $s[0]; y = $s[1] }
}
# New item at the end ($null when 12 exist already).
function Add-DecorItem($List, [string]$Kind, $Props = $null) {
    $l = @(ConvertTo-DecorItems $List)
    $id = Get-DecorFreeId $l
    if (-not $id) { return $null }
    $sp = Get-DecorDefaultSpot $id @(@($l) | ForEach-Object { , @([int]$_.x, [int]$_.y, 110, 90) })
    $base = @{ kind = $Kind; x = $sp.x; y = $sp.y; show = 'always'; on = $true }
    if ($Props) { foreach ($k in @($Props.Keys)) { $base[$k] = $Props[$k] } }
    $it = New-DecorItem $base $id
    if (-not $it) { return $null }
    return @($l + $it)
}
# A copy of an item at the end, a little lower right, unlocked, named '<name> copy' ($null when 12 exist already).
function Copy-DecorItem($List, [string]$Id) {
    $l = @(ConvertTo-DecorItems $List)
    $src = Get-DecorItem $l $Id
    $nid = Get-DecorFreeId $l
    if (-not $src -or -not $nid) { return $null }
    $o = $src.PSObject.Copy()
    $o.x = [Math]::Min(1000, [int]$src.x + 30); $o.y = [Math]::Min(1000, [int]$src.y + 30); $o.locked = $false
    $nm = (Tx '{0} copy' $src.name); $o.name = if ($nm.Length -gt 24) { $nm.Substring(0, 24).Trim() } else { $nm }
    $it = New-DecorItem $o $nid
    if (-not $it) { return $null }
    return @($l + $it)
}function Remove-DecorItem($List, [string]$Id) { @(@(ConvertTo-DecorItems $List) | Where-Object { $_.id -ne $Id }) }

# Is an item on screen? 'Off' (switched off / module off), 'Waiting' (only while playing), 'Hotkey' (waits for its
# hotkey), 'Shown'.
function Get-DecorState($Item, [bool]$FeatureOn, [bool]$Playing, [bool]$Toggled) {
    if (-not $Item -or -not $FeatureOn -or -not [bool]$Item.on) { return 'Off' }   # i18n-ok
    switch ([string]$Item.show) {
        'playing' { if (-not $Playing) { return 'Waiting' } }   # i18n-ok
        'hotkey'  { if (-not $Toggled) { return 'Hotkey' } }   # i18n-ok
    }
    return 'Shown'   # i18n-ok
}

# ---------- Pictures ----------
# 'png' | 'jpg' | 'gif' | 'webp' from the first bytes, else $null.
function Get-DecorImageFormat([byte[]]$Bytes) {
    if (-not $Bytes -or $Bytes.Length -lt 12) { return $null }
    $b = $Bytes
    if ($b[0] -eq 0x89 -and $b[1] -eq 0x50 -and $b[2] -eq 0x4E -and $b[3] -eq 0x47) { return 'png' }
    if ($b[0] -eq 0xFF -and $b[1] -eq 0xD8 -and $b[2] -eq 0xFF) { return 'jpg' }
    if ($b[0] -eq 0x47 -and $b[1] -eq 0x49 -and $b[2] -eq 0x46 -and $b[3] -eq 0x38) { return 'gif' }
    if ($b[0] -eq 0x52 -and $b[1] -eq 0x49 -and $b[2] -eq 0x46 -and $b[3] -eq 0x46 -and $b[8] -eq 0x57 -and $b[9] -eq 0x45 -and $b[10] -eq 0x42 -and $b[11] -eq 0x50) { return 'webp' }
    return $null
}
# WebP -> PNG bytes (first frame) with the Windows codec (WIC). $null when Windows cannot read it.
function ConvertFrom-DecorWebp([byte[]]$Bytes) {
    try {
        Add-Type -AssemblyName PresentationCore -ErrorAction Stop
        $ms = New-Object IO.MemoryStream (, $Bytes)
        $dec = [Windows.Media.Imaging.BitmapDecoder]::Create($ms, [Windows.Media.Imaging.BitmapCreateOptions]::PreservePixelFormat, [Windows.Media.Imaging.BitmapCacheOption]::OnLoad)
        $f = $dec.Frames[0]
        if ($f.PixelWidth -gt $script:DecorMaxSide -or $f.PixelHeight -gt $script:DecorMaxSide) { return $null }
        $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
        $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($f))
        $out = New-Object IO.MemoryStream
        $enc.Save($out)
        return , $out.ToArray()
    } catch { return $null }
}
# Checks picture bytes. Ok / Message (short, for the player) / Format / W / H / Frames.
function Test-DecorImageBytes([byte[]]$Bytes) {
    $r = [pscustomobject]@{ Ok = $false; Message = ''; Format = ''; W = 0; H = 0; Frames = 0 }
    if (-not $Bytes -or $Bytes.Length -lt 12) { $r.Message = (Tx 'This file is empty'); return $r }
    if ($Bytes.Length -gt $script:DecorMaxBytes) { $r.Message = (Tx 'Pictures up to {0} MB' ([int]($script:DecorMaxBytes / 1MB))); return $r }
    $fmt = Get-DecorImageFormat $Bytes
    if (-not $fmt -or $fmt -eq 'webp') { $r.Message = (Tx 'Not a PNG, JPG or GIF picture'); return $r }
    $r.Format = $fmt
    if (-not ('DecorImage' -as [type])) { $r.Message = (Tx 'Pictures cannot be read here'); return $r }
    $w = 0; $h = 0; $fr = 0; $f2 = ''
    $why = [DecorImage]::Probe($Bytes, $script:DecorMaxSide, $script:DecorMaxFrames, [ref]$w, [ref]$h, [ref]$fr, [ref]$f2)
    if ($why) { $r.Message = $why; return $r }
    $r.W = $w; $r.H = $h; $r.Frames = $fr; $r.Ok = $true
    return $r
}
# Keeps a checked copy in <data>\decor (name from the content hash: the same picture twice = one file). Ok / Message / File / W / H / Frames / Format.
function Save-DecorImageBytes([byte[]]$Bytes) {
    $t = Test-DecorImageBytes $Bytes
    $r = [pscustomobject]@{ Ok = $false; Message = $t.Message; File = ''; W = $t.W; H = $t.H; Frames = $t.Frames; Format = $t.Format }
    if (-not $t.Ok) { return $r }
    try {
        $sha = [Security.Cryptography.SHA256]::Create()
        $hex = -join ($sha.ComputeHash($Bytes)[0..7] | ForEach-Object { $_.ToString('x2') })
        $name = "img-$hex.$($t.Format)"
        $dir = Get-DecorDir
        [void](New-Item -ItemType Directory -Force -Path $dir)
        $dst = Join-Path $dir $name
        if (-not (Test-Path -LiteralPath $dst)) { [IO.File]::WriteAllBytes($dst, $Bytes) }
        $r.File = $name; $r.Ok = $true
    } catch { $r.Message = 'Could not save the picture'; Write-Log ERROR "Decor save: $($_.Exception.Message)" }
    return $r
}
# A file the player picked: size cap first (never reads a huge file), WebP converted, then checked and copied.
function Import-DecorPicture([string]$Path) {
    $r = [pscustomobject]@{ Ok = $false; Message = ''; File = ''; W = 0; H = 0; Frames = 0; Format = '' }
    try {
        if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { $r.Message = (Tx 'File not found'); return $r }
        $len = (Get-Item -LiteralPath $Path).Length
        if ($len -gt $script:DecorMaxBytes) { $r.Message = (Tx 'Pictures up to {0} MB' ([int]($script:DecorMaxBytes / 1MB))); return $r }
        $bytes = [IO.File]::ReadAllBytes($Path)
        if ((Get-DecorImageFormat $bytes) -eq 'webp') {
            $png = ConvertFrom-DecorWebp $bytes
            if (-not $png) { $r.Message = (Tx 'This WebP could not be read (Windows needs its WebP extension)'); return $r }
            $bytes = $png
        }
        return (Save-DecorImageBytes $bytes)
    } catch { $r.Message = 'This picture could not be read'; Write-Log WARN "Decor import: $($_.Exception.Message)" }
    return $r
}
# ---------- Videos (mp4, webm, wmv, mov, avi, mkv, m4v) ----------
# A video becomes a short looping GIF at import (the overlay has no sound). The decoder is ffmpeg: Windows itself has no
# command-line decoder and no WebM codec, and ffmpeg reads them all the same way. It is never downloaded or installed by
# FastConfig: it is looked for (settings-free) in <data>\tools, next to the app, on PATH and in the usual WinGet / Chocolatey /
# Scoop folders. Without it the import says so in one line (Extra tools lists where to get it).
$script:DecorVideoExt = @('.mp4', '.m4v', '.mov', '.webm', '.wmv', '.avi', '.mkv')
$script:DecorVideoMaxBytes = 400MB
$script:DecorVideoMaxSeconds = 10
function Test-DecorVideoPath([string]$Path) { [bool]($Path -and ($script:DecorVideoExt -contains [IO.Path]::GetExtension($Path).ToLowerInvariant())) }
function Find-DecorFfmpeg {
    $c = New-Object Collections.Generic.List[string]
    $c.Add((Join-Path (Join-Path $script:App.DataDir 'tools') 'ffmpeg.exe'))
    if ($script:Root) { $c.Add((Join-Path $script:Root 'tools\ffmpeg.exe')); $c.Add((Join-Path $script:Root 'ffmpeg.exe')) }
    try { $g = Get-Command ffmpeg.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1; if ($g) { $c.Add($g.Source) } } catch { }
    foreach ($base in @("$env:LOCALAPPDATA\Microsoft\WinGet\Packages", "$env:LOCALAPPDATA\Microsoft\WinGet\Links", "$env:ProgramData\chocolatey\bin", "$env:USERPROFILE\scoop\shims", 'C:\ffmpeg\bin', "$env:ProgramFiles\ffmpeg\bin")) {
        if (-not $base -or -not (Test-Path -LiteralPath $base)) { continue }
        if ($base -like '*WinGet\Packages') { try { Get-ChildItem -LiteralPath $base -Directory -Filter '*FFmpeg*' -ErrorAction SilentlyContinue | ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -Recurse -Filter ffmpeg.exe -File -Depth 4 -ErrorAction SilentlyContinue | ForEach-Object { $c.Add($_.FullName) } } } catch { } }
        else { $c.Add((Join-Path $base 'ffmpeg.exe')) }
    }
    foreach ($p in $c) { if ($p -and (Test-Path -LiteralPath $p -PathType Leaf)) { return $p } }
    return $null
}
# $true when videos can be imported here; Message says why not.
function Get-DecorVideoSupport {
    $f = Find-DecorFfmpeg
    if ($f) { return [pscustomobject]@{ Ok = $true; Path = $f; Message = (Tx 'Videos are turned into a looping picture with ffmpeg.') } }
    [pscustomobject]@{ Ok = $false; Path = ''; Message = (Tx 'Videos need ffmpeg, which is not on this PC. Use a GIF instead.') }
}
# ffmpeg arguments for one attempt: first seconds, width, frames per second -> GIF with its own palette (no sound).
function Get-DecorFfmpegArgs([string]$In, [string]$Out, [int]$Seconds, [int]$Width, [int]$Fps) {
    $vf = "fps=$Fps,scale='min($Width,iw)':-2:flags=lanczos,split[a][b];[a]palettegen=max_colors=128[p];[b][p]paletteuse=dither=bayer:bayer_scale=4"
    return @('-hide_banner', '-loglevel', 'error', '-nostdin', '-y', '-t', [string]$Seconds, '-i', $In, '-an', '-sn', '-vf', $vf, '-loop', '0', $Out)
}
# Converts a video file to GIF bytes. Smaller and shorter settings are tried until the picture fits the Decor limits.
# Ok / Message / Bytes.
function ConvertFrom-DecorVideo([string]$Path, [string]$Ffmpeg = '') {
    $r = [pscustomobject]@{ Ok = $false; Message = ''; Bytes = $null }
    try {
        if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { $r.Message = (Tx 'File not found'); return $r }
        if ((Get-Item -LiteralPath $Path).Length -gt $script:DecorVideoMaxBytes) { $r.Message = (Tx 'Videos up to {0} MB' ([int]($script:DecorVideoMaxBytes / 1MB))); return $r }
        if ($Ffmpeg -and -not (Test-Path -LiteralPath $Ffmpeg -PathType Leaf)) { $r.Message = (Tx 'Videos need ffmpeg, which was not found at that place. Use a GIF instead.'); return $r }
        if (-not $Ffmpeg) { $sup = Get-DecorVideoSupport; if (-not $sup.Ok) { $r.Message = $sup.Message; return $r }; $Ffmpeg = $sup.Path }
        $tmp = Join-Path ([IO.Path]::GetTempPath()) ("fc-decor-" + [Guid]::NewGuid().ToString('N') + '.gif')
        try {
            foreach ($try in @(@($script:DecorVideoMaxSeconds, 480, 15), @(6, 400, 12), @(4, 320, 10), @(3, 240, 8))) {
                if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
                $ai = Get-DecorFfmpegArgs $Path $tmp $try[0] $try[1] $try[2]
                $psi = New-Object Diagnostics.ProcessStartInfo
                $psi.FileName = $Ffmpeg; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardError = $true; $psi.RedirectStandardOutput = $true
                $psi.Arguments = (@($ai | ForEach-Object { if ($_ -match '[\s"&;,\[\]()]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } }) -join ' ')
                $p = [Diagnostics.Process]::Start($psi)
                $errTask = $p.StandardError.ReadToEndAsync(); $outTask = $p.StandardOutput.ReadToEndAsync()
                if (-not $p.WaitForExit(90000)) { try { $p.Kill() } catch { }; $r.Message = (Tx 'The video took too long to convert'); return $r }
                if ($p.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $tmp)) { $e = ([string]$errTask.Result).Trim(); $r.Message = (Tx 'This video could not be read') + $(if ($e) { ' (' + ($e -split "`n")[0].Substring(0, [Math]::Min(80, ($e -split "`n")[0].Length)) + ')' } else { '' }); return $r }
                if ((Get-Item -LiteralPath $tmp).Length -le $script:DecorMaxBytes) { $r.Bytes = [IO.File]::ReadAllBytes($tmp); $r.Ok = $true; return $r }
            }
            $r.Message = (Tx 'This video is too heavy even when shortened')
        } finally { if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue } }
    } catch { $r.Message = 'This video could not be read'; Write-Log WARN "Decor video: $($_.Exception.Message)" }
    return $r
}
# A video the player picked -> checked GIF copy in the data folder. Same result shape as Import-DecorPicture (+ FromVideo).
function Import-DecorVideo([string]$Path, [string]$Ffmpeg = '') {
    $res = [pscustomobject]@{ Ok = $false; Message = ''; File = ''; W = 0; H = 0; Frames = 0; Format = ''; FromVideo = $true }
    $c = ConvertFrom-DecorVideo $Path $Ffmpeg
    if (-not $c.Ok) { $res.Message = $c.Message; return $res }
    $s = Save-DecorImageBytes ([byte[]]$c.Bytes)
    $res.Ok = $s.Ok; $res.Message = $s.Message; $res.File = $s.File; $res.W = $s.W; $res.H = $s.H; $res.Frames = $s.Frames; $res.Format = $s.Format
    return $res
}
# Any file for a Decor picture: pictures as before, videos through ffmpeg.
function Import-DecorMedia([string]$Path) {
    if (Test-DecorVideoPath $Path) { return (Import-DecorVideo $Path) }
    $r = Import-DecorPicture $Path; $r | Add-Member -NotePropertyName FromVideo -NotePropertyValue $false -Force
    return $r
}

# Pictures in <data>\decor that no item uses any more are deleted (only files named like ours).
function Remove-DecorUnusedFiles($List) {
    $dir = Get-DecorDir
    if (-not (Test-Path -LiteralPath $dir)) { return 0 }
    $keep = @(@($List) | Where-Object { $_.kind -eq 'image' } | ForEach-Object { [string]$_.file })
    $n = 0
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -File -ErrorAction SilentlyContinue)) {
        if ((Test-DecorFileName $f.Name) -and $keep -notcontains $f.Name) { try { Remove-Item -LiteralPath $f.FullName -Force; $n++ } catch { } }
    }
    return $n
}
# Picture items whose copy is gone are dropped (data folder cleaned by hand, import without the picture).
function Select-DecorWithFiles($List) { @(@($List) | Where-Object { $_.kind -ne 'image' -or ((Get-DecorFilePath $_.file) -and (Test-Path -LiteralPath (Get-DecorFilePath $_.file))) }) }

# Name of a picture item from its file name ('my-logo.png' -> 'my-logo').
function Get-DecorNameFromPath([string]$Path) { ConvertTo-DecorLine ([IO.Path]::GetFileNameWithoutExtension($Path)) 24 (Tx 'Picture') }

# Short info line: 'GIF  24 frames  480 x 270' / 'PNG  512 x 512' / text: 'Inter Bold'.
function Get-DecorInfo($Item) {
    if (-not $Item) { return '' }
    if ($Item.kind -eq 'text') { return "$($Item.font)$(if ($Item.bold) { ' ' + (Tx 'Bold') })$(if ($Item.PSObject.Properties['italic'] -and $Item.italic) { ' ' + (Tx 'Italic') })" }   # i18n-ok
    $ext = ([IO.Path]::GetExtension([string]$Item.file)).TrimStart('.').ToUpperInvariant()
    if ($Item.PSObject.Properties['fromVideo'] -and $Item.fromVideo) { $ext = 'VIDEO' }
    $fr = if ([int]$Item.frames -gt 1) { '  ' + (Tx '{0} frames' ([int]$Item.frames)) } else { '' }
    return "$ext$fr  $([int]$Item.w) x $([int]$Item.h)"
}

# ---------- Font picker lists (settings.decorFontFav / decorFontRecent): clean family names, unique, capped ----------
function ConvertTo-DecorFontList($Value, [int]$Max) {
    $out = New-Object Collections.Generic.List[string]
    foreach ($v in @($Value | Select-Object -First 200)) {
        if ($v -isnot [string]) { continue }
        $f = ConvertTo-DecorFont $v
        if ($f -ne $v.Trim()) { continue }   # not a clean family name
        if (@($out | Where-Object { $_ -ieq $f }).Count) { continue }
        $out.Add($f); if ($out.Count -ge $Max) { break }
    }
    return $out.ToArray()   # (callers wrap it in @())
}
function Get-DecorFontFav { $s = $script:Store.settings; if ($s.PSObject.Properties['decorFontFav']) { @(ConvertTo-DecorFontList $s.decorFontFav $script:DecorFontFavMax) } else { @() } }
function Get-DecorFontRecent { $s = $script:Store.settings; if ($s.PSObject.Properties['decorFontRecent']) { @(ConvertTo-DecorFontList $s.decorFontRecent $script:DecorFontRecentMax) } else { @() } }
function Set-DecorSetting([string]$Name, $Value) {
    $s = $script:Store.settings
    if ($s.PSObject.Properties[$Name]) { $s.$Name = $Value } else { $s | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force }
}
# A font was picked: it goes first in Recent. Returns the new list.
function Add-DecorRecentFont([string]$Name) {
    $f = ConvertTo-DecorFont $Name
    $l = @(@($f) + @(Get-DecorFontRecent | Where-Object { $_ -ine $f }) | Select-Object -First $script:DecorFontRecentMax)
    Set-DecorSetting 'decorFontRecent' $l
    return $l
}
# Star on a font: favourite on / off (newest last). Returns $true when it is a favourite now.
# Shared font picker helpers (Decor and Now playing use the same FontPickerList + the same favourites / recent store).
function Set-FontPickerLists($List, [string]$Current = '') { $List.SetLists([string[]]@(Get-DecorFontFav), [string[]]@(Get-DecorFontRecent), $Current) }
function Switch-FontPickerStar($List, [string]$Name) {
    [void](Switch-DecorFavFont $Name); Save-Store
    $keep = $List.Filter; $top = $List.TopIndex
    Set-FontPickerLists $List $List.Current
    if ($keep) { $List.Filter = $keep }
    try { $List.TopIndex = [Math]::Min($top, [Math]::Max(0, $List.Items.Count - 1)) } catch { }
}
function Switch-DecorFavFont([string]$Name) {
    $f = ConvertTo-DecorFont $Name
    $cur = @(Get-DecorFontFav)
    if (@($cur | Where-Object { $_ -ieq $f }).Count) { Set-DecorSetting 'decorFontFav' @($cur | Where-Object { $_ -ine $f }); return $false }
    if ($cur.Count -ge $script:DecorFontFavMax) { return $false }
    Set-DecorSetting 'decorFontFav' @($cur + $f)
    return $true
}
# ---------- Backup (src\core\Backup.ps1): items + their pictures as base64, capped ----------
$script:DecorBackupMaxBytes = 24MB
function Get-DecorBackupImages($List) {
    $out = @(); $total = 0
    foreach ($it in @($List)) {
        if ($it.kind -ne 'image') { continue }
        if (@($out | Where-Object { $_.file -eq $it.file }).Count) { continue }
        $p = Get-DecorFilePath $it.file
        if (-not $p -or -not (Test-Path -LiteralPath $p)) { continue }
        $len = (Get-Item -LiteralPath $p).Length
        if ($len -gt $script:DecorMaxBytes -or $total + $len -gt $script:DecorBackupMaxBytes) { continue }
        $out += [pscustomobject]@{ file = [string]$it.file; data = [Convert]::ToBase64String([IO.File]::ReadAllBytes($p)) }
        $total += $len
    }
    return $out
}
# Pictures of a backup file -> checked { File; Bytes } (bad name, bad base64, too big, not a picture, name not matching
# its content = skipped).
function ConvertTo-DecorBackupImages($Value) {
    $out = New-Object Collections.ArrayList; $total = 0
    foreach ($e in @($Value | Select-Object -First 50)) {
        $f = [string](Get-DecorProp $e 'file'); $d = Get-DecorProp $e 'data'
        if (-not (Test-DecorFileName $f) -or $d -isnot [string] -or $d.Length -gt 11200000 -or $d -notmatch '\A[A-Za-z0-9+/]+={0,2}\z') { continue }
        try { $bytes = [Convert]::FromBase64String($d) } catch { continue }
        if ($bytes.Length -gt $script:DecorMaxBytes -or $total + $bytes.Length -gt $script:DecorBackupMaxBytes) { continue }
        $fmt = Get-DecorImageFormat $bytes
        if (-not $fmt -or [IO.Path]::GetExtension($f).TrimStart('.') -ne $fmt) { continue }
        [void]$out.Add([pscustomobject]@{ File = $f; Bytes = $bytes }); $total += $bytes.Length
    }
    return $out.ToArray()
}
# Writes the pictures (each checked again), then merges / replaces the items. Returns the new clean list.
function Import-DecorBackup($Items, $Images, [bool]$Replace) {
    $map = @{}
    foreach ($img in @($Images)) {
        if (-not $img) { continue }
        $s = Save-DecorImageBytes ([byte[]]$img.Bytes)
        if ($s.Ok) { $map[$img.File] = $s.File }
    }
    $incoming = @(@($Items) | ForEach-Object { $x = $_.PSObject.Copy(); if ($x.kind -eq 'image' -and $map.ContainsKey([string]$x.file)) { $x.file = $map[[string]$x.file] }; $x })
    $mine = @(ConvertTo-DecorItems $script:Store.settings.decorItems)
    $list = if ($Replace) { $incoming } else {
        $sig = @($mine | ForEach-Object { "$($_.kind)|$($_.file)|$($_.text)" })
        @($mine) + @($incoming | Where-Object { $sig -notcontains "$($_.kind)|$($_.file)|$($_.text)" } | ForEach-Object { $_.id = ''; $_ })
    }
    return @(Select-DecorWithFiles @(ConvertTo-DecorItems @($list)))
}
