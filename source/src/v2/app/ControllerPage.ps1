# Controller test (a Tool), two tabs:
#  - Drift test, read left to right: Test (live sticks + 10-second test), Result (plain verdict: none / small /
#    strong, which stick, which way) and "Set in <active game>" (ONE dead zone number + Copy). Per-stick numbers and the
#    wear history are folded under Details. A short vibration test sits below.
#  - Response: dead zone / outer limit / curve per stick and trigger dead zone / press point, with a live graph. A pill
#    says it plainly: preview and FastConfig crosshair only (the game never receives these values). The main result is
#    the "For the game" card: the numbers to type into the game's own controller settings, with Copy.
# The drift COUNTER (software, for FastConfig's own crosshair) and the drift-fixing tools live on the Stick calibration page.
# Logic: src\core\PadDrift.ps1, maths src\ui\PadCurve.cs, drawing src\ui\PadDrift.cs. The pad is only READ (XInput);
# the vibration test is the one thing sent to the pad (never longer than 1 s, stopped when the page is left).
# -Shots / tests ($script:Headless): the real pad is never read nor vibrated; demo values are drawn instead.

$script:Meas = $null          # running test: @{ Start; Lx; Ly; Rx; Ry }
$script:PadEditStick = 'r'    # stick edited on the Response tab: 'l' or 'r'
$script:PadTuneDirty = $null  # time of the last unsaved change (saved ~0.6 s later by the page tick)
$script:PadTuneLoading = $false
$script:PadRumbleCalls = 0    # vibration requests (headless: counted, never sent)
$script:DriftVerdict = $null  # last verdict shown (Get-DriftVerdict), its Copy text feeds the Copy button
$script:PadWarn = [Drawing.Color]::FromArgb(240, 184, 80)
$script:DriftShown = $null    # last arguments of Show-DriftResult (redrawn when the page opens, the active game may have changed)

# Name of the game the numbers are for (the active game); 'your game' when none is known.
function Get-ControllerGameName {
    try { if (Get-Command Get-ActiveGame -ErrorAction SilentlyContinue) { $g = Get-ActiveGame; if ($g -and $g.Name) { return [string]$g.Name } } } catch { }
    return (Tx 'your game')
}

function Build-ControllerPage($pg) {
    $u = $script:UI
    [void](Add-PageHeader $pg (Tx 'Controller test'))
    $u.PcTips = New-Object TTip; $u.PcTips.AutoPopDelay = 15000; $u.PcTips.InitialDelay = 300
    $u.PcTabs = New-Object Segmented; $u.PcTabs.SetBounds(440, 26, 360, 36)
    foreach ($n in (Tx 'Drift test'), (Tx 'Response')) { [void]$u.PcTabs.Items.Add($n) }
    $pg.Controls.Add($u.PcTabs)
    $u.PcTabs.Add_SelectedChanged({ if ($script:UI.PcTabs.SelectedIndex -ge 0) { Show-ControllerTab $script:UI.PcTabs.SelectedIndex } })
    $u.PcPanels = @()
    foreach ($i in 0, 1) {
        $p = New-Object Windows.Forms.Panel
        $p.SetBounds(0, 96, 840, 548); $p.BackColor = $pg.BackColor; $p.Visible = ($i -eq 0)
        $pg.Controls.Add($p); $u.PcPanels += $p
    }
    Build-DriftPanel $u.PcPanels[0]
    Build-ResponsePanel $u.PcPanels[1]
    $u.PcTabs.SetSelectedSilently(0)

    # the vibration never outlives the page: page hidden, window closing
    $pg.Add_VisibleChanged({ if (-not $this.Visible) { Stop-PadVibration } else { Update-ControllerGameText }; Sync-PadTick })
    if ($script:Form) { $script:Form.Add_FormClosing({ Stop-PadVibration }); $script:Form.Add_VisibleChanged({ Sync-PadTick }); $script:Form.Add_Resize({ Sync-PadTick }) }

    # the controller is read (33 ms) only while this page is on screen: page left, window hidden or minimised = stopped
    $u.PadTick = New-Object Windows.Forms.Timer; $u.PadTick.Interval = 33
    $u.PadTick.Add_Tick({ Update-PadLive })
    $u.PadPage = $pg
    Sync-PadTick
    Update-DriftHistoryUi
    Show-LastDriftResult
}

