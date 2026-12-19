# Page "In-game stats" (module 'stats', nav key Stats). Page tabs top right: Overlay (the live numbers over the game, with
# the real FPS switch), Alerts and History (built from src\app\OptimizePage.ps1), Live (the numbers now). It follows the active game: there is
# no target selector (Get-PerfTarget in src\core\Performance.ps1).
# Model and settings: src\core\Performance.ps1 (statsOverlay, perfColor / perfScale / perfAlpha, statsProfiles); drawing:
# src\ui\Monitor.cs (PerfRenderer, PerfOverlay, PerfPreview); measures, overlay window and FPS: src\app\PerfPage.ps1.
# The header switch shows the overlay (no second 'Show on screen' switch); 'Only while playing' sits beside it.
# Overlay tab (content x 40..800): a live preview card (y 88) with the state, Move on screen, the hotkey and real FPS; then one
# settings card (y 316) with five parts: Numbers (on / off, order, only when worse), Look (layout, labels, font, size...),
# Colours (style, per-metric colours, thresholds), Place (corner, distance, background panel), Profiles (4 shipped looks +
# my own, refresh rate, ping server).
# Event handlers are not closures: they read .Tag and call script functions. Nothing measures while nobody looks.

$script:StatsTab = 0
$script:StatsTabNames = @('Numbers', 'Look', 'Colours', 'Place', 'Profiles')   # i18n: keys
$script:StatsTop = 0
$script:StatsTopNames = @('Overlay', 'Alerts', 'History', 'Live')   # i18n: keys

# Metric name as shown (FPS, CPU, GPU, RAM, VRAM are the same everywhere; the list of keys is in Performance.ps1).
function Get-StatsMetricLabel([string]$Id) { $n = [string]$script:StatsMetricNames[$Id]; if ($Id -in 'fps', 'cpu', 'gpu', 'ram', 'vram') { return $n }; return (Tx $n) }
function Get-StatsUiMetrics { @($script:StatsMetrics.Keys | Where-Object { $_ -ne 'gputemp' -or (Test-StatsGpuTemp) }) }

