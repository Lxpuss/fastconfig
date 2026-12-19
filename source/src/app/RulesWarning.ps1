# The warning shown when the main window opens: use FastConfig with care, read the game's rules, bans are the player's
# responsibility. At every launch until "Do not show again" is ticked; the close button works after 3 seconds.
# Once per run, only on a window the user can see (a start in the tray shows it when the window is first opened), never
# with -Shots or in tests (they do not register it).
# Also here, on the same "first time the window is seen": What's new, once after every update (bottom of this file).

$script:RulesWaitMs = 3000
$script:Rules = @{ Shown = $false; Timer = $null; Waited = 0; Dlg = $null; Busy = $false; NewsShown = $false; News = $null; NewsDlg = $null }

# Whole seconds left on the countdown (0 = the button works).
function Get-RulesSecondsLeft([double]$ElapsedMs) { return [int][Math]::Ceiling([Math]::Max(0, $script:RulesWaitMs - $ElapsedMs) / 1000.0) }

function Test-RulesWarningWanted { return (-not $script:Rules.Shown -and -not $script:Headless -and -not [bool]$script:Store.settings.rulesWarningHide) }

# The dialog's state after $ElapsedMs: the button's text and whether it works.
function Update-RulesWarning([double]$ElapsedMs) {
    $d = $script:Rules.Dlg; if (-not $d) { return }
    $left = Get-RulesSecondsLeft $ElapsedMs
    $d.Left = $left
    $d.Button.Text = if ($left -gt 0) { Tx 'Close ({0})' $left } else { Tx 'Close' }
    $d.Button.Enabled = ($left -le 0)
    if ($left -le 0 -and $d.Clock) { $d.Clock.Stop() }
}

# May the dialog close now? Never before the countdown, unless FastConfig or Windows is closing.
function Test-RulesCloseAllowed([Windows.Forms.CloseReason]$Reason) {
    if ($script:Quitting) { return $true }
    if (@('WindowsShutDown', 'ApplicationExitCall', 'TaskManagerClosing') -contains [string]$Reason) { return $true }   # i18n-ok
    $d = $script:Rules.Dlg
    return (-not $d -or $d.Left -le 0)
}

function Save-RulesWarningChoice {
    $d = $script:Rules.Dlg
    if ($d -and $d.Left -le 0 -and $d.Never.Checked) { $script:Store.settings.rulesWarningHide = $true; Save-Store }
}

# The dialog, not shown (-Shots and the tests look at it without showing it). The app's own parts: the cut card with its
# accent tab (ThemedDialog), the page title with its rule (PageTitle), the slanted switch and the slanted primary button.
function New-RulesWarningDialog {
    $P = 30; $w = 500
    $f = New-Object ThemedDialog
    $t = New-Object PageTitle; $t.Text = Tx 'Use it with care'; $t.SetBounds(($P - 6), 20, ($w - 2 * $P + 6), 58); $f.Controls.Add($t)
    $text = Tx 'FastConfig changes settings and shows things over your games. Before using it in a game, read that game''s rules. A ban is possible, and it is your responsibility.'
    $m = Add-DialogText $f $text $P 96 ($w - 2 * $P) 11
    $y = $m.Bottom + 22
    $rule = New-Object Windows.Forms.Panel; $rule.BackColor = [Th]::Line; $rule.SetBounds($P, $y, ($w - 2 * $P), 1); $f.Controls.Add($rule)
    $y += 22
    $never = Add-Switch $f (Tx 'Do not show again') ($P - 4) ($y + 6) 280
    $never.BackColor = [Th]::Card
    $b = New-Object TButton; $b.Primary = $true; $b.Font = [Th]::H(10.5)
    $b.SetBounds(($w - $P - 160), $y, 160, 42); $f.Controls.Add($b)
    $f.ClientSize = New-Object Drawing.Size($w, ($y + 42 + 26))
    $f.Text = $t.Text
    $clock = New-Object Windows.Forms.Timer; $clock.Interval = 100
    $script:Rules.Dlg = @{ Form = $f; Title = $t; Message = $m; Never = $never; Button = $b; Clock = $clock; Watch = (New-Object Diagnostics.Stopwatch); Left = 0 }
    Update-RulesWarning 0
    $clock.Add_Tick({ $d = $script:Rules.Dlg; if ($d) { Update-RulesWarning $d.Watch.Elapsed.TotalMilliseconds } })
    $b.Add_Click({ $d = $script:Rules.Dlg; if ($d -and $d.Left -le 0) { $d.Form.DialogResult = [Windows.Forms.DialogResult]::OK; $d.Form.Close() } })
    $f.Add_Shown({ $d = $script:Rules.Dlg; if ($d) { $d.Watch.Restart(); $d.Clock.Start() } })
    $f.Add_FormClosing({ param($s, $e) if (-not (Test-RulesCloseAllowed $e.CloseReason)) { $e.Cancel = $true } })
    $f.Add_FormClosed({ Save-RulesWarningChoice })
    return $script:Rules.Dlg
}