function Build-DriftPanel($p) {
    $u = $script:UI
    $l = Add-Card $p '' 40 0 372 444
    [void](Add-Caption $l (Tx 'Test') 22 20 300)
    $u.StickL = New-Object DriftStick; $u.StickL.SetBounds(22, 46, 150, 176); $u.StickL.Title = (Tx 'Left stick'); $l.Controls.Add($u.StickL)
    $u.StickR = New-Object DriftStick; $u.StickR.SetBounds(200, 46, 150, 176); $u.StickR.Title = (Tx 'Right stick'); $l.Controls.Add($u.StickR)
    $u.PadStatus = Add-Text $l (Tx 'Looking for a controller...') 22 232 328 22 9.5 'Muted'
    $u.MeasureBtn = Add-PrimaryBtn $l (Tx 'Measure drift (10 s)') 22 270 328 46
    $u.MeasureBtn.Add_Click({ Start-DriftTest })
    [void](Add-Text $l (Tx 'Lay it flat, hands off the sticks.') 22 332 328 40 9.5 'Muted')
    [void](Add-Text $l (Tx 'Xbox and XInput controllers. PlayStation pads need Steam Input or DS4Windows.') 22 398 328 36 8.5 'Muted')

    # Result + Set in <game>; the per-stick numbers and the history fold under Details (same card, swapped)
    $r = Add-Card $p '' 428 0 372 444
    $u.DriftCap = Add-Caption $r (Tx 'Result') 22 20 210
    $u.DriftMore = Add-Btn $r (Tx 'Details') 238 12 112 30 -Flat
    $u.DriftMore.Add_Click({ Switch-DriftDetails })
    $m = New-Object Windows.Forms.Panel; $m.SetBounds(1, 44, 370, 392); $m.BackColor = [Th]::Card; $r.Controls.Add($m); $u.DriftMain = $m
    $u.DriftVerdict = Add-Text $m (Tx 'No test yet') 21 2 328 28 13 'Muted' -Bold
    $u.DriftLine = Add-Text $m '' 21 34 328 56 9.5 'Text'
    $u.DriftSetDiv = Add-Divider $m 21 110 328
    $u.DriftSetCap = Add-Caption $m (Tx 'Set in {0}' (Get-ControllerGameName)) 21 126 328
    $u.DriftZoneFor = Add-Text $m (Tx 'Dead zone') 21 152 200 18 9 'Muted'
    $u.DriftZone = Add-Text $m '-' 18 170 204 56 30 'Muted' -Bold
    $u.DriftCopy = Add-Btn $m (Tx 'Copy') 228 180 122 38; $u.DriftCopy.Enabled = $false
    $u.DriftCopy.Add_Click({ Copy-DriftZone })
    $u.DriftHint = Add-Text $m '' 21 234 328 40 9 'Muted'
    $u.PcTips.SetToolTip($u.DriftCopy, (Tx 'Copies the dead zone number to set in the game.'))
    $u.DriftTrendDiv = Add-Divider $m 21 300 328
    $u.DriftTrend = Add-Text $m '' 21 314 328 40 9 'Muted'

    $d = New-Object Windows.Forms.Panel; $d.SetBounds(1, 44, 370, 392); $d.BackColor = [Th]::Card; $d.Visible = $false; $r.Controls.Add($d); $u.DriftDetail = $d
    $u.DriftL = Add-Text $d (Tx 'Left stick: not measured yet.') 21 2 328 56 9.5 'Text'
    $u.DriftR = Add-Text $d (Tx 'Right stick: not measured yet.') 21 62 328 56 9.5 'Text'
    [void](Add-Divider $d 21 128 328)
    [void](Add-Caption $d (Tx 'History') 21 140 300)
    $u.DriftHist = Add-Text $d (Tx 'Each test is saved to show how a stick wears over time.') 21 166 328 80 9.5 'Muted'
    $cb = Add-Btn $d (Tx 'Clear history') 21 252 130 34; $cb.Add_Click({ Clear-PadHistory })
    [void](Add-Divider $d 21 304 328)
    [void](Add-Text $d (Tx "FastConfig only reads the pad: it can't hide drift by itself. The dead zone in the game does.") 21 316 328 40 8.5 'Muted')

    $v = Add-Card $p '' 40 460 760 80
    [void](Add-Caption $v (Tx 'Vibration') 22 31 90)
    $u.PcVibL = Add-SliderRow $v (Tx 'Left motor') 130 6 440 0 100 { param($x) Format-Pct $x } 110 56
    $u.PcVibR = Add-SliderRow $v (Tx 'Right motor') 130 40 440 0 100 { param($x) Format-Pct $x } 110 56
    Set-SliderRow $u.PcVibL 60; Set-SliderRow $u.PcVibR 60
    $u.PcVibBtn = Add-Btn $v (Tx 'Test vibration') 614 22 124 36
    $u.PcVibBtn.Add_Click({ Invoke-PadVibrationTest })
}

