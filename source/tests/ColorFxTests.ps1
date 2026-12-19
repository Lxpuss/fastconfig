# Colour effects (gradient / cycle): model clamping, old 'rainbow' migration, share codes, and the C# sampling math.
# Dot-sourced by tests\Run-Tests.ps1 (uses Check, $tmp, $script:Root). The C# part runs in a child process (full compile like the app).

Write-Host "Couleurs : effets dégradé / cycle (modèle)" -ForegroundColor Cyan
Check 'fx : spec canonique conservée' ((ConvertTo-FxSpec 'fx:gc:1:5:6:1E6BFF,FF8A00:00D9FF,FF3B5C') -eq 'fx:gc:1:5:6:1E6BFF,FF8A00:00D9FF,FF3B5C')
Check 'fx : valeurs bornées (dir, vitesses, 4 stops max, couleurs invalides écartées)' ((ConvertTo-FxSpec ' FX:CXGF:9:99:-3:#ff0000,00ff00,zz,0000FF,FFFFFF,123456:#abcdef,01234g,fedcba,111111,222222,333333 ') -eq 'fx:gfc:2:10:1:FF0000,00FF00,0000FF,FFFFFF:ABCDEF,FEDCBA,111111,222222')
Check 'fx : moins de 2 couleurs -> listes par défaut' ((ConvertTo-FxSpec 'fx:g:0:4:4:FF0000:') -eq 'fx:g:0:4:4:FF8A00,FF2E88:00D9FF,FF3B5C')
Check 'fx : aucun effet -> drapeau "-"' ((ConvertTo-FxSpec 'fx::0:4:4:FF0000,00FF00:FF0000,00FF00') -eq 'fx:-:0:4:4:FF0000,00FF00:FF0000,00FF00')
Check 'fx : nombres douteux -> défauts' ((ConvertTo-FxSpec 'fx:g:NaN:abc:1e99:FF0000,00FF00:FF0000,00FF00') -eq 'fx:g:0:4:10:FF0000,00FF00:FF0000,00FF00')
Check 'fx : structure invalide refusée' ($null -eq (ConvertTo-FxSpec 'fx:g:0:4:FF0000,00FF00') -and $null -eq (ConvertTo-FxSpec ('fx:g:0:4:4:' + ('FF0000,' * 40) + ':FF0000,00FF00')) -and $null -eq (ConvertTo-FxSpec 42))
Check 'fx : normalisation idempotente' (@($script:FxPresets.Values | Where-Object { (ConvertTo-FxSpec $_) -ne $_ }).Count -eq 0)
Check 'couleur : effet invalide -> défaut du slot' ((ConvertTo-ColorSpec 'fx:junk' '#123456') -eq '#123456' -and (ConvertTo-ColorSpec 'fx:g:0:4:4:FF0000,00FF00:; calc' '#000000') -eq 'fx:g:0:4:4:FF0000,00FF00:00D9FF,FF3B5C')
Check 'migration : rainbow = preset Rainbow' ((ConvertTo-ColorSpec 'Rainbow' '#000000') -eq $script:FxPresets.Rainbow)
$lo = New-OverlayConfig ([pscustomobject]@{ wasd = [pscustomobject]@{ speed = 7; border = 'rainbow'; fillOn = 'RAINBOW'; label = 'fx:c:0:4:9:FF0000,00FF00:FF0000,0000FF' } })
Check 'migration : ancien rainbow garde sa vitesse (flow)' ($lo.wasd.border -eq (Get-FxRainbowSpec 7) -and $lo.wasd.fillOn -eq 'fx:gfs:0:7:4:FF2D2D,FFFF2D,2DFF2D,2D2DFF:FF2D2D,2D2DFF' -and $lo.wasd.label -eq 'fx:c:0:4:9:FF0000,00FF00:FF0000,0000FF')
Check 'moniteur : effet accepté, rainbow migré' ((Get-PerfLook ([pscustomobject]@{ perfColor = 'fx:gf:2:3:4:FF2BD6,00F0FF:FF2BD6,00F0FF' })).color -eq 'fx:gf:2:3:4:FF2BD6,00F0FF:FF2BD6,00F0FF' -and (Get-PerfLook ([pscustomobject]@{ perfColor = 'rainbow' })).color -eq $script:FxPresets.Rainbow)
$fxp = New-Profile -Name 'fx' -MOver $true -Over ([pscustomobject]@{ kb = [pscustomobject]@{ border = 'fx:gfc:2:9:2:1E6BFF,FF8A00,FFFFFF:00D9FF,FF3B5C,FFD60A' } })
$fxp2 = Import-ProfileCode (Export-ProfileCode $fxp)
Check 'effet dans le code de partage' ($fxp2.over.kb.border -eq 'fx:gfc:2:9:2:1E6BFF,FF8A00,FFFFFF:00D9FF,FF3B5C,FFD60A')
$evilFx = 'TRYHARD1:' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('{"name":"x","over":{"kb":{"border":"fx:gfcs:77:-9:1e9:FF0000,00FF00,0000FF,FFFFFF,000000,123456:$(calc)"},"wasd":{"fill":"fx:' + ('A' * 300) + '"}}}'))
$ef = Import-ProfileCode $evilFx
Check 'code malveillant : effet borné / rejeté' ($ef.over.kb.border -eq 'fx:gfcs:2:1:10:FF0000,00FF00,0000FF,FFFFFF:00D9FF,FF3B5C' -and $ef.over.wasd.fill -eq '#000000')

