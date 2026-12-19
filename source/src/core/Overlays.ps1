# Overlays d'affichage des touches (clavier, WASD, souris, manette) : modele, valeurs par defaut, bornes.
# Tout ce qui vient d'un fichier ou d'un code de partage est relu ici : seules les valeurs connues sont gardees, toutes bornees.
#   over.layout : 'qwerty' | 'azerty' | 'qwertz' (keyboard + WASD labels and key positions)
#   over.<kb|wasd|mouse|pad> : on, x, y (0..1000 = pour mille de la place libre sur l'ecran principal), scale 50..200 %, alpha 20..100 % (overall),
#                              radius 0..20 px, speed 1..10 (old rainbow speed), opt 0..1 (manette : PlayStation ; wasd / souris : old switch, see hide),
#                              spacing 0..20 px between keys, bw 0..60 border thickness (tenths of px), weight 0..2 (Medium / SemiBold / Bold), font 60..150 % label size,
#                              fill / border / label / fillOn / labelOn : '#RRGGBB' ou effet 'fx:...' (ancien 'rainbow' -> preset Rainbow),
#                              fillA / borderA / labelA / fillOnA / labelOnA : opacity of each colour 0..100 % (fillA 0 = no key body at all),
#                              hide : hidden element ids, comma separated (known ids only, see $script:OverIds), keep : hidden keys keep their slot.
#                              anim : press effect 0..4 (Instant, Fade, Bounce, Glow, Ripple; missing = 1 Fade).
#                              fade : fade when idle after 0 (off) / 3 / 5 / 10 s (0..60), fadeTo : opacity it fades to, 0..80 % (0 = gone).
#                              binds (controller) : back paddles P1..P4 -> key (1..254) or XInput button (400 + bit), 'P1=412,P3=32'.
#                                     Older data has no 'binds': its paddles start hidden (they did not exist).

$script:OverKinds = @('kb', 'wasd', 'mouse', 'pad')
$script:OverTitles = @{ kb = 'Keyboard'; wasd = 'WASD'; mouse = 'Mouse'; pad = 'Controller' }   # i18n: keys
$script:OverLayouts = @('qwerty', 'azerty', 'qwertz')
$script:OverSlots = @('fill', 'border', 'label', 'fillOn', 'labelOn')
# Press animation (how a key lights up and releases), same order as [OverlayRenderer]::AnimNames. Default: Fade.
$script:OverNameKeys = @('WASD only', 'Arrows', 'Numbers', 'Left button', 'Right button', 'Middle button', 'Wheel', 'Side buttons', 'Movement', 'Face buttons', 'D-pad', 'Bumpers', 'Triggers', 'Sticks', 'View / Menu', 'Paddles', 'Body')   # i18n: keys
$script:OverPlaceKeys = @('Top left', 'Top centre', 'Top right', 'Middle left', 'Centre', 'Middle right', 'Bottom left', 'Bottom centre', 'Bottom right')   # i18n: keys
$script:OverAnims = @('Instant', 'Fade', 'Bounce', 'Glow', 'Ripple')   # i18n-ok
# Fade when idle: delay choices (s, 0 = off) and the 'Dim' level (the other choice is 0 = hidden).
$script:OverFadeDelays = @(0, 3, 5, 10)
$script:OverFadeDim = 30
$script:OverAlphaSlots = @('fillA', 'borderA', 'labelA', 'fillOnA', 'labelOnA')
$script:OverRainbowFx = 'fx:gfs:0:4:4:FF2D2D,FFFF2D,2DFF2D,2D2DFF:FF2D2D,2D2DFF'
$script:OverStyles = [ordered]@{
    'Classic'  = @{ fill = '#000000'; border = '#FFFFFF'; label = '#FFFFFF'; fillOn = '#FFFFFF'; labelOn = '#000000'; fillA = 0; borderA = 100; labelA = 100; fillOnA = 100; labelOnA = 100 }
    'Inverted' = @{ fill = '#FFFFFF'; border = '#000000'; label = '#000000'; fillOn = '#000000'; labelOn = '#FFFFFF'; fillA = 100; borderA = 100; labelA = 100; fillOnA = 100; labelOnA = 100 }
    'Rainbow'  = @{ fill = '#000000'; border = $script:OverRainbowFx; label = '#FFFFFF'; fillOn = $script:OverRainbowFx; labelOn = '#000000'; fillA = 0; borderA = 100; labelA = 100; fillOnA = 100; labelOnA = 100 }
    'Solid'    = @{ fill = '#000000'; border = '#FFFFFF'; label = '#FFFFFF'; fillOn = '#FFFFFF'; labelOn = '#000000'; fillA = 100; borderA = 100; labelA = 100; fillOnA = 100; labelOnA = 100 }
}
$script:OverDefaults = @{
    kb    = @{ on = $false; x = 500; y = 985; scale = 80; opt = 0; hide = '' }
    # WASD: only the four movement keys (read Z Q S D on an AZERTY layout); the key picker adds more. Off by default: nothing is on
    # screen before the player chooses it (docs\REVIEW-usability-final.md P2-2); switching the module on picks WASD (Set-ModuleActive)
    wasd  = @{ on = $false; x = 15; y = 930; scale = 100; opt = 1; hide = 'D1,D2,D3,D4,Q,E,R,F,Z,X,C,V,LShift,LCtrl,Space' }
    mouse = @{ on = $false; x = 150; y = 930; scale = 100; opt = 1; hide = '' }
    pad   = @{ on = $false; x = 985; y = 930; scale = 100; opt = 0; hide = 'P1,P2,P3,P4' }
    # custom key overlays (settings.customOverlays, see New-CustomOverlay): same style fields, keys chosen one by one
    custom = @{ on = $true; x = 500; y = 820; scale = 100; opt = 0; hide = '' }
}

# Element ids per overlay (same lists as [OverlayRenderer]::AllIds, kept in step by tests). Keyboard ids are physical
# positions named after the US QWERTY key: 'W' is the key right of Q (it reads Z on AZERTY).
$script:OverIds = @{
    kb    = @('Esc', 'F1', 'F2', 'F3', 'F4', 'F5', 'F6', 'F7', 'F8', 'F9', 'F10', 'F11', 'F12', 'Grave', 'D1', 'D2', 'D3', 'D4', 'D5', 'D6', 'D7', 'D8', 'D9', 'D0', 'Minus', 'Equal', 'Back',   # i18n-ok
        'Tab', 'Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P', 'LBr', 'RBr', 'BSlash', 'Caps', 'A', 'S', 'D', 'F', 'G', 'H', 'J', 'K', 'L', 'Semi', 'Quote', 'Enter',   # i18n-ok
        'LShift', 'Z', 'X', 'C', 'V', 'B', 'N', 'M', 'Comma', 'Period', 'Slash', 'RShift', 'LCtrl', 'LWin', 'LAlt', 'Space', 'RAlt', 'RWin', 'Menu', 'RCtrl',   # i18n-ok
        'Ins', 'Home', 'PgUp', 'Del', 'End', 'PgDn', 'Up', 'Left', 'Down', 'Right')   # i18n-ok
    wasd  = @('D1', 'D2', 'D3', 'D4', 'Q', 'W', 'E', 'R', 'A', 'S', 'D', 'F', 'Z', 'X', 'C', 'V', 'LShift', 'LCtrl', 'Space')   # i18n-ok
    mouse = @('L', 'R', 'M', 'WHEEL', 'S2', 'S1', 'MOVE')
    pad   = @('BODY', 'LT', 'RT', 'LB', 'RB', 'LS', 'DU', 'DD', 'DL', 'DR', 'RS', 'Y', 'A', 'X', 'B', 'VIEW', 'MENU', 'P1', 'P2', 'P3', 'P4', 'TOUCH')
    custom = @()   # a custom overlay hides nothing: it shows exactly its own keys
}
# Key presets (keyboard / WASD): exactly these keys are shown. Presets with no key on an overlay are not offered there.
$script:OverKeyPresets = [ordered]@{
    'WASD only'               = @('W', 'A', 'S', 'D')
    'WASD + Shift/Ctrl/Space' = @('W', 'A', 'S', 'D', 'LShift', 'LCtrl', 'Space')   # i18n-ok
    'Arrows'                  = @('Up', 'Down', 'Left', 'Right')   # i18n-ok
    'Numbers'                 = @('D1', 'D2', 'D3', 'D4', 'D5', 'D6', 'D7', 'D8', 'D9', 'D0')
    'F-row'                   = @('F1', 'F2', 'F3', 'F4', 'F5', 'F6', 'F7', 'F8', 'F9', 'F10', 'F11', 'F12')
    'Full'                    = @('*')
}
# Mouse / controller: parts shown or hidden together by one switch.
$script:OverGroups = @{
    mouse = [ordered]@{ 'Left button' = @('L'); 'Right button' = @('R'); 'Middle button' = @('M'); 'Wheel' = @('WHEEL'); 'Side buttons' = @('S1', 'S2'); 'Movement' = @('MOVE') }
    pad   = [ordered]@{ 'Face buttons' = @('A', 'B', 'X', 'Y'); 'D-pad' = @('DU', 'DD', 'DL', 'DR'); 'Bumpers' = @('LB', 'RB'); 'Triggers' = @('LT', 'RT'); 'Sticks' = @('LS', 'RS'); 'View / Menu' = @('VIEW', 'MENU'); 'Paddles' = @('P1', 'P2', 'P3', 'P4'); 'Body' = @('BODY', 'TOUCH') }
}