function Build-StatsPage($pg) {
    $u = $script:UI
    Add-PageHeader $pg (Tx 'In-game stats')
    $pg.Add_VisibleChanged({ if (-not $this.Visible) { Stop-StatsMove } else { Sync-StatsPage; Update-PerfUi -Force } })
    # page tabs, top right: Overlay (this page's cards), Alerts, History, Live (built the first time they are opened)
    # the tabs take the top right; 'Only while playing' is on the preview card (the long title leaves no room for it here)
    $u.StTop = Add-ModuleTabs $pg @($script:StatsTopNames | ForEach-Object { Tx $_ }) 340
    $u.StTop.Add_SelectedChanged({ if ($script:UI.StTop.SelectedIndex -ge 0) { $script:StatsTop = $script:UI.StTop.SelectedIndex; Show-StatsTop } })
    $pct = { param($v) Tx '{0}%' $v }

    # --- live preview card: the real look, over a game-like picture, placed like on your screen
    $c = Add-Card $pg '' 40 88 760 220
    $u.StCards = @($c)
    $SP = @{ Page = $true; Card = $c }
    $SP.Preview = New-Object PerfPreview; $SP.Preview.SetBounds(16, 8, 364, 205); $SP.Preview.MaxScale = 1; $SP.Preview.Live = $true
    $c.Controls.Add($SP.Preview)
    $u.StState = Add-Text $c '' 432 12 312 36 9.5 'Text'
    [void](Add-Divider $c 432 52 312)
    $u.StMove = Add-PrimaryBtn $c (Tx 'Move on screen') 432 60 150 36
    $u.StMove.Add_Click({ if (Test-StatsMoving) { Stop-StatsMove } else { Start-StatsMove } })
    $b = Add-Btn $c (Tx 'Reset position') 594 60 150 36; $b.Add_Click({ Reset-StatsPlace })
    $u.StOnly = Add-Switch $c (Tx 'Only while playing') 427 100 317; $u.StOnly.Tag = 'onlyRunning'
    $u.StOnly.Add_CheckedChanged({ if (-not $script:Loading) { Set-StatsField $this.Tag ([bool]$this.Checked) } })
    $hl = Add-Text $c (Tx 'Shortcut') 432 134 76 30 9 'Muted'; $hl.TextAlign = 'MiddleLeft'
    $u.StHk = New-Object HotkeyBox; $u.StHk.SetBounds(512, 134, 232, 30); $u.StHk.Tag = 'perf'
    $u.StHk.Add_Committed({ Set-HotkeyFromBox $this })
    $u.StHk.Add_CaptureChanged({ if ($this.Capturing) { Suspend-AppHotkeys } else { Complete-HotkeyCapture } })
    $c.Controls.Add($u.StHk)
    # real FPS: the only number that needs admin rights, so it has its own switch here and always says where it stands
    $u.PfFps = Add-Switch $c (Tx 'Measure real FPS') 427 170 250
    $chip = New-Object TagChip; $chip.Text = (Tx 'Admin'); $chip.SetBounds(427 + 58 + [Windows.Forms.TextRenderer]::MeasureText((Tx 'Measure real FPS'), $u.PfFps.Font).Width + 14, 174, $chip.PreferredW, 20); $c.Controls.Add($chip); $chip.BringToFront()
    $u.PfFpsStatus = Add-Text $c '' 433 199 311 18 8.5 'Muted'
    Bind-Setting $u.PfFps 'perfShowFps' { Invoke-PerfFpsToggle }
    # the FPS helper is never started at launch (no admin prompt out of the blue): a saved 'on' starts as off
    if (-not (Test-FpsHelperOn) -and (Get-PerfOptions).ShowFps) { $script:Store.settings.perfShowFps = $false; Save-Store }
    $was = $script:Loading; $script:Loading = $true
    try { $u.PfFps.Checked = [bool](Test-FpsHelperOn) } finally { $script:Loading = $was }
    Update-PerfFps

    # --- settings card: the five parts of the overlay, one panel per part
    $k = Add-Card $pg '' 40 316 760 330
    $u.StCards += $k
    $u.StTabs = New-Object Segmented; $u.StTabs.SetBounds(14, 6, 470, 32); $u.StTabs.Font = [Th]::H(9)
    foreach ($n in $script:StatsTabNames) { [void]$u.StTabs.Items.Add((Tx $n)) }
    $k.Controls.Add($u.StTabs); $u.StTabs.BringToFront()
    $u.StTabs.Add_SelectedChanged({ if ($script:UI.StTabs.SelectedIndex -ge 0) { $script:StatsTab = $script:UI.StTabs.SelectedIndex; Show-StatsTab } })
    $u.StPanels = @()
    for ($i = 0; $i -lt $script:StatsTabNames.Count; $i++) {
        $p = New-Object Windows.Forms.Panel; $p.BackColor = [Th]::Card; $p.SetBounds(1, 44, 758, 284); $p.Visible = ($i -eq 0)
        $k.Controls.Add($p); $u.StPanels += $p
    }

    # Numbers: on / off, order (up / down), "only when worse than" -- two columns of up to 8 rows
    $p = $u.StPanels[0]
    foreach ($x in 22, 388) {
        [void](Add-Caption $p (Tx 'Shown') $x 10 120)
        $l = Add-Text $p (Tx 'Order') ($x + 172) 10 64 18 9 'Muted'; $l.Font = [Th]::H(9)
        $l = Add-Text $p (Tx 'Only if worse') ($x + 240) 10 140 18 9 'Muted'; $l.Font = [Th]::H(9)
    }
    $u.StRows = @{}
    foreach ($id in $script:StatsMetrics.Keys) {
        $r = @{}
        $r.Sw = Add-Switch $p (Get-StatsMetricLabel $id) 17 34 172; $r.Sw.Tag = $id
        $r.Sw.Add_CheckedChanged({ if (-not $script:Loading) { Set-StatsMetric ([string]$this.Tag) ([bool]$this.Checked) } })
        $r.Up = Add-Btn $p '<' 0 0 30 28; $r.Up.Tag = $id; $r.Up.KeepPad = $true; $r.Up.Font = [Th]::F(8.5, [Drawing.FontStyle]::Regular)
        $r.Up.Add_Click({ [void](Move-StatsMetric ([string]$this.Tag) -1) })
        $r.Dn = Add-Btn $p '>' 0 0 30 28; $r.Dn.Tag = $id; $r.Dn.KeepPad = $true; $r.Dn.Font = [Th]::F(8.5, [Drawing.FontStyle]::Regular)
        $r.Dn.Add_Click({ [void](Move-StatsMetric ([string]$this.Tag) 1) })
        $r.Worse = New-Object TInput; $r.Worse.SetBounds(0, 0, 96, 28); $r.Worse.Tag = $id; $r.Worse.Placeholder = (Tx 'Always')
        $r.Worse.Add_TextChanged({ if (-not $script:Loading) { Set-StatsWorseFromBox $this } })
        $p.Controls.Add($r.Worse)
        $r.Unit = Add-Text $p (Get-StatsWorseUnit $id) 0 0 40 28 8.5 'Muted'; $r.Unit.TextAlign = 'MiddleLeft'
        if ($id -in 'clock', 'session') { $r.Worse.Visible = $false; $r.Unit.Visible = $false }
        $u.StRows[$id] = $r
    }

    # Look: layout, labels, font + weight, units | size, spacing, opacity, alignment, separator, decimals, shadow
    $p = $u.StPanels[1]
    $u.StSeg = @{}
    $segs = @(
        @('layout', (Tx 'Layout'), 22, 10, 336, @((Tx 'List'), (Tx 'Row'), (Tx 'Compact'), (Tx 'Grid'))),
        @('labels', (Tx 'Labels'), 22, 70, 336, @((Tx 'Full' -C labels), (Tx 'Short'), (Tx 'Icons'), (Tx 'None' -C labels))),
        @('weight', (Tx 'Weight'), 156, 130, 202, @((Tx 'Semi'), (Tx 'Medium'), (Tx 'Bold'))),
        @('units', (Tx 'Units'), 22, 196, 336, @((Tx 'Small'), (Tx 'Inline'), (Tx 'Hidden' -C units))),
        @('align', (Tx 'Alignment'), 402, 122, 336, @((Tx 'Auto'), (Tx 'Left' -C align), (Tx 'Centre'), (Tx 'Right' -C align))),
        @('sep', (Tx 'Separator'), 402, 182, 160, @((Tx 'None' -C sep), (Tx 'Dot'), (Tx 'Line' -C sep))),
        @('decimals', (Tx 'Decimals'), 578, 182, 160, @('0', '1', '2')))
    foreach ($s in $segs) {
        [void](Add-Caption $p $s[1] $s[2] $s[3] $s[4])
        $sg = New-Object Segmented; $sg.SetBounds($s[2], $s[3] + 20, $s[4], 32); $sg.Font = [Th]::H(8.5); $sg.Tag = $s[0]
        foreach ($n in $s[5]) { [void]$sg.Items.Add($n) }
        $p.Controls.Add($sg)
        $sg.Add_SelectedChanged({ if (-not $script:Loading -and $this.SelectedIndex -ge 0) { Set-StatsSegment ([string]$this.Tag) $this.SelectedIndex } })
        $u.StSeg[$s[0]] = $sg
    }
    [void](Add-Caption $p (Tx 'Font') 22 130 120)
    $fonts = @($script:StatsChoices.font | Where-Object { -not ('CrispText' -as [type]) -or [CrispText]::HasFamily($_) })
    $u.StFont = Add-Combo $p $fonts 22 148 126
    $u.StFont.Add_SelectionChangeCommitted({ if ($this.SelectedIndex -ge 0) { Set-StatsField 'font' ([string]$this.Items[$this.SelectedIndex]) } })
    $u.StScale = Add-SliderRow $p (Tx 'Size') 402 10 336 70 160 $pct 90 60
    $u.StScale.Slider.Tag = 'scale'; $u.StScale.Slider.Add_ValueChanged({ if (-not $script:Loading) { Set-StatsLook $this.Tag $this.Value } })
    $u.StTrack = Add-SliderRow $p (Tx 'Spacing') 402 46 336 -1 4 { param($v) if ($v -eq 0) { Tx 'Normal' -C spacing } elseif ($v -gt 0) { Tx '+{0} px' $v } else { Tx '{0} px' $v } } 90 60
    $u.StTrack.Slider.Tag = 'track'; $u.StTrack.Slider.Add_ValueChanged({ if (-not $script:Loading) { Set-StatsField $this.Tag ([int]$this.Value) } })
    $u.StAlpha = Add-SliderRow $p (Tx 'Opacity') 402 82 336 30 100 $pct 90 60
    $u.StAlpha.Slider.Tag = 'alpha'; $u.StAlpha.Slider.Add_ValueChanged({ if (-not $script:Loading) { Set-StatsLook $this.Tag $this.Value } })
    $u.StShadow = Add-Switch $p (Tx 'Thin 1 px shadow (bright maps)') 397 244 341; $u.StShadow.Tag = 'shadow'
    $u.StShadow.Add_CheckedChanged({ if (-not $script:Loading) { Set-StatsField $this.Tag ([bool]$this.Checked) } })

    # Colours: style + accent / per-metric colour | thresholds (where the colour changes)
    $p = $u.StPanels[2]
    [void](Add-Caption $p (Tx 'Colour style') 22 10 336)
    $u.StStyle = New-Object Segmented; $u.StStyle.SetBounds(22, 30, 336, 32); $u.StStyle.Font = [Th]::H(8.5)
    foreach ($n in $script:StatsStyleNames.Values) { [void]$u.StStyle.Items.Add((Tx $n)) }
    $p.Controls.Add($u.StStyle)
    $u.StStyle.Add_SelectedChanged({ if (-not $script:Loading -and $this.SelectedIndex -ge 0) { Set-StatsField 'style' $script:StatsStyles[$this.SelectedIndex] } })
    $u.StStyleNote = Add-Text $p '' 23 70 336 34 8.5 'Muted'
    $u.StAccent = New-Object ModeSwatches; $u.StAccent.AllowAuto = $false; $u.StAccent.SetBounds(18, 106, 340, 32); $p.Controls.Add($u.StAccent)
    $u.StAccent.Add_ValueChanged({ if (-not $script:Loading) { Set-StatsLook 'color' $this.Value } })
    $u.StColMetric = Add-Combo $p @('FPS') 22 106 150
    $u.StColMetric.Add_SelectionChangeCommitted({ Sync-StatsColourPick })
    $u.StColSw = New-Object Swatches; $u.StColSw.SetBounds(180, 108, 178, 32)
    $u.StColSw.Colors = [Drawing.Color[]]@(([PerfRenderer]::CustomPalette()) | ForEach-Object { ConvertTo-Color $_ })
    $u.StColSw.Add_ValueChanged({ if (-not $script:Loading) { Set-StatsColourFromUi } })
    $p.Controls.Add($u.StColSw)
    $u.StColReset = Add-Btn $p (Tx 'Reset colour') 22 150 150 32; $u.StColReset.Add_Click({ $id = Get-StatsColourMetric; if ($id) { Set-StatsMetricColor $id '' } })
    $u.StColNote = Add-Text $p (Tx 'Metrics without their own colour stay Cohesive.') 182 150 176 34 8.5 'Muted'
    [void](Add-Divider $p 380 14 1 250)
    [void](Add-Caption $p (Tx 'Thresholds') 402 10 336)
    $u.StThrMetric = Add-Combo $p @('FPS') 402 32 200
    $u.StThrMetric.Add_SelectionChangeCommitted({ Sync-StatsThresholdUi })
    $u.StThrWarnL = Add-Caption $p (Tx 'Amber from') 402 80 160
    $u.StThrBadL = Add-Caption $p (Tx 'Red from') 520 80 160
    $u.StThrWarn = New-Object TInput; $u.StThrWarn.SetBounds(402, 100, 106, 32); $p.Controls.Add($u.StThrWarn)
    $u.StThrBad = New-Object TInput; $u.StThrBad.SetBounds(520, 100, 106, 32); $p.Controls.Add($u.StThrBad)
    $u.StThrSave = Add-PrimaryBtn $p (Tx 'Apply') 638 100 100 32; $u.StThrSave.Add_Click({ Save-StatsThresholdFromUi })
    $u.StThrReset = Add-Btn $p (Tx 'Back to default') 402 146 160 32; $u.StThrReset.Add_Click({ $id = Get-StatsThresholdMetric; if ($id) { Clear-StatsThreshold $id; Sync-StatsThresholdUi } })
    $u.StThrNote = Add-Text $p '' 403 190 335 52 8.5 'Muted'

    # Place: corner + distance from the edges, only while playing | background panel
    $p = $u.StPanels[3]
    [void](Add-Caption $p (Tx 'Corner') 22 10 716)
    $u.StAnchor = New-Object Segmented; $u.StAnchor.SetBounds(22, 30, 716, 32); $u.StAnchor.Font = [Th]::H(8.5)
    foreach ($n in (Tx 'Top left'), (Tx 'Top right'), (Tx 'Bottom left'), (Tx 'Bottom right'), (Tx 'Free (drag)')) { [void]$u.StAnchor.Items.Add($n) }
    $p.Controls.Add($u.StAnchor)
    $u.StAnchor.Add_SelectedChanged({ if (-not $script:Loading -and $this.SelectedIndex -ge 0) { Set-StatsField 'anchor' @('tl', 'tr', 'bl', 'br', 'free')[$this.SelectedIndex] } })
    $px = { param($v) Tx '{0} px' $v }
    $u.StOffX = Add-SliderRow $p (Tx 'From the side') 22 74 336 0 400 $px 110 60
    $u.StOffY = Add-SliderRow $p (Tx 'From top / bottom') 22 110 336 0 400 $px 110 60
    $u.StOffX.Slider.Tag = 'offX'; $u.StOffY.Slider.Tag = 'offY'
    foreach ($sl in $u.StOffX.Slider, $u.StOffY.Slider) { $sl.Add_ValueChanged({ if (-not $script:Loading) { Set-StatsField $this.Tag ([int]$this.Value) } }) }
    $u.StPlaceNote = Add-Text $p '' 23 156 336 52 8.5 'Muted'
    [void](Add-Divider $p 380 74 1 190)
    [void](Add-Caption $p (Tx 'Background') 402 74 336)
    $u.StBg = Add-Switch $p (Tx 'Flat panel behind the numbers') 397 96 341; $u.StBg.Tag = 'bg'
    $u.StBg.Add_CheckedChanged({ if (-not $script:Loading) { Set-StatsField $this.Tag ([bool]$this.Checked) } })
    $u.StBgRadius = Add-SliderRow $p (Tx 'Corners') 402 132 336 0 20 $px 90 60
    $u.StBgAlpha = Add-SliderRow $p (Tx 'Opacity') 402 168 336 10 100 $pct 90 60
    $u.StBgPad = Add-SliderRow $p (Tx 'Padding') 402 204 336 2 24 $px 90 60
    $u.StBgRadius.Slider.Tag = 'bgRadius'; $u.StBgAlpha.Slider.Tag = 'bgAlpha'; $u.StBgPad.Slider.Tag = 'bgPad'
    foreach ($sl in $u.StBgRadius.Slider, $u.StBgAlpha.Slider, $u.StBgPad.Slider) { $sl.Add_ValueChanged({ if (-not $script:Loading) { Set-StatsField $this.Tag ([int]$this.Value) } }) }
    

    # Profiles: shipped looks, my own | refresh, ping server, target app
    $p = $u.StPanels[4]
    [void](Add-Caption $p (Tx 'Profiles') 22 10 336)
    $i = 0
    foreach ($n in $script:StatsPresetProfiles.Keys) {
        $bx = 22 + ($i % 2) * 172; $by = 32 + [Math]::Floor($i / 2) * 44
        $b = Add-Btn $p (Tx $n -C profile) $bx $by 164 36; $b.Tag = $n; $b.Add_Click({ if (Use-StatsProfile ([string]$this.Tag)) { Show-Toast (Tx 'Profile {0} applied' $this.Text) 1 } })
        $i++
    }
    [void](Add-Text $p (Tx 'Each one sets the numbers, layout and colours.') 23 120 336 20 8.5 'Muted')
    [void](Add-Caption $p (Tx 'My profiles') 22 178 336)
    $u.StMine = Add-Combo $p @('') 22 200 150
    $u.StMine.Add_SelectionChangeCommitted({ $n = [string]$this.Text; if ($n -and (Use-StatsProfile $n)) { Show-Toast (Tx 'Profile {0} applied' $n) 1 } })
    $b = Add-Btn $p (Tx 'Save as...') 180 200 92 36; $b.Add_Click({ Save-StatsProfileUi })
    $u.StMineDel = Add-Btn $p (Tx 'Delete') 278 200 80 36; $u.StMineDel.Add_Click({ Remove-StatsProfileUi })
    [void](Add-Divider $p 380 14 1 250)
    [void](Add-Caption $p (Tx 'Refresh') 402 10 336)
    $u.StRefresh = New-Object Segmented; $u.StRefresh.SetBounds(402, 30, 336, 32); $u.StRefresh.Font = [Th]::H(8.5)
    foreach ($n in (Tx '250 ms'), (Tx '500 ms'), (Tx '1 s'), (Tx '2 s')) { [void]$u.StRefresh.Items.Add($n) }
    $p.Controls.Add($u.StRefresh)
    $u.StRefresh.Add_SelectedChanged({ if (-not $script:Loading -and $this.SelectedIndex -ge 0) { Set-StatsField 'refresh' @(250, 500, 1000, 2000)[$this.SelectedIndex] } })
    [void](Add-Text $p (Tx 'Faster costs a little CPU, only while it is shown.') 403 66 335 18 8.5 'Muted')
    [void](Add-Caption $p (Tx 'Ping server') 402 94 336)
    $SP.Host = Add-Combo $p @('1.1.1.1') 402 114 336
    $SP.Host.Add_SelectionChangeCommitted({ Select-StatsHost $this })
    $u.StHost = $SP.Host

    [void]$script:StatsPanels.Add($SP)
    $u.StatsP = $SP
    $was = $script:Loading; $script:Loading = $true
    try { $u.StTabs.SetSelectedSilently($script:StatsTab); $u.StTop.SetSelectedSilently($script:StatsTop) } finally { $script:Loading = $was }
    Sync-StatsPage
    Show-StatsTab
    Show-StatsTop
}

