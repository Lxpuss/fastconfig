# App actions: enable / disable / reset, in-game crosshair, hotkey, Fortnite detection.
# Tout l'etat de la fenetre vit dans $script:UI (controles) et $script:Cur (profil en cours d'edition).

$script:Busy = $false
# A click queued while Activate / Back to normal ran (the window thread was busy) must not undo it right away.
$script:ToggleDoneAt = $null
$script:ToggleGuardMs = 1500
function Test-ToggleTooSoon { return ($null -ne $script:ToggleDoneAt -and [Math]::Abs([Environment]::TickCount - $script:ToggleDoneAt) -lt $script:ToggleGuardMs) }
function Set-ToggleDone { if (-not $script:Headless) { $script:ToggleDoneAt = [Environment]::TickCount } }
$script:CDoc = $null
$script:Overlay = $null
$script:PadX = 0.0; $script:PadY = 0.0
$script:AutoActive = $false
$script:FnWas = $false
$script:GameWas = $null        # game (exe) seen at the last tick; $null until the first tick
$script:StartupToast = $null   # message shown once the window is up (crash recovery)

$script:UiPump = { if (-not $script:Headless) { [Windows.Forms.Application]::DoEvents() } }   # Invoke-UiPump (src\core\Paths.ps1)
function Show-Toast([string]$Text, [int]$Kind = 0) { if ($script:UI.Toast) { $script:UI.Toast.Notify($Text, $Kind) } }

# ---------- Shown names (identity strings stay English; translated only where drawn) ----------
# Shipped preset names while not renamed; any other name is the player's own.
function Get-PresetLabel([string]$Name) {
    if (@('Performance', 'Balanced') -ccontains $Name) { return (Tx $Name -C name) }   # i18n-ok
    return $Name
}
$script:PresetNameKeys = @('Performance', 'Balanced')   # i18n: keys#name
function Get-QualityName([int]$Gq) { return [string]$script:QualityNames[[Math]::Max(0, [Math]::Min(3, $Gq))] }
$script:QualityNameKeys = @('Low', 'Medium', 'High', 'Epic')   # i18n: keys#quality
# "Low graphics" as one phrase (the adjective agrees in French).
function Get-QualityGraphicsText([int]$Gq) {
    switch ([Math]::Max(0, [Math]::Min(3, $Gq))) {
        0 { return (Tx 'Low graphics') }
        1 { return (Tx 'Medium graphics') }
        2 { return (Tx 'High graphics') }
        default { return (Tx 'Epic graphics') }
    }
}

# "Only while playing" (crosshair, input overlays, Decor, session): ONE rule for every picked game, not Fortnite only.
# Test-GamePlaying = a picked game is running (refreshed by the 2 s tick: Fortnite, or the .exe Find-RunningGame saw);
# Test-Playing = that, or Active (exposed for every module's "Only while playing").
function Test-GamePlaying { return [bool]($script:FnWas -or -not [string]::IsNullOrEmpty([string]$script:GameWas)) }
function Test-Playing { return [bool]((Test-GamePlaying) -or ($script:Store -and $script:Store.state.active)) }
function Get-PlayingGameName {
    if ($script:FnWas) { return 'Fortnite' }
    $g = ([string]$script:GameWas -replace '(?i)\.exe$', '')
    if ($g) { return $g }
    return (Tx 'The game')
}

# ---------- Crosshair ----------
# The overlay draws $script:CDoc (built from $script:Cur.cross) with the same renderer as the studio.
function Sync-CrossStyle {
    # a weapon key may show another of My crosshairs for now (Keys tab, Use-CrossSlot); the saved crosshair stays
    $script:CDoc = ConvertTo-CrossDoc $(if ($script:CrossSlotCross) { $script:CrossSlotCross } else { $script:Cur.cross })
    if (Test-Path Function:\Set-CrossPadOnDoc) { try { Set-CrossPadOnDoc $script:CDoc } catch { Write-Log ERROR "Follow Fortnite: $($_.Exception.Message)" } }   # Fortnite's tweak zone when followed
    if ($script:Overlay -and -not $script:Overlay.IsDisposed) {
        # CrossLive (src\ui\CrossLive.cs) draws it with its reaction / GIF frames and runs only while something moves
        if ($script:CrossLive) { $script:CrossLive.SetDoc($script:CDoc) }
        else { $script:Overlay.Doc = $script:CDoc; if ($script:Overlay.Visible) { $script:Overlay.Render() } }
        # stick follow (CrossFollow): starts / stops with the follow switch, the overlay keeps its current offset
        if ($script:CrossFollow -and $script:CrossFollow.Overlay -eq $script:Overlay) { $script:CrossFollow.SetDoc($script:CDoc) }
    }
}

# The game's process names for "Centre on: Game window": Fortnite, plus the game FastConfig saw running last.
function Get-CrossGameProcs {
    $n = @([string]$script:App.FortniteProc)
    foreach ($g in @($script:GameWas, $script:LastGameExe)) { if ($g) { $n += ([string]$g -replace '(?i)\.exe$', '') } }
    return [string[]]@($n | Where-Object { $_ } | Select-Object -Unique)
}
# Centre on / nudge (settings crossCentreOn, crossNudgeX / Y) given to the overlay.
function Set-CrossOverlayPlace {
    $o = $script:Overlay
    if (-not $o -or $o.IsDisposed) { return }
    $s = $script:Store.settings
    $o.CentreMode = if ($s.PSObject.Properties['crossCentreOn'] -and [string]$s.crossCentreOn -eq 'screen') { 1 } else { 0 }
    $o.NudgeX = if ($s.PSObject.Properties['crossNudgeX']) { Limit-Int $s.crossNudgeX -50 50 0 } else { 0 }
    $o.NudgeY = if ($s.PSObject.Properties['crossNudgeY']) { Limit-Int $s.crossNudgeY -50 50 0 } else { 0 }
    $o.GameProcs = Get-CrossGameProcs
    if ($o.Visible) { $o.Render() }
}

function Show-Crosshair {
    if (-not (Test-Feature 'crosshair')) { return }   # hidden in the v1 product: never drawn
    if ($script:Headless) { return }                  # -Shots / tests: never put an overlay on the real screen
    $v = Get-CrossWanted                              # switch on (always, or only while playing), or a preview
    if (-not $v.Show) { Update-CrossStatus $v; return }
    try {
        Sync-CrossStyle
        if (-not $script:Overlay -or $script:Overlay.IsDisposed) { $script:Overlay = New-Object CrossOverlay }
        $script:Overlay.Doc = $script:CDoc
        $script:Overlay.OffX = 0; $script:Overlay.OffY = 0; $script:PadX = 0.0; $script:PadY = 0.0
        $script:Overlay.MatchRing = [bool]$script:CrossMatchUntil
        Set-CrossOverlayPlace
        if (-not $script:Overlay.Visible) { $script:Overlay.Show() }
        if (-not $script:CrossLive -or $script:CrossLive.Overlay -ne $script:Overlay) { $script:CrossLive = New-Object CrossLive($script:Overlay) }
        $script:CrossLive.SetDoc($script:CDoc); $script:CrossLive.Wake()
        # stick follow: its own C# timer (src\ui\CrossLive.cs CrossFollow), running only while the follow is on
        if (-not [PadCurve]::Ready -and (Test-Path Function:\Sync-PadTune)) { try { Sync-PadTune } catch { } }
        if (-not $script:CrossFollow -or $script:CrossFollow.Overlay -ne $script:Overlay) { $script:CrossFollow = New-Object CrossFollow($script:Overlay) }
        $script:CrossFollow.Stop(); $script:CrossFollow.SetDoc($script:CDoc)
        if ($script:UI.Studio) { $script:UI.Studio.OverlayShown = $true }
        if (Test-Path Function:\Update-CrossPlaceNote) { Update-CrossPlaceNote }
    } catch { Write-Log ERROR "Crosshair show: $($_.Exception.ToString())" }
}

function Hide-Crosshair([switch]$KeepPreview) {
    try {
        if (-not $KeepPreview -and $script:CrossPreviewUntil) {
            $script:CrossPreviewUntil = 0
            if ($script:CrossPreviewTimer) { $script:CrossPreviewTimer.Stop() }
            if ($script:UI.Studio) { $script:UI.Studio.PreviewOn = $false }
        }
        if ($script:UI.PadTimer) { $script:UI.PadTimer.Stop() }
        if ($script:CrossFollow) { $script:CrossFollow.Stop() }
        if ($script:CrossMatchUntil -and (Test-Path Function:\Stop-CrossMatch)) { Stop-CrossMatch }
        if ($script:Overlay -and -not $script:Overlay.IsDisposed) { $script:Overlay.Hide() }
        if ($script:CrossLive) { $script:CrossLive.Stop() }
        if ($script:UI.Studio) { $script:UI.Studio.OverlayShown = $false }
    } catch { Write-Log ERROR "Crosshair hide: $($_.Exception.ToString())" }
}

function Test-CrosshairShown { [bool]($script:Overlay -and -not $script:Overlay.IsDisposed -and $script:Overlay.Visible) }

# Automatic visibility (see Get-CrossVisibility): switch 'mCross' on AND (Tryhard mode on OR Fortnite running),
# or a short "Preview on screen". Edge-triggered: the overlay is only shown / hidden when the wanted state changes
# (so the quick menu and the hotkey can still hide it by hand until the next change). -Force re-applies it.
$script:CrossPreviewUntil = 0
$script:CrossWantedWas = $null
$script:CrossPreviewSeconds = 8

function Get-CrossWanted {
    if ((Test-Path Function:\Test-SafetyBlocked) -and (Test-SafetyBlocked 'crosshair')) { return [pscustomobject]@{ Show = $false; Reason = 'safety' } }
    $pv = $script:CrossPreviewUntil -gt [Environment]::TickCount
    $only = [bool]($script:Store.settings.PSObject.Properties['crossOnlyPlaying'] -and $script:Store.settings.crossOnlyPlaying)
    Get-CrossVisibility ([bool]$script:Cur.mCross) ([bool]($script:Store.state.active -or (Test-AlwaysOn 'crosshair'))) (Test-GamePlaying) $pv (Test-Feature 'crosshair') $only
}

function Update-CrossAuto([switch]$Force) {
    try {
        if ($script:CrossMatchUntil -and $script:CrossMatchUntil -le [Environment]::TickCount -and (Test-Path Function:\Stop-CrossMatch)) { Stop-CrossMatch }
        if ($script:CrossPreviewUntil -and $script:CrossPreviewUntil -le [Environment]::TickCount) { $script:CrossPreviewUntil = 0; $Force = $true }
        $v = Get-CrossWanted
        if ($Force -or $v.Show -ne $script:CrossWantedWas) {
            if ($v.Show) { Show-Crosshair } else { Hide-Crosshair -KeepPreview }
        } elseif ($v.Show -and $script:Overlay -and -not $script:Overlay.IsDisposed) {
            # the game that runs may have changed: the overlay finds its window itself (re-checked every second)
            $script:Overlay.GameProcs = Get-CrossGameProcs
        }
        $script:CrossWantedWas = $v.Show
        if (Test-Path Function:\Step-CrossFortnite) { Step-CrossFortnite $v }   # Follow Fortnite settings: re-read on start / change
        if (Test-Path Function:\Update-CrossSlots) { Update-CrossSlots }   # weapon keys watcher: only while on screen
        if ($script:CrossPreviewUntil -or $script:CrossMatchUntil) { Start-CrossPreviewTimer }
        Update-CrossStatus $v
    } catch { Write-Log ERROR "Crosshair auto: $($_.Exception.ToString())" }
}

# One precise sentence in the page's top bar: is it on screen, and if not, exactly when it will appear.
function Update-CrossStatus($v) {
    $st = $script:UI.Studio
    if (-not $st -or $st.IsDisposed) { return }
    if (-not $v) { $v = Get-CrossWanted }
    $left = [Math]::Max(1, [int][Math]::Ceiling(($script:CrossPreviewUntil - [Environment]::TickCount) / 1000.0))
    $where = if ($script:Overlay -and -not $script:Overlay.IsDisposed -and $script:Overlay.Visible -and $script:Overlay.Source -eq 'game') { Tx 'Centre of the game window' } else { Tx 'Centre of your screen' }
    switch ($v.Reason) {
        'preview' { $st.SetStatus($(if ($script:CrossMatchUntil) { Tx 'Matching' -C status } else { Tx 'Preview' -C status }), (Tx '{0}. Hides in {1} s.' $where $left), 1) }
        'always' { $st.SetStatus((Tx 'On screen'), (Tx 'All the time. {0}.' $where), 1) }
        'fortnite' { $st.SetStatus((Tx 'On screen'), (Tx '{0} is running. {1}.' (Get-PlayingGameName) $where), 1) }
        'tryhard' { $st.SetStatus((Tx 'On screen'), (Tx 'Active. {0}.' $where), 1) }
        'waiting' { $st.SetStatus((Tx 'Waiting' -C status), (Tx 'Shows up when you play.'), 2) }
        'safety' { $st.SetStatus((Tx 'Not on screen'), (Get-SafetyReason 'crosshair'), 2) }
        default { $st.SetStatus((Tx 'Not on screen'), (Tx 'Switch it on above, or try Preview.'), 0) }
    }
    $st.PreviewOn = [bool]$script:CrossPreviewUntil
}

