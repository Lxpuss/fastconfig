# "Support FastConfig": the quiet reminder and the Settings card (docs\SUPPORT.md). The logic (codes, schedule) is in
# src\core\Support.ps1. Loaded by TryhardSwitch.ps1 after the pages.
#   - Shown from the 3rd start, then at most once every 7 days; never during a game, never while Active, never with a sound,
#     never over another program (only when the FastConfig window is open and in front).
#   - Three buttons: Donate (opens SUPPORT_URL, src\core\Paths.ps1), Later, I have a code.
#   - Inactive and invisible while SUPPORT_URL is the KOFI_URL_TODO placeholder: no timer, no card, no badge.

$script:Support = @{ Timer = $null; Tries = 0; Open = $false; Fails = 0; LockUntil = 0 }
$script:SupportMaxTries = 15      # looks again every 2 minutes, for at most half an hour, then waits for the next start

# The text of the reminder (plain, no pressure; nothing in the app depends on it).
function Get-SupportText { return (Tx 'FastConfig is free and made by one person. If it helps you, a small donation keeps it going. Nothing is locked either way.') }

# Donate: opens the page in the browser. $false when the feature is off.
function Open-SupportPage {
    $u = Get-SupportUrl
    if (-not $u) { return $false }
    try { Start-Process $u; return $true } catch { Write-Log WARN "Support page: $($_.Exception.Message)"; return $false }
}

# "I have a code": asks for it (a few tries; too many wrong ones wait a minute), saves a good one, says so.
# $Entered: tests give the text instead of the box. Returns $true when a code was accepted.
function Invoke-SupportCode([string]$Entered = $null) {
    $s = $script:Support
    for ($try = 0; $try -lt 3; $try++) {
        if ([Environment]::TickCount -lt $s.LockUntil) { Show-Toast (Tx 'Too many tries. Wait a minute.') 2; return $false }
        $t = $Entered
        if ($null -eq $t) {
            $t = [Dlg]::Prompt($script:Form, (Tx 'Supporter code'), (Tx 'Enter the code from your Ko-fi thank-you message'), '', (Tx 'Check'))
            if ($null -eq $t) { return $false }
        }
        if (Use-SupportCode $t) {
            $s.Fails = 0
            Show-Toast (Tx 'Thank you. Reminders are off for good.') 1
            Sync-SupportCard
            return $true
        }
        $s.Fails++
        if ($s.Fails -ge 5) { $s.LockUntil = [Environment]::TickCount + 60000; $s.Fails = 0 }
        Show-Toast (Tx 'That code does not work. Check it and try again.') 2
        if ($null -ne $Entered) { return $false }
    }
    return $false
}

# The reminder itself: three buttons. Counts as shown as soon as it opens, so it never comes back sooner than 7 days.
function Show-SupportPrompt {
    $s = $script:Support
    if ($s.Open) { return }
    $s.Open = $true
    try {
        Set-SupportShown
        $i = [Dlg2]::Choice($script:Form, (Tx 'Support FastConfig'), (Get-SupportText), [string[]]@((Tx 'I have a code'), (Tx 'Later'), (Tx 'Donate')), 2, -1)
        if ($i -eq 2) { if (-not (Open-SupportPage)) { Show-Toast (Tx 'Could not open the page.') 2 } }
        elseif ($i -eq 0) { [void](Invoke-SupportCode) }
    } finally { $s.Open = $false }
}

# Only when nothing could be disturbed: the window is open and in front (no other program is, so no game), no other box of
# ours is open, no first setup, nothing busy.
function Test-SupportQuietNow {
    $f = $script:Form
    if (-not $f -or $f.IsDisposed -or -not $f.Visible -or $f.WindowState -eq [Windows.Forms.FormWindowState]::Minimized) { return $false }
    if ($script:Quitting -or $script:Busy -or $script:Headless) { return $false }
    if ((Test-Path Function:\Test-FirstRunShown) -and (Test-FirstRunShown)) { return $false }
    if (-not $f.ContainsFocus -or [Windows.Forms.Form]::ActiveForm -ne $f) { return $false }
    return $true
}

