# Service layer: orchestrates screen + image + Fortnite graphics.
# Aucune interface ici : l'UI s'accroche via $Hooks (hashtable) :
#   OnStep         { param($index, $state) }   state : 1 en cours, 2 ok, 3 ignore, 4 echec
#   Pause          { param($ms) }              pour laisser respirer les animations
#   ConfirmRestart { }                         -> $true si on peut fermer/relancer Fortnite
#
# Etat persiste ($script:Store) :
#   state.active         : Tryhard mode is on (screen / image / Fortnite graphics applied)
#   state.pendingRestore : the original in-game resolution must be written back once Fortnite is closed
#   snapshot             : ORIGINAL values of every Fortnite key FastConfig changed (resolution, window mode, quality...; never overwritten
#                          by already-changed values; cleared once they are written back)
#   state.gameKept       : an AUTOMATIC return to normal kept Fortnite's file as FastConfig set it, for the next launch
#                          (Fortnite "Activate when it starts" on). The snapshot stays; nothing is restored while it holds.
#   state.pendingRenderer : the chosen rendering mode, waiting for Fortnite to close (also read by RestoreWatcher.ps1)
# No function here throws: every failure becomes a short message in the result (+ a line in the log).

$script:StepScreen = 0; $script:StepImage = 1; $script:StepGfx = 2; $script:StepLaunch = 3
if ($null -eq $script:GameSettleMs) { $script:GameSettleMs = 2000 }   # wait after Fortnite closed (it writes its settings on exit)
# Automatic back to normal: the game (and its launcher / anti-cheat processes) gone this long. A restart or an update is not a close.
if ($null -eq $script:AutoRevertSettleMs) { $script:AutoRevertSettleMs = 30000 }
# Every process of Fortnite: while one of them runs, the game is not "closed" (the Epic Games Launcher is not one of them).
$script:FortniteFamily = @('FortniteClient-Win64-Shipping', 'FortniteClient-Win64-Shipping_EAC', 'FortniteClient-Win64-Shipping_EAC_EOS', 'FortniteClient-Win64-Shipping_BE', 'FortniteLauncher', 'FortniteBootstrapper')
function Test-FortniteFamily($Names) {
    $set = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($n in @($Names)) { [void]$set.Add([string]$n) }
    foreach ($f in $script:FortniteFamily) { if ($set.Contains($f)) { return $true } }
    return $false
}
$script:FnGoneAt = $null
$script:WatcherStarted = $false
$script:PendingApply = $null   # profile whose Fortnite settings wait for the game to close (preset switched while it ran)
$script:ApplyGameId = ''     # game this activation is for ('' = the active one): a Games-list game never writes Fortnite's file

function Send-Step($Hooks, [int]$Index, [int]$State) { if ($Hooks -and $Hooks.OnStep) { try { & $Hooks.OnStep $Index $State } catch { } } }
function Wait-Step($Hooks, [int]$Ms) { if ($Hooks -and $Hooks.Pause) { try { & $Hooks.Pause $Ms } catch { } } }
function New-ServiceResult { [pscustomobject]@{ Ok = $true; Messages = (New-Object Collections.Generic.List[string]); Relaunched = $false; RestartNeeded = $false; Applied = $true; StretchRefused = $false; GameScreenHint = '' } }
function Add-ServiceError($Res, [string]$What, $Err) {
    $Res.Ok = $false
    $Res.Messages.Add($(switch ($What) {
        'Screen resolution' { Tx 'Screen resolution failed (details in the log)' }
        'Screen reset' { Tx 'Screen reset failed (details in the log)' }
        'Tryhard mode' { Tx 'Tryhard mode failed (details in the log)' }
        'Fortnite settings restore' { Tx 'Fortnite settings restore failed (details in the log)' }
        default { Tx '{0} failed (details in the log)' $What }
    }))
    Write-Log ERROR "$What : $(if ($Err -and $Err.Exception) { $Err.Exception.Message } else { [string]$Err })"
}

function Set-ActiveState([bool]$Active) {
    if ($null -eq $script:Store.state) { $script:Store.state = [pscustomobject]@{ active = $Active } }
    if ($Active) { Set-GameKept $false }   # any activation: what was kept is in use again
    if ($script:Store.state.PSObject.Properties['autoActive']) { $script:Store.state.PSObject.Properties.Remove('autoActive') }   # Start-AutoGameActivate sets it again
    $script:Store.state.active = $Active; Save-Store
}

# Keeping Fortnite's settings between sessions (state.gameKept). Only while Fortnite activates by itself: the app-wide
# auto switch AND Fortnite's own "Activate when it starts". Switched off later = the originals come back as before.
function Test-GameKeepWanted {
    try {
        if (-not $script:FortnitePart) { return $false }
        if (-not (Get-Command Get-GameAutoOptions -ErrorAction SilentlyContinue)) { return $false }
        if (-not (ConvertTo-FlagBool $script:Store.settings.autoDetectGame $true)) { return $false }
        return [bool](Get-GameAutoOptions 'fortnite').Activate
    } catch { Write-Log WARN "Keep game settings: $($_.Exception.Message)"; return $false }
}
function Test-GameKeptFlag { $p = $script:Store.state.PSObject.Properties['gameKept']; return [bool]($p -and $p.Value) }
function Test-GameKept { return ((Test-GameKeptFlag) -and (Test-GameKeepWanted)) }
function Set-GameKept([bool]$On) {
    if ($On) { $script:Store.state | Add-Member -NotePropertyName gameKept -NotePropertyValue $true -Force; Save-Store }
    elseif ($script:Store.state.PSObject.Properties['gameKept']) { $script:Store.state.PSObject.Properties.Remove('gameKept'); Save-Store }
}

# Normalised copy of any profile-like object (migrated presets: missing fields, res='' or odd types). Never throws.
function Get-SafeProfile($Profile) {
    if ($null -eq $Profile) { return $null }
    try { return (ConvertTo-Profile $Profile) } catch { Write-Log WARN "Preset unreadable, defaults used: $($_.Exception.Message)"; return (New-Profile -Name 'Preset') }
}