function Build-ResponsePanel($p) {
    $u = $script:UI
    # what this tab is, in one look: a pill + one precise line (the full story in the tooltip)
    $u.PcPill = New-Object InfoPill; $u.PcPill.Text = (Tx 'Preview only'); $u.PcPill.Location = New-Object Drawing.Point 40, 0
    $u.PcPill.FitWidth(); $p.Controls.Add($u.PcPill)
    $why = Tx "FastConfig only READS the controller. Nothing here reaches the game.`nThese values shape the stick for this preview and for FastConfig's own crosshair follow (switch below).`nTo change the game, type the numbers from 'For the game' into its controller settings."
    $u.PcTips.SetToolTip($u.PcPill, $why)

    $a = Add-Card $p '' 40 36 372 376
    $u.PcStickSel = New-Object Segmented; $u.PcStickSel.SetBounds(22, 16, 328, 36)
    foreach ($n in (Tx 'Left stick'), (Tx 'Right stick')) { [void]$u.PcStickSel.Items.Add($n) }
    $a.Controls.Add($u.PcStickSel)
    $u.PcStickSel.Add_SelectedChanged({ if ($script:UI.PcStickSel.SelectedIndex -ge 0) { $script:PadEditStick = @('l', 'r')[$script:UI.PcStickSel.SelectedIndex]; Sync-ResponseUi } })
    $u.PcGraph = New-Object CurveGraph; $u.PcGraph.SetBounds(22, 62, 328, 130); $a.Controls.Add($u.PcGraph)
    $u.PcIn = Add-SliderRow $a (Tx 'Dead zone') 22 200 328 0 40 { param($x) Format-Pct $x } 104 90
    $u.PcOut = Add-SliderRow $a (Tx 'Outer limit') 22 236 328 50 100 { param($x) Format-Pct $x } 104 90
    $u.PcCurve = Add-SliderRow $a (Tx 'Curve') 22 272 328 -100 100 { param($x) Format-PadCurve $x } 104 90
    foreach ($row in $u.PcIn, $u.PcOut, $u.PcCurve) { $row.Slider.Add_ValueChanged({ Update-PadTuneFromUi }) }
    $u.PcPresets = New-Object Segmented; $u.PcPresets.SetBounds(22, 318, 328, 36); $u.PcPresets.Font = [Th]::H(8.5)
    foreach ($n in $script:PadPresetNames) { [void]$u.PcPresets.Items.Add((Tx $n -C pad)) }
    $a.Controls.Add($u.PcPresets)
    $u.PcPresets.Add_SelectedChanged({ $i = $script:UI.PcPresets.SelectedIndex; if ($i -ge 0 -and -not $script:PadTuneLoading) { Set-PadPresetUi $script:PadPresetNames[$i] } })

    $b = Add-Card $p '' 428 36 372 376
    [void](Add-Caption $b (Tx 'Preview') 22 18 120)
    $u.PcStick = New-Object DriftStick; $u.PcStick.SetBounds(22, 38, 124, 140); $u.PcStick.Title = (Tx 'Right stick'); $b.Controls.Add($u.PcStick)
    [void](Add-Text $b (Tx 'Input (ring)') 180 50 160 18 9 'Muted')
    $u.PcRaw = Add-Text $b (Format-Pct 0) 180 68 160 34 18 'Text' -Bold
    [void](Add-Text $b (Tx 'Output (dot)') 180 108 160 18 9 'Muted')
    $u.PcShaped = Add-Text $b (Format-Pct 0) 180 126 160 34 18 'Text' -Bold
    $u.PcCross = Add-Switch $b (Tx 'Crosshair follows shaped stick') 22 188 328
    $u.PcCross.Add_CheckedChanged({ if (-not $script:PadTuneLoading) { Update-PadTuneFromUi } })
    $u.PcTips.SetToolTip($u.PcCross, (Tx 'The crosshair overlay follows the shaped stick (on) or the raw stick (off).'))
    [void](Add-Divider $b 22 228 328)
    [void](Add-Caption $b (Tx 'Triggers') 22 238 120)
    $u.PcTrig = New-Object TriggerBars; $u.PcTrig.SetBounds(22, 258, 328, 48); $b.Controls.Add($u.PcTrig)
    $u.PcTDead = Add-SliderRow $b (Tx 'Dead zone') 22 306 328 0 40 { param($x) Format-Pct $x } 104 70
    $u.PcTPress = Add-SliderRow $b (Tx 'Press at') 22 338 328 5 95 { param($x) Format-Pct $x } 104 70
    foreach ($row in $u.PcTDead, $u.PcTPress) { $row.Slider.Add_ValueChanged({ Update-PadTuneFromUi }) }

    # the main result of this tab: what to type into the game, big, with Copy
    $c = Add-Card $p '' 40 424 760 120
    [void](Add-Caption $c (Tx 'For the game') 22 14 120)
    $u.PcForNote = Add-Text $c (Tx 'Type these into the controller settings of {0}.' (Get-ControllerGameName)) 124 14 480 18 8.5 'Muted'
    $u.PcTiles = @()
    for ($i = 0; $i -lt 4; $i++) {
        $x = 22 + $i * 146
        $t = [pscustomobject]@{
            Label = Add-Text $c '' $x 40 140 18 9 'Muted'
            Value = Add-Text $c '' ($x - 2) 58 142 30 16 'Text' -Bold
            Sub   = Add-Text $c '' $x 90 140 18 8 'Muted'
        }
        $u.PcTiles += $t
    }
    $u.PcCopy = Add-PrimaryBtn $c (Tx 'Copy values') 612 50 126 40
    $u.PcCopy.Add_Click({ Copy-PadSummary })
    $u.PcTips.SetToolTip($u.PcCopy, (Tx 'Copies these values as text, to keep next to the game settings.'))
    Sync-ResponseUi
}

