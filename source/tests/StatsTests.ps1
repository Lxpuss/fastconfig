# Optimization tab: target app, stats overlay settings (position per resolution, presets, ping host), colour thresholds,
# network maths and drawing. Dot-sourced by Run-Tests.ps1 (needs Check, $tmp, $script:Root, Performance.ps1 loaded).
# Never pings the internet, never shows a window, never touches the real Fortnite.

Write-Host "Optimisation : appli suivie" -ForegroundColor Cyan
$script:Store = New-DefaultStore
$realTargetIO = $script:PerfTargetIO.Clone()
try {
    $t = Get-PerfTarget
    Check 'cible par défaut : Fortnite' ($t.Mode -eq 'fortnite' -and $t.UiMode -eq 'fortnite' -and $t.Proc -eq $script:App.FortniteProc -and $t.Name -eq 'Fortnite')
    Check 'ancien perfFpsProcess sans perfTarget : appli choisie' ((Get-PerfTarget ([pscustomobject]@{ perfFpsProcess = 'cs2.exe' })).Proc -eq 'cs2')
    Check 'perfTarget fortnite l''emporte sur un ancien nom' ((Get-PerfTarget ([pscustomobject]@{ perfTarget = 'fortnite'; perfFpsProcess = 'cs2' })).Mode -eq 'fortnite')
    $e = Get-PerfTarget ([pscustomobject]@{ perfTarget = 'custom'; perfFpsProcess = '' })
    Check 'autre appli sans nom : sélecteur sur "autre", Fortnite suivi en attendant' ($e.UiMode -eq 'custom' -and $e.Mode -eq 'fortnite' -and $e.Proc -eq $script:App.FortniteProc)
    Check 'nom invalide : Fortnite' ((Get-PerfTarget ([pscustomobject]@{ perfTarget = 'custom'; perfFpsProcess = 'a;calc' })).Mode -eq 'fortnite')
    Check 'nom de processus nettoyé' ((ConvertTo-PerfProcName 'C:\Games\cs2.exe') -eq 'cs2' -and (ConvertTo-PerfProcName '"VALORANT-Win64-Shipping.exe"') -eq 'VALORANT-Win64-Shipping' -and (ConvertTo-PerfProcName 'x|y') -eq '' -and (ConvertTo-PerfProcName '') -eq '')
    Check 'changer de cible : nom invalide refusé' (-not (Set-PerfTarget 'custom' 'bad/../name?') -and (Get-PerfTarget).Mode -eq 'fortnite')
    Check 'changer de cible : appli choisie' ((Set-PerfTarget 'custom' 'notepad.exe') -and (Get-PerfTarget).Proc -eq 'notepad' -and $script:Store.settings.perfTarget -eq 'custom')
    [void](Set-PerfTarget 'fortnite')
    Check 'retour à Fortnite, nom gardé pour plus tard' ((Get-PerfTarget).Mode -eq 'fortnite' -and $script:Store.settings.perfFpsProcess -eq 'notepad')
    $script:PerfTargetIO.Running = { param($n) $script:AskedRun = $n; $n -eq 'mygame' }
    [void](Set-PerfTarget 'custom' 'mygame')
    Check 'appli lancée : vérifiée sur le processus choisi' ((Test-PerfTargetRunning) -and $script:AskedRun -eq 'mygame')
    [void](Set-PerfTarget 'fortnite')
    Check 'Fortnite fermé : pas lancé' (-not (Test-PerfTargetRunning) -and $script:AskedRun -eq $script:App.FortniteProc)
    $script:PerfTargetIO.Windows = { @([pscustomobject]@{ Name = 'cs2'; Title = 'Counter-Strike 2' }, [pscustomobject]@{ Name = 'explorer'; Title = 'x' }, [pscustomobject]@{ Name = 'cs2'; Title = 'dup' }, [pscustomobject]@{ Name = 'bad|name'; Title = 'y' }, [pscustomobject]@{ Name = 'MyEditor'; Title = '' }) }
    $saveGameIO = $script:GameIO; $script:GameIO = $null
    $c = @(Get-PerfTargetCandidates)
    $script:GameIO = $saveGameIO
    Check "apps lancées : une ligne par processus, sans système ni nom invalide ($(($c | ForEach-Object { $_.Exe }) -join ','))" ($c.Count -eq 2 -and @($c | Where-Object { $_.Exe -eq 'cs2' -and $_.Name -eq 'Counter-Strike 2' }).Count -eq 1 -and @($c | Where-Object { $_.Exe -eq 'MyEditor' -and $_.Name -eq 'MyEditor' }).Count -eq 1)
} finally { $script:PerfTargetIO = $realTargetIO; [void](Set-PerfTarget 'fortnite') }

