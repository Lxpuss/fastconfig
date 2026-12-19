# Crosshair renderer checks, run in a separate STA process by tests\CrossTests.ps1 (full C# compile, like the app).
# Prints one line per check: "ok <name>" or "FAIL <name>".
param($Root, $Work)
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'   # English UI text in this test process (docs\I18N-PLAN.md)
$loader = [IO.File]::ReadAllText((Join-Path $Root 'src\native\Loader.ps1'))
$files = @([regex]::Matches($loader, "'(src\\[\w\\]+\.cs)'") | ForEach-Object { Join-Path $Root $_.Groups[1].Value })
Add-Type -Path $files -ReferencedAssemblies 'System.Windows.Forms', 'System.Drawing' -ErrorAction Stop
$script:Root = $Root; . (Join-Path $Root 'src\core\Paths.ps1')   # Tx

function Out-Check([string]$Name, $Cond) { if ($Cond) { "ok $Name" } else { "FAIL $Name" } }

# Renders the overlay frame for one screen and returns the crosshair's bounding box in SCREEN coordinates.
function Get-Frame($Doc, [Drawing.Rectangle]$Scr, [int]$Ox = 0, [int]$Oy = 0) {
    $pos = New-Object Drawing.Point
    $b = [CrossOverlay]::Frame($Doc, $Scr, $Ox, $Oy, [ref]$pos)
    try { $a = [CrossDiag]::Analyze($b) } finally { $b.Dispose() }
    if ($a -eq 'empty') { return $null }
    $v = $a -split ','
    [pscustomobject]@{
        X0 = [int]$v[0] + $pos.X; Y0 = [int]$v[1] + $pos.Y; X1 = [int]$v[2] + $pos.X; Y1 = [int]$v[3] + $pos.Y
        SymH = $v[4] -eq '1'; SymV = $v[5] -eq '1'; Crisp = $v[6] -eq '1'
    }
}
# Centre of the drawn box (continuous coordinates; pixel i covers [i, i+1)).
function Get-Mid($f) { [pscustomobject]@{ X = ($f.X0 + $f.X1 + 1) / 2.0; Y = ($f.Y0 + $f.Y1 + 1) / 2.0 } }

function New-Lines([int]$Len, [int]$Th, [int]$Gap, [bool]$Outline, [bool]$Dot = $false) {
    $l = New-Object CrossLayer; $l.Type = 'lines'; $l.Length = $Len; $l.Thickness = $Th; $l.Gap = $Gap; $l.OutlineOn = $Outline
    $l.DotOn = $Dot; $l.DotSize = $Th
    $d = New-Object CrossDoc; $d.Layers.Add($l); return $d
}

$screens = @(
    @{ n = '1920x1080'; r = (New-Object Drawing.Rectangle 0, 0, 1920, 1080) }
    @{ n = '2560x1440'; r = (New-Object Drawing.Rectangle 0, 0, 2560, 1440) }
    @{ n = '1366x768'; r = (New-Object Drawing.Rectangle 0, 0, 1366, 768) }
    @{ n = '1440x1080 stretched'; r = (New-Object Drawing.Rectangle 0, 0, 1440, 1080) }
    @{ n = 'odd 1365x767'; r = (New-Object Drawing.Rectangle 0, 0, 1365, 767) }
    @{ n = 'second monitor at 1920,-120'; r = (New-Object Drawing.Rectangle 1920, -120, 2560, 1440) }
    @{ n = 'odd at -1279,0'; r = (New-Object Drawing.Rectangle -1279, 0, 1279, 1023) }
)

# 1) Lines crosshair: every thickness / gap / outline, every screen. Must be mirror-symmetric, crisp, and centred:
#    exact screen centre when the parity of the thickness matches the parity of the screen, otherwise on the
#    pixel just right/below the centre line (0.5 px), which is the closest a whole-pixel line can be.
$bad = New-Object Collections.ArrayList
$count = 0
foreach ($s in $screens) {
    $r = $s.r; $scx = $r.X + $r.Width / 2.0; $scy = $r.Y + $r.Height / 2.0
    foreach ($th in 1..4) { foreach ($gap in 0..3) { foreach ($ol in $false, $true) {
        $f = Get-Frame (New-Lines 8 $th $gap $ol) $r
        $count++
        if (-not $f) { [void]$bad.Add("$($s.n) t$th g$gap o$ol empty"); continue }
        $m = Get-Mid $f
        $tolX = if (($th % 2) -eq ($r.Width % 2)) { 0 } else { 0.5 }
        $tolY = if (($th % 2) -eq ($r.Height % 2)) { 0 } else { 0.5 }
        $dx = $m.X - $scx; $dy = $m.Y - $scy
        $okc = ([Math]::Abs($dx) -le $tolX) -and ([Math]::Abs($dy) -le $tolY) -and ($dx -ge 0) -and ($dy -ge 0)
        if (-not ($f.SymH -and $f.SymV -and $f.Crisp -and $okc)) { [void]$bad.Add("$($s.n) t$th g$gap o$ol sym=$($f.SymH)/$($f.SymV) crisp=$($f.Crisp) d=$dx,$dy") }
    } } }
}
Out-Check "overlay lines: $count frames symmetric, crisp, centred$(if ($bad.Count) { ' -> ' + (($bad | Select-Object -First 3) -join ' | ') })" ($bad.Count -eq 0)

# exact centre: even thickness on even screens, odd thickness on odd screens -> zero offset
$f = Get-Frame (New-Lines 10 2 4 $true) (New-Object Drawing.Rectangle 0, 0, 1920, 1080); $m = Get-Mid $f
Out-Check "even thickness on 1920x1080: box centre = (960,540) ($($m.X),$($m.Y))" ($m.X -eq 960 -and $m.Y -eq 540)
$f = Get-Frame (New-Lines 10 3 4 $false) (New-Object Drawing.Rectangle 0, 0, 1365, 767); $m = Get-Mid $f
Out-Check "odd thickness on 1365x767: box centre = (682.5,383.5) ($($m.X),$($m.Y))" ($m.X -eq 682.5 -and $m.Y -eq 383.5)
$f = Get-Frame (New-Lines 10 2 0 $false) (New-Object Drawing.Rectangle 0, 0, 1440, 1080)
Out-Check "1440x1080 stretched: gap 0 cross spans 710..729 x 530..549 ($($f.X0)..$($f.X1))" ($f.X0 -eq 710 -and $f.X1 -eq 729 -and $f.Y0 -eq 530 -and $f.Y1 -eq 549)

# 2) Other layer types and modes
$dot = New-Object CrossLayer; $dot.Type = 'dot'; $dot.Style = 'rect'; $dot.Size = 4; $dot.OutlineOn = $true
$d = New-Object CrossDoc; $d.Layers.Add($dot)
$f = Get-Frame $d (New-Object Drawing.Rectangle 0, 0, 1920, 1080); $m = Get-Mid $f
Out-Check "square dot 4 px + outline: 6x6 centred, crisp ($($f.X0),$($f.Y0))" ($f.X0 -eq 957 -and $f.X1 -eq 962 -and $f.SymH -and $f.SymV -and $f.Crisp)
$rd = New-Object CrossLayer; $rd.Type = 'dot'; $rd.Style = 'round'; $rd.Size = 6
$d = New-Object CrossDoc; $d.Layers.Add($rd)
$f = Get-Frame $d (New-Object Drawing.Rectangle 0, 0, 1920, 1080); $m = Get-Mid $f
Out-Check "round dot: symmetric and centred ($($m.X),$($m.Y))" ($f.SymH -and $f.SymV -and $m.X -eq 960 -and $m.Y -eq 540)
$rc = New-Object CrossLayer; $rc.Type = 'rect'; $rc.Width = 12; $rc.Height = 8; $rc.Thickness = 2
$d = New-Object CrossDoc; $d.Layers.Add($rc)
$f = Get-Frame $d (New-Object Drawing.Rectangle 0, 0, 1920, 1080)
Out-Check "rectangle 12x8: exact pixels 954..965 x 536..543, crisp ($($f.X0)..$($f.X1), $($f.Y0)..$($f.Y1))" ($f.X0 -eq 954 -and $f.X1 -eq 965 -and $f.Y0 -eq 536 -and $f.Y1 -eq 543 -and $f.Crisp)
$ci = New-Object CrossLayer; $ci.Type = 'circle'; $ci.Width = 20; $ci.Height = 20; $ci.Thickness = 2
$d = New-Object CrossDoc; $d.Layers.Add($ci)
$f = Get-Frame $d (New-Object Drawing.Rectangle 0, 0, 1920, 1080); $m = Get-Mid $f
Out-Check "circle: symmetric and centred ($($m.X),$($m.Y))" ($f.SymH -and $f.SymV -and $m.X -eq 960 -and $m.Y -eq 540)

$bad = New-Object Collections.ArrayList
for ($i = 0; $i -lt [ClassicPresets]::Names.Length; $i++) {
    $d = New-Object CrossDoc; $d.Mode = 1; [ClassicPresets]::Apply($d, $i)
    foreach ($s in $screens) {
        $f = Get-Frame $d $s.r; $m = Get-Mid $f
        $dx = $m.X - ($s.r.X + $s.r.Width / 2.0); $dy = $m.Y - ($s.r.Y + $s.r.Height / 2.0)
        if (-not ($f.SymH -and $f.SymV -and [Math]::Abs($dx) -le 0.5 -and [Math]::Abs($dy) -le 0.5)) { [void]$bad.Add("$([ClassicPresets]::Names[$i]) $($s.n) d=$dx,$dy sym=$($f.SymH)/$($f.SymV)") }
    }
}
Out-Check "classic presets ($([ClassicPresets]::Names.Length)): symmetric and centred on every screen$(if ($bad.Count) { ' -> ' + (($bad | Select-Object -First 3) -join ' | ') })" ($bad.Count -eq 0)

# image mode: a 9x9 picture (odd) on an odd screen is exactly centred; 10x10 on an even screen too
foreach ($case in @(@{ s = 9; r = (New-Object Drawing.Rectangle 0, 0, 1365, 767) }, @{ s = 10; r = (New-Object Drawing.Rectangle 0, 0, 1920, 1080) })) {
    $png = Join-Path $Work "img$($case.s).png"
    $bm = New-Object Drawing.Bitmap $case.s, $case.s
    for ($x = 0; $x -lt $case.s; $x++) { for ($y = 0; $y -lt $case.s; $y++) { $bm.SetPixel($x, $y, [Drawing.Color]::Red) } }
    $bm.Save($png, [Drawing.Imaging.ImageFormat]::Png); $bm.Dispose()
    $d = New-Object CrossDoc; $d.Mode = 2; $d.IPath = $png
    $f = Get-Frame $d $case.r; $m = Get-Mid $f
    $w = $f.X1 - $f.X0 + 1
    Out-Check "image mode $($case.s)px on $($case.r.Width)x$($case.r.Height): exact centre, crisp ($($m.X),$($m.Y) w$w)" ($w -eq $case.s -and $m.X -eq ($case.r.Width / 2.0) -and $m.Y -eq ($case.r.Height / 2.0) -and $f.Crisp)
}

# 3) Stick offset moves the whole crosshair by exactly N px
$d = New-Lines 8 2 3 $true; $d.Pad = $true; $d.PadRange = 40
$r = New-Object Drawing.Rectangle 0, 0, 1920, 1080
$f0 = Get-Frame $d $r; $f1 = Get-Frame $d $r 17 -9; $f2 = Get-Frame $d $r -40 40
Out-Check "stick offset (17,-9) shifts by exactly 17,-9" ($f1.X0 - $f0.X0 -eq 17 -and $f1.Y0 - $f0.Y0 -eq -9 -and $f1.X1 - $f0.X1 -eq 17 -and $f1.SymH -and $f1.SymV)
Out-Check "stick offset at full range stays inside the frame" ($f2 -and $f2.X0 - $f0.X0 -eq -40 -and $f2.Y1 - $f0.Y1 -eq 40)

# 4) layer opacity / hidden layer
$d = New-Lines 8 2 3 $false; $d.Layers[0].Opacity = 50
$b = [CrossRender]::Render($d, 64, 64, 32, 32); $px = $b.GetPixel(32, 22); $b.Dispose()
Out-Check "layer opacity 50 % -> alpha about 128 ($($px.A))" ([Math]::Abs($px.A - 128) -le 2)
$d.Layers[0].Visible = $false
$b = [CrossRender]::Render($d, 64, 64, 32, 32); $a = [CrossDiag]::Analyze($b); $b.Dispose()
Out-Check 'hidden layer draws nothing' ($a -eq 'empty')

# 5) The overlay window styles (no Show: never put anything on the real screen)
$o = New-Object CrossOverlay
$cp = $o.GetType().GetProperty('CreateParams', [Reflection.BindingFlags]'NonPublic,Instance').GetValue($o, $null)
$ex = $cp.ExStyle
Out-Check ('overlay window: layered, transparent, topmost, no-activate, tool window (0x{0:X})' -f $ex) ((($ex -band 0x80000) -ne 0) -and (($ex -band 0x20) -ne 0) -and (($ex -band 0x8) -ne 0) -and (($ex -band 0x08000000) -ne 0) -and (($ex -band 0x80) -ne 0))
$o.Dispose()

# 6) PadMath
function Get-Pad($x, $y, $r, $z, $s) { $p = [PadMath]::Offset($x, $y, $r, $z, $s); return $p }
$p = Get-Pad 0.05 0 40 7 8; Out-Check 'pad: inside the tweak zone -> 0' ($p.X -eq 0 -and $p.Y -eq 0)
$p = Get-Pad 1 0 40 7 8; Out-Check "pad: full right, sens 0.8 -> 32 px ($($p.X))" ([Math]::Abs($p.X - 32) -lt 0.01 -and $p.Y -eq 0)
$p = Get-Pad 1 0 40 7 10; Out-Check "pad: full right, sens 1.0 -> exactly range ($($p.X))" ([Math]::Abs($p.X - 40) -lt 0.01)
$p = Get-Pad 0.6 0 40 7 30; Out-Check "pad: sens 3.0 is capped at range, never overshoots ($($p.X))" ($p.X -le 40.0001 -and $p.X -gt 39.9)
$p = Get-Pad 1 1 40 0 10; $mag = [Math]::Sqrt($p.X * $p.X + $p.Y * $p.Y)
Out-Check "pad: diagonal magnitude clamped to range ($mag)" ([Math]::Abs($mag - 40) -lt 0.01)
$p = Get-Pad 0 1 40 0 10; Out-Check "pad: stick up -> crosshair up (y = $($p.Y))" ($p.Y -lt -39.9)
$p = Get-Pad 1 0 40 100 10; Out-Check 'pad: zone 100 % -> no movement' ($p.X -eq 0)
$p = Get-Pad 0.535 0 40 7 10; Out-Check "pad: half way out of the zone -> half range ($($p.X))" ([Math]::Abs($p.X - 20) -lt 0.01)

