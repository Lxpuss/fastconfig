# Pieces of two homes (UI only): the DNS row and the apps to close live in the PC boost panel (src\app\BoostPage.ps1,
# Build-PcBoostPanel); the Alerts and History panels are tabs of the Stats page (src\app\StatsPage.ps1).
# Logic and settings: src\core\Optimize.ps1. Views: src\ui\OptimizeViews.cs.
# Event handlers are not closures: they read $this.Tag and call script functions.

$script:OptAlertWin = $null
$script:OptSessionsShown = @()

# ---------- PC boost: DNS row (a Segmented and one line under it; the caption and the Admin chip are the caller's) ----------
function Build-OptDnsRow($Parent, [int]$X, [int]$Y) {
    $u = $script:UI
    $u.OptDns = New-Object Segmented; $u.OptDns.SetBounds($X, $Y, 328, 36); $u.OptDns.Font = [Th]::H(8.5)
    foreach ($k in $script:OptDnsChoices.Keys) { [void]$u.OptDns.Items.Add($(if ($k -eq 'auto') { Tx 'Automatic' } else { $script:OptDnsNames[$k] })) }
    $Parent.Controls.Add($u.OptDns)
    $u.OptDns.Add_SelectedChanged({ if (-not $script:Loading -and $this.SelectedIndex -ge 0) { Set-OptDnsChoice @($script:OptDnsChoices.Keys)[$this.SelectedIndex] } })
    $u.OptDnsNote = Add-Text $Parent '' $X ($Y + 44) 328 18 8.5 'Muted'
    Sync-OptDnsUi
}

function Set-OptDnsChoice([string]$Key) {
    Set-PerfSettingValue 'optDns' $Key; Save-Store
    if (Test-PerfSessionActive) {
        $r = Sync-OptDns
        if ($r.Messages.Count) { Show-Toast ($r.Messages -join ' · ') $(if ($r.Ok) { 1 } else { 2 }) }
    }
    Sync-OptDnsUi
}

function Sync-OptDnsUi {
    $u = $script:UI
    if (-not $u.OptDns -or $u.OptDns.IsDisposed) { return }
    $d = Get-OptDnsState
    $was = $script:Loading; $script:Loading = $true
    try {
        $u.OptDns.SetSelectedSilently([array]::IndexOf(@($script:OptDnsChoices.Keys), $d.Choice))
        $u.OptDns.Enabled = $d.Admin
        $u.OptDnsNote.Text = if (-not $d.Admin) { '' }
            elseif ($d.Active) { Tx 'In use on {0}.' $d.Adapter }
            elseif ($d.Adapter) { [string]$d.Adapter } else { '' }
    } finally { $script:Loading = $was }
}

# ---------- PC boost: apps to close while playing (two cards, 760 x 290 from $X, $Y) ----------
function Build-OptAppsPanel($P, [int]$X = 40, [int]$Y = 0) {
    $u = $script:UI
    $a = Add-Card $P '' $X $Y 372 290
    [void](Add-Caption $a (Tx 'Close while playing') 22 20 300)
    $u.OptKill = Add-Switch $a (Tx 'Close the apps in the list') 17 46 340
    $u.OptReopen = Add-Switch $a (Tx 'Reopen when done') 17 86 340
    $u.OptForce = Add-Switch $a (Tx 'Force close after 8 s') 17 126 340
    [void](Add-SwitchNote $a (Tx 'Apps hidden in the tray only close this way.') $u.OptForce 280)
    [void](Add-Divider $a 22 198 328)
    $u.OptKillState = Add-Text $a '' 22 212 328 40 8.5 'Muted'
    Bind-Setting $u.OptKill 'optKill' { Sync-OptAppsUi }
    Bind-Setting $u.OptReopen 'optReopen'
    Bind-Setting $u.OptForce 'optKillForce'

    $b = Add-Card $P '' ($X + 388) $Y 372 290
    [void](Add-Caption $b (Tx 'Apps to close') 22 20 300)
    $u.OptKillList = New-Object RichList; $u.OptKillList.SetBounds(14, 44, 344, 182); $u.OptKillList.ItemH = 46
    $u.OptKillList.Empty = (Tx 'No apps yet.')
    $b.Controls.Add($u.OptKillList)
    $u.OptKillList.Add_SelectionChangeCommitted({ Sync-OptAppsButtons })
    $u.OptKillAdd = Add-Btn $b (Tx 'Add app') 22 238 100 36
    $u.OptKillAdd.Add_Click({ Select-OptKillApp })
    $u.OptKillName = Add-Btn $b (Tx 'Add by name') 130 238 120 36
    $u.OptKillName.Add_Click({ Read-OptKillName })
    $u.OptKillDel = Add-Btn $b (Tx 'Remove') 258 238 92 36
    $u.OptKillDel.Add_Click({ Remove-OptKillSelected })
    Sync-OptAppsUi
}