# ---------- Colour effects (same rules as ColorFx.Parse / ToSpec in src\ui\ColorFx.cs, kept in step by tests) ----------
#   fx:<flags g f c s | ->:<dir 0..2>:<gradient speed 1..10>:<cycle speed 1..10>:<2..4 stops RRGGBB>:<2..4 cycle colours>
$script:FxDefStops = 'FF8A00,FF2E88'
$script:FxDefCycle = '00D9FF,FF3B5C'
$script:FxPresets = [ordered]@{
    Rainbow = 'fx:gfs:0:4:4:FF2D2D,FFFF2D,2DFF2D,2D2DFF:FF2D2D,2D2DFF'
    Sunset  = 'fx:gf:0:4:4:FF8A00,FF2E88:FF8A00,FF2E88'
    Ocean   = 'fx:gf:0:4:4:1E6BFF,00E0FF:1E6BFF,00E0FF'
    Neon    = 'fx:gf:0:4:4:FF2BD6,00F0FF:FF2BD6,00F0FF'
    Ember   = 'fx:gf:0:4:4:FF2A00,FFD400:FF2A00,FFD400'
    Mono    = 'fx:g:0:4:4:FFFFFF,8A8A94:FFFFFF,8A8A94'
}
# Old 'rainbow' value -> Rainbow preset; its old speed slider becomes the gradient flow speed.
function Get-FxRainbowSpec([int]$Speed = 4) { "fx:gfs:0:$([Math]::Max(1, [Math]::Min(10, $Speed))):4:FF2D2D,FFFF2D,2DFF2D,2D2DFF:FF2D2D,2D2DFF" }   # i18n-ok
function ConvertTo-FxInt([string]$Text, [int]$Min, [int]$Max, [int]$Default) {
    $d = 0.0
    if (-not [double]::TryParse($Text, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d) -or [double]::IsNaN($d) -or [double]::IsInfinity($d)) { return $Default }
    return [int][Math]::Max([double]$Min, [Math]::Min([double]$Max, [Math]::Round($d)))
}
function ConvertTo-FxColors([string]$Text, [int]$Max, [string]$Default) {
    $out = New-Object Collections.Generic.List[string]
    foreach ($p in $Text.Split(',')) {
        $h = $p.Trim().TrimStart('#')
        if ($h -match '\A[0-9A-Fa-f]{6}\z') { $out.Add($h.ToUpperInvariant()); if ($out.Count -ge $Max) { break } }
    }
    if ($out.Count -lt 2) { return $Default }
    return ($out -join ',')
}
# Canonical effect spec, or $null when the text is not a (well-formed) effect.
function ConvertTo-FxSpec($Value) {
    if ($Value -isnot [string]) { return $null }
    $s = $Value.Trim()
    if ($s.Length -gt 200) { return $null }
    if ($s -ieq 'rainbow') { return (Get-FxRainbowSpec 4) }
    if (-not $s.StartsWith('fx:', [StringComparison]::OrdinalIgnoreCase)) { return $null }
    $f = $s.Substring(3).Split(':')
    if ($f.Count -ne 6) { return $null }
    $fl = $f[0].ToLowerInvariant()
    $flags = ''
    foreach ($ch in 'g', 'f', 'c', 's') { if ($fl.Contains($ch)) { $flags += $ch } }
    if (-not $flags) { $flags = '-' }
    $dir = ConvertTo-FxInt $f[1] 0 2 0; $gs = ConvertTo-FxInt $f[2] 1 10 4; $cs = ConvertTo-FxInt $f[3] 1 10 4
    $st = ConvertTo-FxColors $f[4] 4 $script:FxDefStops; $cy = ConvertTo-FxColors $f[5] 4 $script:FxDefCycle
    return "fx:${flags}:${dir}:${gs}:${cs}:${st}:${cy}"
}

# '#RRGGBB' (mis en majuscules), effet 'fx:...' (normalise, borne) ; ancien 'rainbow' -> preset Rainbow ; tout le reste -> defaut.
function ConvertTo-ColorSpec($Value, [string]$Default, [int]$LegacySpeed = 4) {
    if ($null -eq $Value -or $Value -is [array]) { return $Default }
    $s = ([string]$Value).Trim()
    if ($s -ieq 'rainbow') { return (Get-FxRainbowSpec $LegacySpeed) }
    if ($s -match '\A#[0-9A-Fa-f]{6}\z') { return $s.ToUpper() }
    $fx = ConvertTo-FxSpec $s
    if ($fx) { return $fx }
    return $Default
}

# Booleen strict : $true/$false, 'true'/'false', 0/1. Tout le reste -> valeur par defaut.
function ConvertTo-StrictBool($Value, [bool]$Default) {
    if ($Value -is [bool]) { return $Value }
    if ($Value -is [int] -or $Value -is [long]) { if ($Value -eq 1) { return $true } elseif ($Value -eq 0) { return $false } else { return $Default } }
    if ($Value -is [string]) { if ($Value -ieq 'true') { return $true } elseif ($Value -ieq 'false') { return $false } }
    return $Default
}

# Hidden ids: a comma separated string (or an array of strings) -> known ids of this overlay only, no duplicates, canonical order.
function ConvertTo-OverHide($Value, [string]$Kind, [string]$Default) {
    $ids = $script:OverIds[$Kind]
    if (-not $ids) { return '' }
    $parts = $null
    if ($Value -is [string]) { if ($Value.Length -gt 4000) { return $Default }; $parts = $Value.Split([char[]]@(',', ';', ' '), [StringSplitOptions]::RemoveEmptyEntries) }
    elseif ($Value -is [array]) { if ($Value.Count -gt 400) { return $Default }; $parts = @($Value | Where-Object { $_ -is [string] -and $_.Length -le 40 }) }
    else { return $Default }
    $want = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($p in $parts) { [void]$want.Add(([string]$p).Trim()) }
    return (@($ids | Where-Object { $want.Contains($_) }) -join ',')
}
# Old profiles (no 'hide'): wasd / mouse keys followed the old 'opt' switch.
function Get-OverLegacyHide([string]$Kind, [int]$Opt) {
    if ($Kind -eq 'wasd' -and $Opt -eq 0) { return (@($script:OverIds.wasd | Where-Object { $_ -notin @('W', 'A', 'S', 'D') }) -join ',') }
    if ($Kind -eq 'mouse' -and $Opt -eq 0) { return 'MOVE' }
    return $script:OverDefaults[$Kind].hide
}

