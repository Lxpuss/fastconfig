# Game safety in the app. The rules and the detection are in src\core\Games.ps1 (Update-SafetyState, Test-SafetyBlocked):
# every window asks before it shows, switches / shortcuts / the quick menu refuse to turn a blocked thing on, and nothing
# of the player's settings is rewritten, so everything is back by itself once the game closes (or after a restart).
# Blocked windows are closed for good, not hidden: some games refuse to start next to another overlay window.
# FastConfig only reads the list of process names. This does not protect anyone from a ban.

$script:SafetyApplied = ''   # what the screen was last arranged for

function Test-SafetyHere([string]$Item) { return [bool]((Test-Path Function:\Test-SafetyBlocked) -and (Test-SafetyBlocked $Item)) }

function Get-SafetySummary {
    if (-not $script:SafetyOn.Count) { return '' }
    $names = @($script:SafetyRunning | Where-Object { (Get-GameSafety $_).Block.Count } | ForEach-Object { Get-SafetyGameName $_ })
    $items = @($script:SafetyEnforceable | Where-Object { $script:SafetyOn.ContainsKey($_) })
    return (Tx 'Game safety: {0} off while {1} runs.' (Get-SafetyItemsText $items) ($names -join ', '))
}

# A switch / shortcut was refused: said in the app, and by Windows when the app is not in front.
function Show-SafetyRefusal([string]$Item) {
    $t = Get-SafetyReason $Item
    if (-not $t) { return }
    Show-Toast $t 2
    if (-not $script:Form -or -not $script:Form.Visible -or -not $script:Form.ContainsFocus) { Show-GameNotice $t }
}
# $true (and the reason shown) when $Item cannot be turned on now.
function Deny-IfBlocked([string]$Item) {
    if (-not (Test-SafetyHere $Item)) { return $false }
    Show-SafetyRefusal $Item
    return $true
}

# Every window of what is blocked now, closed and disposed.
function Close-SafetyWindows {
    $steps = @(
        { if (Test-SafetyHere 'crosshair') {
                $script:CrossPreviewUntil = 0
                Hide-Crosshair
                if ($script:Overlay -and -not $script:Overlay.IsDisposed) { $script:Overlay.Close(); $script:Overlay.Dispose() }
                $script:Overlay = $null; $script:CrossLive = $null; $script:CrossFollow = $null
            } }
        { if ((Test-SafetyHere 'inputOverlay') -and (Test-Path Function:\Update-OverlayWindows)) { Update-OverlayWindows } }
        { if ((Test-SafetyHere 'otherOverlays') -and (Test-Path Function:\Update-DecorWindows)) { Update-DecorWindows } }
        { if ((Test-SafetyHere 'otherOverlays') -and (Test-Path Function:\Update-NowPlaying)) { Update-NowPlaying } }
        { if ((Test-SafetyHere 'otherOverlays') -and $script:PerfOverlay -and -not $script:PerfOverlay.IsDisposed) { $script:StatsEdit = $false; $script:PerfOverlay.Close(); $script:PerfOverlay.Dispose(); $script:PerfOverlay = $null } }
        { if ((Test-SafetyHere 'otherOverlays') -and (Test-Path Function:\Update-SessionOverlay)) { Update-SessionOverlay } }
        { if ((Test-SafetyHere 'otherOverlays') -and (Test-Path Function:\Update-MicOverlay) -and $script:Mic.Started) { Sync-MicOverlay } }
        { if ((Test-SafetyHere 'otherOverlays') -and (Test-Path Function:\Close-OptAlertWindow)) { Close-OptAlertWindow } }
        { if ((Test-SafetyHere 'otherOverlays') -and $script:Osd -and -not $script:Osd.IsDisposed) { $script:Osd.Close(); $script:Osd.Dispose(); $script:Osd = $null } }
        { if ((Test-SafetyHere 'quickMenu') -and (Test-Path Function:\Close-QuickMenu)) { Close-QuickMenu; if ($script:QM.Menu -and -not $script:QM.Menu.IsDisposed) { $script:QM.Menu.Close(); $script:QM.Menu.Dispose() }; $script:QM.Menu = $null } }
        { if ((Test-SafetyHere 'otherOverlays') -and (Test-SafetyHere 'inputOverlay')) {
                # anything left over (a preview, a notice): no overlay window of ours stays
                foreach ($f in @([Windows.Forms.Application]::OpenForms | ForEach-Object { $_ })) {
                    if (-not $f -or $f.IsDisposed -or [object]::ReferenceEquals($f, $script:Form)) { continue }
                    $n = $f.GetType().Name
                    if (($f -is [OverlayForm] -and ((Test-SafetyHere 'crosshair') -or $n -ne 'CrossOverlay')) -or $n -eq 'QuickOsd' -or $n -eq 'AlertOverlay') { $f.Close(); $f.Dispose() }
                }
            } }
    )
    foreach ($s in $steps) { try { & $s } catch { Write-Log WARN "Game safety, closing a window: $($_.Exception.Message)" } }
}

