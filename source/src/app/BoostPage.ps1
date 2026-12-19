# PC boost panel (UI only): one list of what FastConfig changes while you play, undone afterwards. Logic and the list of
# tweaks: src\core\Boost.ps1 (Windows tweaks), src\core\Performance.ps1 (Do not disturb, power plan, CPU priority),
# src\core\Optimize.ps1 (DNS, apps to close). Panel pieces: src\app\OptimizePage.ps1 (DNS row, apps to close).
#
#   Build-PcBoostPanel $parent [-Left 40] [-Top 0] the whole list in a scrolling panel that fills $parent (Dock Fill).
#                                               Hosted by the Presets page "PC boost" tab; works standalone too.
#
# One trigger for everything: while a preset is active or the game is open. Whether a preset includes PC boost is the
# "PC boost" switch on Home (mBoost); the list itself is global. Event handlers are not closures: they read $this.Tag.

$script:BoostAmber = [Drawing.Color]::FromArgb(255, 184, 77)

# What the page says when Windows already has that value (shown right of the switch; nothing otherwise).
$script:BoostAlreadyText = @{ pointer = 'Already off'; gameMode = 'Already on'; capture = 'Already off' }   # i18n: keys

function Build-PcBoostPanel($Parent, [int]$Left = 40, [int]$Top = 0) {   # not $X / $Y: PowerShell names are case-blind and the rows use $y
    $u = $script:UI
    # One live panel at a time (the state lives in $script:UI.Boost*): a second build (Presets tab and a standalone host)
    # replaces the first instead of leaving a stale copy whose switches nobody updates. Controls carry no Name, so nothing clashes.
    if ($u.BoostScroll -and -not $u.BoostScroll.IsDisposed) { try { if ($u.BoostScroll.Parent) { $u.BoostScroll.Parent.Controls.Remove($u.BoostScroll) }; $u.BoostScroll.Dispose() } catch { } }
    $u.BoostSw = @{}; $u.BoostNote = @{}; $u.BoostChip = @{}
    $sc = New-Object Windows.Forms.Panel
    $sc.Dock = 'Fill'; $sc.AutoScroll = $true; $sc.BackColor = $Parent.BackColor
    $Parent.Controls.Add($sc)
    if ('DarkScroll' -as [type]) { [DarkScroll]::Apply($sc) }
    $u.BoostScroll = $sc

    # --- left card: the game itself (focus, CPU, input)
    $a = Add-Card $sc '' $Left ($Top + 108) 372 336
    [void](Add-Caption $a (Tx 'Game focus') 22 20 300)
    $y = 46
    $u.PfDnd = Add-Switch $a (Tx 'Do not disturb') 17 $y 340; $y += 40
    $u.PfPower = Add-Switch $a (Tx 'High performance power plan') 17 $y 340; $y += 40
    $u.PfPriority = Add-Switch $a (Tx 'High CPU priority for the game') 17 $y 340; $y += 40
    foreach ($k in 'cpuMin', 'cores', 'pointer', 'usb') { Add-BoostRow $a $k 17 $y; $y += 40 }

    # --- right card: Windows, then DNS
    $b = Add-Card $sc '' ($Left + 388) ($Top + 108) 372 336
    [void](Add-Caption $b 'Windows' 22 20 300)
    $y = 46
    foreach ($k in 'gameMode', 'capture', 'updates', 'index') { Add-BoostRow $b $k 17 $y; $y += 40 }
    [void](Add-Divider $b 22 214 328)
    [void](Add-Caption $b 'DNS' 22 228 60)
    $chip = New-Object TagChip; $chip.Text = (Tx 'Admin'); $chip.SetBounds(60, 229, $chip.PreferredW, 18); $b.Controls.Add($chip); $u.BoostDnsChip = $chip
    Build-OptDnsRow $b 22 254

    # --- first on the page: the one-click choice (Recommended / Undo all, admin) and the one trigger
    $f = Add-Card $sc '' $Left $Top 760 92
    [void](Add-Caption $f (Tx 'While you play') 22 14 300)
    $u.BoostState = Add-Text $f '' 22 36 316 20 9.5 'Text'
    [void](Add-Text $f (Tx 'Active preset or game open, then undone.') 22 58 316 18 8.5 'Muted')
    $u.BoostRec = Add-PrimaryBtn $f (Tx 'Recommended') 346 28 130
    $u.BoostRec.Add_Click({ Invoke-BoostRecommendedUi })
    $u.BoostUndo = Add-Btn $f (Tx 'Undo all') 486 28 96 36
    $u.BoostUndo.Add_Click({ Invoke-BoostUndoUi })
    $u.BoostAdmin = Add-Btn $f (Tx 'Restart as admin') 592 28 146 36
    $u.BoostAdmin.Add_Click({ Invoke-BoostAdminUi })

    # --- apps to close while playing: under a fold (remembered, settings.uiOpen 'boost')
    $before = @($sc.Controls | ForEach-Object { $_ })
    Build-OptAppsPanel $sc $Left ($Top + 504)
    if ($script:FortnitePart) { Build-BoostLaunchHelper $sc $Left ($Top + 810) }
    $u.BoostMoreCtls = @($sc.Controls | Where-Object { $before -notcontains $_ })
    $u.BoostMoreBtn = Add-FoldHeader $sc 'boost' (Tx 'More options') $Left ($Top + 460) 150 { param($Open) Set-BoostMore $Open }
    $nt = Add-Text $sc $(if ($script:FortnitePart) { Tx 'Apps to close while you play, and a Fortnite launch option.' } else { Tx 'Apps to close while you play.' }) ($Left + 162) ($Top + 460) 590 36 9 'Muted'; $nt.TextAlign = 'MiddleLeft'
    Set-BoostMore (Get-UiFold 'boost')

    $afterSession = {
        if (Test-PerfSessionActive) {
            $r = Sync-PerfSession
            if ($r.Messages.Count) { Show-Toast ($r.Messages -join (' ' + [char]0x00B7 + ' ')) $(if ($r.Ok) { 1 } else { 2 }) }
        }
    }
    Bind-Setting $u.PfDnd 'perfDnd' $afterSession
    Bind-Setting $u.PfPower 'perfPower' $afterSession
    Bind-Setting $u.PfPriority 'perfPriority' $afterSession
    $was = $script:Loading; $script:Loading = $true
    try { $o = Get-PerfOptions; $u.PfDnd.Checked = [bool]$o.Dnd; $u.PfPower.Checked = [bool]$o.Power; $u.PfPriority.Checked = [bool]$o.Priority } finally { $script:Loading = $was }
    Sync-BoostUi
    return $sc
}

