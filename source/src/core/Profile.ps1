# "Profile" model: everything a preset can hold, validated and clamped.
#   res  : "1440x1080" ou "" (ne pas changer la resolution)
#   bri  : luminosite  -30..30          con : contraste 50..200 (%)       gam : gamma 50..200 (/100)
#   gq   : qualite Fortnite 0..3        g3d : resolution 3D 50..100 (%)
#   gfps : limite d'images/s 0..1000 (0 = illimite)     gvs : V-Sync
#   mScreen / mGfx / mCross : modules actifs (ecran+image, graphismes Fortnite, crosshair)
#   cross: reglages du crosshair (voir New-CrossConfig)
#   rend : moteur de rendu '' (inchange) | sm6 (DX12) | sm5 (DX11) | es31 (mode Performance)

#   hz   : refresh rate with the resolution (0 = normal rate)      mon : monitor ('' = primary, else "\\.\DISPLAYn")
#   gView gShadow gAA gTex gFx gPost gFoliage : detailed Fortnite quality 0..3 (missing = gq)     wmode : keep | full | wfull | win
#   gfxParts colParts : which Fortnite graphics / colour parts the preset applies (0.9.1.1 split: one module per part, ids below).
#                       $null = every part (older presets): a preset only ever writes the keys of the parts it lists.
$script:GfxPartIds = @('gfxquality', 'gfxview', 'gfxshadows', 'gfxaa', 'gfxtextures', 'gfxeffects', 'gfxpost', 'gfxfoliage', 'gfxresolution', 'gfxfps', 'gfxvsync', 'gfxblur', 'gfxrenderer', 'gfxwindow')
$script:ColPartIds = @('colbright', 'colcontrast', 'colgamma', 'colvibrance')
# A list of part ids kept from $V, in the order of $Allowed; $null when $V is not a list (= every part).
function ConvertTo-PartList($V, [string[]]$Allowed) {
    if ($null -eq $V -or $V -is [string] -or $V -is [ValueType]) { return $null }
    $have = @(@($V) | Where-Object { $_ -is [string] })
    return ,@($Allowed | Where-Object { $have -contains $_ })   # the comma keeps an empty list an empty list (not $null = every part)
}
# The colour values a preset really applies: a part that is not in colParts stays neutral (brightness 0, contrast / gamma 100, no vibrance).
function Get-ColourValues($P) {
    $parts = if ($P -and $P.PSObject.Properties['colParts']) { $P.colParts } else { $null }
    $on = { param($id) ($null -eq $parts) -or (@($parts) -contains $id) }
    $vib = if ($P -and $P.PSObject.Properties['vib']) { [int]$P.vib } else { 0 }
    [pscustomobject]@{
        Bri = $(if (& $on 'colbright') { [int]$P.bri } else { 0 })
        Con = $(if (& $on 'colcontrast') { [int]$P.con } else { 100 })
        Gam = $(if (& $on 'colgamma') { [int]$P.gam } else { 100 })
        Vib = $(if (& $on 'colvibrance') { $vib } else { 0 })
    }
}
$script:RendValues = @('', 'sm6', 'sm5', 'es31')
$script:WModeValues = @('keep', 'full', 'wfull', 'win')