# What is blocked changed: close what must go, bring back what may return, say it once.
function Invoke-SafetyApply {
    $was = $script:SafetyApplied
    $script:SafetyApplied = Get-SafetySignature
    try {
        Close-SafetyWindows
        if ($was) {
            # something may be allowed again: the one reconcile puts the player's own switches back on screen
            Sync-ModuleWindows
            Update-CrossAuto -Force
            if (Test-Path Function:\Update-OverlayWindows) { Update-OverlayWindows }
            if (Test-Path Function:\Update-SessionOverlay) { Update-SessionOverlay }
        } else { Update-CrossAuto }
        $t = Get-SafetySummary
        Write-Log INFO "Game safety: $(if ($t) { $t } else { 'nothing blocked' })"
        if ($t) { Show-Toast $t 0; Show-GameNotice $t }
        elseif ($was) { Show-Toast (Tx 'Game safety: everything is back.') 1 }
        Update-Ui
    } catch { Write-Log ERROR "Game safety: $($_.Exception.ToString())" }
}
function Get-SafetySignature { return (@($script:SafetyOn.Keys | Sort-Object | ForEach-Object { "$_=$($script:SafetyOn[$_])" }) -join ';') }

# The 2 s tick (process names it already has), the setting, and the start of the app.
function Invoke-SafetyTick($Names) {
    try {
        [void](Update-SafetyState $Names)
        if ((Get-SafetySignature) -ne $script:SafetyApplied) { Invoke-SafetyApply }
    } catch { Write-Log WARN "Game safety: $($_.Exception.Message)" }
}

# ---------- what the player reads (Settings, first run) ----------
# Per game: what is switched off while it runs (or why nothing can be), and what only gets a warning.
function Get-SafetyGameLine([string]$Id) {
    $g = Get-GameSafety $Id
    $t = if (-not $g.Block.Count) { Tx 'Turns nothing off.' }
         elseif (Test-SafetyConfirmed $Id) { Tx 'Turns off: {0}' (Get-SafetyItemsText $g.Block) }
         else { Tx 'Can''t detect it yet: turn off {0} yourself before you play.' (Get-SafetyItemsText $g.Block) }
    if ($Id -eq 'thefinals') { $t += ' ' + (Tx 'It may not even start next to an overlay.') }
    return $t
}
# The two words a game gets everywhere: only a game whose process name is confirmed is "checked" (watched while it runs).
function Get-SafetyStatusText([string]$Id) {
    if (Test-SafetyConfirmed $Id) { return (Tx 'Checked while it runs.') }
    return (Tx 'Not checked: use at your own risk.')
}
# The first-run notice and its "Why?" link: the Game safety card in Settings. During the very first setup the link explains
# in a box and the setup goes on (leaving it half way would lose the answers; the Game safety step comes later in it).
$script:SafetyWhyText = 'Some games refuse overlays or a stretched screen, and their anti-cheat can punish them. FastConfig only watches the games marked "Checked": their program name is confirmed, so their risky items switch off while they run. For any other game nothing is watched, so you decide. Nobody can promise a game will not ban you.'   # i18n-ok
function Open-SafetyWhy {
    $first = (Test-Path Function:\Test-FirstRunShown) -and (Test-FirstRunShown)
    if ($first -and -not $script:FrEdit -and -not $script:FrReplay) {
        if (-not $script:Headless) { [void][Dlg2]::Choice($script:Form, (Tx 'Why use at your own risk?'), (Tx $script:SafetyWhyText), [string[]]@((Tx 'OK')), 0, -1) }
        return
    }
    if ($first) { Close-FirstRun }
    Show-Page 'Settings'
    $c = $script:UI.SSafetyCard
    if ($c -and -not $c.IsDisposed -and $script:UI.SPage) { try { $script:UI.SPage.ScrollControlIntoView($c) } catch { } }
}
function Get-SafetyWarnLine([string]$Id) {
    $g = Get-GameSafety $Id
    if (-not $g.Warn.Count) { return '' }
    return (Tx 'Not approved, your call: {0}' (Get-SafetyItemsText $g.Warn))
}

