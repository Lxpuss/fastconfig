# Per-game profiles, history + undo, crash recovery, streamer mode.
# Dot-sourced by Run-Tests.ps1 (uses its Check, Reset-Ini, $sample, $tmp, fake ini and fake Fortnite process).
# The screen and gamma are fakes ($script:SysIO); Reset-Screen is replaced: the real display is never touched.

foreach ($f in 'TryhardService', 'GameProfiles', 'History', 'Recovery') { $p = Join-Path $script:Root "src\core\$f.ps1"; if (-not (Test-Path -LiteralPath $p)) { $p = Join-Path $script:Root "src\v2\core\$f.ps1" }; . $p }
$script:FakeRes = @(1920, 1080); $script:FakeGamma = $null; $script:FakeResets = 0
$script:SysIO = @{
    Current    = { , @($script:FakeRes[0], $script:FakeRes[1], 60) }
    Native     = { , @(1920, 1080, 60) }
    SetRes     = { param($Res, $Stretch) $w, $h = $Res -split 'x'; $script:FakeRes = @([int]$w, [int]$h); [pscustomobject]@{ Ok = $true; Message = "screen at $Res" } }
    RestoreRes = { $script:FakeRes = @(1920, 1080) }
    Gamma      = { param($b, $c, $g) $script:FakeGamma = "$b/$c/$g"; $true }
}
function Reset-Screen { $script:FakeResets++; $script:FakeRes = @(1920, 1080); $script:FakeGamma = '0/100/100' }

Write-Host "Profils par jeu" -ForegroundColor Cyan
Check 'nom de processus : chemin et .exe retirés' ((ConvertTo-GameExe 'C:\Games\cs2.exe') -eq 'cs2' -and (ConvertTo-GameExe '"VALORANT-Win64-Shipping.exe"') -eq 'VALORANT-Win64-Shipping')
Check 'nom de processus : invalide refusé' ((ConvertTo-GameExe 'a;calc') -eq '' -and (ConvertTo-GameExe '') -eq '' -and (ConvertTo-GameExe ('x' * 80)) -eq '')
$script:Store = New-DefaultStore
Check 'par défaut : Fortnite, préset actuel, activé' (@(Get-Games).Count -eq 1 -and (Get-Games)[0].exe -eq 'FortniteClient-Win64-Shipping' -and (Get-Games)[0].name -eq 'Fortnite' -and (Get-Games)[0].preset -eq '' -and (Get-Games)[0].enabled)
$gl = @(ConvertTo-GameList @([pscustomobject]@{ exe = 'cs2.exe'; preset = 'P'; enabled = $true; extra = 1 }, [pscustomobject]@{ exe = 'CS2' }, [pscustomobject]@{ exe = 'r5apex'; enabled = 'oui' }, 'texte', [pscustomobject]@{ exe = '../x;y' }))
Check 'liste : doublons, invalides et champs inconnus écartés' ($gl.Count -eq 2 -and $gl[0].exe -eq 'cs2' -and $gl[0].name -eq 'Counter-Strike 2' -and -not $gl[0].PSObject.Properties['extra'])
Check 'liste : booléen douteux = désactivé' ($gl[1].name -eq 'Apex Legends' -and $gl[1].enabled -eq $false)
Check 'liste : 24 jeux au maximum' (@(ConvertTo-GameList (1..40 | ForEach-Object { [pscustomobject]@{ exe = "game$_" } })).Count -eq 24)
$a1 = Add-Game 'VALORANT-Win64-Shipping.exe' 'Valo'
Check 'ajout : nom connu, préset gardé' ($a1 -and $a1.name -eq 'VALORANT' -and $a1.preset -eq 'Valo' -and @(Get-Games).Count -eq 2)
Check 'ajout : doublon refusé' ($null -eq (Add-Game 'valorant-win64-shipping'))
Save-Store; Import-Store
Check 'jeux conservés après rechargement (liste à plat)' (@(Get-Games).Count -eq 2 -and (Get-Games)[1].name -eq 'VALORANT' -and (Get-Games)[0].exe -eq 'FortniteClient-Win64-Shipping')
Check 'préset et interrupteur' ((Set-GamePreset 'VALORANT-Win64-Shipping' 'Other') -and (Find-Game 'valorant-win64-shipping').preset -eq 'Other' -and (Set-GameEnabled 'VALORANT-Win64-Shipping' $false) -and -not (Find-Game 'VALORANT-Win64-Shipping').enabled)
Check 'jeu lancé : désactivé ignoré' ($null -eq (Find-RunningGame @('explorer', 'VALORANT-Win64-Shipping')))
[void](Set-GameEnabled 'VALORANT-Win64-Shipping' $true)
Check 'jeu lancé : trouvé (casse ignorée), ordre de la liste' ((Find-RunningGame @('valorant-win64-shipping', 'FortniteClient-Win64-Shipping')).exe -eq 'FortniteClient-Win64-Shipping' -and (Find-RunningGame @('VALORANT-Win64-Shipping')).name -eq 'VALORANT' -and $null -eq (Find-RunningGame @()))
$script:Store.presets = @((New-Profile -Name 'Other' -Bri 7))
Check 'préset du jeu : chargé, ou rien si absent' ((Get-GamePresetProfile (Find-Game 'VALORANT-Win64-Shipping')).bri -eq 7 -and $null -eq (Get-GamePresetProfile (New-GameEntry 'x' 'Nope')) -and $null -eq (Get-GamePresetProfile (Find-Game 'FortniteClient-Win64-Shipping')))
$realGameIO = $script:GameIO.Clone()
$script:GameIO.Windows = { @([pscustomobject]@{ Name = 'notepad'; Title = 'x' }, [pscustomobject]@{ Name = 'Spotify'; Title = 'Spotify Premium' }, [pscustomobject]@{ Name = 'cs2'; Title = 'Counter-Strike 2' }, [pscustomobject]@{ Name = 'VALORANT-Win64-Shipping'; Title = 'V' }, [pscustomobject]@{ Name = 'cs2'; Title = 'dup' }) }
$pk = @(Get-PickableProcesses)
Check 'processus proposés : jeux connus d''abord, sans doublon ni déjà ajouté' ($pk.Count -eq 2 -and $pk[0].Exe -eq 'cs2' -and $pk[0].Known -and $pk[1].Name -eq 'Spotify Premium')
$script:GameIO = $realGameIO
Check 'suppression' ((Remove-Game 'VALORANT-Win64-Shipping') -and @(Get-Games).Count -eq 1)

