# History page: every change applied to the system, newest first, with a one-click Undo (src\core\History.ps1).
# Also: image slider changes while Tryhard is on (coalesced) and the crash-recovery prompt shown at launch.

$script:HistoryLabels = @{
    activate = 'Tryhard mode'; deactivate = 'Back to normal'; preset = 'Preset'; game = 'Game profile'
    image = 'Image'; graphics = 'Fortnite graphics'; undo = 'Undo'; recover = 'Crash recovery'
}

function Get-HistoryColor([string]$Kind) {
    switch ($Kind) {
        'activate' { return [Th]::Ok }
        'game' { return [Th]::Ok }
        'preset' { return [Th]::Accent }
        'image' { return [Th]::Accent }
        'graphics' { return [Drawing.Color]::FromArgb(240, 180, 60) }
        'recover' { return [Drawing.Color]::FromArgb(240, 180, 60) }
        'undo' { return [Th]::Muted }
        default { return [Drawing.Color]::FromArgb(170, 170, 182) }
    }
}

function Build-HistoryPage($pg) {
    $u = $script:UI
    Add-PageHeader $pg 'History'
    $hero = Add-Card $pg '' 28 72 784 100
    Add-Caption $hero 'Last change' 20 16 300 | Out-Null
    $u.HistLast = Add-Text $hero '' 20 38 560 30 14 'Text' -Bold
    $u.HistLast.Font = [Th]::H(14); $u.HistLast.AutoEllipsis = $true
    $u.HistLastSub = Add-Text $hero '' 20 68 580 18 9 'Muted'
    $u.HistLastSub.AutoEllipsis = $true
    $u.HistUndo = Add-PrimaryBtn $hero 'Undo' 644 32 120 36
    $u.HistUndo.Font = [Th]::H(10)
    $u.HistUndo.Add_Click({ Invoke-UiUndo })

    $c = Add-Card $pg '' 28 184 784 444
    Add-Caption $c 'All changes' 20 16 300 | Out-Null
    $u.HistCount = Add-Text $c '' 400 12 260 26 8.5 'Muted'
    $u.HistCount.TextAlign = 'MiddleRight'
    $clr = Add-Btn $c 'Clear' 676 10 88 30 -Flat
    $clr.Add_Click({
        if (@(Get-History).Count -and [Dlg2]::Confirm($script:Form, 'Clear the history?', 'The list is emptied and the changes in it can no longer be undone. Nothing on your system changes.', 'Clear', $true)) { Clear-History; Show-Toast 'History cleared' }
    })
    [void](Add-Divider $c 20 48 744)
    $u.HistList = New-Object RichList; $u.HistList.SetBounds(12, 56, 760, 376)
    $u.HistList.Selectable = $false; $u.HistList.ItemH = 54; $u.HistList.Empty = 'Changes you apply show up here, newest first.'
    $c.Controls.Add($u.HistList)
}

# "normal screen, image 0 / 110% / 1.10, preset Tryhard, Fortnite graphics"
function Get-UndoSummary($B) {
    $p = @()
    $p += $(if ($B.res) { "screen $($B.res)" } else { 'normal screen' })
    $p += $(if ($B.image) { 'image {0} / {1}% / {2}' -f $(if ([int]$B.image.bri -gt 0) { "+$($B.image.bri)" } else { "$($B.image.bri)" }), $B.image.con, ([int]$B.image.gam / 100.0).ToString('0.00', [Globalization.CultureInfo]::InvariantCulture) } else { 'neutral image' })
    if ($B.working) { $p += "preset $($B.working.name)" }
    if ($B.gfx) { $p += 'Fortnite graphics' }
    return ($p -join ', ')
}

function Update-HistoryUi {
    $u = $script:UI; if (-not $u.HistList) { return }
    $list = @(Get-History)
    $target = Get-UndoTarget
    $now = Get-Date
    $u.HistList.Clear()
    for ($i = $list.Count - 1; $i -ge 0; $i--) {
        $e = $list[$i]
        $badge = if ($target -and $e.id -eq $target.id) { 'Undo' } elseif ($e.undone) { 'Undone' } else { '' }
        $u.HistList.Add($e.text, $script:HistoryLabels[$e.kind], (Format-HistoryTime $e.t $now), $badge, (Get-HistoryColor $e.kind).ToArgb(), ([bool]$e.undone -or $e.kind -eq 'undo'))
    }
    $u.HistList.Done()
    $u.HistCount.Text = if ($list.Count) { "$($list.Count) change$(if ($list.Count -ne 1) { 's' })" } else { '' }
    $u.HistUndo.Enabled = [bool]$target
    if ($target) {
        $u.HistLast.Text = $target.text
        $u.HistLastSub.Text = "$(Format-HistoryTime $target.t $now) · Undo restores $(Get-UndoSummary $target.undo)"
    } elseif ($list.Count) {
        $last = $list[$list.Count - 1]
        $u.HistLast.Text = $last.text
        $u.HistLastSub.Text = if ($last.kind -eq 'undo') { 'Nothing else to undo' } else { "$(Format-HistoryTime $last.t $now) · This change cannot be undone" }
    } else { $u.HistLast.Text = 'Nothing to undo'; $u.HistLastSub.Text = 'Changes FastConfig makes to your system can be undone here.' }
    $u.HistUndo.Invalidate()
}