# Fortnite launch option helper (inside "More options"). Only -NOSPLASH (docs\LAUNCH-OPTIONS-091.md): FastConfig never edits
# Epic's files, it only puts the text on the clipboard. No FPS claim.
$script:FortniteLaunchOption = '-NOSPLASH'
$script:LaunchOptionSetClip = { param($Text) [Windows.Forms.Clipboard]::SetText($Text) }   # replaceable by tests
function Copy-FortniteLaunchOption {
    try { & $script:LaunchOptionSetClip $script:FortniteLaunchOption; Show-Toast (Tx 'Copied') 1; return $true }
    catch { Show-Toast (Tx 'Could not copy') 2; return $false }
}
function Build-BoostLaunchHelper($Parent, [int]$X, [int]$Y) {
    $u = $script:UI
    $c = Add-Card $Parent '' $X $Y 760 128
    [void](Add-Caption $c (Tx 'Fortnite launch option') 22 16 300)
    $u.LaunchOptText = Add-Text $c $script:FortniteLaunchOption 22 44 130 24 11 'Text' -Bold
    $u.LaunchOptCopy = Add-Btn $c (Tx 'Copy') 160 38 90 34
    $u.LaunchOptCopy.Add_Click({ [void](Copy-FortniteLaunchOption) })
    [void](Add-Text $c (Tx 'Skips the intro splash screen when Fortnite starts.') 270 44 470 24 9.5 'Text')
    [void](Add-Text $c (Tx 'Paste it in the Epic launcher: Fortnite > Launch options.') 22 80 716 18 8.5 'Muted')
    [void](Add-Text $c (Tx 'Tick the command line box there, paste, then start the game.') 22 100 716 18 8.5 'Muted')
}

