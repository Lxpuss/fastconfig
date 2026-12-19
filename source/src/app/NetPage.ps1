# The internet choice on screen (the switch itself: src\core\NetChoice.ps1 and src\native\NetGate.cs): the first-run step of
# a new install, the question asked once to someone who updated (after the warning at launch), the row in Settings.
# "Yes" lets FastConfig connect (by itself only the update check on GitHub; lyrics and ping only when switched on).
# "No" = it never connects. Links the player clicks open in their browser either way.

$script:Net = @{ Asked = $false; Dlg = $null; CheckDue = $false }

# The check held back while the question was open (a new install: after the first run).
function Start-DueUpdateCheck {
    if (-not $script:Net.CheckDue) { return }
    $script:Net.CheckDue = $false
    if (-not $script:Headless -and (Test-Path Function:\Start-UpdateCheck)) { try { [void](Start-UpdateCheck) } catch { Write-Log WARN "Update check: $($_.Exception.Message)" } }
}

function Set-NetChoice([bool]$On) {
    $script:Store.settings.netChoice = $(if ($On) { 'on' } else { 'off' })
    Save-Store
    Sync-NetGate
    if (-not $On) {
        $script:Net.CheckDue = $false
        $s = $script:Upd
        if ($s -and $s.Job) {   # a check or a download on its way is dropped (the download loop also asks the switch)
            try { [void]$s.Job.Ps.BeginStop($null, $null) } catch { }
            $s.Job = $null; $s.Busy = $false; $s.Auto = $false; $s.Status = 'idle'
        }
        if ((Test-Path Function:\Stop-NetDiagUi) -and $script:UI.NetRun) { try { Stop-NetDiagUi } catch { } }
    } else { $script:Net.CheckDue = $true }
    Sync-NetUi
    if (-not ((Test-Path Function:\Test-FirstRunShown) -and (Test-FirstRunShown))) { Start-DueUpdateCheck }
}

# Everything that says "offline" is redrawn.
function Sync-NetUi {
    if (-not $script:UI) { return }
    if (Test-Path Function:\Sync-UpdateUi) { Sync-UpdateUi }
    foreach ($fn in 'Sync-NetSettings', 'Sync-NowPlayingPage', 'Sync-StatsPage', 'Sync-StatsPanels') {
        if (Test-Path "Function:\$fn") { try { & $fn } catch { } }
    }
}

# Body text of a dialog, as high as its words need.
function Add-DialogText($Form, [string]$Text, [int]$X, [int]$Y, [int]$W, [double]$Size = 10.5) {
    $l = Add-Text $Form $Text $X $Y $W 20 $Size 'Muted'
    $l.BackColor = [Th]::Card; $l.ForeColor = [ThemedDialog]::BodyColor
    $bmp = New-Object Drawing.Bitmap 1, 1; $g = [Drawing.Graphics]::FromImage($bmp)
    try { $l.Height = [int][Math]::Ceiling($g.MeasureString($Text, $l.Font, $W - 8).Height) + 8 } finally { $g.Dispose(); $bmp.Dispose() }
    return $l
}

# The two answers, as the first run's selection tiles. Returns @{ yes; no }.
function Add-NetTiles($Parent, [int]$X, [int]$Y, [int]$W) {
    $yes = New-Object OnbTile; $yes.Title = Tx 'Yes'
    $yes.Sub = Tx 'FastConfig needs the internet. By itself it only checks GitHub for a new version and downloads it. Lyrics and ping, if you turn them on, use it too.'
    $no = New-Object OnbTile; $no.Title = Tx 'No'
    $no.Sub = Tx 'FastConfig never connects to the internet: no updates, lyrics or ping. Links you click still open in your browser.'
    $yes.SetBounds($X, $Y, $W, 96); $no.SetBounds($X, ($Y + 108), $W, 96)
    foreach ($t in $yes, $no) { $t.AccessibleName = $t.Title; $t.AccessibleDescription = $t.Sub; $Parent.Controls.Add($t) }
    return @{ yes = $yes; no = $no }
}

# ---------- someone who updated: asked once per start until answered; nothing changes until then ----------
function Test-NetAskWanted {
    return (-not $script:Net.Asked -and -not $script:Headless -and (Get-NetChoice) -eq '' -and [bool]$script:Store.settings.firstRunDone)
}

function Select-NetAnswer([string]$Id) {
    $d = $script:Net.Dlg; if (-not $d) { return }
    $d.Answer = $Id
    $d.Tiles.yes.Selected = ($Id -eq 'yes'); $d.Tiles.no.Selected = ($Id -eq 'no')
    $d.Ok.Enabled = $true
}