# 7) Profile model <-> CrossDoc (the studio) round trip, through src\app\CrosshairPage.ps1
. (Join-Path $Root 'src\core\Profile.ps1')
function ConvertTo-Color([string]$Hex) { try { return [Drawing.ColorTranslator]::FromHtml($Hex) } catch { return [Drawing.Color]::FromArgb(0, 255, 120) } }
function ConvertFrom-Color([Drawing.Color]$C) { '#{0:X2}{1:X2}{2:X2}' -f $C.R, $C.G, $C.B }
. (Join-Path $Root 'src\app\CrosshairPage.ps1')
$src = New-CrossConfig ([pscustomobject]@{ mode = 'classic'; pad = $true; padRange = 55; padTweakZone = 12; padTweakSens = 15
    classic = @{ shape = 4; arm = 9; thick = 3; gap = 1; dot = 2; ring = 10; opacity = 80; outline = $false; color = '#FF00AA' }
    image = @{ path = 'C:\pics\x.png'; scale = 150; opacity = 60 }
    layers = @(
        @{ type = 'lines'; name = 'L'; x = 3; y = -2; rotation = 90; scale = 150; color = '#123456'; opacity = 70; style = 'round'; length = 11; thickness = 3; gap = 2; arms = @{ top = $false; right = $true; bottom = $true; left = $false }; dot = @{ enabled = $true; size = 5 }; outline = @{ enabled = $true; width = 2; color = '#FFFFFF' } }
        @{ type = 'dot'; style = 'rect'; size = 7; visible = $false }
        @{ type = 'triangle'; width = 30; height = 20; thickness = 4; filled = $true }
        @{ type = 'image'; path = 'C:\pics\y.png' }
        @{ type = 'line'; length = 30; thickness = 3; style = 'round'; copies = 2 }
        @{ type = 'arc'; width = 22; height = 20; start = 30; sweep = 120; copies = 4 }
        @{ type = 'chevron'; width = 16; height = 8; thickness = 3 }
        @{ type = 'text'; text = 'Hi'; size = 14; bold = $false }) 
    react = @{ kind = 'custom'; move = $true; aim = $true; hold = $false; shrink = $true; what = 2; strength = 80; speed = 30; ease = 2 }; padSmooth = 20 })
$doc = ConvertTo-CrossDoc $src
$back = ConvertFrom-CrossDoc $doc
$a = ConvertTo-Json $src -Depth 10 -Compress; $b = ConvertTo-Json $back -Depth 10 -Compress
Out-Check 'profile -> studio -> profile keeps every field' ($a -eq $b)
Out-Check 'studio doc: classic mode, pad settings, 8 layers, reaction' ($doc.Mode -eq 1 -and $doc.Pad -and $doc.PadRange -eq 55 -and $doc.PadTweakZone -eq 12 -and $doc.PadTweakSens -eq 15 -and $doc.PadSmooth -eq 20 -and $doc.Layers.Count -eq 8 -and -not $doc.Layers[1].Visible -and $doc.RKind -eq 'custom' -and $doc.RShrink -and $doc.RWhat -eq 2 -and $doc.Layers[5].Copies -eq 4 -and $doc.Layers[7].Text -eq 'Hi')

# 8) Draw presets (CrossTemplates): every one symmetric and centred, colour kept
$bad = New-Object Collections.ArrayList
foreach ($n in [CrossTemplates]::Names) {
    $d = New-Object CrossDoc; $d.Mode = 0
    foreach ($l in [CrossTemplates]::Build($n, [Drawing.Color]::FromArgb(255, 60, 60))) { $d.Layers.Add($l) }
    if (@($d.Layers | Where-Object { $_.Color.ToArgb() -ne [Drawing.Color]::FromArgb(255, 60, 60).ToArgb() }).Count) { [void]$bad.Add("$n colour") }
    foreach ($s in $screens) {
        $f = Get-Frame $d $s.r; if (-not $f) { [void]$bad.Add("$n empty"); continue }
        $m = Get-Mid $f; $dx = $m.X - ($s.r.X + $s.r.Width / 2.0); $dy = $m.Y - ($s.r.Y + $s.r.Height / 2.0)
        $offY = @('T-shape', 'Chevron') -contains $n   # sits under the centre on purpose
        $noSymV = $offY
        $symOk = $f.SymH -and ($f.SymV -or $noSymV)
        if (-not ($symOk -and [Math]::Abs($dx) -le 0.5 -and ($offY -or [Math]::Abs($dy) -le 0.5))) { [void]$bad.Add("$n $($s.n) d=$dx,$dy") }
    }
}
Out-Check "draw presets ($([CrossTemplates]::Names.Length)): centred, symmetric, keep the colour$(if ($bad.Count) { ' -> ' + (($bad | Select-Object -First 3) -join ' | ') })" ($bad.Count -eq 0)
Out-Check 'old preset names still build (Gap cross, Cross + dot)' ([CrossTemplates]::Build('Gap cross').Count -gt 0 -and [CrossTemplates]::Build('Cross + dot').Count -gt 0)

# 9) Version 2 layers: line, arc, chevron, text, copies around the centre
$scr = New-Object Drawing.Rectangle 0, 0, 1920, 1080
function New-Doc1($L) { $d = New-Object CrossDoc; $d.Layers.Add($L); return $d }
$ln = New-Object CrossLayer; $ln.Type = 'line'; $ln.Length = 20; $ln.Thickness = 2; $ln.Rotation = 90
$f = Get-Frame (New-Doc1 $ln) $scr
Out-Check "line rotated 90: vertical 2 x 20, centred, crisp ($($f.X0)..$($f.X1) x $($f.Y0)..$($f.Y1))" ($f.X1 - $f.X0 -eq 1 -and $f.Y1 - $f.Y0 -eq 19 -and $f.X0 -eq 959 -and $f.Y0 -eq 530 -and $f.Crisp)
$ln.Rotation = 0; $ln.Y = 10; $ln.Copies = 4
$f = Get-Frame (New-Doc1 $ln) $scr
Out-Check "line x4 around the centre = a symmetric square frame ($($f.X0)..$($f.X1))" ($f -and $f.SymH -and $f.SymV -and ($f.X1 - $f.X0) -eq ($f.Y1 - $f.Y0))
$ar = New-Object CrossLayer; $ar.Type = 'arc'; $ar.Width = 24; $ar.Height = 24; $ar.Thickness = 2; $ar.Start = -120; $ar.Sweep = 60; $ar.Copies = 4
$f = Get-Frame (New-Doc1 $ar) $scr
Out-Check 'arc x4: symmetric and centred' ($f -and $f.SymH -and $f.SymV -and (Get-Mid $f).X -eq 960 -and (Get-Mid $f).Y -eq 540)
$cv = New-Object CrossLayer; $cv.Type = 'chevron'; $cv.Width = 14; $cv.Height = 7; $cv.Thickness = 2
$f = Get-Frame (New-Doc1 $cv) $scr
Out-Check "chevron: mirror-symmetric left / right ($($f.X0)..$($f.X1))" ($f -and $f.SymH -and (Get-Mid $f).X -eq 960)
$tx = New-Object CrossLayer; $tx.Type = 'text'; $tx.Text = 'GG'; $tx.Size = 14; $tx.OutlineOn = $true
$f = Get-Frame (New-Doc1 $tx) $scr
Out-Check "text layer draws (anti-aliased, around the centre) ($($f.X0)..$($f.X1))" ($f -and $f.X1 - $f.X0 -gt 8 -and [Math]::Abs((Get-Mid $f).X - 960) -le 2)
$cl = New-Object CrossLayer; $cl.Copies = 3; $cl.Clamp(); $tl = New-Object CrossLayer; $tl.Type = 'text'; $tl.Text = "`t "; $tl.Clamp()
$d3 = New-Doc1 $ln; $d3.Layers[0].Copies = 3
Out-Check 'copies expand into separate shapes when drawn; text never empty' (@($d3.Active()).Count -eq 3 -and $tl.Text -eq 'GG')

# 10) Reactive behaviour: the list, the factor, growth and return, the overlay driver (overlay never shown)
$d = New-Lines 8 2 4 $true
[CrossReact]::ApplyKind($d, 'both')
Out-Check 'kind "Grows on both" = move + shoot, held' ($d.RMove -and $d.RShoot -and -not $d.RAim -and $d.RHold -and -not $d.RShrink -and [CrossReact]::KindOf($d) -eq 'both')
$d.RAim = $true; Out-Check 'other triggers -> custom' ([CrossReact]::KindOf($d) -eq 'custom')
[CrossReact]::ApplyKind($d, 'aim'); Out-Check 'kind "Shrinks when aiming" = aim + shrink' ($d.RAim -and $d.RShrink -and -not $d.RMove)
[CrossReact]::ApplyKind($d, 'move'); $d.RWhat = 0; $d.RStrength = 50
$g1 = [CrossReact]::Apply($d, 1.0); $g0 = [CrossReact]::Apply($d, 0)
Out-Check "full reaction widens the gap, same thickness ($($d.Layers[0].Gap) -> $($g1.Layers[0].Gap))" ($g1.Layers[0].Gap -gt $d.Layers[0].Gap -and $g1.Layers[0].Thickness -eq $d.Layers[0].Thickness -and $g0.Layers[0].Gap -eq $d.Layers[0].Gap)
$f1 = Get-Frame $g1 $scr; Out-Check 'grown crosshair still symmetric and crisp' ($f1.SymH -and $f1.SymV -and $f1.Crisp)
$d.RWhat = 1; $s1 = [CrossReact]::Apply($d, 1.0)
Out-Check 'size mode scales the whole crosshair' ($s1.Extent() -gt $d.Extent() -and $s1.Layers[0].Scale -gt 100 -and $s1.Layers[0].Thickness -eq $d.Layers[0].Thickness)
$rx = New-Object CrossReactor
for ($i = 0; $i -lt 40; $i++) { [void]$rx.Step($d, $true, $false, $false, 16) }
$up = $rx.Level
for ($i = 0; $i -lt 120; $i++) { [void]$rx.Step($d, $false, $false, $false, 16) }
Out-Check "reactor rises while moving ($([Math]::Round($up, 2))) and comes back to 0 ($($rx.Level))" ($up -gt 0.9 -and $rx.Level -eq 0)
[CrossReact]::ApplyKind($d, 'hit'); $rx.Reset()
[void]$rx.Step($d, $false, $true, $false, 16); [void]$rx.Step($d, $false, $true, $false, 16); $p1 = $rx.Level
for ($i = 0; $i -lt 60; $i++) { [void]$rx.Step($d, $false, $true, $false, 16) }
Out-Check "pulse: a kick per press, gone while the button stays down ($([Math]::Round($p1, 2)) -> $($rx.Level))" ($p1 -gt 0 -and $rx.Level -eq 0)
$ov = New-Object CrossOverlay; $live = New-Object CrossLive($ov)
$live.ManualInput = $true; $live.InMove = $true; [CrossReact]::ApplyKind($d, 'move'); $live.SetDoc($d)
Out-Check 'overlay driver: hidden overlay -> no timer, nothing drawn (no idle cost)' (-not $live.Running -and $live.Renders -eq 0)
$live.Dispose(); $ov.Dispose()
$none = New-Lines 8 2 4 $false
Out-Check 'no reaction and no GIF -> nothing animates' (-not [CrossReact]::On($none) -and -not [CrossReact]::Animated($none))

# 11) Pictures: animated GIF frames, safe decode, caps
function New-Gif2([string]$Path) {
    $b = New-Object Collections.Generic.List[byte]
    $b.AddRange([Text.Encoding]::ASCII.GetBytes('GIF89a')); $b.AddRange([byte[]](1, 0, 1, 0, 0x80, 0, 0, 255, 0, 0, 0, 0, 255))
    foreach ($px in 0x44, 0x4C) { $b.AddRange([byte[]](0x21, 0xF9, 4, 0, 10, 0, 0, 0, 0x2C, 0, 0, 0, 0, 1, 0, 1, 0, 0, 2, 2, $px, 1, 0)) }
    $b.Add(0x3B); [IO.File]::WriteAllBytes($Path, $b.ToArray())
}
$gif = Join-Path $Work 'anim.gif'; New-Gif2 $gif
[CrossImages]::Clock = 0
Out-Check "animated GIF: 2 frames kept ($([CrossImages]::FrameCount($gif)))" ([CrossImages]::FrameCount($gif) -eq 2 -and [CrossImages]::IsAnimated($gif))
$c0 = [CrossImages]::Get($gif).GetPixel(0, 0); [CrossImages]::Clock = 150; $c1 = [CrossImages]::Get($gif).GetPixel(0, 0); [CrossImages]::Clock = -1
Out-Check "GIF plays on the clock (frame 1 red, frame 2 blue)" ($c0.R -eq 255 -and $c1.B -eq 255)
$gd = New-Object CrossDoc; $il = New-Object CrossLayer; $il.Type = 'image'; $il.Path = $gif; $gd.Layers.Add($il)
Out-Check 'a GIF layer is the only thing that animates without a reaction' ([CrossReact]::Animated($gd))
Out-Check 'picture check: real picture ok, fake refused' ([CrossImages]::Check([IO.File]::ReadAllBytes($gif)) -eq '1x1' -and $null -eq [CrossImages]::Check([Text.Encoding]::ASCII.GetBytes('MZ this is not a picture')))
$fakeP = Join-Path $Work 'fake.png'; [IO.File]::WriteAllText($fakeP, 'not a picture')
Out-Check 'fake picture draws nothing (no crash)' ($null -eq [CrossImages]::Get($fakeP))