function Show-StatsTab {
    $u = $script:UI
    if (-not $u.StPanels) { return }
    for ($i = 0; $i -lt $u.StPanels.Count; $i++) { $u.StPanels[$i].Visible = ($i -eq $script:StatsTab) }
}

# Page tabs. Alerts, History and Live are built the first time they are opened (the page opens fast).
function Get-StatsTopHost([int]$I) {
    $u = $script:UI
    if (-not $u.StHosts) { $u.StHosts = @{} }
    if ($I -lt 1 -or $I -ge $script:StatsTopNames.Count) { return $null }
    if ($u.StHosts[$I]) { return $u.StHosts[$I] }
    $pg = $u.StTop.Parent
    $h = New-Object Windows.Forms.Panel
    $h.SetBounds(0, 88, 840, 560); $h.BackColor = $pg.BackColor; $h.Visible = $false
    $pg.Controls.Add($h); $u.StHosts[$I] = $h
    switch ($I) {
        1 { Build-OptAlertsPanel $h }
        2 { Build-OptHistoryPanel $h }
        3 { Build-StatsLivePanel $h }
    }
    return $h
}

function Show-StatsTop {
    $u = $script:UI
    if (-not $u.StTop -or -not $u.StCards) { return }
    $i = $script:StatsTop
    $h = Get-StatsTopHost $i
    foreach ($c in $u.StCards) { $c.Visible = ($i -eq 0) }
    # the header (switch + 'Only while playing') is the same on every tab
    foreach ($k in @($u.StHosts.Keys)) { $u.StHosts[$k].Visible = ($k -eq $i) }
    if ($i -ne 0) { Stop-StatsMove }
    switch ($i) {
        0 { Sync-StatsPage }
        1 { Sync-OptAlertsUi }
        2 { Update-OptHistoryUi }
        3 { Sync-StatsLive }
    }
    Update-PerfUi -Force
}

