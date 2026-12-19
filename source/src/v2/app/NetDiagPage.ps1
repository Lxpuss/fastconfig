# Page "Network check" (module 'netdiag', nav key NetDiag, a Tool: no Active switch, nothing runs in the background).
# Press Run check: ping, packet loss and jitter to your router, 1.1.1.1, 8.8.8.8, DNS lookups and (optional) Epic, each target on
# its own background thread (src\ui\NetDiagViews.cs NetRun), then a plain-language verdict with the likely cause and tips
# (src\core\NetDiag.ps1 Get-NetDiagnosis, pure). A 250 ms UI timer exists only while a check runs; closing the page cancels it.
# Event handlers are not closures: they read $this.Tag / $script:Net* and call script functions.

$script:NetUi = @{ Timer = $null; Check = $null; Last = $null }
$script:NetRowMax = 6
$script:NetLengthNames = @('Quick (10)', 'Normal (20)', 'Long (40)')   # i18n-ok (not shown)
$script:NetLengthIds = @('quick', 'normal', 'long')

function Build-NetDiagPage($pg) {
    $u = $script:UI
    [void](Add-PageHeader $pg (Tx 'Network check') (Tx 'Ping, loss and jitter, with the likely cause.'))
    $pg.Add_VisibleChanged({ if (-not $this.Visible) { Stop-NetDiagUi } else { Sync-NetDiagPage } })

    # --- controls
    $c = Add-Card $pg '' 40 96 760 96
    $u.NetRun = Add-PrimaryBtn $c (Tx 'Run check') 22 16 150 36; $u.NetRun.Add_Click({ Switch-NetCheck })
    $u.NetCopy = Add-Btn $c (Tx 'Copy result') 184 16 140 36; $u.NetCopy.Add_Click({ Copy-NetResult })
    $u.NetEpic = Add-Switch $c (Tx 'Also test Epic') 340 20 190
    $u.NetEpic.Add_CheckedChanged({ if (-not $script:Loading) { $x = Get-NetDiagConfig; $x.epic = [bool]$this.Checked; Save-Store } })
    $u.NetLen = New-Object Segmented; $u.NetLen.SetBounds(540, 16, 200, 36); $u.NetLen.Font = [Th]::H(8)
    foreach ($n in (Tx 'Quick' -C netlen), (Tx 'Normal' -C netlen), (Tx 'Long' -C netlen)) { [void]$u.NetLen.Items.Add($n) }
    $c.Controls.Add($u.NetLen)
    $u.NetLen.Add_SelectedChanged({ if (-not $script:Loading -and $this.SelectedIndex -ge 0) { $x = Get-NetDiagConfig; $x.length = $script:NetLengthIds[$this.SelectedIndex]; Save-Store } })
    $u.NetStatus = Add-Text $c (Tx 'Sends about 20 packets per target. Takes a few seconds.') 22 66 716 20 9 'Muted'

    # --- live rows
    $b = Add-Card $pg '' 40 224 760 168
    $u.NetRowsCard = $b
    $u.NetRows = @()
    for ($i = 0; $i -lt $script:NetRowMax; $i++) {
        $y = 10 + $i * 26
        $n = Add-Text $b '' 22 $y 220 24 9.5 'Text'; $n.TextAlign = 'MiddleLeft'
        $s = Add-Text $b '' 250 $y 120 24 9 'Muted'; $s.TextAlign = 'MiddleLeft'
        $a = Add-Text $b '' 380 $y 120 24 9.5 'Text'; $a.TextAlign = 'MiddleLeft'
        $l = Add-Text $b '' 510 $y 110 24 9 'Muted'; $l.TextAlign = 'MiddleLeft'
        $j = Add-Text $b '' 630 $y 110 24 9 'Muted'; $j.TextAlign = 'MiddleLeft'
        foreach ($x in $n, $s, $a, $l, $j) { $x.Visible = $false }
        $u.NetRows += , @($n, $s, $a, $l, $j)
    }

    # --- empty state (before the first check of this visit: no empty boxes)
    $u.NetEmpty = Add-Text $pg (Tx 'Run a check to see ping, loss and jitter.') 62 208 700 24 10 'Muted'

    # --- verdict
    $v = Add-Card $pg '' 40 404 760 124
    $u.NetVerdictCard = $v
    $u.NetHead = Add-Text $v '' 22 10 716 26 12 'Text'
    $u.NetVerdict = Add-Text $v '' 22 40 716 78 9 'Muted'

    # --- history chart
    $h = Add-Card $pg '' 40 540 760 100
    $u.NetChartCard = $h
    $u.NetChart = New-Object NetChart; $u.NetChart.SetBounds(8, 6, 744, 88); $h.Controls.Add($u.NetChart)

    $was = $script:Loading; $script:Loading = $true
    try { Sync-NetDiagPage } finally { $script:Loading = $was }
}

function Sync-NetDiagPage {
    $u = $script:UI
    if (-not $u.NetRun) { return }
    $c = Get-NetDiagConfig
    $was = $script:Loading; $script:Loading = $true
    try {
        $u.NetEpic.Checked = [bool]$c.epic
        $u.NetLen.SetSelectedSilently([Math]::Max(0, [Array]::IndexOf($script:NetLengthIds, [string]$c.length)))
    } finally { $script:Loading = $was }
    $u.NetRun.Text = if (Test-NetCheckRunning) { Tx 'Stop' -C net } else { Tx 'Run check' }; $u.NetRun.Invalidate()
    Update-NetChartUi
    Update-NetDiagLayout
}