function Select-OptKillApp {
    $rows = @(Get-OptKillCandidates)
    $i = [Picker]::Pick($script:Form, (Tx 'Add an app to close'), (Tx 'Windows, FastConfig, the game, launchers and anti-cheat are not listed.'),
        [string[]]@($rows | ForEach-Object { $_.Name }), [string[]]@($rows | ForEach-Object { "$($_.Exe).exe" }), [string[]]@(), (Tx 'Add'), (Tx 'No other app window is open right now.'),
        [string[]]@($rows | ForEach-Object { [string]$_.Exe }))
    if ($i -lt 0 -or $i -ge $rows.Count) { return }
    $r = Add-OptKillApp $rows[$i].Exe
    if (-not $r.Ok) { Show-Toast $r.Message 2 }
    Sync-OptAppsUi
}

function Read-OptKillName {
    $v = [Dlg]::Prompt($script:Form, (Tx 'Add an app to close'), (Tx 'Process name, e.g. Discord or Spotify.exe'), '')
    if (-not $v -or -not $v.Trim()) { return }
    $r = Add-OptKillApp $v
    Show-Toast $r.Message $(if ($r.Ok) { 1 } else { 2 })
    Sync-OptAppsUi
}

function Remove-OptKillSelected {
    $l = $script:UI.OptKillList
    if ($l.SelectedIndex -lt 0 -or $l.SelectedIndex -ge $l.Items.Count) { return }
    [void](Remove-OptKillApp ([string]$l.Items[$l.SelectedIndex].Title))
    Sync-OptAppsUi
}

function Sync-OptAppsButtons {
    $u = $script:UI
    if ($u.OptKillDel) { $u.OptKillDel.Enabled = ($u.OptKillList.SelectedIndex -ge 0 -and $u.OptKillList.SelectedIndex -lt $u.OptKillList.Items.Count) }
}

function Sync-OptAppsUi {
    $u = $script:UI
    if (-not $u.OptKill -or $u.OptKill.IsDisposed) { return }
    $was = $script:Loading; $script:Loading = $true
    try {
        $u.OptKill.Checked = Test-OptStrict 'optKill'
        $u.OptReopen.Checked = ConvertTo-StrictBool $(if ($null -eq (Get-OptSetting 'optReopen')) { $true } else { Get-OptSetting 'optReopen' })
        $u.OptForce.Checked = Test-OptStrict 'optKillForce'
        $sel = $u.OptKillList.SelectedIndex
        $u.OptKillList.Clear()
        $running = @{}
        foreach ($p in @(try { & $script:OptIO.Processes } catch { @() })) { if ($p.Window -and [string]$p.Title) { $running[([string]$p.Name).ToLower()] = [string]$p.Title } }
        foreach ($n in @(Get-OptKillList)) {
            $note = if ($running.ContainsKey($n.ToLower())) { Tx 'Open now  ·  {0}' $running[$n.ToLower()] } elseif ((Get-OptProtection $n) -eq 'launcher') { Tx 'Launcher' } else { Tx 'Not open' }
            $u.OptKillList.AddApp($n, $note, $n, '', $false)
        }
        $u.OptKillList.Done()
        $u.OptKillList.SelectedIndex = [Math]::Min($sel, $u.OptKillList.Items.Count - 1)
        $u.OptKillState.Text = if ($script:OptKillReport) { $script:OptKillReport } else { Tx 'Never closed: Windows, FastConfig, the game and anti-cheat.' }
    } finally { $script:Loading = $was }
    Sync-OptAppsButtons
}