Write-Host "Optimisation : priorité de l'appli choisie" -ForegroundColor Cyan
$ping2 = Start-Process ping.exe -ArgumentList '-n', '60', '127.0.0.1' -WindowStyle Hidden -PassThru
try {
    Start-Sleep -Milliseconds 300
    [void](Set-PerfTarget 'custom' 'PING')
    $n1 = Set-FortnitePriority; $ping2.Refresh()
    Check 'appli choisie : priorité High' ($n1 -ge 1 -and [string]$ping2.PriorityClass -eq 'High')
    [void](Set-PerfTarget 'fortnite')
    $ping2.Refresh()
    Check 'cible changée : priorité d''origine remise' ([string]$ping2.PriorityClass -eq 'Normal' -and $script:PerfRaised.Count -eq 0)
    Check 'FPS : PID de l''appli suivie' (@(Get-FpsTargetPids).Count -eq 0)
    [void](Set-PerfTarget 'custom' 'PING')
    Check 'FPS : PID de l''appli choisie' (@(Get-FpsTargetPids) -contains $ping2.Id)
} finally { Restore-FortnitePriority; [void](Set-PerfTarget 'fortnite'); try { $ping2.Kill() } catch { } }

Write-Host "Calque de chiffres : réglages" -ForegroundColor Cyan
$script:Store = New-DefaultStore; $script:StatsChecked = $false
$d = New-StatsConfig $null
Check 'défauts : FPS CPU GPU RAM, réseau éteint, en haut à gauche, partout' ($d.metrics.fps -and $d.metrics.cpu -and $d.metrics.gpu -and $d.metrics.ram -and -not $d.metrics.low -and -not $d.metrics.ping -and -not $d.metrics.loss -and $d.x -eq 0 -and $d.y -eq 0 -and -not $d.onlyRunning -and $d.layout -eq 'vertical' -and $d.host -eq '1.1.1.1')
$evil = New-StatsConfig ([pscustomobject]@{ x = '1e9'; y = -5; layout = 'diagonal'; host = '1.1.1.1 & calc'; onlyRunning = 'yes'; metrics = [pscustomobject]@{ ping = 'true'; cpu = 0; other = $true }; pos = [pscustomobject]@{ '1920x1080' = [pscustomobject]@{ x = 2000; y = 'a' }; 'bad key' = [pscustomobject]@{ x = 1; y = 1 } } })
Check 'valeurs douteuses bornées' ($evil.x -eq 1000 -and $evil.y -eq 0 -and $evil.layout -eq 'vertical' -and $evil.host -eq '1.1.1.1' -and -not $evil.onlyRunning -and $evil.metrics.ping -and -not $evil.metrics.cpu -and -not $evil.metrics.PSObject.Properties['other'])
Check 'positions : clé invalide ignorée, valeurs bornées' (@($evil.pos.PSObject.Properties).Count -eq 1 -and $evil.pos.'1920x1080'.x -eq 1000 -and $evil.pos.'1920x1080'.y -eq 0)
Check 'serveur de ping : noms et IP seulement' ((Test-PingHost '1.1.1.1') -and (Test-PingHost 'eu.example-host.net') -and (Test-PingHost '2606:4700:4700::1111') -and -not (Test-PingHost 'a b') -and -not (Test-PingHost '-x') -and -not (Test-PingHost 'a..b') -and -not (Test-PingHost '1.1.1.1;calc') -and -not (Test-PingHost ''))
Set-StatsField 'host' '9.9.9.9'; Set-StatsField 'host' 'nope;rm'
Check 'serveur choisi gardé, invalide refusé' ((Get-StatsConfig).host -eq '9.9.9.9')
Set-StatsMetric 'ping' $true; Set-StatsMetric 'evil' $true
Check 'métrique activée, inconnue ignorée' ((Get-StatsConfig).metrics.ping -and -not (Get-StatsConfig).metrics.PSObject.Properties['evil'] -and (Test-StatsNetOn))
Set-StatsLook 'color' '#FF0000'; Set-StatsLook 'scale' 130
Check 'apparence : réglages du moniteur partagés' ((Get-PerfLook $script:Store.settings).color -eq '#FF0000' -and (Get-PerfLook $script:Store.settings).scale -eq 130)