Write-Host "Historique" -ForegroundColor Cyan
Reset-Ini
$script:Store = New-DefaultStore
$script:Cur = Get-DefaultProfile '1440x1080'
$b0 = Get-SystemState
Check 'état : normal, sans image, graphismes lus' (-not $b0.active -and $b0.res -eq '' -and $null -eq $b0.image -and @($b0.gfx).Count -gt 10 -and $null -eq $b0.snapshot)
# activation simulée (faux écran + vrai faux ini)
$changes = @(Build-GfxChanges $script:Cur)
$script:Store.snapshot = @(Get-GfxSnapshot $changes)
[void](Invoke-GfxApply $changes)
$script:FakeRes = @(1440, 1080); $script:Store.state.active = $true
$e1 = Add-HistoryEntry 'activate' 'Tryhard mode on · Tryhard' $b0
Check 'entrée ajoutée et annulable' ($e1 -and @(Get-History).Count -eq 1 -and (Get-UndoTarget).id -eq $e1.id)
Check 'état actif : écran étiré et image' ((Get-SystemState).res -eq '1440x1080' -and (Get-SystemState).image.con -eq 110)
# relecture depuis le disque : l'annulation doit marcher avec les données rechargées
Save-Store; Import-Store
Check 'historique conservé après rechargement' (@(Get-History).Count -eq 1 -and (Get-UndoTarget).undo.gfx.Count -gt 10)
$u = Invoke-HistoryUndo { $false }
$gs = Read-GfxSettings
Check 'annuler : écran, image et état remis' ($u.Ok -and $script:FakeRes[0] -eq 1920 -and $script:FakeGamma -eq '0/100/100' -and -not $script:Store.state.active)
Check 'annuler : graphismes Fortnite d''origine, snapshot vidé' ($gs.q -eq 3 -and $gs.rend -eq 'sm6' -and $null -eq $script:Store.snapshot)
$h = @(Get-History)
Check 'annuler : entrée marquée, "undo" ajouté, rien d''autre à annuler' ($h.Count -eq 2 -and $h[0].undone -and $h[1].kind -eq 'undo' -and $null -eq (Get-UndoTarget))
Check 'rien à annuler : refus propre' (-not (Invoke-HistoryUndo).Ok)
# retour à une résolution étirée
$script:Store.state.active = $false
$bS = [pscustomobject]@{ active = $true; res = '1280x960'; stretch = $true; image = [pscustomobject]@{ bri = 5; con = 120; gam = 90 }; snapshot = $null; pending = $false; gfx = $null; cross = $false; perf = $false; working = $null }
[void](Add-HistoryEntry 'deactivate' 'Back to normal' $bS)
$u = Invoke-HistoryUndo
Check 'annuler un retour à la normale : résolution et image remises' ($u.Ok -and $script:FakeRes[0] -eq 1280 -and $script:FakeGamma -eq '5/120/90' -and $script:Store.state.active)
# la dernière modification non annulable bloque l'annulation des plus anciennes
[void](Add-HistoryEntry 'activate' 'a' $bS); [void](Add-HistoryEntry 'recover' 'Restored after an unexpected close')
Check 'dernière modification non annulable : rien n''est annulé' ($null -eq (Get-UndoTarget))
$n0 = @(Get-History).Count; Save-Store; Import-Store
Check 'historique rechargé à plat' (@(Get-History).Count -eq $n0 -and $n0 -ge 4 -and (Get-History)[-1].kind -eq 'recover' -and (Get-History)[0].kind -eq 'activate')
# regroupement des curseurs
$script:Store.history = @()
[void](Add-HistoryEntry 'image' 'Image 1' $bS); [void](Add-HistoryEntry 'image' 'Image 2' $null -Coalesce)
$h = @(Get-History)
Check 'curseurs : une seule entrée, état d''avant gardé' ($h.Count -eq 1 -and $h[0].text -eq 'Image 2' -and $h[0].undo.res -eq '1280x960')
# plafond
for ($i = 0; $i -lt 130; $i++) { [void](Add-HistoryEntry 'preset' "p$i" $bS) }
$h = @(Get-History)
Check 'plafond : 100 entrées, état gardé pour les 12 dernières seulement' ($h.Count -eq 100 -and $h[99].text -eq 'p129' -and @($h | Where-Object { $null -ne $_.undo }).Count -eq 12 -and $null -ne $h[99].undo)
$hl = @(ConvertTo-HistoryList @([pscustomobject]@{ kind = 'evil'; t = (Get-Date).ToString('o'); text = 'x' }, [pscustomobject]@{ kind = 'preset'; t = 'pas une date'; text = 'x' }, [pscustomobject]@{ kind = 'preset'; t = (Get-Date).ToString('o'); text = ("a`nb" + ('z' * 300)); undone = 'oui' }))
Check 'lecture : type et date invalides écartés, texte nettoyé et borné' ($hl.Count -eq 1 -and $hl[0].text -notmatch "`n" -and $hl[0].text.Length -eq 160 -and $hl[0].undone -eq $false)
$now = Get-Date '2026-12-05T15:00:00'
Check 'heure : aujourd''hui, hier, plus ancien' ((Format-HistoryTime '2026-12-05T09:05:00' $now) -eq '09:05' -and (Format-HistoryTime '2026-12-04T23:10:00' $now) -eq 'Yesterday 23:10' -and (Format-HistoryTime '2026-11-20T08:00:00' $now) -eq '20 Nov 08:00')