# ---------- Alerts tab ----------
$script:OptAlertRows = [ordered]@{ ping = @('Ping', 'Ping', ' ms'); loss = @('Packet loss', 'Packet loss', '%'); cpu = @('CPU', 'CPU load', '%'); gpu = @('GPU', 'GPU load', '%') }   # i18n-ok (names translated where drawn)

function Build-OptAlertsPanel($P) {
    $u = $script:UI
    $a = Add-Card $P '' 40 0 372 270
    $u.OptAlertOn = Add-Switch $a (Tx 'Alerts while playing') 17 18 340
    $u.OptAlertOn.Add_CheckedChanged({ if (-not $script:Loading) { Set-OptAlertField 'on' '' ([bool]$this.Checked); Sync-OptAlertsUi } })
    $u.OptAlertPreview = New-Object AlertPreview; $u.OptAlertPreview.SetBounds(22, 62, 328, 152); $a.Controls.Add($u.OptAlertPreview)
    $u.OptAlertPreview.R.Add((Tx 'Ping'), '112', ' ms')
    [void](Add-Text $a (Tx 'Top of the screen, max once per 30 s per value.') 22 230 328 20 8.5 'Muted')

    # one row per number: its own switch (on / off) and the level it alerts above
    $b = Add-Card $P '' 428 0 372 270
    [void](Add-Caption $b (Tx 'Alert when above') 22 20 300)
    $u.OptAlertChips = @{}; $u.OptAlertSliders = @{}
    $yy = 46
    foreach ($k in $script:OptAlertRows.Keys) {
        $d = $script:OptAlertDefaults[$k]
        $unit = $script:OptAlertRows[$k][2]
        $sw = Add-Switch $b $(switch ($k) { 'ping' { Tx 'Ping' } 'loss' { Tx 'Packet loss' } default { $script:OptAlertRows[$k][0] } }) 17 ($yy + 3) 150; $sw.Tag = $k
        $sw.Add_CheckedChanged({ if (-not $script:Loading) { Set-OptAlertField $this.Tag 'on' ([bool]$this.Checked); Sync-OptAlertsUi } })
        $u.OptAlertChips[$k] = $sw
        $fmt = [scriptblock]::Create($(if ($unit -eq '%') { "param(`$v) Tx '{0}%' `$v" } else { "param(`$v) `"`$v$unit`"" }))   # i18n-ok
        $row = Add-SliderRow $b '' 176 $yy 176 $d.min $d.top $fmt 10 64
        $row.Slider.Tag = $k
        $row.Slider.Add_ValueChanged({ if (-not $script:Loading) { Set-OptAlertField $this.Tag 'max' ([int]$this.Value) } })
        $u.OptAlertSliders[$k] = $row
        $yy += 54
    }
    Sync-OptAlertsUi
}

function Sync-OptAlertsUi {
    $u = $script:UI
    if (-not $u.OptAlertOn -or $u.OptAlertOn.IsDisposed) { return }
    $c = Get-OptAlertConfig
    $was = $script:Loading; $script:Loading = $true
    try {
        $u.OptAlertOn.Checked = [bool]$c.on
        foreach ($k in $script:OptAlertRows.Keys) {
            $u.OptAlertChips[$k].Checked = [bool]$c.$k.on
            Set-SliderRow $u.OptAlertSliders[$k] ([int]$c.$k.max)
            $en = [bool]($c.on -and $c.$k.on)
            $u.OptAlertSliders[$k].Slider.Enabled = $en
            $u.OptAlertSliders[$k].Label.ForeColor = if ($en) { [Th]::Text } else { [Th]::Muted }
            $u.OptAlertSliders[$k].Value.ForeColor = if ($en) { [Th]::Text } else { [Th]::Muted }
            # the row switches stay as they are while the master is off (dimmed green ones looked broken)
        }
    } finally { $script:Loading = $was }
}