function Invoke-UiUndo {
    if ($script:Busy) { return }
    $t = Get-UndoTarget
    if (-not $t) { Show-Toast 'Nothing to undo'; return }
    $script:Busy = $true
    try {
        $form = $script:Form
        $confirm = { [Dlg2]::Confirm($form, 'Fortnite is open', "To restore the graphics, Fortnite must be closed and restarted.`nYou will lose your current match.", 'Close and restart', $false) }.GetNewClosure()
        $r = Invoke-HistoryUndo $confirm
        if (-not $r.Entry) { Show-Toast 'Nothing to undo'; return }
        $b = $r.Entry.undo
        if ($b.working) {
            $script:Cur = ConvertTo-Profile $b.working
            Save-Working; Sync-UiFromProfile; Refresh-PresetList
        } elseif ($b.image -and $script:Cur) {
            # the tick re-applies the edited values: they must match what was just restored
            $script:Cur.bri = [int]$b.image.bri; $script:Cur.con = [int]$b.image.con; $script:Cur.gam = [int]$b.image.gam
            Save-Working; Sync-UiFromProfile
        }
        if ($b.cross) { if (-not (Test-CrosshairShown)) { Show-Crosshair } } else { Hide-Crosshair }
        if (Get-Command Start-PerfSession -ErrorAction SilentlyContinue) {
            if ($b.perf -and -not $script:PerfSessionOn) { [void](Start-PerfSession) }
            elseif (-not $b.perf -and $script:PerfSessionOn) { [void](Stop-PerfSession) }
            if (Get-Command Update-PerfUi -ErrorAction SilentlyContinue) { Update-PerfUi }
        }
        $script:AutoActive = $false; $script:AutoCross = $false; $script:PreGameProfile = $null
        Update-ImageShadow
        Show-Toast ("Undone: $($r.Entry.text)" + $(if (-not $r.Ok) { ' · ' + ($r.Messages -join ' · ') } else { '' })) $(if ($r.Ok) { 1 } else { 2 })
    } catch {
        Write-Log ERROR "Undo: $($_.Exception.Message)"
        Show-Toast "Error: $($_.Exception.Message)" 2
    } finally { $script:Busy = $false; Update-Ui; Update-HistoryUi }
}

# Image sliders moved while Tryhard is on: one entry per burst of changes.
function Register-ImageChange {
    if (-not ($script:Store.state.active -and $script:Cur.mScreen)) { return }
    $c = $script:Cur
    $txt = 'Image: brightness {0}, contrast {1}%, gamma {2}' -f $(if ([int]$c.bri -gt 0) { "+$($c.bri)" } else { "$($c.bri)" }), $c.con, ([int]$c.gam / 100.0).ToString('0.00', [Globalization.CultureInfo]::InvariantCulture)
    $last = @(Get-History) | Select-Object -Last 1
    $lt = [datetime]::MinValue
    if ($last -and $last.kind -eq 'image' -and -not $last.undone -and [datetime]::TryParse([string]$last.t, [ref]$lt) -and ((Get-Date) - $lt).TotalSeconds -lt 20) {
        [void](Add-HistoryChange 'image' $txt $null -Coalesce); return
    }
    $before = Get-SystemState -NoGfx
    if ($script:ImageShadow) { $before.image = $script:ImageShadow }
    [void](Add-HistoryChange 'image' $txt $before)
}

# "Keep" after a crash: Active is only kept when the screen really is in the preset's state, otherwise the app says Normal
# (the Fortnite snapshot stays, so the originals can still be restored). $true = marked Normal.
function Repair-KeptState($Profile) {
    try {
        if (-not $script:Store.state.active) { return $false }
        $p = Get-SafeProfile $Profile
        if (-not $p -or -not $p.mScreen) { return $false }
        if ($p.res -and ($null -eq $p.mStretch -or [bool]$p.mStretch)) {
            $dev = (Get-PresetScreen $p).Device
            $now = Get-ScreenModeNow $dev
            if (-not $now -or "$($now.w)x$($now.h)" -eq $p.res) { return $false }
        } elseif ((Test-ImageModified) -ne $false -or (Test-VibranceApplied)) { return $false }
        Set-ActiveState $false
        if (Get-Command Clear-ActivateMemo -ErrorAction SilentlyContinue) { Clear-ActivateMemo }
        Write-Log INFO 'Crash recovery: screen not in the preset state, marked Normal'
        return $true
    } catch { Write-Log WARN "Keep state: $($_.Exception.Message)"; return $false }
}

# Launch after a crash with Tryhard changes left behind. Returns $true if the user restored.
function Invoke-StartupRecovery {
    $msg = 'FastConfig closed unexpectedly while Tryhard mode was on. Restore your screen and settings?'; $btn = 'Restore now'
    $scr = ''; if (Get-Command Get-ScreenRecoveryText -ErrorAction SilentlyContinue) { try { $scr = Get-ScreenRecoveryText } catch { } }
    if ($scr) { $msg = "FastConfig closed unexpectedly and your screen is not at its normal size. Put it back to $($scr -replace 'x', [string][char]0x00D7) and restore your settings?"; $btn = 'Restore my screen' }   # screen-recovery.json (src\core\ScreenMode.ps1)
    $c = [Dlg2]::Choice($null, 'Unexpected close', $msg, [string[]]@('Keep', $btn), 1, -1)
    if ($c -ne 1) { Write-Log INFO 'Crash recovery: user kept the current state'; [void](Repair-KeptState $script:Cur); return $false }
    $r = Invoke-CrashRestore
    $script:StartupToast = @{ Text = "Restored: $($r.Messages -join ' · ')"; Kind = $(if ($r.Ok) { 1 } else { 2 }) }
    return $true
}
