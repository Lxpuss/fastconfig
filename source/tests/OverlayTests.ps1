# On-screen keys v2: transparent styles, per-colour opacity, spacing / border / label weight, key selection (picker, presets,
# compaction, keep layout), QWERTY / AZERTY / QWERTZ, old profiles and share codes; C# layout maths and pixel tests
# (labels centred on their ink, no background panel, bolder weights). Dot-sourced by tests\Run-Tests.ps1 (uses Check, $tmp, $script:Root).

Write-Host "Overlays de touches v2 (modèle)" -ForegroundColor Cyan
$nc = New-OverlayConfig $null
$w = $nc.wasd
Check 'v2 : défauts transparents (fond 0 %, bord / texte / appui 100 %)' ($w.fillA -eq 0 -and $w.borderA -eq 100 -and $w.labelA -eq 100 -and $w.fillOnA -eq 100 -and $w.labelOnA -eq 100 -and $w.fill -eq '#000000' -and $w.border -eq '#FFFFFF' -and $w.labelOn -eq '#000000')
Check 'v2 : défauts serrés (espacement 3, bord 1.2 px, gras, taille 100 %)' ($w.spacing -eq 3 -and $w.bw -eq 12 -and $w.weight -eq 2 -and $w.font -eq 100 -and $w.keep -eq $false)
Check 'v2 : touches par défaut (WASD : W A S D seulement, clavier complet)' ($w.hide -eq 'D1,D2,D3,D4,Q,E,R,F,Z,X,C,V,LShift,LCtrl,Space' -and $nc.kb.hide -eq '' -and $nc.mouse.hide -eq '' -and $nc.pad.hide -eq 'P1,P2,P3,P4')
$lg = New-OverlayConfig ([pscustomobject]@{ wasd = [pscustomobject]@{ opt = 0 }; mouse = [pscustomobject]@{ opt = 0 }; kb = [pscustomobject]@{ fill = '#FF0000' }; pad = [pscustomobject]@{ fill = '#000000'; fillA = 40 } })
Check 'ancien profil : WASD sans touches en plus = W A S D seuls' ($lg.wasd.hide -eq 'D1,D2,D3,D4,Q,E,R,F,Z,X,C,V,LShift,LCtrl,Space')
Check 'ancien profil : souris sans mouvement = MOVE masqué' ($lg.mouse.hide -eq 'MOVE')
Check 'ancien profil : couleur de fond choisie reste visible (opaque)' ($lg.kb.fillA -eq 100 -and $lg.pad.fillA -eq 40 -and (New-OverlayItem 'kb' ([pscustomobject]@{ fill = '#000000' })).fillA -eq 0)
Check 'hide présent : l''ancien opt est ignoré' ((New-OverlayItem 'wasd' ([pscustomobject]@{ opt = 0; hide = '' })).hide -eq '')
$bad = New-OverlayItem 'wasd' ([pscustomobject]@{ spacing = 99; bw = -4; weight = 9; font = 10; fillA = 500; borderA = 'abc'; labelA = -1; fillOnA = 1e9; labelOnA = $null; keep = 'yes' })
Check 'v2 : valeurs bornées' ($bad.spacing -eq 20 -and $bad.bw -eq 0 -and $bad.weight -eq 2 -and $bad.font -eq 60 -and $bad.fillA -eq 100 -and $bad.borderA -eq 100 -and $bad.labelA -eq 0 -and $bad.fillOnA -eq 100 -and $bad.labelOnA -eq 100 -and $bad.keep -eq $false)
Check 'hide : ids connus seulement, sans doublon, ordre canonique' ((ConvertTo-OverHide ' w, a ,zzz,W,$(calc);Space' 'wasd' 'x') -eq 'W,A,Space')
Check 'hide : tableau accepté, éléments non texte ignorés' ((ConvertTo-OverHide @('MOVE', 5, 'l', $null) 'mouse' 'x') -eq 'L,MOVE')
Check 'hide : trop long / mauvais type -> défaut' ((ConvertTo-OverHide ('W,' * 3000) 'wasd' 'dft') -eq 'dft' -and (ConvertTo-OverHide 42 'wasd' 'dft') -eq 'dft' -and (ConvertTo-OverHide @{ a = 1 } 'kb' 'dft') -eq 'dft')
Check 'hide : un id d''un autre type est rejeté' ((ConvertTo-OverHide 'MOVE,F1,Up' 'wasd' '') -eq '' -and (ConvertTo-OverHide 'MOVE,F1,Up' 'kb' '') -eq 'F1,Up')
Check 'disposition : qwertz acceptée, inconnue = qwerty' ((New-OverlayConfig ([pscustomobject]@{ layout = ' QWERTZ ' })).layout -eq 'qwertz' -and (New-OverlayConfig ([pscustomobject]@{ layout = 5 })).layout -eq 'qwerty' -and (Get-OverLayoutIndex ([pscustomobject]@{ layout = 'azerty' })) -eq 1)
$vp = New-Profile -Name 'v2' -MOver $true -Over ([pscustomobject]@{ layout = 'qwertz'; kb = [pscustomobject]@{ hide = 'F1,F2,Up'; keep = $true; fillA = 35; spacing = 6; weight = 0; font = 120; bw = 0 } })
$vp2 = Import-ProfileCode (Export-ProfileCode $vp)
Check 'v2 dans le code de partage (touches, opacités, disposition)' ($vp2.over.layout -eq 'qwertz' -and $vp2.over.kb.hide -eq 'F1,F2,Up' -and $vp2.over.kb.keep -and $vp2.over.kb.fillA -eq 35 -and $vp2.over.kb.spacing -eq 6 -and $vp2.over.kb.weight -eq 0 -and $vp2.over.kb.font -eq 120 -and $vp2.over.kb.bw -eq 0)
$evil2 = 'TRYHARD1:' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('{"name":"x","over":{"layout":"; calc","wasd":{"hide":["W","$(calc)",{"a":1},"Space"],"keep":"true; calc","fillA":"-9","spacing":"1e9","weight":"bold"},"kb":{"hide":"' + ('Q,' * 2500) + '"}}}'))
$ev2 = Import-ProfileCode $evil2
Check 'code malveillant v2 neutralisé' ($ev2 -and $ev2.over.layout -eq 'qwerty' -and $ev2.over.wasd.hide -eq 'W,Space' -and $ev2.over.wasd.keep -eq $false -and $ev2.over.wasd.fillA -eq 0 -and $ev2.over.wasd.spacing -eq 20 -and $ev2.over.wasd.weight -eq 2 -and $ev2.over.kb.hide -eq '')
$it = New-OverlayItem 'kb'
Check 'préréglage WASD only (clavier)' ((Set-OverKeyPreset $it 'kb' 'WASD only') -and @($script:OverIds.kb | Where-Object { Test-OverIdShown $it $_ }).Count -eq 4 -and (Get-OverKeyPresetName $it 'kb') -eq 'WASD only')
[void](Set-OverKeyPreset $it 'kb' 'WASD + Shift/Ctrl/Space')
Check 'préréglage WASD + Shift/Ctrl/Space' ((Test-OverIdShown $it 'LShift') -and (Test-OverIdShown $it 'Space') -and -not (Test-OverIdShown $it 'RShift') -and (Get-OverKeyPresetName $it 'kb') -eq 'WASD + Shift/Ctrl/Space')
Switch-OverId $it 'kb' 'Up'
Check 'clic : touche affichée / masquée, préréglage perdu' ((Test-OverIdShown $it 'Up') -and $null -eq (Get-OverKeyPresetName $it 'kb'))
Switch-OverId $it 'kb' 'Up'; Switch-OverId $it 'kb' 'MOVE'
Check 'clic : retour, id inconnu ignoré' (-not (Test-OverIdShown $it 'Up') -and (Get-OverKeyPresetName $it 'kb') -eq 'WASD + Shift/Ctrl/Space')
[void](Set-OverKeyPreset $it 'kb' 'Full')
Check 'préréglage Full = tout' ($it.hide -eq '' -and (Get-OverKeyPresetName $it 'kb') -eq 'Full')
Check 'WASD : seuls les préréglages utiles sont proposés' ((@(Get-OverPresetNames 'wasd') -join '|') -eq 'WASD only|WASD + Shift/Ctrl/Space|Numbers|Full' -and @(Get-OverPresetNames 'kb').Count -eq 6 -and @(Get-OverPresetNames 'mouse').Count -eq 0)
$wi = New-OverlayItem 'wasd'
Check 'WASD : Numbers = 1 2 3 4, préréglage refusé si vide' ((Set-OverKeyPreset $wi 'wasd' 'Numbers') -and $wi.hide -eq 'Q,W,E,R,A,S,D,F,Z,X,C,V,LShift,LCtrl,Space' -and -not (Set-OverKeyPreset $wi 'wasd' 'Arrows') -and $wi.hide -eq 'Q,W,E,R,A,S,D,F,Z,X,C,V,LShift,LCtrl,Space')
$mi = New-OverlayItem 'mouse'
Set-OverIdsShown $mi 'mouse' @('S1', 'S2') $false
Check 'souris : groupe boutons latéraux masqué puis réaffiché' ($mi.hide -eq 'S2,S1' -and $(Set-OverIdsShown $mi 'mouse' @('S1', 'S2') $true; $mi.hide -eq ''))
$si = New-OverlayItem 'wasd'; Set-OverlayStyle $si 'Solid'
Check 'style Solid : fond opaque, reconnu' ($si.fillA -eq 100 -and (Get-OverlayStyleIndex $si) -eq 3 -and $(Set-OverlayStyle $si 'Classic'; $si.fillA -eq 0 -and (Get-OverlayStyleIndex $si) -eq 0))
$si.fillA = 50
Check 'opacité changée = aucun style' ((Get-OverlayStyleIndex $si) -eq -1)