Write-Host "Calque de chiffres : position par résolution" -ForegroundColor Cyan
Save-StatsPosition 980 20 '1920x1080'
Save-StatsPosition 10 990 '1440x1080'
Check 'position propre à chaque résolution' ((Get-StatsPosition '1920x1080').X -eq 980 -and (Get-StatsPosition '1440x1080').Y -eq 990 -and (Get-StatsPosition '1440x1080').Saved)
Check 'résolution inconnue : dernière position' ((Get-StatsPosition '2560x1440').X -eq 10 -and (Get-StatsPosition '2560x1440').Y -eq 990 -and -not (Get-StatsPosition '2560x1440').Saved)
for ($i = 0; $i -lt 10; $i++) { Save-StatsPosition $i $i "$(1000 + $i)x800" }
$keys = @((Get-StatsConfig).pos.PSObject.Properties | ForEach-Object { $_.Name })
Check "8 résolutions au plus, les plus récentes gardées ($($keys.Count))" ($keys.Count -eq 8 -and $keys -contains '1009x800' -and $keys -notcontains '1920x1080')
Check 'préréglage reconnu' ((Get-StatsPresetName 1000 0) -eq 'Top right' -and (Get-StatsPresetName 500 0) -eq '')
Check 'préréglage appliqué' ((Set-StatsPreset 'Bottom right') -and (Get-StatsPosition '').X -eq 1000 -and (Get-StatsPosition '').Y -eq 1000 -and -not (Set-StatsPreset 'Middle'))
$back = New-StatsConfig (ConvertFrom-Json (ConvertTo-Json (Get-StatsConfig) -Depth 6))
Check 'aller-retour JSON identique' ((ConvertTo-Json $back -Depth 6 -Compress) -eq (ConvertTo-Json (Get-StatsConfig) -Depth 6 -Compress))
Add-Type -AssemblyName System.Windows.Forms
$sk = Get-ScreenKey; Save-StatsPosition 300 400; $sp = Get-StatsPosition
Check "sans clé : résolution actuelle de l'écran ($sk)" ((Test-ScreenKey $sk) -and $sp.X -eq 300 -and $sp.Y -eq 400 -and $sp.Saved -and $sp.Key -eq $sk)
Reset-StatsPosition
Check 'position par défaut : en haut à gauche' ((Get-StatsConfig).x -eq 0 -and (Get-StatsConfig).y -eq 0)

Write-Host "Calque de chiffres : quand l'afficher" -ForegroundColor Cyan
Check 'éteint : jamais' (-not (Test-StatsOverlayWanted $false $true))
Check 'allumé, partout : oui' (Test-StatsOverlayWanted $true $false)
Set-StatsField 'onlyRunning' $true
Check 'seulement avec l''appli : suit l''appli choisie' ((Test-StatsOverlayWanted $true $true) -and -not (Test-StatsOverlayWanted $true $false))
Start-StatsMove
Check 'déplacement : toujours visible' ((Test-StatsOverlayWanted $false $false) -and (Get-StatsOverlayState).Moving)
Stop-StatsMove
$st = Get-StatsOverlayState
Check 'état pour les autres pages' (-not $st.Moving -and $st.OnlyRunning -and $st.Target -eq 'Fortnite' -and $st.Host -eq '9.9.9.9' -and $null -ne $st.Metrics)
$script:Store = New-DefaultStore; $script:StatsChecked = $false
Check 'ancien fichier sans statsOverlay : défauts' ((Get-StatsConfig).metrics.fps -and $script:Store.settings.statsOverlay -and (Merge-Settings ([pscustomobject]@{ statsOverlay = (New-StatsConfig $null); perfTarget = 'custom' })).perfTarget -eq 'custom')