function Limit-Int($Value, [int]$Min, [int]$Max, [int]$Default = 0) {
    # fast path (data read from data.json is mostly integers already): same result as the general path below
    if ($Value -is [int]) { return [Math]::Max($Min, [Math]::Min($Max, [int]$Value)) }
    $d = 0.0
    if (-not [double]::TryParse([string]$Value, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { return $Default }
    if ([double]::IsNaN($d)) { return $Default }
    return [int][Math]::Max([double]$Min, [Math]::Min([double]$Max, [Math]::Round($d)))   # clamped before the cast: 1e99 is a big number, not an error
}

# ---------- Crosshair ----------
# cross = { version: 2, mode: 'draw' | 'classic' | 'image', layers: [...] (draw), classic: {...}, image: {...},
#           react: { kind, move, shoot, aim, hold, shrink, what, strength, speed, ease } (src\ui\CrossLive.cs),
#           pad, padRange (px), padSmooth (0-100 %), padFluid (stick follow drawn every screen frame, default on), padTweakZone (0-100 %), padTweakSens (tenths: 8 = 0.8),
#           padMax (px, 0-200, default 8), padZone (5-100 %, 33), padInner (0-30 %, 3), padPast (0 stay at edge / 1 back to centre),
#           padAim (0 always / 1 only while aiming), padSource (0 typed, 1 copied from Fortnite, 2 matched on screen),
#           padMaxPct (max offset as 1/100 % of the game height, 0-2000, 0 = use padMax px),
#           padCalScale (Fortnite TweakZoneScale x 100 when matched, 0 = none) }
# Stick follow = Fortnite's Tweak Zone model (PadMath.Tweak in src\ui\CrossStudio.cs); padRange / padTweakZone / padTweakSens
# belong to the older full-stick model: still read and saved, no longer used to move the crosshair.
# Layer: { type: lines|dot|circle|rect|triangle|image|line|arc|chevron|text, name, visible, x, y, rotation, scale, color, opacity,
#          copies (1-4 around the centre), outline{enabled,width,color}, shadow (soft shadow, default off: the outline is crisp),
#          lines: style rect|round, length, thickness, gap, arms{top,right,bottom,left}, dot{enabled,size}
#          dot: style round|rect, size     circle/rect/triangle: width, height, thickness, filled     image: path
#          line: style, length, thickness     arc: style, width, height, thickness, start, sweep     chevron: style, width, height, thickness
#          text: text, size, bold }
# version 1 (no version key) = the same without react / padSmooth / copies / the four newer types: it reads unchanged.
# Every value is validated and clamped on read (same ranges as CrossLayer.Clamp in src\ui\CrossStudio.cs).
# The old flat format { shape, arm, thick, gap, dot, ring, opacity, outline, color, image, imgScale, pad, padRange, padDead }
# is still read: it becomes the Classic settings (or Image mode for shape 5) plus equivalent layers.
$script:CrossLayerTypes = @('lines', 'dot', 'circle', 'rect', 'triangle', 'image', 'line', 'arc', 'chevron', 'text')
$script:CrossReactKinds = @('none', 'move', 'shoot', 'both', 'hit', 'aim', 'custom')
$script:CrossModes = @('draw', 'classic', 'image')
$script:CrossMaxLayers = 16

function Get-CrossProp($O, [string]$Name, $Default = $null) {
    if ($null -eq $O -or $O -is [string] -or $O -is [ValueType]) { return $Default }
    if ($O -is [Collections.IDictionary]) { if ($O.Contains($Name) -and $null -ne $O[$Name]) { return $O[$Name] }; return $Default }
    $p = $O.PSObject.Properties[$Name]
    if ($null -ne $p -and $null -ne $p.Value) { return $p.Value }
    return $Default
}
function Test-CrossProp($O, [string]$Name) {
    if ($null -eq $O -or $O -is [string] -or $O -is [ValueType]) { return $false }
    if ($O -is [Collections.IDictionary]) { return $O.Contains($Name) }
    return $null -ne $O.PSObject.Properties[$Name]
}
function ConvertTo-CrossBool($V, [bool]$Default) {
    if ($V -is [bool]) { return $V }
    if ($null -eq $V) { return $Default }
    $s = ([string]$V).Trim().ToLower()
    if ($s -eq 'true' -or $s -eq '1') { return $true }
    if ($s -eq 'false' -or $s -eq '0') { return $false }
    return $Default
}
function ConvertTo-CrossColor($V, [string]$Default) {
    $c = [string]$V
    if ($c -notmatch '^#[0-9A-Fa-f]{6}$') { $c = $Default }
    return $c.ToUpper()
}
function ConvertTo-CrossName($V, [string]$Default) {
    $n = (([string]$V) -replace '[\x00-\x1F\x7F]', '').Trim()
    if ($n.Length -gt 32) { $n = $n.Substring(0, 32).Trim() }
    if (-not $n) { $n = $Default }
    return $n
}
# Only a plain local file (drive letter, no stream, picture extension): a shared code can never point to a network share.
function Test-CrossImagePath([string]$Path) {
    if (-not $Path -or $Path.Length -gt 260) { return $false }
    if ($Path -notmatch '^[A-Za-z]:\\[^:*?"<>|]+$') { return $false }
    if ($Path -match '[\x00-\x1F]') { return $false }
    return (@('.png', '.jpg', '.jpeg', '.gif', '.bmp') -contains ([IO.Path]::GetExtension($Path).ToLower()))
}

function New-CrossLayerConfig($L) {
    $type = ([string](Get-CrossProp $L 'type' '')).Trim().ToLower()
    if ($script:CrossLayerTypes -notcontains $type) { return $null }
    $defName = @{ lines = 'Crosshair'; dot = 'Dot'; circle = 'Circle'; rect = 'Rectangle'; triangle = 'Triangle'; image = 'Image'; line = 'Line'; arc = 'Arc'; chevron = 'Chevron'; text = 'Text' }[$type]   # i18n-ok: stored layer names
    $o = [ordered]@{
        type     = $type
        name     = ConvertTo-CrossName (Get-CrossProp $L 'name') $defName
        visible  = ConvertTo-CrossBool (Get-CrossProp $L 'visible') $true
        x        = Limit-Int (Get-CrossProp $L 'x' 0) -500 500 0
        y        = Limit-Int (Get-CrossProp $L 'y' 0) -500 500 0
        rotation = Limit-Int (Get-CrossProp $L 'rotation' 0) -180 180 0
        scale    = Limit-Int (Get-CrossProp $L 'scale' 100) 10 400 100
        color    = ConvertTo-CrossColor (Get-CrossProp $L 'color') '#00FF78'
        opacity  = Limit-Int (Get-CrossProp $L 'opacity' 100) 0 100 100
        copies   = Limit-Int (Get-CrossProp $L 'copies' 1) 1 4 1
    }
    $round = [string](Get-CrossProp $L 'style' '') -eq 'round'
    switch ($type) {
        'line' {
            $o.style = if ($round) { 'round' } else { 'rect' }
            $o.length = Limit-Int (Get-CrossProp $L 'length' 12) 0 200 12
            $o.thickness = Limit-Int (Get-CrossProp $L 'thickness' 2) 1 50 2
        }
        'arc' {
            $o.style = if ($round) { 'round' } else { 'rect' }
            $o.width = Limit-Int (Get-CrossProp $L 'width' 24) 1 400 24
            $o.height = Limit-Int (Get-CrossProp $L 'height' 24) 1 400 24
            $o.thickness = Limit-Int (Get-CrossProp $L 'thickness' 2) 1 50 2
            $o.start = Limit-Int (Get-CrossProp $L 'start' -135) -180 180 -135
            $o.sweep = Limit-Int (Get-CrossProp $L 'sweep' 90) 10 360 90
        }
        'chevron' {
            $o.style = if ($round) { 'round' } else { 'rect' }
            $o.width = Limit-Int (Get-CrossProp $L 'width' 14) 1 400 14
            $o.height = Limit-Int (Get-CrossProp $L 'height' 7) 1 400 7
            $o.thickness = Limit-Int (Get-CrossProp $L 'thickness' 2) 1 50 2
        }
        'text' {
            $tx = (([string](Get-CrossProp $L 'text' 'GG')) -replace '[\x00-\x1F\x7F-\x9F]', '').Trim()   # same as CrossLayer.CleanText
            if ($tx.Length -gt 24) { $tx = $tx.Substring(0, 24) }
            if (-not $tx) { $tx = 'GG' }
            $o.text = $tx
            $o.size = Limit-Int (Get-CrossProp $L 'size' 12) 1 60 12
            $o.bold = ConvertTo-CrossBool (Get-CrossProp $L 'bold') $true
        }
        'lines' {
            $o.style = if ([string](Get-CrossProp $L 'style' '') -eq 'round') { 'round' } else { 'rect' }
            $o.length = Limit-Int (Get-CrossProp $L 'length' 6) 0 200 6
            $o.thickness = Limit-Int (Get-CrossProp $L 'thickness' 2) 1 50 2
            $o.gap = Limit-Int (Get-CrossProp $L 'gap' 4) 0 100 4
            $a = Get-CrossProp $L 'arms'
            if ($a -is [ValueType] -or ($a -is [string] -and $a -match '^\s*\d+\s*$')) {
                $four = (Limit-Int $a 2 4 4) -ne 2     # 2 = horizontal only, 4 = cross
                $o.arms = [pscustomobject][ordered]@{ top = $four; right = $true; bottom = $four; left = $true }
            } else {
                $o.arms = [pscustomobject][ordered]@{
                    top = ConvertTo-CrossBool (Get-CrossProp $a 'top') $true; right = ConvertTo-CrossBool (Get-CrossProp $a 'right') $true
                    bottom = ConvertTo-CrossBool (Get-CrossProp $a 'bottom') $true; left = ConvertTo-CrossBool (Get-CrossProp $a 'left') $true
                }
            }
            $d = Get-CrossProp $L 'dot'
            $o.dot = [pscustomobject][ordered]@{ enabled = ConvertTo-CrossBool (Get-CrossProp $d 'enabled') $false; size = Limit-Int (Get-CrossProp $d 'size' 2) 1 30 2 }
        }
        'dot' {
            $o.style = if ([string](Get-CrossProp $L 'style' '') -eq 'rect') { 'rect' } else { 'round' }
            $o.size = Limit-Int (Get-CrossProp $L 'size' 4) 1 60 4
        }
        'image' {
            $p = [string](Get-CrossProp $L 'path' '')
            $o.path = if (Test-CrossImagePath $p) { $p } else { '' }
        }
        default {
            $o.width = Limit-Int (Get-CrossProp $L 'width' 16) 1 400 16
            $o.height = Limit-Int (Get-CrossProp $L 'height' 16) 1 400 16
            $o.thickness = Limit-Int (Get-CrossProp $L 'thickness' 2) 1 50 2
            $o.filled = ConvertTo-CrossBool (Get-CrossProp $L 'filled') $false
        }
    }
    $ol = Get-CrossProp $L 'outline'
    $o.outline = [pscustomobject][ordered]@{
        enabled = ConvertTo-CrossBool (Get-CrossProp $ol 'enabled') $false
        width   = Limit-Int (Get-CrossProp $ol 'width' 1) 1 6 1
        color   = ConvertTo-CrossColor (Get-CrossProp $ol 'color') '#000000'
    }
    $o.shadow = ConvertTo-CrossBool (Get-CrossProp $L 'shadow') $false
    return [pscustomobject]$o
}

function New-CrossClassic($C) {
    $s = Limit-Int (Get-CrossProp $C 'shape' 0) 0 5 0
    if ($s -eq 5) { $s = 0 }
    [pscustomobject][ordered]@{
        shape   = $s
        arm     = Limit-Int (Get-CrossProp $C 'arm' 10) 1 60 10
        thick   = Limit-Int (Get-CrossProp $C 'thick' 2) 1 10 2
        gap     = Limit-Int (Get-CrossProp $C 'gap' 4) 0 40 4
        dot     = Limit-Int (Get-CrossProp $C 'dot' 3) 1 12 3
        ring    = Limit-Int (Get-CrossProp $C 'ring' 14) 4 80 14
        opacity = Limit-Int (Get-CrossProp $C 'opacity' 100) 10 100 100
        outline = ConvertTo-CrossBool (Get-CrossProp $C 'outline') $true
        color   = ConvertTo-CrossColor (Get-CrossProp $C 'color') '#00FF78'
    }
}

function New-CrossImageConfig($I) {
    $p = [string](Get-CrossProp $I 'path' '')
    [pscustomobject][ordered]@{
        path    = if (Test-CrossImagePath $p) { $p } else { '' }
        scale   = Limit-Int (Get-CrossProp $I 'scale' 100) 10 400 100
        opacity = Limit-Int (Get-CrossProp $I 'opacity' 100) 0 100 100
    }
}

# Classic settings -> equivalent layers (used for the old flat format).
function Convert-ClassicToLayers($K) {
    $base = @{ color = $K.color; opacity = $K.opacity; outline = @{ enabled = $K.outline; width = 1; color = '#000000' } }
    if (@(0, 1, 4) -contains $K.shape) {
        $h = $base.Clone(); $h.type = 'lines'; $h.name = 'Crosshair 1'; $h.length = $K.arm; $h.thickness = $K.thick; $h.gap = $K.gap   # i18n-ok
        $h.dot = @{ enabled = ($K.shape -eq 1); size = 2 * $K.dot + ($K.thick % 2) }
        New-CrossLayerConfig $h
    }
    if ($K.shape -eq 2) { $h = $base.Clone(); $h.type = 'dot'; $h.name = 'Dot 1'; $h.size = 2 * $K.dot; New-CrossLayerConfig $h }   # i18n-ok
    if (@(3, 4) -contains $K.shape) { $h = $base.Clone(); $h.type = 'circle'; $h.name = 'Circle 1'; $dm = 2 * $K.ring + $(if ($K.shape -eq 4) { $K.thick % 2 } else { 0 }); $h.width = $dm; $h.height = $dm; $h.thickness = $K.thick; New-CrossLayerConfig $h }   # i18n-ok
}

# Reactive behaviour (same defaults and ranges as CrossDoc in src\ui\CrossStudio.cs). Missing = none.
function New-CrossReact($R) {
    $kind = ([string](Get-CrossProp $R 'kind' 'none')).Trim().ToLower()
    if ($script:CrossReactKinds -notcontains $kind) { $kind = 'none' }
    [pscustomobject][ordered]@{
        kind     = $kind
        move     = ConvertTo-CrossBool (Get-CrossProp $R 'move') $false
        shoot    = ConvertTo-CrossBool (Get-CrossProp $R 'shoot') $false
        aim      = ConvertTo-CrossBool (Get-CrossProp $R 'aim') $false
        hold     = ConvertTo-CrossBool (Get-CrossProp $R 'hold') $true
        shrink   = ConvertTo-CrossBool (Get-CrossProp $R 'shrink') $false
        what     = Limit-Int (Get-CrossProp $R 'what' 0) 0 2 0
        strength = Limit-Int (Get-CrossProp $R 'strength' 50) 0 100 50
        speed    = Limit-Int (Get-CrossProp $R 'speed' 60) 0 100 60
        ease     = Limit-Int (Get-CrossProp $R 'ease' 1) 0 2 1
    }
}

function New-CrossConfig($C = $null) {
    $layers = New-Object System.Collections.ArrayList
    $legacy = $false
    if (Test-CrossProp $C 'layers') {
        foreach ($l in @(Get-CrossProp $C 'layers' @())) {
            if ($layers.Count -ge $script:CrossMaxLayers) { break }
            $v = New-CrossLayerConfig $l
            if ($v) { [void]$layers.Add($v) }
        }
    } elseif ($null -ne $C -and -not (Test-CrossProp $C 'mode') -and -not (Test-CrossProp $C 'classic') -and @(@('shape', 'arm', 'thick', 'ring', 'image', 'imgScale') | Where-Object { Test-CrossProp $C $_ }).Count -gt 0) {
        $legacy = $true
    } else {
        [void]$layers.Add((New-CrossLayerConfig @{ type = 'lines'; name = 'Crosshair 1'; length = 6; thickness = 2; gap = 4; outline = @{ enabled = $true } }))   # i18n-ok
    }
    if ($legacy) {
        $classic = New-CrossClassic $C
        foreach ($v in @(Convert-ClassicToLayers $classic)) { [void]$layers.Add($v) }
        $img = New-CrossImageConfig @{ path = (Get-CrossProp $C 'image' ''); scale = (Get-CrossProp $C 'imgScale' 100) }
        $mode = if ((Limit-Int (Get-CrossProp $C 'shape' 0) 0 5 0) -eq 5 -and $img.path) { 'image' } else { 'classic' }
        $zone = Limit-Int (Get-CrossProp $C 'padDead' 7) 0 100 7
    } else {
        $classic = New-CrossClassic (Get-CrossProp $C 'classic')
        $img = New-CrossImageConfig (Get-CrossProp $C 'image')
        $mode = ([string](Get-CrossProp $C 'mode' 'draw')).Trim().ToLower()
        if ($script:CrossModes -notcontains $mode) { $mode = 'draw' }
        $zone = Limit-Int (Get-CrossProp $C 'padTweakZone' 7) 0 100 7
    }
    [pscustomobject][ordered]@{
        version      = 2
        mode         = $mode
        layers       = @($layers)
        classic      = $classic
        image        = $img
        react        = New-CrossReact (Get-CrossProp $C 'react')
        pad          = ConvertTo-CrossBool (Get-CrossProp $C 'pad') $false
        padRange     = Limit-Int (Get-CrossProp $C 'padRange' 40) 5 150 40
        padSmooth    = Limit-Int (Get-CrossProp $C 'padSmooth' 50) 0 100 50
        padFluid     = [bool](Get-CrossProp $C 'padFluid' $true)
        padTweakZone = $zone
        padTweakSens = Limit-Int (Get-CrossProp $C 'padTweakSens' 8) 1 30 8
        padMax       = Limit-Int (Get-CrossProp $C 'padMax' 8) 0 200 8
        padZone      = Limit-Int (Get-CrossProp $C 'padZone' 33) 5 100 33
        padInner     = Limit-Int (Get-CrossProp $C 'padInner' 3) 0 30 3
        padPast      = Limit-Int (Get-CrossProp $C 'padPast' 0) 0 1 0
        padAim       = Limit-Int (Get-CrossProp $C 'padAim' 0) 0 1 0
        padSource    = Limit-Int (Get-CrossProp $C 'padSource' 0) 0 2 0
        padMaxPct    = Limit-Int (Get-CrossProp $C 'padMaxPct' 0) 0 2000 0
        padCalScale  = Limit-Int (Get-CrossProp $C 'padCalScale' 0) 0 2000 0
    }
}

# --- Crosshair share code: "XHAIR1:<base64 json>" (Draw and Classic modes; local image paths are never shared) ---
function Export-CrossCode($Cross) {
    $c = New-CrossConfig $Cross
    $o = [ordered]@{ mode = $c.mode }
    if ($c.mode -eq 'classic') { $o.classic = $c.classic }
    else { $o.mode = 'draw'; $o.layers = @($c.layers | Where-Object { $_.type -ne 'image' }) }
    if ($c.react.kind -ne 'none') { $o.react = $c.react }
    'XHAIR1:' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject ([pscustomobject]$o) -Compress -Depth 8)))
}
# Returns a validated cross config (only mode + its data are meaningful), or $null.
function Import-CrossCode([string]$Code) {
    try {
        $t = ([string]$Code).Trim()
        if ($t -notmatch '^XHAIR1:([A-Za-z0-9+/=]{8,40000})$') { return $null }
        $o = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Matches[1])) | ConvertFrom-Json
        $mode = [string](Get-CrossProp $o 'mode' '')
        if (@('draw', 'classic') -notcontains $mode) { return $null }
        $c = New-CrossConfig ([pscustomobject]@{ mode = $mode; layers = @(Get-CrossProp $o 'layers' @()); classic = (Get-CrossProp $o 'classic'); react = (Get-CrossProp $o 'react') })
        $c.layers = @($c.layers | Where-Object { $_.type -ne 'image' })
        if ($mode -eq 'draw' -and @($c.layers).Count -eq 0) { return $null }
        return $c
    } catch { return $null }
}