Write-Host "Overlays : page simple (noms, looks, état, position)" -ForegroundColor Cyan
Check 'nom : WASD devient ZQSD en AZERTY seulement' ((Get-OverTitle 'wasd' 'azerty') -eq 'ZQSD' -and (Get-OverTitle 'wasd' 'qwerty') -eq 'WASD' -and (Get-OverTitle 'wasd' 'qwertz') -eq 'WASD' -and (Get-OverTitle 'kb' 'azerty') -eq 'Keyboard' -and (Get-OverTitle 'pad') -eq 'Controller')
Check 'boutons : libellés clairs, ZQSD en AZERTY' ((Get-OverPresetLabel 'WASD only' 'azerty') -eq 'ZQSD' -and (Get-OverPresetLabel 'WASD + Shift/Ctrl/Space' 'qwerty') -eq 'WASD + Shift Ctrl Space' -and (Get-OverPresetLabel 'Full') -eq 'All keys' -and (Get-OverPresetLabel 'F-row') -eq 'F1-F12' -and (Get-OverPresetLabel 'Arrows') -eq 'Arrows')
$lk = New-OverlayItem 'wasd'
Check 'look : défaut = White (contour blanc transparent)' ((Get-OverLookIndex $lk) -eq 0)
Check 'look : Black = touches noires opaques, Rainbow = arc-en-ciel' ((Set-OverLook $lk 1) -and $lk.fillA -eq 100 -and $lk.fill -eq '#000000' -and (Get-OverLookIndex $lk) -eq 1 -and (Set-OverLook $lk 2) -and $lk.border -eq $script:FxPresets.Rainbow -and (Get-OverLookIndex $lk) -eq 2)
Check 'look : index invalide refusé, rien ne change' (-not (Set-OverLook $lk 3) -and -not (Set-OverLook $lk -1) -and (Get-OverLookIndex $lk) -eq 2)
Set-OverlayStyle $lk 'Inverted'
Check 'look : ancien style Inverted / couleurs perso = aucun look (-1)' ((Get-OverLookIndex $lk) -eq -1 -and $(Set-OverLook $lk 0; $lk.border = '#FF0000'; (Get-OverLookIndex $lk) -eq -1))
Check 'texte sur touche appuyée : noir sur clair, blanc sur foncé, effet = 1re couleur' ((Get-OverContrastLabel '#FFFFFF') -eq '#000000' -and (Get-OverContrastLabel '#FFD60A') -eq '#000000' -and (Get-OverContrastLabel '#1E1E64') -eq '#FFFFFF' -and (Get-OverContrastLabel 'fx:gf:0:4:4:1E2B6B,00E0FF:1E6BFF,00E0FF') -eq '#FFFFFF' -and (Get-OverContrastLabel $script:FxPresets.Rainbow) -eq '#FFFFFF' -and (Get-OverContrastLabel 'junk') -eq '#000000')
Check 'état : interrupteur ou fonction coupés = Off' ((Get-OverlayState $false $true $false $true) -eq 'Off' -and (Get-OverlayState $true $false $false $true) -eq 'Off')
Check 'état : allumé = à l''écran tout de suite (sans "pendant le jeu")' ((Get-OverlayState $true $true $false $false) -eq 'Shown')
Check 'état : "Show only while playing" = attend Fortnite / le mode Tryhard' ((Get-OverlayState $true $true $true $false) -eq 'Waiting' -and (Get-OverlayState $true $true $true $true) -eq 'Shown')
Check 'position en mots (coins, bords, centre)' ((Get-OverPlaceName 15 930) -eq 'Bottom left' -and (Get-OverPlaceName 500 985) -eq 'Bottom centre' -and (Get-OverPlaceName 985 930) -eq 'Bottom right' -and (Get-OverPlaceName 500 500) -eq 'Centre' -and (Get-OverPlaceName 0 0) -eq 'Top left' -and (Get-OverPlaceName 1000 500) -eq 'Middle right')
$okParts = $true
foreach ($pk in 'mouse', 'pad') { foreach ($g in $script:OverPartSwitches[$pk].Values) { foreach ($id in $g) { if ($script:OverIds[$pk] -notcontains $id) { $okParts = $false } } } }
Check 'interrupteurs de parties : ids connus, 6 max' ($okParts -and $script:OverPartSwitches.mouse.Count -le 6 -and $script:OverPartSwitches.pad.Count -le 6)
Check 'défauts : rien allumé au départ (P2), positions dans les coins du bas' (-not (New-OverlayConfig $null).wasd.on -and -not (New-OverlayConfig $null).kb.on -and -not (New-OverlayConfig $null).mouse.on -and -not (New-OverlayConfig $null).pad.on)

Write-Host "Overlays : animation d'appui (modèle)" -ForegroundColor Cyan
Check 'animation : défaut Fade (1), 5 choix' ((New-OverlayItem 'kb').anim -eq 1 -and $script:OverAnims.Count -eq 5 -and $script:OverAnims[1] -eq 'Fade')
Check 'animation : ancien profil sans champ = Fade, valeurs bornées' ((New-OverlayItem 'wasd' ([pscustomobject]@{ hide = '' })).anim -eq 1 -and (New-OverlayItem 'pad' ([pscustomobject]@{ anim = 9 })).anim -eq 4 -and (New-OverlayItem 'pad' ([pscustomobject]@{ anim = 'pop' })).anim -eq 1 -and (New-OverlayItem 'mouse' ([pscustomobject]@{ anim = 0 })).anim -eq 0)
$ap = Import-ProfileCode (Export-ProfileCode (New-Profile -Name 'an' -MOver $true -Over ([pscustomobject]@{ mouse = [pscustomobject]@{ anim = 4 } })))
Check 'animation : gardée dans le code de partage, absente = Fade' ($ap.over.mouse.anim -eq 4 -and $ap.over.kb.anim -eq 1)