# Ecran + image seulement (utilise par le raccourci clavier et la detection automatique).
function Invoke-ScreenActivate($Profile, [bool]$Stretch = $true, [hashtable]$Hooks = @{}) {
    $res = New-ServiceResult
    if (Test-Path 'function:Get-PresetStretch') { $Stretch = Get-PresetStretch $Profile $Stretch }   # WP3: the preset's own stretchMode (fill | bars) wins over the caller's global flag
    $Profile = Get-SafeProfile $Profile
    if (-not $Profile) { $res.Ok = $false; $res.Messages.Add((Tx 'no preset selected')); return $res }
    try {
        Send-Step $Hooks $script:StepScreen 1; Wait-Step $Hooks 60
        $doStretch = ($null -eq $Profile.mStretch) -or [bool]$Profile.mStretch
        $doColors = ($null -eq $Profile.mColors) -or [bool]$Profile.mColors
        # the preset's monitor (a monitor that is gone = primary); a monitor used by the previous preset goes back to normal
        $dev = (Get-PresetScreen $Profile).Device
        $fallback = Get-ScreenFallbackNote $Profile   # its own screen is not connected: the main screen is used, said in one line
        if ($fallback -and ($doStretch -or $doColors)) { $res.Messages.Add($fallback); Write-Log INFO "Screen: $fallback" }
        foreach ($old in @(Get-TouchedScreens)) { if ($old -ine $dev) { Reset-ScreenDevice $old } }
        # only when the monitor changes: restoring first made the stretched picture jump at every small change while Active
        if ($dev -and $script:Store.state.active -and [string]$script:ImageDevice -ine [string]$dev) { Restore-ScreenResolution; [void](Set-ImageAdjust 0 100 100 ''); [void](Restore-Vibrance '') }   # the primary monitor may hold the previous preset
        $script:ImageDevice = $dev
        Save-OriginalRamp ([string]$dev)   # before the mode change: it can reset the ramp
        $extra = @{}
        if ($Profile.PSObject.Properties['hz'] -and [int]$Profile.hz -gt 0) { $extra.Hz = [int]$Profile.hz }
        if ($dev) { $extra.Device = $dev; Add-TouchedScreen $dev }
        if ($Profile.res -and $doStretch) {
            # safety net: the display mode as it is BEFORE the change goes into screen-recovery.json (ScreenMode.ps1), so a crash,
            # a power cut or a reboot loop can always be undone with 'Restore my screen'
            if (Get-Command Save-ScreenRecovery -ErrorAction SilentlyContinue) { Save-ScreenRecovery @('', $dev) }
            $r = Set-ScreenResolution $Profile.res $Stretch @extra
            if ($r.Ok -and (Get-Command Set-ScreenRecoveryApplied -ErrorAction SilentlyContinue)) { Set-ScreenRecoveryApplied $dev }
            if ($r.Ok) { try { Save-StretchOriginal $Profile.res $dev } catch { Write-Log WARN "In-game resolution snapshot: $($_.Exception.Message)" } }
            if ($r.Ok) { $sg = ConvertTo-Resolution $Profile.res; if ($sg) { Set-StretchGuardExpect ([string]$dev) $sg.W $sg.H ([int]$r.Hz) $Stretch } }   # the stretched size the screen guard holds (ScreenMode.ps1)
            else { Clear-StretchGuard }
            if ($r.Ok) {   # Fortnite's own resolution / window mode follow the screen, or its picture is cut off
                $fx = Sync-FortniteStretch $Profile
                if ($fx.Message) { $res.Messages.Add($fx.Message) }
                $res.GameScreenHint = $fx.Hint
            }
            $res.Messages.Add($r.Message)
            if (-not $r.Ok) { $res.Ok = $false; $res | Add-Member -NotePropertyName ResFailed -NotePropertyValue $true -Force }
            if ($r.Ok -and $r.PSObject.Properties['StretchRefused'] -and $r.StretchRefused) { $res.StretchRefused = $true }   # black bars: the toast says so
            Send-Step $Hooks $script:StepScreen $(if ($r.Ok) { 2 } else { 4 })
        } elseif (Test-ScreenModified) {
            Clear-StretchGuard
            Clear-PendingGfx
            # preset without a resolution (switching preset while Tryhard is on): back to the native resolution
            if ($dev) { [void](& $script:DisplayIO.Restore $dev) } else { Restore-ScreenResolution }
            $res.Messages.Add((Tx 'native resolution' -C step))
            Send-Step $Hooks $script:StepScreen 2
        } else { Clear-StretchGuard; Clear-PendingGfx; Send-Step $Hooks $script:StepScreen 3 }
    } catch { Add-ServiceError $res 'Screen resolution' $_; Send-Step $Hooks $script:StepScreen 4 }   # i18n-ok
    Wait-Step $Hooks 40
    Send-Step $Hooks $script:StepImage 1; Wait-Step $Hooks 60
    $ok = $false
    $cv = Get-ColourValues $Profile   # only the colour parts the preset lists (colParts): the others stay neutral
    $bri = $cv.Bri; $con = $cv.Con; $gam = $cv.Gam
    if (-not $doColors) { $bri = 0; $con = 100; $gam = 100 }   # colours switched off: neutral image
    try { $ok = [bool](Set-ImageAdjust $bri $con $gam) } catch { Write-Log WARN "Image: $($_.Exception.Message)" }
    # the new display mode settles after this and can wipe the ramp: written again shortly after
    if ($ok -and $doColors) { try { Start-ImageSettle $bri $con $gam } catch { } }
    if ($ok) { $res.Messages.Add($(if ($doColors) { Tx 'image adjusted' } else { Tx 'image left neutral' })) } else { $res.Messages.Add((Tx 'Windows blocked colour changes on this screen (HDR on, or the driver does not allow it). The rest was still applied.')); $res.Ok = $false }
    $vib = if ($doColors) { [int]$cv.Vib } else { 0 }
    $vibOk = $false
    try { $vibOk = Set-Vibrance $vib } catch { Write-Log WARN "Vibrance: $($_.Exception.Message)" }
    if (-not $vibOk) { $res.Messages.Add((Tx 'digital vibrance could not be changed')); $res.Ok = $false }
    Send-Step $Hooks $script:StepImage $(if ($ok -and $vibOk) { 2 } else { 4 })
    Wait-Step $Hooks 40
    Set-ActiveState $true
    Write-Log INFO "Screen on: res='$($Profile.res)' bri=$($Profile.bri) con=$($Profile.con) gam=$($Profile.gam)"
    return $res
}