Write-Host "Reprise après plantage" -ForegroundColor Cyan
$script:Store = New-DefaultStore
Clear-RunMarker
Check 'pas de marqueur : fermeture propre' (-not (Test-UncleanExit) -and -not (Test-RecoveryNeeded))
Set-RunMarker
Check 'marqueur sans rien de modifié : pas de question' ((Test-UncleanExit) -and -not (Test-RecoveryNeeded))
Reset-Ini
$script:Cur = Get-DefaultProfile '1440x1080'
$changes = @(Build-GfxChanges $script:Cur)
$script:Store.snapshot = @(Get-GfxSnapshot $changes); [void](Invoke-GfxApply $changes)
$script:Store.state.active = $true; $script:FakeRes = @(1440, 1080); $script:FakeGamma = '0/110/110'
Check 'plantage en mode Tryhard : question posée' (Test-RecoveryNeeded)
$script:FakeResets = 0
$cr = Invoke-CrashRestore
$gs = Read-GfxSettings
Check 'restauration : écran et image remis' ($script:FakeResets -ge 1 -and $script:FakeRes[0] -eq 1920 -and $script:FakeGamma -eq '0/100/100' -and -not $script:Store.state.active)
Check 'restauration : résolution en jeu d''origine (qualité aussi), plus rien à restaurer' ($cr.Ok -and (Get-IniAnyValue (Read-IniLines $script:App.IniPath) 'ResolutionSizeX') -eq '1920' -and $gs.q -ne 0 -and $null -eq $script:Store.snapshot -and -not (Test-LeftoverState))
Check 'restauration : notée dans l''historique, non annulable' ((@(Get-History))[-1].kind -eq 'recover' -and $null -eq (Get-UndoTarget))
$script:Store.state | Add-Member -NotePropertyName pendingRestore -NotePropertyValue $true -Force
Check 'graphismes en attente = reste à restaurer' (Test-LeftoverState)
$script:Store.state.pendingRestore = $false
Clear-RunMarker
Check 'fermeture propre : marqueur effacé' (-not (Test-UncleanExit))
Check 'réglages : streamer coupé, overlays visibles ; valeurs douteuses' ((New-DefaultSettings).streamerMode -eq $false -and (New-DefaultSettings).streamOverlays -and (Merge-Settings ([pscustomobject]@{ streamerMode = 'yes'; streamOverlays = 0 })).streamerMode -eq $false -and (Merge-Settings ([pscustomobject]@{ streamOverlays = 0 })).streamOverlays)

