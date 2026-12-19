# Writes the brand images to assets\brand\ from the app's own mark (Th.DrawLogo in src\ui\Controls.cs):
# a slanted "F" on a rounded tile, drawn as vector paths. Text: bundled Inter SemiBold (the title bar font).
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File tools\Make-Brand.ps1
[CmdletBinding()]
param([string]$OutDir)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$root = Split-Path -Parent $PSScriptRoot
if (-not $OutDir) { $OutDir = Join-Path $root 'assets\brand' }
New-Item -ItemType Directory -Force $OutDir | Out-Null

$pfc = New-Object Drawing.Text.PrivateFontCollection
$pfc.AddFontFile((Join-Path $root 'assets\fonts\InterFC-SemiBold.ttf'))
$family = $pfc.Families[0]

# App colours (Th): Text, Bg, white accent, OnAccent.
$White = [Drawing.Color]::White
$Ink   = [Drawing.Color]::FromArgb(8, 8, 10)
$Light = [Drawing.Color]::FromArgb(246, 246, 250)
$Bg    = [Drawing.Color]::FromArgb(6, 6, 8)

function New-Canvas([int]$w, [int]$h) {
    $bmp = New-Object Drawing.Bitmap $w, $h, ([Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'; $g.PixelOffsetMode = 'HighQuality'
    return @{ Bmp = $bmp; G = $g }
}
function Save-Canvas($c, [string]$name) {
    $c.G.Dispose()
    $c.Bmp.Save((Join-Path $OutDir $name), [Drawing.Imaging.ImageFormat]::Png)
    $c.Bmp.Dispose()
}

# The mark, same geometry as Th.DrawLogo (22-unit grid, corner radius 6, shear -0.22 about y = 11).
function Draw-Mark($g, [single]$x, [single]$y, [single]$size, $tile, $glyph) {
    $k = $size / 22.0
    $d = [single](12 * $k)
    $p = New-Object Drawing.Drawing2D.GraphicsPath
    $p.AddArc($x, $y, $d, $d, 180, 90)
    $p.AddArc([single]($x + $size - $d), $y, $d, $d, 270, 90)
    $p.AddArc([single]($x + $size - $d), [single]($y + $size - $d), $d, $d, 0, 90)
    $p.AddArc($x, [single]($y + $size - $d), $d, $d, 90, 90)
    $p.CloseFigure()
    $b = New-Object Drawing.SolidBrush $tile; $g.FillPath($b, $p); $b.Dispose(); $p.Dispose()
    # the three bars of the F as one outline (no antialias seams between them)
    $pts = foreach ($v in @(@(7.6, 5), @(16.6, 5), @(16.6, 8), @(10.6, 8), @(10.6, 10.2), @(13.8, 10.2), @(13.8, 12.8), @(10.6, 12.8), @(10.6, 17.4), @(7.6, 17.4))) {
        New-Object Drawing.PointF ([single]($x + ($v[0] - 0.22 * ($v[1] - 11)) * $k)), ([single]($y + $v[1] * $k))
    }
    $b = New-Object Drawing.SolidBrush $glyph; $g.FillPolygon($b, [Drawing.PointF[]]$pts); $b.Dispose()
}

function New-TextPath([string]$text, [single]$em) {
    $p = New-Object Drawing.Drawing2D.GraphicsPath
    $p.AddString($text, $family, 0, $em, (New-Object Drawing.PointF 0, 0), [Drawing.StringFormat]::GenericTypographic)
    return $p
}

# Mark + "FastConfig". Capitals are centred on the tile (the "g" descender hangs below the baseline).
#   tile = mark side, cap = capital height, gap = tile edge to the F of the word, pad = transparent margin (all px)
function Write-Wordmark([string]$name, [single]$tile, [single]$cap, [single]$gap, [int]$pad, $tileColor, $glyphColor, $textColor) {
    $probe = New-TextPath 'F' 1000; $fb = $probe.GetBounds(); $probe.Dispose()
    $em = [single](1000 * $cap / $fb.Height)
    $word = New-TextPath 'FastConfig' $em
    $wb = $word.GetBounds()
    $one = New-TextPath 'F' $em; $ob = $one.GetBounds(); $one.Dispose()
    $baseline = [Math]::Round($pad + ($tile + $cap) / 2.0)
    $m = New-Object Drawing.Drawing2D.Matrix
    $m.Translate([single]($pad + $tile + $gap - $wb.X), [single]($baseline - $ob.Bottom))
    $word.Transform($m)
    $wb = $word.GetBounds()
    $w = [int][Math]::Ceiling($wb.Right + $pad)
    $h = [int]($tile + 2 * $pad)   # the descender ends inside the tile height
    $c = New-Canvas $w $h
    Draw-Mark $c.G $pad $pad $tile $tileColor $glyphColor
    $b = New-Object Drawing.SolidBrush $textColor; $c.G.FillPath($b, $word); $b.Dispose(); $word.Dispose()
    Save-Canvas $c $name
    "{0}  {1} x {2}" -f $name, $w, $h
}

# App icon: the white tile with the dark F, transparent around it.
$c = New-Canvas 1024 1024
Draw-Mark $c.G 32 32 960 $White $Ink
Save-Canvas $c 'fastconfig-icon-1024.png'

# Discord avatar: full-bleed dark square; the tile's corners stay well inside the inscribed circle.
$c = New-Canvas 1024 1024
$c.G.Clear($Bg)
Draw-Mark $c.G 232 232 560 $White $Ink
Save-Canvas $c 'fastconfig-discord-1024.png'

# Large wordmarks (about 2000 px wide).
Write-Wordmark 'fastconfig-wordmark-dark.png'  392 212 112 16 $White $Ink $Light
Write-Wordmark 'fastconfig-wordmark-light.png' 392 212 112 16 $Ink $White $Ink

# Title bar (dark): 22 px tile as drawn by the app, whole-pixel cap height and gap; 2x for high DPI.
Write-Wordmark 'wordmark-header.png'    22 11  8 0 $White $Ink $Light
Write-Wordmark 'wordmark-header@2x.png' 44 22 16 0 $White $Ink $Light