function Show-ControllerTab([int]$Index) {
    $u = $script:UI
    for ($i = 0; $i -lt $u.PcPanels.Count; $i++) { $u.PcPanels[$i].Visible = ($i -eq $Index) }
    if ($Index -ne 0) { Stop-PadVibration }
    if ($Index -eq 1) { Sync-ResponseUi }
}

# Sliders, graph and summary from the saved tune (handlers muted).
function Sync-ResponseUi {
    $u = $script:UI; if (-not $u.PcIn) { return }
    $t = Get-PadTune; $s = $script:PadEditStick
    $script:PadTuneLoading = $true
    try {
        $u.PcStickSel.SetSelectedSilently($(if ($s -eq 'l') { 0 } else { 1 }))
        Set-SliderRow $u.PcIn ([int]$t."$($s)In"); Set-SliderRow $u.PcOut ([int]$t."$($s)Out"); Set-SliderRow $u.PcCurve ([int]$t."$($s)Curve")
        Set-SliderRow $u.PcTDead ([int]$t.tDead); Set-SliderRow $u.PcTPress ([int]$t.tPress)
        $u.PcPresets.SetSelectedSilently([Array]::IndexOf([string[]]$script:PadPresetNames, [string]$t.preset))
        $u.PcCross.Checked = [bool]$t.cross
    } finally { $script:PadTuneLoading = $false }
    Update-ResponseViews $t
}

function Update-ResponseViews($Tune) {
    $u = $script:UI; $s = $script:PadEditStick
    $u.PcGraph.SetTune([single]($Tune."$($s)In" / 100.0), [single]($Tune."$($s)Out" / 100.0), [int]$Tune."$($s)Curve")
    $u.PcStick.Title = if ($s -eq 'l') { Tx 'Left stick' } else { Tx 'Right stick' }
    $u.PcStick.DeadZone = [single]($Tune."$($s)In" / 100.0); $u.PcStick.Outer = [single]($Tune."$($s)Out" / 100.0); $u.PcStick.Invalidate()
    $u.PcTrig.SetTune([single]($Tune.tDead / 100.0), [single]($Tune.tPress / 100.0))
    Update-PadGameTiles $Tune
}

# "For the game" tiles (Label / big Value / small note).
function Update-PadGameTiles($Tune = $null) {
    $u = $script:UI; if (-not $u.PcTiles) { return }
    $v = @(Get-PadGameValues $Tune)
    for ($i = 0; $i -lt $u.PcTiles.Count -and $i -lt $v.Count; $i++) {
        $t = $u.PcTiles[$i]; $t.Label.Text = $v[$i].Label; $t.Value.Text = $v[$i].Value; $t.Sub.Text = $v[$i].Sub
    }
}

# A slider / switch moved: the tune is updated at once (crosshair included) and saved a moment later.
function Update-PadTuneFromUi {
    if ($script:PadTuneLoading) { return }
    $u = $script:UI; $s = $script:PadEditStick
    $t = Get-PadTune
    $t."$($s)In" = $u.PcIn.Slider.Value; $t."$($s)Out" = $u.PcOut.Slider.Value; $t."$($s)Curve" = $u.PcCurve.Slider.Value
    $t.tDead = $u.PcTDead.Slider.Value; $t.tPress = $u.PcTPress.Slider.Value; $t.cross = [bool]$u.PcCross.Checked
    $t.preset = 'Custom'   # i18n-ok
    $t = Set-PadTune $t -NoSave
    $script:PadTuneDirty = Get-Date
    $script:PadTuneLoading = $true
    try {
        $u.PcPresets.SetSelectedSilently(-1)
        # clamping (outer at least 10 above the dead zone, press point above the trigger dead zone) shows on the sliders
        if ($u.PcOut.Slider.Value -ne $t."$($s)Out") { Set-SliderRow $u.PcOut ([int]$t."$($s)Out") }
        if ($u.PcTPress.Slider.Value -ne $t.tPress) { Set-SliderRow $u.PcTPress ([int]$t.tPress) }
    } finally { $script:PadTuneLoading = $false }
    Update-ResponseViews $t
}

function Set-PadPresetUi([string]$Name) {
    [void](Set-PadTune (Get-PadPresetTune $Name))
    Sync-ResponseUi
}

function Copy-PadSummary {
    $txt = Get-PadGameSummary
    if ($script:Headless) { $script:PadCopied = $txt; Show-Toast (Tx 'Values copied') 1; return }
    try { [Windows.Forms.Clipboard]::SetText($txt); Show-Toast (Tx 'Values copied') 1 } catch { Show-Toast (Tx 'Could not copy the values') 2 }
}

