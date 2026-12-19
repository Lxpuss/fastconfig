# "Session" page: optional text-only overlay above the game (clock, session timer, playtime, FPS, CPU / GPU / RAM, battery).
# Data and settings model: src\core\Session.ps1 ; drawing: src\ui\SessionOverlay.cs.
# Event handlers are not closures: they read $this.Tag and call script functions.

$script:SessionWin = $null
$script:SessionEdit = $false
$script:SessionForce = $false     # switched on from the quick menu / a hotkey: shown even outside a game
# Widget chips, two rows of two groups.
$script:SessionGroups = @(
    @{ row = 0; w = @(@('clock', 'Clock'), @('clock24', '24h'), @('date', 'Date'), @('battery', 'Battery')) },
    @{ row = 0; w = @(@('timer', 'Session'), @('today', 'Today'), @('week', 'Week')) },
    @{ row = 1; w = @(@('fps', 'FPS'), @('avg', 'Avg FPS'), @('low', '1% low')) },
    @{ row = 1; w = @(@('cpu', 'CPU'), @('gpu', 'GPU'), @('ram', 'RAM')) })

# ---------- Renderer ----------
function Set-SessionRenderer($R, $Cfg, $Snap = $null) {
    $w = $Cfg.widgets
    $R.Clock = [bool]$w.clock; $R.Clock24 = [bool]$w.clock24; $R.Date = [bool]$w.date; $R.Battery = [bool]$w.battery
    $R.Timer = [bool]$w.timer; $R.Today = [bool]$w.today; $R.Week = [bool]$w.week
    $R.Fps = [bool]$w.fps; $R.Avg = [bool]$w.avg; $R.Low = [bool]$w.low
    $R.Cpu = [bool]$w.cpu; $R.Gpu = [bool]$w.gpu; $R.Ram = [bool]$w.ram
    $R.Horizontal = ($Cfg.layout -eq 'horizontal')
    $R.Labels = [bool]$Cfg.labels; $R.LoadColor = [bool]$Cfg.loadColor
    $R.Align = [SessionOverlay]::AlignFor([int]$Cfg.x)
    $R.SetLook([string]$Cfg.color, [int]$Cfg.scale, [int]$Cfg.alpha, [int]$Cfg.speed)
    if ($Snap) {
        $R.Game = [string]$Snap.Game
        $R.SessionStartUtc = $(if ($Snap.Start) { ([datetime]$Snap.Start).ToUniversalTime().Ticks } else { 0 })
        $R.SetPlaytime([double]$Snap.Today, [double]$Snap.Week, [bool]$Snap.Counting)
        $R.FpsNow = $Snap.Fps; $R.FpsAvg = $Snap.Avg; $R.FpsLow = $Snap.Low
        if ($w.cpu -or $w.gpu -or $w.ram) {
            $p = Get-PerfSample
            $R.CpuV = $(if ($null -eq $p.Cpu) { -1 } else { $p.Cpu }); $R.GpuV = $(if ($null -eq $p.Gpu) { -1 } else { $p.Gpu }); $R.RamV = $(if ($null -eq $p.Ram) { -1 } else { $p.Ram })
        }
    }
}

# ---------- Window ----------
function Test-SessionOverlayOn { [bool](Get-SessionConfig).on }

function Update-SessionOverlay {
    if (-not $script:Store -or -not ('SessionOverlay' -as [type])) { return }
    $cfg = Get-SessionConfig
    $want = $script:SessionEdit -or ($cfg.on -and ($script:SessionForce -or -not $cfg.onlyPlaying -or (Test-SessionPlaying)))
    if ($want -and ((Test-Path Function:\Test-SafetyBlocked) -and (Test-SafetyBlocked 'otherOverlays'))) {
        $want = $false
        if ($script:SessionWin -and -not $script:SessionWin.IsDisposed) { $script:SessionWin.Close(); $script:SessionWin.Dispose() }
        $script:SessionWin = $null
    }
    $onPage = $script:UI.SessPreview -and ($script:CurrentPage -eq 'Session') -and $script:Form -and $script:Form.Visible
    if (-not $want -and -not $onPage) { Hide-SessionOverlay; return }
    $snap = Get-SessionSnapshot
    [TextFx]::SoftShadow = [bool]$script:Store.settings.overlaySoftShadow   # crisp 1 px outline unless the soft shadow is on
    if ($onPage) {
        $pv = $script:UI.SessPreview
        Set-SessionRenderer $pv.R $cfg $snap; $pv.PermX = [int]$cfg.x; $pv.PermY = [int]$cfg.y
        $pv.SyncTick(); $pv.Invalidate(); Update-SessionReadout $snap
    }
    if (-not $want) { Hide-SessionOverlay; return }
    $w = $script:SessionWin
    if (-not $w -or $w.IsDisposed) {
        $w = New-Object SessionOverlay
        $w.Add_PositionCommitted({ Save-SessionPosition $this })
        $script:SessionWin = $w
        Protect-SessionWindow $w
    }
    Set-SessionRenderer $w.R $cfg $snap
    $w.PermX = [int]$cfg.x; $w.PermY = [int]$cfg.y
    if ($w.EditMode -ne $script:SessionEdit) { $w.EditMode = $script:SessionEdit }
    if (-not $w.Visible) { $w.Show() }
    $w.Place(); $w.SyncTick()
}