# ---------- Settings > Game safety ----------
# The questions before it is switched off ($true = go on). Asked twice. Tests replace it.
$script:SafetyAsk = {
    param([int]$Step)
    $title = if ($Step -eq 1) { Tx 'Turn Game safety off?' } else { Tx 'Are you sure?' }
    $body = if ($Step -eq 1) { Tx 'Crosshair and overlays will stay on screen while your games run.' } else { Tx 'Some games forbid them. You alone decide, and you carry the risk.' }
    return ([Dlg2]::Choice($script:Form, $title, $body, [string[]]@((Tx 'Keep it on'), (Tx 'Turn it off')), 0, -1) -eq 1)
}
function Set-GameSafety([bool]$On) {
    $s = $script:Store.settings
    if (-not $On -and [bool]$s.gameSafety) { if (-not (& $script:SafetyAsk 1) -or -not (& $script:SafetyAsk 2)) { Sync-SafetyCard; return $false } }
    $s.gameSafety = $On; Save-Store
    if (-not $script:Headless) { Invoke-SafetyTick (Get-RunningProcessNames) }
    Sync-SafetyCard
    return $true
}
function Add-SafetyCard($Page) {
    $u = $script:UI
    $c = Add-Card $Page '' 40 620 760 140; [void]$u.SCards.Add($c); $u.SSafetyCard = $c
    [void](Add-Caption $c (Tx 'Game safety') 22 14 200)
    $u.SSafety = Add-Switch $c (Tx 'Turn things off while a game runs') 17 38 420
    $u.SSafety.Add_CheckedChanged({ if (-not $script:Loading) { [void](Set-GameSafety ([bool]$this.Checked)) } })
    [void](Add-Text $c (Tx 'FastConfig only checks which game is running. This is not a guarantee against a ban.') 22 70 716 20 9 'Muted')
    $u.SSafetyRows = New-Object Collections.ArrayList
    $u.SSafetySig = ''
    Sync-SafetyCard
}
function Sync-SafetyCard {
    $u = $script:UI; $c = $u.SSafetyCard
    if (-not $c -or $c.IsDisposed) { return }
    $was = $script:Loading; $script:Loading = $true
    try { $u.SSafety.Checked = [bool]$script:Store.settings.gameSafety } finally { $script:Loading = $was }
    $ids = @(Get-SelectedGameIds)
    $sig = $ids -join ','
    if ($sig -eq $u.SSafetySig) { return }
    $u.SSafetySig = $sig
    foreach ($x in @($u.SSafetyRows)) { $c.Controls.Remove($x); $x.Dispose() }
    $u.SSafetyRows.Clear()
    $y = 100
    foreach ($id in $ids) {
        $info = Get-GameInfo $id; if (-not $info) { continue }
        $n = Add-Text $c ([string]$info.Name) 22 $y 160 20 10 'Text'; $n.AutoEllipsis = $true
        $a = Add-Text $c (Get-SafetyGameLine $id) 190 $y 548 36 9 'Text'
        $w = Add-Text $c (Get-SafetyWarnLine $id) 190 ($y + 36) 548 36 9 'Muted'
        foreach ($x in $n, $a, $w) { [void]$u.SSafetyRows.Add($x) }
        $y += 80
    }
    $c.Height = $y + 6
    if (Test-Path Function:\Update-SettingsLayout) { Update-SettingsLayout }
}