# Drift tab: the one dead zone number of the last result.
function Copy-DriftZone {
    $v = $script:DriftVerdict; if (-not $v -or -not $v.Copy) { return }
    if ($script:Headless) { $script:PadCopied = $v.Copy; Show-Toast (Tx 'Dead zone copied') 1; return }
    try { [Windows.Forms.Clipboard]::SetText($v.Copy); Show-Toast (Tx 'Dead zone copied') 1 } catch { Show-Toast (Tx 'Could not copy') 2 }
}

# Result card: verdict view <-> details view (per-stick numbers, history).
function Switch-DriftDetails([object]$Open = $null) {
    $u = $script:UI
    $show = if ($null -ne $Open) { [bool]$Open } else { -not $u.DriftDetail.Visible }
    $u.DriftDetail.Visible = $show; $u.DriftMain.Visible = -not $show
    $u.DriftMore.Text = if ($show) { Tx 'Back to result' } else { Tx 'Details' }; $u.DriftMore.Invalidate()
}

function Get-DriftLevelColor([string]$Level) {
    switch ($Level) { 'none' { return [Th]::Ok } 'small' { return $script:PadWarn } 'strong' { return [Th]::Bad } default { return [Th]::Text } }
}

# Under the result: how the drifting (or else the right) stick evolved, when at least two tests exist.
function Update-DriftTrendLine {
    $u = $script:UI; if (-not $u.DriftTrend) { return }
    $v = $script:DriftVerdict
    $first = if ($v -and $v.ZoneFor -eq 'Left stick') { 'Left' } else { 'Right' }
    $t = Get-DriftTrend $first; if (-not $t) { $t = Get-DriftTrend $(if ($first -eq 'Left') { 'Right' } else { 'Left' }) }
    $u.DriftTrend.Text = $t; $u.DriftTrendDiv.Visible = [bool]$t
}

# On opening: the last saved test, so the verdict is there without testing again.
function Show-LastDriftResult {
    $h = @(Get-PadHistory); if (-not $h.Count) { Show-DriftResult $null $null; return }
    $e = $h[$h.Count - 1]
    $mk = { param($pct, $dir, $z) if ($null -eq $pct) { return $null }; $v = if ($pct -lt 3) { 'Healthy' } elseif ($pct -lt 8) { 'Light drift' } elseif ($pct -lt 15) { 'Strong drift' } else { 'Heavy drift' }   # i18n-ok (verdict ids, translated by Get-DriftAdvice)
        [pscustomobject]@{ Percent = [double]$pct; Direction = [string]$dir; DeadZone = $(if ($null -ne $z) { [int]$z } else { 0 }); Verdict = $v } }
    $when = try { Format-UiDate ([datetime]$e.date) 'd MMM' } catch { '' }   # i18n-ok
    Show-DriftResult (& $mk $e.l $e.ld $e.lz) (& $mk $e.r $e.rd $e.rz) $when
}

# The page opens: the captions name the game that is active now.
function Update-ControllerGameText {
    $u = $script:UI; if (-not $u.PcForNote) { return }
    $u.PcForNote.Text = Tx 'Type these into the controller settings of {0}.' (Get-ControllerGameName)
    $d = $script:DriftShown
    if ($d -and $u.DriftSetCap) { Show-DriftResult $d[0] $d[1] ([string]$d[2]) }
}

