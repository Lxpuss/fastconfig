# Tests automatiques du noyau (sans interface, sans toucher au vrai Fortnite ni aux vraies donnees).
# Utilisation :  powershell -ExecutionPolicy Bypass -File tests\Run-Tests.ps1
$ErrorActionPreference = 'Stop'
$script:Root = Split-Path $PSScriptRoot -Parent
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('tryhard-tests-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $tmp | Out-Null
$env:TRYHARD_DATA = Join-Path $tmp 'data'
$env:TRYHARD_LANG = 'en'   # every test sees English text (inherited by the child test processes); I18nTests sets its own
# The V2 features (src\v2, hidden in V1, src\core\Paths.ps1) keep their tests: on for this suite and its child processes.
# V1Tests.ps1 switches it off again: it checks the V1 product as it ships.
$env:TRYHARD_V2 = '1'

# Same core files, same order as TryhardSwitch.ps1 (list read from it, tests\Load-App.ps1: it cannot go stale).
. (Join-Path $PSScriptRoot 'Load-App.ps1')
foreach ($p in (Get-AppLoadList $script:Root 'core')) { . $p }

# Environnement factice : faux ini, faux nom de processus (on ne touche jamais au vrai jeu).
$script:App.IniPath = Join-Path $tmp 'GameUserSettings.ini'
$script:App.FortniteProc = 'tryhard-faux-processus-inexistant'

$sample = @'
[/Script/FortniteGame.FortGameUserSettings]
bUseVSync=False
FrameRateLimit=0.000000
ResolutionSizeX=1920
ResolutionSizeY=1080
LastUserConfirmedResolutionSizeX=1920
LastUserConfirmedResolutionSizeY=1080
FullscreenMode=0

[ScalabilityGroups]
sg.ViewDistanceQuality=3
sg.ShadowQuality=3
sg.AntiAliasingQuality=3
sg.TextureQuality=3
sg.EffectsQuality=3
sg.PostProcessQuality=3
sg.FoliageQuality=3
sg.ShadingQuality=3
sg.GlobalIlluminationQuality=3
sg.ReflectionQuality=3
sg.LandscapeQuality=3
sg.ResolutionQuality=100.000000

[D3DRHIPreference]
PreferredFeatureLevel=sm6
'@

$pass = 0; $fail = 0
function Check([string]$Name, $Condition) {
    if ($Condition) { $script:pass++; Write-Host "  ok   $Name" -ForegroundColor DarkGreen }
    else { $script:fail++; Write-Host "  FAIL $Name" -ForegroundColor Red }
}
function Reset-Ini { [IO.File]::WriteAllText($script:App.IniPath, $sample, (New-Object Text.UTF8Encoding $false)) }

Write-Host "Profils" -ForegroundColor Cyan
$p = New-Profile -Name '  ' -Res 'abc' -Bri 999 -Con -5 -Gam 'x' -Gq 9 -G3d 3 -Gfps 99999 -Rend 'rm -rf'
Check 'nom vide -> Sans nom' ($p.name -eq 'Sans nom')
Check 'resolution invalide vidée' ($p.res -eq '')
Check 'valeurs bornées' ($p.bri -eq 30 -and $p.con -eq 50 -and $p.gam -eq 100 -and $p.gq -eq 3 -and $p.g3d -eq 50 -and $p.gfps -eq 1000)
Check 'rendu inconnu vidé' ($p.rend -eq '')
$d = Get-DefaultProfile '1440x1080'
Check 'profil par défaut' ($d.name -eq 'Tryhard' -and $d.res -eq '1440x1080' -and $d.rend -eq 'es31')

Write-Host "Modules et crosshair" -ForegroundColor Cyan
$m = New-Profile -Name 'm' -MCross $true -Cross ([pscustomobject]@{ shape = 9; color = 'rouge'; arm = 500; pad = $true })
Check 'crosshair borné' ($m.cross.mode -eq 'classic' -and $m.cross.classic.color -eq '#00FF78' -and $m.cross.classic.arm -eq 60 -and $m.cross.pad)
Check 'modules conservés' ($m.mCross -and $m.mScreen -and $m.mGfx)
$m2 = Import-ProfileCode (Export-ProfileCode $m)
Check 'crosshair dans le code de partage' ($m2.mCross -and $m2.cross.classic.arm -eq 60)

Write-Host "Overlays de touches" -ForegroundColor Cyan
$ov = New-Profile -Name 'o'
Check 'overlays : module coupé par défaut' ($ov.mOver -eq $false -and $ov.over.layout -eq 'qwerty')
Check 'overlays : 4 types avec défauts, aucun allumé au départ (P2)' (-not $ov.over.wasd.on -and -not $ov.over.mouse.on -and -not $ov.over.kb.on -and -not $ov.over.pad.on -and $ov.over.kb.scale -eq 80 -and $ov.over.wasd.fill -eq '#000000' -and $ov.over.wasd.fillOn -eq '#FFFFFF')
$old = ConvertTo-Profile ([pscustomobject]@{ name = 'vieux'; bri = 5 })
Check 'ancien profil sans overlays : défauts' ($old.mOver -eq $false -and $old.over.wasd.x -eq 15 -and $old.over.pad.opt -eq 0)
$badOver = [pscustomobject]@{ layout = 'AZERTY'; kb = [pscustomobject]@{ on = 'oui'; x = 99999; y = -5; scale = 9; alpha = 0; radius = 99; speed = 50; opt = 7; fill = 'rouge'; border = 'RAINBOW'; label = '#abcdef'; fillOn = '#12345'; labelOn = '$(calc)'; extra = 'x' }; pad = 'n importe quoi'; mouse = 42 }
$bo = New-OverlayConfig $badOver
Check 'overlays : valeurs bornées' ($bo.layout -eq 'azerty' -and $bo.kb.x -eq 1000 -and $bo.kb.y -eq 0 -and $bo.kb.scale -eq 50 -and $bo.kb.alpha -eq 20 -and $bo.kb.radius -eq 20 -and $bo.kb.speed -eq 10 -and $bo.kb.opt -eq 1)
Check 'overlays : booléen douteux = défaut' ($bo.kb.on -eq $false)
Check 'overlays : couleurs strictes (hex, rainbow -> preset, sinon défaut)' ($bo.kb.fill -eq '#000000' -and $bo.kb.border -eq (Get-FxRainbowSpec 10) -and $bo.kb.label -eq '#ABCDEF' -and $bo.kb.fillOn -eq '#FFFFFF' -and $bo.kb.labelOn -eq '#000000')
Check 'overlays : champ inconnu écarté' (-not $bo.kb.PSObject.Properties['extra'])
Check 'overlays : objet invalide = défauts' ($bo.pad.x -eq 985 -and $bo.mouse.opt -eq 1)
Check 'overlays : layout inconnu = qwerty' ((New-OverlayConfig ([pscustomobject]@{ layout = 'dvorak' })).layout -eq 'qwerty')
$mo = New-Profile -Name 'm' -MOver $true -Over ([pscustomobject]@{ layout = 'azerty'; pad = [pscustomobject]@{ on = $true; opt = 1; x = 10; fillOn = 'rainbow' } })
$mo2 = Import-ProfileCode (Export-ProfileCode $mo)
Check 'overlays dans le code de partage' ($mo2.mOver -and $mo2.over.layout -eq 'azerty' -and $mo2.over.pad.on -and $mo2.over.pad.opt -eq 1 -and $mo2.over.pad.x -eq 10 -and $mo2.over.pad.fillOn -eq (Get-FxRainbowSpec 4))
$evilO = 'TRYHARD1:' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('{"name":"x","mOver":"true","over":{"kb":{"on":true,"x":"1e9","fill":"#00FF00; calc"}}}'))
$eo = Import-ProfileCode $evilO
Check 'overlays : code malveillant neutralisé' ($eo -and $eo.mOver -eq $false -and $eo.over.kb.on -and $eo.over.kb.x -eq 1000 -and $eo.over.kb.fill -eq '#000000')
Check 'style tout fait reconnu' ((Get-OverlayStyleIndex $ov.over.wasd) -eq 0)
Set-OverlayStyle $ov.over.wasd 'Rainbow'
Check 'style Rainbow appliqué' ($ov.over.wasd.border -eq $script:FxPresets.Rainbow -and $ov.over.wasd.fillOn -eq $script:FxPresets.Rainbow -and $ov.over.wasd.labelOn -eq '#000000' -and (Get-OverlayStyleIndex $ov.over.wasd) -eq 2)
$ov.over.wasd.label = '#FF0000'
Check 'style perso = aucun style' ((Get-OverlayStyleIndex $ov.over.wasd) -eq -1)
$pl = Get-PerfLook ([pscustomobject]@{ perfColor = 'Rainbow'; perfScale = 999; perfAlpha = 'x' })
Check 'moniteur : apparence bornée' ($pl.color -eq $script:FxPresets.Rainbow -and $pl.scale -eq 160 -and $pl.alpha -eq 100)
Check 'moniteur : couleur invalide = auto' ((Get-PerfLook ([pscustomobject]@{ perfColor = 'bleu' })).color -eq 'auto' -and (Get-PerfLook $null).color -eq 'auto' -and (Get-PerfLook (New-DefaultSettings)).scale -eq 100)

Write-Host "Codes de partage" -ForegroundColor Cyan
$code = Export-ProfileCode $d
$back = Import-ProfileCode $code
Check 'aller-retour identique' ((ConvertTo-Json $back -Compress) -eq (ConvertTo-Json $d -Compress))
Check 'code invalide refusé' ($null -eq (Import-ProfileCode 'n importe quoi'))
$evil = 'TRYHARD1:' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('{"name":"x$(calc)","res":"1x1; calc","bri":9999,"rend":"; calc","extra":"x"}'))
$e = Import-ProfileCode $evil
Check 'code malveillant neutralisé' ($e -and $e.res -eq '' -and $e.bri -eq 30 -and $e.rend -eq '' -and -not $e.PSObject.Properties['extra'])