Write-Host "Overlays : palettes de manette (modèle)" -ForegroundColor Cyan
Check 'palettes : liaisons nettoyées (ids connus, touche 1..254 ou bouton XInput, ordre canonique)' ((ConvertTo-OverBinds ' p3=32, P1=412,P2=999,P9=5,P4=410,P4=abc,$(calc)') -eq 'P1=412,P3=32' -and (ConvertTo-OverBinds 42) -eq '' -and (ConvertTo-OverBinds ('P1=1,' * 100)) -eq '')
$op = New-OverlayItem 'pad' ([pscustomobject]@{ hide = 'LS' })
Check 'palettes : ancien profil (sans liaisons) = palettes masquées, le reste gardé' ($op.hide -eq 'LS,P1,P2,P3,P4' -and $op.binds -eq '' -and (New-OverlayItem 'pad' ([pscustomobject]@{ hide = ''; binds = '' })).hide -eq '')
Set-OverBind $op 'P2' 0x20; Set-OverBind $op 'P1' 412; Set-OverBind $op 'P2' 405
Check 'palettes : lier / relier une palette' ($op.binds -eq 'P1=412,P2=405' -and (Get-OverBind $op 'P2') -eq 405 -and (Get-OverBind $op 'P3') -eq 0 -and $(Set-OverBind $op 'P1' 0; $op.binds -eq 'P2=405'))
$bp = Import-ProfileCode (Export-ProfileCode (New-Profile -Name 'pd' -MOver $true -Over ([pscustomobject]@{ pad = [pscustomobject]@{ hide = ''; binds = 'P1=412,P4=65' } })))
Check 'palettes : gardées dans le code de partage' ($bp.over.pad.binds -eq 'P1=412,P4=65' -and $bp.over.pad.hide -eq '')
Check 'palettes : interrupteur "Paddles" dans Customise' (@($script:OverPartSwitches.pad.Keys) -contains 'Paddles')
$fd = New-OverlayItem 'wasd' ([pscustomobject]@{ fade = 99; fadeTo = -5 })
Check 'fondu au repos : désactivé par défaut, valeurs bornées' ((New-OverlayItem 'kb').fade -eq 0 -and (New-OverlayItem 'kb').fadeTo -eq 0 -and $fd.fade -eq 60 -and $fd.fadeTo -eq 0 -and (New-OverlayItem 'pad' ([pscustomobject]@{ fade = 'x' })).fade -eq 0 -and $script:OverFadeDelays[0] -eq 0)

