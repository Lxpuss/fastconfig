# Now playing module: the track that plays on this PC (Spotify, a browser, any player that reports to Windows media
# controls) as a small card over the screen. Drawing and the media reader: src\ui\NowPlayingOverlay.cs, page:
# src\app\NowPlayingPage.ps1.
#   settings.nowPlaying = ONE object, global (not per preset); every field is rebuilt and clamped by
#   ConvertTo-NowPlayingConfig (a bad file or backup can only give defaults):
#     on                master switch (Active). Off = no timer, no reader, no window, no hotkey
#     advanced          the page shows the Advanced level
#     layout            card | minimal | compact | banner | poster      theme  night | paper | neon | mono | rose | clear (label)
#     scale 50..200 %   anchor tl | tr | bl | br | tc | bc | free, offX / offY 0..400 px from the edges, x / y 0..1000 (free)
#     bg '#RRGGBB'; text / sub / accent '#RRGGBB' or a colour effect 'fx:...' (rainbow, gradient, cycle: the shared ColorFx)
#     coverColors  card tint + accent parts follow the cover's main colour      syncFx  effects share the overlay clock (same phase)
#     showEq  the dancing 'playing' bars
#     lyrics  OPT-IN (default off): synced lyrics from lrclib.net (artist, title, album and length are sent there; cached in <data>\lyrics;
#             only when the player gives a timeline; nothing found = nothing shown). lyricsLines 1..5, lyricsFade, lyricsOffset -3000..3000 ms.
#             lyricsAnim none | fade | slide | words (line change; default slide, a short glide: no redraw between lines),
#             lyricsFont '' (= the card's font) or a family, lyricsAlign auto | left | center | right, lyricsDim '' or a colour for
#             the other lines (current line: el.lyrics colour / size / dx / dy).
#             layout 'lyrics' = only the sung lines. With lyrics the header is one line 'title - artist'.
#     showArt showTitle showArtist showAlbum showProgress showTime showApp
#     mode              change (shows for 'seconds' 2..60 on a new track / resume; 'seconds' exists only here) | always
#     hidePaused        hidden while the music is paused or stopped        onlyPlaying  only while a picked game runs
#     games             game ids (Games.ps1): shown only while one of them runs (empty = any)
#     Advanced: font (any installed family, missing = Inter), bold, radius 0..40, opacity 20..100, bgStyle solid | outline |
#       none, bgAlpha 10..100, rim, width (0 = the layout's, else 160..700), pad 4..32, edge 0..3 (crisp text edge),
#       artShape square | rounded | circle, artSize (0 = the layout's, else 24..220), progStyle knob | bar | line | dots | blocks, rimColor soft | accent, motion none | float | breathe | pulse | shimmer + motionSpeed 1..10,
#       progH 2..14, el { art title artist album app progress time eq } each { color '' / '#RRGGBB' / 'fx:...', size 0..48, dx / dy -80..80 },
#       enter / exit none | fade | slide | pop, animMs 100..1500, scroll off | auto | always, scrollSpeed 10..120
#   settings.hotkeys.npToggle / npPlay / npNext / npPrev: show / hide, play / pause, next, previous (shared hotkey system).
# Nothing is read from the system until the module is Active; no account, no key, nothing leaves the PC.

$script:NpLayouts = @('card', 'minimal', 'compact', 'banner', 'poster', 'lyrics')
$script:NpLayoutNames = @('Card', 'Minimal', 'Slim', 'Banner', 'Poster', 'Lyrics')   # i18n: keys
$script:NpThemes = [ordered]@{
    night = @{ name = 'Night'; bg = '#121216'; text = '#FFFFFF'; sub = '#AAACB6'; accent = '#FFFFFF'; bgStyle = 'solid'; bgAlpha = 92; edge = 0 }
    paper = @{ name = 'Paper'; bg = '#F4F4F6'; text = '#16161A'; sub = '#6A6A74'; accent = '#16161A'; bgStyle = 'solid'; bgAlpha = 96; edge = 0 }
    neon  = @{ name = 'Neon'; bg = '#0A0A10'; text = '#F5F5FF'; sub = '#8F8FB8'; accent = '#00F0FF'; bgStyle = 'solid'; bgAlpha = 90; edge = 0 }
    mono  = @{ name = 'Mono'; bg = '#000000'; text = '#FFFFFF'; sub = '#BBBBBB'; accent = '#FFFFFF'; bgStyle = 'solid'; bgAlpha = 66; edge = 0 }
    rose  = @{ name = 'Rose'; bg = '#1A1014'; text = '#FFFFFF'; sub = '#D9A6B4'; accent = '#FF3B5C'; bgStyle = 'solid'; bgAlpha = 92; edge = 0 }
    clear = @{ name = 'Clear'; bg = '#000000'; text = '#FFFFFF'; sub = '#E4E4EC'; accent = '#FFFFFF'; bgStyle = 'none'; bgAlpha = 92; edge = 1 }
}
$script:NpColors = @('#FFFFFF', '#16161A', '#FF3B5C', '#FFD60A', '#00FF78', '#00D9FF', '#A66BFF', '#FF8A00')
$script:NpAnchors = @('tl', 'tr', 'bl', 'br', 'tc', 'bc', 'free')
$script:NpAnchorNames = @('Top left', 'Top right', 'Bottom left', 'Bottom right', 'Top centre', 'Bottom centre', 'Free (drag)')   # i18n: keys
$script:NpElems = @('art', 'title', 'artist', 'album', 'app', 'progress', 'time', 'eq', 'lyrics')
$script:NpElemNames = @('Cover', 'Title', 'Artist', 'Album', 'Source app', 'Progress', 'Time', 'Playing bars', 'Lyrics')   # i18n: keys
$script:NpFxKeys = @('None', 'Fade', 'Slide', 'Pop', 'Float', 'Breathe', 'Pulse', 'Shimmer')   # i18n: keys
$script:NpFx = @('none', 'fade', 'slide', 'pop'); $script:NpFxNames = @('None', 'Fade', 'Slide', 'Pop')   # i18n-ok
$script:NpMotions = @('none', 'float', 'breathe', 'pulse', 'shimmer'); $script:NpMotionNames = @('None', 'Float', 'Breathe', 'Pulse', 'Shimmer')   # i18n-ok
$script:NpProgStyles = @('knob', 'bar', 'line', 'dots', 'blocks')
$script:NpLyricAnims = @('none', 'fade', 'slide', 'words')   # i18n-ok
$script:NpLyricAnimNames = @('None', 'Fade', 'Slide up', 'Word by word')   # i18n: keys
$script:NpHotkeyKeys = @('npToggle', 'npPlay', 'npNext', 'npPrev')
$script:NpMaxGames = 8