Write-Host "Ini : écriture puis restauration" -ForegroundColor Cyan
Reset-Ini
$orig = [IO.File]::ReadAllText($script:App.IniPath)
$changes = @(Build-GfxChanges $d)
$script:Store = New-DefaultStore
$snap = @(Get-GfxSnapshot $changes)
$r = Invoke-GfxApply $changes
Check 'application ok' ($r.Ok -and $r.Changed -and -not $r.Relaunched)
$s = Read-GfxSettings
Check 'valeurs écrites (le rendu ne fait pas partie du préréglage)' ($s.q -eq 0 -and $s.rend -eq 'sm6' -and $s.fps -eq 0 -and -not $s.vs)
$lines = Read-IniLines $script:App.IniPath
Check 'résolution écrite partout' ((Get-IniValue $lines '/Script/FortniteGame.FortGameUserSettings' 'ResolutionSizeX') -eq '1440' -and (Get-IniValue $lines '/Script/FortniteGame.FortGameUserSettings' 'LastUserConfirmedResolutionSizeY') -eq '1080')
Check 'sauvegarde créée (.fastconfig-backup)' ((Test-Path "$($script:App.IniPath).fastconfig-backup") -and (Get-FortniteBackupPath) -like '*.fastconfig-backup')
$again = Invoke-GfxApply $changes
Check 'deuxième application = rien à faire' ($again.Ok -and -not $again.Changed)
$r2 = Invoke-GfxApply @(Get-GfxRestoreChanges $snap -All)
Check 'restauration ok' ($r2.Ok -and $r2.Changed)
$now = [IO.File]::ReadAllText($script:App.IniPath)
Check 'fichier identique à l''original' (($now -replace "`r`n", "`n").Trim() -eq ($orig -replace "`r`n", "`n").Trim())
Check 'aucune clé parasite' (-not ($now -match 'System\.Windows'))

Write-Host "Ini : clés absentes" -ForegroundColor Cyan
$small = New-Object Collections.Generic.List[string]; $small.Add('[ScalabilityGroups]'); $small.Add('sg.ViewDistanceQuality=2')
Set-IniValue $small 'D3DRHIPreference' 'PreferredFeatureLevel' 'es31' $true
Check 'only=true ne crée pas la section' ($small.Count -eq 2)
Set-IniValue $small 'ScalabilityGroups' 'sg.ResolutionQuality' '80.000000' $false
Check 'only=false crée la clé' ((Get-IniValue $small 'ScalabilityGroups' 'sg.ResolutionQuality') -eq '80.000000')

Write-Host "Fortnite ouvert : refus par défaut" -ForegroundColor Cyan
Reset-Ini
$script:App.FortniteProc = 'powershell'   # un processus qui tourne forcément : simule "jeu ouvert"
$before = [IO.File]::ReadAllText($script:App.IniPath)
$deny = Invoke-GfxApply $changes
Check 'refus sans confirmation' (-not $deny.Ok -and -not $deny.Changed)
Check 'fichier intact après refus' ([IO.File]::ReadAllText($script:App.IniPath) -eq $before)
$script:App.FortniteProc = 'tryhard-faux-processus-inexistant'

Write-Host "Stockage" -ForegroundColor Cyan
Import-Store
Check 'store créé' (Test-Path $script:App.DataFile)
Save-Preset $d; Save-Preset (New-Profile -Name 'Autre' -Gq 1)
Check '2 presets' (@(Get-Presets).Count -eq 2)
Save-Preset (New-Profile -Name 'Tryhard' -Gq 2)
Check 'même nom = remplacé' (@(Get-Presets).Count -eq 2 -and ((Get-Presets | Where-Object name -eq 'Tryhard').gq -eq 2))
Check 'nom unique' ((Get-UniquePresetName 'Autre') -eq 'Autre (2)')
$null = Remove-Preset 'Autre'
$script:Store.settings.hotkeyEnabled = $true; Save-Store
$script:Store = $null; Import-Store
Check 'rechargement fidèle' (@(Get-Presets).Count -eq 1 -and $script:Store.settings.hotkeyEnabled -eq $true)
[IO.File]::WriteAllText($script:App.DataFile, '{ pas du json', (New-Object Text.UTF8Encoding $false))
Remove-Item -LiteralPath "$($script:App.DataFile).bak" -Force -ErrorAction SilentlyContinue   # no copy to fall back on (the fallback: tests\FinalFixTests.ps1)
$script:Store = $null; Import-Store
Check 'fichier corrompu -> mis de côté' ((Test-Path "$($script:App.DataFile).corrupt") -and @(Get-Presets).Count -eq 0)

Write-Host "Migration de l'ancien format" -ForegroundColor Cyan
$legacy = '{"presets":[{"name":"Tryhard","res":"1440x1080","bri":0,"con":110,"gam":110,"gq":0,"g3d":100,"gfps":0,"gvs":false,"rend":"es31"}],"snap":[{"section":"ScalabilityGroups","key":"sg.ShadowQuality","value":"3"}],"launch":true,"stretch":true}'
$st = Convert-LegacyStore ($legacy | ConvertFrom-Json)
Check 'preset migré' (@($st.presets).Count -eq 1 -and $st.presets[0].con -eq 110)
Check 'snapshot migré + mode actif' (@($st.snapshot).Count -eq 1 -and $st.state.active)

Write-Host "Résolutions" -ForegroundColor Cyan
Check 'parse 1440x1080' ((ConvertTo-Resolution '1440x1080').W -eq 1440)
Check 'parse invalide' ($null -eq (ConvertTo-Resolution '14x'))

Write-Host "Macros : déclencheurs et touches" -ForegroundColor Cyan
$sp = ConvertTo-MacroSpec 'ctrl+alt+1'
Check 'déclencheur normalisé' ($sp -and $sp.Text -eq 'Ctrl + Alt + 1' -and $sp.Mods -eq 3 -and $sp.Vk -eq 49)
Check 'déclencheur F-touche' ((ConvertTo-MacroSpec 'Maj + F9').Vk -eq 0x78)
Check 'déclencheur sans modificateur refusé' ($null -eq (ConvertTo-MacroSpec 'T'))
Check 'déclencheur sans touche refusé' ($null -eq (ConvertTo-MacroSpec 'Ctrl + Alt'))
Check 'déclencheur à deux touches refusé' ($null -eq (ConvertTo-MacroSpec 'Ctrl + A + B'))
Check 'déclencheur modificateur doublé refusé' ($null -eq (ConvertTo-MacroSpec 'Ctrl + Ctrl + A'))
Check 'déclencheur F25 refusé' ($null -eq (ConvertTo-MacroSpec 'Ctrl + F25'))
$ks = ConvertTo-KeySequence 'Ctrl+C'
Check 'touches ensemble' ($ks -and @($ks.Steps).Count -eq 1 -and (@($ks.Steps[0]) -join ',') -eq '17,67')
$ks2 = ConvertTo-KeySequence 'F5, F6'
Check 'touches à la suite' ($ks2 -and @($ks2.Steps).Count -eq 2 -and $ks2.Steps[1][0] -eq 0x75)
Check 'touches inconnues refusées' ($null -eq (ConvertTo-KeySequence 'Ctrl+Bidule'))
Check 'modificateur seul refusé' ($null -eq (ConvertTo-KeySequence 'Ctrl'))
Check 'trop d''étapes refusé' ($null -eq (ConvertTo-KeySequence ((1..11 | ForEach-Object { 'A' }) -join ',')))
Check 'trop de touches refusé' ($null -eq (ConvertTo-KeySequence 'Ctrl+Alt+Maj+A+B'))