function Protect-SessionWindow($W) { if (Get-Command Protect-OverlayWindow -ErrorAction SilentlyContinue) { Protect-OverlayWindow $W } }
function Hide-SessionOverlay { $w = $script:SessionWin; if ($w -and -not $w.IsDisposed -and $w.Visible) { $w.Hide() } }

function Close-SessionOverlay {
    try { if ($script:SessionRun.Play) { Save-Playtime } } catch { }
    $script:SessionEdit = $false
    $w = $script:SessionWin
    if ($w -and -not $w.IsDisposed) { try { $w.Close(); $w.Dispose() } catch { } }
    $script:SessionWin = $null
}

# Quick menu / hotkey: returns the new state.
function Switch-SessionOverlay {
    $cfg = Get-SessionConfig
    if (-not $cfg.on -and (Test-Path Function:\Deny-IfBlocked) -and (Deny-IfBlocked 'otherOverlays')) { return $false }
    $cfg.on = -not $cfg.on
    $script:SessionForce = [bool]$cfg.on
    Save-Store
    Sync-SessionUi
    Update-SessionOverlay
    return [bool]$cfg.on
}

function Save-SessionPosition($W) {
    $cfg = Get-SessionConfig
    $cfg.x = [int]$W.PermX; $cfg.y = [int]$W.PermY
    Save-Store
    $pv = $script:UI.SessPreview
    if ($pv) { $pv.PermX = $cfg.x; $pv.PermY = $cfg.y; $pv.Invalidate() }
}

function Set-SessionEdit([bool]$On) {
    $script:SessionEdit = $On
    $b = $script:UI.SessEditBtn
    if ($b) { $b.Text = if ($On) { 'Done' } else { 'Move it' }; $b.Primary = -not $On; $b.Invalidate() }
    Update-SessionOverlay
}