function New-OverlayItem([string]$Kind, $O = $null) {
    if ($O -is [hashtable]) { $O = [pscustomobject]$O }
    if ($O -is [string] -or $O -is [array] -or $O -is [ValueType]) { $O = $null }
    if (-not $script:OverDefaults[$Kind]) { $Kind = 'wasd' }
    $d = $script:OverDefaults[$Kind]
    $st = $script:OverStyles['Classic']
    # the saved values, read once (a script block per field made this the slowest part of loading the presets)
    $h = @{}; if ($null -ne $O) { foreach ($pp in $O.PSObject.Properties) { $v = $pp.Value; if ($null -ne $v) { $h[$pp.Name] = $v } } }
    $sp = Limit-Int $(if ($h.ContainsKey('speed')) { $h['speed'] } else { 4 }) 1 10 4
    $opt = Limit-Int $(if ($h.ContainsKey('opt')) { $h['opt'] } else { $d.opt }) 0 $(if ($Kind -eq 'pad') { 3 } else { 1 }) $d.opt   # controller: 0 Xbox, 1 PlayStation, 2 Switch Pro, 3 Generic
    if ($Kind -eq 'pad' -and $opt -eq 2) { $opt = 3 }   # the Switch Pro layout is no longer offered: a saved one becomes Generic
    $fill = ConvertTo-ColorSpec $h['fill'] $st.fill $sp
    # before per-colour opacity the key body was always painted: a colour picked by the user stays visible
    $fillADef = if (-not ($h.ContainsKey('fillA')) -and ($h.ContainsKey('fill')) -and $fill -ne '#000000') { 100 } else { $st.fillA }
    $hideDef = if ($h.ContainsKey('hide')) { $d.hide } else { Get-OverLegacyHide $Kind $opt }
    # the previous default WASD selection (never customised) becomes the new default: the four movement keys only
    if ($Kind -eq 'wasd' -and ($h.ContainsKey('hide')) -and [string]$h['hide'] -eq 'D1,D2,D3,D4,Z,X,C,V') { $h['hide'] = $d.hide }
    $it = [pscustomobject]@{
        on       = ConvertTo-StrictBool $(if ($h.ContainsKey('on')) { $h['on'] } else { $d.on }) $d.on
        x        = Limit-Int $(if ($h.ContainsKey('x')) { $h['x'] } else { $d.x }) 0 1000 $d.x
        y        = Limit-Int $(if ($h.ContainsKey('y')) { $h['y'] } else { $d.y }) 0 1000 $d.y
        scale    = Limit-Int $(if ($h.ContainsKey('scale')) { $h['scale'] } else { $d.scale }) 50 200 $d.scale
        alpha    = Limit-Int $(if ($h.ContainsKey('alpha')) { $h['alpha'] } else { 100 }) 20 100 100
        radius   = Limit-Int $(if ($h.ContainsKey('radius')) { $h['radius'] } else { 6 }) 0 20 6
        speed    = $sp
        opt      = $opt
        spacing  = Limit-Int $(if ($h.ContainsKey('spacing')) { $h['spacing'] } else { 3 }) 0 20 3
        bw       = Limit-Int $(if ($h.ContainsKey('bw')) { $h['bw'] } else { 12 }) 0 60 12
        weight   = Limit-Int $(if ($h.ContainsKey('weight')) { $h['weight'] } else { 2 }) 0 2 2
        font     = Limit-Int $(if ($h.ContainsKey('font')) { $h['font'] } else { 100 }) 60 150 100
        fill     = $fill
        border   = ConvertTo-ColorSpec $h['border'] $st.border $sp
        label    = ConvertTo-ColorSpec $h['label'] $st.label $sp
        fillOn   = ConvertTo-ColorSpec $h['fillOn'] $st.fillOn $sp
        labelOn  = ConvertTo-ColorSpec $h['labelOn'] $st.labelOn $sp
        fillA    = Limit-Int $(if ($h.ContainsKey('fillA')) { $h['fillA'] } else { $fillADef }) 0 100 $fillADef
        borderA  = Limit-Int $(if ($h.ContainsKey('borderA')) { $h['borderA'] } else { 100 }) 0 100 100
        labelA   = Limit-Int $(if ($h.ContainsKey('labelA')) { $h['labelA'] } else { 100 }) 0 100 100
        fillOnA  = Limit-Int $(if ($h.ContainsKey('fillOnA')) { $h['fillOnA'] } else { 100 }) 0 100 100
        labelOnA = Limit-Int $(if ($h.ContainsKey('labelOnA')) { $h['labelOnA'] } else { 100 }) 0 100 100
        hide     = ConvertTo-OverHide $(if ($h.ContainsKey('hide')) { $h['hide'] } else { $hideDef }) $Kind $hideDef
        keep     = ConvertTo-StrictBool $(if ($h.ContainsKey('keep')) { $h['keep'] } else { $false }) $false
        anim     = Limit-Int $(if ($h.ContainsKey('anim')) { $h['anim'] } else { 1 }) 0 4 1
        binds    = ConvertTo-OverBinds $(if ($h.ContainsKey('binds')) { $h['binds'] } else { '' })
        fade     = Limit-Int $(if ($h.ContainsKey('fade')) { $h['fade'] } else { 0 }) 0 60 0
        fadeTo   = Limit-Int $(if ($h.ContainsKey('fadeTo')) { $h['fadeTo'] } else { 0 }) 0 80 0
        art      = ConvertTo-StrictBool $(if ($h.ContainsKey('art')) { $h['art'] } else { $true }) $true      # controller: clean line-art drawing (src/ui/PadArt.cs); off = the older filled buttons
        artFill  = Limit-Int $(if ($h.ContainsKey('artFill')) { $h['artFill'] } else { 1 }) 0 2 1                # line-art body: 0 outline only, 1 soft tint, 2 solid
    }
    # data from before paddles existed: they start hidden
    if ($Kind -eq 'pad' -and -not ($h.ContainsKey('binds'))) { Set-OverIdsShown $it 'pad' $script:OverPaddles $false }
    return $it
}
$script:OverPaddles = @('P1', 'P2', 'P3', 'P4')
# 'P1=412,P3=32' -> known paddles with a valid key (1..254) or XInput button (400..415, not 410 / 411) only, canonical order.
function ConvertTo-OverBinds($Value) {
    if ($Value -isnot [string] -or $Value.Length -gt 200) { return '' }
    $m = @{}
    foreach ($p in $Value.Split(',')) {
        $kv = $p.Split('=')
        if ($kv.Count -ne 2) { continue }
        $id = $kv[0].Trim().ToUpperInvariant(); $n = 0
        if ($script:OverPaddles -notcontains $id -or -not [int]::TryParse($kv[1].Trim(), [ref]$n)) { continue }
        if (($n -ge 1 -and $n -le 254) -or ($n -ge 400 -and $n -le 415 -and $n -ne 410 -and $n -ne 411)) { $m[$id] = $n }
    }
    return (@($script:OverPaddles | Where-Object { $m.ContainsKey($_) } | ForEach-Object { "$_=$($m[$_])" }) -join ',')
}
function Get-OverBind($Item, [string]$Id) {
    foreach ($p in ([string]$Item.binds).Split(',')) { $kv = $p.Split('='); if ($kv.Count -eq 2 -and $kv[0] -eq $Id) { return [int]$kv[1] } }
    return 0
}
function Set-OverBind($Item, [string]$Id, [int]$Code) {
    $parts = @(([string]$Item.binds).Split(',') | Where-Object { $_ -and -not $_.StartsWith("$Id=") })
    if ($Code -gt 0) { $parts += "$Id=$Code" }
    $Item.binds = ConvertTo-OverBinds ($parts -join ',')
}