# ---------- small converters ----------
function Get-NpProp($O, [string]$Name) {
    if ($null -eq $O -or $O -is [string] -or $O -is [ValueType] -or $O -is [array]) { return $null }
    if ($O -is [Collections.IDictionary]) { if ($O.Contains($Name)) { return $O[$Name] }; return $null }
    $p = $O.PSObject.Properties[$Name]; if ($p) { return $p.Value }; return $null
}
function ConvertTo-NpInt($V, [int]$Min, [int]$Max, [int]$Default) {
    if ($null -eq $V -or $V -is [bool] -or $V -is [array]) { return $Default }
    $d = 0.0
    if (-not [double]::TryParse([string]$V, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d) -or [double]::IsNaN($d) -or [double]::IsInfinity($d)) { return $Default }
    return [int][Math]::Max([double]$Min, [Math]::Min([double]$Max, [Math]::Round($d)))
}
function ConvertTo-NpBool($V, [bool]$Default) {
    if ($V -is [bool]) { return $V }
    if ($V -is [string]) { if ($V -ieq 'true') { return $true }; if ($V -ieq 'false') { return $false } }
    return $Default
}
function ConvertTo-NpChoice($V, [string[]]$List, [string]$Default) {
    if ($V -is [string]) { foreach ($m in $List) { if ($V.Trim() -ieq $m) { return $m } } }
    return $Default
}
function ConvertTo-NpHex($V, [string]$Default) {
    if ($V -is [string] -and $V.Trim() -match '\A#[0-9A-Fa-f]{6}\z') { return $V.Trim().ToUpperInvariant() }
    return $Default
}
function ConvertTo-NpFont($V) {
    if ($V -is [string] -and $V.Trim() -match '\A[A-Za-z0-9][A-Za-z0-9 ._&+-]{0,47}\z') { return $V.Trim() }
    return 'Inter'
}
function ConvertTo-NpGameList($V) {
    $out = New-Object Collections.Generic.List[string]
    if ($V -is [string] -or $V -is [ValueType]) { $V = @($V) }
    foreach ($g in @($V)) {
        if ($g -is [string] -and $g -match '\A(fortnite|exe:[a-z0-9._ -]{1,64})\z' -and -not $out.Contains($g)) { $out.Add($g); if ($out.Count -ge $script:NpMaxGames) { break } }
    }
    return , $out.ToArray()
}

# A colour: '#RRGGBB' or an effect 'fx:...' (rainbow, gradient, cycle: the shared ColorFx of the other overlays); else the default.
function ConvertTo-NpSpec($V, [string]$Default) {
    if ($V -is [string] -and $V.Trim() -match '\A#[0-9A-Fa-f]{6}\z') { return $V.Trim().ToUpperInvariant() }
    if ($V -is [string] -and (Get-Command ConvertTo-ColorSpec -ErrorAction SilentlyContinue)) { $r = ConvertTo-ColorSpec $V '' ; if ($r) { return $r } }
    return $Default
}
function New-NpEl([int]$Size = 0, [string]$Color = '', [int]$Dx = 0, [int]$Dy = 0) { [pscustomobject]@{ color = $Color; size = $Size; dx = $Dx; dy = $Dy } }
function ConvertTo-NpEl($O) {
    $c = Get-NpProp $O 'color'
    [pscustomobject]@{
        color = ConvertTo-NpSpec $c ''
        size  = ConvertTo-NpInt (Get-NpProp $O 'size') 0 48 0
        dx    = ConvertTo-NpInt (Get-NpProp $O 'dx') -80 80 0
        dy    = ConvertTo-NpInt (Get-NpProp $O 'dy') -80 80 0
    }
}