# Shown over the game by Step-OptAlerts (Optimize.ps1). Never steals focus, click-through, hidden from capture in streamer mode.
function Show-OptAlertWindow($Rows) {
    if ($script:Headless) { return }
    if ((Test-Path Function:\Test-SafetyBlocked) -and (Test-SafetyBlocked 'otherOverlays')) { return }
    $w = $script:OptAlertWin
    if (-not $w -or $w.IsDisposed) { $w = New-Object AlertOverlay; $script:OptAlertWin = $w }
    $w.R.Clear()
    foreach ($r in @($Rows)) { $w.R.Add([string]$r.L, [string]$r.V, [string]$r.U) }
    $w.Flash()
}
function Close-OptAlertWindow { if ($script:OptAlertWin -and -not $script:OptAlertWin.IsDisposed) { $script:OptAlertWin.Close(); $script:OptAlertWin.Dispose() }; $script:OptAlertWin = $null }

# ---------- History tab ----------
function Build-OptHistoryPanel($P) {
    $u = $script:UI
    $a = Add-Card $P '' 40 0 446 420
    [void](Add-Caption $a (Tx 'Sessions') 22 20 200)
    $u.OptHistCount = Add-Text $a '' 224 20 200 18 8.5 'Muted'; $u.OptHistCount.TextAlign = 'TopRight'
    $u.OptHist = New-Object SessionList; $u.OptHist.SetBounds(12, 44, 422, 312)
    $u.OptHist.Empty = (Tx 'No sessions yet. One is saved each time the game closes.')
    $a.Controls.Add($u.OptHist)
    $u.OptHist.Add_MarksChanged({ Update-OptCompare })
    $u.OptHistClear = Add-Btn $a (Tx 'Clear') 22 372 94 36
    $u.OptHistClear.Add_Click({ Clear-OptHistory })

    $b = Add-Card $P '' 502 0 298 420
    [void](Add-Caption $b (Tx 'Compare') 22 20 200)
    # the table shows only once two sessions are marked (A and B = the badges in the list); one hint line before that
    $u.OptCmpHead = @(); $u.OptCmp = @{}; $u.OptCmpTable = @()
    foreach ($i in 0, 1) {
        $h = Add-Text $b '' (112 + 60 * $i) 44 60 18 9 'Text' -Bold; $h.Font = [Th]::H(9); $h.TextAlign = 'TopRight'; $h.Text = @('A', 'B')[$i]
        $u.OptCmpHead += $h; $u.OptCmpTable += $h
    }
    $u.OptCmpHint = Add-Text $b '' 22 52 254 40 9 'Muted'
    $y = 70
    foreach ($m in @(@('sec', (Tx 'Length')), @('fps', (Tx 'Average FPS')), @('low', (Tx '1% low')), @('ping', (Tx 'Ping')), @('cpu', (Tx 'Max CPU')), @('gpu', (Tx 'Max GPU')))) {
        $l = Add-Text $b $m[1] 22 $y 90 26 9 'Muted'; $l.TextAlign = 'MiddleLeft'
        $va = Add-Text $b '--' 112 $y 60 26 9.5 'Text'; $va.TextAlign = 'MiddleRight'
        $vb = Add-Text $b '--' 172 $y 60 26 9.5 'Text'; $vb.TextAlign = 'MiddleRight'
        $vd = Add-Text $b '' 232 $y 46 26 8.5 'Muted'; $vd.TextAlign = 'MiddleRight'
        $u.OptCmp[$m[0]] = @($va, $vb, $vd)
        $u.OptCmpTable += @($l, $va, $vb, $vd)
        $y += 34
    }
    [void](Add-Divider $b 22 322 254)
    $u.OptHistOn = Add-Switch $b (Tx 'Record sessions') 17 340 260
    Bind-Setting $u.OptHistOn 'optHistory'
    [void](Add-SwitchNote $b (Tx 'Keeps the last 50') $u.OptHistOn 200)
    $was = $script:Loading; $script:Loading = $true
    try { $u.OptHistOn.Checked = ConvertTo-StrictBool $(if ($null -eq (Get-OptSetting 'optHistory')) { $true } else { Get-OptSetting 'optHistory' }) } finally { $script:Loading = $was }
    Update-OptHistoryUi
}

