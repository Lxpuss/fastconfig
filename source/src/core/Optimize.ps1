# PC boost (apps to close, DNS) and Stats (alerts, history); generic: follows the active game, see Get-PerfTarget in Performance.ps1.
# UI: src\app\OptimizePage.ps1 (apps + DNS inside the PC boost panel, Alerts and History tabs of the Stats page).
#   a) background apps  closed when you start playing (a preset is active or the game starts), reopened afterwards
#   b) fast DNS         DNS of the active network adapter while a preset is active, restored after (needs admin rights)
#   c) alerts           short text over the game when ping / packet loss / CPU / GPU load stay above a threshold
#   d) session history  one line per game session (average FPS, 1% low, ping, max CPU / GPU, length), last 50 kept
# Network "game traffic priority" is not offered: Windows QoS policies need admin rights and home routers ignore the
# DSCP marks anyway. Temperature alerts are not offered: Windows gives no CPU / GPU temperature without admin rights
# or vendor drivers.
#
# Everything that touches the system goes through $script:OptIO (scriptblocks): the tests replace them, and nothing
# acts when $script:Headless is set (-Shots, click harness). Two small files in the data folder, never data.json:
#   optimize.json   what to put back (DNS snapshot, apps closed for this session), written BEFORE acting
#   sessions.json   the last 50 sessions

$script:OptSessionMax = 50
$script:OptKillMax = 20
$script:OptCloseWaitSec = 8
$script:OptState = $null
$script:OptPlaying = $null
$script:OptRec = $null
$script:OptAlertState = @{}
$script:OptKillReport = ''
$script:OptAlertsChecked = $false

$script:OptSystemProcs = '^(?i)(system|idle|registry|secure system|memory compression|smss|csrss|wininit|winlogon|services|lsass|lsaiso|svchost|dwm|explorer|fontdrvhost|sihost|ctfmon|taskhostw|runtimebroker|shellexperiencehost|startmenuexperiencehost|searchhost|searchapp|searchindexer|textinputhost|applicationframehost|lockapp|securityhealthservice|securityhealthsystray|msmpeng|nissrv|mpdefendercoreservice|smartscreen|audiodg|conhost|dllhost|spoolsv|wudfhost|userinit|consent|taskmgr|systemsettings|powershell|pwsh|powershell_ise|windowsterminal|openconsole|cmd|fastconfig|tryhardswitch)$'
$script:OptAntiCheatProcs = '^(?i)(easyanticheat.*|eac.*|beservice.*|battleye.*|bedaisy|vgc|vgk|vgtray|faceit.*|eaanticheat.*|.*anticheat.*|xigncode.*|gameguard.*|npggnt.*|ricochet.*)$'
$script:OptLauncherProcs = '^(?i)(epicgameslauncher|epicwebhelper|epiconlineservices.*|steam|steamwebhelper|steamservice|battle\.net|eadesktop|eabackgroundservice|origin|riotclient.*|ubisoftconnect|upc|uplaywebcore|galaxyclient|goggalaxy|gamingservices.*)$'
$script:OptDnsChoices = [ordered]@{ auto = @(); cloudflare = @('1.1.1.1', '1.0.0.1'); google = @('8.8.8.8', '8.8.4.4'); quad9 = @('9.9.9.9', '149.112.112.112') }
$script:OptDnsNames = @{ auto = 'Automatic'; cloudflare = 'Cloudflare'; google = 'Google'; quad9 = 'Quad9' }   # i18n-ok ('Automatic' is translated where drawn)
$script:OptAlertDefaults = [ordered]@{
    ping = @{ on = $true; max = 100; min = 30; top = 400 }
    loss = @{ on = $true; max = 5; min = 1; top = 50 }
    cpu  = @{ on = $true; max = 95; min = 50; top = 100 }
    gpu  = @{ on = $true; max = 98; min = 50; top = 100 }
}

# Test sandbox: a test run (TRYHARD_DATA set, no TRYHARD_REAL_DISPLAY=1) can never touch a real process, DNS or the network adapter.
function Test-OptSandboxed { [bool]($env:TRYHARD_DATA -and $env:TRYHARD_REAL_DISPLAY -ne '1') }