# Verdict view from the two stick statistics ($null = not measured). UI only: nothing saved.
function Show-DriftResult($Left, $Right, [string]$When = '') {
    $u = $script:UI
    $script:DriftShown = @($Left, $Right, $When)
    $game = Get-ControllerGameName
    $u.DriftSetCap.Text = Tx 'Set in {0}' $game
    $u.DriftCap.Text = if ($When) { Tx 'Result (last test, {0})' $When } else { Tx 'Result' }
    $v = Get-DriftVerdict $Left $Right; $script:DriftVerdict = $v
    $u.DriftVerdict.Text = if ($v.Level -eq 'unknown') { Tx 'No test yet' } else { $v.Title }
    $u.DriftVerdict.ForeColor = if ($v.Level -eq 'unknown') { [Th]::Muted } else { Get-DriftLevelColor $v.Level }
    # before any test: just 'No test yet', no empty number, dead button or second sentence
    $known = ($v.Level -ne 'unknown')
    $u.DriftLine.Text = if ($known) { $v.Line } else { '' }
    foreach ($x in $u.DriftSetDiv, $u.DriftSetCap, $u.DriftZoneFor, $u.DriftZone, $u.DriftCopy, $u.DriftHint, $u.DriftMore) { $x.Visible = $known }
    if ($null -eq $v.Zone) {
        $u.DriftZoneFor.Text = (Tx 'Dead zone'); $u.DriftZone.Text = '-'; $u.DriftZone.Font = [Th]::H(30); $u.DriftZone.ForeColor = [Th]::Muted
        $u.DriftHint.Text = ''; $u.DriftHint.ForeColor = [Th]::Muted
    } elseif ($v.Zone -eq 0) {
        $u.DriftZoneFor.Text = (Tx 'Dead zone'); $u.DriftZone.Text = (Tx 'No change'); $u.DriftZone.Font = [Th]::H(22); $u.DriftZone.ForeColor = [Th]::Text
        $u.DriftHint.Text = (Tx 'Keep your current dead zone in {0}.' $game); $u.DriftHint.ForeColor = [Th]::Muted
    } else {
        $u.DriftZoneFor.Text = $(switch ($v.ZoneFor) { 'Both sticks' { Tx 'Dead zone, both sticks' } 'Left stick' { Tx 'Dead zone, left stick' } default { Tx 'Dead zone, right stick' } }); $u.DriftZone.Text = (Format-Pct $v.Zone); $u.DriftZone.Font = [Th]::H(30); $u.DriftZone.ForeColor = [Th]::Text
        if ($v.Note) { $u.DriftHint.Text = $v.Note; $u.DriftHint.ForeColor = [Th]::Bad }
        else { $u.DriftHint.Text = (Tx "In {0}'s controller settings, set the dead zone to this value or higher." $game); $u.DriftHint.ForeColor = [Th]::Muted }
    }
    $u.DriftCopy.Enabled = [bool]$v.Copy; $u.DriftCopy.Invalidate()
    $u.DriftL.Text = if ($Left) { Get-DriftAdvice $Left 'Left' $game } else { Tx 'Left stick: not measured yet.' }
    $u.DriftR.Text = if ($Right) { Get-DriftAdvice $Right 'Right' $game } else { Tx 'Right stick: not measured yet.' }
    foreach ($p in @(@($u.DriftL, $Left), @($u.DriftR, $Right), @($u.StickL, $Left), @($u.StickR, $Right))) {
        $c = Get-DriftLevelColor (Get-DriftLevel $p[1])
        if ($p[0] -is [Windows.Forms.Label]) { $p[0].ForeColor = $c } elseif ($p[1]) { $p[0].MeanColor = $c }
    }
    Update-DriftTrendLine
    foreach ($p in @(@($u.StickL, $Left), @($u.StickR, $Right))) {
        if ($p[1] -and $p[1].PSObject.Properties['MeanX']) { $p[0].HasMean = $true; $p[0].MeanX = [single]$p[1].MeanX; $p[0].MeanY = [single]$p[1].MeanY; $p[0].DeadZone = [single]($p[1].DeadZone / 100.0) }
        else { $p[0].HasMean = $false; $p[0].DeadZone = 0 }
        $p[0].Invalidate()
    }
}

# --- vibration ---
function Invoke-PadVibrationTest {
    $u = $script:UI
    $l = [int]$u.PcVibL.Slider.Value; $r = [int]$u.PcVibR.Slider.Value
    if ($l -eq 0 -and $r -eq 0) { Show-Toast (Tx 'Both motors are at 0%') 2; return }
    $script:PadRumbleCalls++
    if ($script:Headless) { return }   # tests / screenshots: nothing is sent to a real pad
    if (-not [PadProbe]::Rumble($l, $r, 1000)) { Show-Toast (Tx 'No controller found. Plug one in first.') 2 }
}

function Stop-PadVibration {
    if ($script:Headless) { return }
    if ('PadProbe' -as [type]) { try { [PadProbe]::StopRumble() } catch { } }
}

# --- live view (both tabs) ---
function Read-PadState {
    if ($script:Headless) {   # demo values for screenshots and tests: the real pad is never read
        return [pscustomobject]@{ Ok = $true; Demo = $true; Lx = 0.12; Ly = 0.38; Rx = 0.52; Ry = 0.28; LT = 0.32; RT = 0.74 }
    }
    $lx = [single]0; $ly = [single]0; $rx = [single]0; $ry = [single]0
    if (-not [PadProbe]::Read([ref]$lx, [ref]$ly, [ref]$rx, [ref]$ry)) { return [pscustomobject]@{ Ok = $false } }
    return [pscustomobject]@{ Ok = $true; Demo = $false; Lx = $lx; Ly = $ly; Rx = $rx; Ry = $ry; LT = [PadProbe]::LastLT; RT = [PadProbe]::LastRT }
}