function Start-CrossPreviewTimer {
    if (-not $script:CrossPreviewTimer) {
        $script:CrossPreviewTimer = New-Object Windows.Forms.Timer
        $script:CrossPreviewTimer.Interval = 1000
        $script:CrossPreviewTimer.Add_Tick({ if (-not $script:CrossPreviewUntil -and -not $script:CrossMatchUntil) { $script:CrossPreviewTimer.Stop() }; Update-CrossAuto })
    }
    $script:CrossPreviewTimer.Start()
}

function Start-CrossPreview {
    $script:CrossPreviewUntil = [Environment]::TickCount + $script:CrossPreviewSeconds * 1000
    Update-CrossAuto -Force
}

function Stop-CrossPreview {
    $script:CrossPreviewUntil = 0
    if ($script:CrossPreviewTimer) { $script:CrossPreviewTimer.Stop() }
    Update-CrossAuto -Force
}

function Switch-CrossPreview { if ($script:CrossPreviewUntil) { Stop-CrossPreview } else { Start-CrossPreview } }

# The crosshair follows the right stick in C# now (src\ui\CrossLive.cs CrossFollow: its own timer, any controller slot,
# time-based smoothing, back to the centre on release / unplug, the Controller curve applied once). The old PowerShell
# loop here read slot 0 only, applied the curve's dead zone on top of the zone, and ran on a PowerShell timer that the
# UI could delay: the crosshair sometimes did not move or moved late. Kept as a one-step call for older callers.
function Update-PadFollow {
    if (-not (Test-CrosshairShown) -or -not $script:CrossFollow) { return }
    if (-not [PadCurve]::Ready -and (Test-Path Function:\Sync-PadTune)) { Sync-PadTune }
    $script:CrossFollow.Tick()
}

# ---------- Activer / desactiver ----------
function New-UiHooks($Overlay) {
    $form = $script:Form   # un scriptblock "closure" ne voit pas $script: : on capture ce qu'il faut
    $title = Tx 'Fortnite is open'; $close = Tx 'Close and restart'   # a closure does not see Tx either: translated here
    $body = Tx "To apply the graphics, Fortnite must be closed and restarted.`nYou will lose your current match."
    @{
        OnStep = { param($i, $s) $Overlay.SetState($i, $s) }.GetNewClosure()
        Pause  = { param($ms) $Overlay.Pump($ms) }.GetNewClosure()
        ConfirmRestart = { [Dlg2]::Confirm($form, $title, $body, $close, $false) }.GetNewClosure()
    }
}

# -Quiet (quick menu, hotkey: the player is in game): no progress window, the game is never closed or launched.
# Launch options come from the active game's own profile (Get-GameSetting: launchAfter, launchDelay, launchAccount).
# A game without a Fortnite-style settings file never gets the preset's in-game graphics (the preset itself is not changed).
function Get-ProfileForGame($P, [string]$GameId = '') {
    $P = Get-HeartedProfile $P
    if (-not $P -or -not $P.mGfx -or -not (Test-Path Function:\Test-GameFeature) -or (Test-GameFeature 'graphics' $GameId)) { return $P }
    $c = $P.PSObject.Copy(); $c.mGfx = $false
    return $c
}
# $false when Activate would change nothing at all: no part of the preset, no module of the game, no boost / session option.
function Test-ActivateHasWork($P, [string]$GameId = '') {
    if (-not $P) { return $true }   # Invoke-Activate says 'no preset selected'
    foreach ($f in 'mScreen', 'mStretch', 'mColors', 'mGfx', 'mCross', 'mOver') { if ($P.PSObject.Properties[$f] -and (Test-ModTrue $P.$f)) { return $true } }
    if ((Test-Path Function:\Test-AppVolumeHasWork) -and (Test-AppVolumeHasWork)) { return $true }   # app levels set on the App volume page
    foreach ($id in @(@(Get-GameSetting $GameId 'withModules') + @(Get-ModuleMemoList 'restore'))) { if ($id -and (Test-HomeHeart $id $GameId) -and (Test-ModuleHasMaster $id) -and (Test-ModuleAvailable $id) -and -not ((Test-Path Function:\Test-HomeTileNeedsSetup) -and (Test-HomeTileNeedsSetup $id))) { return $true } }
    # the PC boost list only runs with the preset's PC boost switch (mBoost, checked above): on its own it is no work
    return $false
}

# The Activate / Back to normal toasts: a few plain words (REORG 5.1 rule 7), e.g. "Active. 1440×1080 stretched, Low graphics.
# Fortnite is starting." The service detail lines (lower-case, internal words) only go to the log. With a failure the detail is
# shown, so the player sees what went wrong.
function Get-ActivateToast($P, $Res, [string]$GameName = 'Fortnite', [bool]$Launched = $false, [bool]$GfxSkipped = $false) {
    if (-not $Res.Ok) { return (Tx 'Active, with warnings: {0}' (@($Res.Messages) -join ' · ')) }
    $what = New-Object Collections.Generic.List[string]
    $feat = { param($f) (-not (Test-Path Function:\Test-GameFeature)) -or (Test-GameFeature $f) }
    $refused = [bool]($Res.PSObject.Properties['StretchRefused'] -and $Res.StretchRefused)
    if ($P -and $P.mStretch -and [string]$P.res -and (& $feat 'stretch')) {
        $rt = ([string]$P.res) -replace 'x', [string][char]0x00D7
        if ($refused -and (Test-PresetStretchFill $P)) {
            # the driver kept black bars (Intel laptops, AMD with GPU scaling off): said plainly, with where to fix it
            $t = Tx 'Active. {0} with black bars: turn on full-screen scaling in {1}.' $rt (Get-ScalingPanelNames)
            if ($Launched) { $t += ' ' + (Tx '{0} is starting.' $GameName) }
            return $t
        }
        $what.Add($(if (Test-PresetStretchFill $P) { Tx '{0} stretched' $rt } else { Tx '{0} with black bars' $rt }))
    } elseif ($P -and $P.mColors -and (& $feat 'colours')) { $what.Add((Tx 'colours on')) }
    if ($P -and $P.mGfx -and -not $Res.RestartNeeded -and $script:QualityNames) { $what.Add((Get-QualityGraphicsText ([int]$P.gq))) }
    $t = Tx 'Active.'
    if ($what.Count) { $w = $what -join ', '; $t = Tx 'Active. {0}.' ($w.Substring(0, 1).ToUpperInvariant() + $w.Substring(1)) }
    if ($Res.RestartNeeded) { $t += ' ' + (Tx 'Graphics apply next launch.') }
    elseif ($GfxSkipped) { $t += ' ' + (Tx 'Graphics skipped: launch Fortnite once.') }
    if ($Launched) { $t += ' ' + (Tx '{0} is starting.' $GameName) }
    if ($Res.PSObject.Properties['GameScreenHint'] -and $Res.GameScreenHint) { $t += ' ' + $Res.GameScreenHint }
    if ((Test-Path Function:\Get-SafetySummary) -and (Get-SafetySummary)) { $t += ' ' + (Get-SafetySummary) }
    return $t
}
# Something the player must not miss ("Close Fortnite..."): a dialog when FastConfig is in front of them, else a
# Windows notification from the tray icon (never an overlay window over the game).
function Show-GameNotice([string]$Text, [switch]$Dialog) {
    if ($script:Headless -or -not $Text) { return }
    try {
        if ($Dialog -and $script:Form -and $script:Form.Visible -and -not $env:TRYHARD_DATA) { [void][Dlg2]::Choice($script:Form, 'FastConfig', $Text, [string[]]@((Tx 'OK')), 0, 0); return }   # i18n-ok (brand)
        if ($script:UI.Tray -and $script:UI.Tray.Visible) { $script:UI.Tray.ShowBalloonTip(8000, 'FastConfig', $Text, [Windows.Forms.ToolTipIcon]::Info) }   # i18n-ok
    } catch { Write-Log WARN "Notice: $($_.Exception.Message)" }
}
function Get-BackToNormalToast($Res) {
    $t = Get-BackToNormalToastBase $Res
    $kept = @(Get-AlwaysOnIds | Where-Object { Get-ModuleActive $_ } | ForEach-Object { Tx ([string](Get-Module $_).Title) })
    if ($kept.Count) { $t += ' ' + (Tx 'Still on: {0}.' ($kept -join ', ')) }
    return $t
}
function Get-BackToNormalToastBase($Res) {
    if (-not $Res.Ok) { return (Tx 'Back to normal, with warnings: {0}' (@($Res.Messages) -join ' · ')) }
    $m = @($Res.Messages) -join '|'
    # the service lines are already translated: compared with the same Tx
    if ($m -match 'Fortnite is open' -or @($Res.Messages) -ccontains (Tx 'Fortnite is open: its original settings come back as soon as you close it')) { return (Tx 'Back to normal. Fortnite settings come back when it closes.') }
    if ($m -match 'Fortnite settings restored' -or @($Res.Messages) -ccontains (Tx 'original Fortnite settings restored')) { return (Tx 'Back to normal. Screen, colours and Fortnite settings restored.') }
    return (Tx 'Back to normal. Screen and colours restored.')
}