Write-Host "Overlays : overlays perso (modèle)" -ForegroundColor Cyan
$cl = @(Add-CustomOverlay @())
Check 'perso : nouveau = c1, nommé, WASD + Espace, mêmes champs de style' ($cl.Count -eq 1 -and $cl[0].id -eq 'c1' -and $cl[0].name -eq 'My keys 1' -and (@($cl[0].keys) -join ',') -eq '87,65,83,68,32' -and $cl[0].anim -eq 1 -and $null -ne $cl[0].PSObject.Properties['fade'] -and $cl[0].hide -eq '')
$full6 = @(); for ($i = 0; $i -lt 6; $i++) { $full6 = @(Add-CustomOverlay $full6) }
Check 'perso : 6 au plus, ids c1..c6 uniques' ($full6.Count -eq 6 -and $null -eq (Add-CustomOverlay $full6) -and (@($full6.id) -join ',') -eq 'c1,c2,c3,c4,c5,c6')
$rt = @(ConvertTo-CustomOverlays ((ConvertTo-Json ([pscustomobject]@{ c = $full6 }) -Depth 6 -Compress | ConvertFrom-Json).c))
Check 'perso : relu à l''identique depuis le JSON (une seule couche de tableau)' ($rt.Count -eq 6 -and (@($rt[5].keys) -join ',') -eq '87,65,83,68,32' -and $rt[5].id -eq 'c6')
$dirty = @(ConvertTo-CustomOverlays @(@{ id = 'c1'; name = "  a`tb`n$('x' * 40)"; keys = '87,87,3,999,300,-1,abc,1'; arr = 7; anim = 9 }, @{ id = 'c1' }, 'bad', 42, @{ id = 'zz'; keys = @(1..60) }))
Check 'perso : données sales nettoyées (nom, codes valides sans doublon, bornes, ids libres)' ($dirty.Count -eq 3 -and $dirty[0].name.Length -le 24 -and $dirty[0].name.StartsWith('a b') -and (@($dirty[0].keys) -join ',') -eq '87,300,1' -and $dirty[0].arr -eq 2 -and $dirty[0].anim -eq 4 -and $dirty[1].id -eq 'c2' -and $dirty[2].id -eq 'c3' -and @($dirty[2].keys).Count -eq 24 -and @($dirty[2].keys) -notcontains 3)
$ck = $cl[0]
Check 'perso : ajouter une touche (souris incluse), refus des doublons et des codes invalides' ((Add-CustomOverlayKey $ck 1) -and -not (Add-CustomOverlayKey $ck 1) -and -not (Add-CustomOverlayKey $ck 3) -and -not (Add-CustomOverlayKey $ck 0) -and (@($ck.keys) -join ',') -eq '87,65,83,68,32,1')
Remove-CustomOverlayKey $ck 87
Check 'perso : retirer une touche' ((@($ck.keys) -join ',') -eq '65,83,68,32,1' -and $ck.keys -is [int[]])
Check 'perso : supprimer libère l''id (le suivant le reprend)' ((@(Remove-CustomOverlay $full6 'c3').id -join ',') -eq 'c1,c2,c4,c5,c6' -and (@(Add-CustomOverlay @(Remove-CustomOverlay $full6 'c3'))[5].id) -eq 'c3')
Check 'perso : réglage déclaré dans les défauts (sinon Merge-Settings le perd)' ($null -ne (New-DefaultSettings).PSObject.Properties['customOverlays'] -and @((New-DefaultSettings).customOverlays).Count -eq 0)
Check 'effets d''appui : noms parlants' ((@($script:OverAnims) -join ',') -eq 'Instant,Fade,Bounce,Glow,Ripple')
Write-Host "Overlays de touches v2 (C#, disposition et pixels)" -ForegroundColor Cyan
$idFile = Join-Path $tmp 'over-ids.json'
[IO.File]::WriteAllText($idFile, (ConvertTo-Json @{ kb = ($script:OverIds.kb -join ','); wasd = ($script:OverIds.wasd -join ','); mouse = ($script:OverIds.mouse -join ','); pad = ($script:OverIds.pad -join ',') } -Compress), (New-Object Text.UTF8Encoding $false))
$ovScript = Join-Path $tmp 'over-v2-test.ps1'
@'
param($Root, $IdFile)
. (Join-Path $Root 'src\core\Paths.ps1')   # Tx
$ErrorActionPreference = 'Stop'
$loader = [IO.File]::ReadAllText((Join-Path $Root 'src\native\Loader.ps1'))
$files = @([regex]::Matches($loader, "'(src\\[\w\\]+\.cs)'") | ForEach-Object { Join-Path $Root $_.Groups[1].Value })
Add-Type -Path $files -ReferencedAssemblies 'System.Windows.Forms','System.Drawing' -ErrorAction Stop
[Th]::LoadFonts((Join-Path $Root 'assets\fonts'))
function T([string]$n, $c) { if ($c) { "ok|$n" } else { "FAIL|$n" } }
$ids = [IO.File]::ReadAllText($IdFile) | ConvertFrom-Json
$names = @{ 0 = 'kb'; 1 = 'wasd'; 2 = 'mouse'; 3 = 'pad' }
$same = $true
foreach ($k in 0..3) { $c = [OverlayRenderer]::AllIds($k) -join ','; if ($c -ne $ids.($names[$k])) { $same = $false; "info|C# $($names[$k]) = $c" } }
T 'ids : C# et PowerShell identiques (4 types)' $same
# Rend : renderer configured like the app (defaults: transparent fill, white border / label)
function Rend([int]$Kind, [string]$Hide = '', [bool]$Keep = $false, [int]$Layout = 0, [int]$Scale = 100, [hashtable]$O = @{}) {
    $v = @{ spacing = 3; bw = 12; weight = 2; font = 100; fill = '#000000'; border = '#FFFFFF'; label = '#FFFFFF'; fillOn = '#FFFFFF'; labelOn = '#000000'; fillA = 0; borderA = 100; labelA = 100; fillOnA = 100; labelOnA = 100; alpha = 100; radius = 6; opt = 0 }
    foreach ($key in $O.Keys) { $v[$key] = $O[$key] }
    $r = New-Object OverlayRenderer
    $r.ConfigureAll($Kind, $Layout, $v.opt, $Hide, $Keep, $Scale, $v.alpha, $v.radius, 4, $v.spacing, $v.bw, $v.weight, $v.font, $v.fill, $v.border, $v.label, $v.fillOn, $v.labelOn, $v.fillA, $v.borderA, $v.labelA, $v.fillOnA, $v.labelOnA)
    return $r
}
function E($r, [string]$Id) { @($r.Elems | Where-Object { $_.Id -eq $Id })[0] }
$dw = Rend 1 'D1,D2,D3,D4,Z,X,C,V'
T "WASD défaut : 4 x 4 touches, sans trou ($($dw.BaseW) x $($dw.BaseH))" ([Math]::Abs($dw.BaseW - 157) -lt 0.01 -and [Math]::Abs($dw.BaseH - 157) -lt 0.01)
$a = E $dw 'A'; $sh = E $dw 'LShift'; $q = E $dw 'Q'
T 'WASD défaut : Shift juste sous A (écart = espacement), Q en haut à gauche' ([Math]::Abs($sh.R.Y - $a.R.Bottom - 3) -lt 0.01 -and $q.R.X -eq 0 -and $q.R.Y -eq 0)
$wo = Rend 1 'D1,D2,D3,D4,Q,E,R,F,Z,X,C,V,LShift,LCtrl,Space'
T 'WASD only : W au-dessus de S, 3 touches de large' ((E $wo 'W').R.X -eq (E $wo 'S').R.X -and [Math]::Abs($wo.BaseW - 117) -lt 0.01 -and [Math]::Abs($wo.BaseH - 77) -lt 0.01)
$sp0 = Rend 1 'D1,D2,D3,D4,Z,X,C,V' -O @{ spacing = 0 }; $sp9 = Rend 1 'D1,D2,D3,D4,Z,X,C,V' -O @{ spacing = 9 }
T 'espacement : 0 = touches collées, 9 px = écart de 9 px' (((E $sp0 'W').R.X -eq (E $sp0 'Q').R.Right) -and [Math]::Abs((E $sp9 'W').R.X - (E $sp9 'Q').R.Right - 9) -lt 0.01)
$full = Rend 0
$ar = Rend 0 (@($ids.kb.Split(',') | Where-Object { $_ -notin 'Up', 'Down', 'Left', 'Right' }) -join ',')
T 'clavier, flèches seules : haut au-dessus de bas, compact' ((E $ar 'Up').R.X -eq (E $ar 'Down').R.X -and [Math]::Abs($ar.BaseW - 87) -lt 0.01 -and [Math]::Abs($ar.BaseH - 57) -lt 0.01)
$wa = Rend 0 (@($ids.kb.Split(',') | Where-Object { $_ -notin 'W', 'A', 'S', 'D', 'Up', 'Down', 'Left', 'Right' }) -join ',')
$gapWA = (E $wa 'Left').R.X - (E $wa 'D').R.Right
T "clavier, WASD + flèches : les blocs se rapprochent mais restent séparés ($gapWA px)" ($gapWA -gt 3 -and $gapWA -le 3 + 7.5 + 0.01)
$kp = Rend 0 'F1,F2,F3,F4,F5,F6,F7,F8,F9,F10,F11,F12,Esc' $true
T 'Keep layout : largeur inchangée, rangée F retirée en haut seulement' ([Math]::Abs($kp.BaseW - $full.BaseW) -lt 0.01 -and [Math]::Abs($full.BaseH - $kp.BaseH - 37.5) -lt 0.01 -and (E $kp 'Grave').R.Y -eq 0)
$kp2 = Rend 0 'Q,W,E' $true; $kc2 = Rend 0 'Q,W,E' $false
T 'Keep layout : la place des touches masquées reste (R ne bouge pas)' ((E $kp2 'R').R.X -eq (E $full 'R').R.X -and (E $kc2 'R').R.X -eq (E $full 'R').R.X)
T 'touches masquées : non lues, non dessinées' ($wo.Vks -notcontains 0x51 -and $wo.Vks -contains 0x57 -and $dw.Vks -contains 0x10)
$nn = Rend 1 $ids.wasd
T 'aucune touche : taille minimale sans erreur' ($nn.BaseW -eq 1 -and $nn.Vks.Count -eq 0)
$az = Rend 1 'D1,D2,D3,D4,Z,X,C,V' -Layout 1
T 'AZERTY : ZQSD (W -> Z, A -> Q, Q -> A), mêmes positions' ((E $az 'W').Label -eq 'Z' -and (E $az 'W').Src -eq 0x5A -and (E $az 'A').Label -eq 'Q' -and (E $az 'A').Src -eq 0x51 -and (E $az 'Q').Label -eq 'A' -and (E $az 'W').R.X -eq (E $dw 'W').R.X)
$qz = Rend 0 '' -Layout 2
T 'QWERTZ : Y / Z inversés, touches allemandes' ((E $qz 'Z').Label -eq 'Y' -and (E $qz 'Z').Src -eq 0x59 -and (E $qz 'Y').Label -eq 'Z' -and (E $qz 'Semi').Label -eq [string][char]0xD6 -and (E $qz 'BSlash').Label -eq '#' -and (E $qz 'RAlt').Label -eq 'AltGr')
$azk = Rend 0 '' -Layout 1
T 'AZERTY clavier : M à côté de L, ù, virgule' ((E $azk 'Semi').Label -eq 'M' -and (E $azk 'Semi').Src -eq 0x4D -and (E $azk 'Quote').Label -eq [string][char]0xF9 -and (E $azk 'M').Label -eq ',')
$c = E $dw 'W'
T 'picker : clic au centre de W = W, vide = rien' ($dw.HitId($c.R.X + $c.R.Width / 2, $c.R.Y + $c.R.Height / 2) -eq 'W' -and $null -eq $dw.HitId(-20, -20))
$dw.ShowHidden = $true
$d1 = E $dw 'D1'
T 'picker : disposition complète, touches masquées cliquables' ([Math]::Abs($dw.BaseH - 237) -lt 0.01 -and $dw.HitId($d1.R.X + 5, $d1.R.Y + 5) -eq 'D1')
$dw.ShowHidden = $false
$pm = Rend 3 'BODY'
T 'manette : corps masqué, gâchettes cliquables, zone vide = rien' (-not $pm.WantMouse -and $pm.WantPad -and $null -eq $pm.HitId(1, $pm.BaseH - 1) -and $pm.HitId((E $pm 'LT').R.X + 20, (E $pm 'LT').R.Y + 10) -eq 'LT')
$ms = Rend 2 'S1,S2'
T 'souris : boutons latéraux masqués = overlay plus étroit (ils dépassent du corps)' ([Math]::Abs((Rend 2 '').BaseW - $ms.BaseW - 7.5) -lt 0.01)
$mo = Rend 2 ''; $mb = $mo.Elems[0]; $s2 = E $mo 'S2'
T 'souris : boutons latéraux collés au corps (bord commun, sans écart)' ($s2.Shape -eq 11 -and [Math]::Abs($s2.R.Right - $mb.R.X) -lt 0.01 -and $s2.R.Y -ge $mb.R.Y + 40 -and $mo.HitId($s2.R.X + 4, $s2.R.Y + $s2.R.Height / 2) -eq 'S2')
$mix = [OverlayRenderer]::PMix([Drawing.Color]::FromArgb(0, 0, 0, 0), [Drawing.Color]::White, 0.5)
T 'mélange avec alpha : transparent -> blanc = blanc translucide (jamais gris)' ($mix.A -eq 128 -and $mix.R -eq 255 -and $mix.G -eq 255)