# ---------- the config ----------
function ConvertTo-NowPlayingConfig($Raw = $null) {
    $g = { param($n) Get-NpProp $Raw $n }
    $night = $script:NpThemes['night']
    $el = [ordered]@{}
    $rawEl = & $g 'el'
    foreach ($e in $script:NpElems) { $el[$e] = ConvertTo-NpEl (Get-NpProp $rawEl $e) }
    [pscustomobject]@{
        on          = ConvertTo-NpBool (& $g 'on') $false
        advanced    = ConvertTo-NpBool (& $g 'advanced') $false
        layout      = ConvertTo-NpChoice (& $g 'layout') $script:NpLayouts 'card'
        theme       = ConvertTo-NpChoice (& $g 'theme') (@($script:NpThemes.Keys) + 'custom') 'night'
        scale       = ConvertTo-NpInt (& $g 'scale') 50 200 100
        anchor      = ConvertTo-NpChoice (& $g 'anchor') $script:NpAnchors 'tc'
        offX        = ConvertTo-NpInt (& $g 'offX') 0 400 24
        offY        = ConvertTo-NpInt (& $g 'offY') 0 400 24
        x           = ConvertTo-NpInt (& $g 'x') 0 1000 500
        y           = ConvertTo-NpInt (& $g 'y') 0 1000 0
        bg          = ConvertTo-NpHex (& $g 'bg') $night.bg
        text        = ConvertTo-NpSpec (& $g 'text') $night.text
        sub         = ConvertTo-NpSpec (& $g 'sub') $night.sub
        accent      = ConvertTo-NpSpec (& $g 'accent') $night.accent
        coverColors = ConvertTo-NpBool (& $g 'coverColors') $true
        syncFx      = ConvertTo-NpBool (& $g 'syncFx') $true
        showEq      = ConvertTo-NpBool (& $g 'showEq') $true
        lyrics      = ConvertTo-NpBool (& $g 'lyrics') $false
        lyricsLines = ConvertTo-NpInt (& $g 'lyricsLines') 1 5 3
        lyricsFade  = ConvertTo-NpBool (& $g 'lyricsFade') $true
        lyricsOffset = ConvertTo-NpInt (& $g 'lyricsOffset') -3000 3000 0
        lyricsAnim  = ConvertTo-NpChoice (& $g 'lyricsAnim') $script:NpLyricAnims 'slide'
        lyricsFont  = $(& { $f = & $g 'lyricsFont'; if ($f -is [string] -and $f.Trim().Length -gt 0) { ConvertTo-NpFont $f } else { '' } })
        lyricsAlign = ConvertTo-NpChoice (& $g 'lyricsAlign') @('auto', 'left', 'center', 'right') 'auto'
        lyricsDim   = ConvertTo-NpSpec (& $g 'lyricsDim') ''
        showArt     = ConvertTo-NpBool (& $g 'showArt') $true
        showTitle   = ConvertTo-NpBool (& $g 'showTitle') $true
        showArtist  = ConvertTo-NpBool (& $g 'showArtist') $true
        showAlbum   = ConvertTo-NpBool (& $g 'showAlbum') $true
        showProgress = ConvertTo-NpBool (& $g 'showProgress') $true
        showTime    = ConvertTo-NpBool (& $g 'showTime') $true
        showApp     = ConvertTo-NpBool (& $g 'showApp') $false
        mode        = ConvertTo-NpChoice (& $g 'mode') @('change', 'always') 'change'
        seconds     = ConvertTo-NpInt (& $g 'seconds') 2 60 8
        hidePaused  = ConvertTo-NpBool (& $g 'hidePaused') $true
        onlyPlaying = ConvertTo-NpBool (& $g 'onlyPlaying') $false
        games       = ConvertTo-NpGameList (& $g 'games')
        font        = ConvertTo-NpFont (& $g 'font')
        bold        = ConvertTo-NpBool (& $g 'bold') $true
        radius      = ConvertTo-NpInt (& $g 'radius') 0 40 18
        opacity     = ConvertTo-NpInt (& $g 'opacity') 20 100 100
        bgStyle     = ConvertTo-NpChoice (& $g 'bgStyle') @('solid', 'outline', 'none') 'solid'
        bgAlpha     = ConvertTo-NpInt (& $g 'bgAlpha') 10 100 92
        rim         = ConvertTo-NpBool (& $g 'rim') $true
        width       = $(& { $w = ConvertTo-NpInt (& $g 'width') 0 700 0; if ($w -gt 0 -and $w -lt 160) { 160 } else { $w } })
        pad         = ConvertTo-NpInt (& $g 'pad') 4 32 14
        edge        = ConvertTo-NpInt (& $g 'edge') 0 3 0
        artShape    = ConvertTo-NpChoice (& $g 'artShape') @('square', 'rounded', 'circle') 'rounded'
        artSize     = $(& { $w = ConvertTo-NpInt (& $g 'artSize') 0 220 0; if ($w -gt 0 -and $w -lt 24) { 24 } else { $w } })
        progStyle   = ConvertTo-NpChoice (& $g 'progStyle') $script:NpProgStyles 'knob'
        rimColor    = ConvertTo-NpChoice (& $g 'rimColor') @('soft', 'accent') 'soft'
        motion      = ConvertTo-NpChoice (& $g 'motion') $script:NpMotions 'none'
        motionSpeed = ConvertTo-NpInt (& $g 'motionSpeed') 1 10 4
        progH       = ConvertTo-NpInt (& $g 'progH') 2 14 4
        el          = [pscustomobject]$el
        enter       = ConvertTo-NpChoice (& $g 'enter') $script:NpFx 'fade'
        exit        = ConvertTo-NpChoice (& $g 'exit') $script:NpFx 'fade'
        animMs      = ConvertTo-NpInt (& $g 'animMs') 100 1500 300
        scroll      = ConvertTo-NpChoice (& $g 'scroll') @('off', 'auto', 'always') 'auto'
        scrollSpeed = ConvertTo-NpInt (& $g 'scrollSpeed') 10 120 40
    }
}

