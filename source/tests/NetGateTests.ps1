# The internet choice (src\core\NetChoice.ps1, src\native\NetGate.cs, src\app\NetPage.ps1): with "No", or on a new install
# before the answer, nothing is sent. A listener on this PC (127.0.0.1) stands for the server: it must never see a
# connection while the switch is off, and must see one when it is on (so the test can tell the two apart). Nothing leaves
# the PC. Data and settings are in a temporary folder.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -STA -File tests\NetGateTests.ps1      (exit code 0 = all passed)
#   $env:NET_SHOTS = folder : keeps the pictures (question, first-run step, settings) there.
$ErrorActionPreference = 'Stop'
if (-not $env:TRYHARD_LANG) { $env:TRYHARD_LANG = 'en' }
if ($env:TRYHARD_LANG -ne 'en') { $env:TRYHARD_LANG = 'en' }
$env:TRYHARD_V2 = '1'   # the network check and the Discord link are V2: their code must obey the switch too
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File $PSCommandPath; exit $LASTEXITCODE
}
$data = Join-Path ([IO.Path]::GetTempPath()) ('fastconfig-net-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $data | Out-Null
$env:TRYHARD_DATA = $data
$script:Root = Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'Load-App.ps1')
foreach ($p in (Get-AppLoadList $script:Root 'core')) { . $p }
$script:App.IniPath = Join-Path $data 'no-fortnite\GameUserSettings.ini'
$script:App.FortniteProc = 'fastconfig-fake-process-never-running'
. (Join-Path $script:Root 'src\native\Loader.ps1')
Import-Native
[Th]::LoadFonts((Join-Path $script:Root 'assets\fonts'))
Import-Store
foreach ($p in (Get-AppLoadList $script:Root 'app')) { . $p }
$script:Headless = $true
function Test-FortniteRunning { $false }
function Start-RestoreWatcher { $true }
function Set-StartWithWindows { }
Add-Type -AssemblyName System.Drawing
Add-Type -TypeDefinition 'public static class NetFake { public static int Calls; public static string Do(string url) { Calls++; return "[]"; } }'

$script:Pass = 0; $script:Fail = 0
function T([string]$Name, $Cond) {
    if ($Cond) { $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor Green } else { $script:Fail++; Write-Host "  FAIL $Name" -ForegroundColor Red }
}
function Pump([double]$Seconds) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt $Seconds) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 10 }
}
function Drain($L) { while ($L.Pending()) { $L.AcceptTcpClient().Close() } }