# ---------- Page ----------
function Build-SessionPage($pg) {
    $u = $script:UI
    Add-PageHeader $pg 'Session'
    $u.SessOn = Add-HeaderSwitch $pg 'Enabled'
    $u.SessOnly = Add-HeaderSwitch $pg 'Only in game' ($u.SessOn.Left - 24)
    $u.SessOnly.Tag = 'onlyPlaying'
    $u.SessOnly.Add_CheckedChanged({ Set-SessionField $this.Tag ([bool]$this.Checked) })
    $u.SessOn.Tag = 'on'
    $u.SessOn.Add_CheckedChanged({ if (-not $script:Loading) { $script:SessionForce = $false }; Set-SessionField $this.Tag ([bool]$this.Checked) })

    # preview + position
    $a = Add-Card $pg '' 28 72 420 238
    $u.SessPreview = New-Object SessionPreview; $u.SessPreview.SetBounds(16, 16, 388, 160); $a.Controls.Add($u.SessPreview)
    $u.SessEditBtn = Add-PrimaryBtn $a 'Move it' 16 186 188 36
    $u.SessEditBtn.Add_Click({ Set-SessionEdit (-not $script:SessionEdit) })
    $rp = Add-Btn $a 'Reset position' 216 186 188 36
    $rp.Add_Click({ Reset-SessionPosition })

    # look
    $b = Add-Card $pg '' 460 72 352 238
    $u.SessLayout = New-Object Segmented; $u.SessLayout.SetBounds(16, 16, 320, 40)
    [void]$u.SessLayout.Items.Add('Stacked'); [void]$u.SessLayout.Items.Add('In a row')
    $b.Controls.Add($u.SessLayout)
    $u.SessLayout.Add_SelectedChanged({ if ($script:UI.SessLayout.SelectedIndex -ge 0) { Set-SessionField 'layout' @('vertical', 'horizontal')[$script:UI.SessLayout.SelectedIndex] } })
    $y = 68
    foreach ($r in @(@{ k = 'SessScale'; t = 'Size'; f = 'scale'; min = 70; max = 160 }, @{ k = 'SessAlpha'; t = 'Opacity'; f = 'alpha'; min = 30; max = 100 })) {
        $row = Add-SliderRow $b $r.t 16 $y 320 $r.min $r.max { param($v) "$v%" } 90 56
        $row.Slider.Tag = $r.f
        $row.Slider.Add_ValueChanged({ Set-SessionField $this.Tag $this.Value })
        $u[$r.k] = $row
        $y += 40
    }
    $u.SessLabels = Add-Switch $b 'Show labels' 11 146 330
    $u.SessLabels.Tag = 'labels'
    $u.SessLabels.Add_CheckedChanged({ Set-SessionField $this.Tag ([bool]$this.Checked) })
    $u.SessLoad = Add-Switch $b 'Colour by load' 11 176 330
    $u.SessLoad.Tag = 'loadColor'
    $u.SessLoad.Add_CheckedChanged({ Set-SessionField $this.Tag ([bool]$this.Checked) })
    # text edge: crisp 1 px outline by default; the soft blurred shadow is opt-in (also used by the quick menu)
    $u.SessSoft = Add-Switch $b 'Soft text shadow' 11 206 330
    $u.SessSoft.Checked = [bool]$script:Store.settings.overlaySoftShadow
    $u.SessSoft.Add_CheckedChanged({ if (-not $script:Loading) { $script:Store.settings.overlaySoftShadow = [bool]$this.Checked; Save-Store; Update-SessionOverlay } })

    # widgets: simple chips
    $c = Add-Card $pg '' 28 322 784 136
    $xr = @(18, 18)
    foreach ($g in $script:SessionGroups) {
        $yy = 14 + 44 * $g.row
        foreach ($w in $g.w) {
            $ch = New-Object SessionChip; $ch.Text = $w[1]; $ch.Tag = $w[0]
            $cw = $ch.PreferredW
            $ch.SetBounds($xr[$g.row], $yy, $cw, 38); $c.Controls.Add($ch)
            $ch.Add_CheckedChanged({ Set-SessionWidget $this.Tag ([bool]$this.Checked) })
            $u["SessW_$($w[0])"] = $ch
            $xr[$g.row] += $cw + 4
        }
        $xr[$g.row] += 22
    }
    $u.SessReadout = Add-Text $c '' 24 106 420 18 8.5 'Muted'
    $u.SessFpsHint = Add-Text $c 'FPS needs real FPS (Performance)' 460 106 300 18 8.5 'Muted'
    $u.SessFpsHint.TextAlign = 'MiddleRight'

    # colour
    $d = Add-Card $pg '' 28 470 784 84
    [void](Add-Caption $d 'Colour' 20 14 200)
    $u.SessColor = New-Object ModeSwatches; $u.SessColor.AllowAuto = $false; $u.SessColor.SetBounds(20, 38, 280, 32); $d.Controls.Add($u.SessColor)
    $u.SessColor.Add_ValueChanged({ Set-SessionField 'color' $this.Value })
    $u.SessSpeed = Add-SliderRow $d 'Rainbow speed' 380 26 380 1 10 { param($v) "$v" } 120 40
    $u.SessSpeed.Slider.Tag = 'speed'
    $u.SessSpeed.Slider.Add_ValueChanged({ Set-SessionField $this.Tag $this.Value })

    $pg.Add_VisibleChanged({ if ($this.Visible) { Sync-SessionUi } elseif ($script:SessionEdit) { Set-SessionEdit $false } })
    Sync-SessionUi
}

function Set-SessionField([string]$Name, $Value) {
    if ($script:Loading) { return }
    $cfg = Get-SessionConfig
    $cfg.$Name = $Value
    $script:Store.settings.sessionOverlay = New-SessionConfig $cfg     # clamp
    Save-Store
    if ($Name -eq 'color') { Sync-SessionUi } else { Update-SessionOverlay }
}

function Set-SessionWidget([string]$Name, [bool]$On) {
    if ($script:Loading) { return }
    $cfg = Get-SessionConfig
    $cfg.widgets.$Name = $On
    Save-Store
    Update-SessionFpsHint
    Update-SessionOverlay
}

function Reset-SessionPosition {
    $cfg = Get-SessionConfig
    $d = New-SessionConfig $null
    $cfg.x = $d.x; $cfg.y = $d.y
    Save-Store
    Sync-SessionUi
}

function Update-SessionFpsHint {
    $u = $script:UI; if (-not $u.SessFpsHint) { return }
    $w = (Get-SessionConfig).widgets
    $fpsOn = (Get-Command Test-FpsHelperOn -ErrorAction SilentlyContinue) -and (Test-FpsHelperOn)
    $u.SessFpsHint.Visible = (-not $fpsOn) -and ($w.fps -or $w.avg -or $w.low)
}