function Invoke-UiActivate([switch]$Quiet, [string]$GameId = '') {
    if ($script:Busy) { return }
    if (-not $Quiet -and $script:Form -and -not $script:Form.Visible) { $Quiet = [switch]$true }   # window hidden (tray / game in front): no progress card over the game
    $script:Busy = $true
    try {
        $gid = if ($GameId) { $GameId } else { Get-ActiveGameId }
        $lr = $null; $sw = $null   # launch results (never a caller's variables of the same name)
        $prof = Get-ProfileForGame $script:Cur $gid
        # no Fortnite settings file yet (never launched on this PC): Screen, Colours and PC boost still apply, Graphics is skipped
        $gfxSkipped = (Test-Path Function:\Test-GfxSkipped) -and (Test-GfxSkipped $prof)
        if ($gfxSkipped) { $prof = $prof.PSObject.Copy(); $prof.mGfx = $false }
        $script:TryhardNothing = $false
        if (-not $script:Store.state.active -and -not (Test-ActivateHasWork $prof $gid)) {
            $script:TryhardNothing = $true
            Show-Toast $(if ($gfxSkipped) { Tx 'Fortnite settings not found. Launch Fortnite once.' } else { Tx 'Nothing to apply. Turn on a part first.' }) 0
            return
        }
        if (Test-Path Function:\Show-ModeProgress) { Show-ModeProgress $true }
        $launchAfter = Test-ModTrue (Get-GameSetting $gid 'launchAfter')
        $delay = 0; try { $delay = [Math]::Max(0, [Math]::Min(30, [int](Get-GameSetting $gid 'launchDelay'))) } catch { }
        # another game than Fortnite is active (src\core\Games.ps1): no Fortnite settings, launched from its .exe below
        $other = $null; if (Test-Path Function:\Get-GameInfo) { $ag = Get-GameInfo $gid; if ($ag -and $ag.Custom) { $other = $ag } }
        $gn = if ($other) { $other.Name } else { 'Fortnite' }
        # no Epic Games Launcher on this PC: Fortnite is never "started" (Windows would ask which app opens the link)
        $noEpic = $launchAfter -and -not $Quiet -and -not $other -and (Test-Path Function:\Test-EpicInstalled) -and -not (Test-EpicInstalled)
        if ($noEpic) { $launchAfter = $false }
        # the progress card lists the 4 steps Invoke-Activate reports (by index); a step that will not run says so
        $launching = (-not $Quiet) -and $launchAfter -and (-not $other -or [bool]$other.Path)
        $steps = [string[]]@((Tx 'Screen'), (Tx 'Colours'), $(if ($prof.mGfx) { Tx 'Graphics' } else { Tx 'Graphics (off)' }), $(if (-not $launching) { Tx 'Launch (off)' } elseif ($delay -gt 0) { Tx 'Launching {0} in {1} s' $gn $delay } else { Tx 'Launching {0}' $gn }))
        $before = Get-SystemState
        $ov = $null; $hooks = @{ ConfirmRestart = { $false } }
        if (-not $Quiet) { $ov = New-Object ApplyOverlay; $ov.Begin($script:Form, (Tx 'Activating'), $steps); $hooks = New-UiHooks $ov }
        $acct = [string](Get-GameSetting $gid 'launchAccount')
        $wantLaunch = (-not $Quiet) -and $launchAfter -and -not $other
        $withAccount = $wantLaunch -and $acct -and (Test-Path Function:\Switch-EpicAccount) -and (@(Get-Accounts | Where-Object { $_.id -eq $acct }).Count -gt 0)
        $script:ApplyGameId = $gid
        $res = Invoke-Activate $prof (Test-PresetStretchFill $prof) ($wantLaunch -and -not $withAccount) $hooks $delay
        if ($other -and -not $Quiet -and $launchAfter -and $other.Path) {
            if ($delay -gt 0 -and $ov) { $ov.SetState(3, 1); $ov.Pump($delay * 1000) }
            $lr = Start-GameExe $other (Get-RunningProcessNames)
            $res.Messages.Add($lr.Message); if (-not $lr.Ok) { $res.Ok = $false }
            if ($ov) { $ov.SetState(3, $(if ($lr.Ok) { 2 } else { 4 })) }
        }
        if ($withAccount -and -not $res.Relaunched) {
            # launch through the chosen Epic account (the settings are already written)
            if ($delay -gt 0 -and $ov) { $ov.Pump($delay * 1000) }
            $sw = Switch-EpicAccount $acct $true
            $res.Messages.Add($sw.Message); if (-not $sw.Ok) { $res.Ok = $false }
        }
        # on-screen modules of the game (crosshair, overlays, stats, decor, now playing, mic) and the PC boost row:
        # only what was OFF is switched on, and remembered so Back to normal switches off exactly that
        foreach ($m in @(Start-ActivateModules $gid)) { $res.Messages.Add($m) }
        Update-CrossAuto -Force   # crosshair: switch on AND (Active OR the game running)
        if (Test-Path Function:\Reset-OverlayToggles) { Reset-OverlayToggles }   # overlays de touches (module mOver)
        Sync-ModuleWindows   # screen = module state
        # session optimiser (only the options switched on in the PC boost list), only when the preset's PC boost switch is on
        if ((Test-Feature 'perf') -and (Test-Path Function:\Start-PerfSession) -and (Test-PcBoostOn)) {
            $pr = Start-PerfSession
            foreach ($m in $pr.Messages) { $res.Messages.Add($m) }
            if (-not $pr.Ok) { $res.Ok = $false }
            if (Test-Path Function:\Update-PerfUi) { Update-PerfUi }
        }
        $script:AutoActive = $false
        [void](Add-HistoryChange 'activate' (Tx 'Activated {0} {1}' ([string][char]0x00B7) ([string]$script:Cur.name)) $before)
        if ($ov) { $ov.Finish($(if ($res.Ok) { Tx 'Active' } else { Tx 'Active, with warnings' }), [bool]$res.Ok) }
        # short toast in plain words (docs\REVIEW-usability-final.md P2-8); the detail lines go to the log
        $launched = [bool]$res.Relaunched -or ($res.Messages -contains (Tx 'Fortnite launched')) -or ($lr -and $lr.Ok) -or ($sw -and $sw.Ok)
        $script:LastActivate = $res   # Start-AutoGameActivate reads RestartNeeded
        Write-Log INFO "Activate: $($res.Messages -join ' | ')"
        $toast = Get-ActivateToast $prof $res $gn $launched $gfxSkipped
        if ($noEpic) { $toast += ' ' + (Tx 'Epic Games Launcher not found: launch skipped.') }
        Show-Toast $toast $(if ($res.Ok -and -not $res.GameScreenHint) { 1 } else { 2 })
        if ($res.GameScreenHint) { Show-GameNotice $res.GameScreenHint -Dialog:(-not $Quiet) }
    } catch {
        Write-Log ERROR "Enable: $($_.Exception.ToString())"
        try { if ($ov) { $ov.Finish((Tx 'Couldn''t finish'), $false) } } catch { }
        Show-Toast (Tx 'Activate didn''t fully apply. Details in the log.') 2
    } finally { $script:ApplyGameId = ''; Set-ToggleDone; $script:Busy = $false; if (Test-Path Function:\Reset-AutoSwitch) { Reset-AutoSwitch }; Update-Ui }
}

# Home, "Launch Fortnite" (shown while Active): the rendering mode is written first, then the game starts through its launcher,
# with the Epic account chosen for it when there is one.
function Invoke-UiLaunchFortnite {
    if ($script:Busy -or (Test-ToggleTooSoon)) { return }
    if (Test-FortniteRunning) { return }
    if (-not (Test-EpicInstalled)) { Show-Toast (Tx 'Epic Games Launcher not found: launch skipped.') 2; return }
    $acct = [string](Get-GameSetting 'fortnite' 'launchAccount')
    if ($acct -and (Test-Path Function:\Switch-EpicAccount) -and (@(Get-Accounts | Where-Object { $_.id -eq $acct }).Count -gt 0)) {
        [void](Sync-RendererChoice -Now)
        $r = Switch-EpicAccount $acct $true
    } else { $r = Start-GameWithLauncher 'fortnite' }
    Set-ToggleDone
    if ($r.Message) { Show-Toast $r.Message $(if ($r.Ok) { 1 } else { 2 }) }
}

function Invoke-UiDeactivate([switch]$Quiet, [switch]$KeepGame) {
    if ($script:Busy) { return }
    if (-not $Quiet -and $script:Form -and -not $script:Form.Visible) { $Quiet = [switch]$true }   # tray menu while in game: no progress card in the middle of the screen
    $script:Busy = $true
    try {
        if (Test-Path Function:\Show-ModeProgress) { Show-ModeProgress $false }
        $steps = [string[]]@((Tx 'Screen'), (Tx 'Colours'), (Tx 'Graphics'), (Tx 'Modules and PC boost'))   # everything Activate changed comes back
        $before = Get-SystemState
        $ov = $null; $hooks = @{ ConfirmRestart = { $false } }
        if (-not $Quiet) { $ov = New-Object ApplyOverlay; $ov.Begin($script:Form, (Tx 'Back to normal'), $steps); $hooks = New-UiHooks $ov }
        if (Test-Path Function:\Restore-QuickColours) { Restore-QuickColours }   # quick menu colours last until Back to normal (WP9)
        $res = Invoke-Deactivate $hooks -KeepGame:$KeepGame
        if ($ov) { $ov.SetState(3, 1) }
        foreach ($m in @(Stop-ActivateModules)) { $res.Messages.Add($m) }   # the modules / boost Activate switched on go off again
        if ($ov) { $ov.SetState(3, 2) }
        Update-CrossAuto -Force   # stays only while the game runs
        if (Test-Path Function:\Reset-OverlayToggles) { Reset-OverlayToggles }
        Sync-ModuleWindows
        if (Test-Path Function:\Stop-PerfSession) {
            $pr = Stop-PerfSession
            foreach ($m in $pr.Messages) { $res.Messages.Add($m) }
            if (-not $pr.Ok) { $res.Ok = $false }
            if (Test-Path Function:\Update-PerfUi) { Update-PerfUi }
        }
        $script:AutoActive = $false
        [void](Add-HistoryChange 'deactivate' (Tx 'Back to normal') $before)
        if ($ov) { $ov.Finish($(if ($res.Ok) { Tx 'Back to normal' } else { Tx 'Back to normal, with warnings' }), [bool]$res.Ok) }
        Write-Log INFO "Back to normal: $($res.Messages -join ' | ')"
        Show-Toast (Get-BackToNormalToast $res) $(if ($res.Ok) { 1 } else { 2 })
    } catch {
        Write-Log ERROR "Disable: $($_.Exception.ToString())"
        try { if ($ov) { $ov.Finish((Tx 'Couldn''t finish'), $false) } } catch { }
        Show-Toast (Tx 'Back to normal hit a problem. Details in the log.') 2
    } finally { Set-ToggleDone; $script:Busy = $false; if (Test-Path Function:\Reset-AutoSwitch) { Reset-AutoSwitch }; Update-Ui }
}

# Preset chosen while Tryhard is on (Home preset chips, preset list, quick menu): full re-apply of $script:Cur
# (resolution / native screen, colours, Fortnite settings, crosshair). Call it AFTER $script:Cur holds the new preset.
# -Quiet (quick menu, in game): Fortnite is never closed, its settings are written when it closes.
# Returns $false when Tryhard is off (nothing applied: the caller just shows "Preset loaded").
function Invoke-UiSwitchPreset([switch]$Quiet) {
    if (-not $script:Store.state.active) { return $false }
    if ($script:Busy) { return $true }
    $script:Busy = $true
    try {
        $hooks = @{ ConfirmRestart = { $false } }
        if (-not $Quiet) {
            $form = $script:Form
            $title = Tx 'Fortnite is open'; $close = Tx 'Close and restart'
            $body = Tx "To use this preset's in-game settings, Fortnite must be closed and restarted.`nYou will lose your current match."
            $hooks = @{ ConfirmRestart = { [Dlg2]::Confirm($form, $title, $body, $close, $false) }.GetNewClosure() }
        }
        $prof = Get-ProfileForGame $script:Cur (Get-ActiveGameId)
        $res = Switch-ActivePreset $prof (Test-PresetStretchFill $prof) $false $hooks
        # PC boost follows the new preset's switch (P1-2)
        if ((Test-Path Function:\Start-PerfSession) -and (Test-Feature 'perf') -and -not $script:Headless) {
            try {
                if ((Test-PcBoostOn) -and -not $script:PerfSessionOn) { [void](Start-PerfSession) }
                elseif (-not (Test-PcBoostOn) -and $script:PerfSessionOn) { [void](Stop-PerfSession) }
            } catch { Write-Log WARN "Preset switch boost: $($_.Exception.Message)" }
        }
        Update-CrossAuto -Force
        Sync-ModuleWindows
        $pn = Get-PresetLabel ([string]$script:Cur.name)
        $txt = if ($res.RestartNeeded) { Tx 'Preset "{0}" applied · restart Fortnite to use its in-game settings' $pn }
        elseif (-not $res.Ok) { Tx 'Preset "{0}" applied with warnings: {1}' $pn ($res.Messages -join ' · ') }
        else { Tx 'Preset "{0}" applied' $pn }
        # the game is open and keeps its old size until it restarts: said plainly (what is already on screen, what waits)
        $hint = if ($res.PSObject.Properties['GameScreenHint']) { [string]$res.GameScreenHint } else { '' }
        if ($hint -and $res.Ok -and $txt -notlike "*$hint*") { $txt += ' ' + $hint }
        Show-Toast $txt $(if (-not $res.Ok) { 2 } elseif ($res.RestartNeeded -or $hint) { 0 } else { 1 })
    } catch {
        Write-Log ERROR "Preset switch: $($_.Exception.ToString())"
        Show-Toast (Tx 'Preset didn''t fully apply. Details in the log.') 2
    } finally { $script:Busy = $false; if (Test-Path Function:\Reset-AutoSwitch) { Reset-AutoSwitch }; Update-Ui }
    return $true
}

# Bouton de secours : remet l'ecran, l'image, les graphismes, cache le crosshair et ramene les curseurs a zero.
function Invoke-UiResetAll([switch]$Force) {   # -Force: tests (no question box)
    $ok = $Force -or [Dlg2]::Confirm($script:Form, (Tx 'Switch everything off?'), $(if ($script:FortnitePart) { Tx "Screen, colours and Fortnite settings go back to normal. Everything FastConfig shows on screen is switched off.`nYour presets and settings stay as they are." } else { Tx "Screen and colours go back to normal. Everything FastConfig shows on screen is switched off.`nYour presets and settings stay as they are." }), (Tx 'Switch everything off'), $true)
    if (-not $ok) { return }
    # 'On all the time' ends too (like the emergency reset), before Back to normal would switch those modules on again
    if (Test-Path Function:\Set-ModuleSettingList) { Set-ModuleSettingList 'alwaysOn' @(); Save-Store }
    Invoke-UiDeactivate
    # the selected preset is NOT rewritten (it used to be replaced by a blank one); every on-screen module is switched off,
    # through its master switch (it remembers what was on, so 'Active' brings it back)
    $ids = if (Test-Path Function:\Get-ModuleActiveIds) { @(Get-ModuleActiveIds) } else { @('crosshair', 'overlays') }
    foreach ($id in $ids) {
        try { if ((Test-Path Function:\Get-ModuleActive) -and (Get-ModuleActive $id)) { [void](Set-ModuleActive $id $false) } } catch { Write-Log WARN "Reset: $id off: $($_.Exception.Message)" }
    }
    Hide-Crosshair
    if (Test-Path Function:\Sync-ModuleWindows) { try { Sync-ModuleWindows } catch { } }   # windows = module state (every one is off now)
    Sync-UiFromProfile
    Show-Toast (Tx 'Back to normal. Everything on screen is off.') 1
}

# Remet seulement les curseurs d'image a leur valeur neutre (sans toucher au reste).
function Reset-ImageSliders {
    $script:Cur.bri = 0; $script:Cur.con = 100; $script:Cur.gam = 100; $script:Cur.vib = 0
    Sync-UiFromProfile
    if ($script:Store.state.active -and $script:Cur.mColors) { [void](Set-ImageAdjust 0 100 100); [void](Set-Vibrance 0) }
    Save-Working
}