function Sync-PadTick {
    $u = $script:UI; if (-not $u.PadTick) { return }
    $want = $u.PadPage -and $u.PadPage.Visible -and $script:Form -and $script:Form.Visible -and $script:Form.WindowState -ne 'Minimized'
    if ($want) { if (-not $u.PadTick.Enabled) { $u.PadTick.Start() } }
    else {
        if ($u.PadTick.Enabled) { $u.PadTick.Stop(); if (-not $script:Headless -and ('PadProbe' -as [type]) -and [PadProbe]::Rumbling) { Stop-PadVibration } }
        if ($script:PadTuneDirty) { $script:PadTuneDirty = $null; Save-Store }   # a tuning change still waiting is saved now
    }
}
function Set-PadStatusText([string]$t) {
    $l = $script:UI.PadStatus
    if ($l -and $l.Text -ne $t) { $l.Text = $t }   # assigning the same text still repaints: only when it changes
}
function Update-PadLive {
    $u = $script:UI
    if ($script:PadTuneDirty -and ((Get-Date) - $script:PadTuneDirty).TotalMilliseconds -gt 600) { $script:PadTuneDirty = $null; Save-Store }
    if (-not $u.StickL -or $script:CurrentPage -ne 'Controller' -or -not $script:Form.Visible -or $script:Form.WindowState -eq 'Minimized') {
        if (-not $script:Headless -and ('PadProbe' -as [type]) -and [PadProbe]::Rumbling) { Stop-PadVibration }
        return
    }
    $st = Read-PadState
    if (-not $st.Ok) {
        $u.StickL.SetLive(0, 0); $u.StickR.SetLive(0, 0)
        Set-PadStatusText (Tx 'No controller found. Plug one in (or switch it on).')
        if ($script:Meas) { Stop-DriftTest (Tx 'Controller disconnected: test cancelled.') }
        return
    }
    if ($u.PcPanels -and $u.PcPanels[1].Visible) { Update-ResponseLive $st; return }
    $u.StickL.SetLive($st.Lx, $st.Ly); $u.StickR.SetLive($st.Rx, $st.Ry)
    if (-not $script:Meas) {
        Set-PadStatusText $(if ($st.Demo) { Tx 'Demo values (the controller is not read here).' } else { Tx 'Controller connected (slot {0}).' ([PadProbe]::Slot + 1) })
        return
    }
    $m = $script:Meas
    $m.Lx.Add([double]$st.Lx); $m.Ly.Add([double]$st.Ly); $m.Rx.Add([double]$st.Rx); $m.Ry.Add([double]$st.Ry)
    $left = 10 - [int]((Get-Date) - $m.Start).TotalSeconds
    if ($left -le 0) { Complete-DriftTest } else {
        $mt = Tx 'Measuring... {0} s' $left
        if ($u.MeasureBtn.Text -ne $mt) { $u.MeasureBtn.Text = $mt; $u.MeasureBtn.Invalidate() }
        # live value: how far each stick is from centre right now (leave the sticks alone: it should read near 0)
        $lm = [Math]::Sqrt([double]$st.Lx * $st.Lx + [double]$st.Ly * $st.Ly); $rm = [Math]::Sqrt([double]$st.Rx * $st.Rx + [double]$st.Ry * $st.Ry)
        Set-PadStatusText (Tx 'Measuring: left {0:0.0}%, right {1:0.0}% from centre. Do not touch the sticks. ({2} samples)' ($lm * 100) ($rm * 100) $m.Lx.Count)
    }
}

function Update-ResponseLive($St) {
    $u = $script:UI
    $x = if ($script:PadEditStick -eq 'l') { [single]$St.Lx } else { [single]$St.Rx }
    $y = if ($script:PadEditStick -eq 'l') { [single]$St.Ly } else { [single]$St.Ry }
    $tune = if ($script:PadEditStick -eq 'l') { [PadCurve]::Left } else { [PadCurve]::Right }
    if (-not [PadCurve]::Ready) { Sync-PadTune }
    $o = [PadCurve]::Shape($x, $y, $tune)
    $u.PcStick.SetLive($x, $y); $u.PcStick.SetShaped($o.X, $o.Y)
    $raw = [Math]::Min(1.0, [Math]::Sqrt($x * $x + $y * $y)); $sh = [Math]::Sqrt($o.X * $o.X + $o.Y * $o.Y)
    $u.PcGraph.SetLive([single]$raw)
    $rt = Format-Pct ([Math]::Round($raw * 100)); $stx = Format-Pct ([Math]::Round($sh * 100))
    if ($u.PcRaw.Text -ne $rt) { $u.PcRaw.Text = $rt }
    if ($u.PcShaped.Text -ne $stx) { $u.PcShaped.Text = $stx }
    $u.PcTrig.SetLive([single]$St.LT, [single]$St.RT)
}

# --- drift test ---
function Start-DriftTest {
    $u = $script:UI
    if (-not (Read-PadState).Ok) { Show-Toast (Tx 'No controller found. Plug one in first.') 2; return }
    $script:Meas = @{ Start = Get-Date; Lx = (New-Object Collections.Generic.List[double]); Ly = (New-Object Collections.Generic.List[double]); Rx = (New-Object Collections.Generic.List[double]); Ry = (New-Object Collections.Generic.List[double]) }
    $u.MeasureBtn.Enabled = $false; $u.MeasureBtn.Text = (Tx 'Measuring... {0} s' 10)
    foreach ($s in $u.StickL, $u.StickR) { $s.HasMean = $false; $s.DeadZone = 0 }
}

function Stop-DriftTest([string]$Message) {
    $u = $script:UI; $script:Meas = $null
    $u.MeasureBtn.Enabled = $true; $u.MeasureBtn.Text = (Tx 'Measure drift (10 s)'); $u.MeasureBtn.Invalidate()
    if ($Message) { Show-Toast $Message 2 }
}