function New-OverlayConfig($O = $null) {
    if ($O -is [hashtable]) { $O = [pscustomobject]$O }
    if ($O -is [string] -or $O -is [array] -or $O -is [ValueType]) { $O = $null }
    $get = { param($n) if ($null -ne $O -and $null -ne $O.PSObject.Properties[$n]) { $O.$n } else { $null } }
    $lay = & $get 'layout'
    $lv = 'qwerty'
    if ($lay -is [string]) { foreach ($l in $script:OverLayouts) { if ($lay.Trim() -ieq $l) { $lv = $l } } }
    $c = [pscustomobject]@{ layout = $lv }
    foreach ($k in $script:OverKinds) { $c | Add-Member -NotePropertyName $k -NotePropertyValue (New-OverlayItem $k (& $get $k)) }
    return $c
}

# Index du style tout fait qui correspond aux 5 couleurs (et a leur opacite) de l'overlay, ou -1.
function Get-OverlayStyleIndex($Item) {
    $i = 0
    foreach ($n in $script:OverStyles.Keys) {
        $st = $script:OverStyles[$n]; $same = $true
        foreach ($s in $script:OverSlots) { if ([string]$Item.$s -ne $st[$s]) { $same = $false; break } }
        if ($same -and $Item.PSObject.Properties['fillA']) { foreach ($s in $script:OverAlphaSlots) { if ([int]$Item.$s -ne $st[$s]) { $same = $false; break } } }
        if ($same) { return $i }
        $i++
    }
    return -1
}

function Set-OverlayStyle($Item, [string]$Name) {
    $st = $script:OverStyles[$Name]; if (-not $st) { return }
    foreach ($s in $script:OverSlots) { $Item.$s = $st[$s] }
    if ($Item.PSObject.Properties['fillA']) { foreach ($s in $script:OverAlphaSlots) { $Item.$s = $st[$s] } }
}

# ---------- Key selection (keyboard / WASD picker, mouse / controller switches) ----------
function Get-OverHidden($Item) { @(([string]$Item.hide).Split(',') | Where-Object { $_ }) }
function Test-OverIdShown($Item, [string]$Id) { -not ((Get-OverHidden $Item) -contains $Id) }
# Show or hide some ids (unknown ids are ignored); the result stays canonical.
function Set-OverIdsShown($Item, [string]$Kind, [string[]]$Ids, [bool]$Shown) {
    $h = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($x in (Get-OverHidden $Item)) { [void]$h.Add($x) }
    foreach ($x in $Ids) { if ($Shown) { [void]$h.Remove($x) } else { [void]$h.Add($x) } }
    $Item.hide = ConvertTo-OverHide (@($h) -join ',') $Kind ''
}
function Switch-OverId($Item, [string]$Kind, [string]$Id) {
    if (-not ($script:OverIds[$Kind] -contains $Id)) { return }
    Set-OverIdsShown $Item $Kind @($Id) (-not (Test-OverIdShown $Item $Id))
}
# Keys of a preset that exist on this overlay ('Full' = all of them).
function Get-OverPresetIds([string]$Kind, [string]$Name) {
    $p = $script:OverKeyPresets[$Name]; $ids = $script:OverIds[$Kind]
    if (-not $p -or -not $ids) { return @() }
    if ($p -contains '*') { return @($ids) }
    return @($ids | Where-Object { $p -contains $_ })
}
# Presets offered on an overlay (keyboard / WASD only, at least one key there).
function Get-OverPresetNames([string]$Kind) {
    if ($Kind -ne 'kb' -and $Kind -ne 'wasd') { return @() }
    return @($script:OverKeyPresets.Keys | Where-Object { @(Get-OverPresetIds $Kind $_).Count -gt 0 })
}
function Set-OverKeyPreset($Item, [string]$Kind, [string]$Name) {
    $show = @(Get-OverPresetIds $Kind $Name)
    if ($show.Count -eq 0) { return $false }
    $Item.hide = (@($script:OverIds[$Kind] | Where-Object { $show -notcontains $_ }) -join ',')
    return $true
}
# Name of the preset matching the shown keys exactly, or $null.
function Get-OverKeyPresetName($Item, [string]$Kind) {
    $hidden = Get-OverHidden $Item
    $shown = @($script:OverIds[$Kind] | Where-Object { $hidden -notcontains $_ })
    foreach ($n in (Get-OverPresetNames $Kind)) {
        $p = @(Get-OverPresetIds $Kind $n)
        if ($p.Count -eq $shown.Count -and @($p | Where-Object { $shown -notcontains $_ }).Count -eq 0) { return $n }
    }
    return $null
}
function Get-OverLayoutIndex($Config) { [Math]::Max(0, [Array]::IndexOf($script:OverLayouts, [string]$Config.layout)) }

