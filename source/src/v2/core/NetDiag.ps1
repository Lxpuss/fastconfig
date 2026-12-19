# Network check (a Tool, Kind 'Tool'): ping, packet loss and jitter to a few targets, said in plain words with the likely cause
# (Wi-Fi, router, ISP, DNS, the game's servers) and what to try. Measuring: src\ui\NetDiagViews.cs (background threads, one per
# target); page: src\app\NetDiagPage.ps1. A check runs only while the page is open and the button was pressed; leaving the page
# cancels it. Nothing is installed, nothing is changed on the PC; the only traffic is the pings below.
#   Targets: Router (the default gateway), Cloudflare 1.1.1.1, Google 8.8.8.8, DNS lookups (a few random names asked to the
#   resolver), and optionally Epic servers (TCP connect on port 443: Epic does not answer pings).
#   settings.netDiag = { epic (bool), length quick | normal | long, history = [ { at, gw, net, loss, jitter, level, cause } ] (40 max) }
# The decision (Get-NetDiagnosis) is pure: stats in, words out.

$script:NetLengths = [ordered]@{ quick = 10; normal = 20; long = 40 }
$script:NetHistoryMax = 40
$script:NetEpicHosts = @(
    @{ id = 'epic1'; host = 'www.epicgames.com'
       name = 'Epic servers' }   # i18n: keys
    @{ id = 'epic2'; host = 'launcher-public-service-prod06.ol.epicgames.com'
       name = 'Fortnite services' }   # i18n: keys
)

function ConvertTo-NetDiagConfig($Raw = $null) {
    $get = { param($n) if ($null -eq $Raw -or $Raw -is [string] -or $Raw -is [ValueType]) { return $null }; $p = $Raw.PSObject.Properties[$n]; if ($p) { $p.Value } else { $null } }
    $len = [string](& $get 'length'); if (-not $script:NetLengths.Contains($len)) { $len = 'normal' }
    $hist = New-Object Collections.Generic.List[object]
    foreach ($h in @(& $get 'history')) {
        if ($null -eq $h -or $h -is [string] -or $h -is [ValueType]) { continue }
        $num = { param($n, $max) $v = $h.PSObject.Properties[$n]; $d = 0.0; if ($v -and $v.Value -isnot [bool] -and [double]::TryParse([string]$v.Value, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d) -and -not [double]::IsNaN($d) -and -not [double]::IsInfinity($d)) { [Math]::Round([Math]::Max(0.0, [Math]::Min([double]$max, $d)), 1) } else { 0.0 } }
        $at = [string]$h.at; if ($at -notmatch '\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\z') { continue }
        $lv = [string]$h.level; if ($lv -notin 'good', 'warn', 'bad') { $lv = 'good' }
        $ca = [string]$h.cause; if ($ca -notin 'none', 'wifi', 'router', 'isp', 'dns', 'epic', 'offline') { $ca = 'none' }
        $hist.Add([pscustomobject]@{ at = $at; gw = (& $num 'gw' 5000); net = (& $num 'net' 5000); loss = (& $num 'loss' 100); jitter = (& $num 'jitter' 5000); level = $lv; cause = $ca })
        if ($hist.Count -ge $script:NetHistoryMax) { break }
    }
    $ep = & $get 'epic'
    [pscustomobject]@{ epic = $(if ($ep -is [bool]) { $ep } else { $false }); length = $len; history = @($hist.ToArray()) }
}
$script:NetCfgRef = $null
function Get-NetDiagConfig {
    $s = $script:Store.settings; $p = $s.PSObject.Properties['netDiag']
    if ($p -and $null -ne $p.Value -and [object]::ReferenceEquals($p.Value, $script:NetCfgRef)) { return $p.Value }
    $c = ConvertTo-NetDiagConfig $(if ($p) { $p.Value } else { $null })
    if ($p) { $s.netDiag = $c } else { $s | Add-Member -NotePropertyName netDiag -NotePropertyValue $c -Force }
    $script:NetCfgRef = $c
    return $c
}