# ---------- Live tab: the numbers right now and where they come from ----------
function Build-StatsLivePanel($P) {
    $u = $script:UI
    $b = Add-Card $P '' 40 0 760 172
    [void](Add-Caption $b (Tx 'Now') 22 20 300)
    $u.StLiveTarget = Add-Text $b '' 22 44 716 20 9.5 'Text'
    $u.PfNow = New-Object PerfPreview; $u.PfNow.Plain = $true; $u.PfNow.SetBounds(22, 80, 716, 72); $b.Controls.Add($u.PfNow)
    $u.StLiveFollow = Add-Btn $b (Tx 'Follow the active game') 548 20 190 32
    $u.StLiveFollow.Add_Click({ [void](Set-PerfTarget 'fortnite'); Show-Toast (Tx 'Following the active game') 1 })

    # where each number comes from, in words (nothing here is estimated; an unknown value shows --)
    $a = Add-Card $P '' 40 188 760 140
    [void](Add-Caption $a (Tx 'Where the numbers come from') 22 20 420)
    [void](Add-Text $a (Tx 'CPU and RAM: Windows. GPU and video memory: the Windows graphics counters, as in Task Manager. GPU temperature: NVIDIA driver only.') 22 46 716 36 9 'Muted')
    [void](Add-Text $a $(if (Test-NetAllowed) { Tx 'Ping: an echo to the server picked in Profiles, not to the game server.' } else { Tx 'Offline: ping, jitter and loss are not measured. Turn the internet on in Settings.' }) 22 84 716 20 9 'Muted')
    [void](Add-Text $a (Tx 'FPS: DirectX 10, 11 and 12 games, with admin rights. Nothing is injected into the game. A number that cannot be read shows --.') 22 108 716 20 9 'Muted')
    Sync-StatsLive
}