# ----- pixels -----
$bgc = [Drawing.Color]::FromArgb(255, 20, 90, 200)
function Shot($r, [hashtable]$Press = @{}) {
    $s = New-Object InputSnapshot
    foreach ($vk in $Press.Keys) { $s.Key[$vk] = $true }
    $r.Snap($s)
    $ps = $r.PixelSize
    $b = New-Object Drawing.Bitmap ($ps.Width + 20), ($ps.Height + 20)
    $g = [Drawing.Graphics]::FromImage($b); $g.Clear($bgc); $r.Draw($g, 10, 10, 0); $g.Dispose()
    return $b
}
function Px($b, $x, $y) { $b.GetPixel([int][Math]::Floor($x), [int][Math]::Floor($y)) }
function Same($p, $q, [int]$tol = 2) { [Math]::Abs($p.R - $q.R) -le $tol -and [Math]::Abs($p.G - $q.G) -le $tol -and [Math]::Abs($p.B - $q.B) -le $tol }
$b = Shot $dw
$e = E $dw 'Space'
$inside = Px $b (10 + $e.R.X + 6) (10 + $e.R.Y + 6)
$between = Px $b (10 + (E $dw 'Q').R.Right + 1.5) (10 + (E $dw 'Q').R.Y + 20)
$edge = Px $b (10 + (E $dw 'Q').R.X + 0.5) (10 + (E $dw 'Q').R.Y + 20)
T 'transparent : aucun fond dans la touche ni entre les touches (seulement bord + texte)' ((Same $inside $bgc) -and (Same $between $bgc) -and $edge.R -gt 150)
$b.Dispose()
$b = Shot $dw @{ 0x45 = 1 }
$e = E $dw 'E'
$pin = Px $b (10 + $e.R.X + 5) (10 + $e.R.Y + 5); $pc = Px $b (10 + $e.R.X + $e.R.Width / 2) (10 + $e.R.Y + $e.R.Height / 2)
T 'appuyée : fond blanc, texte noir' ($pin.R -gt 240 -and $pin.G -gt 240 -and $pin.B -gt 240 -and $pc.R -lt 40 -and $pc.B -lt 40)
$b.Dispose()
$b = Shot (Rend 1 'D1,D2,D3,D4,Z,X,C,V' -O @{ fillA = 50; fill = '#FFFFFF' })
$e = E $dw 'Space'; $p = Px $b (10 + $e.R.X + 6) (10 + $e.R.Y + 6)
T "opacité du fond 50 % : moitié blanc ($($p.R),$($p.G),$($p.B))" ([Math]::Abs($p.R - (20 + 235 / 2)) -le 3 -and [Math]::Abs($p.B - (200 + 55 / 2)) -le 3)
$b.Dispose()
$b = Shot (Rend 1 'D1,D2,D3,D4,Z,X,C,V' -O @{ bw = 0 })
$edge = Px $b (10 + (E $dw 'Q').R.X + 0.5) (10 + (E $dw 'Q').R.Y + 20)
T 'bord 0 = aucun trait' (Same $edge $bgc)
$b.Dispose()
$b = Shot (Rend 1 'D1,D2,D3,D4,Z,X,C,V' -O @{ alpha = 50 })
$edge = Px $b (10 + (E $dw 'Space').R.X + 0.6) (10 + (E $dw 'Space').R.Y + 20)
T "opacité globale 50 % : bord à moitié ($($edge.R))" ($edge.R -gt 60 -and $edge.R -lt 200)
$b.Dispose()

# label centring: label drawn alone (green), border / fill off, ink box measured on the bitmap vs key centre
function InkBox($b, [Drawing.RectangleF]$rc) {
    $x0 = [int][Math]::Floor($rc.X) + 2; $x1 = [int][Math]::Ceiling($rc.Right) - 3; $y0 = [int][Math]::Floor($rc.Y) + 2; $y1 = [int][Math]::Ceiling($rc.Bottom) - 3
    $mnx = 99999; $mxx = -1; $mny = 99999; $mxy = -1; $sum = 0
    for ($y = $y0; $y -le $y1; $y++) { for ($x = $x0; $x -le $x1; $x++) { $g = $b.GetPixel($x, $y).G; $sum += $g; if ($g -ge 128) { if ($x -lt $mnx) { $mnx = $x }; if ($x -gt $mxx) { $mxx = $x }; if ($y -lt $mny) { $mny = $y }; if ($y -gt $mxy) { $mxy = $y } } } }
    if ($mxx -lt 0) { return $null }
    return @{ cx = ($mnx + $mxx + 1) / 2.0; cy = ($mny + $mxy + 1) / 2.0; h = $mxy - $mny + 1; ink = $sum / 255.0 }
}
$descend = 'Caps', 'PgUp', 'PgDn'   # words with descenders: centred on cap height, checked by eye in the shots
$worst = 0; $worstId = ''; $n = 0
foreach ($wt in 0, 2) {
    foreach ($lay in 0, 1) {
        $r = Rend 0 '' -Layout $lay -Scale 200 -O @{ bw = 0; label = '#00FF00'; weight = $wt }
        $bgc = [Drawing.Color]::Black; $b = Shot $r
        foreach ($e in $r.Elems) {
            if ($descend -contains $e.Id) { continue }
            $rc = New-Object Drawing.RectangleF (10 + $e.R.X * 2), (10 + $e.R.Y * 2), ($e.R.Width * 2), ($e.R.Height * 2)
            $ib = InkBox $b $rc
            if (-not $ib) { continue }
            $d = [Math]::Max([Math]::Abs($ib.cx - ($rc.X + $rc.Width / 2)), [Math]::Abs($ib.cy - ($rc.Y + $rc.Height / 2)))
            $n++; if ($d -gt $worst) { $worst = $d; $worstId = "$($e.Id) '$($e.Label)' w$wt l$lay" }
        }
        $b.Dispose()
    }
}
T "libellés centrés sur leur encre (écart max $([Math]::Round($worst, 2)) px sur $n touches, $worstId)" ($n -gt 200 -and $worst -le 0.75)
$hs = @{}; $ink = @{}
foreach ($sc in 100, 200) { $r = Rend 1 'D1,D2,D3,D4,Z,X,C,V' -Scale $sc -O @{ bw = 0; label = '#00FF00' }; $bgc = [Drawing.Color]::Black; $b = Shot $r; $e = E $r 'W'; $k = $sc / 100; $hs[$sc] = (InkBox $b (New-Object Drawing.RectangleF (10 + $e.R.X * $k), (10 + $e.R.Y * $k), ($e.R.Width * $k), ($e.R.Height * $k))).h; $b.Dispose() }
T "taille du texte suit la taille de l'overlay ($($hs[100]) -> $($hs[200]) px)" ([Math]::Abs($hs[200] - 2 * $hs[100]) -le 2)
foreach ($wt in 0, 1, 2) { $r = Rend 1 'D1,D2,D3,D4,Z,X,C,V' -Scale 200 -O @{ bw = 0; label = '#00FF00'; weight = $wt }; $bgc = [Drawing.Color]::Black; $b = Shot $r; $e = E $r 'W'; $ink[$wt] = (InkBox $b (New-Object Drawing.RectangleF (10 + $e.R.X * 2), (10 + $e.R.Y * 2), ($e.R.Width * 2), ($e.R.Height * 2))).ink; $b.Dispose() }
T "graisse : Medium < SemiBold < Bold ($([int]$ink[0]) < $([int]$ink[1]) < $([int]$ink[2]))" ($ink[0] -lt $ink[1] -and $ink[1] -lt $ink[2])
$st = [Drawing.FontStyle]::Regular; $ff = [OverlayRenderer]::LabelFamily(2, [ref]$st)
T "police des libellés : Inter Bold ($($ff.Name) $st)" ($ff.Name -eq 'Inter FC' -and $st -eq [Drawing.FontStyle]::Bold)
$big = Rend 0 '' -Scale 200 -O @{ font = 150; bw = 0; label = '#00FF00' }
$bgc = [Drawing.Color]::Black; $b = Shot $big; $fit = $true
foreach ($e in $big.Elems) { if ($e.Label.Length -lt 2) { continue }; $rc = New-Object Drawing.RectangleF (10 + $e.R.X * 2 - 6), (10 + $e.R.Y * 2), ($e.R.Width * 2 + 12), ($e.R.Height * 2); $ib = InkBox $b $rc; if ($ib) { $x = 0; for ($xx = [int]$rc.X + 2; $xx -lt [int]$rc.X + 8; $xx++) { for ($yy = [int]$rc.Y + 4; $yy -lt [int]$rc.Bottom - 4; $yy++) { if ($b.GetPixel($xx, $yy).G -gt 60) { $x++ } } }; if ($x -gt 0) { $fit = $false; "info|label overflow: $($e.Id)" } } }
$b.Dispose()
T 'taille de libellé 150 % : les mots restent dans leur touche' $fit
$o = New-Object OverlayRenderer
$o.Configure(1, $true, 0, 100, 100, 6, 4, '#000000', '#FFFFFF', '#FFFFFF', '#FFFFFF', '#000000')
T 'ancienne API Configure : WASD seuls, fond opaque' (@($o.Elems | Where-Object { -not $_.Hidden }).Count -eq 4 -and $o.FillA -eq 100 -and (E $o 'W').Label -eq 'Z')