# ---------- Page helpers (simple page: one switch per overlay, three looks, plain words) ----------
# Name shown for an overlay: the WASD block reads ZQSD on an AZERTY keyboard.
function Get-OverTitle([string]$Kind, [string]$Layout = 'qwerty') {
    if ($Kind -eq 'wasd' -and $Layout -eq 'azerty') { return 'ZQSD' }
    if ($Kind -match '\Ac[1-6]\z') {   # custom overlay: its own name
        $c = if ($script:Store -and $script:Store.settings -and $script:Store.settings.PSObject.Properties['customOverlays']) { Get-CustomOverlay $script:Store.settings.customOverlays $Kind } else { $null }
        if ($c) { return [string]$c.name } else { return (Tx 'Custom overlay') }
    }
    $t = $script:OverTitles[$Kind]
    if ($t) { return (Tx $t) } else { return $Kind }
}
# Key preset names as shown on the buttons (the stored names never change).
function Get-OverPresetLabel([string]$Name, [string]$Layout = 'qwerty') {
    $m = if ($Layout -eq 'azerty') { 'ZQSD' } else { 'WASD' }
    switch ($Name) {
        'WASD only'               { return $m }
        'WASD + Shift/Ctrl/Space' { return (Tx '{0} + Shift Ctrl Space' $m) }
        'F-row'                   { return "F1-F12" }
        'Full'                    { return (Tx 'All keys') }
        default                   { return (Tx $Name) }
    }
}
# The three looks of the page = three of the ready-made styles (Inverted stays readable from old profiles).
$script:OverLooks = [ordered]@{ White = 'Classic'; Black = 'Solid'; Rainbow = 'Rainbow' }   # i18n-ok
function Get-OverLookIndex($Item) {
    $i = Get-OverlayStyleIndex $Item
    if ($i -lt 0) { return -1 }
    $name = @($script:OverStyles.Keys)[$i]
    return [Array]::IndexOf(@($script:OverLooks.Values), $name)
}
# Controller line-art looks: neon outline, filled, minimal, rainbow (src/ui/PadArt.cs holds the numbers).
$script:OverArtLabels = @('Neon', 'Filled', 'Minimal', 'Rainbow')   # i18n: keys
function Set-OverArtPreset($Item, [int]$Index) {
    if ($Index -lt 0 -or $Index -ge $script:OverArtLabels.Count) { return $false }
    $p = [PadArt]::PresetAt($Index)
    $sp = [int]$Item.speed
    $Item.fill = ConvertTo-ColorSpec $p.Fill '#000000' $sp; $Item.border = ConvertTo-ColorSpec $p.Border '#FFFFFF' $sp
    $Item.label = ConvertTo-ColorSpec $p.Label '#FFFFFF' $sp; $Item.fillOn = ConvertTo-ColorSpec $p.FillOn '#FFFFFF' $sp; $Item.labelOn = ConvertTo-ColorSpec $p.LabelOn '#000000' $sp
    $Item.fillA = [int]$p.FillA; $Item.bw = [int]$p.BorderW; $Item.artFill = [int]$p.ArtFill
    $Item.borderA = 100; $Item.labelA = 100; $Item.fillOnA = 100; $Item.labelOnA = 100; $Item.art = $true
    return $true
}
function Get-OverArtPresetIndex($Item) {
    for ($i = 0; $i -lt $script:OverArtLabels.Count; $i++) {
        $p = [PadArt]::PresetAt($i)
        if ([string]$Item.border -eq (ConvertTo-ColorSpec $p.Border '#FFFFFF' ([int]$Item.speed)) -and [string]$Item.fillOn -eq (ConvertTo-ColorSpec $p.FillOn '#FFFFFF' ([int]$Item.speed)) -and [int]$Item.bw -eq [int]$p.BorderW -and [int]$Item.artFill -eq [int]$p.ArtFill) { return $i }
    }
    return -1
}
function Set-OverLook($Item, [int]$Index) {
    $names = @($script:OverLooks.Values)
    if ($Index -lt 0 -or $Index -ge $names.Count) { return $false }
    Set-OverlayStyle $Item $names[$Index]
    return $true
}
# Readable text colour on a pressed key: black on a light colour, white on a dark one (effects: their first colour).
function Get-OverContrastLabel([string]$Spec) {
    $hex = $null
    if ($Spec -match '\A#([0-9A-Fa-f]{6})\z') { $hex = $Matches[1] }
    else { $fx = ConvertTo-FxSpec $Spec; if ($fx) { $hex = $fx.Split(':')[5].Split(',')[0] } }
    if (-not $hex) { return '#000000' }
    $r = [Convert]::ToInt32($hex.Substring(0, 2), 16); $g = [Convert]::ToInt32($hex.Substring(2, 2), 16); $b = [Convert]::ToInt32($hex.Substring(4, 2), 16)
    if ((0.299 * $r + 0.587 * $g + 0.114 * $b) / 255.0 -gt 0.55) { return '#000000' } else { return '#FFFFFF' }
}
# Is an overlay on screen? Feature on + its own switch on; with "Show only while playing", only while Fortnite runs or
# Tryhard mode is on. 'Off' / 'Waiting' (switched on, waiting for a game) / 'Shown'.
function Get-OverlayState([bool]$ItemOn, [bool]$FeatureOn, [bool]$OnlyPlaying, [bool]$Playing) {
    if (-not $ItemOn -or -not $FeatureOn) { return 'Off' }   # i18n-ok
    if ($OnlyPlaying -and -not $Playing) { return 'Waiting' }   # i18n-ok
    return 'Shown'   # i18n-ok
}
# Where an overlay sits, in words (x / y are per mille of the free space on the main screen).
function Get-OverPlaceName([int]$X, [int]$Y) {
    $v = if ($Y -le 330) { 'Top' } elseif ($Y -ge 670) { 'Bottom' } else { 'Middle' }   # i18n-ok
    $h = if ($X -le 330) { 'left' } elseif ($X -ge 670) { 'right' } else { 'centre' }
    if ($v -eq 'Middle' -and $h -eq 'centre') { return (Tx 'Centre') }   # i18n-ok
    if ($v -eq 'Middle') { return (Tx "Middle $h") }   # i18n-ok
    return (Tx "$v $h")
}
# Mouse / controller parts offered as switches on the page (the controller body is picked in the preview).
$script:OverPartSwitches = @{
    mouse = [ordered]@{ 'Left button' = @('L'); 'Right button' = @('R'); 'Middle button' = @('M'); 'Wheel' = @('WHEEL'); 'Side buttons' = @('S1', 'S2'); 'Movement' = @('MOVE') }
    pad   = [ordered]@{ 'Face buttons' = @('A', 'B', 'X', 'Y'); 'D-pad' = @('DU', 'DD', 'DL', 'DR'); 'Bumpers and triggers' = @('LB', 'RB', 'LT', 'RT'); 'Sticks' = @('LS', 'RS'); 'View and Menu' = @('VIEW', 'MENU'); 'Paddles' = @('P1', 'P2', 'P3', 'P4') }
}

# Apparence du moniteur de performance (reglages perfColor / perfScale / perfAlpha), bornee.
function Get-PerfLook($Settings) {
    $c = $null; $sc = $null; $al = $null
    if ($null -ne $Settings) {
        if ($Settings.PSObject.Properties['perfColor']) { $c = $Settings.perfColor }
        if ($Settings.PSObject.Properties['perfScale']) { $sc = $Settings.perfScale }
        if ($Settings.PSObject.Properties['perfAlpha']) { $al = $Settings.perfAlpha }
    }
    $color = if ($c -is [string] -and $c.Trim() -ieq 'auto') { 'auto' } else { ConvertTo-ColorSpec $c 'auto' }
    [pscustomobject]@{ color = $color; scale = (Limit-Int $sc 70 160 100); alpha = (Limit-Int $al 30 100 100) }
}