# Native resolution, stretch undone, gamma ramp neutral (always, even if the resolution never changed).
function Invoke-ScreenDeactivate([hashtable]$Hooks = @{}) {
    $res = New-ServiceResult
    try { Reset-Screen; $res.Messages.Add((Tx 'screen and image back to normal')) } catch { Add-ServiceError $res 'Screen reset' $_ }   # i18n-ok
    Set-ActiveState $false
    Write-Log INFO 'Screen back to normal'
    return $res
}

# ---------- Manual change from the Screen page: 'Keep this resolution?' ----------
# Applies the preset's screen part NOW, then asks for 10 s (like Windows) whether to keep it; no answer, 'Revert' or an error =
# the previous mode comes back by itself, so a black or unreadable screen can never stay. Never used by Activate (preset /
# in game: nothing to confirm there). $script:ScreenKeepIO.Ask = { param($Seconds, $Text) -> $true to keep } (the app
# shows a dialog, Show-ScreenKeepDialog in src\app\Actions.ps1; the tests replace it). The pre-change mode is also in
# screen-recovery.json meanwhile (Invoke-ScreenActivate), so even a crash during the 10 s is covered.
$script:ScreenKeepSeconds = 10
$script:ScreenKeepIO = @{ Ask = { param($Seconds, $Text) if (Get-Command Show-ScreenKeepDialog -ErrorAction SilentlyContinue) { Show-ScreenKeepDialog $Seconds $Text } else { $true } } }
function Invoke-ScreenManualApply($Profile, [bool]$Stretch = $true) {
    if (Test-Path 'function:Get-PresetStretch') { $Stretch = Get-PresetStretch $Profile $Stretch }   # WP3: the preset's own stretchMode (fill | bars) wins over the caller's global flag
    $out = [pscustomobject]@{ Ok = $false; Kept = $false; Message = '' }
    $p = Get-SafeProfile $Profile
    if (-not $p -or -not $p.res -or ($null -ne $p.mStretch -and -not [bool]$p.mStretch)) { $out.Message = (Tx 'nothing to try: this preset has no stretched resolution'); return $out }
    $dev = (Get-PresetScreen $p).Device
    $before = Get-ScreenModeNow $dev
    $wasActive = [bool]$script:Store.state.active
    $r = Invoke-ScreenActivate $p $Stretch
    $keep = $false
    if ($r.Ok) {
        $secs = [Math]::Max(3, [int]$script:ScreenKeepSeconds)
        try { $keep = [bool](& $script:ScreenKeepIO.Ask $secs (Tx 'Keep this resolution?')) } catch { $keep = $false }
    }
    if ($keep) { $out.Ok = $true; $out.Kept = $true; $out.Message = (Tx 'resolution kept'); return $out }
    try {
        if ($wasActive -and $before) {
            # Tryhard mode was already on: back to the mode it had a moment ago
            $rv = Set-ScreenResolution ('{0}x{1}' -f $before.w, $before.h) $Stretch ([int]$before.hz) $dev
            if (-not $rv.Ok) { if ($dev) { [void](& $script:DisplayIO.Restore $dev) } else { Restore-ScreenResolution }; Clear-StretchGuard }
            else { Set-StretchGuardExpect ([string]$dev) ([int]$before.w) ([int]$before.h) ([int]$rv.Hz) $Stretch }   # the guard holds the mode it had before
        } else {
            [void](Invoke-ScreenDeactivate)
        }
    } catch { Write-Log WARN "Keep resolution: revert failed: $($_.Exception.Message)"; try { Reset-Screen } catch { } }
    $out.Message = $(if ($r.Ok) { Tx 'resolution not kept: back to your previous screen' } else { Tx 'could not apply it: {0}' ($r.Messages -join '; ') })
    return $out
}