function New-Profile {
    param(
        [string]$Name = 'Sans nom', [string]$Res = '',   # i18n-ok: stored preset name
        $Bri = 0, $Con = 100, $Gam = 100,
        $Gq = 3, $G3d = 100, $Gfps = 0, $Gvs = $false, [string]$Rend = '',
        [bool]$MScreen = $true, $MStretch = $null, $MColors = $null, [bool]$MGfx = $true, [bool]$MCross = $false, $Cross = $null,
        [bool]$MOver = $false, $Over = $null, $MBlur = 'keep',
        $Hz = 0, [string]$Mon = '', [string]$MonName = '',
        $GView = $null, $GShadow = $null, $GAA = $null, $GTex = $null, $GFx = $null, $GPost = $null, $GFoliage = $null, $WMode = 'keep',
        $MBoost = $false, [string]$GameId = '', $StretchMode = 'fill', $Vib = 0, $GfxParts = $null, $ColParts = $null
    )
    # preset model: Screen (mStretch) + Colours (mColors) + Game graphics (mGfx), each with its include switch, plus a PC boost
    # row (mBoost = Activate also turns on the recommended Boost tweaks). game = the game the preset was made for ('' = any).
    $gid = ([string]$GameId).Trim().ToLowerInvariant()
    if ($gid -and $gid -ne 'fortnite' -and $gid -cnotmatch '^exe:[^A-Z]{1,64}$' -and -not ((Test-Path Function:\Get-CatalogGame) -and (Get-CatalogGame $gid))) { $gid = '' }
    $q = Limit-Int $Gq 0 3 3
    $mn = ([string]$Mon).Trim().ToUpper()
    if ($mn -notmatch '^\\\\\.\\DISPLAY\d{1,2}$') { $mn = '' }
    # the model name of that monitor (Windows renumbers \\.\DISPLAYn after a replug): plain text only, and only with a monitor
    $mnn = if ($mn) { (([string]$MonName) -replace '[\x00-\x1F\x7F]', '').Trim() } else { '' }
    if ($mnn.Length -gt 60) { $mnn = $mnn.Substring(0, 60).Trim() }
    $wm =([string]$WMode).Trim().ToLower()
    if ($script:WModeValues -notcontains $wm) { $wm = 'keep' }
    $n = (([string]$Name) -replace '[\x00-\x1F\x7F]', ' ').Trim()   # no tab / newline in a preset name
    if ($n.Length -gt 40) { $n = $n.Substring(0, 40).Trim() }
    if (-not $n) { $n = 'Sans nom' }   # i18n-ok
    $r = ([string]$Res).Trim().ToLower()
    if ($r -notmatch '^\d{3,5}x\d{3,5}$') { $r = '' }
    $rd = ([string]$Rend).Trim()
    if ($script:RendValues -notcontains $rd) { $rd = '' }
    [pscustomobject]@{
        name = $n; res = $r
        bri  = Limit-Int $Bri -30 30 0
        con  = Limit-Int $Con 50 200 100   # above 150 % bright areas clip; Windows may refuse a very strong ramp (the Activate result says so)
        gam  = Limit-Int $Gam 50 200 100
        vib  = $(if (($v = Limit-Int $Vib 0 100 0) -lt 50) { 0 } else { $v })   # NVIDIA digital vibrance 50..100 %, 0 = left as it is
        gq   = $q
        g3d  = Limit-Int $G3d 50 100 100
        gfps = Limit-Int $Gfps 0 1000 0
        gvs  = [bool]$Gvs
        rend = $rd
        mblur = $(if (@('keep', 'on', 'off') -contains ([string]$MBlur).Trim().ToLower()) { ([string]$MBlur).Trim().ToLower() } else { 'keep' })   # Fortnite motion blur: keep (untouched) | on | off
        mStretch = $(if ($null -ne $MStretch) { [bool]$MStretch } else { $MScreen })   # apply the stretched resolution
        mColors  = $(if ($null -ne $MColors) { [bool]$MColors } else { $MScreen })     # apply brightness / contrast / gamma
        mScreen = ($(if ($null -ne $MStretch) { [bool]$MStretch } else { $MScreen }) -or $(if ($null -ne $MColors) { [bool]$MColors } else { $MScreen }))   # derived: stretch OR colours
        mGfx = $MGfx; mCross = $MCross
        cross = New-CrossConfig $Cross
        mOver = $MOver   # overlays d'affichage des touches (src\core\Overlays.ps1)
        over = $(if (Test-Path Function:\New-OverlayConfig) { New-OverlayConfig $Over } else { $null })
        hz   = $(if ($null -eq $Hz -or [string]$Hz -eq '') { 0 } else { $h = Limit-Int $Hz 0 1000 0; if ($h -lt 24) { 0 } else { $h } })   # refresh rate with the resolution, 0 = normal rate
        mon  = $mn   # monitor the screen part applies to ("\\.\DISPLAY2"), '' = primary
        monName = $mnn   # that monitor's model name ("DELL U2720Q", '' = unknown): finds it again when Windows renumbers the screens
        # detailed Fortnite graphics (0..3); a missing value follows the overall quality
        gView   = $(if ($null -eq $GView) { $q } else { Limit-Int $GView 0 3 $q })
        gShadow = $(if ($null -eq $GShadow) { $q } else { Limit-Int $GShadow 0 3 $q })
        gAA     = $(if ($null -eq $GAA) { $q } else { Limit-Int $GAA 0 3 $q })
        gTex    = $(if ($null -eq $GTex) { $q } else { Limit-Int $GTex 0 3 $q })
        gFx     = $(if ($null -eq $GFx) { $q } else { Limit-Int $GFx 0 3 $q })
        gPost   = $(if ($null -eq $GPost) { $q } else { Limit-Int $GPost 0 3 $q })
        gFoliage = $(if ($null -eq $GFoliage) { $q } else { Limit-Int $GFoliage 0 3 $q })
        wmode   = $wm   # Fortnite window mode: keep | full | wfull (windowed fullscreen) | win
        mBoost  = (ConvertTo-FlagBool $MBoost $false)   # PC boost row: Activate turns the recommended Boost tweaks on, Back to normal off
        gfxParts = (ConvertTo-PartList $GfxParts $script:GfxPartIds)   # Fortnite graphics parts applied ($null = all)
        colParts = (ConvertTo-PartList $ColParts $script:ColPartIds)   # colour parts applied ($null = all)
        game    = $gid                                  # game id this preset belongs to ('' = every game)
        stretchMode = $(if (@('fill', 'bars') -ccontains ([string]$StretchMode).Trim().ToLower()) { ([string]$StretchMode).Trim().ToLower() } else { 'fill' })   # fill (stretched) | bars (black bars); per preset from WP3 on (was settings.stretch)
    }
}