Write-Host "Calque de chiffres : seuils, réseau, dessin (processus séparé)" -ForegroundColor Cyan
$ovl = Join-Path $tmp 'stats-test.ps1'
@'
param($Root)
. (Join-Path $Root 'src\core\Paths.ps1')   # Tx
$loader = [IO.File]::ReadAllText((Join-Path $Root 'src\native\Loader.ps1'))
$files = @([regex]::Matches($loader, "'(src\\[\w\\]+\.cs)'") | ForEach-Object { Join-Path $Root $_.Groups[1].Value })
Add-Type -Path $files -ReferencedAssemblies 'System.Windows.Forms','System.Drawing' -ErrorAction Stop
$out = @{}
$R = [PerfRenderer]
$out.fps = "$($R::FpsTone(144,144)) $($R::FpsTone(130,144)) $($R::FpsTone(129,144)) $($R::FpsTone(60,144)) $($R::FpsTone(59,144)) $($R::FpsTone(54,60)) $($R::FpsTone(40,60)) $($R::FpsTone(29,60)) $($R::FpsTone(-1,60)) $($R::FpsTone(100,0))"
$out.load = "$($R::CpuTone(69)) $($R::CpuTone(70)) $($R::CpuTone(90)) $($R::RamTone(74)) $($R::RamTone(75)) $($R::RamTone(90)) $($R::CpuTone(-1))"
$out.net = "$($R::PingTone(39)) $($R::PingTone(40)) $($R::PingTone(79)) $($R::PingTone(80)) $($R::LossTone(0)) $($R::LossTone(0.1)) $($R::JitterTone(9)) $($R::JitterTone(10)) $($R::JitterTone(25)) $($R::PingTone(-1))"
$c = [NetSampler]::Compute([double[]]@(20, 30, -1, 10)); $out.compute = "$($c[0]) $($c[1]) $($c[2])"
$e = [NetSampler]::Compute([double[]]@()); $l = [NetSampler]::Compute([double[]]@(-1, -1)); $out.empty = "$($e[0]) $($e[1]) $($e[2]) | $($l[0]) $($l[1]) $($l[2])"
$g = [PerfSampler]::RamUsedGb(); $out.ram = [string]($g -gt 0 -and $g -lt 4096)
$o = New-Object PerfOverlay
$o.SetValues(10, 20, 30); $h0 = $o.OverlayHeight
$o.SetFps(143.6, 98.2); $h1 = $o.OverlayHeight; $f1 = $o.Fps
$o.SetFps([double]::NaN, 5); $h2 = $o.OverlayHeight
$o.SetFps(-1, -1); $h3 = $o.OverlayHeight
$out.height = [string]($f1 -eq 143.6 -and $h2 -eq $h0 -and $h3 -eq $h0)
$r = New-Object PerfRenderer; $r.ShowCpu = $false; $r.ShowGpu = $false; $r.ShowRam = $true; $r.RamPct = 50; $r.RamGb = 8.24
$out.rows = (($r.Rows() | ForEach-Object { "$($_.L)=$($_.V)$($_.U)" }) -join ',')
$r.ShowPing = $true; $r.Ping = 18.4; $r.ShowLoss = $true; $r.Loss = 0; $r.ShowFps = $true; $r.Fps = -1
$out.rows2 = (($r.Rows() | ForEach-Object { "$($_.L)=$($_.V)$($_.U)/$($_.Tone)" }) -join ',')
# pixels: Cohesive style = a mint tint for good values, coral red for bad ones; Mono = no tint
function Count-Tint($bmp) { $gr = 0; $rd = 0; for ($x = 0; $x -lt $bmp.Width; $x++) { for ($y = 0; $y -lt $bmp.Height; $y++) { $p = $bmp.GetPixel($x, $y); if ($p.A -gt 200) { if ($p.G - $p.R -gt 15) { $gr++ }; if ($p.R -gt 200 -and $p.R - $p.G -gt 60) { $rd++ } } } }; "$gr $rd" }
$q = New-Object PerfRenderer; $q.ShowGpu = $false; $q.ShowRam = $false; $q.Hz = 144; $q.Fps = 144; $q.Cpu = 20; $q.Clock = 1
$b = $q.Picture(); $good = Count-Tint $b; $wTrans = $b.GetPixel(0, 0).A; $b.Dispose()
$q.Fps = 30; $q.Cpu = 95; $b = $q.Picture(); $bad = Count-Tint $b; $b.Dispose()
$q.SetStyle('mono'); $b = $q.Picture(); $white = Count-Tint $b; $b.Dispose()
$out.pix = "$good|$bad|$white|$wTrans"
$q.SetLook('auto', 160, 100); $big = $q.PixelSize.Width; $q.SetLook('auto', 70, 100); $small = $q.PixelSize.Width
$q.Horizontal = $true; $hz = $q.PixelSize; $q.Horizontal = $false; $vt = $q.PixelSize
$out.size = [string]($big -gt $small -and $hz.Width -gt $vt.Width -and $hz.Height -lt $vt.Height)
$none = New-Object PerfRenderer; $none.ShowFps = $false; $none.ShowCpu = $false; $none.ShowGpu = $false; $none.ShowRam = $false
$b = $none.Picture(); $out.none = "$($none.Rows().Count) $($b.Width -lt 60)"; $b.Dispose()
# crisp text: no glow / halo (no faint pixels away from the letters), dark 1 px shadow only when asked
function Get-Halo($bmp) { $far = 0; $ink = 0; for ($x = 0; $x -lt $bmp.Width; $x++) { for ($y = 0; $y -lt $bmp.Height; $y++) { $a = $bmp.GetPixel($x, $y).A; if ($a -eq 0) { continue }; $ink++; $near = $false; for ($dx = -2; $dx -le 2 -and -not $near; $dx++) { for ($dy = -2; $dy -le 2; $dy++) { $xx = $x + $dx; $yy = $y + $dy; if ($xx -ge 0 -and $yy -ge 0 -and $xx -lt $bmp.Width -and $yy -lt $bmp.Height -and $bmp.GetPixel($xx, $yy).A -gt 80) { $near = $true; break } } }; if (-not $near) { $far++ } } }; "$far $ink" }
function Get-Dark($bmp) { $n = 0; for ($x = 0; $x -lt $bmp.Width; $x++) { for ($y = 0; $y -lt $bmp.Height; $y++) { $p = $bmp.GetPixel($x, $y); if ($p.A -gt 90 -and $p.R -lt 70 -and $p.G -lt 70 -and $p.B -lt 70) { $n++ } } }; $n }
$cr = New-Object PerfRenderer; $cr.Cpu = 22; $cr.Gpu = 5; $cr.RamPct = 45; $cr.RamGb = 14.5; $cr.SetLook('#FFFFFF', 100, 100)
$b = $cr.Picture(); $halo = Get-Halo $b; $dark0 = Get-Dark $b; $b.Dispose()
$cr.Shadow = $true; $b = $cr.Picture(); $dark1 = Get-Dark $b; $b.Dispose()
$out.crisp = "$halo|$dark0|$dark1|$((New-Object PerfRenderer).Shadow)"
$out.align = "$([PerfOverlay]::AlignFor(0)) $([PerfOverlay]::AlignFor(500)) $([PerfOverlay]::AlignFor(1000))"
# Cohesive: severity stays 0 far from a threshold, eases across it, same lightness for good / bad colours
$sv = @($R::LoadSev(40, 70, 90), $R::LoadSev(70, 70, 90), $R::LoadSev(80, 70, 90), $R::LoadSev(99, 70, 90), $R::PingSev(20), $R::FpsSev(160, 165), $R::FpsSev(40, 165), $R::LoadSev(-1, 70, 90))
$out.sev = (($sv | ForEach-Object { ([Math]::Round($_, 2)).ToString([Globalization.CultureInfo]::InvariantCulture) }) -join ' ')   # invariant: a comma-decimal culture must not break the compare
$cg = $R::CohesiveColor(0); $cb = $R::CohesiveColor(2)
$out.cohesive = "$([int]($cg.G -gt $cg.R)) $([int]($cb.R -gt $cb.G + 60))"
($out.Keys | Sort-Object | ForEach-Object { "$_=$($out[$_])" }) -join ';'
'@ | Set-Content -Path $ovl -Encoding UTF8
$res = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File $ovl -Root $script:Root 2>&1 | Out-String).Trim()
$kv = @{}; foreach ($part in ($res -split ';')) { $i = $part.IndexOf('='); if ($i -gt 0) { $kv[$part.Substring(0, $i)] = $part.Substring($i + 1) } }
Check "seuils FPS (vert dès 90 % de la fréquence, rouge sous 60, ou 30 à 60 Hz) ($($kv.fps))" ($kv.fps -eq '1 1 2 2 3 1 2 3 0 1')
Check "seuils CPU/GPU 70/90, RAM 75/90 ($($kv.load))" ($kv.load -eq '1 2 3 1 2 3 0')
Check "seuils réseau : ping 40/80, perte > 0 rouge, gigue 10/25 ($($kv.net))" ($kv.net -eq '1 2 2 3 1 3 1 2 3 0')
Check "réseau : ping = dernière réponse, gigue = écart moyen, perte en % ($($kv.compute))" ($kv.compute -eq '10 15 25')
Check "réseau : rien mesuré = inconnu, tout perdu = 100 % ($($kv.empty))" ($kv.empty -eq '-1 -1 -1 | -1 -1 100')
Check 'RAM utilisée en Go lue' ($kv.ram -eq 'True')
Check 'calque : jamais de faux chiffre FPS (valeur réelle ou raison, hauteur stable)' ($kv.height -eq 'True')
Check "lignes : FPS inconnu = -- (ou la raison), vraies valeurs avec unités ($($kv.rows))" ($kv.rows -eq 'FPS=--,RAM=8.2 GB')
Check "lignes : FPS inconnu montré --, ping arrondi, perte 0 verte ($($kv.rows2))" ($kv.rows2 -eq 'FPS=--/0,RAM=8.2 GB/1,PING=18 ms/1,LOSS=0%/1')
$px = @($kv.pix -split '\|')
$g0 = @($px[0] -split ' '); $b0 = @($px[1] -split ' '); $w0 = @($px[2] -split ' ')
Check "dessin : vert pour de bonnes valeurs, rouge pour de mauvaises, rien en blanc, fond transparent ($($kv.pix))" ([int]$g0[0] -gt 30 -and [int]$g0[1] -eq 0 -and [int]$b0[1] -gt 30 -and [int]$w0[0] -eq 0 -and [int]$w0[1] -eq 0 -and [int]$px[3] -eq 0)
Check 'taille et disposition (en ligne = plus large, moins haut)' ($kv.size -eq 'True')
Check "aucune métrique : image vide minuscule ($($kv.none))" ($kv.none -eq '0 True')
Check 'alignement selon la position' ($kv.align -eq '0 1 2')
$cp = @($kv.crisp -split '\|'); $hl = @($cp[0] -split ' ')
Check "texte net : aucun halo autour des chiffres ($($hl[0]) pixels isolés sur $($hl[1]))" ($hl.Count -eq 2 -and [int]$hl[1] -gt 200 -and [int]$hl[0] -le [Math]::Max(2, [int]$hl[1] / 100))
Check "ombre fine : désactivée par défaut, 1 px sombre quand on la demande ($($kv.crisp))" ($cp[3] -eq 'False' -and [int]$cp[1] -eq 0 -and [int]$cp[2] -gt 50)
Check 'ombre fine : réglage gardé et borné (shadow)' ((New-StatsConfig $null).shadow -eq $false -and (New-StatsConfig ([pscustomobject]@{ shadow = $true })).shadow -eq $true -and (New-StatsConfig ([pscustomobject]@{ shadow = 'x' })).shadow -eq $false)
Check 'colour style: cohesive by default, the four styles kept, anything else = cohesive' ((New-StatsConfig $null).style -eq 'cohesive' -and (New-StatsConfig ([pscustomobject]@{ style = 'Gradient' })).style -eq 'gradient' -and (New-StatsConfig ([pscustomobject]@{ style = 'neon' })).style -eq 'cohesive' -and (New-StatsConfig ([pscustomobject]@{ style = 5 })).style -eq 'cohesive')
Check "colour style Cohesive: calm far from thresholds, eases across them ($($kv.sev))" ($kv.sev -eq '0 0.5 1 2 0 0 2 -1')
Check "colour style Cohesive: mint-white when good, coral red when bad ($($kv.cohesive))" ($kv.cohesive -eq '1 1')