# Mode Tryhard complet : ecran + image + graphismes Fortnite (+ lancement du jeu). Idempotent (re-apply = same result):
# also used to switch preset while Tryhard is on (Switch-ActivePreset).
function Invoke-Activate($Profile, [bool]$Stretch = $true, [bool]$LaunchGame = $false, [hashtable]$Hooks = @{}, [int]$LaunchDelay = 0) {
    $res = New-ServiceResult
    if (Test-Path 'function:Get-PresetStretch') { $Stretch = Get-PresetStretch $Profile $Stretch }   # WP3: the preset's own stretchMode (fill | bars) wins over the caller's global flag
    $Profile = Get-SafeProfile $Profile
    if (-not $Profile) { $res.Ok = $false; $res.Applied = $false; $res.Messages.Add((Tx 'no preset selected')); return $res }
    $useScreen = [bool]$Profile.mScreen
    $useGfx = [bool]$Profile.mGfx -and [bool]$script:FortnitePart   # Fortnite's file is only written with the Fortnite plugin
    if ($useGfx -and (Test-GameConfigBlocked)) { $useGfx = $false; $res.Messages.Add((Tx 'Game safety: Fortnite''s settings file is left alone')) }
    $g = [pscustomobject]@{ Ok = $true; Relaunched = $false }
    try {
        # A restore still waiting from the last "back to normal" (the game was open): if the game is closed now, put the
        # originals back first (before any new snapshot), so the snapshot holds the real original values.
        if ($script:Store.state.pendingRestore) {
            if (-not (Test-FortniteRunning)) { [void](Restore-GfxSnapshot) }
            else { Set-PendingRestore $false }   # Tryhard again: the original snapshot is kept for the next "back to normal"
        }
        [void](Sync-RendererChoice -Now)   # the chosen rendering mode (independent of the preset), before any launch
        if ($useScreen) {
            $screen = Invoke-ScreenActivate $Profile $Stretch $Hooks
            foreach ($m in $screen.Messages) { $res.Messages.Add($m) }
            if (-not $screen.Ok) { $res.Ok = $false }
            if ($screen.PSObject.Properties['StretchRefused'] -and $screen.StretchRefused) { $res.StretchRefused = $true }
            $res.GameScreenHint = [string]$screen.GameScreenHint
            # Windows refused the stretched size: the game must not be set to it either (originals / untouched instead)
            if ($screen.PSObject.Properties['ResFailed']) { $Profile = $Profile.PSObject.Copy(); $Profile.res = '' }
        } else {
            # module off (or a preset switch to one without it): nothing of a previous preset stays on screen
            if ($script:Store.state.active) { Clear-PendingGfx; try { Reset-Screen } catch { Write-Log WARN "Screen reset: $($_.Exception.Message)" } }
            Send-Step $Hooks $script:StepScreen 3; Send-Step $Hooks $script:StepImage 3
        }

        if ($useGfx) {
            $changes = @(Get-ProfileGfxChanges $Profile)
            Update-GfxSnapshot $changes
            Send-Step $Hooks $script:StepGfx 1; Wait-Step $Hooks 60
            $g = Invoke-GfxApply $changes $Hooks.ConfirmRestart
            if ($g.Declined) {
                # Fortnite is open and may not be closed now: written as soon as it closes (Invoke-PendingApply)
                $script:PendingApply = $Profile
                Add-PendingGfx $changes   # kept on disk too: survives FastConfig closing before the game does
                $script:WatcherStarted = [bool](Start-RestoreWatcher)
                if (-not $res.GameScreenHint) { $res.GameScreenHint = Get-PendingStretchText }
                $res.RestartNeeded = $true
                $res.Messages.Add((Tx 'Fortnite is open: restart it to use the new in-game settings'))
                $g.Ok = $true
            } else {
                $script:PendingApply = $null
                $res.Messages.Add($g.Message)
            }
            if (-not $g.Ok) { $res.Ok = $false }
            $res.Relaunched = $g.Relaunched
            if ($g.Relaunched) { Clear-PendingGfx; $res.GameScreenHint = '' }   # restarted with the new file
            Send-Step $Hooks $script:StepGfx $(if ($g.Ok) { 2 } else { 4 })
            Wait-Step $Hooks 40
        } else {
            # Graphics part off: this preset writes nothing, but the stretched in-game resolution a previous preset (or the
            # stretched screen) left must not stay on a screen that is no longer stretched
            $script:PendingApply = $null   # an earlier preset's queued settings must not be written when the game closes
            if (-not ($useScreen -and (Test-ProfileStretchApplied $Profile))) {
                Restore-StretchedGameRes
                if (-not $res.GameScreenHint -and (Get-PendingGfx)) { $res.GameScreenHint = Get-PendingStretchText }   # game open: what waits for its restart, said plainly
            }
            Send-Step $Hooks $script:StepGfx 3
        }
        if (-not $script:Store.state.active) { Set-ActiveState $true }   # also with the screen module off
        if (Test-Path Function:\Sync-AppVolume) { try { foreach ($m in @(Sync-AppVolume)) { $res.Messages.Add($m) } } catch { Write-Log WARN "App volume: $($_.Exception.Message)" } }   # levels while active (src\core\AppVolume.ps1)

        if ($g.Relaunched) { Send-Step $Hooks $script:StepLaunch 2 }
        elseif ($LaunchGame -and $script:FortnitePart -and -not (Test-FortniteRunning)) {
            Send-Step $Hooks $script:StepLaunch 1; Wait-Step $Hooks 60
            # "Delay before launching the game" (0-30 s): the screen and the settings are already applied
            $d = [Math]::Max(0, [Math]::Min(30, $LaunchDelay))
            if ($d -gt 0) { Wait-Step $Hooks ($d * 1000) }
            $ok = Start-FortniteGame
            if ($ok) { $res.Messages.Add((Tx 'Fortnite launched')) }
            elseif ((Get-Command Test-EpicInstalled -ErrorAction SilentlyContinue) -and -not (Test-EpicInstalled)) { $res.Messages.Add((Tx 'Epic Games Launcher not found: launch skipped')) }
            else { $res.Messages.Add((Tx 'could not launch Fortnite (is Epic Games installed?)')) }
            Send-Step $Hooks $script:StepLaunch $(if ($ok) { 2 } else { 4 })
        } else { Send-Step $Hooks $script:StepLaunch 3 }
    } catch { Add-ServiceError $res 'Tryhard mode' $_ }   # i18n-ok
    return $res
}

# The original in-game resolution keys back (from the snapshot) while Tryhard stays on, for a preset that neither stretches
# nor writes the Fortnite settings. Game open: queued, written once it closed (it rewrites its file when it closes).
function Restore-StretchedGameRes {
    try {
        if (-not $script:Store.snapshot -or -not (Test-Path -LiteralPath $script:App.IniPath)) { return }
        Repair-StretchSnapshot
        # resolution AND window mode: the stretch wrote both (Sync-FortniteStretch), so switching it off puts both back (the
        # window mode used to stay on 'Windowed fullscreen' until Back to normal)
        $back = @(Get-GfxRestoreChanges $script:Store.snapshot -ResolutionOnly)
        $back = @(Protect-GfxRestore $back (Get-DesktopSize))
        $lines = Read-IniLines $script:App.IniPath
        $back = @($back | Where-Object { Test-GfxChangeDiffers $lines $_ })   # the file is already original: nothing to wait for
        # a value the player changed since the stretch wrote it (neither the stretched value nor the original) stays theirs
        $sr = if ($script:Store.state.PSObject.Properties['stretchRes']) { [string]$script:Store.state.stretchRes } else { '' }
        if ($sr -match '^\d{3,5}x\d{3,5}$') {
            $ours = @{}; foreach ($c in @(Get-StretchGameChanges $sr 1)) { $ours[[string]$c.key] = [string]$c.value }
            $back = @($back | Where-Object { $k = [string]$_.key; (-not $ours.ContainsKey($k)) -or (Test-ValueEqual (Get-GfxValue $lines $_) $ours[$k]) -or $(Write-Log INFO "Stretch off: '$k' was changed since, left as it is"; $false) })
        }
        if ($back.Count -and (Test-FortniteRunning)) {   # the game would overwrite it: written once it closed
            Add-PendingGfx $back
            $script:WatcherStarted = [bool](Start-RestoreWatcher)
            return
        }
        if ($back.Count) { $g = Invoke-GfxApply $back $null; if (-not $g.Ok) { Write-Log WARN "In-game resolution back: $($g.Message)" } }
    } catch { Write-Log WARN "In-game resolution back: $($_.Exception.Message)" }
}