# 13) Window-free checks of the stick follow, the centre and the outline (no Form, no handle, no timer started)
# 13a) PadMath.Tweak: the offset grows over the tweak zone up to the max offset, then stays (or goes back to the centre)
function Get-Tw($x, $y, $in = 3, $z = 33, $m = 8, $past = 0, $e = 1.0) { [PadMath]::Tweak($x, $y, $in, $z, $m, $past, $e) }
$p = Get-Tw 0.02 0; Out-Check 'tweak: inside the drift zone -> 0' ($p.X -eq 0 -and $p.Y -eq 0)
$p = Get-Tw 0.18 0; Out-Check "tweak: half way through the zone -> half the max offset ($($p.X))" ([Math]::Abs($p.X - 4) -lt 0.01)
$p = Get-Tw 0.33 0; Out-Check "tweak: zone edge -> max offset ($($p.X))" ([Math]::Abs($p.X - 8) -lt 0.01)
$p = Get-Tw 1 0; Out-Check "tweak: full stick stays at the edge, never more ($($p.X))" ([Math]::Abs($p.X - 8) -lt 0.01)
$p = Get-Tw 1 0 3 33 8 1; Out-Check 'tweak: "Back to centre" past the zone -> 0' ($p.X -eq 0 -and $p.Y -eq 0)
$p = Get-Tw 0 0.5; Out-Check "tweak: stick up -> crosshair up (y = $($p.Y))" ([Math]::Abs($p.Y + 8) -lt 0.01 -and $p.X -eq 0)
$p = Get-Tw 0.7 0.7; $mag = [Math]::Sqrt($p.X * $p.X + $p.Y * $p.Y)
Out-Check "tweak: diagonal magnitude = max offset ($([Math]::Round($mag, 3)))" ([Math]::Abs($mag - 8) -lt 0.01)
$p = Get-Tw 0.18 0 3 33 8 0 2.0; Out-Check "tweak: curve exponent 2 at half way -> a quarter ($($p.X))" ([Math]::Abs($p.X - 2) -lt 0.01)
$p = Get-Tw ([single]::NaN) 0; $q = Get-Tw 1 ([single]::PositiveInfinity); $z0 = Get-Tw 1 0 3 33 0
Out-Check 'tweak: NaN / infinity / max 0 -> 0 (no crash)' ($p.IsEmpty -and $q.IsEmpty -and $z0.IsEmpty)
$p = Get-Tw 0.18 0 3 33 8 0 ([double]::NaN); Out-Check 'tweak: bad exponent -> linear' ([Math]::Abs($p.X - 4) -lt 0.01)

# 13b) CrossFollow maths (no overlay, timer never started)
$fd = New-Object CrossDoc; $fd.Pad = $true; $fd.PadMax = 8; $fd.PadZone = 33; $fd.PadInner = 3; $fd.PadSmooth = 0
$t = [CrossFollow]::Target($fd, 1, 0, $true, 0); Out-Check "follow target: full right -> max offset ($($t.X))" ([Math]::Abs($t.X - 8) -lt 0.01)
Out-Check 'follow target: controller unplugged -> centre' ([CrossFollow]::Target($fd, 1, 0, $false, 0).IsEmpty)
$fd.PadAim = 1
Out-Check 'follow target: "Only while aiming" -> centre without LT, offset with LT' ([CrossFollow]::Target($fd, 1, 0, $true, 0).IsEmpty -and [Math]::Abs([CrossFollow]::Target($fd, 1, 0, $true, 1).X - 8) -lt 0.01)
$fd.PadAim = 0; $fd.Pad = $false
Out-Check 'follow target: follow off -> centre' ([CrossFollow]::Target($fd, 1, 0, $true, 0).IsEmpty -and [CrossFollow]::Target($null, 1, 0, $true, 0).IsEmpty)
$fd.Pad = $true
Out-Check 'ease: smoothing 0 = instant' ([CrossFollow]::Ease(0, 8, 16, 0) -eq 8)
$a1 = 0.0; for ($i = 0; $i -lt 4; $i++) { $a1 = [CrossFollow]::Ease($a1, 8, 8, 50) }; $a2 = [CrossFollow]::Ease(0, 8, 16, 50); $a2 = [CrossFollow]::Ease($a2, 8, 16, 50)
Out-Check "ease: frame-rate independent (4 x 8 ms = 2 x 16 ms: $([Math]::Round($a1, 3)) / $([Math]::Round($a2, 3)))" ([Math]::Abs($a1 - $a2) -lt 0.01)
Out-Check 'fluid: frame time from the high resolution clock, first step 16 ms, long stalls capped' ([CrossFollow]::StepMs(0, 500, 1000) -eq 16 -and [Math]::Abs([CrossFollow]::StepMs(10000, 14167, 1000000) - 4.167) -lt 0.001 -and [CrossFollow]::StepMs(1000, 9000, 1000) -eq 100)
$a3 = 0.0; for ($i = 0; $i -lt 8; $i++) { $a3 = [CrossFollow]::Ease($a3, 8, 4, 50) }
Out-Check "fluid: 8 frames of 4 ms (240 Hz) = the same ease as 2 of 16 ms ($([Math]::Round($a3, 3)))" ([Math]::Abs($a3 - $a2) -lt 0.01)
Out-Check 'fluid: on by default, the crosshair keeps it off when saved off' ((New-Object CrossDoc).PadFluid -and (New-CrossConfig $null).padFluid -and -not (New-CrossConfig ([pscustomobject]@{ padFluid = $false })).padFluid)
Out-Check 'ease: snaps onto the target, NaN never sticks' ([CrossFollow]::Ease(7.97, 8, 16, 50) -eq 8 -and [CrossFollow]::Ease([single]::NaN, 0, 16, 50) -eq 0)
$fo = [CrossFollow]::new([CrossOverlay]$null); $fo.Doc = $fd
$ch = $fo.Advance(1, 0, $true, 0, 16)
Out-Check "follow: one step to full right moves at once with smoothing 0 ($($fo.PixelX))" ($ch -and $fo.PixelX -eq 8 -and $fo.PixelY -eq 0)
Out-Check 'follow: same input -> no redraw' (-not $fo.Advance(1, 0, $true, 0, 16))
[void]$fo.Advance(0, 0, $true, 0, 16); Out-Check 'follow: stick let go -> back to the exact centre' ($fo.AtRest)
$fd.PadSmooth = 60; [void]$fo.Advance(1, 0, $true, 0, 16); $mid = $fo.X
for ($i = 0; $i -lt 60; $i++) { [void]$fo.Advance(1, 0, $true, 0, 16) }
Out-Check "follow: smoothing eases in ($([Math]::Round($mid, 2)) then $($fo.PixelX))" ($mid -gt 0 -and $mid -lt 8 -and $fo.PixelX -eq 8)
for ($i = 0; $i -lt 60; $i++) { [void]$fo.Advance(1, 0, $false, 0, 16) }
Out-Check 'follow: controller lost -> back to the centre (no stale offset)' ($fo.AtRest)
for ($i = 0; $i -lt 60; $i++) { [void]$fo.Advance(1, 0, $true, 0, 16) }
$fo.Stop(); Out-Check 'follow: Stop resets the offset' ($fo.AtRest -and -not $fo.Running)
$fo.Doc = $null; Out-Check 'follow: no crosshair -> centre, no crash' (-not $fo.Advance(1, 1, $true, 1, 16) -and $fo.AtRest)
$fo.Dispose()

# 13c) PadScan: the first connected slot, re-scanned at most once a second (fake controller, fake clock)
$script:slots = @{}
$mk = { param([int16]$rx) $g = New-Object 'PadScan+GP'; $g.RX = $rx; $g }
[PadScan]::Fake = [Func[int, Nullable[PadScan+GP]]] { param($i) if ($script:slots.ContainsKey($i)) { [Nullable[PadScan+GP]]$script:slots[$i] } else { $null } }
[PadScan]::Reset(); [PadScan]::Clock = 1000
$x = 0.0; $y = 0.0
$ok0 = [PadScan]::ReadRight([ref]$x, [ref]$y)
$script:slots[2] = & $mk 32767; [PadScan]::Clock = 1500
$ok1 = [PadScan]::ReadRight([ref]$x, [ref]$y)
Out-Check "pad scan: nothing plugged -> no read, no new scan within a second (scans $([PadScan]::Scans))" (-not $ok0 -and -not $ok1 -and [PadScan]::Scans -eq 1)
[PadScan]::Clock = 2001; $ok2 = [PadScan]::ReadRight([ref]$x, [ref]$y)
Out-Check "pad scan: controller in slot 3 found after a second ($([PadScan]::Index), x $x)" ($ok2 -and [PadScan]::Index -eq 2 -and [Math]::Abs($x - 1) -lt 0.001 -and [PadScan]::Scans -eq 2)
for ($i = 0; $i -lt 50; $i++) { [void][PadScan]::ReadRight([ref]$x, [ref]$y) }
Out-Check 'pad scan: a found controller is read directly (no scans)' ([PadScan]::Scans -eq 2)
$script:slots.Remove(2); $script:slots[0] = & $mk (-16384)
$ok3 = [PadScan]::ReadRight([ref]$x, [ref]$y)
Out-Check "pad scan: unplugged -> the other slots are looked at right away ($([PadScan]::Index), x $([Math]::Round($x, 2)))" ($ok3 -and [PadScan]::Index -eq 0 -and $x -lt -0.49)
$lx = 0.0; $ly = 0.0; $rx = 0.0; $ry = 0.0; $lt = 0.0; $rt = 0.0
$g = & $mk 0; $g.LT = 255; $g.RY = -32768; $script:slots[0] = $g
[void][PadScan]::ReadAll([ref]$lx, [ref]$ly, [ref]$rx, [ref]$ry, [ref]$lt, [ref]$rt)
Out-Check 'pad scan: axes clamped to -1..1, trigger 0..1' ($ry -eq -1 -and $lt -eq 1)
[PadScan]::Fake = $null; [PadScan]::Clock = -1; [PadScan]::Reset()

# 13d) CrossPlace: game window or monitor, exact centre, DPI
$mon = New-Object Drawing.Rectangle 0, 0, 2560, 1440
$win = New-Object Drawing.Rectangle 552, 180, 1456, 1080   # windowed game, not centred on the monitor
$src = ''
$r = [CrossPlace]::Pick(0, $win, $mon, [ref]$src); $c = [CrossPlace]::Centre($r)
Out-Check "place: windowed game -> its own centre ($($c.X),$($c.Y), $src)" ($src -eq 'game' -and $c.X -eq 1280 -and $c.Y -eq 720)
$win2 = New-Object Drawing.Rectangle 100, 37, 1455, 1079
$r = [CrossPlace]::Pick(0, $win2, $mon, [ref]$src); $c = [CrossPlace]::Centre($r); $cp = [CrossPlace]::CentrePixel($r)
Out-Check "place: odd game area 1455x1079 at 100,37 -> centre on the middle pixel ($($c.X),$($c.Y) / px $($cp.X),$($cp.Y))" ($c.X -eq 827.5 -and $c.Y -eq 576.5 -and $cp.X -eq 827 -and $cp.Y -eq 576)
$r = [CrossPlace]::Pick(1, $win, $mon, [ref]$src)
Out-Check 'place: "Screen" -> the monitor even when the game runs' ($src -eq 'screen' -and $r -eq $mon)
$r = [CrossPlace]::Pick(0, [Drawing.Rectangle]::Empty, $mon, [ref]$src)
Out-Check 'place: no game window -> the monitor' ($src -eq 'screen' -and $r -eq $mon)
$r = [CrossPlace]::Pick(0, (New-Object Drawing.Rectangle 0, 0, 300, 160), $mon, [ref]$src)
Out-Check 'place: a tiny splash / minimised window is not trusted' ($src -eq 'screen')
$r = [CrossPlace]::Pick(0, (New-Object Drawing.Rectangle 5000, 0, 1920, 1080), $mon, [ref]$src)
Out-Check 'place: a game window off this monitor is not trusted' ($src -eq 'screen')
$neg = New-Object Drawing.Rectangle -1920, -120, 1920, 1080
$r = [CrossPlace]::Pick(0, $neg, $neg, [ref]$src); $c = [CrossPlace]::Centre($r); $cp = [CrossPlace]::CentrePixel($r)
Out-Check "place: exclusive fullscreen on a monitor at -1920,-120 ($($c.X),$($c.Y), px $($cp.X),$($cp.Y))" ($src -eq 'game' -and $c.X -eq -960 -and $c.Y -eq 420 -and $cp.X -eq -961 -and $cp.Y -eq 419)
$ph = [CrossPlace]::ToPhysical((New-Object Drawing.Rectangle 0, 0, 1536, 864), 1.25)
Out-Check "place: 125 % DPI logical 1536x864 -> 1920x1080 physical ($($ph.Width)x$($ph.Height))" ($ph.Width -eq 1920 -and $ph.Height -eq 1080)
$ph = [CrossPlace]::ToPhysical((New-Object Drawing.Rectangle 1280, 0, 1280, 720), 1.5)
Out-Check "place: 150 % DPI second monitor -> physical ($($ph.X),$($ph.Width)x$($ph.Height))" ($ph.X -eq 1920 -and $ph.Width -eq 1920 -and $ph.Height -eq 1080)
Out-Check 'place: bad scale -> 1' ([CrossPlace]::ToPhysical($win, 0) -eq $win)

# 13e) The overlay frame on a game area with an offset (borderless / windowed): centred on that area, nudge = exact px
$d = New-Lines 8 2 3 $false
$f = Get-Frame $d $win; $m = Get-Mid $f
Out-Check "frame on the windowed game area: centre (1280,720) ($($m.X),$($m.Y))" ($m.X -eq 1280 -and $m.Y -eq 720)
$f2 = Get-Frame $d $win 3 -2
Out-Check 'frame: a nudge of 3,-2 moves exactly 3,-2' ($f2.X0 - $f.X0 -eq 3 -and $f2.Y0 - $f.Y0 -eq -2 -and $f2.SymH -and $f2.SymV)
$d.Pad = $true; $d.PadMax = 60
$f3 = Get-Frame $d $win 60 -60
Out-Check 'frame: a 60 px follow offset is never clipped' ($f3 -and $f3.X0 - $f.X0 -eq 60 -and $f3.Y0 - $f.Y0 -eq -60 -and $f3.SymH -and $f3.SymV)
$pos = New-Object Drawing.Point
$b = [CrossOverlay]::Frame($d, $win, 0, 0, $true, [ref]$pos); $ra = $b.GetPixel([int]($b.Width / 2 + 60), [int]($b.Height / 2)).A; $b.Dispose()
Out-Check "frame: Match ring drawn at the max offset (alpha $ra)" ($ra -gt 100)

# 13f) Centre check: 1 px lines on the centre column(s) / row(s); one for odd sizes, two for even sizes
$chk = [CrossOverlay]::CheckColor.ToArgb()
foreach ($case in @(@{ w = 101; h = 61 }, @{ w = 100; h = 60 })) {
    $cr = New-Object Drawing.Rectangle 10, 20, $case.w, $case.h
    $b = [CrossOverlay]::FrameCheck((New-Lines 4 2 2 $false), $cr, 0, 0, [ref]$pos)
    $cp = [CrossPlace]::CentrePixel((New-Object Drawing.Rectangle 0, 0, $case.w, $case.h))
    $cols = @(0..($case.w - 1) | Where-Object { $b.GetPixel($_, 1).ToArgb() -eq $chk })
    $rows = @(0..($case.h - 1) | Where-Object { $b.GetPixel(1, $_).ToArgb() -eq $chk })
    $even = ($case.w % 2) -eq 0
    $okc = if ($even) { $cols.Count -eq 2 -and $cols[0] -eq $cp.X -and $cols[1] -eq $cp.X + 1 -and $rows.Count -eq 2 -and $rows[0] -eq $cp.Y } else { $cols.Count -eq 1 -and $cols[0] -eq $cp.X -and $rows.Count -eq 1 -and $rows[0] -eq $cp.Y }
    $gapOk = $b.GetPixel($cp.X, $cp.Y).ToArgb() -ne $chk
    Out-Check "centre check $($case.w)x$($case.h): lines on columns $($cols -join '+') / rows $($rows -join '+'), gap at the centre, placed at the area ($($pos.X),$($pos.Y))" ($okc -and $gapOk -and $pos.X -eq 10 -and $pos.Y -eq 20 -and $b.Width -eq $case.w)
    $b.Dispose()
}