# Edits are saved to the working profile AND to the preset of the same name (presets are edited in place).
# In the window the write is deferred (~0.5 s after the last change): dragging a slider no longer rewrites data.json
# on every tick (that blocked the UI thread and made clicks feel lost). Without a window (tests) it is immediate.
function Save-Working {
    $script:Store.working = Get-CurForSave
    if ($script:SaveTimer) { $script:SaveDirty = $true; $script:SaveTimer.Stop(); $script:SaveTimer.Start() }
    else { Sync-CurIntoPreset; Save-Store }
}
function Sync-CurIntoPreset {
    if (-not $script:Cur) { return }
    $ps = @($script:Store.presets)
    for ($i = 0; $i -lt $ps.Count; $i++) {
        if ($ps[$i] -and $ps[$i].name -eq $script:Cur.name) { $ps[$i] = ConvertTo-Profile (Get-CurForSave); $script:Store.presets = $ps; return }
    }
}
# Quick menu "Colours, this session" (src\app\QuickMenu.ps1, $script:QM.ColorBase): the tweak lives in $script:Cur so the gamma
# re-apply keeps it, but it is never saved. The preset and the working copy on disk keep the values from before the tweak
# (docs\REVIEW-usability-final.md P2-6), so "Quit as it is" or a crash never makes it the preset's value.
function Get-CurForSave {
    $b = if ($script:QM -is [hashtable]) { $script:QM.ColorBase } else { $null }
    if (-not $b -or -not $script:Cur) { return $script:Cur }
    # another preset was loaded since: the old one's colours must not be written into it
    if ($b.cur -and -not [object]::ReferenceEquals($b.cur, $script:Cur)) { return $script:Cur }
    $c = ConvertTo-Profile $script:Cur
    $c.bri = [int]$b.bri; $c.con = [int]$b.con; $c.gam = [int]$b.gam
    return $c
}
function Initialize-DeferredSave {
    if ($script:SaveTimer) { return }
    $script:SaveTimer = New-Object Windows.Forms.Timer; $script:SaveTimer.Interval = 500
    $script:SaveTimer.Add_Tick({ Flush-StoreSave })
}
function Flush-StoreSave {
    if ($script:SaveTimer) { $script:SaveTimer.Stop() }
    if (-not $script:SaveDirty) { return }
    $script:SaveDirty = $false
    try { Sync-CurIntoPreset; Save-Store } catch { Write-Log ERROR "Save: $($_.Exception.Message)" }
}

# ---------- Raccourci clavier (ecran + image uniquement) ----------
function ConvertTo-HotkeySpec([string]$Text) {
    # full parser (digits, F13-F24, numpad, navigation keys) in src\app\Hotkeys.ps1
    if (Test-Path Function:\ConvertTo-BindingSpec) { $b = ConvertTo-BindingSpec $Text; if ($b) { return [pscustomobject]@{ Mods = $b.Mods; Vk = $b.Vk } }; return $null }
    $mods = 0; $vk = 0; $isF = $false
    foreach ($part in ($Text -split '\+')) {
        $p = $part.Trim()
        switch -regex ($p) {
            '^(?i)alt$' { $mods = $mods -bor 1; continue }
            '^(?i)ctrl$' { $mods = $mods -bor 2; continue }
            '^(?i)maj$|^(?i)shift$' { $mods = $mods -bor 4; continue }
            '^(?i)win$' { $mods = $mods -bor 8; continue }
            '^[A-Za-z]$' { $vk = [int][char]$p.ToUpper(); continue }
            '^(?i)F(\d{1,2})$' { $n = [int]$Matches[1]; if ($n -ge 1 -and $n -le 12) { $vk = 0x6F + $n; $isF = $true }; continue }
        }
    }
    if ($vk -eq 0 -or ($mods -eq 0 -and -not $isF)) { return $null }
    [pscustomobject]@{ Mods = $mods; Vk = $vk }
}

function Update-HotkeyRegistration {
    if (Test-Path Function:\Move-LegacyActivateKey) { Move-LegacyActivateKey }   # src\app\Hotkeys.ps1
    $s = $script:Store.settings
    if ($script:UI.Hotkey) { $script:UI.Hotkey.Unregister() }
    if ($script:Headless) { return $true }   # -Shots / tests: never register global hotkeys
    if (-not $s.hotkeyEnabled) { return $true }
    $spec = ConvertTo-HotkeySpec $s.hotkey
    if (-not $spec) { return $false }
    if (-not $script:UI.Hotkey) {
        $script:UI.Hotkey = New-Object Hotkey
        $script:UI.Hotkey.Add_Pressed({ Invoke-HotkeyToggle })
    }
    return [bool]$script:UI.Hotkey.Register($spec.Mods, $spec.Vk)
}

function Invoke-HotkeyToggle {
    if ($script:Busy) { return }
    # the same Activate / Back to normal as the button (modules and PC boost included), quiet: the player is in game
    if (Test-Path Function:\Switch-TryhardMode) {
        $on = Switch-TryhardMode
        if (-not $on -and $script:TryhardNothing) { Show-Toast (Tx 'Nothing to apply. Turn on a part first.') 0 }
        Update-Ui; return
    }
    if ($script:Store.state.active) { Invoke-UiDeactivate -Quiet } else { Invoke-UiActivate -Quiet }
    Update-Ui
}

# ---------- Tick regulier (2 s) ----------
# Names the sub-step the UI thread is in (UiWatch.Step): a stall or a slow tick in app.log says which one.
$script:TkWatch = [bool]('UiWatch' -as [type])
function Step-Tick([string]$Name) { if ($script:TkWatch) { [UiWatch]::Step($Name) } }
# One tick = 5 phases (each a few ms of PowerShell). Invoke-Tick runs them back to back (tests, harness); the real timer runs
# one phase every 400 ms (Invoke-TickSliced), so the UI thread is never held for the whole 50-100 ms and a busy CPU (game at High
# priority, recording) cannot stretch it into a visible freeze. Shared values live in $script:Tk.
$script:TkPhase = 0
$script:Tk = @{ Names = @(); Running = $false; Game = $null }
function Invoke-Tick {
    if ($script:Busy) { return }
    $tkSw = [Diagnostics.Stopwatch]::StartNew(); if ($script:TkWatch) { [UiWatch]::TickBegin('Invoke-Tick') }
    try { for ($i = 0; $i -lt 5; $i++) { Invoke-TickPhase $i } } finally { $script:TkPhase = 0; if ($script:TkWatch) { [UiWatch]::Where = ''; [UiWatch]::TickDone('Invoke-Tick', $tkSw.Elapsed.TotalMilliseconds) } }
}
# Timer entry (every 400 ms): the next phase only.
function Invoke-TickSliced {
    if ($script:Busy) { return }
    $ph = $script:TkPhase
    $tkSw = [Diagnostics.Stopwatch]::StartNew(); if ($script:TkWatch) { [UiWatch]::TickBegin('Invoke-Tick') }
    try { Invoke-TickPhase $ph } finally {
        $script:TkPhase = ($ph + 1) % 5
        if ($script:TkWatch) { [UiWatch]::Where = ''; [UiWatch]::TickDone('Invoke-Tick', $tkSw.Elapsed.TotalMilliseconds) }
    }
}
# Memory give-back (src\ui\UiWatch.cs MemTrim): a window hidden (the tray) or minimised for a minute, then every 5 minutes while it
# stays so. A full collection first, except while something is drawing over a game (Active, or the game runs): then only the
# working set is emptied, no pause for the overlay thread. Never with the window open, never in tests / -Shots.
$script:MemTrim = @{ Since = $null; Last = 0; Spell = $false }
function Invoke-MemoryTrim {
    if ($script:Headless -or $script:Busy -or $script:Quitting -or -not ('MemTrim' -as [type])) { return }
    $f = $script:Form; if (-not $f -or $f.IsDisposed) { return }
    $m = $script:MemTrim; $now = [long]([Diagnostics.Stopwatch]::GetTimestamp() * 1000.0 / [Diagnostics.Stopwatch]::Frequency)   # ms, monotonic (TickCount wraps)
    $go = $false
    if (-not $f.Visible -or $f.WindowState -eq 'Minimized') {
        if ($null -eq $m.Since) { $m.Since = $now; $m.Last = 0 }
        $age = $now - $m.Since
        if ($m.Last -eq 0) { $go = ($age -ge 60000) } else { $go = (($now - $m.Last) -ge 300000) }
    } else { $m.Since = $null }   # 0.9.2.1: never while the window is open (the emptied pages made the next clicks stutter)
    if (-not $go) { return }
    $again = ($m.Last -ne 0); $m.Last = $now   # the 5-minute repeats while hidden are not logged
    $drawing = [bool]$script:Store.state.active -or $script:FnWas -or $script:ActiveGameRunning
    [MemTrim]::Trim(-not $drawing)
    if (-not $again) { Write-Log INFO ("Memory trim: working set {0} -> {1} MB in {2:N0} ms{3}" -f [MemTrim]::WsBeforeMB, [MemTrim]::WsAfterMB, [MemTrim]::LastMs, $(if ($drawing) { ' (no collection: drawing over a game)' } else { '' })) }
}
function Invoke-TickPhase([int]$Phase) {
    $tk = $script:Tk
    switch ($Phase) {
        0 {   # which game runs
            Step-Tick 'process-names'
            $names = Get-RunningProcessNames
            if (-not $script:Headless -and (Test-Path Function:\Invoke-SafetyTick)) { Invoke-SafetyTick $names }   # before anything auto-activates
            $tk.Names = $names
            $fnp = [string]$script:App.FortniteProc; $fnRun = $false   # a plain loop: the pipeline over some 300 names allocated about 1 MB per tick
            foreach ($nm in $names) { if ([string]::Equals([string]$nm, $fnp, [StringComparison]::OrdinalIgnoreCase)) { $fnRun = $true; break } }
            $tk.Running = $fnRun
            Step-Tick 'game-detect'
            if (Test-Path Function:\Invoke-GameDetectTick) { Invoke-GameDetectTick $names }   # active game follows the game that starts (src\app\FirstRun.ps1)
            $game = Find-RunningGame $names
            $tk.Game = $game
            $gameExe = if ($game) { $game.exe } else { '' }
            $s = $script:Store.settings
            if ($null -eq $script:GameWas) {
                # first tick: a game already running when FastConfig opened never triggers anything
                $script:GameWas = $gameExe; Update-ImageShadow
                if ($script:StartupToast) { Show-Toast $script:StartupToast.Text $script:StartupToast.Kind; $script:StartupToast = $null }
                elseif ($script:LegacyMigratedFrom) { Show-Toast (Tx 'Presets imported from your older TryhardSwitch data.') 1 }
                $script:LegacyMigratedFrom = $null
            }
            # Settings > "Activate when the game starts" / "Back to normal when the game closes" (edges only, see Step-AutoSwitch)
            Step-Tick 'auto-switch'
            if ($gameExe) { $script:LastGameExe = $gameExe }
            # Each game's own Automatic options (Get-GameAutoOptions: Get-GameSetting autoActivate / autoRevert, set on the Game
            # page), for the game that starts or the one that closed, under the app-wide switch (Test-AutoDetectGame).
            $master = Test-AutoDetectGame
            $ao = Get-GameAutoOptions (Get-GameIdForExe $(if ($gameExe) { [string]$gameExe } else { [string]$script:LastGameExe }))
            $first = ($null -eq $script:AutoSw.Was)
            # Back to normal only after an activation the app made itself, and not while another Fortnite process is there
            $held = (-not $gameExe) -and [string]$script:LastGameExe -ieq $fnp -and (Test-FortniteFamily $names)
            $auto = Step-AutoSwitch $gameExe ([bool]$script:Store.state.active) ($master -and $ao.Activate) ($master -and $ao.Revert -and (Test-AutoActivation)) $null $held
            # Start with Windows > "When a game starts": the watcher opened FastConfig BECAUSE the game started, so the game already
            # running at the first look is that start (docs\REVIEW-usability-final.md P1-4). Any other first look stays no edge.
            if ($first -and $script:StartedForGame -and $gameExe -and -not $script:Store.state.active -and $master -and $ao.Activate) { $auto = 'activate' }
            if ($first) { $script:StartedForGame = $false }
            if ($script:Headless) { $auto = '' }   # -Shots / tests: never act on the real game
            if ($auto -eq 'activate' -and $game) { Start-AutoGameActivate $game }
            elseif ($auto -eq 'revert') { Stop-AutoGameActivate ([string]$script:LastGameExe) }
            $script:GameWas = $gameExe
            $script:FnWas = $tk.Running -and $script:FortnitePart
            Step-Tick 'recap'
            if (Test-Path Function:\Invoke-RecapTick) { try { Invoke-RecapTick $names } catch { Write-Log WARN "Session recap: $($_.Exception.Message)" } }   # src\app\RecapPage.ps1; nothing while off
        }
        1 {   # crosshair, games page, leftovers, colours
            Step-Tick 'cross-auto'
            Update-CrossAuto   # the crosshair appears with Fortnite and goes away with it
            Step-Tick 'games-status'
            if ($script:CurrentPage -eq 'Games' -and (Test-Path Function:\Update-GamesStatus)) { Update-GamesStatus $tk.Names }
            # in-game resolution waiting for Fortnite to close, leftovers, preset settings queued while the game ran
            Step-Tick 'leftover-gfx'
            if ($script:Store.snapshot -or $script:Store.state.pendingRestore -or $script:Store.state.pendingGfx -or $script:PendingApply) { $m = Resolve-LeftoverGfx; if ($m) { Show-Toast $m 1 } }
            # the stretched screen went back to the Windows mode by itself while the game runs: stretched again (ScreenMode.ps1)
            Step-Tick 'stretch-guard'
            if ($script:StretchGuard.Expect -and $script:Store.state.active) { Invoke-StretchGuardTick }
            # vibrance reset by the driver / wake / a game: looked at every 10 s
            Step-Tick 'vibrance'
            $script:VibTick = ($script:VibTick + 1) % 5
            if ($script:VibTick -eq 0 -and -not $script:Headless -and -not $script:Busy -and $script:Store.state.active -and $script:Cur.mColors) { [void](Repair-Vibrance) }
            # the chosen rendering mode: in Fortnite's file whenever the game is closed
            Step-Tick 'renderer'
            if ($tk.Running) { $script:RendSawGame = $true; $script:RendGoneAt = $null }
            if (-not $script:Headless -and -not $script:Busy) {
                $rr = Sync-RendererChoice
                if ($rr -ne $script:RendLast) { $script:RendLast = $rr; Sync-RendererControls }
            }
            # Windows remet parfois la courbe de gamma a zero (veille, changement de fenetre) : on la reapplique
            # (on a worker thread: SetDeviceGammaRamp can block for a long time inside the display driver)
            Step-Tick 'gamma'
            if ($script:Store.state.active -and (Test-ColoursWithActivate)) { $cv = Get-ColourValues (Get-HeartedProfile $script:Cur); Set-ImageAdjustSoon $cv.Bri $cv.Con $cv.Gam }
        }
        2 { Step-Tick 'perf-tick'; if (Test-Path Function:\Invoke-PerfTick) { Invoke-PerfTick -Part 1 } }   # priority, background apps, Boost
        3 {   # stats overlay numbers, playtime
            Step-Tick 'perf-ui'
            if (Test-Path Function:\Invoke-PerfTick) { Invoke-PerfTick -Part 2 }
            # app levels: a program that starts while Active gets its level, one that was closed gets its volume back
            if (Test-Path Function:\Sync-AppVolume) { Step-Tick 'app-volume'; foreach ($m in @(Sync-AppVolume)) { Write-Log INFO "App volume: $m" } }
            # Session page / playtime (full build only): never counted while the feature is hidden
            Step-Tick 'session-tick'
            $game = $tk.Game
            if ((Test-Feature 'session') -and (Test-Path Function:\Invoke-SessionTick)) { Invoke-SessionTick -Running ($tk.Running -or [bool]$game) -Game $(if ($game) { [string]$game.name } else { '' }) }
        }
        4 {
            # The full Update-Ui (Home rows, notes, module lookups: ~100 ms and 30 MB of garbage in PowerShell) only runs when something
            # it shows changed since the last one; every other change already calls Update-Ui itself (clicks, Sync-*). Cheap inputs only.
            Step-Tick 'mem-trim'
            Invoke-MemoryTrim
            Step-Tick 'update-ui'
            $p = $script:Cur
            $sig = '{0}|{1}|{2}|{3}|{4}|{5}|{6}|{7}|{8}|{9}|{10}|{11}|{12}' -f [bool]$script:Store.state.active, [bool]$script:Busy, [bool]$script:FnWas, [bool]$script:ActiveGameRunning, $(if ($p) { "$($p.name)/$($p.mStretch)/$($p.mColors)/$($p.mGfx)/$($p.mCross)" } else { '' }), $script:CurrentPage, [bool]$script:Form.Visible, [IO.File]::Exists([string]$script:App.IniPath), $(Get-HomeLaunchSig), [bool]$script:ClosedToTray, @($script:Store.games).Count, [bool]$script:Store.settings.stretch, $(if ($script:UI.Tray) { 1 } else { 0 })
            if ($sig -ne $script:TkUiSig) {
                $script:TkUiSig = $sig
                $script:TkUi = $true; try { Update-Ui } finally { $script:TkUi = $false }
            } elseif ($script:ClosedToTray) { [void](Test-QuitAfterTray) }
        }
    }
    Step-Tick ''
}
# Screen guard (Step-StretchGuard, src\core\ScreenMode.ps1): never while an Activate / Back to normal runs or just ended, never headless.
function Invoke-StretchGuardTick {
    if ($script:Headless) { return }
    $g = $script:StretchGuard
    $g.GameName = $(if ($script:FnWas) { 'Fortnite' } else { [string](Get-PlayingGameName) })
    $paused = $g.GaveUp
    # a game just closed and Back to normal is about to follow: not stretched again meanwhile
    $r = Step-StretchGuard (Test-GamePlaying) ([bool]$script:Store.state.active) ([bool]($script:Busy -or (Test-ToggleTooSoon) -or $script:AutoSw.GoneAt)) $null (Test-GameInFront)
    if ($r.Action -eq 'giveup' -or $paused -ne $g.GaveUp) { Update-Ui }   # the one calm line on Home comes / goes
}
# Colour ramp: queued to the GammaWorker thread (latest value wins); synchronous when the native worker is not there.
# The worker writes the REAL screen: only when the display is the real one (a test's fake $script:DisplayIO goes through
# Set-ImageAdjust; the off-screen test windows used to leave a preset's colours on the developer's screen).
function Set-ImageAdjustSoon([int]$Bri, [int]$Con, [int]$Gam) {
    if (('GammaWorker' -as [type]) -and -not $script:GammaSync -and (Test-RealGamma) -and -not $script:Headless) { [GammaWorker]::Apply((Get-ImageDevice), $Bri / 100.0, $Con / 100.0, $Gam / 100.0) }
    else { [void](Set-ImageAdjust $Bri $Con $Gam) }
}