# Preset switch while Tryhard is on: FULL re-apply of the new preset (stretched resolution or native again, colours,
# Fortnite settings: only differing keys are written; game restart asked through $Hooks.ConfirmRestart, otherwise
# queued for the game's exit and RestartNeeded is set). Tryhard off: nothing is applied (Applied = $false).
function Switch-ActivePreset($Profile, [bool]$Stretch = $true, [bool]$LaunchGame = $false, [hashtable]$Hooks = @{}) {
    if (-not $script:Store.state.active) {
        $res = New-ServiceResult; $res.Applied = $false
        return $res
    }
    $res = Invoke-Activate $Profile $Stretch $LaunchGame $Hooks
    Write-Log INFO "Preset switched while on: '$((Get-SafeProfile $Profile).name)' ok=$($res.Ok) restart=$($res.RestartNeeded)"
    return $res
}

# Back to normal, complete: screen + colours, and EVERY Fortnite value Activate changed (resolution, window mode, quality,
# FPS limit, V-Sync, motion blur, renderer: the exact originals from the snapshot). Game open: they come back as soon as it
# closes (hidden watcher). The overlays / modules Activate turned on are switched off by the app layer (Stop-ActivateModules,
# src\app\Actions.ps1); Engine.ini keeps its own switch.
# -KeepGame (automatic returns only, see Test-GameKeepWanted): screen, colours and volumes come back the same way, but
# Fortnite's file is left as it is, the snapshot stays and what waits for the game to close is still written.
function Invoke-Deactivate([hashtable]$Hooks = @{}, [switch]$KeepGame) {
    $res = New-ServiceResult
    $script:PendingApply = $null
    if ($KeepGame) {
        # said before anything else: a tick during the screen change must not take the snapshot for a leftover
        Set-GameKept ([bool]($script:Store.snapshot -or (Get-PendingGfx)))
        if ($script:Store.state.pendingRestore) { Set-PendingRestore $false }
    } else {
        Set-GameKept $false
        Clear-PendingGfx
    }
    Send-Step $Hooks $script:StepScreen 1
    $s = Invoke-ScreenDeactivate $Hooks   # no pause before: the screen and colours come back at once
    foreach ($m in $s.Messages) { $res.Messages.Add($m) }
    if (-not $s.Ok) { $res.Ok = $false }
    Send-Step $Hooks $script:StepScreen $(if ($s.Ok) { 2 } else { 4 })
    Send-Step $Hooks $script:StepImage $(if ($s.Ok) { 2 } else { 4 })
    Wait-Step $Hooks 40
    if (Test-Path Function:\Sync-AppVolume) { try { foreach ($m in @(Sync-AppVolume -Restore)) { $res.Messages.Add($m) } } catch { Write-Log WARN "App volume, restore: $($_.Exception.Message)" } }   # app volumes back (also crash recovery and -Reset)

    if ($KeepGame) {
        # the hidden helper writes what waits once FastConfig and the game are both closed (the app's tick does it before)
        if (Get-PendingGfx) { $script:WatcherStarted = [bool](Start-RestoreWatcher) }
        if (Test-GameKeptFlag) { $res.Messages.Add((Tx 'Fortnite keeps its settings for the next game')); Write-Log INFO 'Fortnite settings kept (activate when it starts is on)' }
        Send-Step $Hooks $script:StepGfx 3
        return $res
    }

    try {
        Repair-StretchSnapshot
        # kept with the state: the hidden helper has no screen to ask when the restore has to wait for the game
        $desk = Get-DesktopSize
        if ($script:Store.snapshot -and $desk) { $script:Store.state | Add-Member -NotePropertyName stretchNative -NotePropertyValue $desk -Force }
        $restore = @(Protect-GfxRestore (Get-GfxRestoreChanges $script:Store.snapshot) $desk)
        if ($restore.Count -eq 0 -or -not (Test-Path -LiteralPath $script:App.IniPath)) {
            if ($script:Store.snapshot -or $script:Store.state.pendingRestore) { Clear-GfxSnapshot }
            Send-Step $Hooks $script:StepGfx 3
            return $res
        }
        Send-Step $Hooks $script:StepGfx 1; Wait-Step $Hooks 60
        $lines = Read-IniLines $script:App.IniPath
        if (@($restore | Where-Object { Test-GfxChangeDiffers $lines $_ }).Count -eq 0 -and -not (Test-FortniteRunning)) {
            Clear-GfxSnapshot   # the Fortnite settings already are the original ones
            Send-Step $Hooks $script:StepGfx 2
            return $res
        }
        if (Test-FortniteRunning) {
            # The game keeps its resolution until it restarts and rewrites its settings file when it closes:
            # the originals are written back right after it closes (in-app tick, or the hidden watcher if FastConfig is closed).
            Set-PendingRestore $true
            $script:WatcherStarted = [bool](Start-RestoreWatcher)
            $res.Messages.Add((Tx 'Fortnite is open: its original settings come back as soon as you close it'))
            Send-Step $Hooks $script:StepGfx 2; Wait-Step $Hooks 40
            return $res
        }
        $g = Invoke-GfxApply $restore $null
        $res.Messages.Add($(if ($g.Ok -and $g.Changed) { Tx 'original Fortnite settings restored' } else { $g.Message }))
        if ($g.Ok) { Clear-GfxSnapshot } else { $res.Ok = $false }
        Send-Step $Hooks $script:StepGfx $(if ($g.Ok) { 2 } else { 4 })
        Wait-Step $Hooks 40
    } catch { Add-ServiceError $res 'Fortnite settings restore' $_; Send-Step $Hooks $script:StepGfx 4 }   # i18n-ok
    return $res
}