function Show-RulesWarning {
    if (-not (Test-RulesWarningWanted)) { return }
    $script:Rules.Shown = $true
    $d = New-RulesWarningDialog
    try { [void]$d.Form.ShowOver($script:Form) }
    finally { $d.Clock.Stop(); $d.Clock.Dispose(); $d.Form.Dispose(); $script:Rules.Dlg = $null }
}

# On screen, or coming: the opening animation holds the window see-through for a moment.
function Test-RulesWindowOpen { $f = $script:Form; return [bool]($f -and -not $f.IsDisposed -and $f.Visible -and $f.WindowState -ne 'Minimized') }

# The window may have just become visible: the warning comes once it is really there (after the opening animation).
function Request-RulesWarning {
    if ($script:Rules.Busy -or $script:Rules.Timer -or -not (Test-RulesWindowOpen)) { return }   # Busy: one of the dialogs is up
    if (-not ((Test-RulesWarningWanted) -or (Test-NetAskWanted) -or (Test-WhatsNewWanted))) { return }
    $t = New-Object Windows.Forms.Timer; $t.Interval = 250
    $script:Rules.Timer = $t; $script:Rules.Waited = 0
    $t.Add_Tick({
            $script:Rules.Waited++
            $open = Test-RulesWindowOpen   # hidden again (a start in the tray): the next time it is shown
            if ($open -and $script:Rules.Waited -lt 40 -and ($script:Form.Opacity -lt 1 -or ($script:LateStart -and $script:LateStart.Count))) { return }   # the opening is not over yet
            $script:Rules.Timer.Stop(); $script:Rules.Timer.Dispose(); $script:Rules.Timer = $null
            if ($open) {
                $script:Rules.Busy = $true
                try {
                    try { Show-RulesWarning } catch { Write-Log WARN "Rules warning: $($_.Exception.Message)" }
                    try { Show-NetQuestion } catch { Write-Log WARN "Internet question: $($_.Exception.Message)" }
                    try { Show-WhatsNew } catch { Write-Log WARN "What's new: $($_.Exception.Message)" }
                } finally { $script:Rules.Busy = $false }
            }
        })
    $t.Start()
}

# The real app only (TryhardSwitch.ps1, before the message loop).
function Register-RulesWarning {
    Initialize-WhatsNewSeen
    $script:Form.Add_Shown({ Request-RulesWarning })
    $script:Form.Add_VisibleChanged({ Request-RulesWarning })
    $script:Form.Add_Resize({ Request-RulesWarning })
}