# settings.nowPlaying as a clean object (the stored value is replaced by it, so a field changed on it is saved).
$script:NpCfgRef = $null
function Get-NowPlayingConfig {
    $s = $script:Store.settings
    $p = $s.PSObject.Properties['nowPlaying']
    if ($p -and $null -ne $p.Value -and [object]::ReferenceEquals($p.Value, $script:NpCfgRef)) { return $p.Value }   # already cleaned this session
    $c = ConvertTo-NowPlayingConfig $(if ($p) { $p.Value } else { $null })
    if ($p) { $s.nowPlaying = $c } else { $s | Add-Member -NotePropertyName nowPlaying -NotePropertyValue $c -Force }
    $script:NpCfgRef = $c
    return $c
}
function Save-NowPlayingSoon {
    if ($script:SaveTimer) { $script:SaveDirty = $true; $script:SaveTimer.Stop(); $script:SaveTimer.Start() } else { Save-Store }
}

# A layout preset: geometry and which parts show (colours and the rest stay as they are).
function Set-NowPlayingLayout($Cfg, [string]$Layout) {
    if ($script:NpLayouts -notcontains $Layout) { return $false }
    $Cfg.layout = $Layout
    $d = switch ($Layout) {
        'lyrics'  { @{ art = $false; album = $false; progress = $false; time = $false; eq = $false; prog = 'line'; radius = 16; pad = 6 } }
        'minimal' { @{ art = $false; album = $false; progress = $true; time = $false; eq = $true; prog = 'line'; radius = 16; pad = 10 } }
        'compact' { @{ art = $true; album = $false; progress = $true; time = $false; eq = $false; prog = 'line'; radius = 22; pad = 10 } }
        'banner'  { @{ art = $true; album = $true; progress = $true; time = $true; eq = $true; prog = 'knob'; radius = 18; pad = 16 } }
        'poster'  { @{ art = $true; album = $true; progress = $true; time = $false; eq = $true; prog = 'knob'; radius = 20; pad = 14 } }
        default   { @{ art = $true; album = $true; progress = $true; time = $true; eq = $true; prog = 'knob'; radius = 18; pad = 14 } }
    }
    $Cfg.showArt = $d.art; $Cfg.showAlbum = $d.album; $Cfg.showProgress = $d.progress; $Cfg.showTime = $d.time; $Cfg.showEq = $d.eq
    $Cfg.progStyle = $d.prog; $Cfg.radius = $d.radius; $Cfg.pad = $d.pad; $Cfg.width = 0; $Cfg.artSize = 0
    if ($Layout -eq 'lyrics') {   # only the sung lines, over the screen: no panel, a dark text edge, low and centred
        $Cfg.showTitle = $false; $Cfg.showArtist = $false; $Cfg.showApp = $false; $Cfg.lyrics = $true
        $Cfg.bgStyle = 'none'; $Cfg.edge = [Math]::Max(2, $Cfg.edge); $Cfg.lyricsLines = [Math]::Max(3, $Cfg.lyricsLines)
        if ($Cfg.anchor -ne 'free') { $Cfg.anchor = 'bc'; $Cfg.offY = 90 }
        return $true
    }
    $Cfg.showTitle = $true; $Cfg.showArtist = $true
    if ($Layout -eq 'minimal') { if ($Cfg.bgStyle -eq 'solid') { $Cfg.bgStyle = 'none' }; if ($Cfg.edge -lt 1) { $Cfg.edge = 1 } }
    elseif ($Cfg.bgStyle -eq 'none' -and $Cfg.theme -ne 'clear') { $Cfg.bgStyle = 'solid' }
    return $true
}
# A theme: the colours, the background style and the text edge.
function Set-NowPlayingTheme($Cfg, [string]$Theme) {
    $t = $script:NpThemes[$Theme]; if (-not $t) { return $false }
    $Cfg.theme = $Theme; $Cfg.bg = $t.bg; $Cfg.text = $t.text; $Cfg.sub = $t.sub; $Cfg.accent = $t.accent
    $Cfg.bgStyle = $t.bgStyle; $Cfg.bgAlpha = $t.bgAlpha; $Cfg.edge = $t.edge
    if ($Cfg.layout -eq 'minimal' -and $Cfg.bgStyle -eq 'solid') { $Cfg.bgStyle = 'none'; $Cfg.edge = [Math]::Max(1, $Cfg.edge) }
    foreach ($e in 'title', 'artist', 'album', 'app', 'progress', 'time', 'eq') { $Cfg.el.$e.color = '' }   # element colours follow the theme again
    return $true
}
# "Reset look" (Advanced): every appearance value goes back to the default card. On / off, position, show rules, per-game
# visibility and the lyrics settings stay as they are.
$script:NpLookKeep = @('on', 'advanced', 'anchor', 'offX', 'offY', 'x', 'y', 'mode', 'seconds', 'hidePaused', 'onlyPlaying', 'games',
    'lyrics', 'lyricsLines', 'lyricsFade', 'lyricsOffset', 'lyricsAnim', 'lyricsFont', 'lyricsAlign', 'lyricsDim')