$server = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0); $server.Start()
$port = ([Net.IPEndPoint]$server.LocalEndpoint).Port
$url = "https://127.0.0.1:$port/latest.json"
try {
    $s = $script:Store.settings
    Write-Host '-- who may connect'
    Sync-NetGate
    T 'new install, not answered: the switch is off' ((Get-NetChoice) -eq '' -and -not $s.firstRunDone -and -not (Test-NetAllowed) -and -not [NetGate]::Allowed)
    $s.firstRunDone = $true; Sync-NetGate
    T 'someone who updated, not answered: as before (on)' ((Test-NetAllowed) -and [NetGate]::Allowed)
    Set-NetChoice $false
    T "'No': off, and saved" (-not [NetGate]::Allowed -and $s.netChoice -eq 'off' -and (Get-Content (Join-Path $data 'data.json') -Raw) -match '"netChoice":\s*"off"')
    Set-NetChoice $true
    T "'Yes': on" ([NetGate]::Allowed -and $s.netChoice -eq 'on')
    $s.netChoice = 'maybe'; Save-Store; Import-Store; $s = $script:Store.settings
    T 'an odd value in the file = not answered' ((Get-NetChoice) -eq '')
    T 'a backup file never carries the answer' (@($script:BackupSettingsSkip) -contains 'netChoice')

    foreach ($case in 'No', 'new install before the answer') {
        Write-Host "-- offline: $case"
        if ($case -eq 'No') { $s.firstRunDone = $true; $s.netChoice = 'off' } else { $s.firstRunDone = $false; $s.netChoice = '' }
        $s.updateUrl = $url; Save-Store; Sync-NetGate; Drain $server
        T 'update check: not started, automatic or by the button' (-not (Start-UpdateCheck -Force) -and -not $script:Upd.Job)
        $script:Headless = $false; $started = Start-UpdateCheck; $script:Headless = $true
        T 'the check of the start of the app: not started' (-not $started -and -not $script:Upd.Job)
        $r = Invoke-UpdateWorker 'check' $url '600' ''
        $z = Invoke-UpdateWorker 'stage' "https://127.0.0.1:$port/app.zip" ('0' * 64) (Join-Path $data 'work')
        $script:Got = 'none'; Start-UpdateJob @('check', $url, '600') 3 { param($x) $script:Got = $x }
        T 'check, download and job runner refuse' (-not $r.Ok -and -not $z.Ok -and $null -eq $script:Got -and -not $script:Upd.Job)
        $script:Upd.Info = [pscustomobject]@{ Version = '99.0.0'; Notes = '' }; $script:Upd.Status = 'available'
        $script:Upd.Plan = [pscustomobject]@{ Flagged = $false; Choices = @([pscustomobject]@{ Kind = 'latest'; Version = '99.0.0'; Zip = "https://127.0.0.1:$port/app.zip"; Sha256 = ('0' * 64) }) }
        T 'an offer found earlier cannot be installed, and the page says why' (-not (Start-UpdateInstall 'latest') -and (Get-UpdateStatusText) -eq 'Offline: FastConfig does not check for updates.')
        $script:Upd.Info = $null; $script:Upd.Plan = $null; $script:Upd.Status = 'idle'

        [NetSampler]::Sent = 0
        $v = $null; foreach ($i in 1..8) { $v = [NetSampler]::Sample('127.0.0.1'); Start-Sleep -Milliseconds 150 }
        T 'stats ping: nothing sent, no number' ([NetSampler]::Sent -eq 0 -and $v[0] -eq -1 -and $v[1] -eq -1 -and $v[2] -eq -1)
        $n = Get-NetSample '127.0.0.1'
        T 'ping in the app: unknown, not zero' ($null -eq $n.Ping -and $null -eq $n.Loss)
        $R = New-Object PerfRenderer; $R.ShowPing = $true
        $row = @($R.Rows() | Where-Object { $_.Id -eq 'ping' })[0]
        T "stats overlay: the ping line says offline ($($row.V)$($row.U))" ($row -and $row.V -eq '--' -and $row.U.Trim() -eq 'offline')
        $probe = New-Object RealNetPinger
        T 'network check: ping, TCP and DNS refused' ($probe.Probe('127.0.0.1', 'icmp', 500) -eq -1 -and $probe.Probe('127.0.0.1', "tcp:$port", 500) -eq -1 -and $probe.Probe('x', 'dns', 500) -eq -1)

        [NetFake]::Calls = 0
        [NpLyricsStore]::Fetch = [Delegate]::CreateDelegate([Func[string, string]], [NetFake].GetMethod('Do'))   # a fake network, called on a pool thread
        $lyr = New-Object NpLyricsStore; $lyr.Enabled = $true
        $track = New-Object NpInfo; $track.Available = $true; $track.DurationSec = 200; $track.Title = "Song $case"; $track.Artist = 'Band'
        [NpLyricsStore]::CacheDir = ''
        $lyr.Want($track); foreach ($i in 1..50) { if ($lyr.State -ne 'loading') { break }; Start-Sleep -Milliseconds 20 }
        T "lyrics: no lookup, state says offline ($($lyr.State))" ($lyr.State -eq 'offline' -and $lyr.Requests -eq 0 -and [NetFake]::Calls -eq 0)

        $rpc = [Runtime.Serialization.FormatterServices]::GetUninitializedObject([DiscordRpc])
        $m = [DiscordRpc].GetMethod('Exchange', [Reflection.BindingFlags]'NonPublic,Instance')
        $before = [NetGate]::Refused; $msg = ''
        try { [void]$m.Invoke($rpc, [object[]]@('refresh_token', 'x')) } catch { $msg = $_.Exception.InnerException.Message }
        T 'Discord token: refused before anything is sent' ($msg -like 'Offline*' -and [NetGate]::Refused -eq ($before + 1))
        T 'the listener saw no connection at all' (-not $server.Pending())
    }

    Write-Host '-- the same calls with the switch on (the test can see a connection)'
    $s.netChoice = 'on'; Sync-NetGate; Drain $server
    [void](Invoke-UpdateWorker 'check' $url '500' '')
    T 'update check reaches the server' ($server.Pending()); Drain $server
    [void](Invoke-UpdateWorker 'stage' "https://127.0.0.1:$port/app.zip" ('0' * 64) (Join-Path $data 'work')) 
    T 'download reaches the server' ($server.Pending()); Drain $server
    $probe = New-Object RealNetPinger; [void]$probe.Probe('127.0.0.1', "tcp:$port", 500); Start-Sleep -Milliseconds 100
    T 'network check reaches the server' ($server.Pending()); Drain $server
    [NetSampler]::Sent = 0
    foreach ($i in 1..10) { [void][NetSampler]::Sample('127.0.0.1'); Start-Sleep -Milliseconds 150 }
    T "stats ping is sent ($([NetSampler]::Sent))" ([NetSampler]::Sent -ge 1)
    $s.netChoice = 'off'; Sync-NetGate; Start-Sleep -Milliseconds 1200; $k = [NetSampler]::Sent; Start-Sleep -Milliseconds 1500
    T 'switched off while measuring: the ping stops' ([NetSampler]::Sent -eq $k)
    $lyr.Want($track)   # still offline: nothing
    T 'lyrics still not asked' ([NetFake]::Calls -eq 0)
    $s.netChoice = 'on'; Sync-NetGate
    $lyr.Want($track); foreach ($i in 1..100) { if ($lyr.State -ne 'loading' -and $lyr.State -ne 'offline') { break }; Start-Sleep -Milliseconds 20 }
    T "lyrics are looked up once the internet is back ($($lyr.State))" ([NetFake]::Calls -ge 1 -and $lyr.Requests -eq 1)
    [NpLyricsStore]::Fetch = $null
    $s.updateUrl = ''

    Write-Host '-- every place in the source that can connect asks the switch'
    $api = 'HttpWebRequest|WebRequest\.Create|Net\.WebClient|new WebClient|HttpClient|Invoke-WebRequest|Invoke-RestMethod|TcpClient|UdpClient|new Socket|ClientWebSocket|new Ping\(\)|Dns\.GetHost|Test-Connection|Test-NetConnection|Resolve-DnsName|Start-BitsTransfer|DownloadFile|DownloadString'
    $found = @(Get-ChildItem (Join-Path $script:Root 'src'), (Join-Path $script:Root 'installer'), (Join-Path $script:Root 'plugins') -Recurse -Include *.cs, *.ps1 -File | Where-Object { (Get-Content $_.FullName -Raw) -match $api } | ForEach-Object { $_.Name } | Sort-Object)
    $known = @('DiscordRpc.cs', 'NetDiagViews.cs', 'NowPlayingOverlay.cs', 'PerfSampler.cs', 'Plugins.ps1', 'Updater.ps1')
    T "files that connect: $($found -join ', ')" (($found -join ',') -eq ($known -join ','))
    $open = @($found | Where-Object { $n = $_; $p = Get-ChildItem (Join-Path $script:Root 'src') -Recurse -Filter $n -File | Select-Object -First 1; (Get-Content $p.FullName -Raw) -notmatch 'NetGate' })
    T 'each of them goes through NetGate' ($open.Count -eq 0)

    Write-Host '-- the question to someone who updated'
    $s.firstRunDone = $true; $s.netChoice = ''; $s.updateUrl = ''; Sync-NetGate
    T 'never in tests or -Shots' (-not (Test-NetAskWanted))
    $script:Headless = $false
    T 'wanted: set up already, not answered' (Test-NetAskWanted)
    $s.firstRunDone = $false; T 'not on a new install (the first run asks)' (-not (Test-NetAskWanted)); $s.firstRunDone = $true
    $s.netChoice = 'off'; T 'not once answered' (-not (Test-NetAskWanted)); $s.netChoice = ''
    $script:Headless = $true
    $d = New-NetQuestionDialog
    T "nothing preselected, 'Confirm' waits for a choice" (-not $d.Tiles.yes.Selected -and -not $d.Tiles.no.Selected -and -not $d.Ok.Enabled)
    T 'it says what each answer means' ($d.Tiles.yes.Sub -like '*needs the internet*GitHub*' -and $d.Tiles.no.Sub -like '*never connects*')
    Select-NetAnswer 'no'
    T 'a choice enables it; nothing is saved yet' ($d.Ok.Enabled -and $d.Tiles.no.Selected -and $s.netChoice -eq '')
    $d.Form.Dispose(); $script:Net.Dlg = $null

    Write-Host '-- French'
    [void][L]::Load((Join-Path $script:Root 'lang'), 'fr'); $script:I18nReady = $true
    T 'the question and both answers are in French' ((Tx 'Automatic updates?') -like 'Mises*' -and (Tx 'No') -eq 'Non' -and (Tx 'Offline: lyrics need the internet.') -like 'Hors ligne*')
    [L]::Reset(); $script:I18nReady = $false
    T 'English again by default' ((Tx 'Automatic updates?') -eq 'Automatic updates?')

    Write-Host '-- the first run of a new install, and Settings'
    $s.firstRunDone = $false; $s.netChoice = ''; Sync-NetGate
    Build-MainWindow
    T 'the step is for the real app only (not tests)' (-not (Test-FirstRunNetStep))
    $script:FrNetStepForce = $true
    Show-FirstRun
    T "it comes before the colours, 'Next' off, no way to skip it" ($script:FrStep -eq 'net' -and -not $script:UI.FrGo.Enabled -and -not $script:UI.FrSkip.Visible -and -not $script:UI.FrBack.Visible -and $script:UI.FrBand.Link -eq '')
    Invoke-FirstRunNext; Invoke-FirstRunSkip
    T 'without an answer: still there, still offline' ((Test-FirstRunShown) -and $script:FrStep -eq 'net' -and -not [NetGate]::Allowed)
    Select-FirstRunNet 'no'; Invoke-FirstRunNext
    T "'No', then on to the games, offline" ($script:FrStep -eq 'games' -and $s.netChoice -eq 'off' -and -not [NetGate]::Allowed -and $script:UI.FrBand.Link -eq 'Skip setup')
    Close-FirstRun
    $s.netChoice = ''; Show-FirstRun; Select-FirstRunNet 'yes'; Invoke-FirstRunNext
    T "'Yes': on" ($s.netChoice -eq 'on' -and [NetGate]::Allowed)
    Close-FirstRun; $script:FrNetStepForce = $null
    $s.firstRunDone = $true
    Show-Page 'Settings'
    T 'Settings has the switch, showing the answer' ($script:UI.SNet -and $script:UI.SNet.Checked)
    $script:UI.SNet.Checked = $false
    T 'switching it off closes the gate and says so' ($s.netChoice -eq 'off' -and -not [NetGate]::Allowed -and $script:UI.SNetNote.Text -eq 'Off: FastConfig never connects to the internet.')
    T 'nothing reached the server during all this' (-not $server.Pending())

    if ($env:NET_SHOTS) { $s.netChoice = ''; $script:Store.settings.firstRunDone = $true; Save-NetShots $env:NET_SHOTS }
} catch {
    $script:Fail++; Write-Host "  FAIL exception: $($_.Exception.Message) @ $($_.InvocationInfo.PositionMessage)" -ForegroundColor Red
} finally {
    $server.Stop()
    if ($script:Form -and -not $script:Form.IsDisposed) { $script:Quitting = $true; try { $script:Form.Dispose() } catch { } }
    Remove-Item $data -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host "internet choice tests: $($script:Pass) passed, $($script:Fail) failed"
exit $(if ($script:Fail) { 1 } else { 0 })