# 13g) Outline: crisp and flat by default (one colour, full alpha, symmetric); soft shadow only when switched on
$scr = New-Object Drawing.Rectangle 0, 0, 1920, 1080
$plain = Get-Frame (New-Lines 8 2 3 $false) $scr
$ol = New-Lines 8 2 3 $true
$f = Get-Frame $ol $scr
Out-Check "outline: crisp (alpha 0 or 255), symmetric, 1 px all round ($($f.X0) vs $($plain.X0))" ($f.Crisp -and $f.SymH -and $f.SymV -and $plain.X0 - $f.X0 -eq 1 -and $f.X1 - $plain.X1 -eq 1)
$b = [CrossRender]::Render($ol, 64, 64, 32, 32)
$cols = @{}; for ($x = 0; $x -lt 64; $x++) { for ($y = 0; $y -lt 64; $y++) { $px = $b.GetPixel($x, $y); if ($px.A -gt 0) { $cols[$px.ToArgb()] = 1 } } }; $b.Dispose()
Out-Check "outline: exactly two colours (fill + flat outline, no blur) ($($cols.Count))" ($cols.Count -eq 2)
Out-Check 'outline: soft shadow off by default' (-not $ol.Layers[0].ShadowOn)
$ol.Layers[0].ShadowOn = $true
$f = Get-Frame $ol $scr
Out-Check "soft shadow on: soft edge (partial alpha), wider, still symmetric ($($f.X0))" (-not $f.Crisp -and $f.X0 -lt $plain.X0 - 1 -and $f.SymH -and $f.SymV)
$sl = New-Lines 8 2 3 $false; $sl.Layers[0].ShadowOn = $true; $f = Get-Frame $sl $scr
Out-Check 'soft shadow works without the outline switch' (-not $f.Crisp -and $f.X0 -lt $plain.X0)
$tl = New-Object CrossLayer; $tl.Type = 'text'; $tl.Text = 'GG'; $tl.Size = 14; $tl.OutlineOn = $true
$td = New-Object CrossDoc; $td.Layers.Add($tl)
$b = [CrossRender]::Render($td, 96, 64, 48, 32); $hasOut = $false
for ($x = 0; $x -lt 96; $x++) { for ($y = 0; $y -lt 64; $y++) { $px = $b.GetPixel($x, $y); if ($px.A -eq 255 -and $px.R -lt 20 -and $px.G -lt 20 -and $px.B -lt 20) { $hasOut = $true } } }; $b.Dispose()
Out-Check 'text layer: hard black outline drawn' $hasOut
$k1 = [CrossTemplates]::Key($ol.Layers[0]); $ol.Layers[0].ShadowOn = $false
Out-Check 'cache key changes with the soft shadow' ($k1 -ne [CrossTemplates]::Key($ol.Layers[0]))

# 13h) Profile <-> studio: new stick fields and the soft shadow round trip
$src2 = New-CrossConfig ([pscustomobject]@{ pad = $true; padMax = 12; padZone = 40; padInner = 5; padPast = 1; padAim = 1; padSource = 2; layers = @(@{ type = 'dot'; shadow = $true }, @{ type = 'lines' }) })
$doc2 = ConvertTo-CrossDoc $src2; $back2 = ConvertFrom-CrossDoc $doc2
Out-Check 'profile <-> studio: max offset, zone, drift, past, aiming, source, shadow kept' ((ConvertTo-Json $src2 -Depth 10 -Compress) -eq (ConvertTo-Json $back2 -Depth 10 -Compress) -and $doc2.PadMax -eq 12 -and $doc2.PadAim -eq 1 -and $doc2.Layers[0].ShadowOn -and -not $doc2.Layers[1].ShadowOn)
$cd2 = New-Object CrossDoc; $cd2.PadMax = 999; $cd2.PadZone = 0; $cd2.PadInner = 99; $cd2.Clamp()
Out-Check "studio doc clamps the stick values ($($cd2.PadMax), $($cd2.PadZone), $($cd2.PadInner))" ($cd2.PadMax -eq 200 -and $cd2.PadZone -eq 5 -and $cd2.PadInner -le 3)

# 13i) Max offset as a share of the game height (scales with the resolution)
$hd = New-Object CrossDoc; $hd.Pad = $true; $hd.PadMaxPct = 72; $hd.PadMax = 3; $hd.PadSmooth = 0
Out-Check "max offset 0.72 %: 8 px at 1080, 10 px at 1440, 16 px at 2160 ($([PadMath]::MaxPx($hd, 1080)), $([PadMath]::MaxPx($hd, 1440)), $([PadMath]::MaxPx($hd, 2160)))" ([PadMath]::MaxPx($hd, 1080) -eq 8 -and [PadMath]::MaxPx($hd, 1440) -eq 10 -and [PadMath]::MaxPx($hd, 2160) -eq 16)
$hd.PadMaxPct = 0; Out-Check 'no share set -> the px value' ([PadMath]::MaxPx($hd, 2160) -eq 3 -and [PadMath]::MaxPx($null, 1080) -eq 0)
$hd.PadMaxPct = 72
$t = [CrossFollow]::Target($hd, 1, 0, $true, 0, 1440); Out-Check "follow target uses the game height ($($t.X) px at 1440)" ([Math]::Abs($t.X - 10) -lt 0.01)
$hl = New-Lines 8 2 3 $false; $hl.Pad = $true; $hl.PadMaxPct = 72; $hl.PadMax = 3
$f0 = Get-Frame $hl (New-Object Drawing.Rectangle 0, 0, 2560, 1440); $f1 = Get-Frame $hl (New-Object Drawing.Rectangle 0, 0, 2560, 1440) 10 0
Out-Check 'frame on 1440 p: the 10 px offset is never clipped' ($f1 -and $f1.X0 - $f0.X0 -eq 10)

# 13j) Follow Fortnite settings: read on demand, re-read only when the .sav changes, applied to the overlay doc only
. (Join-Path $Root 'src\core\CrossLib.ps1')
. (Join-Path $Root 'plugins\fortnite\core\FortniteSettings.ps1'); $script:FortnitePart = $true   # the Fortnite plugin's part of the crosshair page
$fnDir = Join-Path $Work 'fn'; New-Item -ItemType Directory -Force $fnDir | Out-Null
function New-Tag13([string]$Name, [string]$Type, [object[]]$Tp, [byte]$Fl, [byte[]]$Val) {
    $ms = New-Object IO.MemoryStream; $w = New-Object IO.BinaryWriter($ms)
    $str = { param($s) $n = [Text.Encoding]::ASCII.GetBytes($s + [char]0); $w.Write([int]$n.Length); $w.Write($n) }
    & $str $Name; & $str $Type; $w.Write([int]@($Tp).Count); foreach ($x in @($Tp)) { & $str $x; $w.Write([int]0) }
    $w.Write([int]$Val.Length); $w.Write($Fl); $w.Write($Val); $w.Flush(); return , $ms.ToArray()
}
function New-Sav13([single]$Dead, [single]$Ov, [single]$Sc, [string]$Mode) {
    $fs = { param($s) $n = [Text.Encoding]::ASCII.GetBytes($s + [char]0); , ([BitConverter]::GetBytes([int]$n.Length) + $n) }
    [byte[]]((New-Tag13 'GamepadLookStickDeadZone' 'FloatProperty' @() 0 ([BitConverter]::GetBytes($Dead))) + (New-Tag13 'TweakZoneOverlap' 'FloatProperty' @() 0 ([BitConverter]::GetBytes($Ov))) +
        (New-Tag13 'TweakZoneScale' 'FloatProperty' @() 0 ([BitConverter]::GetBytes($Sc))) + (New-Tag13 'CombatTweakZone' 'EnumProperty' @('EActiveCombatMode', 'ByteProperty') 0 (& $fs "EActiveCombatMode::$Mode")))
}
$sav13 = Join-Path $fnDir 'ClientSettings.Sav'; [IO.File]::WriteAllBytes($sav13, (New-Sav13 0.15 0.18 2.4 'All'))
$ini13 = Join-Path $fnDir 'GameUserSettings.ini'; [IO.File]::WriteAllText($ini13, "ResolutionSizeX=1456`r`nResolutionSizeY=1080`r`nFullscreenMode=2`r`n")
$env:TRYHARD_KEYS_FILE = $sav13
$script:App = [pscustomobject]@{ IniPath = $ini13 }
$script:Store = [pscustomobject]@{ settings = [pscustomobject]@{ crossFollowFortnite = $true; crossPadOverride = $false } }
$script:Cur = [pscustomobject]@{ cross = (New-CrossConfig ([pscustomobject]@{ pad = $true; padZone = 50; padAim = 1 })) }
$script:UI = [pscustomobject]@{ Studio = $null }
$script:Syncs = 0
function Sync-CrossStyle { $script:Syncs++ }
function Write-Log { }
$before13 = (Get-FileHash $sav13).Hash; $t13 = [IO.File]::GetLastWriteTimeUtc($sav13)
$r1 = Update-CrossFortnite -Force
$od = ConvertTo-CrossDoc $script:Cur.cross; Set-CrossPadOnDoc $od
Out-Check "follow Fortnite: read, overlay doc gets zone 33 %, always, 0.72 % ($($od.PadZone), $($od.PadAim), $($od.PadMaxPct))" ($r1 -and $od.PadZone -eq 33 -and $od.PadAim -eq 0 -and $od.PadMaxPct -eq 72 -and $script:CrossFn.Size.H -eq 1080)
Out-Check 'follow Fortnite: the saved crosshair keeps its own values' ($script:Cur.cross.padZone -eq 50 -and $script:Cur.cross.padAim -eq 1)
Out-Check 'follow Fortnite: the .sav is never written' ((Get-FileHash $sav13).Hash -eq $before13 -and [IO.File]::GetLastWriteTimeUtc($sav13) -eq $t13)
$s0 = $script:Syncs
Out-Check 'no change in the file -> not read again' (-not (Update-CrossFortnite) -and $script:Syncs -eq $s0)
[IO.File]::WriteAllBytes($sav13, (New-Sav13 0.10 0.05 4.8 'Aiming')); [IO.File]::SetLastWriteTimeUtc($sav13, $t13.AddSeconds(5))
$r2 = Update-CrossFortnite
$od = ConvertTo-CrossDoc $script:Cur.cross; Set-CrossPadOnDoc $od
Out-Check "file changed -> read again: zone 15 %, aiming, 1.44 % ($($od.PadZone), $($od.PadAim), $($od.PadMaxPct))" ($r2 -and $od.PadZone -eq 15 -and $od.PadAim -eq 1 -and $od.PadMaxPct -eq 144)
$script:Store.settings.crossPadOverride = $true
$od = ConvertTo-CrossDoc $script:Cur.cross; Set-CrossPadOnDoc $od
Out-Check 'Override -> typed values on the overlay' ($od.PadZone -eq 50 -and $od.PadAim -eq 1)
$script:Store.settings.crossPadOverride = $false; $script:Store.settings.crossFollowFortnite = $false
[void](Update-CrossFortnite); $od = ConvertTo-CrossDoc $script:Cur.cross; Set-CrossPadOnDoc $od
Out-Check 'Follow Fortnite off -> reading dropped, typed values' ($null -eq $script:CrossFn.R -and $od.PadZone -eq 50)
$script:Store.settings.crossFollowFortnite = $true
$env:TRYHARD_KEYS_FILE = Join-Path $fnDir 'missing.Sav'
[void](Update-CrossFortnite -Force); $od = ConvertTo-CrossDoc $script:Cur.cross; Set-CrossPadOnDoc $od
Out-Check 'no Fortnite file -> typed values, no crash' ($null -eq $script:CrossFn.R -and $od.PadZone -eq 50 -and -not (Get-CrossPadNow).Available)
$env:TRYHARD_KEYS_FILE = $sav13; $script:CrossFn.ReadAt = 'x'; $script:CrossFn.Next = 0; $script:CrossFn.Fortnite = $false
Step-CrossFortnite ([pscustomobject]@{ Show = $true; Reason = 'fortnite' })
Out-Check 'Fortnite starts -> read at once' ($script:CrossFn.R -and $script:CrossFn.R.Ok -and $script:CrossFn.Fortnite)
$s0 = $script:Syncs; Step-CrossFortnite ([pscustomobject]@{ Show = $true; Reason = 'fortnite' })
Out-Check 'then the file time is only looked at every 3 s' ($script:Syncs -eq $s0)
Remove-Item Env:\TRYHARD_KEYS_FILE

