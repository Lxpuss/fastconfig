# Optimization page, wave 2: background apps, fast DNS, alerts, session history (src\core\Optimize.ps1).
# Dot-sourced by Run-Tests.ps1 (needs Check, $tmp, $script:Root, Performance.ps1 + Optimize.ps1 loaded).
# Every system call is a stub: no real process is closed or started, no DNS / network setting is read or changed,
# no window is shown. Files go to the temporary data folder of the test run.

$realOptIO = $script:OptIO.Clone()
$realTargetIO2 = $script:PerfTargetIO.Clone()
$script:FakeNow = [datetime]'2026-12-05 21:00:00'
function Reset-OptTest {
    $script:Store = New-DefaultStore; $script:StatsChecked = $false; $script:OptAlertsChecked = $false
    $script:OptState = $null; $script:OptPlaying = $null; $script:OptRec = $null; $script:OptAlertState = @{}; $script:OptKillReport = ''
    $script:PerfSessionOn = $false
    Remove-Item (Get-OptFile 'optimize.json'), (Get-OptFile 'sessions.json'), (Get-OptFile 'sessions.json.corrupt') -Force -ErrorAction SilentlyContinue
    $script:OptIO = $realOptIO.Clone()
    $script:OptIO.Now = { $script:FakeNow }
    $script:OptIO.IsAdmin = { $false }
    foreach ($k in 'Processes', 'CommandLine', 'CloseWindow', 'Kill', 'Alive', 'Start', 'ActiveAdapter', 'AdapterIndex', 'DnsGet', 'DnsStatic', 'DnsSet', 'DnsReset') {
        $script:OptIO[$k] = [scriptblock]::Create("throw 'real $k called in a test'")
    }
}