function Update-SessionReadout($Snap) {
    $u = $script:UI; if (-not $u.SessReadout) { return }
    $u.SessReadout.Text = "$($Snap.Game)  $([char]0x00B7)  $([SessionRenderer]::Dur($Snap.Today)) today  $([char]0x00B7)  $([SessionRenderer]::Dur($Snap.Week)) this week"
}

function Sync-SessionUi {
    $u = $script:UI
    if (-not $u.SessOn -or -not $script:Store) { return }
    $cfg = Get-SessionConfig
    $was = $script:Loading; $script:Loading = $true
    try {
        $u.SessOn.Checked = [bool]$cfg.on; $u.SessOnly.Checked = [bool]$cfg.onlyPlaying
        $u.SessLabels.Checked = [bool]$cfg.labels; $u.SessLoad.Checked = [bool]$cfg.loadColor
        $u.SessLayout.SetSelectedSilently($(if ($cfg.layout -eq 'horizontal') { 1 } else { 0 }))
        Set-SliderRow $u.SessScale $cfg.scale; Set-SliderRow $u.SessAlpha $cfg.alpha; Set-SliderRow $u.SessSpeed $cfg.speed
        $u.SessColor.Value = [string]$cfg.color
        $rb = ([string]$cfg.color -eq 'rainbow')
        $u.SessSpeed.Slider.Enabled = $rb; $u.SessSpeed.Label.ForeColor = $(if ($rb) { [Th]::Text } else { [Th]::Line }); $u.SessSpeed.Value.ForeColor = $(if ($rb) { [Th]::Text } else { [Th]::Line })
        foreach ($g in $script:SessionGroups) { foreach ($w in $g.w) { $u["SessW_$($w[0])"].Checked = [bool]$cfg.widgets.($w[0]) } }
    } finally { $script:Loading = $was }
    Update-SessionFpsHint
    Update-SessionOverlay
}

# Overlay picture saved as is + over a busy picture, pure white and pure black (legibility check).
function Save-OverlayShots($Bmp, [string]$Dir, [string]$Name) {
    $Bmp.Save((Join-Path $Dir "$Name.png"), [Drawing.Imaging.ImageFormat]::Png)
    foreach ($k in 0, 1, 2) {
        $b = [Backdrop]::On($Bmp, $k, 24)
        $b.Save((Join-Path $Dir "$Name-on-$(@('busy', 'white', 'black')[$k]).png"), [Drawing.Imaging.ImageFormat]::Png); $b.Dispose()
    }
}

# Design check (-Shots): the overlay in several looks with sample data and a fixed clock.
function Save-SessionShot([string]$Dir) {
    $now = Get-Date -Year 2026 -Month 12 -Day 5 -Hour 21 -Minute 42 -Second 7
    $snap = [pscustomobject]@{ Game = 'Fortnite'; Start = $now.AddMinutes(-72).AddSeconds(-4); Counting = $false; Today = 8040; Week = 32700; Fps = 143.6; Avg = 141.2; Low = 97.8 }
    $all = New-SessionConfig ([pscustomobject]@{ labels = $true; loadColor = $true; widgets = [pscustomobject]@{ date = $true; week = $true; avg = $true; low = $true; cpu = $true; gpu = $true; ram = $true; battery = $true } })
    $looks = @(
        @{ n = 'session-default'; cfg = (New-SessionConfig $null) },
        @{ n = 'session-full'; cfg = $all },
        @{ n = 'session-row'; cfg = (New-SessionConfig ([pscustomobject]@{ layout = 'horizontal'; x = 500; widgets = [pscustomobject]@{ cpu = $true; gpu = $true; today = $false } })) },
        @{ n = 'session-black'; cfg = (New-SessionConfig ([pscustomobject]@{ color = '#000000'; labels = $true; widgets = [pscustomobject]@{ clock24 = $false } })) },
        @{ n = 'session-rainbow'; cfg = (New-SessionConfig ([pscustomobject]@{ color = 'rainbow'; scale = 120; x = 0; widgets = [pscustomobject]@{ low = $true } })) })
    foreach ($l in $looks) {
        $r = New-Object SessionRenderer
        Set-SessionRenderer $r $l.cfg $snap
        $r.FixedNow = $now; $r.BatteryTest = 76; $r.CpuV = 34; $r.GpuV = 78; $r.RamV = 52
        $bmp = $r.Picture(); Save-OverlayShots $bmp $Dir $l.n; $bmp.Dispose()
    }
}