# Due by the calendar alone (a game or Active would only make it wait).
function Test-SupportPending {
    $st = $script:Store.settings
    return (Test-SupportDue ([int]$st.supportLaunches) ([string]$st.supportLastShown) (Test-Supporter) $false $false (Test-SupportConfigured))
}

# A start of the app (late start step): counts it and, when a reminder may be due, arms ONE timer. Idle cost otherwise: none.
function Start-SupportSchedule {
    if ($script:Headless -or -not (Test-SupportConfigured)) { return }
    Register-SupportLaunch
    if (Test-Supporter) { return }
    # not due at all (before the 3rd start, or shown less than 7 days ago): no timer
    if (-not (Test-SupportPending)) { return }
    $script:Support.Tries = 0
    Start-SupportTimer 45000
}
function Start-SupportTimer([int]$Ms) {
    $s = $script:Support
    if (-not $s.Timer) {
        $t = New-Object Windows.Forms.Timer
        $t.Add_Tick({ Step-SupportSchedule })
        $s.Timer = $t
    }
    $s.Timer.Interval = $Ms; $s.Timer.Start()
}
function Stop-SupportTimer {
    $s = $script:Support
    if ($s.Timer) { $s.Timer.Stop(); $s.Timer.Dispose(); $s.Timer = $null }
}
function Step-SupportSchedule {
    $s = $script:Support
    if ($s.Timer) { $s.Timer.Stop() }
    try {
        if ($script:Quitting) { Stop-SupportTimer; return }
        $s.Tries++
        if ((Test-SupportQuietNow) -and (Test-SupportDueNow (Get-RunningProcessNames))) { Stop-SupportTimer; Show-SupportPrompt; return }
        # not due any more (a code was entered, shown meanwhile): stop. A game or Active only make it wait.
        if (-not (Test-SupportPending)) { Stop-SupportTimer; return }
    } catch { Write-Log WARN "Support reminder: $($_.Exception.Message)" }
    if ($s.Tries -ge $script:SupportMaxTries) { Stop-SupportTimer; return }
    Start-SupportTimer 120000
}

# ---------- Settings card ----------
# Settings: a short card under "Data and help" (same buttons as the reminder, the Supporter badge). Absent while the feature is off.
function Add-SupportCard($Pg) {
    $u = $script:UI
    if (-not (Test-SupportConfigured)) { return }
    $c = Add-Card $Pg '' 40 0 760 96; [void]$u.SCards.Add($c)
    $u.SupCard = $c
    [void](Add-Caption $c (Tx 'Support FastConfig') 22 14 260)
    $u.SupBadge = Add-Text $c (Tx 'Supporter') 640 14 98 22 9.5 'Accent' -Bold; $u.SupBadge.TextAlign = 'MiddleRight'
    $u.SupText = Add-Text $c '' 22 46 420 34 9.5 'Muted'; $u.SupText.TextAlign = 'MiddleLeft'
    $u.SupDonate = Add-Btn $c (Tx 'Donate') 458 46 90 34 -Primary
    $u.SupDonate.Add_Click({ if (-not (Open-SupportPage)) { Show-Toast (Tx 'Could not open the page.') 2 } })
    $u.SupCode = Add-Btn $c (Tx 'I have a code') 556 46 182 34
    $u.SupCode.Add_Click({ [void](Invoke-SupportCode) })
    Sync-SupportCard
}
function Sync-SupportCard {
    $u = $script:UI; $c = $u.SupCard
    if (-not $c -or $c.IsDisposed) { return }
    $sup = Test-Supporter
    $u.SupBadge.Visible = $sup
    $u.SupCode.Visible = -not $sup
    $u.SupText.Text = $(if ($sup) { Tx 'Thank you for supporting FastConfig.' } else { Tx 'Free and made by one person. A donation keeps it going.' })
    $u.SupDonate.Text = $(if ($sup) { Tx 'Donate again' } else { Tx 'Donate' })
    if ($sup) { $u.SupDonate.Primary = $false }
    $c.Invalidate()
}