# ---------- Preset parts (what Activate applies), WP3 ----------
# Every preset has one include switch per part: Screen (mStretch), Colours (mColors), Graphics (mGfx), PC boost (mBoost).
# mScreen stays the derived 'Screen OR Colours' flag the service reads.
$script:PresetPartFields = [ordered]@{ screen = 'mStretch'; colours = 'mColors'; graphics = 'mGfx'; boost = 'mBoost' }
function Get-PresetPart($P, [string]$Part) {
    $f = $script:PresetPartFields[([string]$Part).ToLowerInvariant()]
    if (-not $f -or $null -eq $P -or -not $P.PSObject.Properties[$f]) { return $false }
    return (ConvertTo-FlagBool $P.$f $false)
}
function Set-PresetPart($P, [string]$Part, [bool]$On) {
    $f = $script:PresetPartFields[([string]$Part).ToLowerInvariant()]
    if (-not $f -or $null -eq $P) { return $false }
    if ($P.PSObject.Properties[$f]) { $P.$f = $On } else { $P | Add-Member -NotePropertyName $f -NotePropertyValue $On -Force }
    if ($f -eq 'mStretch' -or $f -eq 'mColors') {
        $sc = [bool]((Get-PresetPart $P 'screen') -or (Get-PresetPart $P 'colours'))
        if ($P.PSObject.Properties['mScreen']) { $P.mScreen = $sc } else { $P | Add-Member -NotePropertyName mScreen -NotePropertyValue $sc -Force }
    }
    return $true
}
# Stretch to fill ($true) or black bars ($false) for a preset: its own stretchMode; $Default when it has none (very old object).
function Get-PresetStretch($P, [bool]$Default = $true) {
    if ($null -eq $P -or $P -is [string] -or $P -is [ValueType] -or -not $P.PSObject.Properties['stretchMode']) { return $Default }
    switch (([string]$P.stretchMode).Trim().ToLowerInvariant()) { 'fill' { return $true } 'bars' { return $false } }
    return $Default
}