# ---------------- What's new, once after an update (src\data\whatsnew.json) ----------------
# settings.whatsNewSeen = the version whose changes were shown (or that was installed fresh). '' on an installed app means the
# update came from a version that did not record it (0.9.3 and older): shown. Saved when the dialog closes.
function Save-WhatsNewSeen {
    $script:Store.settings | Add-Member -NotePropertyName whatsNewSeen -NotePropertyValue ([string]$script:App.Version) -Force
    Save-Store
}
# A new install (first run not done at start-up) has nothing to catch up on.
function Initialize-WhatsNewSeen { if (-not [bool]$script:Store.settings.firstRunDone -and -not [string]$script:Store.settings.whatsNewSeen) { Save-WhatsNewSeen } }

function Test-WhatsNewWanted {
    if ($script:Rules.NewsShown -or $script:Headless -or -not [bool]$script:Store.settings.firstRunDone) { return $false }
    $now = [string]$script:App.Version; $seen = [string]$script:Store.settings.whatsNewSeen
    if ($seen -and (Compare-AppVersion $now $seen) -ne 1) { return $false }   # already shown (or an older version put back)
    if (-not $script:Rules.News) { $script:Rules.News = Get-WhatsNew }   # read once (this is asked on every resize)
    $w = $script:Rules.News
    return (@($w.Items).Count -gt 0 -and $w.Version -eq $now)   # never the notes of another version
}

# The dialog, not shown: the same parts as the warning above (cut card, page title, slanted primary button).
function New-WhatsNewDialog($News = (Get-WhatsNew)) {
    $P = 30; $w = 540
    $f = New-Object ThemedDialog
    $t = New-Object PageTitle; $t.Text = Tx 'What''s new'; $t.SetBounds(($P - 6), 20, ($w - 2 * $P + 6), 58); $f.Controls.Add($t)
    $v = Add-Text $f (Tx 'Version {0}' $News.Version) $P 84 ($w - 2 * $P) 20 9 'Muted'; $v.BackColor = [Th]::Card
    $y = 118; $items = @()
    foreach ($it in @($News.Items)) {
        $h = Add-Text $f $it.Title $P $y ($w - 2 * $P) 22 10.5 'Text' -Bold; $h.BackColor = [Th]::Card
        $m = Add-DialogText $f $it.Text $P ($y + 24) ($w - 2 * $P) 10
        $items += , @($h, $m)
        $y = $m.Bottom + 12
    }
    $y += 10
    $b = New-Object TButton; $b.Primary = $true; $b.Font = [Th]::H(10.5); $b.Text = Tx 'Close'
    $b.SetBounds(($w - $P - 160), $y, 160, 42); $f.Controls.Add($b)
    $f.ClientSize = New-Object Drawing.Size($w, ($y + 42 + 26))
    $f.Text = $t.Text
    $b.Add_Click({ $d = $script:Rules.NewsDlg; if ($d) { $d.Form.DialogResult = [Windows.Forms.DialogResult]::OK; $d.Form.Close() } })
    $script:Rules.NewsDlg = @{ Form = $f; Title = $t; Items = $items; Button = $b }
    return $script:Rules.NewsDlg
}

function Show-WhatsNew {
    if (-not (Test-WhatsNewWanted)) { return }
    $script:Rules.NewsShown = $true
    $d = New-WhatsNewDialog $script:Rules.News
    try { [void]$d.Form.ShowOver($script:Form); Save-WhatsNewSeen }
    finally { $d.Form.Dispose(); $script:Rules.NewsDlg = $null }
}

# -Shots: the dialog drawn over the app, without showing it.
function Save-RulesShots([string]$Dir) {
    $d = New-RulesWarningDialog
    try {
        foreach ($s in @(@('RulesWarning.png', 800), @('RulesWarningReady.png', 3000))) {
            Update-RulesWarning $s[1]
            Save-DialogShot $d.Form (Join-Path $Dir $s[0])
        }
    } finally { $d.Clock.Dispose(); $d.Form.Dispose(); $script:Rules.Dlg = $null }
    $n = New-WhatsNewDialog
    try { Save-DialogShot $n.Form (Join-Path $Dir 'WhatsNew.png') } finally { $n.Form.Dispose(); $script:Rules.NewsDlg = $null }
}