# ---------- Preset parts (what Activate changes) ----------
# Which of the three parts a preset really changes for a game: Stretch (a resolution is set), Colours (not neutral),
# Fortnite graphics (the game has a settings file we write). @{ Stretch; Colors; Gfx }.
function Get-PresetParts($P, [string]$GameId = '') {
    $h = @{ Stretch = $false; Colors = $false; Gfx = $false }
    if (-not $P) { return $h }
    $feat = { param($f) (-not (Test-Path Function:\Test-GameFeature)) -or (Test-GameFeature $f $GameId) }
    $h.Stretch = [bool]([string]$P.res) -and (& $feat 'stretch')
    $h.Colors = ([int]$P.bri -ne 0 -or [int]$P.con -ne 100 -or [int]$P.gam -ne 100 -or [int]$P.vib -gt 0) -and (& $feat 'colours')
    $h.Gfx = [bool](& $feat 'graphics')
    return $h
}
# Are the colours part of Activate right now? One answer for Home, the quick menu, the tick and the live apply.
function Test-ColoursWithActivate { $p = Get-HeartedProfile $script:Cur; return [bool]($p -and $p.mColors) }
function Test-ProfilePartsOn($P) { return [bool]($P -and ($P.mStretch -or $P.mColors -or $P.mGfx)) }
function Test-CurPartsOn { return (Test-ProfilePartsOn $script:Cur) }
# $true when Fortnite's settings file differs from what this preset writes (so "Fortnite graphics" has something to do).
# No file / unreadable = $false: nothing can be written anyway.
function Test-PresetGfxDiffers($P) {
    try {
        if (-not $P -or -not (Test-Path -LiteralPath $script:App.IniPath)) { return $false }
        $lines = Read-IniLines $script:App.IniPath
        return (@(Get-ProfileGfxChanges $P | Where-Object { Test-GfxChangeDiffers $lines $_ }).Count -gt 0)
    } catch { return $false }
}
# A preset was just picked ($script:Cur holds it, $Old = the profile before): each of the three switches keeps the player's
# choice when the old preset could change that part; a part the old preset did not change follows the new preset instead.
function Set-CurPartsKeeping($Old) {
    $c = $script:Cur
    if (-not $c) { return $false }
    if (-not $Old) { return (Set-CurPartsFromPreset) }
    $oh = Get-PresetParts $Old; $nh = Get-PresetParts $c
    $auto = Get-PresetParts $c; if ($auto.Gfx -and -not (Test-PresetGfxDiffers $c)) { $auto.Gfx = $false }
    $c.mStretch = if ($oh.Stretch) { [bool]$Old.mStretch -and $nh.Stretch } else { [bool]$nh.Stretch }
    $c.mColors = if ($oh.Colors) { [bool]$Old.mColors -and $nh.Colors } else { [bool]$nh.Colors }
    $c.mGfx = if ($oh.Gfx) { [bool]$Old.mGfx -and $nh.Gfx } else { [bool]$auto.Gfx }
    $c.mScreen = [bool]($c.mStretch -or $c.mColors)
    return (Test-CurPartsOn)
}
# The working profile's three switches set to what its preset changes. Returns $true when at least one is on.
# Fortnite graphics come on only when the preset's graphics differ from what Fortnite has now (a preset click used to turn
# them on every time, even when Back to normal had left the same quality in place).
function Set-CurPartsFromPreset([string]$GameId = '') {
    if (-not $script:Cur) { return $false }
    $h = Get-PresetParts $script:Cur $GameId
    if ($h.Gfx -and -not (Test-PresetGfxDiffers $script:Cur)) { $h.Gfx = $false }
    $script:Cur.mStretch = $h.Stretch; $script:Cur.mColors = $h.Colors; $script:Cur.mGfx = $h.Gfx
    $script:Cur.mScreen = [bool]($h.Stretch -or $h.Colors)
    return (Test-CurPartsOn)
}

# ---------- 'Keep this resolution?' (manual change from the Screen page) ----------
# Windows-style countdown: 'Keep' within $Seconds, otherwise (or 'Revert', Esc, closing the box) the previous mode comes back.
# Never shown for Activate (preset / in game) and never while headless (-Shots / tests: answers 'keep').
function Show-ScreenKeepDialog([int]$Seconds = 10, [string]$Text = (Tx 'Keep this resolution?')) {
    if ($script:Headless) { return $true }
    [ScreenFade]::Wait()   # the box comes after the fade, not under the black cover
    $f = New-Object ThemedDialog
    $tm = New-Object Windows.Forms.Timer
    $keep = $false
    try {
        # the app's borderless card (same look as Dlg2, src\ui\Extras.cs)
        $f.Text = 'FastConfig'; $f.FormBorderStyle = [Windows.Forms.FormBorderStyle]::None; $f.StartPosition = [Windows.Forms.FormStartPosition]::CenterScreen
        $f.TopMost = $true; $f.ShowInTaskbar = $false; $f.KeyPreview = $true
        $f.ClientSize = New-Object Drawing.Size 440, 164
        $f.BackColor = [Th]::Card; $f.ForeColor = [Th]::Text; $f.Font = [Th]::F(9.5, [Drawing.FontStyle]::Regular)
        $t = New-Object Windows.Forms.Label; $t.Text = $Text; $t.Font = [ThemedDialog]::TitleFont; $t.BackColor = [Th]::Card; $t.SetBounds(22, 18, 396, 26)
        $c = New-Object Windows.Forms.Label; $c.ForeColor = [Th]::Muted; $c.BackColor = [Th]::Card; $c.SetBounds(22, 54, 396, 40)
        $yes = New-Object TButton; $yes.Text = (Tx 'Keep' -C screen); $yes.Primary = $true; $yes.SetBounds(308, 110, 110, 36); $yes.TabIndex = 0
        $no = New-Object TButton; $no.Text = (Tx 'Revert' -C screen); $no.SetBounds(190, 110, 110, 36); $no.TabIndex = 1
        [void]$f.Controls.AddRange(@($t, $c, $yes, $no))
        $st = @{ Left = [Math]::Max(3, $Seconds); Down = $false }
        $yes.Add_Click({ $f.DialogResult = [Windows.Forms.DialogResult]::Yes }.GetNewClosure())
        $no.Add_Click({ $f.DialogResult = [Windows.Forms.DialogResult]::No }.GetNewClosure())
        # Esc reverts. Enter / Space count only when pressed in this box: the key that picked the resolution is still going
        # up when it opens, and must never answer 'Keep' by itself.
        $f.Add_KeyDown({ param($s, $e) if ($e.KeyCode -eq 'Escape') { $s.DialogResult = [Windows.Forms.DialogResult]::No } elseif (($e.KeyCode -eq 'Return' -or $e.KeyCode -eq 'Space') -and -not $e.Alt) { $st.Down = $true } }.GetNewClosure())
        $f.Add_KeyUp({ param($s, $e) if (($e.KeyCode -eq 'Return' -or $e.KeyCode -eq 'Space') -and -not $st.Down) { $e.Handled = $true } }.GetNewClosure())
        $f.Add_Shown({ $f.Activate(); [void]$yes.Focus() }.GetNewClosure())
        $count = Tx 'Going back to your previous resolution in {0} s if you do nothing.'   # formatted in the closure (it does not see Tx)
        $c.Text = $count -f $st.Left
        $tm.Interval = 1000
        $tm.Add_Tick({
            $st.Left = $st.Left - 1
            if ($st.Left -le 0) { $tm.Stop(); $f.DialogResult = [Windows.Forms.DialogResult]::No; $f.Close() }
            else { $c.Text = $count -f $st.Left }
        }.GetNewClosure())
        $tm.Start()
        $keep = ($f.ShowDialog() -eq [Windows.Forms.DialogResult]::Yes)
    } catch { Write-Log WARN "Keep resolution dialog: $($_.Exception.Message)"; $keep = $false }
    finally { try { $tm.Stop(); $tm.Dispose() } catch { }; try { $f.Dispose() } catch { } }
    return $keep
}