function Reset-NowPlayingLook {
    $c = Get-NowPlayingConfig
    $d = ConvertTo-NowPlayingConfig $null
    foreach ($p in $d.PSObject.Properties) { if ($script:NpLookKeep -notcontains $p.Name) { $c.($p.Name) = $p.Value } }
    Save-NowPlayingSoon
    return $c
}

# ---------- what shows, and when (pure: the clock and the game are passed in) ----------
function New-NpState { [pscustomobject]@{ Key = ''; Status = ''; Until = [long]0; Hidden = $false; LostAt = [long]0; PausedAt = [long]0 } }
# Called with every reading. A new track, or playing again after a real pause, opens the show window ('seconds', change mode).
# A missed or empty reading (a slow poll, the gap between two tracks) and a passing status (Changing, Opened) change nothing:
# the card must never come back by itself because of a hiccup.
function Step-NpState($State, $Cfg, $Info, [long]$NowTicks) {
    $good = [bool]($Info -and $Info.Available -and $Info.HasTrack)
    if (-not $good) {
        if ($State.Key) {
            if (-not $State.LostAt) { $State.LostAt = $NowTicks }
            elseif ($NowTicks - $State.LostAt -gt [long]8 * 10000000) { $State.Key = ''; $State.Status = ''; $State.LostAt = [long]0 }   # gone for good (player closed)
        }
        return $State
    }
    $State.LostAt = [long]0
    $key = [string]$Info.Key; $st = [string]$Info.Status
    $resumed = ($st -eq 'Playing' -and ($State.Status -eq 'Paused' -or $State.Status -eq 'Stopped'))
    if ($key -ne $State.Key -or $resumed) {
        if ($Cfg.mode -eq 'change') { $State.Until = $NowTicks + [long]$Cfg.seconds * 10000000 }
        $State.Hidden = $false
    }
    $State.Key = $key
    if ($st -eq 'Playing') { $State.PausedAt = [long]0 }
    elseif (($st -eq 'Paused' -or $st -eq 'Stopped') -and -not $State.PausedAt) { $State.PausedAt = $NowTicks }
    if ($st -eq 'Playing' -or $st -eq 'Paused' -or $st -eq 'Stopped') { $State.Status = $st }
    return $State
}
function Test-NpGameRule($Cfg, [bool]$Playing, [string]$GameId) {
    $games = @($Cfg.games)
    if ($games.Count) { return [bool]($GameId -and $games -contains $GameId) }
    if ($Cfg.onlyPlaying) { return $Playing }
    return $true
}
function Get-NpWantShown($Cfg, $Info, $State, [bool]$Playing, [string]$GameId, [long]$NowTicks) {
    if (-not $Cfg.on) { return $false }
    if (-not $Info -or -not $Info.Available -or -not $Info.HasTrack) { return $false }
    # Only while a track really plays. Paused / stopped: hidden at once (hide when paused), else after a short grace (8 s). Never an empty card.
    if ([string]$Info.Status -ne 'Playing') {
        if ($Cfg.hidePaused) { return $false }
        if (-not $State.PausedAt -or ($NowTicks - $State.PausedAt) -gt [long]8 * 10000000) { return $false }
    }
    if (-not (Test-NpGameRule $Cfg $Playing $GameId)) { return $false }
    if ($Cfg.mode -eq 'always') { return (-not $State.Hidden) }
    return ($NowTicks -lt $State.Until)
}
# Hotkey: shown -> hidden until the next track; hidden -> shown ('seconds' in change mode, until hidden again in always mode).
function Switch-NpState($State, $Cfg, [bool]$ShownNow, [long]$NowTicks) {
    if ($ShownNow) { $State.Hidden = $true; $State.Until = [long]0; return $false }
    $State.Hidden = $false
    $State.Until = $(if ($Cfg.mode -eq 'change') { $NowTicks + [long]$Cfg.seconds * 10000000 } else { [long]0 })   # 'seconds' belongs to the change mode only
    return $true
}

# One line for the page: what the reader sees now.
function Get-NpStatusText($Info) {
    if (-not $Info -or -not $Info.Available) {
        $e = if ($Info -and $Info.Error) { [string]$Info.Error } else { '' }
        if ($e) { return $e }
        return (Tx 'Not reading yet.')
    }
    if (-not $Info.HasTrack) { return (Tx 'No music found. Start a player.') }
    $t = ([string]$Info.Title).Trim(); if ($Info.Artist) { $t = "$t - $($Info.Artist)" }
    $app = ([string]$Info.App -replace '(?i)\.exe$', '' -replace '^.*!', '')
    switch ([string]$Info.Status) {
        'Playing' { if ($app) { return (Tx 'Playing in {0}: {1}' $app $t) }; return (Tx 'Playing: {0}' $t) }
        'Paused'  { if ($app) { return (Tx 'Paused in {0}: {1}' $app $t) }; return (Tx 'Paused: {0}' $t) }
        default   { if ($app) { return (Tx 'Stopped in {0}: {1}' $app $t) }; return (Tx 'Stopped: {0}' $t) }
    }
}