# 13k) Calibrate from Fortnite: the image maths and the wizard on SYNTHETIC frames (in memory; no capture, no window)
Add-Type -ReferencedAssemblies 'System.Drawing' -TypeDefinition @'
public static class ReticleSynth {
    // A grey frame: noisy "world" (changes with the seed) and a white plus reticle (2 px arms, centre dot) whose centre
    // is (rx, ry) px from the frame centre, anti-aliased (4x4 samples per pixel) so sub-pixel shifts show.
    public static byte[] Frame(int w, int h, double rx, double ry, int seed, int noise, bool reticle) {
        var r = new System.Random(seed); var f = new byte[w * h];
        for (int k = 0; k < f.Length; k++) f[k] = (byte)System.Math.Max(0, System.Math.Min(255, 90 + r.Next(-noise, noise + 1)));
        if (!reticle) return f;
        double cx = w / 2 + 0.5 + rx, cy = h / 2 + 0.5 + ry;
        for (int y = (int)cy - 10; y <= (int)cy + 10; y++) for (int x = (int)cx - 10; x <= (int)cx + 10; x++) {
            if (x < 0 || y < 0 || x >= w || y >= h) continue;
            int c = 0;
            for (int j = 0; j < 4; j++) for (int i = 0; i < 4; i++) if (In(x + (i + 0.5) / 4 - cx, y + (j + 0.5) / 4 - cy)) c++;
            if (c > 0) { double a = c / 16.0; f[y * w + x] = (byte)(f[y * w + x] * (1 - a) + 240 * a); }
        }
        return f;
    }
    static bool In(double x, double y) {
        double ax = System.Math.Abs(x), ay = System.Math.Abs(y);
        return (ay <= 1 && ax <= 1) || (ay <= 1 && ax >= 2.5 && ax <= 8) || (ax <= 1 && ay >= 2.5 && ay <= 8);
    }
}
'@
$RW = 121
$restF = New-Object 'Collections.Generic.List[byte[]]'
foreach ($i in 1..14) { $restF.Add([ReticleSynth]::Frame($RW, $RW, 0, 0, $i, 30, $true)) }
$tpl = [ReticleCal]::MakeTemplate($restF, $RW, $RW, 25, 40)
Out-Check "reticle template: the steady bright plus is kept, the noisy world is not ($($tpl.Count) px)" ($tpl -and $tpl.Count -ge 20 -and $tpl.Count -le 120)
$noisy = New-Object 'Collections.Generic.List[byte[]]'; foreach ($i in 1..14) { $noisy.Add([ReticleSynth]::Frame($RW, $RW, 0, 0, 100 + $i, 30, $false)) }
Out-Check 'no reticle at the centre -> no template (says so, Match on screen)' ($null -eq [ReticleCal]::MakeTemplate($noisy, $RW, $RW, 25, 40))
$flat = New-Object 'Collections.Generic.List[byte[]]'; foreach ($i in 1..14) { $flat.Add((New-Object byte[] ($RW * $RW))) }
Out-Check 'flat black frames -> no template' ($null -eq [ReticleCal]::MakeTemplate($flat, $RW, $RW, 25, 40))
$okAll = $true; $worst = 0.0
foreach ($s in @(@(0, 0), @(7, 0), @(-12, 3), @(3.25, -2.5), @(0.5, 9.75), @(-20.4, -15.6))) {
    $dx = 0.0; $dy = 0.0; $q = 0.0
    $hit = [ReticleCal]::Find($tpl, [ReticleSynth]::Frame($RW, $RW, $s[0], $s[1], 500 + [int]$s[0], 30, $true), $RW, $RW, 46, 40, [ref]$dx, [ref]$dy, [ref]$q)
    $err = [Math]::Max([Math]::Abs($dx - $s[0]), [Math]::Abs($dy - $s[1])); $worst = [Math]::Max($worst, $err)
    if (-not $hit -or $err -gt 0.3 -or $q -lt 0.5) { $okAll = $false }
}
Out-Check "reticle found at known shifts, sub-pixel (worst error $($worst.ToString('0.00')) px)" $okAll
# Fortnite's reticle: white with a black outline (1.5 px black ring around the white shape)
Add-Type -ReferencedAssemblies 'System.Drawing' -TypeDefinition @'
public static class ReticleSynth2 {
    public static byte[] Frame(int w, int h, double rx, double ry, int seed, int noise) {
        var r = new System.Random(seed); var f = new byte[w * h];
        for (int k = 0; k < f.Length; k++) f[k] = (byte)System.Math.Max(0, System.Math.Min(255, 110 + r.Next(-noise, noise + 1)));
        double cx = w / 2 + 0.5 + rx, cy = h / 2 + 0.5 + ry;
        for (int y = (int)cy - 12; y <= (int)cy + 12; y++) for (int x = (int)cx - 12; x <= (int)cx + 12; x++) {
            if (x < 0 || y < 0 || x >= w || y >= h) continue;
            int cw = 0, cb = 0;
            for (int j = 0; j < 4; j++) for (int i = 0; i < 4; i++) { double px = x + (i + 0.5) / 4 - cx, py = y + (j + 0.5) / 4 - cy; if (In(px, py, 0)) cw++; else if (In(px, py, 1.5)) cb++; }
            double a = cw / 16.0, b = cb / 16.0;
            f[y * w + x] = (byte)(f[y * w + x] * (1 - a - b) + 245 * a + 8 * b);
        }
        return f;
    }
    static bool In(double x, double y, double g) {
        double ax = System.Math.Abs(x), ay = System.Math.Abs(y);
        return (ay <= 1 + g && ax <= 1 + g) || (ay <= 1 + g && ax >= 2.5 - g && ax <= 8 + g) || (ax <= 1 + g && ay >= 2.5 - g && ay <= 8 + g);
    }
}
'@
$restO = New-Object 'Collections.Generic.List[byte[]]'; foreach ($i in 1..14) { $restO.Add([ReticleSynth2]::Frame($RW, $RW, 0, 0, 300 + $i, 30)) }
$tplO = [ReticleCal]::MakeTemplate($restO, $RW, $RW, 25, 40)
Out-Check "reticle: white with a black outline recognised ($($tplO.Style), $($tplO.Count) px)" ($tplO -and $tplO.Style -eq 'white with a black outline')
$okO = $true; $worstO = 0.0
foreach ($s in @(@(0, 0), @(8, 0), @(-11, 4), @(2.5, -9.25))) {
    $dx = 0.0; $dy = 0.0; $q = 0.0
    $hit = [ReticleCal]::Find($tplO, [ReticleSynth2]::Frame($RW, $RW, $s[0], $s[1], 700 + [int]$s[0], 30), $RW, $RW, 46, 40, [ref]$dx, [ref]$dy, [ref]$q)
    $err = [Math]::Max([Math]::Abs($dx - $s[0]), [Math]::Abs($dy - $s[1])); $worstO = [Math]::Max($worstO, $err)
    if (-not $hit -or $err -gt 0.4) { $okO = $false }
}
Out-Check "white-with-black-outline reticle tracked at known shifts (worst error $($worstO.ToString('0.00')) px)" $okO
$dx = 0.0; $dy = 0.0; $q = 0.0
Out-Check 'pure noise (reticle gone, e.g. scoped) -> not found' (-not [ReticleCal]::Find($tpl, [ReticleSynth]::Frame($RW, $RW, 0, 0, 77, 30, $false), $RW, $RW, 46, 40, [ref]$dx, [ref]$dy, [ref]$q))
# curve: offset = 12 * ((m - 0.05) / 0.35)^1.5 up to the tweak zone (40 %), then 12
$mags = New-Object 'Collections.Generic.List[float]'; $offs = New-Object 'Collections.Generic.List[float]'
for ($m = 0.0; $m -le 1.0; $m += 0.01) { $t = [Math]::Max(0.0, [Math]::Min(1.0, ($m - 0.05) / 0.35)); $mags.Add($m); $offs.Add(12 * [Math]::Pow($t, 1.5)) }
$zp = 0; $ip = 0; $ex = 0.0; [ReticleCal]::FitCurve($mags, $offs, 12, [ref]$zp, [ref]$ip, [ref]$ex)
Out-Check "curve fit: tweak zone 40 %, drift 5 %, exponent 1.5 ($zp, $ip, $($ex.ToString('0.00')))" ([Math]::Abs($zp - 40) -le 2 -and [Math]::Abs($ip - 5) -le 2 -and [Math]::Abs($ex - 1.5) -le 0.15)
$offL = New-Object 'Collections.Generic.List[float]'; foreach ($m in $mags) { $offL.Add(12 * [Math]::Min(1.0, $m / 0.6)) }
[ReticleCal]::FitCurve($mags, $offL, 12, [ref]$zp, [ref]$ip, [ref]$ex)
Out-Check "curve fit: linear, zone 60 % ($zp, $ip, $($ex.ToString('0.00')))" ([Math]::Abs($zp - 60) -le 2 -and $ip -le 2 -and [Math]::Abs($ex - 1.0) -le 0.1)
$few = New-Object 'Collections.Generic.List[float]'; $few.Add(0.5)
[ReticleCal]::FitCurve($few, $few, 12, [ref]$zp, [ref]$ip, [ref]$ex)
Out-Check 'curve fit: too few samples -> not measured' ($zp -eq -1 -and $ex -eq 1.0)
$tt = New-Object 'Collections.Generic.List[float]'; $to = New-Object 'Collections.Generic.List[float]'
for ($k = 0; $k -le 40; $k++) { $tt.Add($k * 16); $to.Add(12 * [Math]::Exp(- $k * 16 / 50.0)) }
$tau = [ReticleCal]::FitTau($tt, $to)
Out-Check "smoothing: return time constant 50 ms -> smoothing 67 % ($($tau.ToString('0.0')) ms, $([ReticleCal]::SmoothFromTau($tau)) %)" ([Math]::Abs($tau - 50) -le 1 -and [ReticleCal]::SmoothFromTau($tau) -eq 67)
$to2 = New-Object 'Collections.Generic.List[float]'; for ($k = 0; $k -le 40; $k++) { $to2.Add($(if ($k -eq 0) { 12 } else { 0 })) }
Out-Check 'smoothing: back in one frame -> 0, too few samples -> unknown' ([ReticleCal]::FitTau($tt, $to2) -eq 0 -and [ReticleCal]::FitTau($few, $few) -eq -1 -and [ReticleCal]::SmoothFromTau(-1) -eq -1)
$rr = New-Object ReticleResult; $rr.AreaH = 1080
[ReticleWizard]::Fill($rr, [float[]]@(12, 12.2, 11.8, 12), $mags, $offs, $tt, $to)
Out-Check "result: 12 px of 1080 = 1.11 %, numbers in the message: $($rr.Message)" ($rr.Ok -and $rr.MaxPct -eq 111 -and $rr.Zone -eq 40 -and $rr.Smooth -eq 67 -and $rr.Message -match '12\.0 px \(1\.11 % of 1080 px\)' -and $rr.Message -notmatch 'differ')
$rr = New-Object ReticleResult; $rr.AreaH = 1080; [ReticleWizard]::Fill($rr, [float[]]@(7, 12, 12, 12), $mags, $offs, $tt, $to)
Out-Check 'result: directions far apart -> told to try again' ($rr.Ok -and $rr.Message -match 'Directions differ')
$rr = New-Object ReticleResult; $rr.AreaH = 1080; [ReticleWizard]::Fill($rr, [float[]]@(0, 0, 0.2, 0), $mags, $offs, $tt, $to)
Out-Check 'result: reticle did not move -> not ok, one line' (-not $rr.Ok -and $rr.Message -match 'did not move')

# The whole wizard, fed by a simulated Fortnite: max 12 px, tweak zone 40 %, drift 5 %, exponent 1.5, return tau 60 ms.
$script:Sim = @{ X = 0.0; Y = 0.0; SX = 0.0; SY = 0.0; Seed = 1000; Show = $true }
function Step-Sim([double]$Sx, [double]$Sy, [int]$N) {
    for ($k = 0; $k -lt $N; $k++) {
        if ($script:Wz.Now -eq 'Done' -or $script:Wz.Now -eq 'Failed') { return }
        $m = [Math]::Sqrt($Sx * $Sx + $Sy * $Sy); $t = [Math]::Max(0.0, [Math]::Min(1.0, ($m - 0.05) / 0.35)); $o = 12 * [Math]::Pow($t, 1.5)
        $tx = if ($m -gt 0) { $o * $Sx / $m } else { 0 }; $ty = if ($m -gt 0) { - $o * $Sy / $m } else { 0 }
        $a = 1 - [Math]::Exp(-16 / 60.0); $script:Sim.X += ($tx - $script:Sim.X) * $a; $script:Sim.Y += ($ty - $script:Sim.Y) * $a
        $script:Wz.InX = $Sx; $script:Wz.InY = $Sy; $script:Wz.Clock += 16
        $script:Wz.Tick()
    }
}
function New-SimWizard {
    $w = [ReticleWizard]::new($null); $w.ManualInput = $true; $w.FrameW = $RW; $w.FrameH = $RW; $w.Clock = 1000
    $w.FakeFrame = [Func[byte[]]] { $script:Sim.Seed++; [ReticleSynth]::Frame($RW, $RW, $script:Sim.X, $script:Sim.Y, $script:Sim.Seed, 30, $script:Sim.Show) }
    $w.Start(); return $w
}
$script:Wz = New-SimWizard
$script:Wz.InFront = $false; Step-Sim 0 0 60
Out-Check 'wizard: Fortnite not in front -> waits (no capture, still at rest)' ($script:Wz.Now -eq 'Rest' -and $null -eq $script:Wz.Result)
$script:Wz.InFront = $true; Step-Sim 0 0 40
Out-Check 'wizard: stick at rest -> template, then "hold LEFT" (guided order: left, right, up, down)' ($script:Wz.Now -eq 'Left' -and $script:Wz.Banner -match 'LEFT' -and $script:Wz.Banner -match '5 s')
Step-Sim -1 0 150
Out-Check "wizard: visible 5 s countdown, 2.4 s into the hold: $($script:Wz.CountSec) left, ring $($script:Wz.CountFrac.ToString('0.00'))" ($script:Wz.CountSec -eq 3 -and $script:Wz.CountFrac -gt 0.45 -and $script:Wz.CountFrac -lt 0.55 -and $script:Wz.Banner -match 'holding LEFT')
Step-Sim -1 0 20; Step-Sim 0 0 10
Out-Check 'wizard: let go before the 5 s are over -> the count starts again, same step' ($script:Wz.Now -eq 'Left' -and $script:Wz.CountSec -eq -1)
Step-Sim -1 0 330; Step-Sim 0 0 50
Out-Check "wizard: LEFT held 5 s, let go -> RIGHT ($($script:Wz.Now))" ($script:Wz.Now -eq 'Right' -and $script:Wz.Banner -match 'RIGHT')
foreach ($d in @(@(1, 0), @(0, 1), @(0, -1))) { Step-Sim $d[0] $d[1] 330; Step-Sim 0 0 50 }
Out-Check "wizard: four directions done -> rotate slowly ($($script:Wz.Now))" ($script:Wz.Now -eq 'Rotate' -and $script:Wz.Banner -match 'Rotate')
Step-Sim 0 0 20
Out-Check 'wizard: rotate step waits for the stick to leave the centre (no countdown yet)' ($script:Wz.CountSec -eq -1 -and $script:Wz.Now -eq 'Rotate')
for ($k = 0; $k -le 340 -and $script:Wz.Now -eq 'Rotate'; $k++) { $m = 0.1 + 0.9 * [Math]::Min(1.0, $k / 300.0); $an = $k * 0.09; Step-Sim ($m * [Math]::Cos($an)) ($m * [Math]::Sin($an)) 1 }
$res = $script:Wz.Result
Out-Check "wizard: done, max offset 12 px measured ($($res.MaxPx.ToString('0.00')) px, $($res.MaxPct)/100 % of $($res.AreaH))" ($script:Wz.Now -eq 'Done' -and $res.Ok -and [Math]::Abs($res.MaxPx - 12) -le 0.4 -and $res.MaxPct -eq [int][Math]::Round($res.MaxPx * 10000 / $RW))
Out-Check "wizard: tweak zone ~40 %, drift ~5 %, curve ~1.5, smoothing ~80 % ($($res.Zone), $($res.Inner), $($res.Exp100), $($res.Smooth)): $($res.Message)" ([Math]::Abs($res.Zone - 40) -le 4 -and [Math]::Abs($res.Inner - 5) -le 4 -and [Math]::Abs($res.Exp100 - 150) -le 30 -and [Math]::Abs($res.Smooth - 80) -le 15 -and $res.Symmetry -gt 0.9)
$script:Wz.Dispose()
$script:Sim = @{ X = 0.0; Y = 0.0; Seed = 5000; Show = $false }
$script:Wz = New-SimWizard; Step-Sim 0 0 60
Out-Check "wizard: reticle not visible -> stops, one line, Match on screen ($($script:Wz.Result.Message))" ($script:Wz.Now -eq 'Failed' -and -not $script:Wz.Result.Ok -and $script:Wz.Result.Message -match 'Match on screen')
$script:Wz.Dispose()
$script:Sim = @{ X = 0.0; Y = 0.0; Seed = 6000; Show = $true }
$script:Wz = New-SimWizard; Step-Sim 0 0 40; $script:Wz.Clock += 41000; Step-Sim 0 0 1
Out-Check 'wizard: a step left waiting too long -> stops' ($script:Wz.Now -eq 'Failed' -and $script:Wz.Result.Message -match 'too long')
$script:Wz = New-SimWizard; Step-Sim 0 0 5; $script:Wz.Cancel()
Out-Check 'wizard: Cancel -> stopped, nothing kept' ($script:Wz.Now -eq 'Failed' -and $script:Wz.Result.Message -match 'stopped' -and -not $script:Wz.Running)
$script:Wz.Dispose()