# The user changed the resolution / refresh rate on the Screen page. While Tryhard mode is on with a stretched screen the new mode
# is applied now and confirmed; otherwise it is only saved in the preset (applied on Activate, no question there).
function Invoke-ScreenManualAfterChange {
    if ($script:Busy -or $script:Loading -or $script:Headless) { return }
    if (-not $script:Store.state.active -or -not $script:Cur -or -not $script:Cur.res -or -not [bool]$script:Cur.mStretch) { return }
    $script:Busy = $true
    try {
        $r = Invoke-ScreenManualApply $script:Cur (Test-PresetStretchFill $script:Cur)
        Show-Toast $r.Message $(if ($r.Kept) { 1 } else { 0 })
    } catch { Write-Log ERROR "Manual screen change: $($_.Exception.ToString())" }
    finally { $script:Busy = $false; Update-Ui }
}

# ---------- Activate: modules + PC boost, and the way back ----------
# The app-wide auto-switch (Settings / Games page switch, settings.autoDetectGame). With -GameId: that switch AND the game's
# own 'Activate when it starts' (Get-GameSetting autoActivate). The tick asks Get-GameAutoOptions for the game itself.
function Test-AutoDetectGame([string]$GameId = '') {
    $s = $script:Store.settings
    $on = if (-not $s -or -not $s.PSObject.Properties['autoDetectGame']) { $true } else { ConvertTo-FlagBool $s.autoDetectGame $true }
    if (-not $on -or -not $GameId) { return [bool]$on }
    return [bool](Get-GameSetting $GameId 'autoActivate')
}

# Stretch to fill (true) or black bars (false) for a preset: its own stretchMode, else the global settings.stretch.
function Test-PresetStretchFill($P) {
    $g = [bool]$script:Store.settings.stretch
    if (Test-Path Function:\Get-PresetStretch) { return [bool](Get-PresetStretch $P $g) }
    return $g
}
# Settings > Auto-activate switched on while every game has its own switch off would do nothing: those come back on.
function Repair-AutoDetectChoice {
    if (-not (Test-Path Function:\Get-SelectedGameIds)) { return }
    $ids = @(@(Get-SelectedGameIds) + @(@($script:Store.settings.gameProfiles) | Where-Object { Test-ListOnlyProfile $_ } | ForEach-Object { [string]$_.id }) | Where-Object { $_ } | Select-Object -Unique)
    if (@($ids | Where-Object { Get-GameSetting $_ 'autoActivate' }).Count) { return }
    foreach ($id in $ids) { [void](Set-GameSetting $id 'autoActivate' $true) }
}
# The active game's launch options as a short string (tick signature: the Home hero line follows a change).
function Get-HomeLaunchSig {
    $gid = Get-ActiveGameId
    return "$gid/$(Get-GameSetting $gid 'launchAfter')/$(Get-GameSetting $gid 'launchDelay')"
}

# Switches on the on-screen modules of the active game (its own list, Get-GameSetting 'withModules') and, when the preset has
# the PC boost row on, the recommended Boost tweaks. ONLY what was off is switched on and written to settings.modulesMemo
# ('activated' = module ids, 'boostKeys' = boost tweaks), so Back to normal puts back exactly that and keeps what the player
# already had on. Returns messages for the toast.
function Start-ActivateModules([string]$GameId = '') {
    $msgs = New-Object Collections.Generic.List[string]
    try {
        $done = New-Object Collections.Generic.List[string]
        $back = @(Get-ModuleMemoList 'restore')   # what the last Back to normal switched off
        foreach ($id in @(@(Get-GameSetting $GameId 'withModules') + $back | Where-Object { $_ } | Select-Object -Unique)) {
            if (-not (Test-ModuleHasMaster $id) -or -not (Test-ModuleAvailable $id) -or -not (Test-HomeHeart $id $GameId)) { continue }
            if (Get-ModuleActive $id) { continue }   # already on before Activate: stays, and is never switched off by Back to normal
            $why = if (Test-Path Function:\Get-SafetyModuleReason) { Get-SafetyModuleReason $id } else { '' }
            $script:SafetyKeepState = [bool]$why
            try { $r = Set-ModuleActive $id $true } finally { $script:SafetyKeepState = $false }
            if ($why) { $msgs.Add((Tx '{0}: {1}' -C toast (Tx ([string](Get-Module $id).Title)) $why)) }
            if ($r.Active) { $done.Add($id) } else { $msgs.Add((Tx '{0}: {1}' -C toast (Tx ([string](Get-Module $id).Title)) $r.Message)) }
        }
        $all = @(@(Get-ModuleMemoList 'activated') + @($done) | Select-Object -Unique)
        Set-ModProp (Get-ModuleMemo) 'activated' $all
        Set-ModProp (Get-ModuleMemo) 'restore' @()
        Save-Store
        $shown = @($done | Where-Object { -not ((Test-Path Function:\Get-SafetyModuleReason) -and (Get-SafetyModuleReason $_)) })
        if ($shown.Count) { $msgs.Add((Tx '{0} on' ((@($shown | ForEach-Object { Tx ([string](Get-Module $_).Title) })) -join ', '))) }
        foreach ($m in @(Start-ActivateBoost)) { $msgs.Add($m) }
    } catch { Write-Log WARN "Activate modules: $($_.Exception.Message)" }
    return $msgs.ToArray()
}
# The preset's PC boost part: the recommended Boost tweaks that are off go on, remembered in modulesMemo.boostKeys.
# Also called when the Home PC boost row is switched on while Active.
function Start-ActivateBoost {
    # 0.9.2: the PC boost modules are armed one by one by Start-ActivateModules (src\core\BoostModules.ps1); nothing is armed here
    # any more. Kept (empty) for the callers and for the 'boostKeys' memo of an older Activate that Stop-ActivateBoost still undoes.
    return @()
}
# Puts back the Boost tweaks Activate switched on (modulesMemo.boostKeys) and forgets them. Returns messages.
function Stop-ActivateBoost {
    $msgs = @()
    try {
        $keys = @(Get-ModuleMemoList 'boostKeys')
        if (-not $keys.Count) { return $msgs }
        $off = $false
        if (Test-Path Function:\Set-BoostSetting) {
            foreach ($k in $keys) { if ($script:BoostTweaks -and $script:BoostTweaks.Contains($k)) { Set-BoostSetting $k $false; $off = $true } }
            if (-not $script:Headless) { [void](Update-BoostNow) }
        }
        Set-ModProp (Get-ModuleMemo) 'boostKeys' @()
        Save-Store
        if ($off) { $msgs += (Tx 'PC boost off') }
    } catch { Write-Log WARN "Back to normal, PC boost: $($_.Exception.Message)" }
    return $msgs
}

# Back to normal for the modules: every on-screen module goes off (Stop-ScreenModules, src\core\Modules.ps1), anything else
# Activate switched on too, the boost tweaks come back. Returns messages.
function Stop-ActivateModules {
    $msgs = New-Object Collections.Generic.List[string]
    try {
        $ids = @(Get-ModuleMemoList 'activated'); $keys = @(Get-ModuleMemoList 'boostKeys')
        $script:CrossPreviewUntil = 0
        $off = New-Object Collections.Generic.List[string]
        foreach ($id in @(Stop-ScreenModules)) { $off.Add((Tx ([string](Get-Module $id).Title))) }
        foreach ($id in @(Get-ScreenModulesOn | Where-Object { -not (Test-AlwaysOn $_) })) { $msgs.Add((Tx '{0} couldn''t be switched off' (Tx ([string](Get-Module $id).Title)))) }
        foreach ($id in @($ids | Where-Object { $script:ScreenModuleIds -notcontains $_ })) {
            if (-not (Test-ModuleHasMaster $id) -or -not (Get-ModuleActive $id)) { continue }
            $r = Set-ModuleActive $id $false
            if ($r.Active) { $msgs.Add((Tx '{0} couldn''t be switched off' (Tx ([string](Get-Module $id).Title)))) } else { $off.Add((Tx ([string](Get-Module $id).Title))) }
        }
        Set-ModProp (Get-ModuleMemo) 'activated' @()
        Save-Store
        if ($off.Count) { $msgs.Add((Tx '{0} off' ($off -join ', '))) }
        foreach ($m in @(Stop-ActivateBoost)) { $msgs.Add($m) }
        Sync-AlwaysOn
    } catch { Write-Log WARN "Back to normal, modules: $($_.Exception.Message)" }
    return $msgs.ToArray()
}

# What Back to normal does, in plain words: the ONLY place that says it (Home footer, docs\REORG-PLAN.md 5.1 rule 8).
# Now: what Activate really changed (state, snapshot, memo). -Preview (Home while Normal): what it would undo after Activate
# with the selected preset ('' when Activate would change nothing).
function Get-BackToNormalText([switch]$Preview) {
    $memoOff = @(Get-ModuleMemoList 'activated' | ForEach-Object { $m = Get-Module $_; if ($m) { Tx ([string]$m.Title) } })
    $memoBoost = @(Get-ModuleMemoList 'boostKeys').Count -gt 0
    if ($Preview -and -not $script:Store.state.active -and -not $memoOff.Count -and -not $memoBoost) {
        $p = $script:Cur; if (-not $p) { return '' }
        $gid = Get-ActiveGameId
        $gfx = [bool]$p.mGfx -and ((-not (Test-Path Function:\Test-GameFeature)) -or (Test-GameFeature 'graphics'))
        $parts = [bool]($p.mStretch -or $p.mColors -or $gfx)
        $off = @(@(@(Get-GameSetting $gid 'withModules') + @(Get-ModuleMemoList 'restore') + @(Get-ScreenModulesOn) | Where-Object { $_ } | Select-Object -Unique) | Where-Object { (Test-ModuleHasMaster $_) -and (Test-ModuleAvailable $_) } | ForEach-Object { Tx ([string](Get-Module $_).Title) })
        if (-not $parts -and -not $off.Count) { return '' }
        if (-not $parts) { return (Tx 'Back to normal switches off {0}.' ($off -join ', ')) }
        if ($off.Count) { return (Tx 'Back to normal restores all of it and switches off {0}.' ($off -join ', ')) }
        return (Tx 'Back to normal restores all of it.')
    }
    $screen = [bool]$script:Store.state.active
    $fn = @(@($script:Store.snapshot) | Where-Object { $_ }).Count -gt 0
    $off = @(@($memoOff) + @(Get-ScreenModulesOn | Where-Object { -not (Test-AlwaysOn $_) } | ForEach-Object { Tx ([string](Get-Module $_).Title) }) | Select-Object -Unique); if ($memoBoost) { $off += (Tx 'PC boost') }
    $list = $off -join ', '
    if ($screen -and $fn) {
        if ($off.Count) { return (Tx 'Back to normal restores your screen and colours and the Fortnite settings, and switches off {0}.' $list) }
        return (Tx 'Back to normal restores your screen and colours and the Fortnite settings.')
    }
    if ($screen) {
        if ($off.Count) { return (Tx 'Back to normal restores your screen and colours, and switches off {0}.' $list) }
        return (Tx 'Back to normal restores your screen and colours.')
    }
    if ($fn) {
        if ($off.Count) { return (Tx 'Back to normal restores the Fortnite settings, and switches off {0}.' $list) }
        return (Tx 'Back to normal restores the Fortnite settings.')
    }
    if ($off.Count) { return (Tx 'Back to normal switches off {0}.' $list) }
    return (Tx 'Nothing to put back.')
}