# Rows and verdict only exist once a check ran or runs; the history chart only when there is a history.
function Update-NetDiagLayout {
    $u = $script:UI; if (-not $u.NetRowsCard) { return }
    $has = [bool]($script:NetUi.Check -or $script:NetUi.Last)
    $u.NetRowsCard.Visible = $has; $u.NetVerdictCard.Visible = $has; $u.NetEmpty.Visible = -not $has
    $hist = @((Get-NetDiagConfig).history).Count -gt 0
    $u.NetChartCard.Visible = $hist
    $u.NetChartCard.Top = if ($has) { 540 } else { 240 }
}

function Update-NetChartUi {
    $u = $script:UI; if (-not $u.NetChart) { return }
    $h = @((Get-NetDiagConfig).history)
    $u.NetChart.SetData([double[]]@($h | ForEach-Object { $_.net }), [double[]]@($h | ForEach-Object { $_.gw }), [double[]]@($h | ForEach-Object { $_.loss }))
}

# ---------- run / stop ----------
function Switch-NetCheck { if (Test-NetCheckRunning) { Stop-NetDiagUi; $script:UI.NetStatus.Text = (Tx 'Stopped.'); Sync-NetDiagPage } else { Start-NetDiagUi } }
function Start-NetDiagUi {
    $u = $script:UI
    Stop-NetDiagUi
    if (-not $script:NetRunState.Pinger -and -not (Test-NetAllowed)) { $u.NetStatus.Text = (Tx 'Offline: the network check needs the internet. Turn it on in Settings.'); return }
    $x = Start-NetCheck
    $script:NetUi.Check = $x
    $u.NetHead.Text = (Tx 'Checking...'); $u.NetVerdict.Text = ''; $script:NetUi.Last = $null
    $u.NetStatus.Text = if ($x.Context.Gateway) { if ($x.Context.Wifi) { Tx 'Testing from {0} (Wi-Fi). Keep playing or stay still, it takes a few seconds.' $x.Context.Adapter } else { Tx 'Testing from {0} (cable). Keep playing or stay still, it takes a few seconds.' $x.Context.Adapter } } else { Tx 'No router found: testing the internet only.' }
    $t = New-Object Windows.Forms.Timer; $t.Interval = 250; $t.Add_Tick({ Step-NetDiagUi }); $script:NetUi.Timer = $t; $t.Start()
    Sync-NetDiagPage; Step-NetDiagUi
}
# Stops the timer and any running check (page hidden, Stop, a new run). Idle = no timer, no thread.
function Stop-NetDiagUi {
    $t = $script:NetUi.Timer; if ($t) { try { $t.Stop(); $t.Dispose() } catch { }; $script:NetUi.Timer = $null }
    try { Stop-NetCheck } catch { }
    $script:NetUi.Check = $null
}
function Step-NetDiagUi {
    $u = $script:UI; $x = $script:NetUi.Check
    if (-not $x -or -not $u.NetRows) { return }
    $snap = @($x.Run.Snapshot())
    for ($i = 0; $i -lt $script:NetRowMax; $i++) {
        $r = $u.NetRows[$i]
        if ($i -lt $snap.Count) {
            $s = $snap[$i]
            $r[0].Text = $s.Name; $r[1].Text = (Tx '{0} / {1} sent' $s.Sent $s.Planned)
            $r[2].Text = if ($s.Sent - $s.Lost -gt 0) { Tx '{0} ms' ([Math]::Round($s.Avg)) } else { '-' }
            $r[3].Text = (Tx '{0} % lost' ([Math]::Round($s.LossPct))); $r[4].Text = (Tx 'jitter {0} ms' ([Math]::Round($s.Jitter)))
            foreach ($q in $r) { $q.Visible = $true }
        } else { foreach ($q in $r) { $q.Visible = $false } }
    }
    if ($x.Run.Done) { Complete-NetDiagUi }
}
function Complete-NetDiagUi {
    $u = $script:UI; $x = $script:NetUi.Check
    $d = Get-NetCheckResult $x.Context
    $t = $script:NetUi.Timer; if ($t) { try { $t.Stop(); $t.Dispose() } catch { }; $script:NetUi.Timer = $null }
    $script:NetUi.Check = $null; $script:NetRunState.Run = $null
    if (-not $d) { return }
    $script:NetUi.Last = $d
    $cfg = Get-NetDiagConfig; Add-NetHistory $cfg $d; Save-Store
    $u.NetHead.Text = [string]$d.Headline
    $u.NetVerdict.Text = (@($d.Lines) -join "`r`n") + $(if (@($d.Tips).Count) { "`r`n`r`n" + (Tx 'What to try: {0}' (@($d.Tips) -join ' ')) } else { '' })
    $u.NetStatus.Text = (Tx 'Done. Likely cause: {0}.' (Get-NetCauseName $d.Cause))
    Sync-NetDiagPage
}
function Copy-NetResult {
    $d = $script:NetUi.Last
    if (-not $d) { Show-Toast (Tx 'Run a check first') 2; return }
    $txt = (Tx 'FastConfig network check: {0}' $d.Headline) + "`r`n" + (@($d.Lines) -join "`r`n") + $(if (@($d.Tips).Count) { "`r`n" + (Tx 'Try: {0}' (@($d.Tips) -join ' ')) } else { '' })
    try { [Windows.Forms.Clipboard]::SetText($txt); Show-Toast (Tx 'Result copied') 2 } catch { Show-Toast (Tx 'Could not copy') 2 }
}

# -Shots: the idle page (never runs a check: no network traffic) and one with a made-up history.
function Save-NetDiagShots([string]$Dir) {
    if (-not (Get-Command Save-FormShot -ErrorAction SilentlyContinue)) { return }
    Show-Page 'NetDiag'; Sync-NetDiagPage
    Save-FormShot $Dir 'NetDiag-idle'   # i18n-ok
}