# The fold under the boost list: closed = one row, open = the close-apps cards.
function Set-BoostMore([bool]$Open) {
    $u = $script:UI
    foreach ($c in @($u.BoostMoreCtls)) { if ($c -and -not $c.IsDisposed) { $c.Visible = $Open } }
    if ($u.BoostMoreBtn -and -not $u.BoostMoreBtn.IsDisposed) { Set-FoldHeader $u.BoostMoreBtn $Open }
}

# One tweak: switch, state text on the right, an Admin chip when it needs administrator rights.
function Add-BoostRow($Card, [string]$Key, [int]$X, [int]$Y) {
    $u = $script:UI
    $t = $script:BoostTweaks[$Key]
    $sw = Add-Switch $Card (Tx $t.Label) $X $Y 340; $sw.Tag = $Key
    $sw.Add_CheckedChanged({ if (-not $script:Loading) { Set-BoostSwitch $this.Tag ([bool]$this.Checked) } })
    $u.BoostSw[$Key] = $sw
    $nx = if ($t.Admin) { $X + 292 } else { $X + 257 }   # admin rows: the note keeps clear of the chip
    $n = Add-Text $Card '' $nx ($Y + 4) ($X + 335 - $nx) 20 8.5 'Muted'; $n.TextAlign = 'MiddleRight'
    $u.BoostNote[$Key] = $n
    if ($t.Admin) {
        $chip = New-Object TagChip; $chip.Text = (Tx 'Admin')
        $lw = [Windows.Forms.TextRenderer]::MeasureText((Tx $t.Label), $sw.Font).Width
        $sw.Width = 58 + $lw + 6   # the switch stops before the chip (a wide switch paints over it)
        $chip.SetBounds($X + 58 + $lw + 12, $Y + 5, $chip.PreferredW, 18); $Card.Controls.Add($chip); $chip.BringToFront()
        $u.BoostChip[$Key] = $chip
    }
}

function Set-BoostSwitch([string]$Key, [bool]$On) {
    Set-BoostSetting $Key $On; Save-Store
    $r = Update-BoostNow
    if ($r.Messages.Count -and ($r.Changed -or -not $r.Ok)) { Show-Toast ($r.Messages -join (' ' + [char]0x00B7 + ' ')) $(if ($r.Ok) { 1 } else { 2 }) }
    Sync-BoostUi
}

function Invoke-BoostRecommendedUi {
    $r = Invoke-BoostRecommended
    $names = @($script:BoostTweaks.Keys | Where-Object { $script:BoostTweaks[$_].Rec } | ForEach-Object { Tx $script:BoostTweaks[$_].Label })
    $txt = if ($r.Changed -or -not $r.Ok) { $r.Messages -join (' ' + [char]0x00B7 + ' ') } else { Tx 'On: {0}.' ($names -join ', ') }
    Show-Toast $txt $(if ($r.Ok) { 1 } else { 2 })
    Sync-BoostUi
}

function Invoke-BoostUndoUi {
    $r = Invoke-BoostUndoAll
    Show-Toast $(if ($r.Messages.Count) { $r.Messages -join (' ' + [char]0x00B7 + ' ') } else { Tx 'All boost switches off. Nothing was changed.' }) $(if ($r.Ok) { 1 } else { 2 })
    Sync-BoostUi
}

# Confirm box, replaceable by the click harness (a modal dialog would block it).
$script:BoostConfirm = { param($Title, $Msg, $Yes) [Dlg2]::Confirm($script:Form, $Title, $Msg, $Yes, $false) }