Write-Host "Couleurs : effets (C#, calculs et rendu)" -ForegroundColor Cyan
$inputs = @('fx:gc:1:5:6:1E6BFF,FF8A00:00D9FF,FF3B5C', ' FX:CXGF:9:99:-3:#ff0000,00ff00,zz,0000FF,FFFFFF,123456:#abcdef,01234g,fedcba,111111,222222,333333 ',
    'fx:g:0:4:4:FF0000:', 'fx::0:4:4:FF0000,00FF00:FF0000,00FF00', 'fx:g:NaN:abc:1e99:FF0000,00FF00:FF0000,00FF00', 'fx:g:0:4:FF0000,00FF00',
    'rainbow', 'fx:g:0:4:4:#  AB12,FF0000,00FF00:FF0000,00FF00', 'fx:g: 2.5 :3.5:4:FF0000,00FF00:FF0000,00FF00') + @($script:FxPresets.Values)
$inFile = Join-Path $tmp 'fx-inputs.json'; $psFile = Join-Path $tmp 'fx-ps.json'
[IO.File]::WriteAllText($inFile, (ConvertTo-Json @($inputs) -Compress), (New-Object Text.UTF8Encoding $false))
[IO.File]::WriteAllText($psFile, (ConvertTo-Json @($inputs | ForEach-Object { $r = ConvertTo-FxSpec $_; if ($null -eq $r) { '' } else { $r } }) -Compress), (New-Object Text.UTF8Encoding $false))
$fxScript = Join-Path $tmp 'fx-test.ps1'
@'
param($Root, $InFile, $PsFile)
. (Join-Path $Root 'src\core\Paths.ps1')   # Tx
$ErrorActionPreference = 'Stop'
$loader = [IO.File]::ReadAllText((Join-Path $Root 'src\native\Loader.ps1'))
$files = @([regex]::Matches($loader, "'(src\\[\w\\]+\.cs)'") | ForEach-Object { Join-Path $Root $_.Groups[1].Value })
Add-Type -Path $files -ReferencedAssemblies 'System.Windows.Forms','System.Drawing' -ErrorAction Stop
function T([string]$n, $c) { if ($c) { "ok|$n" } else { "FAIL|$n" } }
function Near($a, $b, [int]$tol = 2) { [Math]::Abs($a.R - $b.R) -le $tol -and [Math]::Abs($a.G - $b.G) -le $tol -and [Math]::Abs($a.B - $b.B) -le $tol }
$C = { param($h) [Drawing.Color]::FromArgb(255, [Convert]::ToInt32($h.Substring(0, 2), 16), [Convert]::ToInt32($h.Substring(2, 2), 16), [Convert]::ToInt32($h.Substring(4, 2), 16)) }
$ins = [IO.File]::ReadAllText($InFile) | ConvertFrom-Json; $exp = [IO.File]::ReadAllText($PsFile) | ConvertFrom-Json
$same = $true
for ($i = 0; $i -lt $ins.Count; $i++) { $n = [ColorFx]::Normalize($ins[$i]); if ($null -eq $n) { $n = '' }; if ($n -ne $exp[$i]) { $same = $false; "info|C# '$n' <> PS '$($exp[$i])' for '$($ins[$i])'" } }
T 'C# et PowerShell normalisent pareil (presets, bornes, invalides)' $same
$red = & $C 'FF0000'; $blue = & $C '0000FF'
$m = [ColorFx]::Lin(@($red, $blue), 0.5)
T 'dégradé : milieu de 2 stops' ($m.R -eq 128 -and $m.G -eq 0 -and $m.B -eq 128 -and ([ColorFx]::Lin(@($red, $blue), -1)).ToArgb() -eq $red.ToArgb() -and ([ColorFx]::Lin(@($red, $blue), 2)).ToArgb() -eq $blue.ToArgb())
$m3 = [ColorFx]::Lin(@($red, (& $C '00FF00'), $blue), 0.75)
T 'dégradé : 3 stops, 3/4 = milieu vert-bleu' ($m3.G -eq 128 -and $m3.B -eq 128 -and $m3.R -eq 0)
T 'cycle : boucle A -> B -> A, fondu adouci' (([ColorFx]::Loop(@($red, $blue), 0)).ToArgb() -eq $red.ToArgb() -and ([ColorFx]::Loop(@($red, $blue), 0.5)).ToArgb() -eq $blue.ToArgb() -and ([ColorFx]::Loop(@($red, $blue), 1.0)).ToArgb() -eq $red.ToArgb() -and (Near ([ColorFx]::Loop(@($red, $blue), 0.25)) $m 1) -and ([ColorFx]::Loop(@($red, $blue), 0.05)).R -gt 240)
T 'flow : motif triangle' ([ColorFx]::Tri(0.25) -eq 0.5 -and [ColorFx]::Tri(0.5) -eq 1 -and [ColorFx]::Tri(1.0) -eq 0 -and [ColorFx]::Tri(-0.25) -eq 0.5)
$g = [ColorFx]::Parse('fx:g:0:4:4:FF0000,0000FF:00FF00,FFFFFF')
T 'dégradé statique : bords = stops, pas animé' (($g.Eval(0, 5)).ToArgb() -eq $red.ToArgb() -and ($g.Eval(1, 5)).ToArgb() -eq $blue.ToArgb() -and -not $g.Animated)
$r4 = [ColorFx]::Rate(4)
$f = [ColorFx]::Parse('fx:gf:0:4:4:FF0000,0000FF:00FF00,FFFFFF')
T 'flow : t=0 identique au statique, puis le motif glisse' ((Near ($f.Eval(0.3, 0)) ($g.Eval(0.3, 0)) 1) -and (Near ($f.Eval(0, 1 / (2 * $r4))) $blue 1) -and $f.Animated)
$cy = [ColorFx]::Parse('fx:c:0:4:4:FF0000,0000FF:00FF00,FFFFFF')
T 'cycle seul : tout l''élément change, partout pareil' (($cy.Eval(0, 0)).G -eq 255 -and ($cy.Eval(0, 0.5 / $r4)).ToArgb() -eq [Drawing.Color]::White.ToArgb() -and ($cy.Eval(0.1, 0.3)).ToArgb() -eq ($cy.Eval(0.9, 0.3)).ToArgb())
$b = [ColorFx]::Parse('fx:gc:0:4:4:FF0000,0000FF:00FF00,FFFFFF')
T 'les deux : chaque stop suit les couleurs du cycle' (($b.Eval(0, 0)).ToArgb() -eq (& $C '00FF00').ToArgb() -and ($b.Eval(1, 0)).ToArgb() -eq [Drawing.Color]::White.ToArgb() -and ($b.Eval(0, 0.5 / $r4)).ToArgb() -eq [Drawing.Color]::White.ToArgb())
$sp = [ColorFx]::Parse([ColorFx]::RainbowSpec)
T 'Rainbow : spectre complet = ancienne teinte' ((Near ($sp.Eval(0.37, 0)) ([ColorMode]::Hue(0.37)) 1) -and (Near ($sp.Eval(0.5, 0)) ([ColorMode]::Hue(0.5)) 1) -and $sp.Spectrum -and $sp.Flow)
# smoothness (owner report: rainbow only flickers): sample every 16 ms, frame to frame the colour moves a little, never jumps,
# and even at the top speed the spectrum takes several seconds for a full turn
foreach ($spd in 1, 4, 10) {
    $fxs = [ColorFx]::Parse("fx:gfs:0:${spd}:4:FF2D2D,FFFF2D,2DFF2D,2D2DFF:FF2D2D,2D2DFF")
    $prev = $fxs.Eval(0.5, 0); $worst = 0
    for ($i = 1; $i -le 1250; $i++) {   # 20 s at 62.5 fps, one point on the strip
        $smp = $fxs.Eval(0.5, $i * 0.016)
        $worst = [Math]::Max($worst, [Math]::Max([Math]::Abs($smp.R - $prev.R), [Math]::Max([Math]::Abs($smp.G - $prev.G), [Math]::Abs($smp.B - $prev.B)))); $prev = $smp
    }
    T "Rainbow speed ${spd} : at most $worst / 255 per 16 ms frame, no blank or jumping frame" ($worst -le 10)
    $t0 = $fxs.Eval(0.5, 0); $turn = 0
    for ($i = 1; $i -le 2500; $i++) { $smp = $fxs.Eval(0.5, $i * 0.01); if ($smp.ToArgb() -eq $t0.ToArgb() -and $i -gt 20) { $turn = $i * 0.01; break } }
    T "Rainbow speed ${spd} : a full turn takes $turn s (3 s at least)" ($turn -eq 0 -or $turn -ge 3.0)
}
$slot = [ColorSlot]::Parse('rainbow', [Drawing.Color]::Black, 7)
T 'ancien "rainbow" : animé, vitesse reprise' ($slot.Rainbow -and $slot.Fx.GSpeed -eq 7 -and [ModeSwatches]::Norm(' RAINBOW ') -eq [ColorFx]::RainbowSpec)
[Th]::LowFx = $true
T 'mode efficacité : effet animé = première couleur fixe' (($cy.At(0.5, 3.3)).ToArgb() -eq (& $C '00FF00').ToArgb() -and ($f.At(0.9, 2)).ToArgb() -eq $red.ToArgb() -and -not $f.Spatial -and ($g.At(1, 0)).ToArgb() -eq $blue.ToArgb() -and $g.Spatial)
[Th]::LowFx = $false
# rendering: one frame, two separate spans -> continuous gradient (keys form one gradient)
$s2 = [ColorSlot]::Parse('fx:g:0:4:4:FF0000,0000FF:00FF00,FFFFFF', [Drawing.Color]::Black)
$fr = New-Object Drawing.RectangleF 0, 0, 200, 10
$bmp = New-Object Drawing.Bitmap 200, 10; $gr = [Drawing.Graphics]::FromImage($bmp)
foreach ($x in 0, 100) { $sp2 = New-Object Drawing.RectangleF $x, 0, 100, 10; $br = [FxPaint]::SlotBrush($s2, $fr, $sp2, 0, 1); $gr.FillRectangle($br, $sp2); $br.Dispose() }
$gr.Dispose()
$p0 = $bmp.GetPixel(1, 5); $p99 = $bmp.GetPixel(99, 5); $p100 = $bmp.GetPixel(100, 5); $p199 = $bmp.GetPixel(198, 5)
T "rendu : dégradé continu sur tout le cadre ($($p99.R),$($p100.R))" ($p0.R -gt 240 -and $p199.B -gt 240 -and [Math]::Abs($p99.R - $p100.R) -le 4 -and [Math]::Abs($p99.R - 127) -le 6)
$bmp.Dispose()
$sb = [FxPaint]::SlotBrush([ColorSlot]::Parse('#00FF00', [Drawing.Color]::Black), $fr, $fr, 0, 0.5)
T 'rendu : couleur unie = pinceau uni, opacité appliquée' ($sb -is [Drawing.SolidBrush] -and $sb.Color.A -eq 128); $sb.Dispose()
$o = New-Object OverlayRenderer
$o.Configure(1, $false, 0, 100, 100, 6, 4, '#000000', 'fx:g:0:4:4:FF0000,0000FF:00FF00,FFFFFF', '#FFFFFF', '#FFFFFF', '#000000')
$h1 = $o.HasRainbow
$o.Configure(1, $false, 0, 100, 100, 6, 4, '#000000', 'fx:c:0:4:4:FF0000,0000FF:00FF00,FFFFFF', '#FFFFFF', '#FFFFFF', '#000000')
T 'overlay : horloge seulement si un effet est animé' (-not $h1 -and $o.HasRainbow)
$bm = $o.RenderBitmap((New-Object InputSnapshot), [Drawing.Color]::Black, 1.0)
T 'overlay : rendu sans erreur' ($bm.Width -gt 100); $bm.Dispose()
$e = New-Object ColorFxEditor; $e.Value = 'fx:gfc:1:3:8:FF0000,0000FF:00FF00,FFFFFF,000000'
$e.ApplyPreset(2)
T 'éditeur : preset garde direction et vitesses' ($e.Value -eq 'fx:gf:1:3:8:1E6BFF,00E0FF:1E6BFF,00E0FF')
$e.Value = 'garbage'
T 'éditeur : valeur invalide -> effet par défaut' ($e.Value -eq [ColorFx]::PresetSpec(1))
'@ | Set-Content -Path $fxScript -Encoding UTF8
$fxOut = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File $fxScript -Root $script:Root -InFile $inFile -PsFile $psFile 2>&1 | ForEach-Object { [string]$_ })
$fxSeen = 0
foreach ($line in $fxOut) {
    if ($line -like 'ok|*') { Check $line.Substring(3) $true; $fxSeen++ }
    elseif ($line -like 'FAIL|*') { Check $line.Substring(5) $false; $fxSeen++ }
    elseif ($line.Trim()) { Write-Host "       $line" -ForegroundColor DarkGray }
}
Check "C# : tous les tests ont tourné ($fxSeen)" ($fxSeen -ge 18)