# Detailed graphics: profile field -> Fortnite ScalabilityGroups key (sg.<Key>Quality). The other quality keys follow gq.
$script:GfxDetail = [ordered]@{ gView = 'ViewDistance'; gShadow = 'Shadow'; gAA = 'AntiAliasing'; gTex = 'Texture'; gFx = 'Effects'; gPost = 'PostProcess'; gFoliage = 'Foliage' }   # i18n-ok: Fortnite ini keys
# Sets the overall quality and every detailed value with it (the "Quality" quick-set).
function Set-ProfileQuality($P, [int]$Q) {
    $q = [Math]::Max(0, [Math]::Min(3, $Q))
    $P.gq = $q
    foreach ($k in $script:GfxDetail.Keys) { if ($P.PSObject.Properties[$k]) { $P.$k = $q } else { $P | Add-Member -NotePropertyName $k -NotePropertyValue $q -Force } }
}
# $true when a detailed value differs from the overall quality.
function Test-ProfileCustomQuality($P) {
    foreach ($k in $script:GfxDetail.Keys) { if ($P.PSObject.Properties[$k] -and [int]$P.$k -ne [int]$P.gq) { return $true } }
    return $false
}

# Rebuilds a clean profile from any object (JSON, a code received from a friend...).
# Seules les valeurs connues sont lues, et toutes sont bornees : rien d'autre n'est jamais execute.
# Tolerant boolean (old / hand-edited data): $true/$false, 1/0, 'true'/'false', 'yes'/'no'... anything else = $Default.
function ConvertTo-FlagBool($V, [bool]$Default) {
    if ($V -is [bool]) { return $V }
    if ($null -eq $V) { return $Default }
    if ($V -is [int] -or $V -is [long] -or $V -is [double]) { return ($V -ne 0) }
    switch -regex ([string]$V) { '^\s*(true|1|yes|on)\s*$' { return $true } '^\s*(false|0|no|off)\s*$' { return $false } }
    return $Default
}