Write-Host "Mode streamer (affinité d'affichage, fenêtres non affichées)" -ForegroundColor Cyan
if ([Environment]::OSVersion.Version.Build -ge 19041) {
    $cg = Join-Path $tmp 'capture-test.ps1'
    @'
param($Root)
. (Join-Path $Root 'src\core\Paths.ps1')   # Tx
$loader = [IO.File]::ReadAllText((Join-Path $Root 'src\native\Loader.ps1'))
$files = @([regex]::Matches($loader, "'(src\\[\w\\]+\.cs)'") | ForEach-Object { Join-Path $Root $_.Groups[1].Value })
Add-Type -Path $files -ReferencedAssemblies 'System.Windows.Forms','System.Drawing' -ErrorAction Stop
$main = New-Object Windows.Forms.Form; $null = $main.Handle
$p = New-Object PerfOverlay; $c = New-Object CrossOverlay; $d = New-Object Windows.Forms.Form
[CaptureGuard]::Configure($true, $true, $main)
$null = $p.Handle; $null = $c.Handle; $null = $d.Handle; [CaptureGuard]::Sync()
$a = "$([CaptureGuard]::Query($p.Handle)) $([CaptureGuard]::Query($c.Handle)) $([CaptureGuard]::Query($d.Handle)) $([CaptureGuard]::Query($main.Handle))"
[CaptureGuard]::Configure($true, $false, $main); $b = "$([CaptureGuard]::Query($c.Handle))"
[CaptureGuard]::Configure($false, $false, $main); $z = "$([CaptureGuard]::Query($p.Handle)) $([CaptureGuard]::Query($c.Handle))"
"$a|$b|$z"
'@ | Set-Content -Path $cg -Encoding UTF8
    $res = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File $cg -Root $script:Root 2>&1 | Out-String).Trim()
    Check "moniteur masqué, crosshair visible, fenêtre et dialogues jamais ($res)" ($res -eq '17 0 0 0|17|0 0')
} else { Write-Host '  (ignoré : Windows antérieur à 10 2004)' -ForegroundColor DarkGray }
# Recording must never be blocked by default (a screen recorder refused to record while FastConfig ran):
# default settings = streamer mode off, every window of every overlay / dialog type has display affinity 0 (none),
# and SetWindowDisplayAffinity exists in ONE file only (src\ui\CaptureGuard.cs).
Write-Host "Capture : aucune protection par défaut" -ForegroundColor Cyan
$hits = @(Get-ChildItem (Join-Path $script:Root 'src') -Recurse -Include *.cs, *.ps1 | Select-String -Pattern 'SetWindowDisplayAffinity' -SimpleMatch | ForEach-Object { Split-Path $_.Path -Leaf } | Sort-Object -Unique)
# ScreenShot.cs: excluded only for the moment of a screen picture, then each window's own value is put back
Check "SetWindowDisplayAffinity : CaptureGuard.cs et ScreenShot.cs seulement ($($hits -join ','))" (($hits -join ',') -eq 'CaptureGuard.cs,ScreenShot.cs')
Check 'capture : streamerMode faux par défaut, jamais à vrai avec une valeur douteuse' ((New-DefaultSettings).streamerMode -eq $false -and (Merge-Settings ([pscustomobject]@{ streamerMode = 1 })).streamerMode -eq $false)
if ([Environment]::OSVersion.Version.Build -ge 19041) {
    $cg2 = Join-Path $tmp 'capture-default.ps1'
    @'
param($Root)
. (Join-Path $Root 'src\core\Paths.ps1')   # Tx
$loader = [IO.File]::ReadAllText((Join-Path $Root 'src\native\Loader.ps1'))
$files = @([regex]::Matches($loader, "'(src\\[\w\\]+\.cs)'") | ForEach-Object { Join-Path $Root $_.Groups[1].Value })
Add-Type -Path $files -ReferencedAssemblies 'System.Windows.Forms','System.Drawing' -ErrorAction Stop
$main = New-Object Windows.Forms.Form; $null = $main.Handle
# never configured, then configured off (what the app does at start with default settings)
$out = @()
foreach ($mode in 'fresh', 'off') {
    if ($mode -eq 'off') { [CaptureGuard]::Configure($false, $true, $main) }
    foreach ($t in 'PerfOverlay', 'CrossOverlay', 'InputOverlayWindow', 'DecorWindow', 'QuickOsd', 'QuickMenu', 'AlertOverlay', 'NpWindow', 'SessionOverlay', 'ApplyOverlay', 'PageFade', 'HeadlessForm', 'Windows.Forms.Form') {
        try { $w = New-Object $t; $null = $w.Handle; [CaptureGuard]::Sync(); $out += "$mode/$t=$([CaptureGuard]::Query($w.Handle))"; $w.Dispose() } catch { $out += "$mode/$t=skip" }
    }
    $out += "$mode/main=$([CaptureGuard]::Query($main.Handle))"
}
$out -join ' '
'@ | Set-Content -Path $cg2 -Encoding UTF8
    $res2 = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File $cg2 -Root $script:Root 2>&1 | Out-String).Trim()
    $items = @($res2 -split ' ' | Where-Object { $_ -match '=' })
    $bad = @($items | Where-Object { $_ -notmatch '=(0|skip)$' })
    $ok = @($items | Where-Object { $_ -match '=0$' })
    Check "fenêtres : affinité 0 par défaut ($($ok.Count) fenêtres, hors-norme : $($bad -join ','))" ($items.Count -ge 20 -and $bad.Count -eq 0 -and $ok.Count -ge 14 -and $res2 -match 'fresh/PerfOverlay=0' -and $res2 -match 'fresh/DecorWindow=0')
}