# ---------- Auto game detection: a configured game starts -> its preset is activated; it closes -> Back to normal ----------
# Called by phase 0 of the 2 s tick with the entry of settings.games (cached process names, never Get-Process here). Quiet: no progress
# card over the game, the game is never closed or launched. Setting 'autoDetectGame' (Settings / Games page).
$script:PreGameId = ''
# Opened by the Start with Windows game watcher (src\app\StartupWatcher.ps1 sets FASTCONFIG_FROM_GAME for the app it starts): the
# game seen at the first tick is the start that opened us. Read once and cleared, so nothing this process starts inherits it.
$script:StartedForGame = [bool]$env:FASTCONFIG_FROM_GAME
if ($env:FASTCONFIG_FROM_GAME) { Remove-Item Env:\FASTCONFIG_FROM_GAME -ErrorAction SilentlyContinue }
function Start-AutoGameActivate($Game) {
    if (-not $Game) { return }
    $name = [string]$Game.name
    try {
        $script:PreGameProfile = $null; $script:PreGameId = ''
        $prev = ConvertTo-Profile $script:Cur
        $gid = Get-GameIdForExe ([string]$Game.exe)
        $act = Get-ActiveGameId
        if ($gid -and $gid -ne $act -and @(Get-SelectedGameIds) -contains $gid) { if (Switch-ActiveGame $gid -Quiet) { $script:PreGameId = $act } }
        $preset = Get-GamePresetProfile $Game   # a preset chosen for it in the Games list wins over the game's last preset
        if ($preset) { $script:PreGameProfile = $prev; $script:Cur = $preset; Save-Working; Sync-UiFromProfile; Refresh-PresetList }
        # the parts and modules of the game that started, which is not always the active one (never Fortnite's graphics for it)
        $target = if ($gid) { $gid } else { New-CustomGameId ([string]$Game.exe) }
        if (-not $target) { $target = Get-ActiveGameId }
        $h = Get-PresetParts $script:Cur $target
        if (-not (($script:Cur.mStretch -and $h.Stretch) -or ($script:Cur.mColors -and $h.Colors) -or ($script:Cur.mGfx -and $h.Gfx))) {
            # nothing switched on for this game yet: what the preset changes there (the switches come back when it closes)
            if (-not $script:PreGameProfile) { $script:PreGameProfile = $prev }
            [void](Set-CurPartsFromPreset $target)
        }
        $script:LastActivate = $null
        Invoke-UiActivate -Quiet -GameId $target
        $script:AutoActive = [bool]$script:Store.state.active
        if ($script:AutoActive) {
            $script:Store.state | Add-Member -NotePropertyName autoActive -NotePropertyValue $true -Force; Save-Store
            # the game already runs: its in-game resolution and graphics only change at its next start (they are queued), say so
            $la = $script:LastActivate
            $pn = Get-PresetLabel ([string]$script:Cur.name)
            $t = Tx '{0} detected. {1} is active.' $name $pn
            if ($la -and $la.RestartNeeded) { $t = Tx '{0} detected. Screen and colours on. Graphics apply next launch.' $name }
            elseif ($la -and -not $la.Ok) { $t = Tx '{0} detected. {1} is active, with warnings.' $name $pn }
            if ($la -and $la.GameScreenHint) { $t += ' ' + $la.GameScreenHint }
            Show-Toast $t $(if ($la -and -not $la.Ok) { 2 } else { 1 })
        } else { $script:PreGameProfile = $null }
    } catch { Write-Log ERROR "Auto game activate: $($_.Exception.ToString())" }
}

function Stop-AutoGameActivate([string]$Exe) {
    $g = Find-Game $Exe
    $name = if ($g) { [string]$g.name } else { Get-GameDisplayName $Exe }
    try {
        # the player took over since the auto activation (Activate / Back to normal by hand): their preset stays
        if ($script:Store.state.active -and -not (Test-AutoActivation)) { $script:PreGameProfile = $null; $script:PreGameId = ''; $script:AutoActive = $false; return }   # a manual Activate is never reverted by itself
        if (-not $script:AutoActive -and -not $script:Store.state.active) { $script:PreGameProfile = $null; $script:PreGameId = '' }
        # screen, colours, modules, boost; Fortnite's values too, unless it activates by itself (kept for the next launch)
        if ($script:Store.state.active) { Invoke-UiDeactivate -Quiet -KeepGame:(Test-GameKeepWanted) }
        if ($script:PreGameId) { $id = $script:PreGameId; $script:PreGameId = ''; [void](Switch-ActiveGame $id -Quiet) }
        elseif ($script:PreGameProfile) { $script:Cur = $script:PreGameProfile; Save-Working; Sync-UiFromProfile; Refresh-PresetList }
        $script:PreGameProfile = $null; $script:AutoActive = $false
        Show-Toast $(if (Test-GameKept) { Tx '{0} closed. Screen back to normal, Fortnite keeps its settings.' $name } else { Tx '{0} closed. Back to normal.' $name }) 0
        Update-Ui
    } catch { Write-Log ERROR "Auto game revert: $($_.Exception.ToString())" }
}

# ---------- Fermeture ----------
# Every window this process still shows besides the main one: crosshair, input overlays, stats, decor, alerts, notices,
# quick menu. Last safety net when quitting (and after a module is turned off): nothing may stay on screen.
function Close-AllOverlayWindows {
    $n = 0
    $forms = @(); try { $forms = @([Windows.Forms.Application]::OpenForms | ForEach-Object { $_ }) } catch { }
    foreach ($f in $forms) {
        if (-not $f -or $f.IsDisposed -or [object]::ReferenceEquals($f, $script:Form)) { continue }
        try { $f.Hide() } catch { }
        try { $f.Close() } catch { }
        try { if (-not $f.IsDisposed) { $f.Dispose() } } catch { }
        $n++
    }
    return $n
}
# A module turned Off: ITS OWN windows go now, whatever the page code did (Set-ModuleActive, src\core\Modules.ps1).
# Never every window of the process (Close-AllOverlayWindows is for quitting): the other modules keep theirs.
function Close-ModuleLeftovers([string]$Id) {
    try {
        switch ($Id) {
            'crosshair' { if (-not $script:Cur.mCross) { Hide-Crosshair } }
            'overlays' { $script:OverForced = $false; if ($script:OverEdit -and (Test-Path Function:\Set-OverlayEdit)) { Set-OverlayEdit $false }; if (Test-Path Function:\Close-InputOverlays) { Close-InputOverlays } }
            'stats' { $script:StatsEdit = $false; if (Test-Path Function:\Hide-PerfOverlay) { Hide-PerfOverlay } }
            'decor' {
                # the item windows only: the renderers stay, the page tiles and the big preview still draw from them (and the
                # decoded pictures stay cached); Close-DecorWindows (quit) disposes them
                if (Test-Path Function:\Close-DecorWindow) {
                    $script:DecorEdit = $false
                    if (Test-Path Function:\Stop-DecorPreview) { Stop-DecorPreview -NoUpdate }
                    if (('DecorMoveKeys' -as [type]) -and [DecorMoveKeys]::Running) { [DecorMoveKeys]::Stop() }
                    foreach ($k in @($script:DecorWins.Keys)) { Close-DecorWindow $k }
                }
            }
            'nowplaying' { if (Test-Path Function:\Stop-NowPlaying) { Stop-NowPlaying } }
            'mic' { if (Test-Path Function:\Stop-MicOverlay) { Stop-MicOverlay } }
            'recap' { if (Test-Path Function:\Close-RecapCard) { Close-RecapCard } }
            'optimization' { if (Test-Path Function:\Close-OptAlertWindow) { Close-OptAlertWindow } }
        }
    } catch { Write-Log WARN "Module $Id off, windows: $($_.Exception.Message)" }
}

# ---------- ONE reconcile: what is on screen = what the module state says ----------
# State per master module (src\core\Modules.ps1): enabled (in use) -> active (Get-ModuleActive, read from the module's own
# switches, never a separate flag) -> visible now (active AND the module's own rule: only while playing, edit mode...).
# Every path (pill click, Activate all, master Activate, only-while-playing tick, quit, preset change, Back to normal)
# ends here: Sync-ModuleWindows closes the windows of every module that is not active, and refreshes the ones that are.
# Get-ModuleWindowsShown says what is really on screen (tests assert it matches the state).
function Get-ModuleWindowsShown([string]$Id) {
    $n = 0
    $vis = { param($w) [bool]($w -and -not $w.IsDisposed -and $w.Visible) }
    switch ($Id) {
        'crosshair' { if (& $vis $script:Overlay) { $n++ } }
        'overlays' { foreach ($w in @($script:OverWins.Values)) { if (& $vis $w) { $n++ } } }
        'stats' { if (& $vis $script:PerfOverlay) { $n++ } }
        'decor' { foreach ($w in @($script:DecorWins.Values)) { if (& $vis $w) { $n++ } } }
        'nowplaying' { if ($script:Np -and (& $vis $script:Np.Win)) { $n++ } }
        'mic' { if ($script:Mic -and (& $vis $script:Mic.Win)) { $n++ } }
        'optimization' { if ((Get-Variable OptAlertWin -Scope Script -ErrorAction SilentlyContinue) -and (& $vis $script:OptAlertWin)) { $n++ } }
    }
    return $n
}
# Timers a module keeps running (own timers only; the shared 2 s tick is not counted).
function Get-ModuleTimersRunning([string]$Id) {
    $n = 0
    switch ($Id) {
        'crosshair' { if ($script:CrossPreviewTimer -and $script:CrossPreviewTimer.Enabled) { $n++ } }
        'stats' { if ($script:PerfFpsTimer -and $script:PerfFpsTimer.Enabled) { $n++ } }
        'nowplaying' { if ($script:Np -and $script:Np.Timer -and $script:Np.Timer.Enabled) { $n++ } }
        'mic' { if ($script:Mic -and $script:Mic.Timer -and $script:Mic.Timer.Enabled) { $n++ } }
    }
    return $n
}
# Watchdog (every 2 s, from the app's own tick): a timer that must run but is stopped starts again, so overlays never
# freeze for good. The shared overlay animation timer (C# OverlayTicker: every overlay + the rainbow clock) restarts itself;
# the PowerShell-side timers (FPS reader, Now playing, crosshair preview) are restarted when their module needs them.
$script:WatchdogRestarts = 0
function Invoke-TimerWatchdog {
    try {
        if (('OverlayTicker' -as [type]) -and [OverlayTicker]::Watchdog()) { $script:WatchdogRestarts++; Write-Log WARN 'Overlay timer was stopped: restarted by the watchdog' }
        if ($script:PerfFpsTimer -and -not $script:PerfFpsTimer.Enabled -and (Test-FpsHelperOn) -and (Get-PerfOptions).ShowFps) { $script:PerfFpsTimer.Start(); $script:WatchdogRestarts++ }
        if ($script:Np -and $script:Np.Started -and $script:Np.Timer -and -not $script:Np.Timer.Enabled) { $script:Np.Timer.Start(); $script:WatchdogRestarts++ }
        if (($script:CrossPreviewUntil -or $script:CrossMatchUntil) -and $script:CrossPreviewTimer -and -not $script:CrossPreviewTimer.Enabled) { $script:CrossPreviewTimer.Start(); $script:WatchdogRestarts++ }
    } catch { }
}
function Sync-ModuleWindows([string[]]$Ids = @()) {
    $list = if ($Ids.Count) { @($Ids) } else { @(Get-StoreModules | Where-Object { $_.Master } | ForEach-Object { $_.Id }) }
    foreach ($id in $list) {
        try {
            if (-not (Test-ModuleHasMaster $id)) { continue }
            if (-not (Get-ModuleActive $id)) { Close-ModuleLeftovers $id; continue }
            switch ($id) {
                'crosshair' { Update-CrossAuto -Force }
                'overlays' { if (Test-Path Function:\Update-OverlayWindows) { Update-OverlayWindows } }
                'stats' { if (Test-Path Function:\Update-PerfUi) { Update-PerfUi -Force } }
                'decor' { if (Test-Path Function:\Update-DecorWindows) { Update-DecorWindows } }
                'nowplaying' { if (Test-Path Function:\Update-NowPlaying) { Update-NowPlaying } }
                'mic' { if (Test-Path Function:\Update-MicOverlay) { Update-MicOverlay } }
            }
        } catch { Write-Log WARN "Sync-ModuleWindows $id : $($_.Exception.Message)" }
    }
    try { [void](Save-ModuleActiveRecord) } catch { }
}

# Back to normal with no question and no progress card, for an exit that cannot be refused (Windows shutting down, Task
# Manager) or that the emergency reset asked for. $true when nothing is left applied. With Fortnite's auto-activate on, its
# settings are kept for the next launch; -Full (emergency reset) restores them too.
function Invoke-ExitRestore([switch]$Full) {
    if ($script:Busy) { return $false }   # mid-change: the run marker stays, the next start offers the recovery
    $ok = $true
    try {
        if ($Full) { Reset-RendererChoice }   # emergency reset: the original rendering mode goes back with the rest
        if ($script:Store.state.active) {
            $before = Get-SystemState
            if (Test-Path Function:\Restore-QuickColours) { Restore-QuickColours }
            $r = Invoke-Deactivate @{ ConfirmRestart = { $false } } -KeepGame:((-not $Full) -and (Test-GameKeepWanted))
            $ok = [bool]$r.Ok
            if (Test-Path Function:\Stop-PerfSession) { [void](Stop-PerfSession) }
            [void](Stop-ActivateModules)
            [void](Add-HistoryChange 'deactivate' (Tx 'Back to normal (quit)') $before)
        } elseif ((Test-Path Function:\Test-PerfSnapshot) -and (Test-PerfSnapshot)) { [void](Stop-PerfSession) }
    } catch { $ok = $false; Write-Log ERROR "Exit restore: $($_.Exception.ToString())" }
    try {
        if ($Full -and (Test-GameKeptFlag)) { Set-GameKept $false; Clear-PendingGfx }
        if (-not $script:Store.state.active -and $script:Store.snapshot) { [void](Resolve-LeftoverGfx); if ($script:Store.state.pendingRestore -and (Test-FortniteRunning)) { [void](Start-RestoreWatcher) } }
    } catch { Write-Log WARN "Exit restore, game settings: $($_.Exception.Message)" }
    Flush-StoreSave
    return ($ok -and -not $script:Store.state.active)
}

