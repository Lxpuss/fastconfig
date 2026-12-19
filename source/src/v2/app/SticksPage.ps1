# Tool 'Stick calibration' (no Active switch). It is the ONLY home of the drift counter (the Controller test page has none).
#  - Calibration: the guided wizard of the Crosshair studio (src\ui\ReticleCal.cs) with its status here too: a banner and a
#    5 s countdown per step on the game, Use / Discard here. Fortnite's own tweak-zone values alone are enough for the
#    stick-follow crosshair: calibrating only refines the max travel.
#  - Drift counter: a SOFTWARE option for FastConfig's own stick-follow crosshair (src\core\DriftFix.ps1, maths in
#    src\ui\DriftFix.cs). Measured at rest, per controller (XInput slot). The game still receives the raw pad: for that an
#    external tool is needed (link to the Extra tools page below).
# The drift counter card is built by New-DriftCounterCard (this page only).
# -Shots / tests ($script:Headless): the real pad is never read (Read-PadState gives demo values), no browser, no capture.

$script:DriftMeasure = $null         # @{ Start; Xs; Ys; Slot; Secs }
$script:DriftMeasureSecs = 5
$script:DriftViews = @()             # every drift counter card on screen (Sticks page, Controller tab)
$script:DriftTimer = $null
$script:DriftUiLoading = $false
$script:DriftLastSummary = ''

function Build-SticksPage($pg) {
    $u = $script:UI
    $u.SticksPage = $pg
    [void](Add-PageHeader $pg (Tx 'Stick calibration'))

    # --- calibration
    $c = Add-Card $pg '' 40 88 372 252
    [void](Add-Caption $c (Tx 'Calibration') 22 16 328)
    [void](Add-Text $c (Tx "1. Press Start, then switch to your game.`n2. Hold the right stick left, right, up, down.`n3. Rotate it slowly. A countdown guides you.") 22 42 328 62 9.5 'Text')
    $u.StCalInfo = Add-Text $c '' 22 114 328 52 9 'Muted'
    $u.StCalBtn = Add-PrimaryBtn $c (Tx 'Start calibration') 22 190 190 40
    $u.StCalBtn.Add_Click({ Invoke-CrossSafe 'calibrate' { Switch-CrossCalibration } })
    $u.StCalYes = Add-PrimaryBtn $c (Tx 'Use' -C cal) 226 190 50 40; $u.StCalYes.Visible = $false
    $u.StCalYes.Add_Click({ Invoke-CrossSafe 'calibrate' { Approve-CrossCalibration; Sync-SticksPage } })
    $u.StCalNo = Add-Btn $c (Tx 'Discard') 288 190 62 40; $u.StCalNo.Visible = $false
    $u.StCalNo.Add_Click({ Invoke-CrossSafe 'calibrate' { Deny-CrossCalibration; Sync-SticksPage } })
    $u.StCalForget = Add-Btn $c (Tx 'Forget calibration') 220 190 130 40
    $u.StCalForget.Add_Click({ Invoke-CrossSafe 'calibrate' { if (Remove-CrossCal) { Show-Toast (Tx 'Calibration forgotten for this game size.') 1 } else { Show-Toast (Tx 'No calibration to forget.') 2 }; Sync-SticksPage } })

    # --- drift counter
    $script:DriftViews = @($script:DriftViews | Where-Object { $_.Id -ne 'sticks' })
    $u.StDrift = New-DriftCounterCard $pg 428 88 372 252 'sticks'

    # --- the game itself still gets the raw pad: one line and a link to the tools that change that
    $t = Add-Card $pg '' 40 356 760 62
    [void](Add-Text $t (Tx 'Drift in the game too? An extra tool can fix it.') 22 20 500 22 9.5 'Muted')
    $u.StTools = Add-Btn $t (Tx 'Extra tools') 608 13 130 36
    $u.StTools.Add_Click({ Open-ExtraToolsPage 'ds4windows' })
    Sync-SticksPage
}