function Set-PendingRestore([bool]$On) {
    if ($On) { $script:FnGoneAt = $null }   # a new wait: the settle delay starts when the game is seen gone
    $script:Store.state | Add-Member -NotePropertyName pendingRestore -NotePropertyValue $On -Force
    Save-Store
}
function Clear-GfxSnapshot {
    $script:Store.snapshot = $null
    foreach ($n in 'stretchRes', 'stretchNative', 'gameKept') { if ($script:Store.state.PSObject.Properties[$n]) { $script:Store.state.PSObject.Properties.Remove($n) } }
    Set-PendingRestore $false
}

# ---------- Fortnite follows the stretched screen ----------
# Whenever FastConfig stretches the screen, Fortnite's resolution and window mode are set to it (Graphics part on or off);
# the originals are in the snapshot, so "Back to normal" puts them back. Fortnite rewrites its file when it closes: while it
# runs, what has to be written (the screen size, and the preset's graphics when the game was left open) is kept in
# state.pendingGfx = { res, changes } and written once it closed: the app's tick, the next start, or the hidden helper
# when FastConfig is closed (src\app\RestoreWatcher.ps1).
function Get-PendingGfx { $p = $script:Store.state.PSObject.Properties['pendingGfx']; if ($p) { return $p.Value } }
function Clear-PendingGfx {
    $st = $script:Store.state
    if ($st.PSObject.Properties['pendingGfx']) { $st.PSObject.Properties.Remove('pendingGfx'); Save-Store }
}
# Adds to what is waiting (a later value of the same key wins).
function Add-PendingGfx($Changes, [string]$Res = '') {
    $Changes = @(@($Changes) | Where-Object { $_ -and $_.key })
    if (-not $Changes.Count) { return }
    $script:FnGoneAt = $null
    $old = Get-PendingGfx
    $new = @{}; foreach ($c in $Changes) { $new[[string]$c.key] = $true }
    $all = @()
    if ($old) { $all = @(@($old.changes) | Where-Object { $_ -and -not $new[[string]$_.key] }); if (-not $Res) { $Res = [string]$old.res } }
    $script:Store.state | Add-Member -NotePropertyName pendingGfx -NotePropertyValue ([pscustomobject]@{ res = $Res; changes = @($all + $Changes) }) -Force
    Save-Store
}
function Format-ScreenSize([string]$Res) { return ($Res -replace 'x', [string][char]0x00D7) }
function Test-GameConfigBlocked {
    if (-not (Get-Command Get-GameSafety -ErrorAction SilentlyContinue)) { return $false }
    if (-not (ConvertTo-FlagBool $script:Store.settings.gameSafety $true)) { return $false }
    return [bool]((Get-GameSafety 'fortnite').Block -contains 'configEdit')
}

# The desktop's own size as 'WxH' (remembered at the stretch, else asked to the screen), '' if unknown.
function Get-DesktopSize {
    $p = $script:Store.state.PSObject.Properties['stretchNative']
    if ($p -and $p.Value) { return [string]$p.Value }
    try { $n = @(& $script:DisplayIO.Native ''); if ($n.Count -ge 2 -and $n[0]) { return ('{0}x{1}' -f $n[0], $n[1]) } } catch { }
    return ''
}
# Before the originals are written back: a snapshot value (or, with none, a file value) equal to the stretched size is not
# an original; the native desktop size goes there instead. Nothing happens if FastConfig did not stretch.
function Repair-StretchSnapshot {
    $st = $script:Store.state
    if (-not $st.PSObject.Properties['stretchRes'] -or -not $st.PSObject.Properties['stretchNative']) { return }
    $s = ConvertTo-Resolution ([string]$st.stretchRes); $n = ConvertTo-Resolution ([string]$st.stretchNative)
    if (-not $s -or -not $n -or ($s.W -eq $n.W -and $s.H -eq $n.H) -or -not (Test-Path -LiteralPath $script:App.IniPath)) { return }
    $lines = Read-IniLines $script:App.IniPath
    $snap = @(@($script:Store.snapshot) | Where-Object { $_ -and $_.PSObject -and $_.key })
    foreach ($i in 0, 2, 4, 6) {
        $kw = @('ResolutionSizeX', 'LastUserConfirmedResolutionSizeX', 'DesiredScreenWidth', 'LastUserConfirmedDesiredScreenWidth')[$i / 2]
        $kh = @('ResolutionSizeY', 'LastUserConfirmedResolutionSizeY', 'DesiredScreenHeight', 'LastUserConfirmedDesiredScreenHeight')[$i / 2]
        $ew = @($snap | Where-Object { $_.key -eq $kw })[0]; $eh = @($snap | Where-Object { $_.key -eq $kh })[0]
        $w = if ($ew) { [string]$ew.value } else { [string](Get-IniAnyValue $lines $kw) }
        $h = if ($eh) { [string]$eh.value } else { [string](Get-IniAnyValue $lines $kh) }
        if ($w -ne [string]$s.W -or $h -ne [string]$s.H) { continue }
        if ($ew) { $ew.value = [string]$n.W } else { $snap += [pscustomobject]@{ section = '*'; key = $kw; value = [string]$n.W } }
        if ($eh) { $eh.value = [string]$n.H } else { $snap += [pscustomobject]@{ section = '*'; key = $kh; value = [string]$n.H } }
    }
    if ($snap.Count) { $script:Store.snapshot = $snap; Save-Store }
}