# ----- press animations -----
function Press($r, [double]$For, [bool]$Down = $true) { $s = New-Object InputSnapshot; $s.Key[0x57] = $Down; $t = 0.0; $any = $false; while ($t -lt $For - 1e-9) { if ($r.Step($s, 0.01)) { $any = $true }; $t += 0.01 }; return $any }
$an = Rend 1 'D1,D2,D3,D4,Q,E,R,F,Z,X,C,V,LShift,LCtrl,Space'
T 'animation : Fade par défaut' ($an.Anim -eq 1 -and [OverlayRenderer]::AnimNames.Count -eq 5)
$an.Anim = 0; [void](Press $an 0.01)
T 'animation None : allumée d''un coup, éteinte d''un coup' ((E $an 'W').A -eq 1 -and $(Press $an 0.01 $false | Out-Null; (E $an 'W').A -eq 0))
$an.Anim = 1; [void](Press $an 0.02); $a1 = (E $an 'W').A; [void](Press $an 0.06); $a2 = (E $an 'W').A
[void](Press $an 0.1 $false); $a3 = (E $an 'W').A; [void](Press $an 0.4 $false); $a4 = (E $an 'W').A
T "animation Fade : montée rapide ($([Math]::Round($a1, 2)) -> $a2), descente douce ($([Math]::Round($a3, 2)) -> $a4)" ($a1 -gt 0 -and $a1 -lt 1 -and $a2 -eq 1 -and $a3 -gt 0.3 -and $a3 -lt 1 -and $a4 -eq 0)
$an.Anim = 4; [void](Press $an 0.01); $p1 = (E $an 'W').P; [void](Press $an 0.6); $p2 = (E $an 'W').P
T "animation Ripple : l'onde part à l'appui puis finit ($([Math]::Round($p1, 2)) -> $p2)" ($p1 -gt 0 -and $p1 -lt 0.1 -and $p2 -eq 1)
$idle = $true
foreach ($m in 0..4) { $an.Anim = $m; [void](Press $an 1.0); [void](Press $an 1.0 $false); if (Press $an 0.2 $false) { $idle = $false; "info|anim $m still busy when idle" } }
T 'animations : aucun travail au repos (Step ne demande plus de dessin)' $idle
[void](Press $an 1.0 $false); [Th]::LowFx = $true; $an.Anim = 4; [void](Press $an 0.01); $lf = (E $an 'W'); [Th]::LowFx = $false
T 'mode efficacité : l''effet d''appui choisi joue quand même (onde lancée, pas sautée)' ($lf.P -gt 0 -and $lf.P -lt 0.1)
# Glow: light around a held key; Fade: nothing outside it
$bgc = [Drawing.Color]::Black
$gl = Rend 1 'D1,D2,D3,D4,Q,E,R,F,Z,X,C,V,LShift,LCtrl,Space' -Scale 200; $gl.Anim = 3
$b = Shot $gl @{ 0x57 = 1 }; $w0 = E $gl 'W'; $out = Px $b (10 + $w0.R.X * 2 + $w0.R.Width) (10 + $w0.R.Y * 2 - 4); $b.Dispose()
$gl.Anim = 1; $b = Shot $gl @{ 0x57 = 1 }; $out1 = Px $b (10 + $w0.R.X * 2 + $w0.R.Width) (10 + $w0.R.Y * 2 - 4); $b.Dispose()
T "animation Glow : halo autour de la touche tenue ($($out.R) vs Fade $($out1.R))" ($out.R -gt 25 -and $out1.R -lt 8)
# Pop: the key grows during the bump
$pp = Rend 1 'D1,D2,D3,D4,Q,E,R,F,Z,X,C,V,LShift,LCtrl,Space' -Scale 200; $pp.Anim = 2
$s = New-Object InputSnapshot; $pp.Snap($s); $s.Key[0x57] = $true; for ($k = 0; $k -lt 6; $k++) { [void]$pp.Step($s, 0.01) }
$bb = New-Object Drawing.Bitmap 300, 200; $g = [Drawing.Graphics]::FromImage($bb); $g.Clear($bgc); $pp.Draw($g, 10, 10, 0); $g.Dispose()
$w0 = E $pp 'W'; $edge = Px $bb (10 + $w0.R.X * 2 - 1.5) (10 + $w0.R.Y * 2 + $w0.R.Height); $bb.Dispose()
T "animation Pop : la touche grossit pendant le rebond ($($edge.R))" ($edge.R -gt 120)