# The dialog, not shown (-Shots and the tests look at it without showing it).
function New-NetQuestionDialog {
    $P = 30; $w = 540
    $f = New-Object ThemedDialog
    $t = New-Object PageTitle; $t.Text = Tx 'Automatic updates?'; $t.SetBounds(($P - 6), 20, ($w - 2 * $P + 6), 58); $f.Controls.Add($t)
    $m = Add-DialogText $f (Tx 'You choose. You can change this later in Settings.') $P 92 ($w - 2 * $P) 11
    $tiles = Add-NetTiles $f $P ($m.Bottom + 14) ($w - 2 * $P)
    $y = $tiles.no.Bottom + 24
    $later = New-Object TButton; $later.Flat = $true; $later.Text = Tx 'Later'; $later.SetBounds($P, ($y + 3), 120, 36); $f.Controls.Add($later)
    $ok = New-Object TButton; $ok.Primary = $true; $ok.Font = [Th]::H(10.5); $ok.Text = Tx 'Confirm'; $ok.Enabled = $false
    $ok.SetBounds(($w - $P - 160), $y, 160, 42); $f.Controls.Add($ok)
    $f.ClientSize = New-Object Drawing.Size($w, ($y + 42 + 26))
    $f.Text = $t.Text
    $script:Net.Dlg = @{ Form = $f; Title = $t; Tiles = $tiles; Ok = $ok; Later = $later; Answer = '' }
    $tiles.yes.Add_Click({ Select-NetAnswer 'yes' })
    $tiles.no.Add_Click({ Select-NetAnswer 'no' })
    $later.Add_Click({ $d = $script:Net.Dlg; if ($d) { $d.Answer = ''; $d.Form.DialogResult = [Windows.Forms.DialogResult]::Cancel; $d.Form.Close() } })
    $ok.Add_Click({ $d = $script:Net.Dlg; if ($d -and $d.Answer) { $d.Form.DialogResult = [Windows.Forms.DialogResult]::OK; $d.Form.Close() } })
    return $script:Net.Dlg
}

function Show-NetQuestion {
    if (-not (Test-NetAskWanted)) { return }
    $script:Net.Asked = $true
    $d = New-NetQuestionDialog
    try {
        $r = $d.Form.ShowOver($script:Form)
        if ($r -eq [Windows.Forms.DialogResult]::OK -and $d.Answer) { Set-NetChoice ($d.Answer -eq 'yes') }
    } finally { $d.Form.Dispose(); $script:Net.Dlg = $null }
}

# ---------- a new install: a step of the first run, before anything else (not numbered, like the language) ----------
# Not in tests or -Shots ($script:Headless); $script:FrNetStepForce = $true / $false overrides (tests).
function Test-FirstRunNetStep {
    if ($null -ne $script:FrNetStepForce) { return [bool]$script:FrNetStepForce }
    if ($script:FrReplay -or $script:FrEdit) { return $false }
    return (-not $script:Headless -and (Get-NetChoice) -eq '')
}
# The first screen after the language: the internet question while it is open, else the colours.
function Start-FirstRunQuestions { if (Test-FirstRunNetStep) { Set-FirstRunNetStep } else { Set-FirstRunStep 'games' } }

function Set-FirstRunNetStep {
    $u = $script:UI; if (-not (Test-FirstRunShown)) { return }
    $script:FrStep = 'net'; $script:FrNetAnswer = ''; Clear-FirstRunQuestion
    $u.FrBack.Visible = $false; $u.FrSkip.Visible = $false
    $u.FrGo.Text = Tx 'Next'; $u.FrGo.Enabled = $false; $u.FrGo.Invalidate()
    $u.FrBand.Link = ''   # no way past this one without an answer
    $u.FrBand.Set('', (Tx 'Automatic updates?'), (Tx 'You choose. You can change this later in Settings.'))
    $pn = $u.FrPanel
    $q = New-Object Windows.Forms.Panel; $q.BackColor = [Th]::Bg; $q.SetBounds(310, 0, $pn.Width - 310, 576); $pn.Controls.Add($q); $q.SendToBack(); $u.FrQ = $q
    $u.FrNetTiles = Add-NetTiles $q 40 192 650
    $u.FrNetTiles.yes.Add_Click({ Select-FirstRunNet 'yes' })
    $u.FrNetTiles.no.Add_Click({ Select-FirstRunNet 'no' })
}
function Select-FirstRunNet([string]$Id) {
    $u = $script:UI; if (-not (Test-FirstRunShown) -or $script:FrStep -ne 'net') { return }
    $script:FrNetAnswer = $Id
    $u.FrNetTiles.yes.Selected = ($Id -eq 'yes'); $u.FrNetTiles.no.Selected = ($Id -eq 'no')
    $u.FrGo.Enabled = $true; $u.FrGo.Invalidate()
}
function Complete-FirstRunNet {
    if ($script:FrStep -ne 'net' -or -not $script:FrNetAnswer) { return }
    Set-NetChoice ($script:FrNetAnswer -eq 'yes')
    $u = $script:UI; $u.FrNetTiles = $null
    $u.FrBand.Link = Tx 'Skip setup'
    Set-FirstRunStep 'games'
}