function Invoke-BoostAdminUi {
    if (-not (& $script:BoostConfirm (Tx 'Restart as administrator?') (Tx "FastConfig closes and opens again with admin rights. Windows asks for permission once.`nYour game, presets and settings are not touched.") (Tx 'Restart'))) { return }
    $r = Start-BoostAdminRestart
    if (-not $r.Ok) { Show-Toast $r.Message $(if ($r.Cancelled) { 0 } else { 2 }); return }
    Invoke-UiQuit $true
}

# What Windows has now, for the "already" notes (read only, cheap).
function Get-BoostAlready([string]$Key) {
    switch ($Key) {
        'gameMode' { $v = $(try { & $script:BoostIO.RegRead $script:BoostBarKey 'AutoGameModeEnabled' } catch { $null }); return ($null -eq $v -or [string]$v -eq '1') }
        'capture' { $v = $(try { & $script:BoostIO.RegRead $script:BoostDvrKey 'HistoricalCaptureEnabled' } catch { $null }); return ([string]$v -ne '1') }
        'pointer' { $m = Get-BoostMouse; return [bool]($m -and $m[2] -eq 0) }
    }
    return $false
}

function Sync-BoostUi {
    $u = $script:UI
    if (-not $u.BoostSw -or -not $u.BoostState -or $u.BoostState.IsDisposed) { return }
    $was = $script:Loading; $script:Loading = $true
    try {
        $rows = @(Get-BoostRows)
        foreach ($r in $rows) {
            $sw = $u.BoostSw[$r.Key]
            $sw.Checked = $r.On
            $sw.Enabled = -not $r.Locked
            $u.BoostNote[$r.Key].Text = if ($r.Locked) { '' } elseif ($r.Active) { Tx 'On now' } elseif ($script:BoostAlreadyText.ContainsKey($r.Key) -and (Get-BoostAlready $r.Key)) { Tx $script:BoostAlreadyText[$r.Key] } else { '' }
        }
        $o = Get-PerfOptions
        foreach ($p in @(@('PfDnd', 'Dnd'), @('PfPower', 'Power'), @('PfPriority', 'Priority'))) { if ($u[$p[0]] -and -not $u[$p[0]].IsDisposed) { $u[$p[0]].Checked = [bool]$o.($p[1]) } }   # i18n-ok
        $on = @($rows | Where-Object { $_.On -and -not $_.Locked }).Count + @($o.Dnd, $o.Power, $o.Priority | Where-Object { $_ }).Count
        $act = @($rows | Where-Object { $_.Active }).Count
        $u.BoostState.Text = if ($on -eq 0) { Tx 'Nothing on.' }
            elseif ($act -gt 0) { Tx '{0} on  {1}  {2} changed now' $on ([char]0x00B7) $act }
            elseif ($script:BoostHold) { Tx '{0} on  {1}  paused until the game closes' $on ([char]0x00B7) }
            else { Tx '{0} on  {1}  waiting for {2}' $on ([char]0x00B7) ((Get-PerfTarget).Name) }
        $u.BoostUndo.Enabled = ($on -gt 0 -or $act -gt 0)
        # primary only while nothing is on: afterwards it is just one of three buttons
        if ($u.BoostRec.Primary -ne ($on -eq 0)) { $u.BoostRec.Primary = ($on -eq 0); $u.BoostRec.Invalidate() }
        $admin = Test-BoostAdmin
        foreach ($k in @($u.BoostChip.Keys)) { $u.BoostChip[$k].Visible = $true }
        if ($u.BoostAdmin) { $u.BoostAdmin.Visible = -not $admin }
    } finally { $script:Loading = $was }
    if (Get-Command Sync-OptDnsUi -ErrorAction SilentlyContinue) { Sync-OptDnsUi }
    if (Get-Command Sync-OptAppsUi -ErrorAction SilentlyContinue) { Sync-OptAppsUi }
}