# Start work left for after the window is up (TryhardSwitch.ps1 fills $script:LateStart): one step per tick, so the window
# stays responsive in between. Nothing once the app is quitting.
function Start-LateStart {
    if ($script:LateTimer -or -not $script:LateStart -or -not $script:LateStart.Count) { return }
    $script:LateTimer = New-Object Windows.Forms.Timer; $script:LateTimer.Interval = 15
    $script:LateTimer.Add_Tick({ Step-LateStart })
    $script:LateTimer.Start()
}
function Step-LateStart {
    if ($script:Quitting) { $script:LateStart.Clear() }
    if ($script:LateStart.Count) { $step = $script:LateStart.Dequeue(); try { & $step } catch { Write-Log WARN "Start: $($_.Exception.Message)" } }
    if (-not $script:LateStart.Count -and $script:LateTimer) { $script:LateTimer.Stop(); $script:LateTimer.Dispose(); $script:LateTimer = $null }
}

# Listener of a second launch (Get-ShowSignalName, src\core\Recovery.ps1): the window comes back, from the tray too.
# $false while quitting: the second launch then waits for this one to end and starts normally.
function Start-ShowRequestListener {
    try {
        [ShowSignal]::Listen((Get-ShowSignalName), $script:Form, [Func[bool]] {
                if ($script:Quitting) { return $false }
                try { Show-MainWindow } catch { Write-Log WARN "Second launch: $($_.Exception.Message)" }
                return $true
            })
    } catch { Write-Log WARN "Second launch listener: $($_.Exception.Message)" }
}

# Listener of the emergency reset (Stop-RunningApp, src\core\Recovery.ps1).
function Start-EmergencyResetListener {
    try {
        $script:ResetRequest = New-ResetRequestEvent
        $t = New-Object Windows.Forms.Timer; $t.Interval = 500; $t.Add_Tick({ [void](Step-EmergencyResetRequest) }); $t.Start()
        $script:UI.ResetTimer = $t
    } catch { Write-Log WARN "Emergency reset listener: $($_.Exception.Message)" }
}
function Step-EmergencyResetRequest {
    if (-not $script:ResetRequest -or $script:Quitting -or $script:Busy -or -not $script:ResetRequest.WaitOne(0)) { return $false }
    Write-Log INFO 'Emergency reset asked: back to normal and quit'
    if ($script:UI.ResetTimer) { $script:UI.ResetTimer.Stop() }
    [void](Invoke-ExitRestore -Full)
    Invoke-UiQuit $true   # every overlay closes; nothing of this instance is saved after the reset
    return $true
}

# -NoClose: the window is already closing (called from its FormClosing handler).
function Invoke-UiQuit([bool]$Force = $false, [switch]$NoClose) {
    if ($script:Quitting) { return }
    if (-not $Force -and $script:Busy) { return }   # tray Quit while Activate / Back to normal runs: never torn down mid-change
    if (-not $Force -and $script:Store.state.active) {
        $c = [Dlg2]::Choice($script:Form, (Tx 'FastConfig is active'), (Tx 'Put everything back to normal before quitting?'), @((Tx 'Cancel'), (Tx 'Quit as it is'), (Tx 'Back to normal and quit')), 2, -1)
        if ($c -le 0) { return }
        if ($c -eq 2) {
            $before = Get-SystemState
            if (Test-Path Function:\Restore-QuickColours) { Restore-QuickColours }
            $null = Invoke-Deactivate @{ ConfirmRestart = { $false } }   # screen, colours + in-game resolution (queued to the hidden watcher if Fortnite is open)
            if (Test-Path Function:\Stop-PerfSession) { [void](Stop-PerfSession) }
            [void](Stop-ActivateModules)
            [void](Add-HistoryChange 'deactivate' (Tx 'Back to normal (quit)') $before)
        }
    }
    # in-game resolution still waiting for Fortnite to close: make sure the hidden helper does it once FastConfig is gone
    if (-not $script:Store.state.active -and $script:Store.snapshot) { try { [void](Resolve-LeftoverGfx); if ($script:Store.state.pendingRestore -and (Test-FortniteRunning)) { [void](Start-RestoreWatcher) } } catch { } }
    $script:Quitting = $true
    # each step on its own: one that fails never keeps the others (or the window) from closing
    $steps = @(
        { Flush-StoreSave }
        { if ($script:PcScanTimer) { $script:PcScanTimer.Stop(); $script:PcScanTimer.Dispose(); $script:PcScanTimer = $null } }   # a PC scan still running
        { if ($script:PcScanJob) { $j = $script:PcScanJob; $script:PcScanJob = $null; try { [void]$j.Ps.BeginStop($null, $null) } catch { } } }
        { Clear-RunMarker }   # clean exit: no crash-recovery prompt next time
        { Hide-Crosshair }
        { if (Test-Path Function:\Close-InputOverlays) { Close-InputOverlays } }
        { if (Test-Path Function:\Close-DecorWindows) { Close-DecorWindows } }
        { if (Test-Path Function:\Stop-NowPlaying) { Stop-NowPlaying } }
        { if (Test-Path Function:\Save-RecapData) { Save-RecapData } }   # the session being watched goes on at the next start
        { if (Test-Path Function:\Stop-CaptureAll) { Stop-CaptureAll } }   # a recording under way is closed into a playable file
        { if (Test-Path Function:\Close-PerfOverlay) { Close-PerfOverlay } }       # also the FPS helper process
        { if (Test-Path Function:\Close-SessionOverlay) { Close-SessionOverlay } }  # also saves the playtime
        { if (Test-Path Function:\Stop-QuickMenu) { Stop-QuickMenu } }             # menu, its hotkeys, notices
        # mode deja normal mais reglages de l'optimiseur encore appliques (ex. retour par le raccourci clavier) : on les remet
        { if ((Test-Path Function:\Test-PerfSnapshot) -and (Test-PerfSnapshot) -and -not $script:Store.state.active) { [void](Stop-PerfSession) } }
        { if ($script:Overlay -and -not $script:Overlay.IsDisposed) { $script:Overlay.Close(); $script:Overlay.Dispose() }; $script:Overlay = $null }
        { if ($script:UI.Hotkey) { $script:UI.Hotkey.Dispose() } }
        { [void](Close-AllOverlayWindows) }   # anything left (alerts, notices, previews)
        { if ($script:UI.Tray) { $script:UI.Tray.Visible = $false; $script:UI.Tray.Dispose() } }
    )
    foreach ($st in $steps) { try { & $st } catch { try { Write-Log WARN "Quit: $($_.Exception.Message)" } catch { } } }
    if (-not $NoClose) {
        try { foreach ($tm in @($script:UI.Tick, $script:UI.Slice, $script:UI.Prebuild)) { if ($tm) { $tm.Stop() } } } catch { }   # the animation pumps messages: no tick brings anything back
        try { [Intro]::Close($script:Form, $true) } catch { }
        try { $script:Form.Close() } catch { }
    }
}

# ---------- Support tools: diagnostics export and uninstall ----------
# One text file on the Desktop (version, system, settings, last log lines) to send with a bug report.
function Invoke-ExportDiagnostics {
    try {
        $lines = New-Object Collections.Generic.List[string]
        # the support file stays English
        $lines.Add("FastConfig diagnostics - $(Get-Date -Format 'yyyy-MM-dd HH:mm')")   # i18n-ok
        $lines.Add("Version: $($script:App.VersionLabel)")   # i18n-ok
        $lines.Add("Windows: $([Environment]::OSVersion.VersionString)  PowerShell: $($PSVersionTable.PSVersion)")   # i18n-ok
        $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds
        $lines.Add("Primary screen: $($b.Width)x$($b.Height)")   # i18n-ok
        if ($script:FortnitePart) { $lines.Add("Fortnite settings file found: $(Test-Path -LiteralPath $script:App.IniPath)   Fortnite running: $(Test-FortniteRunning)") }   # i18n-ok
        $lines.Add("Active: $([bool]$script:Store.state.active)   pending restore: $([bool]$script:Store.state.pendingRestore)")   # i18n-ok
        $lines.Add("Presets: $((@(Get-Presets) | ForEach-Object { $_.name }) -join ', ')")   # i18n-ok
        $lines.Add('')
        $lines.Add('--- Settings ---')   # i18n-ok
        $lines.Add((ConvertTo-Json -InputObject $script:Store.settings -Depth 4 -Compress))
        $lines.Add('')
        $lines.Add('--- Last log lines ---')   # i18n-ok
        if (Test-Path -LiteralPath $script:App.LogFile) { foreach ($l in @(Get-Content -LiteralPath $script:App.LogFile -Tail 200)) { $lines.Add([string]$l) } } else { $lines.Add('(log is empty)') }   # i18n-ok
        $desk = [Environment]::GetFolderPath('Desktop')
        $out = Join-Path $desk ("FastConfig-diagnostics-{0:yyyyMMdd-HHmm}.txt" -f (Get-Date))
        [IO.File]::WriteAllText($out, ($lines -join "`r`n"), (New-Object Text.UTF8Encoding $true))
        Start-Process explorer.exe "/select,`"$out`""
        Show-Toast (Tx 'Diagnostics saved on the Desktop. Read it before sharing: the log can contain file paths.') 1
    } catch { Write-Log ERROR "Diagnostics: $($_.Exception.Message)"; Show-Toast (Tx 'Could not write the diagnostics file') 2 }
}

# Puts everything back to normal, removes the Windows startup entry, quits, then deletes the saved data (presets, settings, log).
# The Fortnite settings file is NOT touched here (Repair on the Fortnite page does that); the app folder itself is deleted by hand.
function Invoke-UiUninstall {
    if (Test-FortniteRunning) { Show-Toast (Tx 'Close Fortnite first, then uninstall.') 2; return }
    $ok = [Dlg2]::Confirm($script:Form, (Tx 'Remove FastConfig data?'), (Tx "The screen goes back to normal, the Windows startup entry is removed and your presets, settings and log are deleted, then FastConfig closes.`nDelete the FastConfig folder yourself afterwards."), (Tx 'Remove and quit'), $true)
    if (-not $ok) { return }
    # the original Fortnite settings file FastConfig kept: offered back here, so nothing has to be done on another page first
    $bak = if (Test-Path Function:\Get-FortniteBackupPath) { Get-FortniteBackupPath } else { '' }
    $restoreFn = $bak -and (Test-Path -LiteralPath $bak) -and [Dlg2]::Confirm($script:Form, (Tx 'Also restore your original Fortnite settings?'), (Tx 'Fortnite gets back the settings file it had before FastConfig first changed it. Settings you changed in the game since then are lost.'), (Tx 'Restore them'), $false)
    try { Invoke-UiDeactivate -Quiet } catch { Write-Log WARN "Uninstall: back to normal failed: $($_.Exception.Message)" }
    try { Reset-Screen } catch { }
    if ($restoreFn) { try { $rr = Restore-FortniteBackup { $false }; Write-Log INFO "Uninstall: Fortnite file: $($rr.Message)" } catch { Write-Log WARN "Uninstall: Fortnite restore failed: $($_.Exception.Message)" } }   # after Back to normal: nothing writes the file again
    Set-StartupEntry $false
    $dirs = @($script:App.DataDir, $script:App.BinDir) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | ForEach-Object { "'" + ([string]$_).Replace("'", "''") + "'" }
    $script:SaveDirty = $false
    if ($script:SaveTimer) { $script:SaveTimer.Stop() }
    Invoke-UiQuit $true
    if ($dirs) {
        $cmd = "Start-Sleep -Seconds 3; foreach (`$d in @($($dirs -join ','))) { Remove-Item -LiteralPath `$d -Recurse -Force -ErrorAction SilentlyContinue }"   # i18n-ok
        # -EncodedCommand: no quoting layer, so a path with spaces or quotes survives intact
        $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
        Start-Process powershell.exe -WindowStyle Hidden -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', $enc
    }
}

# ---------- plugins (src\core\Plugins.ps1) ----------
# What the app calls of a plugin that may not be there: replaced by the plugin's own files, loaded just below.
function Sync-RendererControls { }
function Test-FortniteIncluded { return $false }
function Set-FortniteIncluded($On) { }
foreach ($p in @(Get-PluginLoadList 'app')) { . $p }