function Complete-DriftTest {
    $u = $script:UI; $m = $script:Meas
    $sl = Get-DriftStats $m.Lx.ToArray() $m.Ly.ToArray(); $sr = Get-DriftStats $m.Rx.ToArray() $m.Ry.ToArray()
    Stop-DriftTest ''
    # a drifting stick sits off-centre but steady: a large spread means someone touched the pad
    if (($sl -and $sl.Noise -gt 6) -or ($sr -and $sr.Noise -gt 6)) { Show-Toast (Tx 'The stick moved during the test. Put the controller down and repeat.') 2; return }
    Show-DriftResult $sl $sr; Switch-DriftDetails $false
    Add-PadHistory $sl $sr
    Update-DriftHistoryUi
    Update-PadGameTiles
    Show-Toast (Tx 'Drift test done') 1
}

function Update-DriftHistoryUi {
    $u = $script:UI; if (-not $u.DriftHist) { return }
    $lines = @(@(Get-DriftTrend 'Left'), @(Get-DriftTrend 'Right')) | Where-Object { $_ }
    $n = @(Get-PadHistory).Count
    Update-DriftTrendLine
    $u.DriftHist.Text = if ($lines) { ($lines -join "`n") + "`n" + (Tx '({0} tests saved)' $n) } elseif ($n -eq 1) { Tx 'One test saved. Test again later to see the trend.' } else { Tx 'Each test is saved to show how a stick wears over time.' }
}

function Clear-PadHistory {
    if (-not [Dlg2]::Confirm($script:Form, (Tx 'Clear the history?'), (Tx 'The saved drift measures are deleted.'), (Tx 'Clear'), $true)) { return }
    $script:Store.settings.padHistory = @(); Save-Store; Update-DriftHistoryUi
    Update-PadGameTiles; Show-LastDriftResult
}

# -Shots: a drift result (synthetic samples, nothing saved), its details, and the Response tab as their own pictures.
function Save-ControllerShots([string]$Dir) {
    $u = $script:UI
    Show-Page 'Controller'; if (-not $u.PcTabs) { return }
    $snap = {
        param($Name)
        [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 200; [Windows.Forms.Application]::DoEvents()
        $bmp = New-Object Drawing.Bitmap $script:Form.Width, $script:Form.Height
        $script:Form.DrawToBitmap($bmp, (New-Object Drawing.Rectangle 0, 0, $script:Form.Width, $script:Form.Height))
        $bmp.Save((Join-Path $Dir $Name), [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
    }
    $rest = 1..120 | ForEach-Object { 0.0 }
    $sl = Get-DriftStats $rest $rest
    $sr = Get-DriftStats (1..120 | ForEach-Object { -0.045 + (($_ % 5) - 2) * 0.002 }) (1..120 | ForEach-Object { 0.05 + (($_ % 3) - 1) * 0.002 })
    Show-DriftResult $sl $sr; & $snap 'Controller-Result.png'
    Show-DriftResult $sl $null; & $snap 'Controller-Result-none.png'
    Show-DriftResult $sl $sr; Switch-DriftDetails $true; & $snap 'Controller-Details.png'
    Switch-DriftDetails $false; Show-DriftResult $null $null
    $u.PcTabs.SelectedIndex = 1; & $snap 'Controller-Response.png'
    $u.PcTabs.SelectedIndex = 0
    if (Get-Command Save-ToolsPagesShots -ErrorAction SilentlyContinue) { Save-ToolsPagesShots $Dir }
}

# -Shots: the other WP8 tool pages that the page list does not reach with data (Stick calibration, Extra tools, a filled
# Sensitivity converter, the Sharing page). Nothing is read from a pad, no browser, no clipboard.
function Save-ToolsPagesShots([string]$Dir) {
    if (-not (Get-Command Save-FormShot -ErrorAction SilentlyContinue)) { return }
    $u = $script:UI
    foreach ($n in 'Sticks', 'ExtraTools') {
        if (-not (Get-Command ([string]$script:AllPages[$n]) -ErrorAction SilentlyContinue)) { continue }
        Show-Page $n; [Windows.Forms.Application]::DoEvents(); Save-FormShot $Dir "Tool-$n"   # i18n-ok
    }
    if ($u.SensFromGame -or (Get-Command Build-SensitivityPage -ErrorAction SilentlyContinue)) {
        Show-Page 'Sensitivity'
        if ($u.SensFromGame) {
            $u.SensFromGame.SelectedIndex = 2; $u.SensToGame.SelectedIndex = 1; $u.SensIn.Text = '0.4'; Update-SensitivityUi
            [Windows.Forms.Application]::DoEvents(); Save-FormShot $Dir 'Tool-Sensitivity-filled'   # i18n-ok
            $u.SensIn.Text = ''; $u.SensFromGame.SelectedIndex = 0; $u.SensToGame.SelectedIndex = 2; Update-SensitivityUi
        }
    }
}