# 13l) Weapon-key crosshair switch: press edges only (fake keys; the timer is never started without a visible overlay)
$sl = [CrossSlots]::new($null); $sl.Vk = [int[]]@(0x31, 0x32, 0, 0x05, 0x09); $sl.On = $true
$script:KeyDown = @{}; $sl.FakeDown = [Func[int, bool]] { param($v) [bool]$script:KeyDown[$v] }
$script:Hits = @(); $sl.Add_Pressed({ $script:Hits += $sl.Slot })
$sl.Update()
Out-Check 'weapon keys: no overlay on screen -> not watching' (-not $sl.Running)
$r0 = $sl.Tick(); $script:KeyDown[0x32] = $true; $r1 = $sl.Tick(); $r2 = $sl.Tick()
Out-Check "weapon keys: slot 2 on press, not again while held ($r0, $r1, $r2)" ($r0 -eq -1 -and $r1 -eq 1 -and $r2 -eq -1 -and $script:Hits.Count -eq 1 -and $script:Hits[0] -eq 1)
$script:KeyDown[0x32] = $false; $script:KeyDown[0x05] = $true; $r3 = $sl.Tick(); $script:KeyDown[0x05] = $false; [void]$sl.Tick(); $script:KeyDown[0x32] = $true; $r4 = $sl.Tick()
Out-Check "weapon keys: Mouse 4 = slot 4, slot 2 again after release ($r3, $r4)" ($r3 -eq 3 -and $r4 -eq 1)
$script:KeyDown = @{}; [void]$sl.Tick(); $script:KeyDown[0] = $true; Out-Check 'weapon keys: an empty slot never fires' ($sl.Tick() -eq -1)
$sl.Dispose()

# 13m) Weapon slots from Fortnite's keys: filled on the first visit only when no slot key was set (key reading stubbed)
. (Join-Path $Root 'plugins\fortnite\core\FortniteKeys.ps1')
& {
    function Read-FortniteKeyBindings { [pscustomobject]@{ Ok = $true; Message = 'Found 4 of 28 keys.'; Keys = @{ slot1 = [pscustomobject]@{ Vk = 0x31; Label = '1 (&)' }; slot2 = [pscustomobject]@{ Vk = 0x32; Label = '2' }; slot3 = [pscustomobject]@{ Vk = 0x05; Label = 'Mouse 4' }; slot4 = [pscustomobject]@{ Vk = 0x34; Label = '4' } } } }
    function Save-Store { $script:SavedKeys++ }
    $script:SavedKeys = 0; $script:CrossKeys = $null
    $script:Store.settings | Add-Member -NotePropertyName crossSlots -NotePropertyValue @() -Force
    Initialize-CrossKeys
    $sl = Get-CrossSlotList
    Out-Check "first visit: slots 1-4 filled from Fortnite, slot 5 left empty ($(($sl | ForEach-Object { $_.vk }) -join ','))" ($sl[0].vk -eq 0x31 -and $sl[2].vk -eq 5 -and $sl[2].text -eq 'Mouse 4' -and $sl[4].vk -eq 0 -and $script:SavedKeys -eq 1)
    $script:Store.settings.crossSlots = @([pscustomobject]@{ vk = 0x46; text = 'F'; item = 'Dot' }); $script:CrossKeys = $null
    Initialize-CrossKeys
    Out-Check "keys the player set are never replaced by the first-visit fill" ((Get-CrossSlotList)[0].vk -eq 0x46 -and $script:SavedKeys -eq 1)
    $f = Get-CrossSlotsFilled (Get-CrossSlotList) $script:CrossKeys
    Out-Check "Fill slots from Fortnite: keys replaced, chosen crosshairs kept" ($f[0].vk -eq 0x31 -and $f[0].item -eq 'Dot' -and $f[4].vk -eq 0)
    $script:CrossKeys = $null
}

# 12) The studio, off-screen (never shown): two parts, library, reactions, editor, undo
[Th]::LoadFonts((Join-Path $Root 'assets\fonts'))
$st = New-Object CrossStudio; $st.Size = New-Object Drawing.Size 840, 656
$st.CreateControl()
$st.LoadDoc((New-Object CrossDoc))
Out-Check 'studio header: On / Off pill (ModuleSwitch) 96 x 32 at y 27, words On and Off, off by default' ($st.ModuleSwitch -is [CrossPill] -and $st.ModuleSwitch.OnText -eq 'On' -and $st.ModuleSwitch.OffText -eq 'Off' -and -not $st.ModuleSwitch.Checked -and $st.ModuleSwitch.Width -eq 96 -and $st.ModuleSwitch.Height -eq 32 -and $st.ModuleSwitch.Top -eq 27)
Out-Check 'studio header: "Only while playing" switch right after the pill, off by default' ($st.OnlyPlayingSwitch -is [TToggle] -and $st.OnlyPlayingSwitch.Text -eq 'Only while playing' -and -not $st.OnlyPlayingSwitch.Checked -and $st.OnlyPlayingSwitch.Left -gt $st.ModuleSwitch.Right)
$pillN = 0; $st.ModuleSwitch.add_CheckedChanged({ $script:pillN++ }); $st.ModuleSwitch.Checked = $true; $st.ModuleSwitch.Checked = $true; $st.ModuleSwitch.Checked = $false
Out-Check 'studio header: the pill raises CheckedChanged once per change (a drop-in for the old switch)' ($script:pillN -eq 2 -and -not $st.ModuleSwitch.Checked)
Out-Check 'studio header: Presets | Editor tabs on the right of the pill, no Show crosshair switch in the bottom bar' ($st.ViewSwitch.Left -gt $st.ModuleSwitch.Right -and $st.ViewSwitch.Right -le $st.Width - 30 -and -not ($st.Controls | Where-Object { $_ -is [TToggle] -and $_.Text -eq 'Show crosshair' }))
Out-Check 'studio: Presets | Editor, Presets first' ($st.View -eq 0 -and $st.ViewSwitch.Items.Count -eq 2 -and $st.ViewSwitch.Items[0] -eq 'Presets' -and $st.ViewSwitch.Items[1] -eq 'Editor')
Out-Check "studio: 12 ready-made crosshairs, the shapes players use ($($st.ReadyCount))" ($st.ReadyCount -eq 12 -and @(0..11 | ForEach-Object { $st.ReadyName($_) }) -notcontains 'Brackets')
Out-Check 'ready-made library: every name builds, old saved names still build too' (@(0..11 | Where-Object { $st.ReadyDoc($_).Layers.Count -ge 1 }).Count -eq 12 -and [CrossTemplates]::Build('Scope').Count -eq 3 -and [CrossTemplates]::Build('Smiley').Count -eq 4)
$st.ApplyReadyMade(4)
Out-Check 'ready-made Circle: layers, small ring (<= 20 px), selected' ($st.Doc.Mode -eq 0 -and $st.IsReadyMade(4) -and $st.Doc.Extent() -le 10)
$st.SimpleSet('color', 0, [Drawing.Color]::FromArgb(255, 60, 60), $null)
Out-Check 'quick colour paints every shape' (@($st.Doc.Layers | Where-Object { $_.Color.ToArgb() -ne [Drawing.Color]::FromArgb(255, 60, 60).ToArgb() }).Count -eq 0)
$v = 0; $mn = 0; $mx = 0
[void]$st.SimpleGet('size', [ref]$v, [ref]$mn, [ref]$mx); $before = $v
$st.SimpleSet('size', $before + 4, [Drawing.Color]::Empty, 'k1')
$ring = @($st.Doc.Layers | Where-Object { $_.Type -eq 'circle' })[0]; $dt = @($st.Doc.Layers | Where-Object { $_.Type -eq 'dot' })[0]
Out-Check "quick size grows the ring, keeps the centre dot ($before -> $($ring.Width))" ($ring.Width -eq $before + 4 -and (-not $dt -or $dt.Size -le 3))
$st.ApplyReadyMade(0); $st.SimpleSet('gap', 9, [Drawing.Color]::Empty, $null); $st.SimpleSet('thick', 3, [Drawing.Color]::Empty, $null)
Out-Check 'quick gap / thickness change the cross' ($st.Doc.Layers[0].Gap -eq 9 -and $st.Doc.Layers[0].Thickness -eq 3)
$st.SetReactKind('shoot')
Out-Check 'reactive behaviour picked from the list, kept when another ready-made is picked' ($st.Doc.RKind -eq 'shoot' -and $st.Doc.RShoot) 
$st.ApplyReadyMade(2); Out-Check '... still "Grows when you shoot" after picking Dot' ($st.Doc.RKind -eq 'shoot')
$pc = $st.PresetCanvas; $pc.Fit(); $L0 = $pc.Shown.Extent()
for ($i = 0; $i -lt 3; $i++) { $pc.Step(16) }
Out-Check 'preview runs the reaction demo on the Presets canvas' ([CrossReact]::On($st.Doc))
$cd = New-Object CrossDoc; $cd.Mode = 1; [ClassicPresets]::Apply($cd, 0); $st.ApplyShared($cd)
$st.SimpleSet('size', 12, [Drawing.Color]::Empty, $null); $st.SimpleSet('outline', 0, [Drawing.Color]::Empty, $null)
Out-Check 'an old classic crosshair stays classic in Presets (draws the same), quick controls drive it' ($st.Doc.Mode -eq 1 -and $st.Doc.CArm -eq 12 -and -not $st.Doc.COutline)
$saved = $st.Doc.Clone()
$st.SetSaved([string[]]@('Mine'), [CrossDoc[]]@($saved))
Out-Check 'my crosshair recognised as the current one' ($st.SavedCount -eq 1 -and $st.IsSaved(0))
$st.ApplyReadyMade(0); Out-Check 'another crosshair -> not the saved one' (-not $st.IsSaved(0))
$st.Library.ClickItem(1, 0, 0); Out-Check 'click on my crosshair brings it back' ($st.IsSaved(0) -and $st.Doc.Mode -eq 1)
$st.SetView(1)
Out-Check 'Editor: an old classic crosshair becomes equivalent layers (one undo step)' ($st.View -eq 1 -and $st.Doc.Mode -eq 0 -and $st.Doc.Layers.Count -ge 1 -and $st.UndoCount -ge 1)
$n0 = $st.Doc.Layers.Count
foreach ($ty in 'line', 'dot', 'circle', 'arc', 'rect', 'triangle', 'chevron', 'text') { $st.AddLayer($ty) }
Out-Check "Editor: every shape tool adds a layer ($n0 -> $($st.Doc.Layers.Count))" ($st.Doc.Layers.Count -eq $n0 + 8 -and $st.SelLayer.Type -eq 'text')
$st.EditSel($null, [Action[CrossLayer]] { param($l) $l.Copies = 3 }, $true)
Out-Check 'Editor: mirror copies on the selected layer' ($st.SelLayer.Copies -eq 3)
$st.MoveSelected(-1); $i = $st.Selected
Out-Check 'Editor: reorder down' ($st.Doc.Layers[$i].Type -eq 'text' -and $st.Doc.Layers[$i + 1].Type -eq 'chevron')
$st.DuplicateSelected(); Out-Check 'Editor: duplicate' ($st.SelLayer.Name -match 'copy$' -and $st.SelLayer.Copies -eq 3)
$st.ToggleVisible($st.Selected); Out-Check 'Editor: hide' (-not $st.SelLayer.Visible)
$c0 = $st.Doc.Layers.Count; $st.DeleteSelected(); Out-Check 'Editor: delete' ($st.Doc.Layers.Count -eq $c0 - 1)
$st.Select(1); $before = $st.SelLayer.X; $st.MoveLayer(1, 7, -3, 'drag1'); $st.MoveLayer(1, 9, -3, 'drag1')
Out-Check 'Editor: a drag is one undo step' ($st.SelLayer.X -eq 9)
$st.Undo(); Out-Check '... undo puts it back' ($st.Doc.Layers[1].X -eq $before)
$st.Nudge(1, 0); $st.Nudge(1, 0); $u1 = $st.UndoCount
for ($i = 0; $i -lt 30; $i++) { $st.EditSel($null, [Action[CrossLayer]] { param($l) $l.Y = $l.Y + 1 }, $false) }
Out-Check "arrow nudges in a row = one step; undo keeps 20 steps ($($st.UndoCount))" ($st.UndoCount -eq 20 -and $u1 -ge 1)
$st.ShowTab(1); $st.EditDoc($null, [Action[CrossDoc]] { param($x) $x.RMove = $true; $x.RShoot = $false; $x.RAim = $false; $x.RKind = 'custom'; $x.RWhat = 2; $x.REase = 2 })
Out-Check 'Editor reacts: triggers, what changes, curve' ($st.Doc.RWhat -eq 2 -and $st.Doc.REase -eq 2 -and [CrossReact]::KindOf($st.Doc) -eq 'move')
$st.ShowTab(2); $st.SetFortniteNote('Copied Fortnite''s look dead zone: 15 %.'); $st.SetCurveInfo($true, 'Smooth')
Out-Check 'Stick tab: Fortnite note and curve shown' ($st.Stick.NoteText -match '15 %' -and $st.CurveOn)
$st.Stick.SetFortnite($true, $false, $true, 'Look dead zone 15 %. Tweak zone 22 % (15 + 7 overlap), always. Max offset 0.28 % of the game height. Read 20:54. Calibrated on screen (1440x1080): the measure is used.', $true, 22, 0, 28, 100)
$kv = $st.Stick.SummaryTable
Out-Check "Stick tab: Fortnite's values are key / value rows ($($kv.RowCount))" ($kv.RowCount -eq 6 -and $kv.Key(0) -eq 'Dead zone' -and $kv.Value(0) -eq '15%' -and $kv.Key(1) -eq 'Tweak zone' -and $kv.Value(1) -eq '22%' -and $kv.Key(2) -eq 'Max offset' -and $kv.Value(2) -match '^\d+ px$' -and $kv.Key(4) -eq 'Read at' -and $kv.Value(4) -eq '20:54' -and $kv.Key(5) -eq 'Calibrated')
$st.Stick.SetFortnite($true, $false, $false, '', $true, 33, 0, 0, 0)
Out-Check 'Stick tab: no reading = one plain sentence, no table' ($kv.RowCount -eq 0 -and $st.Stick.SummaryText -match 'not found')
$okBg = $true
foreach ($bg in 0..([CrossBg]::Names.Length - 1)) {
    $st.SetBackground($bg)
    foreach ($vw in 0, 1) {
        $st.SetView($vw)
        $bm = New-Object Drawing.Bitmap 840, 656; $st.DrawToBitmap($bm, (New-Object Drawing.Rectangle 0, 0, 840, 656))
        if ($Work) { $bm.Save((Join-Path $Work "studio-v$vw-bg$bg.png"), [Drawing.Imaging.ImageFormat]::Png) }
        $bm.Dispose()
    }
    if ($st.Background -ne $bg) { $okBg = $false }
}
Out-Check 'studio: both parts render off-screen on every background' $okBg
$st.ResetMode(); Out-Check 'Start over -> the green Classic cross, no reaction' ($st.IsReadyMade(0) -and $st.Doc.RKind -eq 'none' -and $st.Doc.Layers[0].Color.ToArgb() -eq [Drawing.Color]::FromArgb(0, 255, 120).ToArgb())
$st.SetStatus('Waiting', 'Shows up when you play.', 2)
Out-Check 'studio: status line set' ($st.StatusText -eq 'Waiting' -and $st.StatusTone -eq 2)
$st.Dispose()