# ----- controller -----
$px = Rend 3 '' -O @{ opt = 0 }; $pps = Rend 3 '' -O @{ opt = 1 }
$bd = E $px 'BODY'
$rc = New-Object Drawing.RectangleF 0, 0, 300, 190
$xp = [OverlayRenderer]::PadBodyPath($rc, $false); $pp2 = [OverlayRenderer]::PadBodyPath($rc, $true)
T 'manette : silhouette avec poignées (poignée pleine, creux entre les poignées vide)' ($xp.IsVisible(45, 170) -and -not $xp.IsVisible(150, 175) -and $xp.IsVisible(150, 60) -and $pp2.IsVisible(45, 175) -and -not $pp2.IsVisible(150, 172) -and $bd.Shape -eq 10)
$xb = $xp.GetBounds(); $xp.Dispose(); $pp2.Dispose()
T "manette : silhouette dans son cadre ($xb)" ($xb.X -ge -0.5 -and $xb.Right -le 300.5 -and $xb.Bottom -le 197)
T 'Xbox : sticks décalés (gauche haut, droit bas) ; PlayStation : sticks symétriques en bas + pavé tactile' ((E $px 'LS').R.Y -lt (E $px 'RS').R.Y - 30 -and [Math]::Abs((E $pps 'LS').R.Y - (E $pps 'RS').R.Y) -lt 0.5 -and (E $pps 'DU').R.Y -lt (E $pps 'LS').R.Y -and @($pps.Elems | Where-Object { $_.Id -eq 'TOUCH' }).Count -eq 1 -and @($px.Elems | Where-Object { $_.Id -eq 'TOUCH' }).Count -eq 0)
T 'PlayStation : symboles (triangle, rond, croix, carré), L1 / R2' ((E $pps 'Y').Label -eq '#t' -and (E $pps 'B').Label -eq '#o' -and (E $pps 'A').Label -eq '#x' -and (E $pps 'X').Label -eq '#s' -and (E $pps 'LB').Label -eq 'L1' -and (E $pps 'RT').Label -eq 'R2')
$s = New-Object InputSnapshot; $s.PadOn = $true; $s.LX = 1; $s.LY = 0; $s.RT = 0.5; $px.Snap($s)
T 'manette : le stick suit la position réelle, la gâchette se remplit à moitié' ([Math]::Abs((E $px 'LS').X - 1) -lt 0.01 -and [Math]::Abs((E $px 'RT').V - 0.5) -lt 0.01)
$lb = E $pps 'LB'; $lt = E $pps 'LT'; $xb2 = E $px 'BODY'; $xlb = E $px 'LB'; $xlt = E $px 'LT'
T 'épaules : gâchettes hautes collées au corps, gâchettes posées dessus (Xbox et PlayStation)' ($xlb.Shape -eq 11 -and $lb.Shape -eq 11 -and $xlt.Shape -eq 2 -and $xlb.R.Bottom -gt $xb2.R.Y + 5 -and $xlt.R.Bottom -gt $xlb.R.Y + 2 -and $lt.R.Bottom -gt $lb.R.Y + 2 -and $xlt.R.Y -lt $xlb.R.Y)
$pb = Rend 3 ''; $pb.Binds = 'P1=412,P3=32,P4=999'; $pb.Build()
T 'palettes : chaque palette suit la touche / le bouton lié, non liée = jamais allumée' ((E $pb 'P1').Src -eq 412 -and (E $pb 'P3').Src -eq 32 -and (E $pb 'P4').Src -eq 0 -and $pb.Vks -contains 32 -and (E $px 'P1').Src -eq 0)
$s = New-Object InputSnapshot; $s.PadOn = $true; $pb.Snap($s); $s.Buttons = 1 -shl 12; $s.Key[32] = $true; for ($k = 0; $k -lt 30; $k++) { [void]$pb.Step($s, 0.02) }
T 'palettes : P1 (lié à A) et P3 (lié à Espace) s''allument, P2 non' ((E $pb 'P1').A -gt 0.9 -and (E $pb 'P3').A -gt 0.9 -and (E $pb 'P2').A -eq 0)
$fr = Rend 1 'D1,D2,D3,D4,Q,E,R,F,Z,X,C,V,LShift,LCtrl,Space'; $fr.SetFade(3, 0); $s = New-Object InputSnapshot
$st0 = $fr.Step($s, 0.05); for ($k = 0; $k -lt 65; $k++) { [void]$fr.Step($s, 0.05) }
$mid = $fr.FadeAmount; for ($k = 0; $k -lt 40; $k++) { [void]$fr.Step($s, 0.05) }
T "fondu au repos : rien avant le délai, puis fondu progressif jusqu'à 0 ($mid / $($fr.FadeAmount))" (-not $st0 -and $mid -gt 0.2 -and $mid -lt 1 -and $fr.FadeAmount -eq 0)
T 'fondu au repos : une fois éteint, plus aucun redessin' (-not $fr.Step($s, 0.05))
$s.Key[0x57] = $true; [void]$fr.Step($s, 0.05); [void]$fr.Step($s, 0.05)
T "fondu au repos : une touche le réveille tout de suite ($($fr.FadeAmount))" ($fr.FadeAmount -eq 1)
$fr.SetFade(0, 0); T 'fondu au repos : désactivé = pleinement visible' ($fr.FadeAmount -eq 1 -and $fr.FadeDelay -eq 0)
T 'palettes : masquées par défaut (nouvelle manette)' ([OverlayRenderer]::DefaultHide(3, 0) -eq 'P1,P2,P3,P4')
$bgc = [Drawing.Color]::Black
$b = New-Object Drawing.Bitmap 340, 260; $g = [Drawing.Graphics]::FromImage($b); $g.Clear($bgc); $px.Draw($g, 10, 10, 0); $g.Dispose(); $ls = E $px 'LS'
$right = Px $b (10 + $ls.R.Right - 6) (10 + $ls.R.Y + $ls.R.Height / 2); $left = Px $b (10 + $ls.R.X + 7) (10 + $ls.R.Y + $ls.R.Height / 2); $b.Dispose()
T "manette : bouton du stick dessiné du côté poussé ($($right.R) / $($left.R))" ($right.R -gt $left.R + 30)
# ----- custom overlay (kind 4) -----
function Cust([int[]]$Keys, [int]$Arr, [int]$Layout = 0) { $r = New-Object OverlayRenderer; $r.CustomKeys = $Keys; $r.CustomArr = $Arr; $r.ConfigureAll(4, $Layout, 0, '', $false, 100, 100, 6, 4, 3, 12, 2, 100, '#000000', '#FFFFFF', '#FFFFFF', '#FFFFFF', '#000000', 0, 100, 100, 100, 100); return $r }
function NoOverlap($r) { $l = @($r.Elems | Where-Object { $_.Key }); for ($i = 0; $i -lt $l.Count; $i++) { for ($j = $i + 1; $j -lt $l.Count; $j++) { $a = $l[$i].R; $b = $l[$j].R; if ($a.IntersectsWith($b) -and ([Drawing.RectangleF]::Intersect($a, $b)).Width -gt 0.5 -and ([Drawing.RectangleF]::Intersect($a, $b)).Height -gt 0.5) { return $false } } }; return $true }
$ck = [int[]](0x57, 0x41, 0x53, 0x44, 0x20, 0xA0, 0x01, 0x02, 0x04, 0x05, 0x0D, 300)
$c0 = Cust $ck 0; $c1 = Cust $ck 1; $c2 = Cust $ck 2
T 'perso : une touche par code, ids K<code>, libellés (W A S D, Space, Shift, LMB, RMB, MMB, M4, Enter, molette)' ($c0.Elems.Count -eq 12 -and (E $c0 'K87').Label -eq 'W' -and (E $c0 'K32').Label -eq 'Space' -and (E $c0 'K160').Label -eq 'Shift' -and (E $c0 'K1').Label -eq 'LMB' -and (E $c0 'K2').Label -eq 'RMB' -and (E $c0 'K4').Label -eq 'MMB' -and (E $c0 'K5').Label -eq 'M4' -and (E $c0 'K13').Label -eq 'Enter' -and (E $c0 'K300').Label -eq '#up')
T 'perso : touches et boutons lus (souris incluse), molette = souris brute' ($c0.Vks -contains 1 -and $c0.Vks -contains 0x57 -and $c0.Vks -contains 0xA0 -and $c0.WantMouse -and -not $c0.WantPad)
T 'perso : trois dispositions sans chevauchement' ((NoOverlap $c0) -and (NoOverlap $c1) -and (NoOverlap $c2))
T "perso 'comme le clavier' : W au-dessus de S (décalage du clavier), A à gauche de S, Espace sous les lettres, souris à droite" ([Math]::Abs((E $c0 'K87').R.X - (E $c0 'K83').R.X) -le 12 -and (E $c0 'K87').R.Y -lt (E $c0 'K83').R.Y -and (E $c0 'K65').R.Right -le (E $c0 'K83').R.X -and (E $c0 'K32').R.Y -gt (E $c0 'K83').R.Bottom -and (E $c0 'K1').R.X -gt (E $c0 'K68').R.Right)
T "perso 'une rangée' : toutes sur une ligne, dans l'ordre" (@($c1.Elems | Where-Object { $_.R.Y -ne 0 }).Count -eq 0 -and (E $c1 'K87').R.X -lt (E $c1 'K65').R.X -and (E $c1 'K65').R.X -lt (E $c1 'K1').R.X)
T "perso 'grille' : lignes de 4 touches au plus, plus haute qu'une rangée" ($c2.BaseH -gt 80 -and $c2.BaseW -lt $c1.BaseW)
$caz = Cust ([int[]](0x5A, 0x51)) 0 1
T 'perso AZERTY : Z et Q gardent leur nom et leur place physique (Z au-dessus)' ((E $caz 'K90').Label -eq 'Z' -and (E $caz 'K81').Label -eq 'Q' -and (E $caz 'K90').R.Y -lt (E $caz 'K81').R.Y)
$ce = Cust ([int[]]@()) 0
T 'perso vide : petit cadre sans erreur, rien de lu' ($ce.Vks.Count -eq 0 -and $ce.BaseW -gt 10)
$cc = Cust ([int[]](0x57)) 1; $b = Shot $cc @{ 0x57 = 1 }; $w = E $cc 'K87'; $pin = Px $b (10 + $w.R.X + 5) (10 + $w.R.Y + 5); $b.Dispose()
T 'perso : la touche appuyée s''allume comme les autres overlays' ($pin.R -gt 240 -and $pin.G -gt 240)
T 'perso : touche cliquable dans le picker (K87)' ($c1.HitId((E $c1 'K87').R.X + 5, (E $c1 'K87').R.Y + 5) -eq 'K87')
T 'perso : capture des boutons de souris possible (InputCapture.HeldKey existe, codes valides)' ([OverlayRenderer]::ValidCustom(1) -and [OverlayRenderer]::ValidCustom(300) -and -not [OverlayRenderer]::ValidCustom(3) -and -not [OverlayRenderer]::ValidCustom(0) -and $null -ne [InputCapture].GetMethod('HeldKey'))