# ---------- what this PC is connected with ----------
# { Wifi = $true / $false / $null (unknown), Gateway = ip or '', Adapter = name }  (injectable: tests replace $script:NetIO)
$script:NetIO = @{
    Adapters = { try { @([Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object { $_.OperationalStatus -eq 'Up' -and $_.NetworkInterfaceType -ne 'Loopback' -and $_.NetworkInterfaceType -ne 'Tunnel' } | ForEach-Object {
        $gw = @($_.GetIPProperties().GatewayAddresses | Where-Object { $_.Address.AddressFamily -eq 'InterNetwork' -and $_.Address.ToString() -ne '0.0.0.0' } | ForEach-Object { $_.Address.ToString() })
        [pscustomobject]@{ Name = $_.Name; Type = [string]$_.NetworkInterfaceType; Gateway = $(if ($gw.Count) { $gw[0] } else { '' }) } }) } catch { @() } }
}
function Get-NetContext {
    $a = @(& $script:NetIO.Adapters) | Where-Object { $_.Gateway } | Select-Object -First 1
    if (-not $a) { return [pscustomobject]@{ Wifi = $null; Gateway = ''; Adapter = '' } }
    [pscustomobject]@{ Wifi = ($a.Type -like '*Wireless*'); Gateway = [string]$a.Gateway; Adapter = [string]$a.Name }
}

function Get-NetTargets($Cfg, $Ctx) {
    $l = New-Object Collections.Generic.List[object]
    $mk = { param($id, $name, $host_, $kind) $t = New-Object NetTargetSpec; $t.Id = $id; $t.Name = $name; $t.Host = $host_; $t.Kind = $kind; $t }
    if ($Ctx.Gateway) { $l.Add((& $mk 'gw' (Tx 'Router') $Ctx.Gateway 'icmp')) }
    $l.Add((& $mk 'cf' 'Cloudflare (1.1.1.1)' '1.1.1.1' 'icmp'))   # i18n-ok
    $l.Add((& $mk 'gg' 'Google (8.8.8.8)' '8.8.8.8' 'icmp'))   # i18n-ok
    $l.Add((& $mk 'dns' (Tx 'DNS lookups') 'resolver' 'dns'))
    if ($Cfg.epic) { foreach ($e in $script:NetEpicHosts) { $l.Add((& $mk $e.id (Tx $e.name) $e.host 'tcp:443')) } }
    return , $l.ToArray()
}

# ---------- the verdict (pure) ----------
# $Stats: hashtable / list of { Id, Sent, Lost, Avg, Jitter, LossPct } by target id. Returns
# { Level good|warn|bad; Cause none|wifi|router|isp|dns|epic|offline; Headline; Lines[]; Tips[]; GwAvg; NetAvg; Loss; Jitter }
function Get-NetDiagnosis($Stats, $Ctx) {
    $by = @{}; foreach ($s in @($Stats)) { if ($s) { $by[[string]$s.Id] = $s } }
    $ok = { param($s) [bool]($s -and $s.Sent -gt 0 -and $s.Lost -lt $s.Sent) }
    $lossOf = { param($s) if ($s -and $s.Sent -gt 0) { 100.0 * $s.Lost / $s.Sent } else { 0.0 } }
    $gw = $by['gw']; $nets = @($by['cf'], $by['gg'] | Where-Object { $_ }); $dns = $by['dns']; $epic = @($by['epic1'], $by['epic2'] | Where-Object { $_ })
    $netUp = @($nets | Where-Object { & $ok $_ })
    $netAvg = if ($netUp.Count) { ($netUp | Measure-Object Avg -Average).Average } else { 0.0 }
    $netLoss = if ($nets.Count) { ($nets | ForEach-Object { & $lossOf $_ } | Measure-Object -Average).Average } else { 0.0 }
    $netJit = if ($netUp.Count) { ($netUp | Measure-Object Jitter -Average).Average } else { 0.0 }
    $gwAvg = if ($gw -and (& $ok $gw)) { [double]$gw.Avg } else { 0.0 }
    $gwLoss = & $lossOf $gw
    $r = [pscustomobject]@{ Level = 'good'; Cause = 'none'; Headline = ''; Lines = @(); Tips = @(); GwAvg = [Math]::Round($gwAvg, 1); NetAvg = [Math]::Round($netAvg, 1); Loss = [Math]::Round([Math]::Max($netLoss, $gwLoss), 1); Jitter = [Math]::Round($netJit, 1) }
    $lines = New-Object Collections.Generic.List[string]; $tips = New-Object Collections.Generic.List[string]
    $wifi = [bool]($Ctx -and $Ctx.Wifi -eq $true)

    if ($nets.Count -and -not $netUp.Count -and (-not $gw -or -not (& $ok $gw))) {
        $r.Level = 'bad'; $r.Cause = 'offline'; $r.Headline = (Tx 'No answer from the network.')
        $lines.Add((Tx 'Nothing answered, not even your router.'))
        $tips.Add((Tx 'Check that the cable or Wi-Fi is connected, then restart the router.'))
    }
    elseif ($gw -and ((& $lossOf $gw) -gt 5 -or ((& $ok $gw) -and ($gw.Avg -gt 25 -or $gw.Jitter -gt 15)))) {
        $r.Level = $(if ((& $lossOf $gw) -gt 15 -or $gw.Avg -gt 60) { 'bad' } else { 'warn' })
        if ($wifi) {
            $r.Cause = 'wifi'; $r.Headline = (Tx 'The problem is between your PC and your router: Wi-Fi.')
            $lines.Add((Tx 'Your router answers in {0} ms with {1} % lost. That should be about 2 ms.' ([Math]::Round($gw.Avg)) ([Math]::Round((& $lossOf $gw)))))
            $tips.Add((Tx 'Plug the PC in with a network cable if you can: it is the biggest fix.'))
            $tips.Add((Tx 'Otherwise use the 5 GHz Wi-Fi band and sit closer to the router.'))
        } else {
            $r.Cause = 'router'; $r.Headline = (Tx 'The problem is between your PC and your router.')
            $lines.Add((Tx 'Your router answers in {0} ms with {1} % lost. That should be about 1 ms.' ([Math]::Round($gw.Avg)) ([Math]::Round((& $lossOf $gw)))))
            $tips.Add((Tx 'Try another cable or another port on the router.'))
            $tips.Add((Tx 'Restart the router. If it stays bad, the router or the cable is faulty.'))
        }
    }
    elseif ($netUp.Count -and ($netLoss -gt 3 -or $netAvg -gt 80 -or $netJit -gt 20)) {
        $r.Level = $(if ($netLoss -gt 10 -or $netAvg -gt 150) { 'bad' } else { 'warn' }); $r.Cause = 'isp'
        $r.Headline = (Tx 'Your router is fine, the problem is outside your home: your internet provider.')
        $lines.Add((Tx 'Internet answers in {0} ms with {1} % lost and a jitter of {2} ms.' ([Math]::Round($netAvg)) ([Math]::Round($netLoss)) ([Math]::Round($netJit))))
        if ($gw -and (& $ok $gw)) { $lines.Add((Tx 'Your router itself is fine ({0} ms).' ([Math]::Round($gw.Avg)))) }
        $tips.Add((Tx 'Restart the router and the modem, then check again.'))
        $tips.Add((Tx 'If it keeps happening at the same hours, call your provider: the line is congested.'))
    }
    elseif ($dns -and ((-not (& $ok $dns)) -or $dns.Avg -gt 150)) {
        $r.Level = 'warn'; $r.Cause = 'dns'; $r.Headline = (Tx 'Your connection is fine, but your DNS is slow.')
        $lines.Add($(if (& $ok $dns) { Tx 'Looking up a name takes {0} ms (it should be under 60 ms).' ([Math]::Round($dns.Avg)) } else { Tx 'Names are not looked up at all.' }))
        $lines.Add((Tx 'DNS only affects how fast a game or website is found, not the ping during play.'))
        $tips.Add((Tx 'Use a fast DNS: Optimization > Fast DNS can switch it while you play.'))
    }
    elseif ($epic.Count -and @($epic | Where-Object { -not (& $ok $_) }).Count -eq $epic.Count) {
        $r.Level = 'warn'; $r.Cause = 'epic'; $r.Headline = (Tx 'Your internet is fine, but Epic did not answer.')
        $lines.Add((Tx 'The internet answers well, so this is not your network.'))
        $tips.Add((Tx 'Check the Epic status page, and try again in a few minutes.'))
    }
    elseif ($epic.Count -and (@($epic | Where-Object { (& $ok $_) -and $_.Avg -gt 150 }).Count -gt 0)) {
        $r.Level = 'warn'; $r.Cause = 'epic'; $r.Headline = (Tx 'Your internet is fine, but Epic is slow to answer.')
        $lines.Add((Tx 'The internet answers well, so the delay is on the way to Epic or on their side.'))
        $tips.Add((Tx 'Nothing to fix at home. Try another time of day.'))
    }
    else {
        $r.Headline = (Tx 'Your connection looks healthy.')
        if ($netUp.Count) { $lines.Add((Tx 'Internet answers in {0} ms, {1} % lost, jitter {2} ms.' ([Math]::Round($netAvg)) ([Math]::Round($netLoss)) ([Math]::Round($netJit)))) }
        if ($gw -and (& $ok $gw)) { $lines.Add((Tx 'Your router answers in {0} ms.' ([Math]::Round($gw.Avg)))) }
        if (-not $gw) { $lines.Add((Tx 'No router found: you may be on a hotspot or a virtual network.')) }
    }
    $r.Lines = $lines.ToArray(); $r.Tips = $tips.ToArray()
    return $r
}

function ConvertTo-NetStatRecord($S) { [pscustomobject]@{ Id = [string]$S.Id; Name = [string]$S.Name; Sent = [int]$S.Sent; Lost = [int]$S.Lost; Avg = [double]$S.Avg; Min = [double]$S.Min; Max = [double]$S.Max; Jitter = [double]$S.Jitter; LossPct = [double]$S.LossPct } }

# History: one line per finished check, newest last, 40 kept.
function Add-NetHistory($Cfg, $Diag) {
    $h = @($Cfg.history) + [pscustomobject]@{ at = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss'); gw = $Diag.GwAvg; net = $Diag.NetAvg; loss = $Diag.Loss; jitter = $Diag.Jitter; level = $Diag.Level; cause = $Diag.Cause }
    if ($h.Count -gt $script:NetHistoryMax) { $h = @($h | Select-Object -Last $script:NetHistoryMax) }
    $Cfg.history = @($h)
}
function Get-NetCauseName([string]$C) { switch ($C) { 'wifi' { 'Wi-Fi' } 'router' { Tx 'Router' } 'isp' { Tx 'Provider' } 'dns' { 'DNS' } 'epic' { 'Epic' } 'offline' { Tx 'No network' } default { Tx 'Fine' -C cause } } }

# ---------- one check (service; the page owns the timer that reads it) ----------
$script:NetRunState = @{ Run = $null; Pinger = $null }
function Start-NetCheck {
    $c = Get-NetDiagConfig; $ctx = Get-NetContext
    $targets = Get-NetTargets $c $ctx
    $p = if ($script:NetRunState.Pinger) { $script:NetRunState.Pinger } else { New-Object RealNetPinger }
    $run = [NetRun]::new([NetTargetSpec[]]@($targets), $p, [int]$script:NetLengths[$c.length], 250, 1500)
    $script:NetRunState.Run = $run; $run.Start()
    return [pscustomobject]@{ Run = $run; Context = $ctx; Targets = $targets }
}
function Stop-NetCheck { $r = $script:NetRunState.Run; if ($r) { try { $r.Cancel(); [void]$r.Wait(2500) } catch { } }; $script:NetRunState.Run = $null }
function Test-NetCheckRunning { $r = $script:NetRunState.Run; [bool]($r -and -not $r.Done -and -not $r.Cancelled) }
function Get-NetCheckResult($Ctx) {
    $r = $script:NetRunState.Run; if (-not $r) { return $null }
    $stats = @($r.Snapshot() | ForEach-Object { ConvertTo-NetStatRecord $_ })
    return (Get-NetDiagnosis $stats $Ctx)
}