# ---------- the style the C# card draws ----------
function ConvertTo-NpColor([string]$Hex, [Drawing.Color]$Default) {
    if ($Hex -match '\A#[0-9A-Fa-f]{6}\z') { return [Drawing.ColorTranslator]::FromHtml($Hex) }
    if ($Hex -and $Hex.StartsWith('fx:') -and ('ColorSlot' -as [type])) { return [ColorSlot]::Parse($Hex, $Default).Fixed }   # an effect: its first colour (the card draws the effect itself)
    return $Default
}
function New-NpStyle($Cfg) {
    $s = New-Object NpStyle
    $s.Layout = $Cfg.layout; $s.Scale = $Cfg.scale; $s.Font = $Cfg.font; $s.Bold = $Cfg.bold
    $s.Bg = ConvertTo-NpColor $Cfg.bg ([Drawing.Color]::Black); $s.Text = ConvertTo-NpColor $Cfg.text ([Drawing.Color]::White)
    $s.Sub = ConvertTo-NpColor $Cfg.sub ([Drawing.Color]::Gray); $s.Accent = ConvertTo-NpColor $Cfg.accent ([Drawing.Color]::White)
    $s.BgSpec = [string]$Cfg.bg; $s.TextSpec = [string]$Cfg.text; $s.SubSpec = [string]$Cfg.sub; $s.AccentSpec = [string]$Cfg.accent
    $s.BgAlpha = $Cfg.bgAlpha; $s.Radius = $Cfg.radius; $s.Opacity = $Cfg.opacity; $s.Pad = $Cfg.pad; $s.Width = $Cfg.width; $s.TextEdge = $Cfg.edge
    $s.BgStyle = $Cfg.bgStyle; $s.Rim = $Cfg.rim; $s.RimColor = $Cfg.rimColor
    $s.LyricLines = [int]$Cfg.lyricsLines; $s.LyricFade = [bool]$Cfg.lyricsFade; $s.LyricOffsetMs = [int]$Cfg.lyricsOffset; $s.LyricAnim = [string]$Cfg.lyricsAnim; $s.LyricFont = [string]$Cfg.lyricsFont; $s.LyricAlign = [string]$Cfg.lyricsAlign; $s.LyricDimSpec = [string]$Cfg.lyricsDim; $s.SyncFx = [bool]$Cfg.syncFx; $s.CoverColors = [bool]$Cfg.coverColors; $s.Motion = $Cfg.motion; $s.MotionSpeed = $Cfg.motionSpeed
    $s.ArtShape = $Cfg.artShape; $s.ProgStyle = $Cfg.progStyle; $s.ProgH = $Cfg.progH; $s.Scroll = $Cfg.scroll; $s.ScrollSpeed = $Cfg.scrollSpeed
    $s.Enter = $Cfg.enter; $s.Exit = $Cfg.exit; $s.AnimMs = $Cfg.animMs
    $s.Anchor = $Cfg.anchor; $s.OffX = $Cfg.offX; $s.OffY = $Cfg.offY; $s.PermX = $Cfg.x; $s.PermY = $Cfg.y
    $map = @{ art = @('Art', 'showArt'); title = @('Title', 'showTitle'); artist = @('Artist', 'showArtist'); album = @('Album', 'showAlbum'); app = @('App', 'showApp'); progress = @('Progress', 'showProgress'); time = @('Time', 'showTime'); eq = @('Eq', 'showEq'); lyrics = @('Lyric', 'lyrics') }   # i18n-ok
    foreach ($e in $script:NpElems) {
        $d = $s.($map[$e][0]); $c = $Cfg.el.$e
        $d.On = [bool]$Cfg.($map[$e][1]); $d.Size = [int]$c.size; $d.Dx = [int]$c.dx; $d.Dy = [int]$c.dy
        $d.Spec = [string]$c.color
        $d.Color = if ($c.color) { ConvertTo-NpColor $c.color ([Drawing.Color]::Empty) } else { [Drawing.Color]::Empty }
    }
    if ($Cfg.artSize -gt 0) { $s.Art.Size = [int]$Cfg.artSize }
    return $s
}

# ---------- service ----------
# Only exists while the module is Active: a 1 s timer, the reader (one pool-thread read at a time), the card window.
$script:Np = @{ Media = $null; Timer = $null; Win = $null; State = (New-NpState); Shown = $false; Cfg = $null; Info = $null; SampleUntil = [long]0; Moving = $false; Started = $false }