function ConvertTo-Profile($Obj) {
    if ($null -eq $Obj) { return $null }
    if ($Obj -is [string] -or $Obj -is [ValueType]) { return $null }
    $res = $Obj.res; if ($res -isnot [string]) { $res = '' }   # migrated presets: res missing, null, a number, an array...
    $name = $Obj.name; if ($name -is [array]) { $name = @($name)[0] }
    New-Profile -Name $name -Res $res -Bri $Obj.bri -Con $Obj.con -Gam $Obj.gam -Vib $Obj.vib `
        -Gq $Obj.gq -G3d $Obj.g3d -Gfps $Obj.gfps -Gvs (ConvertTo-FlagBool $Obj.gvs $false) -Rend $(if ($Obj.rend -is [string]) { $Obj.rend } else { '' }) `
        -MScreen (ConvertTo-FlagBool $Obj.mScreen $true) `
        -MStretch $(if ($null -ne $Obj.mStretch) { ConvertTo-FlagBool $Obj.mStretch $true } else { $null }) `
        -MColors $(if ($null -ne $Obj.mColors) { ConvertTo-FlagBool $Obj.mColors $true } else { $null }) `
        -MGfx (ConvertTo-FlagBool $Obj.mGfx $true) `
        -MCross (ConvertTo-FlagBool $Obj.mCross $false) `
        -Cross $Obj.cross `
        -MOver ([bool]($Obj.mOver -is [bool] -and $Obj.mOver)) -Over $Obj.over `
        -MBlur $(if ($Obj.mblur -is [string]) { $Obj.mblur } elseif ($Obj.mblur -is [bool]) { if ($Obj.mblur) { 'on' } else { 'off' } } else { 'keep' }) `
        -Hz $(if ($Obj.hz -is [string] -or $Obj.hz -is [ValueType]) { $Obj.hz } else { 0 }) `
        -Mon $(if ($Obj.mon -is [string]) { $Obj.mon } else { '' }) `
        -MonName $(if ($Obj.monName -is [string]) { $Obj.monName } else { '' }) `
        -GView (Get-ScalarOrNull $Obj.gView) -GShadow (Get-ScalarOrNull $Obj.gShadow) -GAA (Get-ScalarOrNull $Obj.gAA) `
        -GTex (Get-ScalarOrNull $Obj.gTex) -GFx (Get-ScalarOrNull $Obj.gFx) -GPost (Get-ScalarOrNull $Obj.gPost) -GFoliage (Get-ScalarOrNull $Obj.gFoliage) `
        -WMode $(if ($Obj.wmode -is [string]) { $Obj.wmode } else { 'keep' }) `
        -MBoost $(if ($null -ne $Obj.mBoost) { ConvertTo-FlagBool $Obj.mBoost $false } else { $false }) `
        -GfxParts $Obj.gfxParts -ColParts $Obj.colParts `
        -GameId $(if ($Obj.game -is [string]) { $Obj.game } else { '' }) `
        -StretchMode $(if ($Obj.stretchMode -is [string]) { $Obj.stretchMode } else { 'fill' })
}
# A number / text value as is; anything else (missing, object, array, boolean) = $null.
function Get-ScalarOrNull($V) { if ($V -is [string] -or ($V -is [ValueType] -and $V -isnot [bool])) { return $V }; return $null }

function Get-DefaultProfile([string]$BestResolution = '') {
    # Windowed fullscreen: the game window fills the stretched screen exactly (Windowed leaves a strip of desktop)
    New-Profile -Name 'Tryhard' -Res $BestResolution -Bri 0 -Con 110 -Gam 110 -Gq 0 -G3d 100 -Gfps 0 -Gvs $false -Rend 'es31' -WMode 'wfull'
}

# --- Partage : un profil devient une ligne de texte "TRYHARD1:<base64>" ---
function Export-ProfileCode($Profile) {
    $json = ConvertTo-Json -InputObject $Profile -Compress -Depth 10
    'TRYHARD1:' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($json))
}

function Import-ProfileCode([string]$Code) {
    try {
        $c = $Code.Trim()
        if ($c -notmatch '^TRYHARD1:([A-Za-z0-9+/=]{8,60000})$') { return $null }
        $o = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Matches[1])) | ConvertFrom-Json
        return ConvertTo-Profile $o
    } catch { return $null }
}