# ---------- Settings ----------
function Add-NetCard($Pg) {
    $u = $script:UI
    $c = Add-Card $Pg '' 40 0 760 104; [void]$u.SCards.Add($c)
    [void](Add-Caption $c (Tx 'Internet') 22 14 200)
    $u.SNet = Add-Switch $c (Tx 'Let FastConfig use the internet') 17 42 500
    $u.SNetNote = Add-Text $c '' 22 74 716 22 9 'Muted'
    $u.SNet.Add_CheckedChanged({ if (-not $script:Loading) { Set-NetChoice ([bool]$this.Checked) } })
    Sync-NetSettings
}
function Sync-NetSettings {
    $u = $script:UI; if (-not $u -or -not $u.SNet -or $u.SNet.IsDisposed) { return }
    $on = Test-NetAllowed
    $was = $script:Loading; $script:Loading = $true
    try { $u.SNet.Checked = $on } finally { $script:Loading = $was }
    $u.SNetNote.Text = $(if ($on) { Tx 'On: it checks GitHub for new versions. Lyrics and ping use it only if you turn them on.' } else { Tx 'Off: FastConfig never connects to the internet.' })
}

# ---------- -Shots ----------
# A dialog as the player sees it: the app window dimmed, the cut card in the middle (never shown: drawn to a picture).
function Save-DialogShot($Dialog, [string]$Path) {
    foreach ($c in @($Dialog.Controls)) { [void]$c.Handle }
    $db = New-Object Drawing.Bitmap $Dialog.Width, $Dialog.Height
    $Dialog.DrawToBitmap($db, (New-Object Drawing.Rectangle 0, 0, $Dialog.Width, $Dialog.Height))
    foreach ($c in @($Dialog.Controls)) { $c.DrawToBitmap($db, $c.Bounds) }   # a form never shown draws no children by itself
    $f = $script:Form
    $W = if ($f) { $f.Width } else { $Dialog.Width + 80 }; $H = if ($f) { $f.Height } else { $Dialog.Height + 80 }
    $bmp = New-Object Drawing.Bitmap $W, $H
    if ($f) {
        [Windows.Forms.Application]::DoEvents()
        $f.DrawToBitmap($bmp, (New-Object Drawing.Rectangle 0, 0, $W, $H))
        if ($script:Side) { $s = $script:Side; $s.DrawToBitmap($bmp, (New-Object Drawing.Rectangle $s.Left, $s.Top, $s.Width, $s.Height)) }
    }
    $g = [Drawing.Graphics]::FromImage($bmp); [Th]::Hq($g)
    if (-not $f) { $g.Clear([Th]::Bg) }
    $dim = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(102, 0, 0, 0)); $g.FillRectangle($dim, 0, 0, $W, $H); $dim.Dispose()
    $x = [int](($W - $Dialog.Width) / 2); $y = [int](($H - $Dialog.Height) / 2)
    $cut = [Th]::Cut((New-Object Drawing.RectangleF $x, $y, $Dialog.Width, $Dialog.Height), [ThemedDialog]::Corner)
    $g.SetClip($cut); $g.DrawImageUnscaled($db, $x, $y); $g.ResetClip(); $cut.Dispose(); $g.Dispose(); $db.Dispose()
    $bmp.Save($Path, [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
}

function Save-NetShots([string]$Dir) {
    if ((Test-Path Function:\Show-Page)) { Show-Page 'Home' }
    $d = New-NetQuestionDialog
    try {
        Save-DialogShot $d.Form (Join-Path $Dir 'NetQuestion.png')
        Select-NetAnswer 'no'; $d.Tiles.yes.Refresh()
        Save-DialogShot $d.Form (Join-Path $Dir 'NetQuestion-no.png')
    } finally { $d.Form.Dispose(); $script:Net.Dlg = $null }
    $was = $script:FrNetStepForce; $script:FrNetStepForce = $true
    try {
        Show-FirstRun
        Set-FirstRunNetStep
        Save-FormShot $Dir 'FirstRun-net'
        Select-FirstRunNet 'yes'
        Save-FormShot $Dir 'FirstRun-net-yes'
        Close-FirstRun
    } finally { $script:FrNetStepForce = $was }
    Show-Page 'Settings'
    $u = $script:UI
    if ($u.SPage -and $u.SNet) {
        foreach ($i in 1..10) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 30 }
        $u.SPage.AutoScrollPosition = New-Object Drawing.Point(0, [Math]::Max(0, $u.SNet.Parent.Top - $u.SPage.AutoScrollPosition.Y - 260))
    }
    Save-FormShot $Dir 'Settings-internet'
}