# The lyrics lookup runs only while the opt-in is on (the reader owns the store; a test double may not have one).
function Set-NpLyricsEnabled([bool]$On) { $m = $script:Np.Media; if ($m -and $m.PSObject.Properties['Lyrics'] -and $m.Lyrics) { $m.Lyrics.Enabled = $On } }
function Get-NpPlayingGameId {
    if ($script:FnWas) { return 'fortnite' }
    $g = [string]$script:GameWas
    if (-not $g) { return '' }
    $bare = ($g -replace '(?i)\.exe$', '')
    if (Get-Command Get-SelectedGameIds -ErrorAction SilentlyContinue) {
        foreach ($id in @(Get-SelectedGameIds)) {
            $i = Get-GameInfo $id
            if ($i -and @(@($i.Exes) | Where-Object { $_ -and (($_ -replace '(?i)\.exe$', '') -ieq $bare) }).Count) { return [string]$id }
        }
    }
    return ('exe:' + $bare.ToLowerInvariant() + '.exe')
}
function Test-NowPlayingOn {
    $c = Get-NowPlayingConfig
    if (-not $c.on) { return $false }
    if (Get-Command Test-Feature -ErrorAction SilentlyContinue) { return [bool](Test-Feature 'nowplaying') }
    return $true
}
function Test-NowPlayingRunning { [bool]($script:Np.Started) }

function Start-NowPlaying {
    $np = $script:Np
    if ($np.Started -or $script:Headless) { return $false }
    if ((Test-Path Function:\Test-SafetyBlocked) -and (Test-SafetyBlocked 'otherOverlays')) { return $false }
    if (-not ('NpMedia' -as [type])) { return $false }
    $np.Started = $true
    $np.Cfg = Get-NowPlayingConfig
    $np.Media = New-Object NpMedia
    if ($script:App -and $script:App.DataDir) { [NpLyricsStore]::CacheDir = Join-Path $script:App.DataDir 'lyrics' }   # cached answers, one small file per track
    Set-NpLyricsEnabled ([bool]$np.Cfg.lyrics)
    $np.State = New-NpState
    $t = New-Object Windows.Forms.Timer; $t.Interval = 1000
    $t.Add_Tick({ Invoke-NpTick })
    $np.Timer = $t; $t.Start()
    [void]$np.Media.Poll()
    return $true
}
function Stop-NowPlaying {
    $np = $script:Np
    if ($np.Timer) { try { $np.Timer.Stop(); $np.Timer.Dispose() } catch { }; $np.Timer = $null }
    Close-NpWindow
    if ($np.Media) { try { $np.Media.Dispose() } catch { }; $np.Media = $null }
    $np.Started = $false; $np.Shown = $false; $np.Moving = $false; $np.Info = $null; $np.SampleUntil = [long]0
}
function Close-NpWindow {
    $w = $script:Np.Win
    if ($w -and -not $w.IsDisposed) { try { $w.Hide(); $w.Close(); $w.Dispose() } catch { } }
    $script:Np.Win = $null
}
# Starts or stops the service to match the settings (module Active + feature in use). Safe to call any time.
function Update-NowPlaying {
    if ((Test-NowPlayingOn) -and -not ((Test-Path Function:\Test-SafetyBlocked) -and (Test-SafetyBlocked 'otherOverlays'))) { [void](Start-NowPlaying); Sync-NowPlaying } else { if ($script:Np.Started -or $script:Np.Win) { Stop-NowPlaying } }
}
# The settings changed: new style on the card (and the page preview).
function Sync-NowPlaying {
    $np = $script:Np
    $np.Cfg = Get-NowPlayingConfig
    Set-NpLyricsEnabled ([bool]$np.Cfg.lyrics)
    if ($np.Started -and $np.Win -and -not $np.Win.IsDisposed) {
        $np.Win.PermX = $np.Cfg.x; $np.Win.PermY = $np.Cfg.y
        $np.Win.Apply((New-NpStyle $np.Cfg), $(if ($np.SampleUntil -gt 0 -or $np.Moving) { [NpInfo]::Sample() } else { $(if ($np.Info) { $np.Info } else { New-Object NpInfo }) }))
    }
    if (Get-Command Update-NowPlayingPreview -ErrorAction SilentlyContinue) { Update-NowPlayingPreview }
}
function Get-NpWindow([bool]$Create = $true) {
    $np = $script:Np
    if ($np.Win -and -not $np.Win.IsDisposed) { return $np.Win }
    if (-not $Create) { return $null }
    $w = New-Object NpWindow
    $w.PermX = $np.Cfg.x; $w.PermY = $np.Cfg.y
    $w.add_PositionCommitted({ Save-NpPosition })
    $np.Win = $w
    return $w
}
function Save-NpPosition {
    $w = $script:Np.Win; if (-not $w -or $w.IsDisposed) { return }
    $c = Get-NowPlayingConfig
    $c.anchor = 'free'; $c.x = [int]$w.PermX; $c.y = [int]$w.PermY
    Save-NowPlayingSoon
    if (Get-Command Sync-NowPlayingPage -ErrorAction SilentlyContinue) { Sync-NowPlayingPage }
}
function Invoke-NpTick {
    try {
        $np = $script:Np
        if (-not $np.Started) { return }
        $cfg = Get-NowPlayingConfig; $np.Cfg = $cfg
        Set-NpLyricsEnabled ([bool]$cfg.lyrics)   # the opt-in: the track's names leave this PC only while it is on
        if (-not (Test-NowPlayingOn)) { Stop-NowPlaying; return }
        $now = [DateTime]::UtcNow.Ticks
        $playing = if (Get-Command Test-Playing -ErrorAction SilentlyContinue) { [bool](Test-Playing) } else { $true }
        $gameId = Get-NpPlayingGameId
        # nothing is read while the game rule hides the card anyway
        if (Test-NpGameRule $cfg $playing $gameId) { [void]$np.Media.Poll() }
        $info = $np.Media.Last; $np.Info = $info
        [void](Step-NpState $np.State $cfg $info $now)
        $want = Get-NpWantShown $cfg $info $np.State $playing $gameId $now
        if ($np.SampleUntil -gt $now -or $np.Moving) { $want = $true; $info = [NpInfo]::Sample() } elseif ($np.SampleUntil -gt 0) { $np.SampleUntil = [long]0 }
        $np.Shown = $want
        $w = Get-NpWindow $want
        if (-not $want -and $w -and -not $np.Moving -and $w.Phase -eq 0 -and -not $w.Visible) { Close-NpWindow; $w = $null }   # nothing to show: no window at all
        if ($w) {
            $w.Apply((New-NpStyle $cfg), $info)
            if (-not $np.Moving) { $w.SetShown($want) }
        }
        if (Get-Command Update-NowPlayingPreview -ErrorAction SilentlyContinue) { Update-NowPlayingPreview }
    } catch { try { Write-Log WARN "Now playing tick: $($_.Exception.Message)" } catch { } }
}