# 14) Drift counter (src\ui\DriftFix.cs): resting offset taken away, ignore zone, full travel kept, per slot, off = untouched
[DriftFix]::Reset()
$o1 = [single]0; $o2 = [single]0
[DriftFix]::Apply(0.07, -0.03, 0, [ref]$o1, [ref]$o2)
Out-Check 'drift counter: switched off, the stick is untouched' ($o1 -eq [single]0.07 -and $o2 -eq [single]-0.03)
[DriftFix]::On = $true; [DriftFix]::Set(0, 0.07, -0.03, 0.04)
[DriftFix]::Apply(0.07, -0.03, 0, [ref]$o1, [ref]$o2)
Out-Check 'drift counter: the resting spot reads as zero' ($o1 -eq 0 -and $o2 -eq 0)
[DriftFix]::Apply(0.09, -0.03, 0, [ref]$o1, [ref]$o2)
Out-Check 'drift counter: a wobble inside the ignore zone reads as zero' ($o1 -eq 0 -and $o2 -eq 0)
[DriftFix]::Apply(1.0, 0.0, 0, [ref]$o1, [ref]$o2)
Out-Check "drift counter: full push stays a full push ($([math]::Round($o1, 3)))" ($o1 -gt 0.97 -and $o1 -le 1.0 -and [math]::Abs($o2) -lt 0.05)
[DriftFix]::Apply(-1.0, 0.0, 0, [ref]$o1, [ref]$o2)
Out-Check 'drift counter: the opposite full push never goes past 1' ([math]::Sqrt($o1 * $o1 + $o2 * $o2) -le 1.0001 -and $o1 -lt -0.95)
[DriftFix]::Apply(0.5, 0.0, 0, [ref]$o1, [ref]$o2)
Out-Check "drift counter: half push is a little less than half ($([math]::Round($o1, 3)))" ($o1 -gt 0.38 -and $o1 -lt 0.5)
[DriftFix]::DefaultIgnore = 0.05
[DriftFix]::Apply(0.04, 0.0, 2, [ref]$o1, [ref]$o2)
Out-Check 'drift counter: an unmeasured pad ignores the default zone' ($o1 -eq 0 -and $o2 -eq 0)
[DriftFix]::Apply(0.5, 0.0, 2, [ref]$o1, [ref]$o2)
Out-Check 'drift counter: an unmeasured pad has no offset taken away' ($o1 -gt 0.4)
[DriftFix]::Set(3, 9, -9, 9)
$bad = $false; try { [DriftFix]::Set(7, 1, 1, 1) } catch { $bad = $true }
Out-Check 'drift counter: values are clamped (offset 0.5, zone 0.2), a bad slot is ignored' ([DriftFix]::OffX[3] -eq [single]0.5 -and [DriftFix]::OffY[3] -eq [single]-0.5 -and [DriftFix]::Ignore[3] -eq [single]0.2 -and -not $bad)
$srcLive = [IO.File]::ReadAllText((Join-Path $Root 'src\ui\CrossLive.cs'))
Out-Check 'drift counter: CrossFollow.Tick runs the stick through DriftFix.Apply' ($srcLive -match 'DriftFix\.Apply\(sx, sy, -1')
[DriftFix]::Reset()

# 15) Decor entrance / exit maths (DecorFx.AtEx): fade, slide from each side, pop, exit wins, durations
$al = [single]0; $dx = [single]0; $dy = [single]0; $sc = [single]0; $hu = [single]0
[DecorFx]::AtEx(1, 400, 0, 300, -1, 0, 0, 1, 0, [ref]$al, [ref]$dx, [ref]$dy, [ref]$sc, [ref]$hu); $a0 = $al
[DecorFx]::AtEx(1, 400, 0, 300, -1, 0, 200, 1, 0, [ref]$al, [ref]$dx, [ref]$dy, [ref]$sc, [ref]$hu); $aMid = $al
[DecorFx]::AtEx(1, 400, 0, 300, -1, 0, 400, 1, 0, [ref]$al, [ref]$dx, [ref]$dy, [ref]$sc, [ref]$hu)
Out-Check "fade in: 0 at the start, rising, 1 at the end of enterMs ($([math]::Round($a0,2)) $([math]::Round($aMid,2)) $al)" ($a0 -eq 0 -and $aMid -gt 0.5 -and $aMid -lt 1 -and $al -eq 1)
foreach ($t in @(@(0, 0, 1), @(1, 0, -1), @(2, -1, 0), @(3, 1, 0))) {
    [DecorFx]::AtEx(2, 400, 0, 300, -1, 0, 0, 1, $t[0], [ref]$al, [ref]$dx, [ref]$dy, [ref]$sc, [ref]$hu)
    $sx = [math]::Sign($dx); $sy = [math]::Sign($dy)
    [DecorFx]::AtEx(2, 400, 0, 300, -1, 0, 500, 1, $t[0], [ref]$al, [ref]$dx, [ref]$dy, [ref]$sc, [ref]$hu)
    Out-Check "slide in from side $($t[0]): starts offset toward that side ($($t[1]),$($t[2])), ends at rest" ($sx -eq $t[1] -and $sy -eq $t[2] -and $dx -eq 0 -and $dy -eq 0 -and $al -eq 1)
}
[DecorFx]::AtEx(3, 400, 0, 300, -1, 0, 0, 1, 0, [ref]$al, [ref]$dx, [ref]$dy, [ref]$sc, [ref]$hu); $s0 = $sc
[DecorFx]::AtEx(3, 400, 0, 300, -1, 0, 400, 1, 0, [ref]$al, [ref]$dx, [ref]$dy, [ref]$sc, [ref]$hu)
Out-Check "pop in: starts small ($([math]::Round($s0,2))), ends at 1" ($s0 -lt 0.7 -and $sc -eq 1)
[DecorFx]::AtEx(0, 400, 1, 300, 0, 0, 5000, 1, 0, [ref]$al, [ref]$dx, [ref]$dy, [ref]$sc, [ref]$hu); $e0 = $al
[DecorFx]::AtEx(0, 400, 1, 300, 150, 0, 5000, 1, 0, [ref]$al, [ref]$dx, [ref]$dy, [ref]$sc, [ref]$hu); $e1 = $al
[DecorFx]::AtEx(0, 400, 1, 300, 300, 0, 5000, 1, 0, [ref]$al, [ref]$dx, [ref]$dy, [ref]$sc, [ref]$hu)
Out-Check "fade out: 1, falling, 0 at the end of exitMs ($e0 $([math]::Round($e1,2)) $al)" ($e0 -eq 1 -and $e1 -lt 1 -and $e1 -gt 0 -and $al -eq 0)
[DecorFx]::AtEx(2, 400, 2, 300, 300, 0, 5000, 1, 3, [ref]$al, [ref]$dx, [ref]$dy, [ref]$sc, [ref]$hu)
Out-Check "slide out to the right: ends transparent and moved right ($dx)" ($al -eq 0 -and $dx -gt 0 -and $dy -eq 0)
[DecorFx]::AtEx(0, 400, 0, 300, 100, 0, 5000, 1, 0, [ref]$al, [ref]$dx, [ref]$dy, [ref]$sc, [ref]$hu)
Out-Check 'exit none: the item just stays (alpha 1)' ($al -eq 1)
[DecorFx]::AtEx(1, 400, 1, 300, 100, 0, 100, 1, 0, [ref]$al, [ref]$dx, [ref]$dy, [ref]$sc, [ref]$hu)
Out-Check 'leaving wins over an entrance still running' ($al -lt 1 -and $al -gt 0.5)
Out-Check 'Busy: an entrance of 1500 ms is busy at 1000 ms, not at 1600; idle effects always' ([DecorFx]::Busy(1, 1500, 0, 1000) -and -not [DecorFx]::Busy(1, 1500, 0, 1600) -and [DecorFx]::Busy(0, 450, 1, 99999) -and -not [DecorFx]::Busy(0, 450, 0, 0))
Out-Check 'DecorWindow: exit API present (HideAnimated, CancelExit, Exiting)' ($null -ne [DecorWindow].GetMethod('HideAnimated') -and $null -ne [DecorWindow].GetMethod('CancelExit') -and $null -ne [DecorWindow].GetProperty('Exiting'))

# 16) Pad hub soak (off-screen): thousands of reads from the UI thread never stall, one hub thread, no leak, reconnect works
[PadScan]::Fake = $null; [PadScan]::Reset()
$gp = [PadScan+GP]; $g0 = New-Object $gp
$ls = [single]0; $lt = [single]0; $a = [single]0; $b = [single]0; $c = [single]0; $d = [single]0
$snap = New-Object InputSnapshot
[GC]::Collect(); [GC]::WaitForPendingFinalizers(); [GC]::Collect()
$mem0 = [GC]::GetTotalMemory($true); $h0 = [Diagnostics.Process]::GetCurrentProcess().HandleCount; $th0 = [Diagnostics.Process]::GetCurrentProcess().Threads.Count
$maxMs = 0.0; $sw = [Diagnostics.Stopwatch]::new(); $t0 = [Diagnostics.Stopwatch]::StartNew()
for ($i = 0; $i -lt 6000; $i++) {
    $sw.Restart()
    switch ($i % 4) {
        0 { [void][PadScan]::ReadAll([ref]$a, [ref]$b, [ref]$c, [ref]$d, [ref]$ls, [ref]$lt) }
        1 { [void][PadProbe]::Read([ref]$a, [ref]$b, [ref]$c, [ref]$d) }
        2 { [void][PadReader]::Read($snap) }
        3 { $x = New-Object $gp; [void][PadScan]::Read([ref]$x) }
    }
    $ms = $sw.Elapsed.TotalMilliseconds; if ($ms -gt $maxMs) { $maxMs = $ms }
    if (($i % 50) -eq 0) { Start-Sleep -Milliseconds 2 }
}
Out-Check "hub soak: 6000 reads, slowest single read $([math]::Round($maxMs,1)) ms (limit 50 ms; the UI thread never waits for XInput)" ($maxMs -lt 50)
Out-Check "hub soak: exactly one hub thread was started ($([PadScan]::ThreadsStarted)) and it keeps polling ($([PadScan]::Polls) polls)" ([PadScan]::ThreadsStarted -eq 1 -and [PadScan]::Polls -gt 5)
[GC]::Collect(); [GC]::WaitForPendingFinalizers(); [GC]::Collect()
$mem1 = [GC]::GetTotalMemory($true); $h1 = [Diagnostics.Process]::GetCurrentProcess().HandleCount; $th1 = [Diagnostics.Process]::GetCurrentProcess().Threads.Count
Out-Check "hub soak: managed memory stays flat (+$([int](($mem1 - $mem0) / 1024)) KB, limit 4096)" (($mem1 - $mem0) -lt 4MB)
Out-Check "hub soak: handles ($h0 -> $h1) and threads ($th0 -> $th1) do not grow" (($h1 - $h0) -lt 100 -and ($th1 - $th0) -le 3)
# the hub thread ends by itself a few seconds after the last read and restarts on demand (no thread left behind)
Start-Sleep -Milliseconds 3600
[void][PadScan]::ReadAll([ref]$a, [ref]$b, [ref]$c, [ref]$d, [ref]$ls, [ref]$lt); Start-Sleep -Milliseconds 300
Out-Check "hub: idle thread ends and restarts on the next read (started $([PadScan]::ThreadsStarted) times, still one at a time)" ([PadScan]::ThreadsStarted -eq 2)
# reconnect with a fake pad (synchronous path): unplugged slot reads false, plugging back reads true, never throws
$script:slots = @{}; $script:clock = 0
[PadScan]::Reset(); [PadScan]::Clock = 0
[PadScan]::Fake = [Func[int, Nullable[PadScan+GP]]] { param($i) if ($script:slots.ContainsKey($i)) { [Nullable[PadScan+GP]]$script:slots[$i] } else { $null } }
$bad = 0; $okSeen = 0; $offSeen = 0
for ($i = 0; $i -lt 4000; $i++) {
    $script:clock += 16; [PadScan]::Clock = $script:clock
    if (($i % 400) -eq 0) { if ($script:slots.ContainsKey(2)) { $script:slots.Remove(2) } else { $script:slots[2] = New-Object $gp } }
    try { if ([PadScan]::ReadAll([ref]$a, [ref]$b, [ref]$c, [ref]$d, [ref]$ls, [ref]$lt)) { $okSeen++ } else { $offSeen++ } } catch { $bad++ }
}
Out-Check "pad reconnect soak: 4000 ticks, no exception, both states seen (on $okSeen, off $offSeen, errors $bad)" ($bad -eq 0 -and $okSeen -gt 500 -and $offSeen -gt 500)
$sw2 = [Diagnostics.Stopwatch]::StartNew(); for ($i = 0; $i -lt 20000; $i++) { $script:clock += 16; [PadScan]::Clock = $script:clock; [void][PadScan]::ReadAll([ref]$a, [ref]$b, [ref]$c, [ref]$d, [ref]$ls, [ref]$lt) }
Out-Check "per-tick cost: 20000 fake reads in $($sw2.ElapsedMilliseconds) ms" ($sw2.ElapsedMilliseconds -lt 4000)
[PadScan]::Fake = $null; [PadScan]::Clock = -1; [PadScan]::Reset()
$srcLive2 = [IO.File]::ReadAllText((Join-Path $Root 'src\ui\CrossLive.cs'))
Out-Check 'CrossFollow: the timer interval is only set when it changes' ($srcLive2 -match 'if \(tm\.Interval != want\)')