Write-Host "Macros : validation" -ForegroundColor Cyan
function New-RawMacro($n = 'M', $t = 'Ctrl + Alt + 1', $a = 'activate', $g = '', $e = $true) { [pscustomobject]@{ name = $n; trigger = $t; action = $a; arg = $g; enabled = $e } }
Check 'macro valide' ((ConvertTo-Macro (New-RawMacro)).trigger -eq 'Ctrl + Alt + 1')
Check 'nom vide refusé' ($null -eq (ConvertTo-Macro (New-RawMacro '  ')))
Check 'nom trop long refusé' ($null -eq (ConvertTo-Macro (New-RawMacro ('x' * 41))))
Check 'nom avec caractère de contrôle refusé' ($null -eq (ConvertTo-Macro (New-RawMacro "a`nb")))
Check 'action inconnue refusée' ($null -eq (ConvertTo-Macro (New-RawMacro 'M' 'Ctrl + Alt + 1' 'format-c')))
Check 'enabled non booléen refusé' ($null -eq (ConvertTo-Macro (New-RawMacro 'M' 'Ctrl + Alt + 1' 'activate' '' 'oui')))
Check 'arg ignoré pour une action sans argument' ((ConvertTo-Macro (New-RawMacro 'M' 'Ctrl + Alt + 1' 'activate' 'calc.exe')).arg -eq '')
Check 'preset sans nom refusé' ($null -eq (ConvertTo-Macro (New-RawMacro 'M' 'Ctrl + Alt + 1' 'preset' '')))
Check 'lancement : chemin complet accepté' ($null -ne (ConvertTo-Macro (New-RawMacro 'M' 'Ctrl + Alt + 1' 'launch' 'C:\Windows\notepad.exe')))
Check 'lancement : lien https accepté' ($null -ne (ConvertTo-Macro (New-RawMacro 'M' 'Ctrl + Alt + 1' 'launch' 'https://exemple.fr/page')))
Check 'lancement : chemin relatif refusé' ($null -eq (ConvertTo-Macro (New-RawMacro 'M' 'Ctrl + Alt + 1' 'launch' 'notepad.exe')))
Check 'lancement : autre schéma refusé' ($null -eq (ConvertTo-Macro (New-RawMacro 'M' 'Ctrl + Alt + 1' 'launch' 'file:///C:/x')))
Check 'lancement : trop long refusé' ($null -eq (ConvertTo-Macro (New-RawMacro 'M' 'Ctrl + Alt + 1' 'launch' ('C:\' + ('a' * 300)))))
Check 'touches invalides refusées' ($null -eq (ConvertTo-Macro (New-RawMacro 'M' 'Ctrl + Alt + 1' 'keys' 'Ctrl+')))
$hand = ConvertTo-Macro @{ name = 'H'; trigger = 'Alt + F8'; action = 'keys'; arg = 'F5,F6' }
Check 'macro depuis hashtable (enabled absent = actif)' ($hand -and $hand.enabled -and $hand.action -eq 'keys')

Write-Host "Macros : liste et persistance" -ForegroundColor Cyan
$script:Store = New-DefaultStore
Check 'défauts : macros vides, module coupé, touches en jeu bloquées' (@($script:Store.macros).Count -eq 0 -and $script:Store.settings.macrosEnabled -eq $false -and $script:Store.settings.macroKeysInGames -eq $false)
$script:Store.settings.hotkey = 'Ctrl + Alt + T'
$r1 = Save-Macro (New-RawMacro 'Tryhard' 'Ctrl + Alt + 1' 'preset' 'Tryhard')
Check 'ajout' ($r1.Ok -and @(Get-Macros).Count -eq 1)
$r2 = Save-Macro (New-RawMacro 'tryhard' 'Ctrl + Alt + 2' 'activate')
Check 'nom en double refusé (insensible à la casse)' (-not $r2.Ok -and $r2.Message -match 'already')
$r3 = Save-Macro (New-RawMacro 'Autre' 'ctrl+alt+1' 'deactivate')
Check 'déclencheur en double refusé' (-not $r3.Ok -and $r3.Message -match 'Tryhard')
$r4 = Save-Macro (New-RawMacro 'Conflit' 'Ctrl + Alt + T' 'activate')
Check 'conflit avec le raccourci principal refusé' (-not $r4.Ok -and $r4.Message -match 'main Tryhard')
$r5 = Save-Macro (New-RawMacro 'Tryhard 2' 'Ctrl + Alt + 1' 'preset' 'Tryhard') 'Tryhard'
Check 'modification : son propre déclencheur n''est pas un conflit' ($r5.Ok -and @(Get-Macros).Count -eq 1 -and (Get-Macros)[0].name -eq 'Tryhard 2')
Check 'modification d''une macro inexistante refusée' (-not (Save-Macro (New-RawMacro 'Z' 'Ctrl + Alt + 9') 'Fantôme').Ok)
$null = Save-Macro (New-RawMacro 'Touches' 'Ctrl + Alt + 3' 'keys' 'Ctrl+C')
$null = Save-Macro (New-RawMacro 'Site' 'Ctrl + Alt + 4' 'launch' 'https://exemple.fr' $false)
Check 'résumé pour la liste' ((Format-MacroLine (Get-Macros)[0]) -eq 'Ctrl + Alt + 1  →  Load preset Tryhard')
$script:Store = New-DefaultStore
$vks = 65..90 | ForEach-Object { [string][char]$_ }
foreach ($c in $vks) { $null = Save-Macro (New-RawMacro "n$c" "Ctrl + Alt + $c") }
foreach ($c in 0..9) { $null = Save-Macro (New-RawMacro "d$c" "Ctrl + Maj + $c") }
Check 'limite de 30 macros' (@(Get-Macros).Count -eq 30 -and -not (Save-Macro (New-RawMacro 'trop' 'Ctrl + Maj + F1')).Ok)
$script:Store = New-DefaultStore
$null = Save-Macro (New-RawMacro 'Tryhard' 'Ctrl + Alt + 1' 'preset' 'Tryhard')
$null = Save-Macro (New-RawMacro 'Touches' 'Ctrl + Alt + 3' 'keys' 'Ctrl+C')
$script:Store.settings.macrosEnabled = $true; $script:Store.settings.macroKeysInGames = $true; Save-Store
$script:Store = $null; Import-Store
Check 'macros rechargées' (@(Get-Macros).Count -eq 2 -and (Get-Macros)[1].arg -eq 'Ctrl+C' -and $script:Store.settings.macrosEnabled -and $script:Store.settings.macroKeysInGames)
$raw = Get-Content -Raw -Encoding UTF8 $script:App.DataFile | ConvertFrom-Json
$bad = @(
    @{ name = 'ok'; trigger = 'Ctrl + Alt + 5'; action = 'activate' },
    @{ name = 'mauvaise action'; trigger = 'Ctrl + Alt + 6'; action = 'rm' },
    @{ name = 'ok'; trigger = 'Ctrl + Alt + 7'; action = 'activate' },
    @{ name = 'même touche'; trigger = 'ctrl+alt+5'; action = 'deactivate' },
    @{ name = 'lancement louche'; trigger = 'Ctrl + Alt + 8'; action = 'launch'; arg = 'calc.exe' }
)
$raw.macros = $bad
$raw.settings.macrosEnabled = 'oui'
[IO.File]::WriteAllText($script:App.DataFile, (ConvertTo-Json $raw -Depth 8), (New-Object Text.UTF8Encoding $false))
$script:Store = $null; Import-Store
Check 'lecture : invalides et doublons écartés' (@(Get-Macros).Count -eq 1 -and (Get-Macros)[0].name -eq 'ok')
Check 'lecture : booléen douteux = coupé' ($script:Store.settings.macrosEnabled -eq $false)
Check 'suppression' ((Remove-Macro 'ok') -and @(Get-Macros).Count -eq 0)

Write-Host "Macros : exécution (sans envoyer de vraies touches)" -ForegroundColor Cyan
$script:Store = New-DefaultStore
$script:Store.settings.macrosEnabled = $true
Save-Preset (New-Profile -Name 'Tryhard')
$script:Calls = New-Object Collections.Generic.List[string]
$hooks = @{
    Activate = { $script:Calls.Add('activate') }; Deactivate = { $script:Calls.Add('deactivate') }
    ToggleScreen = { $script:Calls.Add('screen') }; ToggleCrosshair = { $script:Calls.Add('cross'); $true }
    LoadPreset = { param($n) $script:Calls.Add("preset:$n") }; Launch = { param($t) $script:Calls.Add("launch:$t") }
    SendKeys = { param($s) $script:Calls.Add('keys:' + @($s.Steps).Count) }
}
$r = Invoke-Macro (New-RawMacro 'a' 'Ctrl + Alt + 1' 'activate') $hooks
Check 'activate' ($r.Ok -and $script:Calls[-1] -eq 'activate')
$r = Invoke-Macro (New-RawMacro 'a' 'Ctrl + Alt + 1' 'toggleCrosshair') $hooks
Check 'toggleCrosshair' ($r.Ok -and $script:Calls[-1] -eq 'cross' -and $r.Message -match 'shown')
$r = Invoke-Macro (New-RawMacro 'a' 'Ctrl + Alt + 1' 'preset' 'Tryhard') $hooks
Check 'preset existant chargé' ($r.Ok -and $script:Calls[-1] -eq 'preset:Tryhard')
$n = $script:Calls.Count
$r = Invoke-Macro (New-RawMacro 'a' 'Ctrl + Alt + 1' 'preset' 'Inconnu') $hooks
Check 'preset introuvable : rien chargé' (-not $r.Ok -and $script:Calls.Count -eq $n)
$r = Invoke-Macro (New-RawMacro 'a' 'Ctrl + Alt + 1' 'launch' 'https://exemple.fr') $hooks
Check 'lancement d''un lien' ($r.Ok -and $script:Calls[-1] -eq 'launch:https://exemple.fr')
$n = $script:Calls.Count
$r = Invoke-Macro (New-RawMacro 'a' 'Ctrl + Alt + 1' 'launch' (Join-Path $tmp 'absent.exe')) $hooks
Check 'programme introuvable : rien lancé' (-not $r.Ok -and $script:Calls.Count -eq $n)
$r = Invoke-Macro (New-RawMacro 'a' 'Ctrl + Alt + 1' 'activate' '' $false) $hooks
Check 'macro désactivée : rien' (-not $r.Ok -and $script:Calls.Count -eq $n)
$script:Store.settings.macrosEnabled = $false
$r = Invoke-Macro (New-RawMacro 'a' 'Ctrl + Alt + 1' 'activate') $hooks
Check 'module coupé : rien' (-not $r.Ok -and $script:Calls.Count -eq $n)
$script:Store.settings.macrosEnabled = $true

Write-Host "Macros : envoi de touches et anti-triche" -ForegroundColor Cyan
$kmacro = New-RawMacro 'k' 'Ctrl + Alt + 1' 'keys' 'F5,F6'
$script:App.FortniteProc = 'tryhard-faux-processus-inexistant'
$none = $hooks.Clone(); $none.IsRunning = { param($p) $false }   # aucun jeu, quoi qu'il tourne vraiment sur le PC
$r = Invoke-Macro $kmacro $none
Check 'aucun jeu ouvert : touches envoyées' ($r.Ok -and $script:Calls[-1] -eq 'keys:2')
$script:App.FortniteProc = 'powershell'   # faux "jeu ouvert" (processus qui tourne forcément)
$n = $script:Calls.Count
$g = Test-MacroKeysAllowed
Check 'jeu ouvert : envoi non autorisé' (-not $g.Allowed -and $g.Game -eq 'powershell' -and $g.Reason -match 'anti-cheat')
$r = Invoke-Macro $kmacro $hooks
Check 'jeu ouvert : touches bloquées, rien envoyé' (-not $r.Ok -and $r.Blocked -and $script:Calls.Count -eq $n)
$r = Invoke-Macro (New-RawMacro 'a' 'Ctrl + Alt + 1' 'activate') $hooks
Check 'jeu ouvert : les autres actions ne sont jamais bloquées' ($r.Ok -and $script:Calls[-1] -eq 'activate')
$script:Store.settings.macroKeysInGames = $true
$r = Invoke-Macro $kmacro $hooks
Check 'réglage « à mes risques » : touches envoyées' ($r.Ok -and $script:Calls[-1] -eq 'keys:2')
$script:Store.settings.macroKeysInGames = $false
Check 'détection injectable' ((Find-ProtectedGameRunning { param($p) $p -eq 'VALORANT-Win64-Shipping' }) -eq 'VALORANT-Win64-Shipping')
Check 'Fortnite et Valorant dans la liste' ((Get-MacroProtectedProcesses) -contains 'FortniteClient-Win64-Shipping' -and (Get-MacroProtectedProcesses) -contains 'VALORANT-Win64-Shipping')
$script:App.FortniteProc = 'tryhard-faux-processus-inexistant'

Write-Host "Performance : réglages" -ForegroundColor Cyan
$ds = New-DefaultSettings
Check 'options perf éteintes par défaut' (-not $ds.perfDnd -and -not $ds.perfPower -and -not $ds.perfPriority -and -not $ds.perfMonitor)
$o = Get-PerfOptions ([pscustomobject]@{ perfDnd = 'true'; perfPower = 'abc'; perfPriority = 1; perfMonitor = $null })
Check 'options strictes (texte/nombre/vide)' ($o.Dnd -eq $true -and $o.Power -eq $false -and $o.Priority -eq $true -and $o.Monitor -eq $false)
$o = Get-PerfOptions ([pscustomobject]@{ autre = 1 })
Check 'options absentes = faux' (-not $o.Dnd -and -not $o.Power -and -not $o.Priority -and -not $o.Monitor)

Write-Host "Performance : snapshot et restauration (registre de test + powercfg factice)" -ForegroundColor Cyan
$realIO = $script:PerfIO.Clone(); $realKey = $script:PerfToastKey
$testRoot = 'HKCU:\Software\TryhardSwitchTest'
$script:PerfToastKey = "$testRoot\Push"
$script:FakeCalls = New-Object Collections.Generic.List[string]
$script:FakeActive = '381b4222-f694-41f0-9685-ff5bb260df2e'; $script:FakeName = 'Utilisation normale'
$script:FakePlans = @('381b4222-f694-41f0-9685-ff5bb260df2e', '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c')
$script:PerfIO.PowerActive = { "GUID du mode de gestion de l’alimentation : $($script:FakeActive)  ($($script:FakeName))" }
$script:PerfIO.PowerList = { ($script:FakePlans | ForEach-Object { "GUID du mode de gestion de l’alimentation : $_  (plan)" }) -join "`n" }
$script:PerfIO.PowerSet = { param($g) $script:FakeCalls.Add($g); $script:FakeActive = $g; $script:FakeName = 'Haute performance'; $true }
$toast = { & $script:PerfIO.RegRead $script:PerfToastKey 'ToastEnabled' }
try {
    $script:Store = New-DefaultStore
    # rien de coché : rien n'est touché
    $r = Start-PerfSession
    Check 'aucune option : aucune modification' (-not (Test-PerfSnapshot) -and $null -eq (& $toast) -and $script:FakeCalls.Count -eq 0)
    [void](Stop-PerfSession)

    # notifications : valeur d'origine absente
    $script:Store.settings.perfDnd = $true
    $r = Start-PerfSession
    Check 'notifications coupées (valeur absente)' ((& $toast) -eq 0 -and (Get-SnapPart 'dnd').existed -eq $false)
    Check 'seule l''option cochée est appliquée' (-not (Get-SnapPart 'power') -and $script:FakeCalls.Count -eq 0)
    $script:Store = $null; Import-Store     # simulation d'un plantage : on repart du disque
    Check 'snapshot retrouvé après redémarrage' ((Test-PerfSnapshot) -and (Get-SnapPart 'dnd').existed -eq $false)
    $r = Stop-PerfSession
    Check 'valeur absente : supprimée à la restauration' ($null -eq (& $toast) -and -not (Test-PerfSnapshot) -and $null -eq $script:Store.perfSnapshot)

    # notifications : valeur d'origine 1, puis 0
    foreach ($orig in 1, 0) {
        & $script:PerfIO.RegWrite $script:PerfToastKey 'ToastEnabled' $orig
        $script:Store.settings.perfDnd = $true
        [void](Start-PerfSession); $mid = & $toast
        [void](Stop-PerfSession)
        Check "valeur d'origine $orig restaurée" ($mid -eq 0 -and (& $toast) -eq $orig)
    }
    & $script:PerfIO.RegDelete $script:PerfToastKey 'ToastEnabled'

    # pas de double capture : un 2e démarrage ne remplace pas l'original
    & $script:PerfIO.RegWrite $script:PerfToastKey 'ToastEnabled' 1
    [void](Start-PerfSession); [void](Start-PerfSession)
    [void](Stop-PerfSession)
    Check 'double démarrage : original conservé' ((& $toast) -eq 1)
    & $script:PerfIO.RegDelete $script:PerfToastKey 'ToastEnabled'

    # plan d'alimentation
    $script:Store.settings.perfDnd = $false; $script:Store.settings.perfPower = $true
    $script:FakeCalls.Clear()
    $r = Start-PerfSession
    Check 'plan haute performance activé' ($script:FakeCalls.Count -eq 1 -and $script:FakeCalls[0] -eq '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c' -and (Get-SnapPart 'power').guid -eq '381b4222-f694-41f0-9685-ff5bb260df2e')
    Check 'registre intact pendant le plan' ($null -eq (& $toast))
    $r = Stop-PerfSession
    Check 'plan d''origine restauré' ($script:FakeActive -eq '381b4222-f694-41f0-9685-ff5bb260df2e' -and -not (Test-PerfSnapshot))

    $script:FakeActive = 'f8c83bdb-6155-4add-b449-001af1e50b27'; $script:FakeName = 'Performances optimales'; $script:FakeCalls.Clear()
    $r = Start-PerfSession
    Check 'plan déjà performant : on n''y touche pas' ($script:FakeCalls.Count -eq 0 -and -not (Test-PerfSnapshot) -and $r.Ok)
    [void](Stop-PerfSession)

    $script:FakeActive = '381b4222-f694-41f0-9685-ff5bb260df2e'; $script:FakeName = 'Utilisation normale'
    $script:FakePlans = @('381b4222-f694-41f0-9685-ff5bb260df2e'); $script:FakeCalls.Clear()
    $r = Start-PerfSession
    Check 'plan absent : information sans erreur' ($r.Ok -and $script:FakeCalls.Count -eq 0 -and -not (Test-PerfSnapshot) -and ($r.Messages -join ' ') -match 'not found')
    [void](Stop-PerfSession)
    $script:FakePlans = @('381b4222-f694-41f0-9685-ff5bb260df2e', '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c')

    # l'utilisateur change de plan pendant la session : on ne le force pas
    [void](Start-PerfSession); $script:FakeActive = '9897998c-92de-4669-853f-b7cd3ecb2790'; $script:FakeCalls.Clear()
    [void](Stop-PerfSession)
    Check 'plan changé à la main : laissé tel quel' ($script:FakeCalls.Count -eq 0 -and -not (Test-PerfSnapshot))

    # snapshot trafiqué : jamais passé à powercfg
    $script:FakeActive = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'; $script:FakeCalls.Clear()
    $script:Store.perfSnapshot = [pscustomobject]@{ dnd = $null; power = [pscustomobject]@{ guid = 'x; calc.exe' } }
    [void](Stop-PerfSession)
    Check 'GUID invalide dans le snapshot ignoré' ($script:FakeCalls.Count -eq 0 -and -not (Test-PerfSnapshot))
    $script:Store.perfSnapshot = [pscustomobject]@{ dnd = [pscustomobject]@{ existed = $true; value = 'n''importe quoi' }; power = $null }
    [void](Stop-PerfSession)
    Check 'valeur invalide dans le snapshot ramenée à 1' ((& $toast) -eq 1)
    & $script:PerfIO.RegDelete $script:PerfToastKey 'ToastEnabled'

    # décocher une option pendant la session la restaure tout de suite
    $script:FakeActive = '381b4222-f694-41f0-9685-ff5bb260df2e'; $script:FakeName = 'Utilisation normale'
    $script:Store.settings.perfDnd = $true; $script:Store.settings.perfPower = $true
    [void](Start-PerfSession)
    $script:Store.settings.perfDnd = $false
    [void](Sync-PerfSession)
    Check 'option décochée en cours de session : restaurée' ($null -eq (& $toast) -and $null -ne (Get-SnapPart 'power'))
    [void](Stop-PerfSession)
    Check 'tout est revenu' ($script:FakeActive -eq '381b4222-f694-41f0-9685-ff5bb260df2e' -and -not (Test-PerfSnapshot))
} finally {
    $script:PerfIO = $realIO; $script:PerfToastKey = $realKey
    Remove-Item $testRoot -Recurse -Force -ErrorAction SilentlyContinue
    $script:Store.settings.perfDnd = $false; $script:Store.settings.perfPower = $false
}
Check 'clé de test nettoyée' (-not (Test-Path $testRoot))

Write-Host "Performance : priorité du processus" -ForegroundColor Cyan
$ping = Start-Process ping.exe -ArgumentList '-n', '60', '127.0.0.1' -WindowStyle Hidden -PassThru
try {
    $script:App.FortniteProc = 'PING'
    Start-Sleep -Milliseconds 300
    $n1 = Set-FortnitePriority; $ping.Refresh()
    Check 'priorité passée à High' ($n1 -ge 1 -and [string]$ping.PriorityClass -eq 'High')
    Check 'jamais RealTime' ([string]$ping.PriorityClass -ne 'RealTime')
    $n2 = Set-FortnitePriority
    Check 'idempotent : rien à refaire' ($n2 -eq 0)
    Restore-FortnitePriority; $ping.Refresh()
    Check 'priorité d''origine remise' ([string]$ping.PriorityClass -eq 'Normal')
} finally {
    $script:App.FortniteProc = 'tryhard-faux-processus-inexistant'
    try { $ping.Kill() } catch { }
}
Check 'processus absent : aucun effet' ((Set-FortnitePriority) -eq 0)

Write-Host "Performance : cache de shaders (faux dossier temporaire)" -ForegroundColor Cyan
$saved = Join-Path $tmp 'FakeFortnite\Saved'
$mk = { param($rel, $size) $p = Join-Path $saved $rel; New-Item -ItemType Directory -Force (Split-Path $p) | Out-Null; [IO.File]::WriteAllBytes($p, (New-Object byte[] $size)) }
& $mk 'Config\WindowsClient\GameUserSettings.ini' 100
& $mk 'Config\ShaderCache\piege.bin' 100
& $mk 'Logs\FortniteGame.log' 100
& $mk 'SaveGames\slot.sav' 100
& $mk 'webcache\ShaderCache\web.bin' 100
& $mk 'PipelineCaches\a.bin' 1000
& $mk 'Deep\D3DDriverByteCodeBlob_x\b.bin' 500
& $mk 'Autre\fichier.txt' 10
$list = @(Get-ShaderCacheDirs $saved)
Check 'seuls les vrais caches sont repérés' ($list.Count -eq 2 -and (@($list | Where-Object { $_.Path -match 'PipelineCaches$' }).Count -eq 1) -and (@($list | Where-Object { $_.Path -match 'D3DDriverByteCodeBlob_x$' }).Count -eq 1))
Check 'tailles lues' ((@($list | Measure-Object Bytes -Sum).Sum) -eq 1500)
Check 'repérage = lecture seule' ((Test-Path "$saved\PipelineCaches\a.bin") -and (Test-Path "$saved\Config\ShaderCache\piege.bin"))
$script:App.FortniteProc = 'powershell'
$r = Clear-ShaderCache $saved
Check 'jeu ouvert : suppression refusée' (-not $r.Ok -and $r.Count -eq 0 -and (Test-Path "$saved\PipelineCaches\a.bin"))
$script:App.FortniteProc = 'tryhard-faux-processus-inexistant'
$r = Clear-ShaderCache $saved
Check 'caches supprimés, taille libérée affichée' ($r.Ok -and $r.Count -eq 2 -and $r.Freed -eq 1500 -and $r.Message -match 'freed' -and -not (Test-Path "$saved\PipelineCaches") -and -not (Test-Path "$saved\Deep\D3DDriverByteCodeBlob_x"))
Check 'Config, Logs, SaveGames, webcache et autres intacts' ((Test-Path "$saved\Config\WindowsClient\GameUserSettings.ini") -and (Test-Path "$saved\Config\ShaderCache\piege.bin") -and (Test-Path "$saved\Logs\FortniteGame.log") -and (Test-Path "$saved\SaveGames\slot.sav") -and (Test-Path "$saved\webcache\ShaderCache\web.bin") -and (Test-Path "$saved\Autre\fichier.txt"))
$r = Clear-ShaderCache $saved
Check 'deuxième passage : rien à supprimer' ($r.Ok -and $r.Count -eq 0 -and $r.Message -match 'no shader')
$r = Clear-ShaderCache (Join-Path $tmp 'inexistant')
Check 'dossier absent : sans erreur' ($r.Ok -and $r.Count -eq 0)
Check 'format des tailles' ((Format-Bytes 5MB) -eq '5.0 MB' -and (Format-Bytes 12) -eq '12 bytes')

Write-Host "Performance : moniteur" -ForegroundColor Cyan
Add-Type -Path (Join-Path $script:Root 'src\native\PerfSampler.cs'), (Join-Path $script:Root 'src\native\NetGate.cs') -ErrorAction Stop   # the ping asks the internet switch
$s0 = Get-PerfSample
Check 'RAM lue tout de suite' ($null -ne $s0.Ram -and $s0.Ram -ge 1 -and $s0.Ram -le 100)
Start-Sleep -Milliseconds 3200
$sw = [Diagnostics.Stopwatch]::StartNew(); $s1 = Get-PerfSample; $sw.Stop()
Check 'CPU mesuré (0-100 %)' ($null -ne $s1.Cpu -and $s1.Cpu -ge 0 -and $s1.Cpu -le 100)
Check 'GPU : valeur valide ou indisponible (null)' ($null -eq $s1.Gpu -or ($s1.Gpu -ge 0 -and $s1.Gpu -le 100))
Check 'lecture rapide (< 100 ms)' ($sw.ElapsedMilliseconds -lt 100)

Write-Host "Performance : vrais FPS (ETW, sans élévation)" -ForegroundColor Cyan
Add-Type -Path (Join-Path $script:Root 'src\native\FpsEtw.cs') -ErrorAction Stop
$ds = New-DefaultSettings
Check 'FPS éteint par défaut' ($ds.perfShowFps -eq $false -and $ds.perfFpsProcess -eq '' -and -not (Get-PerfOptions $ds).ShowFps)
Check 'option FPS stricte' ((Get-PerfOptions ([pscustomobject]@{ perfShowFps = 'oui' })).ShowFps -eq $false -and (Get-PerfOptions ([pscustomobject]@{ perfShowFps = $true })).ShowFps)
$isAdm = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
Check 'IsAdmin conforme à Windows' ([FpsEtw]::IsAdmin -eq $isAdm)
if (-not $isAdm) {
    $ok = [FpsEtw]::Start()
    Check 'sans admin : Start refusé proprement, erreur lisible' (-not $ok -and -not [FpsEtw]::Running -and [FpsEtw]::Error -match 'needs admin')
    [FpsEtw]::Stop(); [FpsEtw]::Stop()
    Check 'Stop sans session : sans erreur' (-not [FpsEtw]::Running)
} else { Write-Host '  (admin : test du refus sauté)' -ForegroundColor DarkGray }

$S = [FpsCounter]::Second; $now = [DateTime]::UtcNow.Ticks
$c = New-Object FpsCounter; $t = [long]1e15
for ($i = 0; $i -lt 600; $i++) { $t += 69444; $c.Add(10, $t, $now) }
$st = $c.Get(10, $now)
Check 'comptage : 144 FPS' ([Math]::Abs($st.Fps - 144) -lt 0.5 -and [Math]::Abs($st.FrameMs - 6.94) -lt 0.02)
Check '1 % low = FPS quand tout est régulier' ([Math]::Abs($st.Low1 - 144) -lt 0.5)
for ($i = 0; $i -lt 10; $i++) { $t += 500000; $c.Add(10, $t, $now) }   # 10 saccades de 50 ms
for ($i = 0; $i -lt 300; $i++) { $t += 69444; $c.Add(10, $t, $now) }
$st = $c.Get(10, $now)
Check '1 % low reflète les saccades (~20)' ($st.Low1 -gt 15 -and $st.Low1 -lt 25 -and $st.Fps -gt 140)
Check 'processus muet depuis 3 s : rien affiché' ($c.Get(10, $now + 4 * $S).Fps -eq -1)
Check 'processus inconnu : rien affiché' ($c.Get(999, $now).Fps -eq -1)
$c2 = New-Object FpsCounter; $base = [long]1e15
$ts = @(0..120 | ForEach-Object { $base + $_ * 166667 }); [array]::Reverse($ts)
foreach ($x in $ts) { $c2.Add(20, $x, $now) }
Check 'événements dans le désordre : 60 FPS' ([Math]::Abs($c2.Get(20, $now).Fps - 60) -lt 0.5)
$c2.Add(30, $base, $now)
Check 'une seule image : rien affiché' ($c2.Get(30, $now).Fps -eq -1)
$c2.Add(40, $base, $now); $c2.Add(40, $base + 5000000, $now)
Check 'faible cadence (menu) : 2 FPS' ([Math]::Abs($c2.Get(40, $now).Fps - 2) -lt 0.01)
$c3 = New-Object FpsCounter; $c3.MaxPids = 3
foreach ($p in 1..5) { $c3.Add($p, $base, $now) }
Check 'nombre de processus suivis borné' ($c3.Pids().Count -eq 3)
$c3.Prune($now + 11 * $S)
Check 'anciens processus oubliés' ($c3.Pids().Count -eq 0)

# faux EVENT_RECORD : vérifie les décalages lus dans l'en-tête ETW
$mkRec = { param([int]$Id, [guid]$G, [int]$P, [long]$T)
    $m = [Runtime.InteropServices.Marshal]::AllocHGlobal(128)
    [Runtime.InteropServices.Marshal]::Copy((New-Object byte[] 128), 0, $m, 128)
    [Runtime.InteropServices.Marshal]::WriteInt32($m, 12, $P)
    [Runtime.InteropServices.Marshal]::WriteInt64($m, 16, $T)
    [Runtime.InteropServices.Marshal]::Copy($G.ToByteArray(), 0, [IntPtr]($m.ToInt64() + 24), 16)
    [Runtime.InteropServices.Marshal]::WriteInt16($m, 40, [int16]$Id)
    $m }
[FpsEtw]::Counter.Clear(); $ev0 = [FpsEtw]::Events
$dxgi = [guid]'CA11C036-0102-4A2D-A6AD-F03CFED5D3C9'
for ($i = 0; $i -lt 50; $i++) { $m = & $mkRec 42 $dxgi 5555 ($base + $i * 100000); [FpsEtw]::HandleRecord($m); [Runtime.InteropServices.Marshal]::FreeHGlobal($m) }
$m = & $mkRec 43 $dxgi 6666 $base; [FpsEtw]::HandleRecord($m); [Runtime.InteropServices.Marshal]::FreeHGlobal($m)
$m = & $mkRec 42 ([guid]::NewGuid()) 7777 $base; [FpsEtw]::HandleRecord($m); [Runtime.InteropServices.Marshal]::FreeHGlobal($m)
[FpsEtw]::HandleRecord([IntPtr]::Zero)
$st = [FpsEtw]::Counter.Get(5555, [DateTime]::UtcNow.Ticks)
Check 'événement Present (id 42, DXGI) compté : 100 FPS' ([Math]::Abs($st.Fps - 100) -lt 0.5 -and ([FpsEtw]::Events - $ev0) -eq 50)
Check 'autre id / autre fournisseur / pointeur nul ignorés' (@([FpsEtw]::Counter.Pids()).Count -eq 1)

# fichier d'échange assistant -> appli
$ff = Join-Path $tmp 'fps-test.txt'
[IO.File]::WriteAllText($ff, [FpsEtw]::Format([FpsEtw]::Counter, [DateTime]::UtcNow.Ticks, 'ok'))
$d = Read-FpsHelperFile $ff
Check 'fichier lu : vivant, ok, FPS du processus' ($d.Alive -and $d.Ok -and $d.Status -eq 'ok' -and [Math]::Abs($d.Procs[5555].Fps - 100) -lt 0.5)
$d2 = Read-FpsHelperFile $ff ([DateTime]::UtcNow.AddSeconds(10).ToFileTimeUtc())
Check 'fichier ancien : considéré mort' (-not $d2.Alive)
[IO.File]::WriteAllText($ff, "n'importe quoi`np 1 2 3 4")
Check 'fichier invalide : ignoré' ((Read-FpsHelperFile $ff).Status -eq 'invalid' -and (Read-FpsHelperFile $ff).Procs.Count -eq 0)
[IO.File]::WriteAllText($ff, "FPSHELPER 1`ntime $([DateTime]::UtcNow.ToFileTimeUtc())`nstatus error needs admin`np 99999999999 1 2 3`np 12 abc 1 1")
$d = Read-FpsHelperFile $ff
Check 'erreur lue, lignes douteuses ignorées' ($d.Status -eq 'error' -and $d.Error -eq 'needs admin' -and -not $d.Ok -and $d.Procs.Count -eq 0)
Check 'fichier absent : rien' ((Read-FpsHelperFile (Join-Path $tmp 'absent.txt')).Status -eq 'none')
$fake = [pscustomobject]@{ Procs = @{ 11 = [pscustomobject]@{ Pid = 11; Fps = 90 }; 12 = [pscustomobject]@{ Pid = 12; Fps = 240 }; 13 = [pscustomobject]@{ Pid = 13; Fps = 60 }; $PID = [pscustomobject]@{ Pid = $PID; Fps = 30 } } }
Check 'cible : le jeu le plus rapide' ((Select-FpsTarget $fake @(11, 12) 13).Pid -eq 12)
Check 'cible : sinon l''appli au premier plan' ((Select-FpsTarget $fake @(500) 13).Pid -eq 13)
Check 'cible : jamais FastConfig lui-même, sinon rien' ($null -eq (Select-FpsTarget $fake @() $PID) -and $null -eq (Select-FpsTarget $fake @(501) 0))

# lancement de l'assistant (lanceur factice : aucune demande UAC)
$realFpsIO = $script:FpsIO.Clone()
$script:FakeLaunch = $null
$script:FpsIO.Launch = { param($e, $a, $el) $script:FakeLaunch = [pscustomobject]@{ Exe = $e; Args = $a; Elevate = $el } }
$script:FpsIO.IsAdmin = { $false }
$r = Start-FpsHelper
Check 'sans admin : élévation demandée, arguments corrects' ($r.Ok -and $r.Elevated -and $script:FakeLaunch.Elevate -and $script:FakeLaunch.Exe -match 'powershell\.exe$' -and $script:FakeLaunch.Args -match "-ParentPid $PID " -and $script:FakeLaunch.Args -match [regex]::Escape("`"$(Get-FpsFile)`"") -and $script:FakeLaunch.Args -match 'FpsHelper\.ps1"' -and (Test-FpsHelperOn))
Stop-FpsHelper
Check 'arrêt : fichier stop écrit' ((Test-Path "$(Get-FpsFile).stop") -and -not (Test-FpsHelperOn))
Remove-Item "$(Get-FpsFile).stop" -Force -ErrorAction SilentlyContinue
$script:FpsIO.IsAdmin = { $true }
$r = Start-FpsHelper
Check 'déjà admin : pas de demande UAC' ($r.Ok -and -not $script:FakeLaunch.Elevate)
Stop-FpsHelper; Remove-Item "$(Get-FpsFile).stop" -Force -ErrorAction SilentlyContinue
$script:FpsIO.IsAdmin = { $false }
$script:FpsIO.Launch = { throw (New-Object ComponentModel.Win32Exception 1223) }
$r = Start-FpsHelper
Check 'UAC refusée : annulé proprement' (-not $r.Ok -and $r.Cancelled -and -not (Test-FpsHelperOn) -and $r.Message -match 'cancelled')
$script:FpsIO.Launch = { throw 'boom' }
$r = Start-FpsHelper
Check 'échec de lancement : message lisible' (-not $r.Ok -and -not $r.Cancelled -and $r.Message -match 'boom')
Check 'assistant éteint : état off' ((Get-FpsReading).State -eq 'off')
$script:FpsIO = $realFpsIO

# vrais processus, sans élévation : assistant en mode synthétique (IPC, arrêt par fichier, arrêt avec le parent)
$waitFps = { param([scriptblock]$Cond, [int]$Sec = 25) $sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.Elapsed.TotalSeconds -lt $Sec) { $d = Read-FpsHelperFile; if (& $Cond $d) { return $d }; Start-Sleep -Milliseconds 250 }; return (Read-FpsHelperFile) }
Remove-Item (Get-FpsFile) -Force -ErrorAction SilentlyContinue
$r = Start-FpsHelper -Synthetic
Check 'assistant synthétique lancé sans élévation' ($r.Ok -and -not $r.Elevated)
$d = & $waitFps { param($d) $d.Alive -and $d.Procs.ContainsKey(4242) }
Check 'IPC : FPS lus depuis l''assistant (~120)' ($d.Alive -and $d.Ok -and $d.Procs.ContainsKey(4242) -and [Math]::Abs($d.Procs[4242].Fps - 120) -lt 2)
Check 'cible synthétique sélectionnée' ((Select-FpsTarget $d @(4242) 0).Pid -eq 4242)
Check 'lecture état : en attente d''un jeu (aucun Fortnite)' ((Get-FpsReading).State -in @('waiting', 'ok'))
Stop-FpsHelper
$d = & $waitFps { param($d) $d.Status -eq 'stopped' } 10
Start-Sleep -Milliseconds 300
Check 'assistant arrêté par le fichier stop (et stop nettoyé)' ($d.Status -eq 'stopped' -and -not (Test-Path "$(Get-FpsFile).stop"))
$parent = Start-Process powershell.exe -ArgumentList '-NoProfile -Command Start-Sleep -Seconds 6' -WindowStyle Hidden -PassThru
Remove-Item (Get-FpsFile) -Force -ErrorAction SilentlyContinue
$helperPs = Join-Path $script:Root 'src\app\FpsHelper.ps1'
& $realFpsIO.Launch (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$helperPs`" -ParentPid $($parent.Id) -OutFile `"$(Get-FpsFile)`" -Synthetic" $false
$d = & $waitFps { param($d) $d.Alive -and $d.Ok }
$aliveBefore = $d.Alive -and $d.Ok
$d = & $waitFps { param($d) $d.Status -eq 'stopped' } 20
Check 'assistant arrêté quand l''appli parente se ferme' ($aliveBefore -and $d.Status -eq 'stopped' -and $parent.HasExited)
if (-not $isAdm) {
    # vrai chemin ETW sans droits : l'assistant doit écrire une erreur lisible et s'arrêter
    Remove-Item (Get-FpsFile) -Force -ErrorAction SilentlyContinue
    $script:FpsHelperOn = $true; $script:FpsHelperStarted = Get-Date; $script:FpsHelperStartedFt = [DateTime]::UtcNow.ToFileTimeUtc()
    & $realFpsIO.Launch (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$helperPs`" -ParentPid $PID -OutFile `"$(Get-FpsFile)`"" $false
    $d = & $waitFps { param($d) $d.Status -eq 'error' }
    $rd = Get-FpsReading
    Check 'assistant sans admin : erreur "needs admin" remontée' ($d.Status -eq 'error' -and $d.Error -match 'needs admin' -and $rd.State -eq 'error' -and $rd.Message -match 'needs admin')
    $script:FpsHelperOn = $false
}

# optimization tab: target app, stats overlay (settings, position per resolution, thresholds, network, drawing): tests\StatsTests.ps1
. (Join-Path $PSScriptRoot 'StatsTests.ps1')
# Stats page (own module page, src\app\StatsPage.ps1; loaded by TryhardSwitch.ps1 / Click-Harness.ps1): parses, builds page key 'Stats'
$stTok = $null; $stErr = $null
$stAst = [Management.Automation.Language.Parser]::ParseFile((Join-Path $script:Root 'src\app\StatsPage.ps1'), [ref]$stTok, [ref]$stErr)
Check 'Stats page: StatsPage.ps1 parses and defines Build-StatsPage' (@($stErr).Count -eq 0 -and @($stAst.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Build-StatsPage' }, $true)).Count -eq 1)

# optimization wave 2: background apps, fast DNS, alerts, session history (all stubbed): tests\OptimizeTests.ps1
. (Join-Path $PSScriptRoot 'OptimizeTests.ps1')

# optimization > Boost / Scan / Clean up (fake registry, powercfg, mouse, services; temp folders): tests\BoostTests.ps1
. (Join-Path $PSScriptRoot 'BoostTests.ps1')

# crosshair studio (model, codes, zip files, renderer centring): tests\CrossTests.ps1
. (Join-Path $PSScriptRoot 'CrossTests.ps1')

# colour effects (gradient / cycle): model, migration, sampling math: tests\ColorFxTests.ps1
. (Join-Path $PSScriptRoot 'ColorFxTests.ps1')

# input overlays v2 (transparent styles, key picker / presets / compaction, layouts, label centring pixels): tests\OverlayTests.ps1
. (Join-Path $PSScriptRoot 'OverlayTests.ps1')

# quick menu v3, module hotkeys, session overlay: tests\SessionTests.ps1
. (Join-Path $PSScriptRoot 'SessionTests.ps1')

# per-game profiles, history + undo, crash recovery, streamer mode: tests\SystemTests.ps1
. (Join-Path $PSScriptRoot 'SystemTests.ps1')

# back to normal / in-game resolution restore (deferred, watcher, leftovers): tests\RestoreTests.ps1
. (Join-Path $PSScriptRoot 'RestoreTests.ps1')

# preset switch while on, tolerant presets, state repair, failures as messages: tests\CoreTests.ps1
. (Join-Path $PSScriptRoot 'CoreTests.ps1')

# refresh rate, monitor choice, detailed graphics, window mode, launch delay, auto switch (fake display / ini): tests\OptionsTests.ps1
. (Join-Path $PSScriptRoot 'OptionsTests.ps1')

# account switcher + key presets on fake files: tests\AccountTests.ps1
. (Join-Path $PSScriptRoot 'AccountTests.ps1')

# export / import everything (.fcbackup), strict reading, never the Epic logins: tests\BackupTests.ps1
. (Join-Path $PSScriptRoot 'BackupTests.ps1')

# Decor module (pictures, GIFs, text on screen) and the notice cards: tests\DecorTests.ps1
. (Join-Path $PSScriptRoot 'DecorTests.ps1')

# stick tools: Extra tools table, drift counter, Fortnite controller buttons, Decor animations / video: tests\StickToolsTests.ps1
. (Join-Path $PSScriptRoot 'StickToolsTests.ps1')

# first-run games, per-game profiles, one-time migration, detection, launch of other games (stubbed): tests\GameTests.ps1
. (Join-Path $PSScriptRoot 'GameTests.ps1')

# modules: registry, migration from the Extra features keys, hearts / sidebar order, game relevance: tests\ModuleTests.ps1
. (Join-Path $PSScriptRoot 'ModuleTests.ps1')

# V1 reorganisation (WP0): registry kinds, page aliases, new settings keys, one-time migrations, old data file: tests\ReorgMigrationTests.ps1
. (Join-Path $PSScriptRoot 'ReorgMigrationTests.ps1')

# Now playing module (model, show rules, backup, reader, card drawing, window): tests\NowPlayingTests.ps1
. (Join-Path $PSScriptRoot 'NowPlayingTests.ps1')

# Microphone, Network check, Start with Windows (model, verdicts, fake registry): tests\NewFeaturesTests.ps1
. (Join-Path $PSScriptRoot 'NewFeaturesTests.ps1')

# Custom input overlay editor (free cells, templates), share codes, .fcshare files, crosshair from picture, reaction test: tests\ShareTests.ps1
. (Join-Path $PSScriptRoot 'ShareTests.ps1')
. (Join-Path $PSScriptRoot 'SensitivityTests.ps1')   # WP8: sensitivity converter
. (Join-Path $PSScriptRoot 'UpdaterTests.ps1')   # update check / install: version compare, latest.json, hash, staging, relaunch helper (temp folders, no network)

# one click per control on the real window (off-screen, never activated), overlays model: tests\Click-Harness.ps1 (own process)
Write-Host 'Click harness (real window, off-screen, separate process)' -ForegroundColor Cyan
$ch = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File (Join-Path $PSScriptRoot 'Click-Harness.ps1') 2>&1 | ForEach-Object { [string]$_ })
$chCode = $LASTEXITCODE
foreach ($l in $ch) { if ($l -match 'FAIL') { Write-Host "   $l" -ForegroundColor Red } }
Check "$(@($ch | Where-Object { $_ -match '^click harness:' })[0])" ($chCode -eq 0)

# Home, quick menu "Tryhard mode" really applied (fake display / ini), nothing left on screen after module off / quit: tests\HomeTests.ps1 (own process)
Write-Host 'Home tests (real window, off-screen, separate process)' -ForegroundColor Cyan
$ht = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File (Join-Path $PSScriptRoot 'HomeTests.ps1') 2>&1 | ForEach-Object { [string]$_ })
$htCode = $LASTEXITCODE
foreach ($l in $ht) { if ($l -match 'FAIL') { Write-Host "   $l" -ForegroundColor Red } }
Check "$(@($ht | Where-Object { $_ -match '^home tests:' })[0])" ($htCode -eq 0)

# Resizable / maximisable window (sizes, saved place, clamp, maximise, dialogs; off-screen, own process): tests\WindowTests.ps1
Write-Host 'Window size tests (off-screen, separate process)' -ForegroundColor Cyan
$wt = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File (Join-Path $PSScriptRoot 'WindowTests.ps1') 2>&1 | ForEach-Object { [string]$_ })
$wtCode = $LASTEXITCODE
foreach ($l in $wt) { if ($l -match 'FAIL') { Write-Host "   $l" -ForegroundColor Red } }
Check "$(@($wt | Where-Object { $_ -match '^Passed:' })[0])" ($wtCode -eq 0)
# V1 as it ships (V2 features hidden, Library on one page, English only, src\v2 left out of the build): tests\V1Tests.ps1 (own process)
Write-Host 'V1 product tests (real window, off-screen, separate process)' -ForegroundColor Cyan
$v1t = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File (Join-Path $PSScriptRoot 'V1Tests.ps1') 2>&1 | ForEach-Object { [string]$_ })
$v1Code = $LASTEXITCODE
foreach ($l in $v1t) { if ($l -match 'FAIL') { Write-Host "   $l" -ForegroundColor Red } }
Check "$(@($v1t | Where-Object { $_ -match '^v1 tests:' })[0])" ($v1Code -eq 0)

# Stretch screen failure paths (fake display): tests\ScreenStretchTests.ps1 (own process)
Write-Host 'Stretch screen tests (fake display, separate process)' -ForegroundColor Cyan
$sst = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'ScreenStretchTests.ps1') 2>&1 | ForEach-Object { [string]$_ })
$sstCode = $LASTEXITCODE
foreach ($l in $sst) { if ($l -match 'FAIL') { Write-Host "   $l" -ForegroundColor Red } }
Check "$(@($sst | Where-Object { $_ -match '^stretch tests:' })[0])" ($sstCode -eq 0)
# Fortnite follows the stretched screen, and Game safety / My games (fake display, ini and process names; own processes)
foreach ($n in 'FortniteScreenTests', 'GameSafetyTests', 'PluginTests', 'PluginUiTests') {
    $o = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "$n.ps1") 2>&1 | ForEach-Object { [string]$_ })
    $oCode = $LASTEXITCODE
    foreach ($l in $o) { if ($l -match 'FAIL') { Write-Host "   $l" -ForegroundColor Red } }
    Check "$(@($o | Where-Object { $_ -match ' ok, \d+ failed$' })[-1])" ($oCode -eq 0)
}
# Activate / Back to normal by every route, takeovers, restarts, the hidden helper (fake display / ini): tests\ScenarioTests.ps1
$sc = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File (Join-Path $PSScriptRoot 'ScenarioTests.ps1') 2>&1 | ForEach-Object { [string]$_ }); $scCode = $LASTEXITCODE; foreach ($l in $sc) { if ($l -match 'FAIL') { Write-Host "   $l" -ForegroundColor Red } }; Check "$(@($sc | Where-Object { $_ -match '^scenario tests:' })[0])" ($scCode -eq 0)
# The test lock (src\native\Display.cs): with TRYHARD_DATA set, colours and resolution never reach the real screen
$dlt = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'DisplayLockTests.ps1') 2>&1 | ForEach-Object { [string]$_ })
$dltCode = $LASTEXITCODE
foreach ($l in $dlt) { if ($l -match 'FAIL') { Write-Host "   $l" -ForegroundColor Red } }
Check "$(@($dlt | Where-Object { $_ -match '^display lock tests:' })[0])" ($dltCode -eq 0)

# NVIDIA digital vibrance (fake driver; the real class only behind its test lock): tests\VibranceTests.ps1 (own process)
$vt = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'VibranceTests.ps1') 2>&1 | ForEach-Object { [string]$_ }); $vtCode = $LASTEXITCODE; foreach ($l in $vt) { if ($l -match 'FAIL') { Write-Host "   $l" -ForegroundColor Red } }; Check "$(@($vt | Where-Object { $_ -match '^vibrance tests:' })[0])" ($vtCode -eq 0)
# Fortnite keeps its settings after an automatic return, Performance mode written (fake display / ini): tests\KeepGameTests.ps1
$kg = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'KeepGameTests.ps1') 2>&1 | ForEach-Object { [string]$_ }); $kgCode = $LASTEXITCODE; foreach ($l in $kg) { if ($l -match 'FAIL') { Write-Host "   $l" -ForegroundColor Red } }; Check "$(@($kg | Where-Object { $_ -match '^keep game tests:' })[0])" ($kgCode -eq 0)
# grouped modules, registry and migration (own process): tests\SplitModulesTests.ps1
$sm = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'SplitModulesTests.ps1') 2>&1 | ForEach-Object { [string]$_ }); $smCode = $LASTEXITCODE; foreach ($l in $sm) { if ($l -match 'FAIL') { Write-Host "   $l" -ForegroundColor Red } }; Check "split modules: $(@($sm | Where-Object { $_ -match ' passed, ' })[-1])" ($smCode -eq 0)
# desktop size changes (stretched screen): overlays, window place, exclusive fullscreen notice (own process)
$dc = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'DisplayChangeTests.ps1') 2>&1 | ForEach-Object { [string]$_ }); $dcCode = $LASTEXITCODE; foreach ($l in $dc) { if ($l -match 'FAIL') { Write-Host "   $l" -ForegroundColor Red } }; Check "$(@($dc | Where-Object { $_ -match '^display change tests:' })[0])" ($dcCode -eq 0)

# One source of truth for module state: every on/off combination, windows == state: tests\ModuleStateTests.ps1 (own process, off-screen)
Write-Host 'Module state tests (real window, off-screen, separate process)' -ForegroundColor Cyan
$mst = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File (Join-Path $PSScriptRoot 'ModuleStateTests.ps1') 2>&1 | ForEach-Object { [string]$_ })
$mstCode = $LASTEXITCODE
foreach ($l in $mst) { if ($l -match 'FAIL') { Write-Host "   $l" -ForegroundColor Red } }
Check "$(@($mst | Where-Object { $_ -match '^module state tests:' })[0])" ($mstCode -eq 0)

# Wave B: screen recovery, Keep dialog logic, full Back to normal, preset model, modules + boost on Activate, launch utility: tests\WaveBTests.ps1 (own process)
Write-Host 'Wave B tests (fake display / ini, separate process)' -ForegroundColor Cyan
$wbt = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File (Join-Path $PSScriptRoot 'WaveBTests.ps1') 2>&1 | ForEach-Object { [string]$_ })
$wbtCode = $LASTEXITCODE
foreach ($l in $wbt) { if ($l -match 'FAIL') { Write-Host "   $l" -ForegroundColor Red } }
Check "$(@($wbt | Where-Object { $_ -match '^wave b tests:' })[0])" ($wbtCode -eq 0)

# Quick menu (WP9): Activate row, modules = Home tiles, preset switcher, session colours revert: tests\QuickMenuTests.ps1 (own process)
Write-Host 'Quick menu tests (real window, off-screen, separate process)' -ForegroundColor Cyan
$qmt = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File (Join-Path $PSScriptRoot 'QuickMenuTests.ps1') 2>&1 | ForEach-Object { [string]$_ })
$qmtCode = $LASTEXITCODE
foreach ($l in $qmt) { if ($l -match 'FAIL') { Write-Host "   $l" -ForegroundColor Red } }
Check "$(@($qmt | Where-Object { $_ -match '^quick menu tests:' })[0])" ($qmtCode -eq 0)
# Presets editor (WP3): tabs, part switches, stretchMode, formats, contrast 200, no overlap: tests\PresetEditorTests.ps1 (own process)
$pet = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File (Join-Path $PSScriptRoot 'PresetEditorTests.ps1') 2>&1 | ForEach-Object { [string]$_ }); $petCode = $LASTEXITCODE; foreach ($l in $pet) { if ($l -match 'FAIL') { Write-Host "   $l" -ForegroundColor Red } }; Check "$(@($pet | Where-Object { $_ -match '^preset editor tests:' })[0])" ($petCode -eq 0)

$rf = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File (Join-Path $PSScriptRoot 'ReviewFixTests.ps1') 2>&1 | ForEach-Object { [string]$_ }); $rfCode = $LASTEXITCODE; foreach ($l in $rf) { if ($l -match 'FAIL') { Write-Host "   $l" -ForegroundColor Red } }; Check "$(@($rf | Where-Object { $_ -match '^review fix tests:' })[0])" ($rfCode -eq 0)

# docs\REVIEW-bugs-final.md fixes (shutdown, quoting, downloaded DLL, data copies, emergency reset): tests\FinalFixTests.ps1 (own process)
$ff = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File (Join-Path $PSScriptRoot 'FinalFixTests.ps1') 2>&1 | ForEach-Object { [string]$_ }); $ffCode = $LASTEXITCODE; foreach ($l in $ff) { if ($l -match 'FAIL') { Write-Host "   $l" -ForegroundColor Red } }; Check "$(@($ff | Where-Object { $_ -match '^final fix tests:' })[0])" ($ffCode -eq 0)

# Language layer (docs\I18N-PLAN.md section 6): tables, coverage, typography, formats, French walk: tests\I18nTests.ps1 (own process)
$i18 = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File (Join-Path $PSScriptRoot 'I18nTests.ps1') 2>&1 | ForEach-Object { [string]$_ }); $i18Code = $LASTEXITCODE; foreach ($l in $i18) { if ($l -match 'FAIL') { Write-Host "   $l" -ForegroundColor Red } }; Check "$(@($i18 | Where-Object { $_ -match '^i18n tests:' })[0])" ($i18Code -eq 0)

# Live themes (docs\THEME-API.md): recolour with no restart, previews, own themes: tests\ThemeTests.ps1 (own process)
$tht = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File (Join-Path $PSScriptRoot 'ThemeTests.ps1') 2>&1 | ForEach-Object { [string]$_ }); $thtCode = $LASTEXITCODE; foreach ($l in $tht) { if ($l -match 'FAIL') { Write-Host "   $l" -ForegroundColor Red } }; Check "$(@($tht | Where-Object { $_ -match '^theme tests:' })[0])" ($thtCode -eq 0)

# Session recap module and the warning at launch: tests\RecapWarningTests.ps1 (own process)
$rcw = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File (Join-Path $PSScriptRoot 'RecapWarningTests.ps1') 2>&1 | ForEach-Object { [string]$_ }); $rcwCode = $LASTEXITCODE; foreach ($l in $rcw) { if ($l -match 'FAIL') { Write-Host "   $l" -ForegroundColor Red } }; Check "$(@($rcw | Where-Object { $_ -match '^recap and warning tests:' })[0])" ($rcwCode -eq 0)
# The internet choice: with 'No' (and before the answer on a new install) no request leaves: tests\NetGateTests.ps1 (own process)
$net = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File (Join-Path $PSScriptRoot 'NetGateTests.ps1') 2>&1 | ForEach-Object { [string]$_ }); $netCode = $LASTEXITCODE; foreach ($l in $net) { if ($l -match 'FAIL') { Write-Host "   $l" -ForegroundColor Red } }; Check "$(@($net | Where-Object { $_ -match '^internet choice tests:' })[0])" ($netCode -eq 0)

# The fade over a resolution change: decision and timing (fake display, cover off screen): tests\ScreenFadeTests.ps1 (own process)
$sft = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'ScreenFadeTests.ps1') 2>&1 | ForEach-Object { [string]$_ }); $sftCode = $LASTEXITCODE; foreach ($l in $sft) { if ($l -match 'FAIL') { Write-Host "   $l" -ForegroundColor Red } }; Check "$(@($sft | Where-Object { $_ -match '^screen fade tests:' })[0])" ($sftCode -eq 0)

# In-game stats and App volume (fake audio layer; real Windows sessions only for the test's own process): tests\StatsVolumeTests.ps1 (own process)
$svt = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File (Join-Path $PSScriptRoot 'StatsVolumeTests.ps1') 2>&1 | ForEach-Object { [string]$_ }); $svtCode = $LASTEXITCODE; foreach ($l in $svt) { if ($l -match 'FAIL') { Write-Host "   $l" -ForegroundColor Red } }; Check "$(@($svt | Where-Object { $_ -match '^stats and volume tests:' })[0])" ($svtCode -eq 0)

# Clips, Screen recording, Screenshot: real captures of the test's own window only (engine locked in tests): tests\ClipTests.ps1 (own process)
$clp = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File (Join-Path $PSScriptRoot 'ClipTests.ps1') 2>&1 | ForEach-Object { [string]$_ }); $clpCode = $LASTEXITCODE; foreach ($l in $clp) { if ($l -match 'FAIL|SKIP') { Write-Host "   $l" -ForegroundColor Red } }; Check "$(@($clp | Where-Object { $_ -match '^clip tests:' })[0])" ($clpCode -eq 0)

Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
Write-Host ''
Write-Host "$pass réussis, $fail échoués" -ForegroundColor $(if ($fail) { 'Red' } else { 'Green' })
exit $(if ($fail) { 1 } else { 0 })