# Snapshot = original value of EVERY Fortnite key FastConfig changes (resolution, window mode, quality, FPS limit, V-Sync,
# motion blur, renderer...), read from the file before the write. Keys a later preset adds are merged in from the file as it
# is now: FastConfig never changed them, so they are originals. Existing entries are NEVER overwritten (they hold the
# originals). "Back to normal" writes them all back (Get-GfxRestoreChanges, src\core\FortniteGfx.ps1). A key that was not in
# the file before (FastConfig created it) has no original value: it is not in the snapshot and stays.
function Update-GfxSnapshot($Changes) {
    $Changes = @(@($Changes) | Where-Object { $_ -and $_.key -and $_.section })
    if ($Changes.Count -eq 0 -or -not (Test-Path -LiteralPath $script:App.IniPath)) { return }
    $lines = Read-IniLines $script:App.IniPath
    $snap = @(@($script:Store.snapshot) | Where-Object { $_ -and $_.PSObject -and $_.key })
    $have = @{}; foreach ($x in $snap) { $have["$($x.key)"] = $true }
    $added = $false
    foreach ($c in $Changes) {
        if ($have[[string]$c.key]) { continue }
        $v = Get-GfxOriginalValue $lines $c
        if ($null -eq $v) { continue }   # key absent from the file: never created, nothing to restore
        $snap += [pscustomobject]@{ section = $c.section; key = $c.key; value = $v }
        $have[[string]$c.key] = $true; $added = $true
    }
    if ($added) { $script:Store.snapshot = $snap; Save-Store }
}

function Test-SettleElapsed {
    # Fortnite rewrites its settings file while closing: wait a little after its process is gone.
    if (Test-FortniteRunning) { $script:FnGoneAt = $null; return $false }
    if ($script:GameSettleMs -le 0) { return $true }
    if (-not $script:FnGoneAt) { $script:FnGoneAt = Get-Date }
    return (((Get-Date) - $script:FnGoneAt).TotalMilliseconds -ge $script:GameSettleMs)
}

# Writes the original in-game resolution back (the game must be closed). Returns a message, or $null if nothing was done.
function Restore-GfxSnapshot {   # (message below: 'Original Fortnite settings restored')
    try {
        if (-not $script:Store.snapshot) { if ($script:Store.state.pendingRestore) { Set-PendingRestore $false }; return $null }
        if (Test-FortniteRunning) { return $null }
        Repair-StretchSnapshot
        if (-not (Test-Path -LiteralPath $script:App.IniPath)) { Write-Log WARN 'Restore: Fortnite settings file not found, snapshot dropped'; Clear-GfxSnapshot; return $null }
        $g = Invoke-GfxApply @(Protect-GfxRestore (Get-GfxRestoreChanges $script:Store.snapshot) (Get-DesktopSize)) $null
        if (-not $g.Ok) { Write-Log WARN "Restore failed: $($g.Message)"; return $null }
        Clear-GfxSnapshot
        Write-Log INFO "Original Fortnite settings restored (changed=$($g.Changed))"
        if (-not $g.Changed) { return $null }
        return (Tx 'Original Fortnite settings restored' -C repair)
    } catch { Write-Log ERROR "Restore: $($_.Exception.Message)"; return $null }
}

# Called when Fortnite has closed after a deferred restore. Tryhard on again: nothing to restore (the snapshot waits).
function Invoke-PendingRestore {
    if (-not $script:Store.state.pendingRestore) { return $null }
    if ($script:Store.state.active) { Set-PendingRestore $false; return $null }
    if (-not (Test-SettleElapsed)) { return $null }
    return (Restore-GfxSnapshot)
}

# Tryhard is off but Fortnite still holds FastConfig's resolution (deferred restore, crash, older version):
# restore now if the game is closed, otherwise queue it for the moment it closes. Safe to call often (startup + tick).
function Resolve-LeftoverGfx {
    try {
        if ($script:Store.state.active) {
            if ($script:Store.state.pendingRestore) { Set-PendingRestore $false }
            $m = Invoke-PendingApply
            $s = Invoke-PendingGfxFile
            if ($m) { return $m }
            return $s
        }
        if (Test-GameKeptFlag) {
            if (Test-GameKeepWanted) {
                # kept for the next launch: never restored; what waits is still written once the game has closed
                if ($script:Store.state.pendingRestore) { Set-PendingRestore $false }
                if (-not (Get-PendingGfx)) { return $null }
                if ((Test-FortniteRunning) -and -not $script:WatcherStarted) { $script:WatcherStarted = [bool](Start-RestoreWatcher) }
                return (Invoke-PendingGfxFile)
            }
            # auto-activate switched off since: the originals come back, as after a normal "back to normal"
            Write-Log INFO 'Activate when it starts is off: the original Fortnite settings come back'
            Set-GameKept $false
            Clear-PendingGfx
        }
        if (-not $script:Store.snapshot) { if ($script:Store.state.pendingRestore) { Set-PendingRestore $false }; return $null }
        if (Test-FortniteRunning) {
            $script:FnGoneAt = $null
            if (-not $script:Store.state.pendingRestore) { Set-PendingRestore $true }
            if (-not $script:WatcherStarted) { $script:WatcherStarted = [bool](Start-RestoreWatcher) }   # one per app session (the helper is single-instance anyway)
            return $null
        }
        if (-not (Test-SettleElapsed)) { return $null }
        return (Restore-GfxSnapshot)
    } catch { Write-Log ERROR "Leftover restore: $($_.Exception.Message)"; return $null }
}

# Startup: "on" but nothing is applied any more (reboot, display reset...): clear the state so the app tells the truth.
# Returns $true if the state was cleared.
function Repair-ActiveState($Profile) {
    try {
        if (-not $script:Store.state.active) { return $false }
        if (Test-ScreenModified) { return $false }
        $img = Test-ImageModified
        if ($img -eq $true) { return $false }   # colours still applied (preset without a resolution)
        if (Test-VibranceApplied) { return $false }
        $p = Get-SafeProfile $Profile
        if ($p -and -not $p.mScreen -and $script:Store.snapshot) { return $false }   # Fortnite-only preset: nothing on screen to see
        Set-ActiveState $false
        if (Get-Command Clear-OriginalRamps -ErrorAction SilentlyContinue) { Clear-OriginalRamps }
        [void](Write-OriginalVibrance @{})
        # what that lost activation switched on (settings.modulesMemo) goes off now, never at a later 'Back to normal'
        if (Get-Command Clear-ActivateMemo -ErrorAction SilentlyContinue) { Clear-ActivateMemo }
        Write-Log INFO 'Startup: Tryhard state cleared (screen and colours already normal)'
        return $true
    } catch { Write-Log WARN "Repair state: $($_.Exception.Message)"; return $false }
}