function Format-OptLength([int]$Sec) {
    if ($Sec -lt 3600) { return (Tx '{0} min' ([Math]::Max(1, [int][Math]::Round($Sec / 60)))) }
    return (Tx '{0}h {1}' ([int][Math]::Floor($Sec / 3600)) ('{0:00}' -f [int][Math]::Floor(($Sec % 3600) / 60)))
}
function Get-OptSessionDate($S) { [datetime]::ParseExact($S.at, 'yyyy-MM-ddTHH:mm:ss', [Globalization.CultureInfo]::InvariantCulture) }
function Format-OptNum($V, [string]$Unit = '') { if ($null -eq $V -or [double]$V -lt 0) { return '--' }; return "$([Math]::Round([double]$V))$Unit" }

# Called by Add-OptSession (a session just ended) and when the tab is built.
function Update-OptHistoryUi {
    $u = $script:UI
    if (-not $u.OptHist -or $u.OptHist.IsDisposed) { return }
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $all = @(Read-OptSessions)
    [array]::Reverse($all)                                 # newest first
    $script:OptSessionsShown = $all
    $u.OptHist.Clear()
    foreach ($s in $all) {
        $d = Get-OptSessionDate $s
        $val = if ($s.fps -ge 0) { Tx '{0} FPS' ([Math]::Round($s.fps)) } elseif ($s.cpu -ge 0) { Tx 'CPU {0}%' ([Math]::Round($s.cpu)) } else { '' }
        $sub = if ($s.fps -ge 0 -and $s.low -ge 0) { Tx '1% low {0}' ([Math]::Round($s.low)) } elseif ($s.ping -ge 0) { Tx 'ping {0} ms' ([Math]::Round($s.ping)) } elseif ($s.gpu -ge 0) { Tx 'GPU {0}%' ([Math]::Round($s.gpu)) } else { '' }
        $u.OptHist.Add((Format-UiDate $d 'ddd d MMM  ·  HH:mm'), "$(if ($s.game -ceq 'Game') { Tx 'Game' } else { $s.game })  ·  $(Format-OptLength $s.sec)", $val, $sub, [double[]]@($s.spark))   # i18n-ok
    }
    if ($all.Count -ge 2) { $u.OptHist.Marks.Add(1); $u.OptHist.Marks.Add(0) }   # default: the last two (A older, B newer)
    $u.OptHist.Done()
    $u.OptHistCount.Text = if ($all.Count) { Tx '{0} of 50' $all.Count } else { '' }
    $u.OptHistClear.Enabled = ($all.Count -gt 0)
    Update-OptCompare
}