# ---------- Custom key overlays (settings.customOverlays: global, not per preset) ----------
# Each one: every New-OverlayItem field + id 'c1'..'c6', name (1..24 chars), keys (key / mouse button codes in the order
# they were added: 1..254 virtual key, 300 / 301 wheel up / down; at most 24, no duplicates), arr (0 like on the keyboard,
# 1 one row, 2 grid). Only codes are stored, never typed text.
$script:CustomOverMax = 6
$script:CustomKeyMax = 24
$script:CustomArrNames = @('Keyboard', 'One row', 'Grid')   # i18n: keys
function Test-CustomKeyCode([int]$Code) { ($Code -ge 1 -and $Code -le 254 -and $Code -ne 3) -or $Code -eq 300 -or $Code -eq 301 }
function ConvertTo-CustomKeys($Value) {
    $out = New-Object Collections.Generic.List[int]
    $parts = if ($Value -is [string]) { if ($Value.Length -gt 400) { @() } else { $Value.Split(',') } } elseif ($Value -is [array]) { if ($Value.Count -gt 400) { @() } else { $Value } } elseif ($Value -is [ValueType]) { @($Value) } else { @() }
    foreach ($p in $parts) {
        $n = 0
        if ($p -is [bool] -or -not [int]::TryParse(([string]$p).Trim(), [ref]$n)) { continue }
        if ((Test-CustomKeyCode $n) -and -not $out.Contains($n)) { $out.Add($n); if ($out.Count -ge $script:CustomKeyMax) { break } }
    }
    return ,([int[]]$out.ToArray())
}
function ConvertTo-CustomOverlayName($Value, [string]$Default = (Tx 'My keys')) {
    if ($Value -isnot [string]) { return $Default }
    $s = (($Value -replace '[\x00-\x1F\x7F]', ' ') -replace '\s+', ' ').Trim()
    if ($s.Length -gt 24) { $s = $s.Substring(0, 24).Trim() }
    if (-not $s) { return $Default }
    return $s
}
function New-CustomOverlay($O = $null, [string]$Id = 'c1', [string]$DefaultName = (Tx 'My keys')) {
    if ($O -is [hashtable]) { $O = [pscustomobject]$O }
    if ($O -is [string] -or $O -is [array] -or $O -is [ValueType]) { $O = $null }
    $it = New-OverlayItem 'custom' $O
    $get = { param($n) if ($null -ne $O -and $null -ne $O.PSObject.Properties[$n]) { $O.$n } else { $null } }
    $it | Add-Member -NotePropertyName id -NotePropertyValue $Id
    $it | Add-Member -NotePropertyName name -NotePropertyValue (ConvertTo-CustomOverlayName (& $get 'name') $DefaultName)
    $it | Add-Member -NotePropertyName keys -NotePropertyValue (ConvertTo-CustomKeys (& $get 'keys'))
    $it | Add-Member -NotePropertyName arr -NotePropertyValue (Limit-Int (& $get 'arr') 0 2 0)
    # free layout (Wave D): mode 'free' = every key sits where the player put it (cells, see ConvertTo-FreeCells); 'keys' = the older arrangements
    $free = ConvertTo-FreeCells (& $get 'free')
    $mode = if ([string](& $get 'mode') -eq 'free' -or @($free).Count -gt 0) { 'free' } else { 'keys' }
    $it | Add-Member -NotePropertyName mode -NotePropertyValue $mode
    $it | Add-Member -NotePropertyName free -NotePropertyValue $free
    return $it
}
# Whatever was stored -> at most 6 clean overlays with unique ids c1..c6 (a known id is kept, others get a free one).
function ConvertTo-CustomOverlays($Value) {
    $src = if ($Value -is [array]) { @($Value) } elseif ($null -ne $Value -and ($Value -is [pscustomobject] -or $Value -is [hashtable])) { @($Value) } else { @() }
    $used = @{}; $out = @()
    foreach ($o in $src) {
        if ($out.Count -ge $script:CustomOverMax) { break }
        if ($o -is [hashtable]) { $o = [pscustomobject]$o }
        if ($o -isnot [pscustomobject]) { continue }
        $id = if ($o.PSObject.Properties['id'] -and [string]$o.id -match '\Ac[1-6]\z' -and -not $used.ContainsKey([string]$o.id)) { [string]$o.id } else { $null }
        if (-not $id) { foreach ($n in 1..$script:CustomOverMax) { if (-not $used.ContainsKey("c$n")) { $id = "c$n"; break } } }
        $used[$id] = $true
        $out += New-CustomOverlay $o $id (Tx 'My keys {0}' ($out.Count + 1))
    }
    return $out   # (callers wrap it in @())
}
# A new overlay (the movement keys + Space to start with, so it is never empty: W A S D, or the Z Q S D codes on
# AZERTY), or $null when 6 exist already.
function Add-CustomOverlay($List, [string]$Name = '', [string]$Layout = 'qwerty') {
    $l = @(ConvertTo-CustomOverlays $List)
    if ($l.Count -ge $script:CustomOverMax) { return $null }
    $id = $null; foreach ($n in 1..$script:CustomOverMax) { if (-not @($l | Where-Object { $_.id -eq "c$n" }).Count) { $id = "c$n"; break } }
    $y = 820 - 90 * ([int]$id.Substring(1) - 1)
    $nm = if ($Name) { $Name } else { Tx 'My keys {0}' ([int]$id.Substring(1)) }
    $keys = if ($Layout -eq 'azerty') { @(0x5A, 0x51, 0x53, 0x44, 0x20) } else { @(0x57, 0x41, 0x53, 0x44, 0x20) }
    $new = New-CustomOverlay @{ name = $nm; keys = $keys; y = $y } $id $nm
    return @($l + $new)
}
function Remove-CustomOverlay($List, [string]$Id) { @(ConvertTo-CustomOverlays $List) | Where-Object { $_.id -ne $Id } }
function Get-CustomOverlay($List, [string]$Id) { @(@($List) | Where-Object { $_ -and $_.id -eq $Id })[0] }
# Adds one key / button code (no duplicates, at most 24). Returns $true when it was added.
function Add-CustomOverlayKey($Item, [int]$Code) {
    $k = [int[]](ConvertTo-CustomKeys $Item.keys)
    if (-not (Test-CustomKeyCode $Code) -or $k -contains $Code -or $k.Count -ge $script:CustomKeyMax) { return $false }
    $Item.keys = ConvertTo-CustomKeys ([int[]]$k + $Code)
    return $true
}
function Remove-CustomOverlayKey($Item, [int]$Code) { $Item.keys = ConvertTo-CustomKeys @(@($Item.keys) | Where-Object { $_ -ne $Code }) }