# ----- press effects: each one clearly different (same moment after the press, pixels compared) -----
function FxShot([int]$Anim, [double]$At) {
    $r = Cust ([int[]](0x57)) 1; $r.Scale = 200; $r.Build(); $r.Anim = $Anim
    $s = New-Object InputSnapshot; $r.Snap($s); $s.Key[0x57] = $true
    $t = 0.0; while ($t -lt $At - 1e-9) { [void]$r.Step($s, 0.01); $t += 0.01 }
    $b = New-Object Drawing.Bitmap 160, 160; $g = [Drawing.Graphics]::FromImage($b); $g.Clear([Drawing.Color]::Black); $r.Draw($g, 40, 40, 0); $g.Dispose()
    return $b
}
function Get-PxDiff($a, $b) { $n = 0; for ($y = 0; $y -lt 160; $y += 2) { for ($x = 0; $x -lt 160; $x += 2) { $p = $a.GetPixel($x, $y); $q = $b.GetPixel($x, $y); if ([Math]::Abs($p.R - $q.R) + [Math]::Abs($p.G - $q.G) + [Math]::Abs($p.B - $q.B) -gt 60) { $n++ } } }; $n }
$fx = @(); foreach ($m in 0..4) { $fx += ,(FxShot $m 0.12) }
$minD = 99999; $pair = ''
for ($i = 0; $i -lt 5; $i++) { for ($j = $i + 1; $j -lt 5; $j++) { if ($i -eq 0 -and $j -eq 1) { continue }; $d = Get-PxDiff $fx[$i] $fx[$j]; if ($d -lt $minD) { $minD = $d; $pair = "$i/$j" } } }
T "effets d'appui : Instant, Bounce, Glow, Ripple bien différents à 0,12 s (écart min $minD px, $pair)" ($minD -ge 40)
$out = @{}; foreach ($m in 0..4) { $c = 0; for ($x = 0; $x -lt 160; $x++) { if ($fx[$m].GetPixel($x, 35).R -gt 40) { $c++ } }; $out[$m] = $c }
T "effets d'appui : Bounce / Glow / Ripple sortent nettement de la touche, Instant / Fade non ($($out[0]) $($out[1]) $($out[2]) $($out[3]) $($out[4]))" ($out[0] -eq 0 -and $out[1] -eq 0 -and $out[2] -gt 20 -and $out[3] -gt 20 -and $out[4] -gt 10)
foreach ($b in $fx) { $b.Dispose() }
$ra = FxShot 1 0.0; $s = New-Object InputSnapshot; $fd = Cust ([int[]](0x57)) 1; $fd.Anim = 1; $fd.Snap($s); $s.Key[0x57] = $true; [void]$fd.Step($s, 0.2); $s.Key[0x57] = $false; [void]$fd.Step($s, 0.2); $fa = (E $fd 'K87').A
$in = Cust ([int[]](0x57)) 1; $in.Anim = 0; $in.Snap($s); $s.Key[0x57] = $true; [void]$in.Step($s, 0.2); $s.Key[0x57] = $false; [void]$in.Step($s, 0.01); $ia = (E $in 'K87').A; $ra.Dispose()
T "effets d'appui : Fade s'éteint lentement (encore $([Math]::Round($fa, 2)) après 0,2 s), Instant tout de suite ($ia)" ($fa -gt 0.4 -and $ia -eq 0)
$pk = New-Object PressFxPicker
$pk.CopyLook((Cust ([int[]](0x57)) 1))
$a0 = (E $pk.Cell(2) 'K87').A; $pk.Advance(0.4); $a1 = (E $pk.Cell(2) 'K87').A
T "sélecteur d'effet : 5 touches de démo (une par effet), appuyées ensemble ($a0 -> $a1)" ($pk.Count -eq 5 -and $pk.Cell(3).Anim -eq 3 -and $a0 -eq 0 -and $a1 -gt 0.9 -and $pk.SelectedIndex -eq 1)
$fired = 0; $pk.Add_SelectedChanged({ $script:fired++ }); $pk.SetSelectedSilently(4); $pk.SelectedIndex = 4; $pk.SelectedIndex = 2
T "sélecteur d'effet : même API que Segmented (silencieux / événement)" ($pk.SelectedIndex -eq 2)

# ----- screen fit: overlays stay inside the monitor's working area (fake 1920x1040 area) -----
$area = New-Object Drawing.Rectangle 0, 0, 1920, 1040
[ScreenFit]::TestArea = $area
$box = New-Object Drawing.Size 300, 120; $big = New-Object Drawing.Size 600, 400
$br = [ScreenFit]::At($area, $box, 1000, 1000); $br2 = [ScreenFit]::At($area, $big, 1000, 1000)
T "écran : ancré en bas à droite, il grandit vers la gauche et le haut ($br -> $br2)" ($br.X + 300 -eq 1920 -and $br.Y + 120 -eq 1040 -and $br2.X + 600 -eq 1920 -and $br2.Y + 400 -eq 1040)
$huge = [ScreenFit]::At($area, (New-Object Drawing.Size 2500, 1200), 1000, 1000)
T "écran : plus grand que l'écran = collé en haut à gauche, jamais dehors à gauche / en haut ($huge)" ($huge.X -eq 0 -and $huge.Y -eq 0)
$cl = [ScreenFit]::Clamp((New-Object Drawing.Point 1800, 1000), $box, $area)
T "écran : un déplacement hors de l'écran est ramené dedans ($cl)" ([ScreenFit]::Inside((New-Object Drawing.Rectangle $cl, $box), $area))
$area2 = New-Object Drawing.Rectangle -1920, 0, 1920, 1040
$l = [ScreenFit]::At($area2, $box, 0, 1000)
T "écran : second écran à gauche (coordonnées négatives) ($l)" ($l.X -eq -1920 -and $l.Y -eq 920)
$iw = New-Object InputOverlayWindow
$iw.R.ConfigureAll(0, 0, 0, '', $false, 100, 100, 6, 4, 3, 12, 2, 100, '#000000', '#FFFFFF', '#FFFFFF', '#FFFFFF', '#000000', 0, 100, 100, 100, 100)
$iw.PermX = 1000; $iw.PermY = 1000; $iw.Place(); $p1 = $iw.Spot
$iw.R.Scale = 200; $iw.R.Build(); $p2 = $iw.Refit(); $sz = $iw.R.PixelSize
T "overlay clavier à droite : x2 en taille, il reste dans l'écran ($p1 -> $p2, $sz)" ($p2.X + $sz.Width -le 1920 + 2 -and $p2.Y + $sz.Height -le 1040 + 2 -and $p2.X -lt $p1.X -and $p2.X -ge -2)
$iw.Dispose()
$pr = New-Object PerfRenderer; $pr.Cpu = 22; $pr.Gpu = 5; $pr.RamGb = 14.5; $pr.RamPct = 45
$po = New-Object PerfOverlay; $po.R = $pr
$po.PermX = 1000; $po.PermY = 1000; $po.Place(); $q1 = $po.Spot; $pr.SetLook('auto', 160, 100); $q2 = $po.Refit(); $ps2 = $pr.PixelSize
T "stats à droite : plus grandes, elles restent dans l'écran ($q1 -> $q2)" ($q2.X + $ps2.Width -le 1920 + 6 -and $q2.Y + $ps2.Height -le 1040 + 6 -and $q2.X -le $q1.X)
$po.Dispose()
$cd = New-Object CrossDoc; $cd.Mode = 1; $cd.CArm = 9999; $cd.CGap = 9999; $cd.Pad = $true; $cd.PadRange = 9999; $cd.Clamp(); $cpos = New-Object Drawing.Point 0, 0
$small = New-Object Drawing.Rectangle 1920, 0, 800, 600
$cb = [CrossOverlay]::Frame($cd, $small, 0, 0, [ref]$cpos)
T "viseur : jamais plus grand que l'écran, centré dessus (second écran 800 x 600 : $cpos, $($cb.Width) x $($cb.Height))" ($cpos.X -ge 1920 -and $cpos.Y -ge 0 -and $cpos.X + $cb.Width -le 2720 -and $cpos.Y + $cb.Height -le 600)
$cb.Dispose()
[ScreenFit]::TestArea = $null
'@ | Set-Content -Path $ovScript -Encoding UTF8
$ovOut = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File $ovScript -Root $script:Root -IdFile $idFile 2>&1 | ForEach-Object { [string]$_ })
$ovSeen = 0
foreach ($line in $ovOut) {
    if ($line -like 'ok|*') { Check $line.Substring(3) $true; $ovSeen++ }
    elseif ($line -like 'FAIL|*') { Check $line.Substring(5) $false; $ovSeen++ }
    elseif ($line.Trim()) { Write-Host "       $line" -ForegroundColor DarkGray }
}
Check "C# overlays v2 : tous les tests ont tourné ($ovSeen)" ($ovSeen -ge 30)
