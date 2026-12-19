# Microphone module, Network check, Start with Windows: the parts that need no native code, no window, no network, no registry.
# Dot-sourced by Run-Tests.ps1 (Check, $tmp, Backup loaded). The native parts (Core Audio read, the overlay window, DiscordFrames /
# MiniJson, NetStat / NetRun with a fake pinger) are listed in docs\BACKLOG.md > Deferred runs: they need the three new C# files compiled.
# NOT RUN yet (written while no process was allowed to start).
Write-Host "Microphone, Network check, Start with Windows: model" -ForegroundColor Cyan
foreach ($f in 'MicState', 'NetDiag', 'Startup') { $p = Join-Path $script:Root "src\core\$f.ps1"; if (-not (Test-Path -LiteralPath $p)) { $p = Join-Path $script:Root "src\v2\core\$f.ps1" }; . $p }

# ---------- Microphone: hostile data is rebuilt and clamped ----------
$d = ConvertTo-MicConfig $null
Check 'mic defaults: off, simple, tile + bars, 100 %, always, Discord off, no secrets' (-not $d.on -and -not $d.advanced -and $d.icon -eq 'tile' -and $d.meter -eq 'bar' -and $d.scale -eq 100 -and $d.mode -eq 'always' -and -not $d.discord -and $d.discordSecret -eq '')
$h = ConvertTo-MicConfig ([pscustomobject]@{ on = 'true'; icon = 'rocket'; scale = 99999; pad = -4; anchor = 'middle'; live = 'red'; muted = '#abcdef'; seconds = 0; fadeMs = 1e9; discordId = '12ab'; discordSecret = 'x; rm -rf'; x = 'abc'; y = 5000 })
Check 'mic hostile: choices fall back, numbers clamped' ($h.icon -eq 'tile' -and $h.scale -eq 300 -and $h.pad -eq 2 -and $h.anchor -eq 'tl' -and $h.seconds -eq 1 -and $h.fadeMs -eq 1500 -and $h.x -eq 20 -and $h.y -eq 1000)
Check 'mic hostile: colours must be #RRGGBB (or an effect), on = true / false only, Discord id digits only, blobs safe' ($h.live -eq '#54DE8E' -and $h.muted -eq '#ABCDEF' -and $h.on -eq $true -and (ConvertTo-MicConfig ([pscustomobject]@{ on = 1 })).on -eq $false -and $h.discordId -eq '' -and $h.discordSecret -eq '')
Check 'mic not an object: defaults' ((ConvertTo-MicConfig 'x').icon -eq 'tile' -and (ConvertTo-MicConfig 42).scale -eq 100 -and (ConvertTo-MicConfig @(1, 2)).seconds -eq 3)
$c1 = ConvertTo-MicConfig ([pscustomobject]@{ icon = 'circle'; meter = 'ring'; scale = 150; live = '#00d9ff'; mode = 'muted'; discordId = '123456789012345678' })
$c2 = ConvertTo-MicConfig (ConvertFrom-Json (ConvertTo-Json $c1 -Depth 6 -Compress))
Check 'mic round trip through JSON: identical' ((ConvertTo-Json $c1 -Depth 6 -Compress) -eq (ConvertTo-Json $c2 -Depth 6 -Compress) -and $c2.live -eq '#00D9FF' -and $c2.discordId -eq '123456789012345678')
$s = ConvertTo-MicConfig ([pscustomobject]@{ discordSecret = 'AbC123+/='; discordToken = 'ZZ'; discordRefresh = 'YY' })
$pub = Get-MicConfigPublic $s
Check 'mic backup copy carries no Discord secret or token' ($pub.discordSecret -eq '' -and $pub.discordToken -eq '' -and $pub.discordRefresh -eq '' -and $s.discordSecret -eq 'AbC123+/=')
$bk = ConvertTo-BackupSettingValue 'micOverlay' ([pscustomobject]@{ icon = 'dot'; discordSecret = 'AbC' }) $null
Check 'backup rule micOverlay: rebuilt, secret stripped' ($bk -and $bk.icon -eq 'dot' -and $bk.discordSecret -eq '')
$realStore0 = $script:Store; $script:Store = [pscustomobject]@{ settings = [pscustomobject]@{ micOverlay = [pscustomobject]@{ icon = 'dot'; discordSecret = 'AbC' } } }
$exp = Get-BackupSettings; $script:Store = $realStore0
Check 'exported settings never carry the Discord secret, nor this PC''s start-with-Windows switches' ($exp.micOverlay.discordSecret -eq '' -and -not $exp.PSObject.Properties['startWithWindows'])
$t = ConvertTo-MicConfig $null; [void](Set-MicTheme $t 'blue')
Check 'mic theme blue sets live / muted, unknown theme refused' ($t.live -eq '#00D9FF' -and $t.muted -eq '#FF3B8E' -and -not (Set-MicTheme $t 'nope'))
Check 'mic status text: off / starting' ((Get-MicStatusText $null (ConvertTo-MicConfig $null)) -like 'Off*' -and (Get-MicStatusText $null (ConvertTo-MicConfig ([pscustomobject]@{ on = $true }))) -eq 'Starting...')
Check 'Discord text: off by default, honest when not started' ((Get-MicDiscordText $null (ConvertTo-MicConfig $null)) -eq 'Off.' -and (Get-MicDiscordText $null (ConvertTo-MicConfig ([pscustomobject]@{ discord = $true }))) -like 'Starts with*')