# What the numbers follow: the active game picked on Home (a hand-picked app from an older version is kept until reset).
function Sync-StatsLive {
    $u = $script:UI
    if (-not $u.StLiveTarget -or $u.StLiveTarget.IsDisposed) { return }
    $t = Get-PerfTarget
    $run = Test-PerfTargetRunning
    $u.StLiveTarget.Text = if ($run) { Tx 'Following {0}  {1}  running' $t.Name ([char]0x00B7) } else { Tx 'Following {0}  {1}  not running' $t.Name ([char]0x00B7) }
    $u.StLiveFollow.Visible = [bool]((Get-PerfTarget $script:Store.settings).Mode -eq 'custom')
}

# ---------- small model calls from the controls ----------
function Set-StatsSegment([string]$Name, [int]$Index) {
    switch ($Name) {
        'decimals' { Set-StatsField 'decimals' $Index }
        default { if ($script:StatsChoices.Contains($Name) -and $Index -lt $script:StatsChoices[$Name].Count) { Set-StatsField $Name $script:StatsChoices[$Name][$Index] } }
    }
}
function Get-StatsWorseUnit([string]$Id) {
    switch ($Id) {
        { $_ -in 'fps', 'low' } { 'fps' } { $_ -in 'cpu', 'gpu', 'loss' } { '%' } 'ram' { '%' } 'vram' { Tx 'GB' -C unit } 'gputemp' { 'C' }
        { $_ -in 'frametime', 'ping', 'jitter' } { 'ms' } { $_ -in 'down', 'up' } { Tx 'MB/s' -C unit } default { '' }
    }
}
function Set-StatsWorseFromBox($Box) {
    $t = ([string]$Box.Text).Trim()
    if (-not $t) { Set-StatsOnlyWorse ([string]$Box.Tag) $null; return }
    $v = Get-StatsNum $t
    if ($null -ne $v -and $v -gt 0) { Set-StatsOnlyWorse ([string]$Box.Tag) $v }
}
function Reset-StatsPlace {
    $cfg = Get-StatsConfig
    if ($cfg.anchor -eq 'free') { Reset-StatsPosition } else { Save-StatsAnchor (Get-StatsCornerIndex $cfg) 16 16 }
}
# Colour pick (Custom style): metric combo + swatches
function Get-StatsColourMetric {
    $u = $script:UI; $i = $u.StColMetric.SelectedIndex
    $ids = @(Get-StatsUiMetrics)
    if ($i -lt 0 -or $i -ge $ids.Count) { return $null }
    return $ids[$i]
}
function Set-StatsColourFromUi {
    $id = Get-StatsColourMetric; if (-not $id) { return }
    Set-StatsMetricColor $id (ConvertFrom-Color $script:UI.StColSw.Value)
}
function Sync-StatsColourPick {
    $u = $script:UI; $id = Get-StatsColourMetric
    $cfg = Get-StatsConfig
    $hex = if ($id) { [string](Get-StatsProp $cfg.colors $id) } else { '' }
    $was = $script:Loading; $script:Loading = $true
    try { $u.StColSw.Value = if ($hex) { ConvertTo-Color $hex } else { [Drawing.Color]::Empty }; $u.StColSw.Invalidate() } finally { $script:Loading = $was }
}
# Thresholds: one metric at a time
function Get-StatsThresholdIds { @($script:StatsThresholdIds | Where-Object { $_ -ne 'gputemp' -or (Test-StatsGpuTemp) }) }
function Get-StatsThresholdMetric {
    $i = $script:UI.StThrMetric.SelectedIndex; $ids = @(Get-StatsThresholdIds)
    if ($i -lt 0 -or $i -ge $ids.Count) { return $null }
    return $ids[$i]
}
function Sync-StatsThresholdUi {
    $u = $script:UI; $id = Get-StatsThresholdMetric
    if (-not $id) { return }
    $t = Get-StatsThreshold $id (Get-PerfHz)
    $low = [bool]([PerfRenderer]::LowerWorse($id))
    $was = $script:Loading; $script:Loading = $true
    try {
        $inv = [Globalization.CultureInfo]::InvariantCulture
        $u.StThrWarn.Text = if ($t) { $t.Warn.ToString('0.##', $inv) } else { '' }
        $u.StThrBad.Text = if ($t) { $t.Bad.ToString('0.##', $inv) } else { '' }
        $u.StThrWarnL.Text = if ($low) { Tx 'Amber below' } else { Tx 'Amber from' }
        $u.StThrBadL.Text = if ($low) { Tx 'Red below' } else { Tx 'Red from' }
        $u.StThrReset.Enabled = [bool]($t -and $t.Custom); $u.StThrReset.Invalidate()
        $in = Get-StatsWorseUnit $id
        $u.StThrNote.Text = (@(
            $(switch ($id) { 'ram' { Tx 'In % of your memory.' } default { if ($in) { Tx 'In {0}.' $in } } }),
            $(if ($t -and $t.Custom) { Tx 'Your own values.' } elseif ($id -in 'fps', 'low', 'frametime') { Tx 'Default values, from your {0} Hz screen.' (Get-PerfHz) } else { Tx 'Default values.' }),
            $(if ($id -eq 'loss') { Tx 'Any lost packet turns red.' })) | Where-Object { $_ }) -join ' '
    } finally { $script:Loading = $was }
}
function Save-StatsThresholdFromUi {
    $u = $script:UI; $id = Get-StatsThresholdMetric
    if (-not $id) { return }
    if (Set-StatsThreshold $id $u.StThrWarn.Text $u.StThrBad.Text) { Show-Toast (Tx '{0} thresholds saved' (Get-StatsMetricLabel $id)) 1 }
    else { Show-Toast (Tx 'Type two numbers, e.g. 40 and 80') 2 }
    Sync-StatsThresholdUi
}
# My profiles
function Save-StatsProfileUi {
    $n = [Dlg]::Prompt($script:Form, (Tx 'Save this look'), (Tx 'Name for these stats settings'), (Tx 'My stats'))
    if (-not $n) { return }
    if (Save-StatsProfile $n) { Show-Toast (Tx 'Saved as {0}' $n.Trim()) 1 } else { Show-Toast (Tx 'Not saved. Use a short, new name (max {0} profiles).' $script:StatsProfileMax) 2 }
}
function Remove-StatsProfileUi {
    $n = [string]$script:UI.StMine.Text
    if (-not $n) { return }
    if (-not [Dlg2]::Confirm($script:Form, (Tx 'Delete this profile?'), (Tx '''{0}'' will be removed. Your current look stays as it is.' $n), (Tx 'Delete'), $true)) { return }
    if (Remove-StatsProfile $n) { Show-Toast (Tx 'Profile {0} deleted' $n) 0 }
}

# ---------- everything in step with the model (called by Update-StatsUi after any change) ----------
function Sync-StatsPage {
    $u = $script:UI
    if (-not $u.StPanels -or -not $script:Store) { return }
    $cfg = Get-StatsConfig; $o = Get-PerfOptions; $lv = Get-PerfLook $script:Store.settings; $t = Get-PerfTarget
    $moving = Test-StatsMoving
    $was = $script:Loading; $script:Loading = $true
    try {
        # preview card
        $ss = Get-StatsOverlayState
        $blocked = if (Test-Path Function:\Get-SafetyModuleReason) { [string](Get-SafetyModuleReason 'stats') } else { '' }   # Game safety hides the overlay
        $u.StState.Text = if ($moving) { Tx 'Drag it on your screen.' } elseif ($ss.On -and $blocked) { Tx 'Hidden for now: {0}' $blocked } elseif ($ss.On -and $ss.OnlyRunning -and -not $ss.Visible) { Tx 'Waiting for the game.' } elseif ($ss.On) { Tx 'On your screen now.' } else { Tx 'Off. This is how it will look.' }
        $u.StMove.Text = if ($moving) { Tx 'Done' } else { Tx 'Move on screen' }; $u.StMove.Invalidate()
        $u.StHk.Value = Get-HotkeyBinding 'perf'
        Update-PerfFps
        # Numbers: rows in display order, two columns
        $ids = @(Get-StatsUiMetrics)
        $ord = @(@($cfg.order) | Where-Object { $ids -contains $_ })
        foreach ($id in @($u.StRows.Keys)) { $show = $ids -contains $id; foreach ($c in $u.StRows[$id].Sw, $u.StRows[$id].Up, $u.StRows[$id].Dn) { $c.Visible = $show }; if (-not $show) { $u.StRows[$id].Worse.Visible = $false; $u.StRows[$id].Unit.Visible = $false } }
        for ($i = 0; $i -lt $ord.Count; $i++) {
            $id = $ord[$i]; $r = $u.StRows[$id]
            $x = if ($i -lt 8) { 22 } else { 388 }; $y = 34 + ($i % 8) * 31
            $r.Sw.SetBounds($x - 5, $y, 172, 28); $r.Up.SetBounds($x + 172, $y, 30, 28); $r.Dn.SetBounds($x + 204, $y, 30, 28)
            $r.Worse.SetBounds($x + 240, $y, 82, 28); $r.Unit.SetBounds($x + 326, $y, 40, 28)
            $r.Sw.Checked = [bool]$cfg.metrics.$id; $r.Sw.Invalidate()
            $r.Up.Enabled = ($i -gt 0); $r.Dn.Enabled = ($i -lt $ord.Count - 1)
            $wv = Get-StatsProp $cfg.onlyWorse $id
            $txt = if ($null -ne $wv) { ([double]$wv).ToString('0.##', [Globalization.CultureInfo]::InvariantCulture) } else { '' }
            if ($id -notin 'clock', 'session') {
                $r.Worse.Visible = $true; $r.Unit.Visible = $true
                if (-not $r.Worse.ContainsFocus -and (Get-StatsNum $r.Worse.Text) -ne (Get-StatsNum $txt)) { $r.Worse.Text = $txt }
            }
        }
        # Look
        foreach ($n in 'layout', 'labels', 'weight', 'units', 'align', 'sep') { $u.StSeg[$n].SetSelectedSilently([Math]::Max(0, [Array]::IndexOf($script:StatsChoices[$n], [string]$cfg.$n))) }
        $u.StSeg['decimals'].SetSelectedSilently([int]$cfg.decimals)
        $fi = $u.StFont.Items.IndexOf([string]$cfg.font); $u.StFont.SelectedIndex = [Math]::Max(0, $fi)
        Set-SliderRow $u.StScale $lv.scale; Set-SliderRow $u.StAlpha $lv.alpha; Set-SliderRow $u.StTrack ([int]$cfg.track)
        $u.StShadow.Checked = [bool]$cfg.shadow
        $u.StSeg['sep'].Enabled = ($cfg.layout -ne 'vertical' -or $true)
        # Colours
        $sty = [string]$cfg.style
        $u.StStyle.SetSelectedSilently([Math]::Max(0, [Array]::IndexOf($script:StatsStyles, $sty))); $u.StStyle.Invalidate()
        $u.StStyleNote.Text = Get-StatsStyleNote $sty
        $u.StAccent.Visible = ($sty -eq 'accent'); $u.StAccent.Value = $lv.color
        $cust = ($sty -eq 'custom')
        foreach ($c in $u.StColMetric, $u.StColSw, $u.StColReset, $u.StColNote) { $c.Visible = $cust }
        $names = @($ids | ForEach-Object { Get-StatsMetricLabel $_ })
        $ci = [Math]::Max(0, $u.StColMetric.SelectedIndex)
        if ((@($u.StColMetric.Items) -join '|') -ne ($names -join '|')) { Set-ComboItems $u.StColMetric $names }
        $u.StColMetric.SelectedIndex = [Math]::Min($ci, $names.Count - 1)
        $tn = @(Get-StatsThresholdIds | ForEach-Object { Get-StatsMetricLabel $_ })
        $ti = [Math]::Max(0, $u.StThrMetric.SelectedIndex)
        if ((@($u.StThrMetric.Items) -join '|') -ne ($tn -join '|')) { Set-ComboItems $u.StThrMetric $tn }
        $u.StThrMetric.SelectedIndex = [Math]::Min($ti, $tn.Count - 1)
        # Place
        $ai = [Array]::IndexOf(@('tl', 'tr', 'bl', 'br', 'free'), [string]$cfg.anchor)
        $u.StAnchor.SetSelectedSilently([Math]::Max(0, $ai))
        Set-SliderRow $u.StOffX ([Math]::Min(400, [int]$cfg.offX)); Set-SliderRow $u.StOffY ([Math]::Min(400, [int]$cfg.offY))
        $corner = ($cfg.anchor -ne 'free')
        foreach ($c in $u.StOffX.Slider, $u.StOffY.Slider) { $c.Enabled = $corner; $c.Invalidate() }
        $u.StOnly.Checked = [bool]$cfg.onlyRunning
        $u.StPlaceNote.Text = if ($corner) { Tx 'Dragging it on screen keeps it pinned to the nearest corner. It grows away from that corner.' } else { Tx 'Free: it stays where you drop it, one spot per screen resolution.' }
        $u.StBg.Checked = [bool]$cfg.bg
        Set-SliderRow $u.StBgRadius ([int]$cfg.bgRadius); Set-SliderRow $u.StBgAlpha ([int]$cfg.bgAlpha); Set-SliderRow $u.StBgPad ([int]$cfg.bgPad)
        foreach ($c in $u.StBgRadius.Slider, $u.StBgAlpha.Slider, $u.StBgPad.Slider) { $c.Enabled = [bool]$cfg.bg; $c.Invalidate() }
        # Profiles
        $mine = @(Get-StatsMyProfiles | ForEach-Object { $_.name })
        $cur = [string]$u.StMine.Text
        Set-ComboItems $u.StMine $mine
        $u.StMine.SelectedIndex = [Array]::IndexOf($mine, $cur)
        $u.StMineDel.Enabled = ($mine.Count -gt 0); $u.StMineDel.Invalidate()
        $u.StRefresh.SetSelectedSilently([Math]::Max(0, [Array]::IndexOf(@(250, 500, 1000, 2000), [int]$cfg.refresh)))
        $items = Get-StatsHostItems $cfg.host
        Set-ComboItems $u.StHost $items
        $hi = 0; for ($i = 0; $i -lt $items.Count; $i++) { if (($items[$i] -split '\s+')[0] -eq $cfg.host) { $hi = $i } }
        $u.StHost.SelectedIndex = $hi
        $u.StHost.Enabled = [bool]((Test-NetAllowed) -and ($cfg.metrics.ping -or $cfg.metrics.jitter -or $cfg.metrics.loss))
    } finally { $script:Loading = $was }
    Sync-StatsColourPick
    Sync-StatsThresholdUi
}