function Update-OptCompare {
    $u = $script:UI
    if (-not $u.OptCmp) { return }
    $mk = @($u.OptHist.Marks)
    $sA = if ($mk.Count -ge 1) { $script:OptSessionsShown[$mk[0]] } else { $null }
    $sB = if ($mk.Count -ge 2) { $script:OptSessionsShown[$mk[1]] } else { $null }
    $two = [bool]($sA -and $sB)
    foreach ($ctl in $u.OptCmpTable) { $ctl.Visible = $two }
    $u.OptCmpHint.Visible = -not $two
    $u.OptCmpHint.Text = if ($u.OptHist.Items.Count -ge 2) { Tx 'Pick two sessions on the left.' } else { Tx 'Needs two sessions.' }
    $good = [Drawing.Color]::FromArgb(96, 232, 150); $bad = [Drawing.Color]::FromArgb(255, 110, 110)
    foreach ($k in $u.OptCmp.Keys) {
        $c = $u.OptCmp[$k]
        $unit = switch ($k) { 'ping' { ' ms' } 'cpu' { '%' } 'gpu' { '%' } default { '' } }
        $fa = if ($sA) { if ($k -eq 'sec') { Format-OptLength $sA.sec } else { Format-OptNum $sA.$k $unit } } else { '--' }
        $fb = if ($sB) { if ($k -eq 'sec') { Format-OptLength $sB.sec } else { Format-OptNum $sB.$k $unit } } else { '--' }
        $c[0].Text = $fa; $c[1].Text = $fb; $c[2].Text = ''; $c[2].ForeColor = [Th]::Muted
        if ($sA -and $sB -and $k -ne 'sec' -and $sA.$k -ge 0 -and $sB.$k -ge 0) {
            $dv = [Math]::Round([double]$sB.$k - [double]$sA.$k)
            if ($dv -ne 0) {
                $c[2].Text = $(if ($dv -gt 0) { "+$dv" } else { "$dv" })
                $better = if ($k -in @('fps', 'low')) { $dv -gt 0 } else { $dv -lt 0 }
                $c[2].ForeColor = if ($better) { $good } else { $bad }
            }
        }
    }
}

function Clear-OptHistory {
    if (-not [Dlg2]::Confirm($script:Form, (Tx 'Clear the session history?'), (Tx 'All saved sessions are deleted. This can''t be undone.'), (Tx 'Clear'), $true)) { return }
    Clear-OptSessions
    Update-OptHistoryUi
}

# Every visible piece that shows these settings, after one changed elsewhere or its tab was opened.
function Sync-OptimizeUi { Sync-OptDnsUi; Sync-OptAppsUi; Sync-OptAlertsUi }

# ---------- Design check (-Shots): the Stats tabs Alerts / History / Live, the PC boost panel, the alert ----------
function Save-FormShotAs([string]$Dir, [string]$Name) {
    [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 200; [Windows.Forms.Application]::DoEvents()
    $bmp = New-Object Drawing.Bitmap $script:Form.Width, $script:Form.Height
    $script:Form.DrawToBitmap($bmp, (New-Object Drawing.Rectangle 0, 0, $script:Form.Width, $script:Form.Height))
    $bmp.Save((Join-Path $Dir "$Name.png"), [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
}

function Save-OptimizeShots([string]$Dir) {
    $u = $script:UI
    if (-not $script:Form) { return }
    if ($u.StTop -or (Test-Path Function:\Build-StatsPage)) {
        Show-Page 'Stats'
        if ($u.StTop) {
            foreach ($i in 1..3) { $u.StTop.SelectedIndex = $i; Save-FormShotAs $Dir ('Stats-' + $script:StatsTopNames[$i]) }
            $u.StTop.SelectedIndex = 0
        }
    }
    # the PC boost panel: on the Presets page when it hosts it (WP3), else in a panel of its own over the page
    if (Get-Command Build-PcBoostPanel -ErrorAction SilentlyContinue) {
        $host2 = $null
        try {
            Show-Page 'Optimization'
            [Windows.Forms.Application]::DoEvents()
            if (-not $u.BoostSw) {
                $script:Pages[$script:CurrentPage].Visible = $false   # the panel stands alone over the content
                $host2 = New-Object Windows.Forms.Panel; $host2.SetBounds(0, 0, $script:Content.Width, $script:Content.Height); $host2.BackColor = [Th]::Bg
                $script:Content.Controls.Add($host2); $host2.BringToFront()
                [void](Build-PcBoostPanel $host2)
            }
            Save-FormShotAs $Dir 'PcBoost'
        } catch { Write-Log WARN "PC boost shot: $($_.Exception.Message)" }
        finally { if ($host2) { $script:Content.Controls.Remove($host2); $host2.Dispose() } }
    }
    $r = New-Object AlertRenderer; $r.Add((Tx 'Ping'), '112', ' ms'); $r.Add((Tx 'Loss'), '10', '%')
    $p = $r.Picture(); $bmp = [Backdrop]::On($p, 0, 30); $bmp.Save((Join-Path $Dir 'alert.png'), [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose(); $p.Dispose()
}