# ---------- Network check ----------
$nd = ConvertTo-NetDiagConfig $null
Check 'net defaults: no Epic, normal length, empty history' (-not $nd.epic -and $nd.length -eq 'normal' -and @($nd.history).Count -eq 0)
$hist = @(1..60 | ForEach-Object { [pscustomobject]@{ at = '2026-12-06T10:00:00'; gw = 1e9; net = 'x'; loss = 500; jitter = -5; level = 'evil'; cause = 'aliens' } }) + [pscustomobject]@{ at = 'not a date'; gw = 1 }
$nh = ConvertTo-NetDiagConfig ([pscustomobject]@{ epic = 'yes'; length = 'forever'; history = $hist })
Check 'net hostile: epic bool only, length falls back, history capped at 40, numbers clamped, level / cause safe' (-not $nh.epic -and $nh.length -eq 'normal' -and @($nh.history).Count -eq 40 -and $nh.history[0].gw -eq 5000 -and $nh.history[0].net -eq 0 -and $nh.history[0].loss -eq 100 -and $nh.history[0].jitter -eq 0 -and $nh.history[0].level -eq 'good' -and $nh.history[0].cause -eq 'none')
$st = { param($id, $sent, $lost, $avg, $jit) [pscustomobject]@{ Id = $id; Name = $id; Sent = $sent; Lost = $lost; Avg = $avg; Jitter = $jit; LossPct = $(if ($sent) { 100.0 * $lost / $sent } else { 0 }) } }
$ctxW = [pscustomobject]@{ Wifi = $true; Gateway = '192.168.1.1'; Adapter = 'Wi-Fi' }
$ctxC = [pscustomobject]@{ Wifi = $false; Gateway = '192.168.1.1'; Adapter = 'Ethernet' }
$good = Get-NetDiagnosis @((& $st 'gw' 20 0 2 1), (& $st 'cf' 20 0 18 2), (& $st 'gg' 20 0 20 2), (& $st 'dns' 20 0 25 5)) $ctxC
Check 'verdict healthy: good, no cause' ($good.Level -eq 'good' -and $good.Cause -eq 'none' -and $good.Headline -match 'healthy')
$off = Get-NetDiagnosis @((& $st 'gw' 20 20 0 0), (& $st 'cf' 20 20 0 0), (& $st 'gg' 20 20 0 0), (& $st 'dns' 20 20 0 0)) $ctxC
Check 'verdict nothing answers: bad' ($off.Level -eq 'bad' -and $off.Cause -in 'offline', 'router')
$wifi = Get-NetDiagnosis @((& $st 'gw' 20 4 40 30), (& $st 'cf' 20 5 70 35), (& $st 'gg' 20 5 72 35), (& $st 'dns' 20 4 90 40)) $ctxW
Check 'verdict bad router link on Wi-Fi: cause Wi-Fi with a tip' ($wifi.Level -ne 'good' -and $wifi.Cause -eq 'wifi' -and @($wifi.Tips).Count -ge 1)
$isp = Get-NetDiagnosis @((& $st 'gw' 20 0 2 1), (& $st 'cf' 20 6 90 40), (& $st 'gg' 20 6 95 40), (& $st 'dns' 20 5 100 40)) $ctxC
Check 'verdict router fine but internet bad: cause provider' ($isp.Level -ne 'good' -and $isp.Cause -eq 'isp')
$dns = Get-NetDiagnosis @((& $st 'gw' 20 0 2 1), (& $st 'cf' 20 0 18 2), (& $st 'gg' 20 0 20 2), (& $st 'dns' 20 12 400 80)) $ctxC
Check 'verdict pings fine but DNS slow / failing: cause DNS' ($dns.Level -ne 'good' -and $dns.Cause -eq 'dns')
$diag = $good; $cfgT = ConvertTo-NetDiagConfig $null
1..45 | ForEach-Object { Add-NetHistory $cfgT $diag }
Check 'history keeps the newest 40' (@($cfgT.history).Count -eq 40)
Check 'cause names are plain words' ((Get-NetCauseName 'wifi') -eq 'Wi-Fi' -and (Get-NetCauseName 'isp') -eq 'Provider' -and (Get-NetCauseName 'none') -eq 'Fine')