# 17) Controller line-art (src\ui\PadArt.cs): four layouts, live state, styles, rainbow clock, cost per frame, no leak
function New-ArtRenderer([int]$Opt, [int]$Preset) {
    $p = [PadArt]::PresetAt($Preset); $r = New-Object OverlayRenderer; $r.Art = $true
    $r.ConfigureAll(3, 0, $Opt, '', $false, 100, 100, 6, 4, 3, $p.BorderW, 2, 100, $p.Fill, $p.Border, $p.Label, $p.FillOn, $p.LabelOn, $p.FillA, 100, 100, 100, 100)
    $r.ArtFill = $p.ArtFill; return $r
}
function Get-ArtBmp($R, $S, [double]$Clock = 0) { $R.Snap($S); $b = $R.RenderBitmap($S, [Drawing.Color]::Transparent, $Clock); return $b }
function Test-BmpDiff($A, $B) { $n = 0; for ($y = 0; $y -lt $A.Height; $y += 2) { for ($x = 0; $x -lt $A.Width; $x += 2) { if ($A.GetPixel($x, $y).ToArgb() -ne $B.GetPixel($x, $y).ToArgb()) { $n++ } } }; return $n }
Out-Check 'pad art: layouts Xbox, PlayStation, Switch Pro, Generic and four looks' (($([PadArt]::Layouts) -join ',') -eq 'Xbox,PlayStation,Switch Pro,Generic' -and ($([PadArt]::PresetNames) -join ',') -eq 'Neon outline,Filled,Minimal,Rainbow')
$s0 = New-Object InputSnapshot; $s0.PadOn = $true
for ($o = 0; $o -lt 4; $o++) {
    $r = New-ArtRenderer $o 0
    $b = Get-ArtBmp $r $s0
    $ink = 0; for ($y = 0; $y -lt $b.Height; $y += 2) { for ($x = 0; $x -lt $b.Width; $x += 2) { if ($b.GetPixel($x, $y).A -gt 40) { $ink++ } } }
    $corner = $b.GetPixel(1, 1).A
    Out-Check "pad art $([PadArt]::Layouts[$o]): size $($r.PixelSize.Width)x$($r.PixelSize.Height), drawn ($ink samples), corner transparent ($corner), no filled box" ($ink -gt 400 -and $corner -eq 0 -and $r.PixelSize.Width -eq 302 -and $r.PixelSize.Height -eq 230 -and $ink -lt 4500)
    $b.Dispose()
    $sA = New-Object InputSnapshot; $sA.PadOn = $true; $sA.Buttons = 0x1000
    $b1 = Get-ArtBmp $r $s0; $r2 = New-ArtRenderer $o 0; $b2 = Get-ArtBmp $r2 $sA
    Out-Check "pad art $([PadArt]::Layouts[$o]): pressing A lights it up" ((Test-BmpDiff $b1 $b2) -gt 10)
    $sS = New-Object InputSnapshot; $sS.PadOn = $true; $sS.LX = 1.0; $sS.LY = 0.0
    $r3 = New-ArtRenderer $o 0; $b3 = Get-ArtBmp $r3 $sS
    Out-Check "pad art $([PadArt]::Layouts[$o]): the stick dot follows the stick value" ((Test-BmpDiff $b1 $b3) -gt 20)
    $sT = New-Object InputSnapshot; $sT.PadOn = $true; $sT.LT = 1.0
    $r4 = New-ArtRenderer $o 0; $b4 = Get-ArtBmp $r4 $sT
    Out-Check "pad art $([PadArt]::Layouts[$o]): the trigger shows as a filling bar" ((Test-BmpDiff $b1 $b4) -gt 10)
    $b1.Dispose(); $b2.Dispose(); $b3.Dispose(); $b4.Dispose()
}
# fill styles differ, thicker outline = more ink, rainbow follows the clock (and a fixed colour does not)
$rN = New-ArtRenderer 0 0; $rF = New-ArtRenderer 0 1; $bN = Get-ArtBmp $rN $s0; $bF = Get-ArtBmp $rF $s0
Out-Check 'pad art: Neon is an outline only (centre clear), Filled paints the body' ($bN.GetPixel(162, 100).A -lt 5 -and $bF.GetPixel(162, 100).A -gt 100)
$rR = New-ArtRenderer 0 3; $bR0 = $rR.RenderBitmap($s0, [Drawing.Color]::Transparent, 0.0); $bR1 = $rR.RenderBitmap($s0, [Drawing.Color]::Transparent, 1.7)
Out-Check 'pad art: Rainbow changes with the shared clock, Neon does not' ((Test-BmpDiff $bR0 $bR1) -gt 50 -and $rR.HasRainbow -and -not $rN.HasRainbow)
$rR2 = New-ArtRenderer 0 3; $bR2 = $rR2.RenderBitmap($s0, [Drawing.Color]::Transparent, 1.7)
Out-Check 'pad art: two rainbow overlays on the same clock are identical (in sync)' ((Test-BmpDiff $bR1 $bR2) -eq 0)
$rN.BorderW = 40; $bN2 = Get-ArtBmp $rN $s0
Out-Check 'pad art: the outline thickness option changes the drawing' ((Test-BmpDiff $bN $bN2) -gt 100)
$rH = New-ArtRenderer 0 0; $rH.Hide = 'LS,RS'; $rH.Build(); $bH = Get-ArtBmp $rH $s0
Out-Check 'pad art: hidden parts are not drawn' ((Test-BmpDiff $bN $bH) -gt 50)
$rP = New-ArtRenderer 1 0; $okR = $true; foreach ($e in $rP.Elems) { if ($e.Id -in 'A', 'LS', 'LT', 'DU') { if ($e.R.Width -le 0) { $okR = $false } } }
Out-Check 'pad art: elements are placed for the key picker (rectangles set)' $okR
foreach ($bb in $bN, $bF, $bR0, $bR1, $bR2, $bN2, $bH) { $bb.Dispose() }
# proportions of the line art (normalised box, traced on the reference drawings): see PadArt.Part / GripDepth
function Get-ArtPart([int]$Opt, [string]$Id) { $cx = 0.0; $cy = 0.0; $w = 0.0; $h = 0.0; if (-not [PadArt]::Part($Opt, $Id, [ref]$cx, [ref]$cy, [ref]$w, [ref]$h)) { return $null }; [pscustomobject]@{ X = $cx; Y = $cy; W = $w; H = $h } }
function Test-Near($A, $B, $Tol) { [math]::Abs($A - $B) -le $Tol }
Out-Check 'pad art: the body (below the trigger strip) is 1.5 : 1' (Test-Near ([PadArt]::W / [double][PadArt]::BodyH) 1.5 0.02)
foreach ($o in 0, 1) {
    $n = [PadArt]::Layouts[$o]; $ls = Get-ArtPart $o 'LS'; $rs = Get-ArtPart $o 'RS'
    $a = Get-ArtPart $o 'A'; $bb2 = Get-ArtPart $o 'B'; $xx = Get-ArtPart $o 'X'; $dl = Get-ArtPart $o 'DL'; $dr = Get-ArtPart $o 'DR'
    $dspan = if ($o -eq 0) { 0.14 } else { 0.17 }
    Out-Check "pad art $n`: stick ring is 15 to 17 % of the body width" ((Test-Near $ls.W 0.16 0.015) -and (Test-Near $rs.W 0.16 0.015))
    Out-Check "pad art $n`: face-button diamond spans about 21 % of the width" (Test-Near (($bb2.X - $xx.X) + $a.W) 0.21 0.02)
    Out-Check "pad art $n`: d-pad spans $dspan of the width" (Test-Near (($dr.X - $dl.X) + $dl.W) $dspan 0.015)
    Out-Check "pad art $n`: grips are about 30 % of the height" (Test-Near ([PadArt]::GripDepth($o)) 0.30 0.04)
    Out-Check "pad art $n`: ABXY on the right, sticks inside the body" ($a.X -gt 0.7 -and $ls.X -gt 0.15 -and $rs.X -lt 0.85)
    $lt = Get-ArtPart $o 'LT'; $rt = Get-ArtPart $o 'RT'; $lb = Get-ArtPart $o 'LB'; $rb = Get-ArtPart $o 'RB'
    Out-Check "pad art $n`: bumpers on the shoulders, triggers above them, mirrored" ((Test-Near ($lb.X + $rb.X) 1.0 0.005) -and (Test-Near ($lt.X + $rt.X) 1.0 0.005) -and ($lt.Y -lt $lb.Y) -and ($lb.X -lt 0.3) -and ($rb.X -gt 0.7))
}
$xl = Get-ArtPart 0 'LS'; $xr = Get-ArtPart 0 'RS'; $xd = Get-ArtPart 0 'DU'; $xa = Get-ArtPart 0 'A'; $xv = Get-ArtPart 0 'VIEW'; $xm = Get-ArtPart 0 'MENU'
Out-Check 'pad art Xbox: asymmetric, left stick upper-left, d-pad lower-left-centre, right stick lower-right, two small centre buttons' (($xl.Y -lt $xr.Y - 0.1) -and ($xl.X -lt 0.3) -and ($xr.X -gt 0.55) -and (-not (Test-Near ($xl.X + $xr.X) 1.0 0.1)) -and ($xd.X -lt $xr.X) -and ($xd.Y -gt $xl.Y) -and (Test-Near $xv.Y $xm.Y 0.005) -and ($xv.X -gt $xl.X) -and ($xm.X -lt $xa.X))
$pl = Get-ArtPart 1 'LS'; $pr = Get-ArtPart 1 'RS'; $pd = Get-ArtPart 1 'DL'; $pb = Get-ArtPart 1 'B'; $pt = Get-ArtPart 1 'TOUCH'
Out-Check 'pad art PlayStation: sticks symmetric at the bottom centre, close together' ((Test-Near ($pl.X + $pr.X) 1.0 0.005) -and (Test-Near $pl.Y $pr.Y 0.005) -and ($pl.Y -gt 0.4) -and (($pr.X - $pl.X) -lt 0.35))
Out-Check 'pad art PlayStation: d-pad and face buttons at the same height, left and right, big touchpad top centre' ((Test-Near $pd.Y $pb.Y 0.01) -and ($pd.X -lt 0.3) -and ($pb.X -gt 0.7) -and (Test-Near $pt.X 0.5 0.005) -and ($pt.W -gt 0.3) -and ($pt.Y -lt $pl.Y))
# cost per frame and no leak over thousands of frames
$rC = New-ArtRenderer 1 3; $sC = New-Object InputSnapshot; $sC.PadOn = $true; $sC.Buttons = 0x1000; $sC.LX = 0.5; $sC.LY = 0.5; $sC.LT = 0.5; $rC.Snap($sC)
$bm = New-Object Drawing.Bitmap 330, 230; $gg = [Drawing.Graphics]::FromImage($bm)
for ($i = 0; $i -lt 50; $i++) { $gg.Clear([Drawing.Color]::Transparent); $rC.Draw($gg, 12, 12, $i * 0.03) }
[GC]::Collect(); [GC]::WaitForPendingFinalizers(); [GC]::Collect(); $m0 = [GC]::GetTotalMemory($true); $hh0 = [Diagnostics.Process]::GetCurrentProcess().HandleCount
$swA = [Diagnostics.Stopwatch]::StartNew()
for ($i = 0; $i -lt 2000; $i++) { $gg.Clear([Drawing.Color]::Transparent); $rC.Draw($gg, 12, 12, $i * 0.016) }
$perMs = $swA.Elapsed.TotalMilliseconds / 2000
[GC]::Collect(); [GC]::WaitForPendingFinalizers(); [GC]::Collect(); $m1 = [GC]::GetTotalMemory($true); $hh1 = [Diagnostics.Process]::GetCurrentProcess().HandleCount
Out-Check "pad art: 2000 rainbow frames, $([math]::Round($perMs, 2)) ms per frame (limit 6)" ($perMs -lt 6)
Out-Check "pad art: no leak over 2000 frames (memory +$([int](($m1 - $m0) / 1024)) KB, handles $hh0 -> $hh1)" (($m1 - $m0) -lt 2MB -and ($hh1 - $hh0) -lt 30)
$gg.Dispose(); $bm.Dispose()
# the overlay item: layouts 0..3, line-art on, looks set the colours (core functions, same process)
try {
    $script:App = @{ DataDir = (Join-Path $Work 'artdata') }; function Write-Log { }
    foreach ($f in 'Paths', 'Profile', 'Overlays') { . (Join-Path $Root "src\core\$f.ps1") }
    $ip = New-OverlayItem 'pad' ([pscustomobject]@{ opt = 9 }); $ik = New-OverlayItem 'kb' ([pscustomobject]@{ opt = 9 })
    Out-Check "pad overlay item: layout 0..3 (9 -> $($ip.opt)), line-art on by default, other overlays stay 0..1 ($($ik.opt))" ($ip.opt -eq 3 -and $ip.art -eq $true -and $ip.artFill -eq 1 -and $ik.opt -eq 1)
    $okP = $true; for ($i = 0; $i -lt 4; $i++) { [void](Set-OverArtPreset $ip $i); if ((Get-OverArtPresetIndex $ip) -ne $i) { $okP = $false } }
    Out-Check 'pad overlay item: each look is applied and recognised again' ($okP -and -not (Set-OverArtPreset $ip 9))
    Out-Check 'pad overlay item: the Rainbow look keeps an effect colour (shared clock)' ($ip.border -like 'fx:*' -and $ip.fillOn -like 'fx:*')
} catch { Out-Check "pad overlay item tests ran ($($_.Exception.Message))" $false }