$script:OptIO = @{
    Now         = { Get-Date }
    IsAdmin     = { Test-IsAdmin }
    Processes   = { if (Test-OptSandboxed) { return @() }; @(Get-Process -ErrorAction SilentlyContinue | ForEach-Object { [pscustomobject]@{ Id = $_.Id; Name = $_.ProcessName; Window = ($_.MainWindowHandle -ne [IntPtr]::Zero); Title = [string]$_.MainWindowTitle } }) }
    CommandLine = { param([int]$Id) $c = Get-CimInstance Win32_Process -Filter "ProcessId = $Id" -ErrorAction Stop; [pscustomobject]@{ Path = [string]$c.ExecutablePath; Line = [string]$c.CommandLine } }
    CloseWindow = { param([int]$Id, [string]$Name) if (Test-OptSandboxed) { Write-Log INFO "Sandbox: CloseWindow $Name refused"; return $false }; $p = Get-Process -Id $Id -ErrorAction Stop; if ($p.ProcessName -ieq $Name) { [bool]$p.CloseMainWindow() } else { $false } }
    Kill        = { param([int]$Id, [string]$Name) if (Test-OptSandboxed) { Write-Log INFO "Sandbox: Kill $Name refused"; return }; $p = Get-Process -Id $Id -ErrorAction Stop; if ($p.ProcessName -ieq $Name) { $p.Kill() } }
    Alive       = { param([int]$Id, [string]$Name) $p = Get-Process -Id $Id -ErrorAction SilentlyContinue; [bool]($p -and $p.ProcessName -ieq $Name) }
    Start       = { param([string]$Path, [string]$ArgLine) if (Test-OptSandboxed) { Write-Log INFO "Sandbox: Start $Path refused"; return }; $a = @{ FilePath = $Path; WorkingDirectory = (Split-Path $Path) }; if ($ArgLine) { $a.ArgumentList = $ArgLine }; Start-Process @a }
    ActiveAdapter = {
        $r = @(Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop | Sort-Object { [int]$_.RouteMetric + [int]$_.InterfaceMetric }) | Select-Object -First 1
        if (-not $r) { return $null }
        $a = Get-NetAdapter -InterfaceIndex $r.InterfaceIndex -ErrorAction Stop
        [pscustomobject]@{ Index = [int]$a.ifIndex; Guid = [string]$a.InterfaceGuid; Name = [string]$a.Name } }
    AdapterIndex = { param([string]$Guid) $a = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { [string]$_.InterfaceGuid -eq $Guid }) | Select-Object -First 1; if ($a) { [int]$a.ifIndex } else { $null } }
    DnsGet      = { param([int]$Index) @((Get-DnsClientServerAddress -InterfaceIndex $Index -AddressFamily IPv4 -ErrorAction Stop).ServerAddresses) }
    DnsStatic   = { param([string]$Guid) $v = (Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$Guid" -Name NameServer -ErrorAction SilentlyContinue).NameServer; @(([string]$v) -split '[,\s]+' | Where-Object { $_ }) }
    DnsSet      = { param([int]$Index, [string[]]$Servers) if (Test-OptSandboxed) { Write-Log INFO "Sandbox: DnsSet refused"; return $true }; Set-DnsClientServerAddress -InterfaceIndex $Index -ServerAddresses $Servers -ErrorAction Stop; try { Clear-DnsClientCache -ErrorAction SilentlyContinue } catch { }; $true }
    DnsReset    = { param([int]$Index) if (Test-OptSandboxed) { Write-Log INFO "Sandbox: DnsReset refused"; return $true }; Set-DnsClientServerAddress -InterfaceIndex $Index -ResetServerAddresses -ErrorAction Stop; try { Clear-DnsClientCache -ErrorAction SilentlyContinue } catch { }; $true }
}

function Get-OptFile([string]$Name) { Join-Path $script:App.DataDir $Name }
function Get-OptSetting([string]$Name) { $s = $script:Store.settings; if ($s -and $s.PSObject.Properties[$Name]) { return $s.$Name }; return $null }
function Test-OptStrict([string]$Name) { ConvertTo-StrictBool (Get-OptSetting $Name) }
function Get-OptNow { try { return [datetime](& $script:OptIO.Now) } catch { return Get-Date } }
function Test-OptIP([string]$Ip) { $a = $null; return ([string]$Ip -match '^\d{1,3}(\.\d{1,3}){3}$' -and [Net.IPAddress]::TryParse($Ip, [ref]$a)) }

# ---------- State file (optimize.json): tolerant read, atomic write ----------
function New-OptState { [pscustomobject]@{ dns = $null; apps = @() } }
function ConvertTo-OptApp($O) {
    $n = ConvertTo-PerfProcName ([string](Get-StatsProp $O 'name'))
    if (-not $n) { return $null }
    $path = [string](Get-StatsProp $O 'path'); $line = [string](Get-StatsProp $O 'args'); $st = [string](Get-StatsProp $O 'state')
    if ($path.Length -gt 400 -or $path -match '[\r\n"]') { $path = '' }
    if ($line.Length -gt 2000 -or $line -match '[\r\n]') { $line = '' }
    $ids = @(@(Get-StatsProp $O 'ids') | ForEach-Object { Get-StatsInt $_ 0 2147483647 0 } | Where-Object { $_ -gt 0 } | Select-Object -First 64)
    $until = [long](Get-StatsInt (Get-StatsProp $O 'until') 0 2147483647 0)
    $at = 0.0; [void][double]::TryParse([string](Get-StatsProp $O 'at'), [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$at)
    [pscustomobject][ordered]@{
        name = $n; path = $path; args = $line; ids = $ids
        state = $(if ($st -in @('closing', 'closed', 'open', 'denied', 'gone')) { $st } else { 'open' })
        at = $at; until = $until
    }
}
function Read-OptState {
    $f = Get-OptFile 'optimize.json'
    $st = New-OptState
    try {
        if ((Test-Path -LiteralPath $f) -and (Get-Item -LiteralPath $f).Length -lt 262144) {
            $o = [IO.File]::ReadAllText($f) | ConvertFrom-Json
            $d = Get-StatsProp $o 'dns'
            if ($d -and $d -isnot [string] -and $d -isnot [ValueType]) {
                $g = [string](Get-StatsProp $d 'guid')
                if ($g -match '^\{[0-9A-Fa-f\-]{36}\}$') {
                    $st.dns = [pscustomobject][ordered]@{
                        guid = $g; name = ([string](Get-StatsProp $d 'name')) -replace '[\r\n]', ''
                        static = @(@(Get-StatsProp $d 'static') | Where-Object { Test-OptIP ([string]$_) } | ForEach-Object { [string]$_ } | Select-Object -First 4)
                        applied = @(@(Get-StatsProp $d 'applied') | Where-Object { Test-OptIP ([string]$_) } | ForEach-Object { [string]$_ } | Select-Object -First 4)
                    }
                }
            }
            $st.apps = @(@(Get-StatsProp $o 'apps') | ForEach-Object { ConvertTo-OptApp $_ } | Where-Object { $_ } | Select-Object -First $script:OptKillMax)
        }
    } catch { Write-Log WARN "optimize.json unreadable, ignored: $($_.Exception.Message)" }
    return $st
}
function Get-OptState { if ($null -eq $script:OptState) { $script:OptState = Read-OptState }; return $script:OptState }
function Save-OptState {
    $f = Get-OptFile 'optimize.json'
    $st = Get-OptState
    try {
        if ($null -eq $st.dns -and @($st.apps).Count -eq 0) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue; return }
        $json = ConvertTo-Json -InputObject $st -Depth 5 -Compress
        [IO.File]::WriteAllText("$f.tmp", $json, (New-Object Text.UTF8Encoding $false))
        Move-Item -LiteralPath "$f.tmp" -Destination $f -Force
    } catch { Write-Log ERROR "optimize.json not saved: $($_.Exception.Message)" }
}

# ---------- a) Background apps ----------
# 'system' | 'game' | 'anticheat' | 'launcher' | '' (free to close). Launchers can be added by name, never from the list.
function Get-OptProtection([string]$Name) {
    $n = ConvertTo-PerfProcName $Name
    if (-not $n) { return 'system' }
    if ($n -match $script:OptSystemProcs) { return 'system' }
    $game = @([string]$script:App.FortniteProc, 'FortniteLauncher', (Get-PerfTargetProc))
    if (@($game | Where-Object { $_ -and $_ -ieq $n }).Count -or $n -match '^(?i)Fortnite') { return 'game' }
    if ($n -match $script:OptAntiCheatProcs) { return 'anticheat' }
    if ($n -match $script:OptLauncherProcs) { return 'launcher' }
    return ''
}
function Test-OptNeverClose([string]$Name) { (Get-OptProtection $Name) -in @('system', 'game', 'anticheat') }

function Get-OptKillList {
    $seen = @{}
    $out = New-Object Collections.Generic.List[string]
    foreach ($x in @(Get-OptSetting 'optKillApps')) {
        $n = ConvertTo-PerfProcName ([string]$x)
        if (-not $n -or $seen.ContainsKey($n.ToLower()) -or (Test-OptNeverClose $n)) { continue }
        $seen[$n.ToLower()] = $true; $out.Add($n)
        if ($out.Count -ge $script:OptKillMax) { break }
    }
    return $out.ToArray()
}
function Add-OptKillApp([string]$Name) {
    $n = ConvertTo-PerfProcName $Name
    if (-not $n) { return [pscustomobject]@{ Ok = $false; Message = (Tx 'Not a process name') } }
    switch (Get-OptProtection $n) {
        'system' { return [pscustomobject]@{ Ok = $false; Message = (Tx '{0} is part of Windows or FastConfig: never closed' $n) } }
        'game' { return [pscustomobject]@{ Ok = $false; Message = (Tx '{0} is the game: never closed' $n) } }
        'anticheat' { return [pscustomobject]@{ Ok = $false; Message = (Tx '{0} is anti-cheat software: never closed' $n) } }
    }
    $list = @(Get-OptKillList)
    if (@($list | Where-Object { $_ -ieq $n }).Count) { return [pscustomobject]@{ Ok = $false; Message = (Tx '{0} is already in the list' $n) } }
    if ($list.Count -ge $script:OptKillMax) { return [pscustomobject]@{ Ok = $false; Message = (Tx '{0} apps at most' $script:OptKillMax) } }
    Set-PerfSettingValue 'optKillApps' @($list + $n)
    Save-Store
    return [pscustomobject]@{ Ok = $true; Message = (Tx '{0} added' $n) }
}
function Remove-OptKillApp([string]$Name) {
    $list = @(Get-OptKillList)
    Set-PerfSettingValue 'optKillApps' @($list | Where-Object { $_ -ine $Name })
    Save-Store
    return ($list.Count -ne @(Get-OptKillList).Count)
}

# Running apps with a window that can be added (protected ones and launchers left out). Rows: Exe, Name.
function Get-OptKillCandidates {
    $rows = @{}
    $chosen = @(Get-OptKillList)
    foreach ($p in @(try { & $script:OptIO.Processes } catch { @() })) {
        if (-not $p.Window -or $p.Id -eq $PID) { continue }
        $n = ConvertTo-PerfProcName ([string]$p.Name)
        if (-not $n -or $rows.ContainsKey($n.ToLower()) -or (Get-OptProtection $n) -or @($chosen | Where-Object { $_ -ieq $n }).Count) { continue }
        $t = ([string]$p.Title).Trim()
        $rows[$n.ToLower()] = [pscustomobject]@{ Exe = $n; Name = $(if ($t) { $t } else { $n }) }
    }
    @($rows.Values | Sort-Object Name)
}

# "C:\x\app.exe" --flag  ->  path + "--flag". The path always comes from the process itself (Win32_Process).
function Split-OptCommandLine([string]$Line, [string]$Path) {
    $l = ([string]$Line).Trim()
    $rest = ''
    if ($l.StartsWith('"')) { $e = $l.IndexOf('"', 1); $rest = if ($e -gt 0) { $l.Substring($e + 1) } else { '' } }
    elseif ($Path -and $l.StartsWith($Path, [StringComparison]::OrdinalIgnoreCase)) { $rest = $l.Substring($Path.Length) }
    else { $i = $l.IndexOf(' '); $rest = if ($i -gt 0) { $l.Substring($i + 1) } else { '' } }
    $rest = $rest.Trim()
    if ($rest.Length -gt 2000 -or $rest -match '[\r\n]') { $rest = '' }
    return $rest
}
function Test-OptReopenPath([string]$Path) {
    if (-not $Path -or $Path.Length -gt 400 -or $Path -notmatch '(?i)^[a-z]:\\.+\.exe$' -or $Path -match '"') { return $false }
    return (Test-Path -LiteralPath $Path -PathType Leaf)
}

# Play session starts: ask each chosen app to close (its main window, like clicking X). Remembered first, then asked.
# Each app is handled once per session (never in a loop); the result is checked by Step-OptKill on the next ticks.
function Start-OptKill {
    $r = New-PerfResult
    if (-not (Test-OptStrict 'optKill')) { return $r }
    $st = Get-OptState
    $now = Get-OptNow
    $procs = @(try { & $script:OptIO.Processes } catch { @() })
    foreach ($n in @(Get-OptKillList)) {
        if (Test-OptNeverClose $n) { continue }
        if (@($st.apps | Where-Object { $_.name -ieq $n }).Count) { continue }
        $mine = @($procs | Where-Object { [string]$_.Name -ieq $n -and $_.Id -ne $PID })
        if ($mine.Count -eq 0) { continue }                                   # not running: nothing to close, nothing to reopen
        $main = @($mine | Where-Object { $_.Window }) + $mine | Select-Object -First 1
        $path = ''; $line = ''
        try { $c = & $script:OptIO.CommandLine $main.Id; if ($c) { $path = [string]$c.Path; $line = Split-OptCommandLine ([string]$c.Line) $path } } catch { }
        $e = ConvertTo-OptApp ([pscustomobject]@{ name = $n; path = $path; args = $line; ids = @($mine | ForEach-Object { $_.Id }); state = 'closing'; at = (Get-Date $now).ToOADate(); until = 0 })
        $e.until = [long]($now.AddSeconds($script:OptCloseWaitSec) - [datetime]'2000-01-01').TotalSeconds
        $st.apps = @($st.apps) + $e
        Save-OptState
        $asked = 0
        foreach ($p in @($mine | Where-Object { $_.Window })) { try { if (& $script:OptIO.CloseWindow $p.Id $n) { $asked++ } } catch { } }
        $r.Changed = $true
        Write-Log INFO "Background app $n asked to close ($asked window(s), $($mine.Count) process(es))"
    }
    return $r
}

# Every tick: apps that closed, apps still open after the wait (force-closed only if 'Force close' is ticked).
function Step-OptKill([switch]$Final) {
    $st = Get-OptState
    $now = Get-OptNow
    $nowSec = [long]($now - [datetime]'2000-01-01').TotalSeconds
    $force = Test-OptStrict 'optKillForce'
    $changed = $false
    foreach ($e in @($st.apps | Where-Object { $_.state -eq 'closing' })) {
        $alive = @($e.ids | Where-Object { try { [bool](& $script:OptIO.Alive $_ $e.name) } catch { $false } })
        if ($alive.Count -eq 0) { $e.state = 'closed'; $changed = $true; continue }
        if ($Final -or $nowSec -lt $e.until) { if ($Final) { $e.state = 'open'; $changed = $true }; continue }
        if (-not $force -or (Test-OptNeverClose $e.name)) { $e.state = 'open'; $changed = $true; Write-Log INFO "Background app $($e.name) did not close"; continue }
        $denied = $false
        foreach ($id in $alive) {
            try { & $script:OptIO.Kill $id $e.name } catch { $denied = $true; Write-Log WARN "Background app $($e.name) ($id) not closed: $($_.Exception.Message)" }
        }
        $e.state = if ($denied) { 'denied' } else { 'closed' }
        $changed = $true
    }
    if ($changed) { Save-OptState; $script:OptKillReport = Format-OptKillReport $st.apps }
}

function Format-OptKillReport($Apps) {
    $parts = @()
    $c = @($Apps | Where-Object { $_.state -eq 'closed' } | ForEach-Object { $_.name })
    $o = @($Apps | Where-Object { $_.state -in @('open', 'denied') } | ForEach-Object { $_.name })
    if ($c.Count) { $parts += (Tx 'Closed: {0}' ($c -join ', ')) }
    if ($o.Count) { $parts += (Tx 'Still open: {0}' ($o -join ', ')) }
    return ($parts -join '  ·  ')
}

# Play session over: reopen what was closed (only if it was running before, only from its own path), then forget.
function Stop-OptKill {
    $r = New-PerfResult
    $st = Get-OptState
    if (@($st.apps).Count -eq 0) { return $r }
    Step-OptKill -Final
    $reopen = ConvertTo-StrictBool $(if ($null -eq (Get-OptSetting 'optReopen')) { $true } else { Get-OptSetting 'optReopen' })
    $running = @(try { & $script:OptIO.Processes } catch { @() }) | ForEach-Object { [string]$_.Name }
    $done = @()
    $now = Get-OptNow
    foreach ($e in @($st.apps)) {
        if (-not $reopen -or $e.state -ne 'closed') { continue }
        $age = 0; try { $age = ($now - [datetime]::FromOADate([double]$e.at)).TotalHours } catch { }
        if ($age -gt 12) { continue }                                              # left over from long ago: not reopened out of the blue
        if (@($running | Where-Object { $_ -ieq $e.name }).Count) { continue }     # already back (opened by hand)
        if (-not (Test-OptReopenPath $e.path)) { Write-Log WARN "Background app $($e.name) not reopened: no usable path"; continue }
        try { & $script:OptIO.Start $e.path $e.args; $done += $e.name } catch { Write-Log WARN "Background app $($e.name) not reopened: $($_.Exception.Message)" }
    }
    if ($done.Count) { $r.Changed = $true; $r.Messages.Add((Tx 'reopened {0}' ($done -join ', '))); $script:OptKillReport = (Tx 'Reopened: {0}' ($done -join ', ')) }
    $st.apps = @()
    Save-OptState
    return $r
}

# ---------- b) Fast DNS ----------
function Get-OptDnsChoice { $c = [string](Get-OptSetting 'optDns'); if ($script:OptDnsChoices.Contains($c.ToLower())) { return $c.ToLower() }; return 'auto' }
function Test-OptDnsSnapshot { [bool]($null -ne (Get-OptState).dns) }
function Test-OptAdmin { try { return [bool](& $script:OptIO.IsAdmin) } catch { return $false } }
function Test-OptSameList($A, $B) { (@($A) -join ',') -eq (@($B) -join ',') }

function Enable-OptDns {
    $r = New-PerfResult
    $choice = Get-OptDnsChoice
    if ($choice -eq 'auto') { return (Restore-OptDns) }
    $servers = @($script:OptDnsChoices[$choice])
    if (-not (Test-OptAdmin)) { $r.Messages.Add((Tx 'DNS not changed: needs FastConfig started as administrator')); return $r }
    $st = Get-OptState
    $ad = $null; try { $ad = & $script:OptIO.ActiveAdapter } catch { }
    if (-not $ad -or [string]$ad.Guid -notmatch '^\{[0-9A-Fa-f\-]{36}\}$') { $r.Messages.Add((Tx 'no active network adapter: DNS left as is')); return $r }
    if ($st.dns -and $st.dns.guid -ne $ad.Guid) { $x = Restore-OptDns; foreach ($m in $x.Messages) { $r.Messages.Add($m) } }
    if (-not $st.dns) {
        $static = @(try { @(& $script:OptIO.DnsStatic $ad.Guid) } catch { @() }) | Where-Object { Test-OptIP ([string]$_) } | Select-Object -First 4
        $st.dns = [pscustomobject][ordered]@{ guid = [string]$ad.Guid; name = ([string]$ad.Name) -replace '[\r\n]', ''; static = @($static); applied = @($servers) }
        Save-OptState                                               # remember first, then change
    }
    $ok = $false
    try { $ok = [bool](& $script:OptIO.DnsSet ([int]$ad.Index) ([string[]]$servers)) } catch { Write-Log WARN "DNS: $($_.Exception.Message)" }
    if ($ok) { $st.dns.applied = @($servers); Save-OptState; $r.Changed = $true; $r.Messages.Add((Tx 'DNS: {0} on {1}' $script:OptDnsNames[$choice] $st.dns.name)) }
    else { $st.dns = $null; Save-OptState; $r.Ok = $false; $r.Messages.Add((Tx 'DNS could not be changed')) }
    return $r
}

function Restore-OptDns {
    $r = New-PerfResult
    $st = Get-OptState
    $d = $st.dns
    if (-not $d) { return $r }
    if (-not (Test-OptAdmin)) { $r.Ok = $false; $r.Messages.Add((Tx 'DNS not restored yet: needs FastConfig started as administrator')); return $r }
    $idx = $null; try { $idx = & $script:OptIO.AdapterIndex $d.guid } catch { }
    if ($null -eq $idx) { $st.dns = $null; Save-OptState; $r.Messages.Add((Tx 'network adapter gone: DNS nothing to restore')); return $r }
    $cur = @(try { @(& $script:OptIO.DnsGet ([int]$idx)) } catch { @() })
    if (@($d.applied).Count -and -not (Test-OptSameList $cur $d.applied)) { $st.dns = $null; Save-OptState; $r.Messages.Add((Tx 'DNS changed meanwhile: left as is')); return $r }
    $ok = $false
    try {
        $ok = if (@($d.static).Count) { [bool](& $script:OptIO.DnsSet ([int]$idx) ([string[]]@($d.static))) } else { [bool](& $script:OptIO.DnsReset ([int]$idx)) }
    } catch { Write-Log WARN "DNS restore: $($_.Exception.Message)" }
    if ($ok) { $st.dns = $null; Save-OptState; $r.Changed = $true; $r.Messages.Add((Tx 'DNS restored')) }
    else { $r.Ok = $false; $r.Messages.Add((Tx 'DNS not restored (will retry)')) }
    return $r
}

# In line with the setting: the chosen DNS while Tryhard mode is on, the original one otherwise.
function Sync-OptDns {
    $on = [bool](Test-PcBoostSession)
    $choice = Get-OptDnsChoice
    $d = (Get-OptState).dns
    if ($script:Headless) { return (New-PerfResult) }
    if ($on -and $choice -ne 'auto') {
        if (-not $d -or -not (Test-OptSameList $d.applied $script:OptDnsChoices[$choice])) { return (Enable-OptDns) }
        return (New-PerfResult)
    }
    if ($d) { return (Restore-OptDns) }
    return (New-PerfResult)
}

function Get-OptDnsState {
    $d = (Get-OptState).dns
    [pscustomobject]@{ Admin = (Test-OptAdmin); Choice = (Get-OptDnsChoice); Active = [bool]$d; Adapter = $(if ($d) { $d.name } else { '' }) }
}

# ---------- c) Alerts ----------
function New-OptAlertConfig($O = $null) {
    $c = [ordered]@{ on = Get-StatsBool (Get-StatsProp $O 'on') $false }
    foreach ($k in $script:OptAlertDefaults.Keys) {
        $d = $script:OptAlertDefaults[$k]; $src = Get-StatsProp $O $k
        $c[$k] = [pscustomobject][ordered]@{ on = Get-StatsBool (Get-StatsProp $src 'on') $d.on; max = Get-StatsInt (Get-StatsProp $src 'max') $d.min $d.top $d.max }
    }
    return [pscustomobject]$c
}
function Get-OptAlertConfig {
    $cur = Get-StatsProp $script:Store.settings 'optAlerts'
    if (-not $script:OptAlertsChecked -or $null -eq $cur -or $cur -isnot [pscustomobject] -or -not $cur.PSObject.Properties['ping']) {
        $cur = New-OptAlertConfig $cur
        Set-PerfSettingValue 'optAlerts' $cur
        $script:OptAlertsChecked = $true
    }
    return $cur
}
function Set-OptAlertField([string]$Key, [string]$Field, $Value) {
    $c = Get-OptAlertConfig
    if ($Key -eq 'on') { $c.on = [bool]$Value }
    elseif ($script:OptAlertDefaults.Contains($Key) -and $Field -in @('on', 'max')) { $c.$Key.$Field = $Value }
    else { return }
    Set-PerfSettingValue 'optAlerts' (New-OptAlertConfig $c)
    Save-Store
}

# One sample -> alerts to show. Fires when a value stays above its threshold for 2 samples in a row, at most once per
# 30 s per metric, and only again after it went back under 90 % of the threshold (no spam while it hovers around it).
function Step-OptAlertEval($Values, $Cfg, [datetime]$Now) {
    $fired = New-Object Collections.Generic.List[object]
    if (-not $Cfg.on) { return $fired.ToArray() }
    foreach ($k in $script:OptAlertDefaults.Keys) {
        $m = $Cfg.$k
        if (-not $script:OptAlertState.ContainsKey($k)) { $script:OptAlertState[$k] = [pscustomobject]@{ Over = $false; N = 0; Last = [datetime]::MinValue } }
        $s = $script:OptAlertState[$k]
        $v = $Values[$k]
        if (-not $m.on -or $null -eq $v) { $s.N = 0; continue }
        $v = [double]$v
        if ($v -gt $m.max) {
            $s.N++
            if (-not $s.Over -and $s.N -ge 2 -and ($Now - $s.Last).TotalSeconds -ge 30) {
                $s.Over = $true; $s.Last = $Now
                $fired.Add([pscustomobject]@{ Key = $k; Value = $v })
            }
        } elseif ($v -le 0.9 * $m.max) { $s.Over = $false; $s.N = 0 }
        else { $s.N = 0 }
    }
    return $fired.ToArray()
}
function Format-OptAlert($A) {
    $v = [Math]::Round([double]$A.Value)
    switch ($A.Key) {
        'ping' { [pscustomobject]@{ L = (Tx 'Ping'); V = "$v"; U = ' ms' } }
        'loss' { [pscustomobject]@{ L = (Tx 'Loss'); V = "$v"; U = '%' } }
        'cpu' { [pscustomobject]@{ L = 'CPU'; V = "$v"; U = '%' } }
        default { [pscustomobject]@{ L = 'GPU'; V = "$v"; U = '%' } }
    }
}
function Test-OptAlertsNet { $c = Get-OptAlertConfig; return [bool]($c.on -and ($c.ping.on -or $c.loss.on)) }

function Step-OptAlerts($S = $null, $Net = $null) {
    $c = Get-OptAlertConfig
    if (-not $c.on) { return @() }
    if ($null -eq $S) { $S = Get-PerfSample }
    if ($null -eq $Net -and ($c.ping.on -or $c.loss.on)) { $Net = Get-NetSample (Get-StatsConfig).host }
    $vals = @{ cpu = $S.Cpu; gpu = $S.Gpu; ping = $(if ($Net) { $Net.Ping }); loss = $(if ($Net) { $Net.Loss }) }
    $f = @(Step-OptAlertEval $vals $c (Get-OptNow))
    if ($f.Count) {
        $rows = @($f | ForEach-Object { Format-OptAlert $_ })
        Write-Log INFO "Alert: $(($rows | ForEach-Object { "$($_.L) $($_.V)$($_.U)" }) -join ', ')"
        if (Get-Command Show-OptAlertWindow -ErrorAction SilentlyContinue) { try { Show-OptAlertWindow $rows } catch { } }
    }
    return $f
}

# ---------- d) Session history (sessions.json, last 50) ----------
function Get-OptNum($V, [double]$Min, [double]$Max) {
    $d = 0.0
    if ($null -eq $V -or $V -is [bool] -or -not [double]::TryParse([string]$V, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d) -or [double]::IsNaN($d) -or [double]::IsInfinity($d)) { return -1.0 }
    if ($d -lt $Min) { return -1.0 }
    return [Math]::Round([Math]::Min($Max, $d), 1)
}
function ConvertTo-OptSession($O) {
    if ($null -eq $O -or $O -is [string] -or $O -is [ValueType]) { return $null }
    $at = [datetime]::MinValue
    if (-not [datetime]::TryParseExact([string](Get-StatsProp $O 'at'), 'yyyy-MM-ddTHH:mm:ss', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$at)) { return $null }
    $sec = Get-StatsInt (Get-StatsProp $O 'sec') 0 172800 0
    if ($sec -le 0) { return $null }
    $game = (([string](Get-StatsProp $O 'game')) -replace '[\x00-\x1f]', '').Trim()
    if ($game.Length -gt 60) { $game = $game.Substring(0, 60) }
    $proc = ConvertTo-PerfProcName ([string](Get-StatsProp $O 'proc'))
    if (-not $game) { $game = $(if ($proc) { $proc } else { 'Game' }) }   # i18n-ok (saved in sessions.json, translated by the page)
    $kind = [string](Get-StatsProp $O 'kind')
    [pscustomobject][ordered]@{
        at = $at.ToString('yyyy-MM-ddTHH:mm:ss', [Globalization.CultureInfo]::InvariantCulture); game = $game; proc = $proc; sec = $sec
        fps = Get-OptNum (Get-StatsProp $O 'fps') 0 5000; low = Get-OptNum (Get-StatsProp $O 'low') 0 5000
        ping = Get-OptNum (Get-StatsProp $O 'ping') 0 5000
        cpu = Get-OptNum (Get-StatsProp $O 'cpu') 0 100; gpu = Get-OptNum (Get-StatsProp $O 'gpu') 0 100
        kind = $(if ($kind -eq 'fps') { 'fps' } else { 'cpu' })
        spark = @(@(Get-StatsProp $O 'spark') | Select-Object -First 30 | ForEach-Object { Get-OptNum $_ 0 5000 })
    }
}
function Read-OptSessions {
    $f = Get-OptFile 'sessions.json'
    try {
        if (-not (Test-Path -LiteralPath $f)) { return @() }
        if ((Get-Item -LiteralPath $f).Length -gt 1048576) { throw 'file too big' }
        $o = [IO.File]::ReadAllText($f) | ConvertFrom-Json
        $list = @(Get-StatsProp $o 'sessions')
        return @($list | ForEach-Object { ConvertTo-OptSession $_ } | Where-Object { $_ } | Select-Object -Last $script:OptSessionMax)
    } catch {
        Write-Log WARN "sessions.json unreadable, set aside: $($_.Exception.Message)"
        try { Move-Item -LiteralPath $f -Destination "$f.corrupt" -Force } catch { }
        return @()
    }
}
function Save-OptSessions($List) {
    $f = Get-OptFile 'sessions.json'
    try {
        $o = [pscustomobject]@{ version = 1; sessions = @(@($List) | Select-Object -Last $script:OptSessionMax) }
        [IO.File]::WriteAllText("$f.tmp", (ConvertTo-Json -InputObject $o -Depth 4 -Compress), (New-Object Text.UTF8Encoding $false))
        Move-Item -LiteralPath "$f.tmp" -Destination $f -Force
    } catch { Write-Log ERROR "sessions.json not saved: $($_.Exception.Message)" }
}
function Add-OptSession($S) {
    $n = ConvertTo-OptSession $S
    if (-not $n) { return $false }
    Save-OptSessions (@(Read-OptSessions) + $n)
    if (Get-Command Update-OptHistoryUi -ErrorAction SilentlyContinue) { try { Update-OptHistoryUi } catch { } }
    return $true
}
function Clear-OptSessions { Remove-Item -LiteralPath (Get-OptFile 'sessions.json') -Force -ErrorAction SilentlyContinue }

# Samples (one per tick) -> one session line. Samples: Fps, Low, Ping, Cpu, Gpu (-1 = unknown). Shorter than 60 s: nothing.
function New-OptSessionSummary($Rec, [datetime]$End) {
    $sec = [int][Math]::Round(($End - $Rec.Start).TotalSeconds)
    if ($sec -lt 60) { return $null }
    $sm = $(if ($Rec.Samples -is [Collections.Generic.List[object]]) { $Rec.Samples.ToArray() } else { @($Rec.Samples) })
    $avg = { param($k, $minN) $v = @($sm | ForEach-Object { $_.$k } | Where-Object { $_ -ge 0 }); if ($v.Count -ge $minN) { [Math]::Round(($v | Measure-Object -Average).Average, 1) } else { -1 } }
    $max = { param($k) $v = @($sm | ForEach-Object { $_.$k } | Where-Object { $_ -ge 0 }); if ($v.Count) { [Math]::Round(($v | Measure-Object -Maximum).Maximum, 1) } else { -1 } }
    $fpsN = @($sm | Where-Object { $_.Fps -ge 0 }).Count
    $kind = if ($fpsN -ge 10) { 'fps' } else { 'cpu' }
    $key = if ($kind -eq 'fps') { 'Fps' } else { 'Cpu' }   # i18n-ok
    $spark = @()
    $vals = @($sm | ForEach-Object { $_.$key } | Where-Object { $_ -ge 0 })
    if ($vals.Count) {
        $b = [Math]::Min(30, $vals.Count)
        for ($i = 0; $i -lt $b; $i++) {
            $lo = [int][Math]::Floor($i * $vals.Count / $b); $hi = [int][Math]::Floor(($i + 1) * $vals.Count / $b) - 1
            $spark += [Math]::Round((@($vals[$lo..([Math]::Max($lo, $hi))]) | Measure-Object -Average).Average, 1)
        }
    }
    [pscustomobject][ordered]@{
        at = $Rec.Start.ToString('yyyy-MM-ddTHH:mm:ss', [Globalization.CultureInfo]::InvariantCulture); game = $Rec.Name; proc = $Rec.Proc; sec = $sec
        fps = (& $avg 'Fps' 5); low = (& $avg 'Low' 5); ping = (& $avg 'Ping' 3); cpu = (& $max 'Cpu'); gpu = (& $max 'Gpu')   # i18n-ok
        kind = $kind; spark = $spark
    }
}
function Add-OptSample($Rec, $Sample) {
    $Rec.Samples.Add($Sample)
    if ($Rec.Samples.Count -gt 10800) {      # 6 h at one sample per 2 s: keep every other sample (bounded memory)
        $keep = New-Object Collections.Generic.List[object]
        for ($i = 0; $i -lt $Rec.Samples.Count; $i += 2) { $keep.Add($Rec.Samples[$i]) }
        $Rec.Samples = $keep
    }
}
function Test-OptPingWanted { [bool]((Test-StatsNetOn) -or (Test-OptAlertsNet)) }
function Stop-OptRecord {
    $rec = $script:OptRec; $script:OptRec = $null
    if (-not $rec) { return $null }
    $s = New-OptSessionSummary $rec (Get-OptNow)
    if ($s) { [void](Add-OptSession $s); Write-Log INFO "Session saved: $($s.game), $($s.sec) s" }
    return $s
}
# One tick of the recorder: follows the target app (a new target closes the current session).
function Step-OptRecord([bool]$Running, $S = $null, $Net = $null) {
    $on = ConvertTo-StrictBool $(if ($null -eq (Get-OptSetting 'optHistory')) { $true } else { Get-OptSetting 'optHistory' })
    if (-not $on) { $script:OptRec = $null; return }
    $t = Get-PerfTarget
    if ($script:OptRec -and (-not $Running -or $script:OptRec.Proc -ne $t.Proc)) { [void](Stop-OptRecord) }
    if (-not $Running) { return }
    if (-not $script:OptRec) { $script:OptRec = [pscustomobject]@{ Proc = $t.Proc; Name = $t.Name; Start = (Get-OptNow); Samples = (New-Object Collections.Generic.List[object]) } }
    if ($null -eq $S) { $S = Get-PerfSample }
    if ($null -eq $Net -and (Test-OptPingWanted)) { $Net = Get-NetSample (Get-StatsConfig).host }
    $fps = -1.0; $low = -1.0
    if ($null -ne $script:PerfFpsNow) { $fps = [double]$script:PerfFpsNow; $low = [double]$script:PerfLowNow }
    Add-OptSample $script:OptRec ([pscustomobject]@{ Fps = $fps; Low = $low; Ping = $(if ($Net -and $null -ne $Net.Ping) { [double]$Net.Ping } else { -1.0 }); Cpu = $(if ($null -ne $S.Cpu) { [double]$S.Cpu } else { -1.0 }); Gpu = $(if ($null -ne $S.Gpu) { [double]$S.Gpu } else { -1.0 }) })
}

# ---------- Play session (Tryhard mode on, or the target app running) ----------
# Playing (alerts): the target app running, or the PC boost session on.
# Boosting (apps to close): only Active with the preset's PC boost on (Test-PcBoostSession, src\core\Performance.ps1);
# the game alone no longer closes apps (docs\REVIEW-usability-final.md P1-2). Session history follows the game ($running).
function Test-OptPlaying([bool]$Running) { [bool]($Running -or (Test-PcBoostSession)) }
function Test-OptBoosting { [bool](Test-PcBoostSession) }

# Called every 2 s (Invoke-PerfTick) and when Tryhard mode starts / stops. Never acts in -Shots / the click harness.
function Invoke-OptTick {
    if ($script:Headless) { return }
    $feature = -not (Test-Path Function:\Test-Feature) -or (Test-Feature 'perf')
    $running = $feature -and (Test-PerfTargetRunning)
    $playing = $feature -and (Test-OptPlaying $running)
    $boosting = $feature -and (Test-OptBoosting)
    if ($null -eq $script:OptPlaying) {
        # first tick: a boost already on when FastConfig opened closes nothing; leftovers of a crash are reopened
        $script:OptPlaying = $boosting
        if (-not $boosting) { [void](Stop-OptKill) }
    } elseif ($boosting -and -not $script:OptPlaying) { $script:OptPlaying = $true; [void](Start-OptKill) }
    elseif (-not $boosting -and $script:OptPlaying) { $script:OptPlaying = $false; [void](Stop-OptKill) }
    if (@((Get-OptState).apps).Count) { Step-OptKill }
    if (-not $feature) { if ($script:OptRec) { [void](Stop-OptRecord) }; return }
    $s = $null; $net = $null
    # measured only for something that is on: ping / CPU alerts here, the session history in Step-OptRecord
    if ($playing -and (Get-OptAlertConfig).on) {
        $s = Get-PerfSample
        if ((Test-OptPingWanted)) { $net = Get-NetSample (Get-StatsConfig).host }
    }
    Step-OptRecord $running $s $net
    if ($playing) { [void](Step-OptAlerts $s $net) }
}

# Quitting FastConfig: the current session is saved. Apps stay closed: they are reopened at the next start if that
# happens within 12 h and no game is running then.
function Close-OptSession { if (-not $script:Headless) { [void](Stop-OptRecord) } }