# Hidden helper that waits for Fortnite to close and writes the originals back, even if FastConfig is closed meanwhile
# (src\app\RestoreWatcher.ps1, one at a time per data folder).
function Start-RestoreWatcher {
    if ($script:NoRestoreWatcher) { return $false }
    $p = Join-Path $script:Root 'src\app\RestoreWatcher.ps1'
    if (-not (Test-Path -LiteralPath $p)) { return $false }
    try {
        $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$p`"",
            '-DataFile', "`"$($script:App.DataFile)`"", '-IniPath', "`"$($script:App.IniPath)`"", '-ProcName', "`"$($script:App.FortniteProc)`"")
        Start-Process powershell.exe -ArgumentList $a -WindowStyle Hidden | Out-Null
        Write-Log INFO 'Restore watcher started'
        return $true
    } catch { Write-Log WARN "Restore watcher: $($_.Exception.Message)"; return $false }
}

# ---------- "Activate when the game starts" / "Back to normal when the game closes" ----------
# Called by the 2 s tick with the game seen now ('' = none). Returns 'activate', 'revert' or ''. Edge-triggered:
#  - activate: a game STARTS (it was not running at the last look) while Tryhard is off and the switch is on;
#  - revert: the game that ran while Tryhard was on has been gone for $script:AutoRevertSettleMs (a quick restart cancels it,
#    and so does $Held: another process of the game is still there), Tryhard is still on and the switch is on. The caller only
#    passes the switch for an activation the app made itself. Each happens once per start / close: never a loop.
# Reset-AutoSwitch after FastConfig itself applied something (its own close/restart of the game is never an edge).
$script:AutoSw = @{ Was = $null; Seen = $false; GoneAt = $null }
function Reset-AutoSwitch {
    if ($script:AutoSw.GoneAt -and (Test-AutoActivation)) { return }   # a close is being waited out: kept
    $script:AutoSw.Was = $null; $script:AutoSw.GoneAt = $null
}
# $true while the current activation is one the app made itself (only that one is reverted when the game closes).
# state.autoActive keeps it across a restart of FastConfig; any other activation or Back to normal removes it (Set-ActiveState).
function Test-AutoActivation {
    if (-not $script:Store -or -not $script:Store.state.active) { return $false }
    if ($script:AutoActive) { return $true }
    $p = $script:Store.state.PSObject.Properties['autoActive']
    return [bool]($p -and $p.Value)
}
function Step-AutoSwitch([string]$Game, [bool]$Active, [bool]$AutoDetect, [bool]$AutoRevert, $Now = $null, [bool]$Held = $false) {
    $a = $script:AutoSw
    if ($null -eq $Now) { $Now = Get-Date }
    if ($null -eq $a.Was) { $a.Was = $Game; $a.GoneAt = $null; if ($Game -and $Active) { $a.Seen = $true }; return '' }   # first look: no edge
    if ($Game -and $Active) { $a.Seen = $true }
    if ($Game) {
        $a.GoneAt = $null
        if ($Game -ine $a.Was) {
            $a.Was = $Game
            if (-not $Active) { $a.Seen = $false; if ($AutoDetect) { return 'activate' } }
        }
        return ''
    }
    if (-not $a.Was) { if (-not $Active) { $a.Seen = $false }; return '' }
    if ($Held) { $a.GoneAt = $null; return '' }   # launcher / anti-cheat still there: restarting or updating, not closed
    if (-not $a.GoneAt) { $a.GoneAt = $Now }
    if (($Now - $a.GoneAt).TotalMilliseconds -lt $script:AutoRevertSettleMs) { return '' }
    $seen = $a.Seen
    $a.Was = ''; $a.GoneAt = $null; $a.Seen = $false
    if ($Active -and $AutoRevert -and $seen) { return 'revert' }
    return ''
}

function Set-RendererPending([string]$Value) {
    $st = $script:Store.state
    $had = if ($st.PSObject.Properties['pendingRenderer']) { [string]$st.pendingRenderer } else { '' }
    if ($had -ceq $Value) { return }
    if ($Value) { $st | Add-Member -NotePropertyName pendingRenderer -NotePropertyValue $Value -Force } else { $st.PSObject.Properties.Remove('pendingRenderer') }
    Save-Store
}

# "Leave as in game" with nothing written (the original Fortnite file was just restored).
function Clear-RendererChoice {
    if (-not $script:Store) { return }
    $p = Find-GameProfile 'fortnite'
    if ($p -and $p.PSObject.Properties['renderer']) { $p.renderer = ''; $p.rendererOriginal = $null }
    Set-RendererPending ''
    Save-Store
}
# Emergency reset / -Reset / uninstall: the original renderer goes back with the rest (call before Invoke-Deactivate, which
# writes it, or queues it while the game runs), and nothing writes the choice again.
function Reset-RendererChoice {
    if (-not $script:Store) { return }
    $p = Find-GameProfile 'fortnite'
    $orig = if ($p -and $p.PSObject.Properties['rendererOriginal']) { [string]$p.rendererOriginal } else { '' }
    if ($orig) {
        $rest = @(@($script:Store.snapshot) | Where-Object { $_ -and $_.key -and $_.key -ne 'PreferredFeatureLevel' })
        $script:Store.snapshot = @($rest + [pscustomobject]@{ section = $script:SecRhi; key = 'PreferredFeatureLevel'; value = $orig; reset = $true })
    }
    Clear-RendererChoice
}

# Bouton de secours : tout remettre a zero, quoi qu'il arrive (utilise aussi par "TryhardSwitch.ps1 -Reset").
function Invoke-ResetAll([hashtable]$Hooks = @{}) { Invoke-Deactivate $Hooks }

# Plugins (src\core\Plugins.ps1): the empty answers first, then the installed plugins replace them. Loaded from here so every
# script that loads the service (the app, the tests) gets the same set.
. (Join-Path $script:Root 'src\core\Plugins.ps1')
. (Join-Path $script:Root 'src\core\PluginStubs.ps1')
foreach ($p in @(Get-PluginLoadList 'core')) { . $p }