# ---------- actions ----------
function Set-NowPlayingOn([bool]$On) {
    $c = Get-NowPlayingConfig
    $c.on = $On; Save-Store
    if ($On) { Update-NowPlaying } else { Stop-NowPlaying }
    if (Get-Command Update-ModuleHotkeys -ErrorAction SilentlyContinue) { try { [void](Update-ModuleHotkeys) } catch { } }   # its keys are held only while it is on
}
# Hotkey: show / hide the card. Returns $true when it is shown now.
function Switch-NowPlayingCard {
    $np = $script:Np; $cfg = Get-NowPlayingConfig
    $on = Switch-NpState $np.State $cfg ([bool]$np.Shown) ([DateTime]::UtcNow.Ticks)
    if ($np.Started) { Invoke-NpTick }
    return $on
}
function Send-NowPlayingCommand([string]$What) {
    $m = $script:Np.Media
    if (-not $m) { return $false }
    $m.Command($What); return $true
}
# "Test on screen": the card shows a sample track for 'seconds' even when nothing plays.
function Show-NowPlayingTest {
    $np = $script:Np
    if (-not $np.Started) { return $false }
    $np.SampleUntil = [DateTime]::UtcNow.Ticks + [long]4 * 10000000
    Invoke-NpTick
    return $true
}
# "Move on screen": the card shows (sample track) and can be dragged; ends with Stop-NowPlayingMove / leaving the page.
function Start-NowPlayingMove {
    $np = $script:Np
    if (-not $np.Started) { return $false }
    $np.Moving = $true
    $w = Get-NpWindow $true
    $w.Apply((New-NpStyle (Get-NowPlayingConfig)), [NpInfo]::Sample())
    $w.EditMode = $true; $w.SetShown($true)
    return $true
}
function Stop-NowPlayingMove {
    $np = $script:Np
    if (-not $np.Moving) { return }
    $np.Moving = $false
    $w = $np.Win
    if ($w -and -not $w.IsDisposed) { $w.EditMode = $false; $w.SetShown($false) }
    if ($np.Started) { Invoke-NpTick }
}
function Test-NowPlayingMoving { [bool]$script:Np.Moving }
function Reset-NowPlayingPosition {
    $c = Get-NowPlayingConfig
    $c.anchor = 'tc'; $c.offX = 24; $c.offY = 24; $c.x = 500; $c.y = 0
    Save-Store; Sync-NowPlaying
}

# ---------- hotkey conflicts with the rest of the app (shared system, src\app\Hotkeys.ps1) ----------
function Get-NowPlayingHotkeyLabels { [ordered]@{ npToggle = 'Show / hide the card'; npPlay = 'Play / pause'; npNext = 'Next track'; npPrev = 'Previous track' } }   # i18n: keys

# Hotkey pressed (src\app\Hotkeys.ps1 Invoke-ModuleHotkey). The keys are registered only while the module is Active.
function Invoke-NowPlayingHotkey([string]$Key) {
    if (-not (Test-NowPlayingOn)) { return }
    switch ($Key) {
        'npToggle' { $on = Switch-NowPlayingCard; if (Get-Command Show-ModuleOsd -ErrorAction SilentlyContinue) { Show-ModuleOsd (Tx 'Now playing') $on '' 'nowplaying' } }
        'npPlay' { [void](Send-NowPlayingCommand 'play') }
        'npNext' { [void](Send-NowPlayingCommand 'next'); if (Get-Command Show-ModuleOsd -ErrorAction SilentlyContinue) { Show-ModuleOsd (Tx 'Now playing') $true (Tx 'Next') 'nowplaying' } }
        'npPrev' { [void](Send-NowPlayingCommand 'prev'); if (Get-Command Show-ModuleOsd -ErrorAction SilentlyContinue) { Show-ModuleOsd (Tx 'Now playing') $true (Tx 'Previous') 'nowplaying' } }
    }
}