# ---------- Free layout (Wave D): cells placed anywhere, own shape / label / colour ----------
# cell = { code, x, y, w, h, shape, label, color }
#   code  : 0 (a plain label that never lights up) | key / mouse code 1..254 (not 3) | 300 / 301 wheel | 400..415 XInput button (not 410 / 411)
#   x y   : 0..60 / 0..40 key units (one unit = a 40 px key at 100 %), steps of 0.25      w h : 0.5..12 / 0.5..8 units
#   shape : 0 square key | 1 round | 7 pill      label : '' (the key's own name) or 1..6 characters      color : '' (the overlay's colours) or '#RRGGBB'
# At most 48 cells. Only numbers and short text are stored: nothing typed by the player, nothing executed. The same limits are
# enforced again by CustomCell.Clamp in src\ui\InputOverlay.cs.
$script:FreeCellMax = 48
$script:FreeShapes = @(0, 1, 7)
$script:FreeShapeNames = @('Square', 'Round', 'Pill')   # i18n: keys
$script:OverTemplateNames = @('Empty', 'Mouse', 'Full keyboard', 'WASD + mouse', 'Controller')   # i18n: keys
function Test-FreeCode([int]$Code) { $Code -eq 0 -or (Test-CustomKeyCode $Code) -or ($Code -ge 400 -and $Code -le 415 -and $Code -ne 410 -and $Code -ne 411) }
function ConvertTo-FreeNum($Value, [double]$Min, [double]$Max, [double]$Default) {
    if ($null -eq $Value -or $Value -is [bool] -or $Value -is [array]) { return $Default }
    $d = 0.0
    if (-not [double]::TryParse([string]$Value, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d) -or [double]::IsNaN($d) -or [double]::IsInfinity($d)) { return $Default }
    $d = [Math]::Round($d * 4) / 4
    return [Math]::Max($Min, [Math]::Min($Max, $d))
}
function ConvertTo-FreeLabel($Value) {
    if ($Value -isnot [string]) { return '' }
    $s = ($Value -replace '[\x00-\x1F\x7F-\x9F]', '').Trim()
    if ($s.Length -gt 6) { $s = $s.Substring(0, 6).Trim() }
    return $s
}
function New-FreeCell($O = $null) {
    if ($O -is [hashtable]) { $O = [pscustomobject]$O }
    if ($O -is [string] -or $O -is [array] -or $O -is [ValueType]) { $O = $null }
    $g = { param($n) if ($null -ne $O -and $null -ne $O.PSObject.Properties[$n]) { $O.$n } else { $null } }
    $code = 0; $cv = & $g 'code'
    if ($null -ne $cv -and $cv -isnot [bool] -and $cv -isnot [array] -and [int]::TryParse(([string]$cv).Trim(), [ref]$code)) { if (-not (Test-FreeCode $code)) { $code = 0 } } else { $code = 0 }
    $shape = Limit-Int (& $g 'shape') 0 7 0
    if ($script:FreeShapes -notcontains $shape) { $shape = 0 }
    $col = & $g 'color'
    $color = if ($col -is [string] -and $col.Trim() -match '\A#[0-9A-Fa-f]{6}\z') { $col.Trim().ToUpperInvariant() } else { '' }
    [pscustomobject][ordered]@{
        code  = $code
        x     = ConvertTo-FreeNum (& $g 'x') 0 60 0
        y     = ConvertTo-FreeNum (& $g 'y') 0 40 0
        w     = ConvertTo-FreeNum (& $g 'w') 0.5 12 1
        h     = ConvertTo-FreeNum (& $g 'h') 0.5 8 1
        shape = $shape
        label = ConvertTo-FreeLabel (& $g 'label')
        color = $color
    }
}
# Whatever was stored / shared -> at most 48 clean cells (callers wrap it in @()).
function ConvertTo-FreeCells($Value) {
    $out = New-Object Collections.Generic.List[object]
    $src = if ($Value -is [array]) { @($Value | Select-Object -First 200) } elseif ($null -ne $Value -and ($Value -is [pscustomobject] -or $Value -is [hashtable])) { @($Value) } else { @() }
    foreach ($o in $src) {
        if ($out.Count -ge $script:FreeCellMax) { break }
        if ($null -eq $o -or $o -is [string] -or $o -is [ValueType] -or $o -is [array] -or ($o -isnot [pscustomobject] -and $o -isnot [hashtable])) { continue }
        $out.Add((New-FreeCell $o))
    }
    return , $out.ToArray()
}
function Test-CustomFree($Item) { [bool]($Item -and $Item.PSObject.Properties['mode'] -and [string]$Item.mode -eq 'free') }
function Get-FreeCellLabel($Cell) {
    if (-not $Cell) { return '' }
    if ([string]$Cell.label) { return [string]$Cell.label }
    $c = [int]$Cell.code
    if ($c -eq 0) { return '' }
    if ('OverlayRenderer' -as [type]) { $l = [OverlayRenderer]::CustomLabel($c, 0); switch ($l) { '#up' { return (Tx 'Up') } '#dn' { return (Tx 'Down') } '#lt' { return (Tx 'Left') } '#rt' { return (Tx 'Right') } }; return $l }
    return "K$c"
}
# Cells -> the C# array the renderer and the editor canvas take.
function ConvertTo-CustomCellArray($Cells) {
    $list = New-Object Collections.Generic.List[object]
    foreach ($c in @($Cells)) {
        $k = New-Object CustomCell
        $k.Code = [int]$c.code; $k.X = [single]$c.x; $k.Y = [single]$c.y; $k.W = [single]$c.w; $k.H = [single]$c.h
        $k.Shape = [int]$c.shape; $k.Label = [string]$c.label; $k.Color = [string]$c.color
        $list.Add($k)
    }
    return , [CustomCell[]]$list.ToArray()
}
function ConvertFrom-CustomCellArray($Array) {
    $o = New-Object Collections.Generic.List[object]
    foreach ($k in @($Array)) {
        if ($null -eq $k) { continue }
        $o.Add([pscustomobject]@{ code = $k.Code; x = $k.X; y = $k.Y; w = $k.W; h = $k.H; shape = $k.Shape; label = $k.Label; color = $k.Color })
    }
    return , (ConvertTo-FreeCells $o.ToArray())
}
function Set-CustomFree($Item, $Cells) { $Item.free = (ConvertTo-FreeCells @($Cells)); $Item.mode = 'free' }

# Positions the older arrangements give to the keys of an overlay: used once to turn it into a free layout (no key is lost).
function Convert-CustomToFree($Item, [string]$Layout = 'qwerty') {
    if (-not $Item -or (Test-CustomFree $Item)) { return }
    $keys = [int[]](ConvertTo-CustomKeys $Item.keys)
    $cells = @()
    if (('OverlayRenderer' -as [type]) -and $keys.Count -gt 0) {
        $li = [Math]::Max(0, [Array]::IndexOf($script:OverLayouts, $Layout))
        foreach ($p in [OverlayRenderer]::LayoutOf($keys, [int]$Item.arr, $li)) { $cells += [pscustomobject]@{ code = [int]$p[0]; x = $p[1]; y = $p[2]; w = $p[3]; h = $p[4] } }
    } else {
        $x = 0.0; foreach ($k in $keys) { $cells += [pscustomobject]@{ code = $k; x = $x; y = 0; w = 1; h = 1 }; $x += 1.25 }
    }
    Set-CustomFree $Item $cells
}