try {
    Write-Host "Optimisation : réglages par défaut" -ForegroundColor Cyan
    Reset-OptTest
    $ds = New-DefaultSettings
    Check 'défauts : rien fermé, réouverture prévue, DNS automatique, alertes coupées, historique actif' (-not $ds.optKill -and @($ds.optKillApps).Count -eq 0 -and -not $ds.optKillForce -and $ds.optReopen -and $ds.optDns -eq 'auto' -and -not (Get-OptAlertConfig).on -and $ds.optHistory)
    $m = Merge-Settings ([pscustomobject]@{ optKill = $true; optKillApps = @('Discord'); optDns = 'quad9'; optHistory = $false })
    Check 'réglages gardés au rechargement (Merge-Settings)' ($m.optKill -and @($m.optKillApps)[0] -eq 'Discord' -and $m.optDns -eq 'quad9' -and $m.optHistory -eq $false)

    Write-Host "Optimisation : applis protégées" -ForegroundColor Cyan
    Check 'Windows et FastConfig protégés' ((Get-OptProtection 'explorer') -eq 'system' -and (Get-OptProtection 'svchost') -eq 'system' -and (Get-OptProtection 'powershell') -eq 'system' -and (Get-OptProtection 'FastConfig') -eq 'system' -and (Get-OptProtection 'a;b') -eq 'system')
    Check 'le jeu suivi est protégé (Fortnite et l''appli choisie)' ((Get-OptProtection $script:App.FortniteProc) -eq 'game' -and (Get-OptProtection 'FortniteLauncher') -eq 'game')
    [void](Set-PerfTarget 'custom' 'cs2')
    Check 'appli choisie comme cible : protégée' ((Get-OptProtection 'cs2') -eq 'game')
    [void](Set-PerfTarget 'fortnite')
    Check 'anti-triche protégé' ((Get-OptProtection 'EasyAntiCheat_EOS') -eq 'anticheat' -and (Get-OptProtection 'BEService') -eq 'anticheat' -and (Get-OptProtection 'vgc') -eq 'anticheat' -and (Get-OptProtection 'FACEIT') -eq 'anticheat')
    Check 'lanceurs reconnus, applis libres' ((Get-OptProtection 'EpicGamesLauncher') -eq 'launcher' -and (Get-OptProtection 'steamwebhelper') -eq 'launcher' -and (Get-OptProtection 'Discord') -eq '' -and (Get-OptProtection 'Spotify') -eq '')
    $r1 = Add-OptKillApp 'Discord.exe'; $r2 = Add-OptKillApp 'discord'; $r3 = Add-OptKillApp 'explorer'; $r4 = Add-OptKillApp 'EasyAntiCheat'; $r5 = Add-OptKillApp $script:App.FortniteProc; $r6 = Add-OptKillApp 'bad|name'
    $r7 = Add-OptKillApp 'EpicGamesLauncher'
    Check 'ajout : nom nettoyé, doublon refusé' ($r1.Ok -and -not $r2.Ok -and @(Get-OptKillList)[0] -eq 'Discord')
    Check 'ajout : système, anti-triche, jeu, nom invalide refusés' (-not $r3.Ok -and -not $r4.Ok -and -not $r5.Ok -and -not $r6.Ok -and $r4.Message -match 'anti-cheat')
    Check 'ajout : un lanceur peut être choisi à la main' ($r7.Ok -and (Get-OptKillList) -contains 'EpicGamesLauncher')
    $script:Store.settings.optKillApps = @('Spotify', 'explorer', 'spotify', 'x;y', 'EasyAntiCheat_EOS', 'Discord')
    Check 'liste modifiée à la main : protégés, doublons et noms invalides écartés' ((@(Get-OptKillList) -join ',') -eq 'Spotify,Discord')
    Check 'retrait' ((Remove-OptKillApp 'Spotify') -and (@(Get-OptKillList) -join ',') -eq 'Discord')
    for ($i = 0; $i -lt 25; $i++) { [void](Add-OptKillApp "app$i") }
    Check "20 applis au plus ($(@(Get-OptKillList).Count))" (@(Get-OptKillList).Count -eq 20 -and -not (Add-OptKillApp 'onemore').Ok)

    Write-Host "Optimisation : liste des applis ouvertes (fausse liste)" -ForegroundColor Cyan
    Reset-OptTest
    [void](Add-OptKillApp 'Discord')
    $script:OptIO.Processes = { @(
        [pscustomobject]@{ Id = 11; Name = 'Discord'; Window = $true; Title = 'Discord' },
        [pscustomobject]@{ Id = 12; Name = 'Spotify'; Window = $true; Title = 'Spotify Premium' },
        [pscustomobject]@{ Id = 13; Name = 'explorer'; Window = $true; Title = 'Files' },
        [pscustomobject]@{ Id = 14; Name = 'EpicGamesLauncher'; Window = $true; Title = 'Epic Games Launcher' },
        [pscustomobject]@{ Id = 15; Name = 'EasyAntiCheat'; Window = $true; Title = 'EAC' },
        [pscustomobject]@{ Id = 16; Name = 'NoWindow'; Window = $false; Title = '' },
        [pscustomobject]@{ Id = 17; Name = 'chrome'; Window = $true; Title = '' },
        [pscustomobject]@{ Id = $PID; Name = 'Me'; Window = $true; Title = 'FastConfig' }) }
    $c = @(Get-OptKillCandidates)
    Check "candidats : sans protégés, lanceurs, déjà choisis, sans fenêtre ni soi-même ($(($c | ForEach-Object { $_.Exe }) -join ','))" ((($c | ForEach-Object { $_.Exe }) -join ',') -eq 'chrome,Spotify' -and @($c | Where-Object { $_.Exe -eq 'Spotify' })[0].Name -eq 'Spotify Premium' -and @($c | Where-Object { $_.Exe -eq 'chrome' })[0].Name -eq 'chrome')

    Write-Host "Optimisation : ligne de commande" -ForegroundColor Cyan
    Check 'chemin entre guillemets + arguments' ((Split-OptCommandLine '"C:\Apps\Discord\Discord.exe" --start-minimized' 'C:\Apps\Discord\Discord.exe') -eq '--start-minimized')
    Check 'chemin sans guillemets' ((Split-OptCommandLine 'C:\Apps\spotify.exe /x' 'C:\Apps\spotify.exe') -eq '/x' -and (Split-OptCommandLine '"C:\a b\x.exe"' 'C:\a b\x.exe') -eq '' -and (Split-OptCommandLine '' '') -eq '')
    Check 'arguments sur plusieurs lignes refusés' ((Split-OptCommandLine "`"C:\x.exe`" a`nb" 'C:\x.exe') -eq '')
    $exe = Join-Path $tmp 'FakeApp\fake.exe'; New-Item -ItemType Directory -Force (Split-Path $exe) | Out-Null; [IO.File]::WriteAllText($exe, 'x')
    Check 'réouverture : seulement un .exe existant avec un chemin complet' ((Test-OptReopenPath $exe) -and -not (Test-OptReopenPath 'fake.exe') -and -not (Test-OptReopenPath (Join-Path $tmp 'absent.exe')) -and -not (Test-OptReopenPath 'C:\Windows\win.ini'))

    Write-Host "Optimisation : fermeture douce puis réouverture (faux processus)" -ForegroundColor Cyan
    function Set-FakeApps {
        $script:FakeAlive = @{ 21 = 'Discord'; 22 = 'Discord'; 31 = 'Spotify'; 41 = 'Steam' }
        $script:Closed = New-Object Collections.Generic.List[string]; $script:Killed = New-Object Collections.Generic.List[string]; $script:Started = New-Object Collections.Generic.List[string]
        $script:FileAtClose = $null
        $script:OptIO.Processes = { @($script:FakeAlive.Keys | ForEach-Object { [pscustomobject]@{ Id = $_; Name = $script:FakeAlive[$_]; Window = ($_ -in 21, 41); Title = "$($script:FakeAlive[$_]) window" } }) }
        $script:OptIO.CommandLine = { param($id) if ($id -in 21, 22) { [pscustomobject]@{ Path = $exe; Line = "`"$exe`" --minimized" } } else { [pscustomobject]@{ Path = ''; Line = '' } } }
        $script:OptIO.CloseWindow = { param($id, $n) $script:Closed.Add("$n/$id"); if (-not $script:FileAtClose) { $script:FileAtClose = [IO.File]::ReadAllText((Get-OptFile 'optimize.json')) }; if ($n -eq 'Discord') { $script:FakeAlive.Remove(21); $script:FakeAlive.Remove(22) }; $true }
        $script:OptIO.Alive = { param($id, $n) $script:FakeAlive.ContainsKey([int]$id) -and $script:FakeAlive[[int]$id] -eq $n }
        $script:OptIO.Kill = { param($id, $n) $script:Killed.Add("$n/$id"); $script:FakeAlive.Remove([int]$id) }
        $script:OptIO.Start = { param($p, $a) $script:Started.Add("$p|$a") }
    }
    Reset-OptTest; Set-FakeApps
    $script:Store.settings.optKillApps = @('Discord', 'Spotify', 'NotRunning')
    $r = Start-OptKill
    Check 'interrupteur coupé : rien fermé' ($script:Closed.Count -eq 0 -and @((Get-OptState).apps).Count -eq 0)
    $script:Store.settings.optKill = $true
    $r = Start-OptKill
    Check "fenêtre principale fermée doucement, une seule fois ($($script:Closed -join ','))" (($script:Closed -join ',') -eq 'Discord/21')
    Check 'mémorisé AVANT de fermer (chemin et arguments du processus)' ($script:FileAtClose -match 'Discord' -and $script:FileAtClose -match 'minimized' -and $script:FileAtClose -match [regex]::Escape(($exe -replace '\\', '\\')))
    Check 'appli non lancée : ignorée (rien à rouvrir)' (@((Get-OptState).apps | Where-Object { $_.name -eq 'NotRunning' }).Count -eq 0 -and @((Get-OptState).apps).Count -eq 2)
    [void](Start-OptKill)
    Check 'jamais en boucle : pas de deuxième demande' ($script:Closed.Count -eq 1)
    $script:FakeNow = $script:FakeNow.AddSeconds(2); Step-OptKill
    $st = Get-OptState
    Check 'Discord fermé, Spotify en attente' (@($st.apps | Where-Object { $_.name -eq 'Discord' })[0].state -eq 'closed' -and @($st.apps | Where-Object { $_.name -eq 'Spotify' })[0].state -eq 'closing')
    $script:FakeNow = $script:FakeNow.AddSeconds(8); Step-OptKill
    Check 'sans « forcer » : jamais tué, laissé ouvert' ($script:Killed.Count -eq 0 -and @($st.apps | Where-Object { $_.name -eq 'Spotify' })[0].state -eq 'open' -and $script:FakeAlive.ContainsKey(31))
    Check "bilan affiché ($script:OptKillReport)" ($script:OptKillReport -match 'Closed: Discord' -and $script:OptKillReport -match 'Still open: Spotify')
    $script:OptState = $null
    Check 'état retrouvé après un plantage (fichier)' (@((Get-OptState).apps).Count -eq 2)
    $r = Stop-OptKill
    Check "réouverture : seulement ce qui a été fermé, depuis son chemin ($($script:Started -join ','))" ($script:Started.Count -eq 1 -and $script:Started[0] -eq "$exe|--minimized" -and ($r.Messages -join ' ') -match 'Discord')
    Check 'session finie : état oublié, fichier supprimé' (@((Get-OptState).apps).Count -eq 0 -and -not (Test-Path (Get-OptFile 'optimize.json')))

    Write-Host "Optimisation : fermeture forcée, accès refusé, cas limites" -ForegroundColor Cyan
    Reset-OptTest; Set-FakeApps
    $script:Store.settings.optKill = $true; $script:Store.settings.optKillForce = $true; $script:Store.settings.optKillApps = @('Spotify', 'Steam')
    $script:OptIO.Kill = { param($id, $n) if ($n -eq 'Steam') { throw (New-Object ComponentModel.Win32Exception 5) }; $script:Killed.Add("$n/$id"); $script:FakeAlive.Remove([int]$id) }
    [void](Start-OptKill)
    $script:FakeNow = $script:FakeNow.AddSeconds(3); Step-OptKill
    Check 'forcer : pas avant la fin de l''attente' ($script:Killed.Count -eq 0)
    $script:FakeNow = $script:FakeNow.AddSeconds(6); Step-OptKill
    $st = Get-OptState
    Check "forcer : tué après 8 s ($($script:Killed -join ','))" (($script:Killed -join ',') -eq 'Spotify/31' -and @($st.apps | Where-Object { $_.name -eq 'Spotify' })[0].state -eq 'closed')
    Check 'accès refusé : noté, sans erreur' (@($st.apps | Where-Object { $_.name -eq 'Steam' })[0].state -eq 'denied')
    $script:Store.settings.optReopen = $false
    [void](Stop-OptKill)
    Check '« Rouvrir » coupé : rien relancé' ($script:Started.Count -eq 0)
    # reopened by hand meanwhile / no path / leftover from long ago
    Reset-OptTest; Set-FakeApps
    $script:Store.settings.optKill = $true; $script:Store.settings.optKillApps = @('Discord', 'Spotify')
    [void](Start-OptKill); $script:FakeAlive[31] = 'Spotify'; $script:FakeAlive.Remove(31)
    $script:FakeNow = $script:FakeNow.AddSeconds(2); Step-OptKill
    $script:FakeAlive[99] = 'Discord'
    [void](Stop-OptKill)
    Check 'déjà rouvert à la main / sans chemin : rien relancé' ($script:Started.Count -eq 0)
    Reset-OptTest; Set-FakeApps
    $script:Store.settings.optKill = $true; $script:Store.settings.optKillApps = @('Discord')
    [void](Start-OptKill); $script:FakeNow = $script:FakeNow.AddSeconds(2); Step-OptKill
    $script:FakeNow = $script:FakeNow.AddHours(13)
    [void](Stop-OptKill)
    Check 'reste d''il y a plus de 12 h : pas rouvert' ($script:Started.Count -eq 0 -and @((Get-OptState).apps).Count -eq 0)
    # the target becomes one of the apps of the list: never closed
    Reset-OptTest; Set-FakeApps
    $script:Store.settings.optKill = $true; $script:Store.settings.optKillApps = @('Discord')
    [void](Set-PerfTarget 'custom' 'Discord')
    [void](Start-OptKill)
    Check 'le jeu suivi n''est jamais fermé, même s''il est dans la liste' ($script:Closed.Count -eq 0)
    [void](Set-PerfTarget 'fortnite')
    [IO.File]::WriteAllText((Get-OptFile 'optimize.json'), '{ pas du json')
    $script:OptState = $null
    Check 'optimize.json illisible : ignoré sans erreur' (@((Get-OptState).apps).Count -eq 0 -and $null -eq (Get-OptState).dns)
    [IO.File]::WriteAllText((Get-OptFile 'optimize.json'), '{"apps":[{"name":"a|b","path":"x"},{"name":"Ok","path":"C:\\x\"y.exe","args":"z","state":"weird","ids":[1,"x",-4]}],"dns":{"guid":"nope"}}')
    $script:OptState = $null; $ap = @((Get-OptState).apps)
    Check 'optimize.json trafiqué : valeurs douteuses écartées' ($ap.Count -eq 1 -and $ap[0].name -eq 'Ok' -and $ap[0].path -eq '' -and $ap[0].state -eq 'open' -and (@($ap[0].ids) -join ',') -eq '1' -and $null -eq (Get-OptState).dns)

    Write-Host "Optimisation : début et fin de partie (tick)" -ForegroundColor Cyan
    Reset-OptTest; Set-FakeApps
    $script:Store.settings.optKill = $true; $script:Store.settings.optKillApps = @('Discord'); $script:Store.settings.optHistory = $false
    $script:GameOn = $false
    $script:PerfTargetIO.Running = { param($n) $script:GameOn }
    Invoke-OptTick
    Check 'premier tick sans jeu : rien fermé' ($script:Closed.Count -eq 0 -and $script:OptPlaying -eq $false)
    $script:GameOn = $true; Invoke-OptTick
    Check 'P1-2: the game alone (not Active / PC boost off) closes nothing' ($script:Closed.Count -eq 0 -and $script:OptPlaying -eq $false)
    Check 'P1-2: the game alone still counts as playing (alerts)' ((Test-OptPlaying $true) -and -not (Test-OptBoosting))
    $script:PerfSessionOn = $true; Invoke-OptTick
    Check 'PC boost session on: apps closed' ($script:Closed.Count -eq 1)
    $script:FakeNow = $script:FakeNow.AddSeconds(2); Invoke-OptTick
    $script:PerfSessionOn = $false; $script:FakeNow = $script:FakeNow.AddSeconds(2); Invoke-OptTick
    Check 'PC boost session off: apps reopened' ($script:Started.Count -eq 1)
    $script:GameOn = $false; $script:PerfSessionOn = $true; $script:FakeAlive = @{ 21 = 'Discord' }; Invoke-OptTick
    Check 'mode Tryhard activé sans jeu : applis fermées aussi' ($script:Closed.Count -eq 2)
    $script:PerfSessionOn = $false
    $script:Headless = $true; $script:FakeAlive = @{ 21 = 'Discord' }; Invoke-OptTick
    $script:Headless = $false
    Check '-Shots / harnais : aucune action' ($script:Started.Count -eq 1)

    Write-Host "Optimisation : DNS (faux adaptateur, rien de réel)" -ForegroundColor Cyan
    Reset-OptTest
    $script:DnsCalls = New-Object Collections.Generic.List[string]; $script:FakeDns = @('192.168.1.1'); $script:FakeStatic = @(); $script:DnsFileAtSet = $null
    $script:OptIO.ActiveAdapter = { [pscustomobject]@{ Index = 7; Guid = '{11111111-2222-3333-4444-555555555555}'; Name = 'Wi-Fi' } }
    $script:OptIO.AdapterIndex = { param($g) if ($g -eq '{11111111-2222-3333-4444-555555555555}') { 7 } else { $null } }
    $script:OptIO.DnsGet = { param($i) $script:FakeDns }
    $script:OptIO.DnsStatic = { param($g) $script:FakeStatic }
    $script:OptIO.DnsSet = { param($i, $s) $script:DnsCalls.Add("set $i $($s -join ',')"); if (-not $script:DnsFileAtSet -and (Test-Path (Get-OptFile 'optimize.json'))) { $script:DnsFileAtSet = [IO.File]::ReadAllText((Get-OptFile 'optimize.json')) }; $script:FakeDns = @($s); $true }
    $script:OptIO.DnsReset = { param($i) $script:DnsCalls.Add("reset $i"); $script:FakeDns = @('192.168.1.1'); $true }
    $script:Store.settings.optDns = 'cloudflare'
    $script:PerfSessionOn = $true
    $r = Sync-OptDns
    Check 'sans droits admin : rien changé, une phrase claire' ($script:DnsCalls.Count -eq 0 -and ($r.Messages -join ' ') -match 'administrator' -and -not (Test-OptDnsSnapshot) -and -not (Get-OptDnsState).Admin)
    $script:OptIO.IsAdmin = { $true }
    $r = Sync-OptDns
    Check "admin : DNS choisi appliqué à l'adaptateur actif ($($script:DnsCalls -join ' | '))" ($r.Ok -and $script:DnsCalls[0] -eq 'set 7 1.1.1.1,1.0.0.1' -and ($r.Messages -join ' ') -match 'Cloudflare on Wi-Fi')
    Check 'sauvegardé AVANT de changer' ($script:DnsFileAtSet -match '11111111-2222' -and (Test-OptDnsSnapshot) -and (Test-PerfSnapshot))
    [void](Sync-OptDns)
    Check 'déjà appliqué : rien refait' ($script:DnsCalls.Count -eq 1)
    $script:Store.settings.optDns = 'google'; [void](Sync-OptDns)
    Check 'autre choix en cours de session : appliqué, original gardé' ($script:DnsCalls[1] -eq 'set 7 8.8.8.8,8.8.4.4' -and @((Get-OptState).dns.static).Count -eq 0)
    $script:OptState = $null
    $script:PerfSessionOn = $false
    $r = Stop-PerfSession
    Check "fin de session (après un plantage) : DNS automatique remis ($($script:DnsCalls[-1]))" ($script:DnsCalls[-1] -eq 'reset 7' -and -not (Test-OptDnsSnapshot) -and ($r.Messages -join ' ') -match 'DNS restored')
    # static original DNS
    $script:FakeStatic = @('10.0.0.53', 'garbage'); $script:PerfSessionOn = $true; $script:Store.settings.optDns = 'quad9'
    [void](Sync-OptDns); $script:PerfSessionOn = $false; [void](Sync-OptDns)
    Check "DNS fixe d'origine remis tel quel ($($script:DnsCalls[-1]))" ($script:DnsCalls[-1] -eq 'set 7 10.0.0.53' -and -not (Test-OptDnsSnapshot))
    # changed by the user meanwhile
    $script:FakeStatic = @(); $script:PerfSessionOn = $true; [void](Sync-OptDns); $n = $script:DnsCalls.Count
    $script:FakeDns = @('4.2.2.2'); $script:PerfSessionOn = $false; $r = Sync-OptDns
    Check 'DNS changé à la main pendant la session : laissé tel quel' ($script:DnsCalls.Count -eq $n -and -not (Test-OptDnsSnapshot) -and ($r.Messages -join ' ') -match 'meanwhile')
    # adapter gone
    $script:PerfSessionOn = $true; [void](Sync-OptDns); (Get-OptState).dns.guid = '{99999999-2222-3333-4444-555555555555}'; $n = $script:DnsCalls.Count
    $script:PerfSessionOn = $false; [void](Sync-OptDns)
    Check 'adaptateur disparu : rien touché, sauvegarde oubliée' ($script:DnsCalls.Count -eq $n -and -not (Test-OptDnsSnapshot))
    # no admin when restoring: kept for later
    $script:FakeDns = @('192.168.1.1'); $script:PerfSessionOn = $true; [void](Sync-OptDns); $script:OptIO.IsAdmin = { $false }; $script:PerfSessionOn = $false
    $r = Sync-OptDns
    Check 'restauration sans droits admin : gardée pour plus tard' ((Test-OptDnsSnapshot) -and -not $r.Ok)
    $script:OptIO.IsAdmin = { $true }; [void](Sync-OptDns)
    $script:Store.settings.optDns = 'auto'; $script:PerfSessionOn = $true; $n = $script:DnsCalls.Count; [void](Sync-OptDns)
    Check 'Automatique : jamais touché' ($script:DnsCalls.Count -eq $n -and -not (Test-OptDnsSnapshot))
    $script:Store.settings.optDns = 'cloudflare'; $script:OptIO.ActiveAdapter = { $null }; $r = Sync-OptDns
    Check 'aucun adaptateur actif : laissé tel quel' ($script:DnsCalls.Count -eq $n -and ($r.Messages -join ' ') -match 'no active')
    $script:Store.settings.optDns = 'evil; calc'
    Check 'choix inconnu = Automatique' ((Get-OptDnsChoice) -eq 'auto')
    $script:PerfSessionOn = $false

    Write-Host "Optimisation : alertes (anti-spam)" -ForegroundColor Cyan
    Reset-OptTest
    $ev = New-OptAlertConfig ([pscustomobject]@{ on = 'yes'; ping = [pscustomobject]@{ on = 'false'; max = 99999 }; cpu = [pscustomobject]@{ max = 'abc' }; loss = 7 })
    Check 'réglages bornés (valeurs douteuses)' (-not $ev.on -and -not $ev.ping.on -and $ev.ping.max -eq 400 -and $ev.cpu.max -eq 95 -and $ev.loss.on -and $ev.loss.max -eq 5)
    Set-OptAlertField 'on' '' $true; Set-OptAlertField 'ping' 'max' 80; Set-OptAlertField 'evil' 'on' $true; Set-OptAlertField 'gpu' 'on' $false
    $c = Get-OptAlertConfig
    Check 'réglages enregistrés' ($c.on -and $c.ping.max -eq 80 -and -not $c.gpu.on -and -not $c.PSObject.Properties['evil'] -and $script:Store.settings.optAlerts.ping.max -eq 80)
    $t0 = [datetime]'2026-12-05 21:00:00'
    $f = { param($ping, $sec) @(Step-OptAlertEval @{ ping = $ping; loss = 0; cpu = 20; gpu = 99 } $c ($t0.AddSeconds($sec))) }
    $a1 = @(& $f 120 0); $a2 = @(& $f 120 2); $a3 = @(& $f 130 4)
    Check 'une seule valeur haute : rien ; deux de suite : une alerte ; ensuite plus rien' ($a1.Count -eq 0 -and $a2.Count -eq 1 -and $a2[0].Key -eq 'ping' -and $a2[0].Value -eq 120 -and $a3.Count -eq 0)
    $a4 = @(& $f 75 6); $a5 = @(& $f 120 8); $a6 = @(& $f 120 10)
    Check 'redescendue juste sous le seuil (hystérésis) : pas de nouvelle alerte' ($a4.Count -eq 0 -and $a5.Count -eq 0 -and $a6.Count -eq 0)
    $b1 = @(& $f 60 12); $b2 = @(& $f 120 14); $b3 = @(& $f 120 16)
    Check 'repassée sous 90 % puis haute avant 30 s : toujours rien' ($b1.Count -eq 0 -and $b2.Count -eq 0 -and $b3.Count -eq 0)
    $b4 = @(& $f 120 34)
    Check 'après 30 s : nouvelle alerte' ($b4.Count -eq 1)
    Check 'métrique coupée (GPU) ignorée, valeur inconnue sans effet' (@($b4 | Where-Object { $_.Key -eq 'gpu' }).Count -eq 0 -and @(Step-OptAlertEval @{ ping = $null } $c $t0.AddSeconds(90)).Count -eq 0)
    $c.on = $false
    Check 'alertes coupées : jamais' (@(Step-OptAlertEval @{ ping = 999 } $c $t0.AddSeconds(200)).Count -eq 0 -and @(Step-OptAlertEval @{ ping = 999 } $c $t0.AddSeconds(202)).Count -eq 0)
    $fa = Format-OptAlert ([pscustomobject]@{ Key = 'loss'; Value = 9.6 })
    Check 'texte de l''alerte' ($fa.L -eq 'Loss' -and $fa.V -eq '10' -and $fa.U -eq '%' -and (Format-OptAlert ([pscustomobject]@{ Key = 'ping'; Value = 112.4 })).U -eq ' ms')
    $script:Shown = $null
    function Show-OptAlertWindow($Rows) { $script:Shown = @($Rows) }
    $c.on = $true; $script:OptAlertState = @{}
    [void](Step-OptAlerts ([pscustomobject]@{ Cpu = 99; Gpu = 10 }) ([pscustomobject]@{ Ping = 10; Loss = 0 }))
    $fired = @(Step-OptAlerts ([pscustomobject]@{ Cpu = 99; Gpu = 10 }) ([pscustomobject]@{ Ping = 10; Loss = 0 }))
    Check 'alerte affichée par la fenêtre (remplacée ici)' ($fired.Count -eq 1 -and $script:Shown.Count -eq 1 -and $script:Shown[0].L -eq 'CPU' -and $script:Shown[0].V -eq '99')
    Remove-Item Function:\Show-OptAlertWindow

    Write-Host "Optimisation : historique des sessions" -ForegroundColor Cyan
    Reset-OptTest
    $rec = [pscustomobject]@{ Proc = 'cs2'; Name = 'Counter-Strike 2'; Start = $t0; Samples = (New-Object Collections.Generic.List[object]) }
    for ($i = 0; $i -lt 100; $i++) { Add-OptSample $rec ([pscustomobject]@{ Fps = $(if ($i -lt 10) { -1 } else { 140 + ($i % 2) * 10 }); Low = 90; Ping = $(if ($i % 2) { 20 } else { 30 }); Cpu = 40 + $i % 7; Gpu = $(if ($i -eq 50) { 97 } else { 60 }) }) }
    $s = New-OptSessionSummary $rec ($t0.AddMinutes(42))
    Check "résumé : moyenne FPS, 1 % low, ping, max CPU/GPU, durée ($($s.fps) $($s.low) $($s.ping) $($s.cpu) $($s.gpu) $($s.sec))" ($s.fps -eq 145 -and $s.low -eq 90 -and $s.ping -eq 25 -and $s.cpu -eq 46 -and $s.gpu -eq 97 -and $s.sec -eq 2520 -and $s.kind -eq 'fps' -and $s.game -eq 'Counter-Strike 2')
    Check "courbe : 30 points au plus ($(@($s.spark).Count))" (@($s.spark).Count -eq 30)
    Check 'moins d''une minute : pas enregistrée' ($null -eq (New-OptSessionSummary $rec ($t0.AddSeconds(59))))
    $rec2 = [pscustomobject]@{ Proc = 'x'; Name = 'X'; Start = $t0; Samples = (New-Object Collections.Generic.List[object]) }
    1..5 | ForEach-Object { Add-OptSample $rec2 ([pscustomobject]@{ Fps = -1; Low = -1; Ping = -1; Cpu = 30; Gpu = -1 }) }
    $s2 = New-OptSessionSummary $rec2 ($t0.AddMinutes(5))
    Check 'sans FPS ni ping : inconnus (-1), courbe CPU' ($s2.fps -eq -1 -and $s2.low -eq -1 -and $s2.ping -eq -1 -and $s2.gpu -eq -1 -and $s2.cpu -eq 30 -and $s2.kind -eq 'cpu' -and @($s2.spark).Count -eq 5)
    Check 'ajout puis relecture' ((Add-OptSession $s) -and @(Read-OptSessions).Count -eq 1 -and (Read-OptSessions)[0].fps -eq 145 -and @((Read-OptSessions)[0].spark).Count -eq 30)
    for ($i = 1; $i -le 55; $i++) { $x = $s.PSObject.Copy(); $x.at = $t0.AddHours($i).ToString('yyyy-MM-ddTHH:mm:ss'); [void](Add-OptSession $x) }
    $all = @(Read-OptSessions)
    Check "50 sessions au plus, les plus récentes ($($all.Count))" ($all.Count -eq 50 -and $all[-1].at -eq $t0.AddHours(55).ToString('yyyy-MM-ddTHH:mm:ss'))
    Check "fichier petit ($((Get-Item (Get-OptFile 'sessions.json')).Length) octets)" ((Get-Item (Get-OptFile 'sessions.json')).Length -lt 40000)
    [IO.File]::WriteAllText((Get-OptFile 'sessions.json'), '{"sessions":[{"at":"2026-12-01T20:00:00","game":"G\u0007ame","sec":"600","fps":1e9,"cpu":-5,"ping":"x","spark":[1,2,"a"]},{"at":"pas une date","sec":60},{"at":"2026-12-01T21:00:00","sec":0},42,"x"]}')
    $rd = @(Read-OptSessions)
    Check 'lecture tolérante : entrées douteuses écartées ou bornées' ($rd.Count -eq 1 -and $rd[0].game -eq 'Game' -and $rd[0].fps -eq 5000 -and $rd[0].cpu -eq -1 -and $rd[0].ping -eq -1 -and (@($rd[0].spark) -join ',') -eq '1,2,-1')
    [IO.File]::WriteAllText((Get-OptFile 'sessions.json'), '{ cassé')
    Check 'fichier cassé : mis de côté, liste vide' (@(Read-OptSessions).Count -eq 0 -and (Test-Path (Get-OptFile 'sessions.json.corrupt')))
    # recorder: follows the target app
    Reset-OptTest
    [void](Set-PerfTarget 'custom' 'mygame')
    $smp = [pscustomobject]@{ Cpu = 50; Gpu = 70 }
    $script:FakeNow = $t0; Step-OptRecord $true $smp $null
    for ($i = 1; $i -le 40; $i++) { $script:FakeNow = $t0.AddSeconds(2 * $i); Step-OptRecord $true $smp $null }
    Check 'enregistrement en cours pour l''appli suivie' ($script:OptRec -and $script:OptRec.Proc -eq 'mygame' -and $script:OptRec.Samples.Count -eq 41)
    $script:FakeNow = $t0.AddSeconds(90); Step-OptRecord $false $smp $null
    $all = @(Read-OptSessions)
    Check "jeu fermé : session enregistrée ($($all.Count) $(if ($all.Count) { $all[0].game + ' ' + $all[0].sec }))" ($null -eq $script:OptRec -and $all.Count -eq 1 -and $all[0].proc -eq 'mygame' -and $all[0].sec -eq 90 -and $all[0].cpu -eq 50 -and $all[0].fps -eq -1)
    $script:FakeNow = $t0.AddHours(1); Step-OptRecord $true $smp $null
    [void](Set-PerfTarget 'custom' 'othergame')
    $script:FakeNow = $t0.AddHours(1).AddMinutes(3); Step-OptRecord $true $smp $null
    Check 'autre appli suivie : nouvelle session, l''ancienne enregistrée' ($script:OptRec.Proc -eq 'othergame' -and @(Read-OptSessions).Count -eq 2)
    $script:Store.settings.optHistory = $false
    Step-OptRecord $true $smp $null
    Check 'historique coupé : rien enregistré' ($null -eq $script:OptRec -and @(Read-OptSessions).Count -eq 2)
    [void](Set-PerfTarget 'fortnite')
    Clear-OptSessions
    Check 'effacer l''historique' (@(Read-OptSessions).Count -eq 0)

    Write-Host "Optimisation : vues (processus séparé, aucune fenêtre affichée)" -ForegroundColor Cyan
    $ov = Join-Path $tmp 'opt-views.ps1'
    @'
param($Root)
. (Join-Path $Root 'src\core\Paths.ps1')   # Tx
$loader = [IO.File]::ReadAllText((Join-Path $Root 'src\native\Loader.ps1'))
$files = @([regex]::Matches($loader, "'(src\\[\w\\]+\.cs)'") | ForEach-Object { Join-Path $Root $_.Groups[1].Value })
Add-Type -Path $files -ReferencedAssemblies 'System.Windows.Forms','System.Drawing' -ErrorAction Stop
[Th]::LoadFonts((Join-Path $Root 'assets\fonts'))   # like the app: bundled Inter
$out = @{}
$r = New-Object AlertRenderer; $w0 = $r.PixelSize.Width
$r.Add('Ping', '112', ' ms'); $w1 = $r.PixelSize.Width; $r.Add('Loss', '10', '%'); $w2 = $r.PixelSize.Width
1..5 | ForEach-Object { $r.Add('x', '1', '') }
$b = $r.Picture(); $red = 0; for ($x = 0; $x -lt $b.Width; $x++) { for ($y = 0; $y -lt $b.Height; $y++) { $p = $b.GetPixel($x, $y); if ($p.A -gt 200 -and $p.R -gt 200 -and $p.G -lt 130) { $red++ } } }
$out.alert = "$($w1 -gt $w0) $($w2 -ge $w1) $($r.Rows.Count) $($red -gt 30) $($b.GetPixel(0, 0).A)"; $b.Dispose()
$l = New-Object SessionList
foreach ($i in 0..3) { $l.Add("s$i", 'n', '1', '', [double[]]@(1, 2, 3)) }
$l.Toggle(0); $l.Toggle(2); $a = ($l.Marks -join ','); $l.Toggle(3); $bm = ($l.Marks -join ','); $l.Toggle(3); $c = ($l.Marks -join ','); $l.Toggle(9)
$out.marks = "$a|$bm|$c|$($l.Marks -join ',')"
$o = New-Object AlertOverlay
$out.overlay = "$($o.Visible) $($o.TopMost)"
($out.Keys | Sort-Object | ForEach-Object { "$_=$($out[$_])" }) -join ';'
'@ | Set-Content -Path $ov -Encoding UTF8
    $res = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File $ov -Root $script:Root 2>&1 | Out-String).Trim()
    $kv = @{}; foreach ($part in ($res -split ';')) { $i = $part.IndexOf('='); if ($i -gt 0) { $kv[$part.Substring(0, $i)] = $part.Substring($i + 1).Trim() } }
    Check "alerte : plus large à chaque valeur, 4 au plus, texte rouge, fond transparent ($($kv.alert))" ($kv.alert -eq 'True True 4 True 0')
    Check "historique : deux sessions marquées au plus (A puis B) ($($kv.marks))" ($kv.marks -eq '0,2|2,3|2|2')
    Check "fenêtre d'alerte créée sans être affichée ($($kv.overlay))" ($kv.overlay -eq 'False True')
} finally {
    $script:OptIO = $realOptIO; $script:PerfTargetIO = $realTargetIO2
    $script:PerfSessionOn = $false; $script:Headless = $false; $script:OptState = $null; $script:OptPlaying = $null; $script:OptRec = $null
    Remove-Item (Get-OptFile 'optimize.json'), (Get-OptFile 'sessions.json') -Force -ErrorAction SilentlyContinue
    [void](Set-PerfTarget 'fortnite')
}