# ---------- calibration status (called from src\app\CrosshairPage.ps1: Set-CrossCalStatus / Set-CrossCalRunning) ----------
$script:SticksCalText = ''
function Sync-SticksCal([string]$Text, [bool]$Pending) {
    $u = $script:UI; if (-not $u.StCalInfo) { return }
    $script:SticksCalText = $Text
    $u.StCalInfo.Text = $Text
    $u.StCalYes.Visible = $Pending; $u.StCalNo.Visible = $Pending; $u.StCalForget.Visible = -not $Pending
    $u.StCalBtn.Enabled = -not $Pending
}
function Sync-SticksRunning([bool]$On) {
    $u = $script:UI; if (-not $u.StCalBtn) { return }
    $u.StCalBtn.Text = if ($On) { Tx 'Stop calibrating' } else { Tx 'Start calibration' }; $u.StCalBtn.Invalidate()
}
# What is in use now: Fortnite's own values (the ones that alone are enough) and the calibration of this game size.
function Get-SticksCalSummary {
    $parts = @()
    try {
        $e = Get-CrossPadNow
        if ($e -and $e.Auto) {
            $parts += $(if ($script:CrossFn -and $script:CrossFn.R) { Tx "Using Fortnite's own settings. Calibrating is optional." } else { Tx 'Using your Crosshair values.' })
        } else { $parts += (Tx 'Optional: turn on Follow Fortnite settings in Crosshair.') }
        $cal = Get-CrossCalNow
        if ($cal) { $parts += (Tx 'Calibrated at {0}x{1}.' $cal.w $cal.h) }
    } catch { Write-Log WARN "Sticks page: $($_.Exception.Message)" }
    return ($parts -join ' ')
}
function Sync-SticksPage {
    $u = $script:UI
    if ($u.StCalInfo -and -not $script:CrossCal.Pending) {
        $running = [bool]($script:CrossCal.Wizard -and $script:CrossCal.Wizard.Running)
        if (-not $running) { $u.StCalInfo.Text = Get-SticksCalSummary }
        $u.StCalYes.Visible = $false; $u.StCalNo.Visible = $false
        $u.StCalForget.Visible = $true; $cn = $null; try { $cn = Get-CrossCalNow } catch { }; $u.StCalForget.Enabled = [bool]$cn
        $u.StCalBtn.Enabled = $true
    }
    Sync-DriftViews
}

# ---------- drift counter ----------
function Get-DriftPadSlot { if ($script:Headless -or -not ('PadProbe' -as [type])) { return 0 }; try { [int][PadProbe]::Slot } catch { 0 } }

# Builds one drift counter card (the Stick calibration page).
function New-DriftCounterCard($Parent, [int]$X, [int]$Y, [int]$W, [int]$H, [string]$Id = 'sticks') {
    $card = Add-Card $Parent '' $X $Y $W $H
    $v = @{ Id = $Id; Card = $card }
    [void](Add-Caption $card (Tx 'Drift counter') 22 16 ($W - 44))
    $v.On = Add-Switch $card (Tx 'Counter minimal drift') 17 40 ($W - 34)
    $v.Pad = Add-Text $card '' 22 74 ($W - 44) 20 9 'Muted'
    $v.Measure = Add-Btn $card (Tx 'Measure at rest (5 s)') 22 100 190 38
    $v.Forget = Add-Btn $card (Tx 'Forget this pad') 222 100 ($W - 244) 38
    $v.Result = Add-Text $card '' 22 146 ($W - 44) 42 9 'Text'
    $v.Ignore = Add-SliderRow $card (Tx 'Ignore zone') 22 ($H - 56) ($W - 44) 0 20 { param($x) if ($x -eq 0) { Tx 'Off' -C zone } else { Format-Pct $x } } 104 64
    $v.Note = Add-Text $card '' 22 ($H - 22) ($W - 44) 18 8 'Muted'
    $v.Note.Text = (Tx 'Moves the FastConfig crosshair only.')
    # Not closures: a GetNewClosure script block runs in its own module scope, where the page functions below are not
    # visible and $script:DriftUiLoading is another variable ('Set-DriftIgnoreFromUi is not recognised' when the Controller page
    # was built). Each control carries its view in Tag instead.
    foreach ($c in $v.On, $v.Measure, $v.Forget, $v.Ignore.Slider) { $c.Tag = $v }
    $v.On.Add_CheckedChanged({ if (-not $script:DriftUiLoading) { Set-DriftFixOn ([bool]$this.Checked); Sync-DriftViews } })
    $v.Measure.Add_Click({ if ($script:DriftMeasure) { Stop-DriftMeasure (Tx 'Measure cancelled.') } else { Start-DriftMeasure } })
    $v.Forget.Add_Click({ Remove-DriftFixSlot (Get-DriftPadSlot); Show-Toast (Tx 'Drift measure forgotten for this controller.') 1; Sync-DriftViews })
    $v.Ignore.Slider.Add_ValueChanged({ if (-not $script:DriftUiLoading) { Set-DriftIgnoreFromUi ([int]$this.Value); Sync-DriftViews } })
    $script:DriftViews += $v
    Sync-DriftViews
    return $v
}
# The ignore zone of the controller that was measured, else the default one.
function Set-DriftIgnoreFromUi([int]$Pct) {
    $slot = Get-DriftPadSlot; $e = Get-DriftFixSlot $slot
    if ($e) {
        $list = @(Get-DriftFixSlots | Where-Object { $_.slot -ne $slot }) + [pscustomobject]@{ slot = $slot; offX = $e.offX; offY = $e.offY; ignore = $Pct; at = $e.at }
        Set-StoreSetting 'padDriftSlots' @(ConvertTo-DriftSlots $list); Sync-DriftFix; Save-Store
    } else { Set-DriftFixIgnore $Pct }
}
function Sync-DriftViews {
    if (-not @($script:DriftViews).Count) { return }
    $slot = Get-DriftPadSlot; $e = Get-DriftFixSlot $slot
    $pad = if ($script:Headless) { Tx 'Demo values (the controller is not read here).' } elseif ((Read-PadState).Ok) { Tx '{0} is connected.' (Get-DriftSlotName $slot) } else { Tx 'No controller found. Plug one in (or switch it on).' }
    $res = if ($script:DriftMeasure) { Tx 'Measuring: leave the controller flat, hands off the sticks.' }
        elseif ($e) { Get-DriftFixSummary ([pscustomobject]@{ OffX = $e.offX; OffY = $e.offY; OffsetPct = [Math]::Round([Math]::Sqrt($e.offX * $e.offX + $e.offY * $e.offY) / 10.0, 1); WanderPct = 0; Ignore = $e.ignore; Samples = 0; TooBig = ([Math]::Sqrt($e.offX * $e.offX + $e.offY * $e.offY) -ge $script:DriftOffsetTooBig); Moved = $false }) }
        else { Tx 'Not measured yet. Lay the controller flat.' }
    if ($script:DriftLastSummary -and -not $script:DriftMeasure) { $res = $script:DriftLastSummary }
    $ign = if ($e) { [int]$e.ignore } else { Get-DriftFixIgnore }
    $script:DriftUiLoading = $true
    try {
        foreach ($v in $script:DriftViews) {
            if ($v.Card.IsDisposed) { continue }
            $v.On.Checked = (Get-DriftFixOn); $v.On.Invalidate()
            $v.Pad.Text = $pad; $v.Result.Text = $res
            Set-SliderRow $v.Ignore $ign
            $v.Measure.Text = if ($script:DriftMeasure) { Tx 'Cancel ({0} s)' ([Math]::Max(0, $script:DriftMeasureSecs - [int]((Get-Date) - $script:DriftMeasure.Start).TotalSeconds)) } else { Tx 'Measure at rest (5 s)' }
            $v.Measure.Invalidate(); $v.Forget.Enabled = [bool]$e
        }
    } finally { $script:DriftUiLoading = $false }
}