# Starting layouts offered by "New overlay". Letter keys follow the keyboard layout (AZERTY: Z Q S D).
function Get-OverTemplateCells([string]$Name, [string]$Layout = 'qwerty') {
    $cells = New-Object Collections.Generic.List[object]
    $add = { param($code, $x, $y, $w = 1, $h = 1, $shape = 0, $label = '') $code = [int]$code; $cells.Add([pscustomobject]@{ code = $code; x = $x; y = $y; w = $w; h = $h; shape = $shape; label = $label; color = '' }) }
    $az = ($Layout -eq 'azerty')
    $rows = if ($az) { @('AZERTYUIOP', 'QSDFGHJKLM', 'WXCVBN') } elseif ($Layout -eq 'qwertz') { @('QWERTZUIOP', 'ASDFGHJKL', 'YXCVBNM') } else { @('QWERTYUIOP', 'ASDFGHJKL', 'ZXCVBNM') }
    switch ($Name) {
        'Mouse' {
            & $add 1 0 0 1.25 1.5; & $add 4 1.25 0 0.5 1.5; & $add 2 1.75 0 1.25 1.5
            & $add 5 0 1.75 1 1; & $add 6 1 1.75 1 1; & $add 300 2 1.75 1 1; & $add 301 3 1.75 1 1
        }
        'Full keyboard' {
            $i = 0; foreach ($ch in '1234567890'.ToCharArray()) { & $add ([int][char]$ch) $i 0; $i++ }
            $off = @(0.5, 0.75, 1.25)
            for ($r = 0; $r -lt 3; $r++) { $i = 0; foreach ($ch in $rows[$r].ToCharArray()) { & $add ([int][char]$ch) ($off[$r] + $i) ($r + 1); $i++ } }
            & $add 0xA0 0 3 1.25 1; & $add 0xA2 0 4 1.5 1; & $add 0xA4 1.5 4 1.5 1; & $add 0x20 3 4 5 1
        }
        'WASD + mouse' {
            $k = if ($az) { @(0x5A, 0x51, 0x53, 0x44) } else { @(0x57, 0x41, 0x53, 0x44) }
            & $add $k[0] 1 0; & $add $k[1] 0 1; & $add $k[2] 1 1; & $add $k[3] 2 1
            & $add 0xA0 0 2 1.5 1; & $add 0x20 1.5 2 2.5 1
            & $add 1 4.5 0 1.5 1.5; & $add 2 6 0 1.5 1.5
        }
        'Controller' {
            # XInput buttons (400 + bit): A B X Y, bumpers, view / menu, d-pad, stick clicks. Round face buttons like a real pad.
            & $add 415 6.5 0.25 1 1 1; & $add 412 6.5 1.75 1 1 1; & $add 414 5.5 1 1 1 1; & $add 413 7.5 1 1 1 1
            & $add 408 0 -1.25 2 0.75 7; & $add 409 6 -1.25 2 0.75 7
            & $add 405 3 0.25 1 0.75 7; & $add 404 4 0.25 1 0.75 7
            & $add 400 1 0.25 1 1; & $add 401 1 1.75 1 1; & $add 402 0 1 1 1; & $add 403 2 1 1 1
            & $add 406 3 1.5 1 1 1; & $add 407 4 1.5 1 1 1
        }
        default { }   # Empty
    }
    # a template never has a negative position: everything is moved so the top-left sits on the origin
    $arr = $cells.ToArray()
    if ($arr.Count -gt 0) {
        $mx = ($arr | Measure-Object -Property x -Minimum).Minimum; $my = ($arr | Measure-Object -Property y -Minimum).Minimum
        foreach ($c in $arr) { $c.x = [double]$c.x - $mx; $c.y = [double]$c.y - $my }
    }
    return , (ConvertTo-FreeCells $arr)
}
# A new custom overlay (free layout) from a template; $null when 6 exist already.
function Add-CustomOverlayTemplate($List, [string]$Template, [string]$Layout = 'qwerty', [string]$Name = '') {
    $l = @(ConvertTo-CustomOverlays $List)
    if ($l.Count -ge $script:CustomOverMax) { return $null }
    $id = $null; foreach ($n in 1..$script:CustomOverMax) { if (-not @($l | Where-Object { $_.id -eq "c$n" }).Count) { $id = "c$n"; break } }
    $y = 820 - 90 * ([int]$id.Substring(1) - 1)
    $nm = if ($Name) { $Name } elseif ($script:OverTemplateNames -contains $Template -and $Template -ne 'Empty') { Tx $Template } else { Tx 'My keys {0}' ([int]$id.Substring(1)) }
    $new = New-CustomOverlay @{ name = $nm; y = $y; mode = 'free'; free = (Get-OverTemplateCells $Template $Layout) } $id $nm
    return @($l + $new)
}
# Copies of an overlay at the end ('<name> copy', unique id, a bit higher on screen); $null when 6 exist already.
function Copy-CustomOverlay($List, [string]$Id) {
    $l = @(ConvertTo-CustomOverlays $List)
    $src = Get-CustomOverlay $l $Id
    if (-not $src -or $l.Count -ge $script:CustomOverMax) { return $null }
    $nid = $null; foreach ($n in 1..$script:CustomOverMax) { if (-not @($l | Where-Object { $_.id -eq "c$n" }).Count) { $nid = "c$n"; break } }
    $o = $src.PSObject.Copy(); $o.name = ConvertTo-CustomOverlayName (Tx '{0} copy' $src.name) ([string]$src.name); $o.y = [Math]::Max(0, [int]$src.y - 90); $o.on = $false
    $new = New-CustomOverlay $o $nid ([string]$o.name)
    return @($l + $new)
}
# The player's real Fortnite keys as free cells (read-only; $R = Read-FortniteKeyBindings result): bound keys the overlay can watch,
# on the key grid of Get-FortniteOverlayKeys, plus fire / aim on the right. Returns { Cells; Count }.
function Get-OverFortniteCells($R) {
    $cells = New-Object Collections.Generic.List[object]
    $seen = @{}
    foreach ($k in (Get-FortniteOverlayKeys $R)) {
        $vk = [int]$k.Vk
        if ($vk -le 0 -or $seen.ContainsKey($vk) -or -not (Test-FreeCode $vk)) { continue }
        $seen[$vk] = $true
        $w = if ($vk -eq 0x20 -and [string]$k.Role -eq 'jump') { 2 } else { 1 }
        $cells.Add([pscustomobject]@{ code = $vk; x = [double]$k.Col; y = [double]$k.Row; w = $w; h = 1; shape = 0; label = ''; color = '' })
    }
    foreach ($pair in @(@('fire', 7.5), @('aim', 9))) {
        if ($R -and $R.Keys -and $R.Keys.ContainsKey($pair[0])) {
            $b = $R.Keys[$pair[0]]; $vk = [int]$b.Vk
            if ($vk -gt 0 -and -not $seen.ContainsKey($vk) -and (Test-FreeCode $vk)) { $seen[$vk] = $true; $cells.Add([pscustomobject]@{ code = $vk; x = [double]$pair[1]; y = 0; w = 1.25; h = 1.5; shape = 0; label = ''; color = '' }) }
        }
    }
    $arr = ConvertTo-FreeCells $cells.ToArray()
    return [pscustomobject]@{ Cells = $arr; Count = @($arr).Count }
}
# Default size of a new cell for a code (same widths as the older arrangements).
function Get-FreeCellSize([int]$Code) {
    if ($Code -eq 0x20) { return @(3, 1) }
    if ($Code -eq 0x10 -or $Code -eq 0xA0 -or $Code -eq 0xA1 -or $Code -eq 0x0D -or $Code -eq 0x14) { return @(1.75, 1) }
    if ($Code -eq 0x11 -or $Code -eq 0xA2 -or $Code -eq 0xA3 -or $Code -eq 0x09 -or $Code -eq 0x08 -or $Code -eq 0x12 -or $Code -eq 0xA4 -or $Code -eq 0xA5) { return @(1.5, 1) }
    if ($Code -ge 1 -and $Code -le 2) { return @(1.25, 1.5) }
    return @(1, 1)
}
# First free spot (scan row by row, steps of half a unit) for a cell of this size among the cells already there.
function Get-FreeCellSpot($Cells, [double]$W, [double]$H, [double]$MaxW = 14) {
    $list = @($Cells)
    for ($y = 0.0; $y -le 9; $y += 0.5) {
        for ($x = 0.0; $x + $W -le $MaxW + 0.01; $x += 0.5) {
            $hit = $false
            foreach ($c in $list) { if ($x -lt [double]$c.x + [double]$c.w - 0.05 -and $x + $W -gt [double]$c.x + 0.05 -and $y -lt [double]$c.y + [double]$c.h - 0.05 -and $y + $H -gt [double]$c.y + 0.05) { $hit = $true; break } }
            if (-not $hit) { return @($x, $y) }
        }
    }
    return @(0, 0)
}
# Adds one key to a free layout on a free spot. $false when the code is not allowed, already there, or 48 cells exist.
function Add-CustomFreeKey($Item, [int]$Code) {
    $cells = @($Item.free)
    if (-not (Test-FreeCode $Code) -or $Code -eq 0 -or $cells.Count -ge $script:FreeCellMax -or @($cells | Where-Object { [int]$_.code -eq $Code }).Count) { return $false }
    $sz = Get-FreeCellSize $Code
    $sp = Get-FreeCellSpot $cells $sz[0] $sz[1]
    Set-CustomFree $Item @($cells + (New-FreeCell @{ code = $Code; x = $sp[0]; y = $sp[1]; w = $sz[0]; h = $sz[1] }))
    return $true
}
function Remove-CustomFreeCell($Item, [int]$Index) {
    $cells = @($Item.free)
    if ($Index -lt 0 -or $Index -ge $cells.Count) { return }
    $keep = @(); for ($i = 0; $i -lt $cells.Count; $i++) { if ($i -ne $Index) { $keep += $cells[$i] } }
    Set-CustomFree $Item $keep
}
# Adds every overlay of a shared file / code to the list (at most 6 in all). Returns { List; Added }.
function Merge-CustomOverlays($List, $Incoming) {
    $l = @(ConvertTo-CustomOverlays $List); $added = 0
    foreach ($it in @($Incoming)) {
        if ($l.Count -ge $script:CustomOverMax) { break }
        $o = $it.PSObject.Copy(); $o.id = ''; $o.on = $false
        $l = @(ConvertTo-CustomOverlays @($l + $o)); $added++
    }
    return [pscustomobject]@{ List = $l; Added = $added }
}
function Get-CustomFreeSummary($Item) {
    $n = @($Item.free).Count
    if (-not (Test-CustomFree $Item)) { return (Tx '{0} keys' @($Item.keys).Count) }
    if ($n -eq 0) { return (Tx 'No keys yet') }
    if ($n -eq 1) { return (Tx '1 key') }
    return (Tx '{0} keys' $n)
}