# ---------- Start with Windows: fake registry and Startup folder ----------
$realIO = $script:StartupIO; $realStore = $script:Store; $realSave = ${function:Save-Store}
$mem = @{ run = @{}; lnk = @{} }
$script:StartupIO = @{
    GetRun = { param($Name) if ($mem.run.ContainsKey($Name)) { [string]$mem.run[$Name] } else { '' } }
    SetRun = { param($Name, $Value) $mem.run[$Name] = $Value }
    RemoveRun = { param($Name) $mem.run.Remove($Name) }
    FolderDir = { Join-Path $tmp 'fake-startup-folder' }
    WriteLnk = { param($Path, $Target, $Arguments, $WorkDir) $mem.lnk[$Path] = @{ Target = $Target; Arguments = $Arguments }; New-Item -ItemType Directory -Force (Split-Path $Path) | Out-Null; [IO.File]::WriteAllText($Path, 'fake') }
    ReadLnk = { param($Path) if ($mem.lnk.ContainsKey($Path)) { [pscustomobject]$mem.lnk[$Path] } else { $null } }
    Procs = { @('explorer', 'FortniteClient-Win64-Shipping', 'svchost') }
}
function Save-Store { }
$script:Store = [pscustomobject]@{ settings = [pscustomobject]@{} }
$fakeRoot = 'C:\Fake Root\FastConfig'
try {
    $S = Get-StartupSettings
    Check 'startup defaults: nothing on, minimised, run key' (-not $S.Login -and -not $S.Game -and $S.Minimized -and $S.Method -eq 'run' -and (Get-StartupMode $S) -eq 'off')
    $r = Set-StartupOptions @{ startWithWindows = $true } $fakeRoot
    $e = Get-StartupEntry
    Check 'login on: Run entry written with -Minimized, quoted path, hidden window' ($r.Ok -and $e.Mode -eq 'login' -and $e.Method -eq 'run' -and $e.Line -like '*-WindowStyle Hidden*' -and $e.Line -like '*"C:\Fake Root\FastConfig\TryhardSwitch.ps1" -Minimized')
    [void](Set-StartupOptions @{ startMinimized = $false } $fakeRoot)
    Check 'start minimised off: no -Minimized flag' ((Get-StartupEntry).Line -notlike '*-Minimized*')
    [void](Set-StartupOptions @{ startMethod = 'folder' } $fakeRoot)
    $e = Get-StartupEntry
    Check 'folder method: Run entry removed, shortcut written' ($e.Method -eq 'folder' -and $mem.run.Count -eq 0 -and $mem.lnk.Count -eq 1)
    [void](Set-StartupOptions @{ startOnGame = $true } $fakeRoot)
    $e = Get-StartupEntry
    Check 'launch on game: wins over login, entry runs the watcher, login switch turned off' ($e.Mode -eq 'game' -and $e.Line -like '*StartupWatcher.ps1*' -and -not (Get-StartupSettings).Login)
    [void](Set-StartupOptions @{ startWithWindows = $true } $fakeRoot)
    Check 'login on again turns game mode off' ((Get-StartupMode (Get-StartupSettings)) -eq 'login' -and (Get-StartupEntry).Mode -eq 'login')
    Check 'sync with nothing to repair: no write' (-not (Sync-StartupEntry $fakeRoot))
    $mem.lnk.Clear(); Remove-Item -LiteralPath (Join-Path $tmp 'fake-startup-folder') -Recurse -Force -ErrorAction SilentlyContinue
    Check 'sync repairs a missing entry' ((Sync-StartupEntry $fakeRoot) -and (Get-StartupEntry).Mode -eq 'login')
    [void](Set-StartupOptions @{ startWithWindows = $false; startOnGame = $false } $fakeRoot)
    Check 'everything off: no Run entry, no shortcut' ((Get-StartupEntry).Mode -eq 'off' -and $mem.run.Count -eq 0 -and -not (Test-Path (Join-Path $tmp 'fake-startup-folder\FastConfig.lnk')))
    # startMode (Settings: Off / At sign-in / When a game starts) is the choice; the two older switches follow it
    $r = Set-StartupOptions @{ startMode = 'game' } $fakeRoot
    Check 'startMode game: watcher entry, startMode + startOnGame set, login off' ($r.Ok -and $script:Store.settings.startMode -eq 'game' -and $script:Store.settings.startOnGame -and -not $script:Store.settings.startWithWindows -and (Get-StartupEntry).Mode -eq 'game')
    $r = Set-StartupOptions @{ startMode = 'login' } $fakeRoot
    Check 'startMode login: Run entry, startWithWindows set, game off' ($r.Ok -and $script:Store.settings.startMode -eq 'login' -and $script:Store.settings.startWithWindows -and -not $script:Store.settings.startOnGame -and (Get-StartupEntry).Mode -eq 'login' -and (Get-StartupEntry).Method -eq 'folder')
    $script:Store.settings.startMode = 'game'; $script:Store.settings.startWithWindows = $false; $script:Store.settings.startOnGame = $false
    Check 'startMode wins over stale switches' ((Get-StartupMode (Get-StartupSettings)) -eq 'game')
    [void](Set-StartupOptions @{ startMinimized = $true } $fakeRoot)
    Check 'changing another option keeps the mode (switches re-synced from startMode)' ($script:Store.settings.startMode -eq 'game' -and $script:Store.settings.startOnGame -and (Get-StartupEntry).Mode -eq 'game')
    [void](Set-StartupOptions @{ startMode = 'off' } $fakeRoot)
    Check 'startMode off: nothing on disk, switches off' ((Get-StartupEntry).Mode -eq 'off' -and -not $script:Store.settings.startOnGame -and -not $script:Store.settings.startWithWindows)
    # the registry refuses: the Startup folder is used without a word (no switch for it)
    $okSet = $script:StartupIO.SetRun; $script:StartupIO.SetRun = { param($Name, $Value) throw 'policy says no' }
    [void](Set-StartupOptions @{ startMethod = 'run' } $fakeRoot)
    $r = Set-StartupOptions @{ startMode = 'login' } $fakeRoot
    $e = Get-StartupEntry
    Check 'registry refused: shortcut written instead, method remembered, still Ok' ($r.Ok -and $e.Mode -eq 'login' -and $e.Method -eq 'folder' -and $script:Store.settings.startMethod -eq 'folder')
    $script:StartupIO.SetRun = $okSet
    [void](Set-StartupOptions @{ startMode = 'off' } $fakeRoot)
    $mem.lnk.Clear(); Remove-Item -LiteralPath (Join-Path $tmp 'fake-startup-folder') -Recurse -Force -ErrorAction SilentlyContinue
    # adoption of an entry made by the older version (one switch, always -Minimized)
    $script:Store = [pscustomobject]@{ settings = [pscustomobject]@{} }
    $mem.run['TryhardSwitch'] = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "C:\Fake Root\FastConfig\TryhardSwitch.ps1" -Minimized'
    [void](Sync-StartupEntry $fakeRoot)
    $S = Get-StartupSettings
    Check 'an older Run entry is adopted once: login on, minimised, version stored, startMode follows' ($S.Login -and $S.Minimized -and $script:Store.settings.startVersion -eq 1 -and $script:Store.settings.startMode -eq 'login')
    # hostile settings
    $script:Store = [pscustomobject]@{ settings = [pscustomobject]@{ startWithWindows = 'yes'; startMinimized = 5; startMethod = 'evil' } }
    $S = Get-StartupSettings
    Check 'hostile startup settings: bool only, method falls back' (-not $S.Login -and $S.Minimized -and $S.Method -eq 'run')
    # game detection helper
    $script:StartupProcCache = @{ At = [long]0; Set = $null }
    Check 'game running: process list match ignores case and .exe' ((Test-StartupGameRunning @('fortniteclient-win64-shipping.exe') 1000000000) -and -not (Test-StartupGameRunning @('nothing') 1000000001))
    $script:StartupIO.Procs = { throw 'must not be called inside the 2 s cache' }
    Check 'process list is cached for 2 s' ((Test-StartupGameRunning @('explorer') 1000000002) -and (Test-StartupGameRunning @('svchost') (1000000000 + 19999999)))
    $w = Step-StartupWatch $true $false $false; Check 'watcher: game started, app not running -> launch once' ($w.Launch -and $w.Handled)
    $w = Step-StartupWatch $true $false $true; Check 'watcher: same game session -> no second launch' (-not $w.Launch)
    $w = Step-StartupWatch $true $true $false; Check 'watcher: app already running -> no launch' (-not $w.Launch -and $w.Handled)
    $w = Step-StartupWatch $false $false $true; Check 'watcher: game closed -> ready for the next session' (-not $w.Launch -and -not $w.Handled)
    $df = Join-Path $tmp 'startup-data.json'
    [IO.File]::WriteAllText($df, '{"settings":{"games":["fortnite","exe:Valorant-Win64-Shipping.exe","..\\evil","exe:bad;name"]}}')
    $ex = @(Get-StartupGameExes $df)
    Check 'watcher game list from data.json: fortnite + safe exe names only' (($ex -contains 'FortniteClient-Win64-Shipping') -and ($ex -contains 'Valorant-Win64-Shipping') -and $ex.Count -eq 2)
    Check 'watcher game list falls back to Fortnite when the file is missing' ((@(Get-StartupGameExes (Join-Path $tmp 'nope.json')) -join ',') -eq 'FortniteClient-Win64-Shipping')
} finally {
    $script:StartupIO = $realIO; $script:Store = $realStore; ${function:Save-Store} = $realSave
}