# The right stick is read for 5 s (33 ms steps while measuring only), then the resting spot is stored for this controller.
function Start-DriftMeasure {
    if (-not (Read-PadState).Ok) { Show-Toast (Tx 'No controller found. Plug one in first.') 2; return }
    $script:DriftLastSummary = ''
    $script:DriftMeasure = @{ Start = Get-Date; Xs = (New-Object Collections.Generic.List[double]); Ys = (New-Object Collections.Generic.List[double]); Slot = (Get-DriftPadSlot) }
    if (-not $script:Headless) {
        if (-not $script:DriftTimer) { $script:DriftTimer = New-Object Windows.Forms.Timer; $script:DriftTimer.Interval = 33; $script:DriftTimer.Add_Tick({ Step-DriftMeasure }) }
        $script:DriftTimer.Start()
    }
    Sync-DriftViews
}
function Stop-DriftMeasure([string]$Message = '') {
    $script:DriftMeasure = $null
    if ($script:DriftTimer) { $script:DriftTimer.Stop() }
    if ($Message) { Show-Toast $Message 2 }
    Sync-DriftViews
}
# One step: adds a sample; after 5 s the measure ends. $Now lets the tests move the clock.
function Step-DriftMeasure($Now = $null) {
    $m = $script:DriftMeasure; if (-not $m) { return }
    if ($null -eq $Now) { $Now = Get-Date }
    $st = Read-PadState
    if (-not $st.Ok) { Stop-DriftMeasure (Tx 'Controller disconnected: measure cancelled.'); return }
    $m.Xs.Add([double]$st.Rx); $m.Ys.Add([double]$st.Ry)
    $left = $script:DriftMeasureSecs - [int]($Now - $m.Start).TotalSeconds
    if ($left -le 0) { Complete-DriftMeasure } elseif ($m.LastLeft -ne $left) { $m.LastLeft = $left; Sync-DriftViews }
}
function Complete-DriftMeasure {
    $m = $script:DriftMeasure; if (-not $m) { return }
    $script:DriftMeasure = $null
    if ($script:DriftTimer) { $script:DriftTimer.Stop() }
    $r = Get-DriftFixFromSamples $m.Xs.ToArray() $m.Ys.ToArray()
    if (-not $r) { $script:DriftLastSummary = (Tx 'Too few readings. Measure again.'); Sync-DriftViews; return }
    $script:DriftLastSummary = Get-DriftFixSummary $r
    if ($r.Moved) { Show-Toast (Tx 'The stick moved during the measure. Put the controller down and repeat.') 2 }
    elseif ($r.TooBig) { Show-Toast (Tx 'Too much drift for software: the stick needs cleaning or repair.') 2 }
    else {
        Set-DriftFixSlot $m.Slot $r
        $script:DriftLastSummary = ''
        Show-Toast (Tx 'Measured: {0} rests {1}% off centre. Switch the counter on to use it.' (Get-DriftSlotName $m.Slot) $r.OffsetPct) 1
    }
    Sync-DriftViews
}
