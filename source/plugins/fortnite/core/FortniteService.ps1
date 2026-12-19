# Fortnite plugin: the in-game side of Activate (stretch, window mode, waiting writes, rendering mode). The restore side stays in
# the app (src\core\TryhardService.ps1), so a player's file can always be put back.

# Fortnite settings the profile wants. A profile WITHOUT a resolution puts the original in-game resolution back
# (from the snapshot) so the game is never left stretched on a native screen.
function Get-ProfileGfxChanges($Profile) {
    if ($null -ne $Profile.mStretch -and -not [bool]$Profile.mStretch -and $Profile.res) { $Profile = $Profile.PSObject.Copy(); $Profile.res = '' }   # stretch off: in-game resolution untouched
    # stretched resolution + window mode 'keep': Windowed fullscreen fills the stretched screen exactly (Windowed leaves a
    # strip). The preset itself is not changed. (Get-EffectiveWMode: src\core\FortniteGfx.ps1)
    $wm = Get-EffectiveWMode $Profile
    if ($wm -ne [string]$Profile.wmode) { $Profile = $Profile.PSObject.Copy(); $Profile | Add-Member -NotePropertyName wmode -NotePropertyValue $wm -Force }
    $changes = @(Build-GfxChanges $Profile)
    if (-not $Profile.res) {
        # original in-game resolution / window mode back, except a key the preset sets itself (an explicit window mode)
        $own = @($changes | ForEach-Object { [string]$_.key })
        $changes += @(Get-GfxRestoreChanges $script:Store.snapshot -ResolutionOnly | Where-Object { $own -notcontains [string]$_.key })
        if ($script:Store.snapshot) { $changes = @(Protect-GfxRestore $changes (Get-DesktopSize)) }
    }
    return $changes
}

# '' or the sentence to show while the game still runs with the old settings.
# How the RUNNING game draws: 'borderless' (windowed fullscreen / windowed: the window follows the Windows desktop mode, so the
# stretched mode needs no restart), 'exclusive' (it owns the display mode and only picks up a new size after a restart),
# 'unknown'. Judged on the game's real window (GameWindow, src\ui\UiWatch.cs): its file alone can be out of date, so
# 'exclusive' needs the window to agree. Nothing is claimed when unsure.
# Tests: $script:GameWindowProbe returns the word; $script:GameWindowFacts returns @(minimized, frame, covers, d3d).
$script:FactsCache = $null

function Get-GameWindowFacts {
    if ($script:GameWindowFacts) { return (& $script:GameWindowFacts) }
    if ($script:Headless -or -not ('GameWindow' -as [type])) { return $null }
    $now = [Environment]::TickCount
    if ($script:FactsCache -and [Math]::Abs($now - $script:FactsCache.At) -lt 2000) { return $script:FactsCache.Facts }
    $facts = $null
    foreach ($p in @(Get-Process -Name $script:App.FortniteProc -ErrorAction SilentlyContinue)) {
        if ($p.MainWindowHandle -ne [IntPtr]::Zero) { $facts = [GameWindow]::Look($p.MainWindowHandle); break }
    }
    $script:FactsCache = @{ At = $now; Facts = $facts }
    return $facts
}

# FullscreenMode in Fortnite's file ('' = unreadable).
function Get-IniWindowMode {
    try { if (Test-Path -LiteralPath $script:App.IniPath) { return [string](Get-IniValue (Read-IniLines $script:App.IniPath) $script:SecFort 'FullscreenMode') } } catch { }
    return ''
}

function Get-GameWindowKind {
    try {
        if ($script:GameWindowProbe) { return [string](& $script:GameWindowProbe) }
        $f = Get-GameWindowFacts
        if (-not $f) { return 'unknown' }
        $minimized = [bool]$f[0]; $frame = [bool]$f[1]; $covers = [bool]$f[2]; $d3d = [bool]$f[3]
        if ($frame) { return 'borderless' }   # a title bar or sizing frame: a window
        $mode = Get-IniWindowMode
        if ($minimized) { if ($mode -eq '0') { return 'exclusive' }; return 'unknown' }
        if (-not $covers) { return 'borderless' }
        if ($d3d) { return 'exclusive' }
        if ($mode -eq '1' -or $mode -eq '2') { return 'borderless' }
    } catch { }
    return 'unknown'
}

# Fortnite open and drawing in a window that follows the desktop: a stretched Windows mode is enough.
function Test-GameFollowsScreen { return ((Test-FortniteRunning) -and (Get-GameWindowKind) -eq 'borderless') }

# '' or the sentence to show while the game still runs with the old settings.
function Get-PendingStretchText {
    $p = Get-PendingGfx
    if (-not $p) { return '' }
    if (Test-GameFollowsScreen) { return '' }   # borderless: it follows the screen by itself, nothing to restart
    if ((Get-GameWindowKind) -eq 'exclusive' -and [string]$p.res -match '^\d{3,5}x\d{3,5}$') { return (Tx 'Close Fortnite to use {0}: it is in exclusive fullscreen and keeps its own size until it restarts. To avoid this, set Windowed Fullscreen in Fortnite video settings once.' (Format-ScreenSize ([string]$p.res))) }
    return (Tx 'Close Fortnite: your new settings are written once it closes.')
}

# { Message = for the log / step lines; Hint = what the player must know now }
function Sync-FortniteStretch($Profile) {
    $out = [pscustomobject]@{ Message = ''; Hint = '' }
    try {
        Clear-PendingGfx
        $res = [string]$Profile.res
        if (-not $res -or -not (Test-Path -LiteralPath $script:App.IniPath)) { return $out }
        $running = [bool](Test-FortniteRunning)
        # another game is the active one and Fortnite is closed: its file is none of our business
        if (-not $running -and (Get-Command Test-GameFeature -ErrorAction SilentlyContinue) -and -not (Test-GameFeature 'graphics' ([string]$script:ApplyGameId))) { return $out }
        $lines = Read-IniLines $script:App.IniPath
        # never exclusive fullscreen at a stretched size, not even when the file already has it
        $mode = if ([string]$Profile.wmode -eq 'win' -and [bool]$Profile.mGfx) { -1 } else { 1 }
        $changes = @(Get-StretchGameChanges $res $mode)
        if (-not @($changes | Where-Object { Test-GfxChangeDiffers $lines $_ }).Count) { return $out }
        if (Test-GameConfigBlocked) {
            $out.Hint = Tx 'Game safety: Fortnite''s file is not edited. Set {0} in the game.' (Format-ScreenSize $res)
            return $out
        }
        Update-GfxSnapshot $changes
        if ($running) {
            Add-PendingGfx $changes $res
            $script:WatcherStarted = [bool](Start-RestoreWatcher)
            if (Test-GameFollowsScreen) {
                $out.Message = Tx 'Stretched: Fortnite follows your screen.'   # no hint, no restart; the file is written when it closes
                Write-Log INFO "Fortnite is borderless: follows the screen at $res, no restart needed"
            } else {
                $out.Hint = Get-PendingStretchText
                $out.Message = $out.Hint
            }
        } else {
            $g = Invoke-GfxApply $changes $null
            if (-not $g.Ok) { $out.Hint = $g.Message }
            $out.Message = if ($g.Ok) { Tx 'Fortnite set to {0}' (Format-ScreenSize $res) } else { $g.Message }
            Write-Log INFO "Fortnite follows the screen: $res mode=$mode ok=$($g.Ok) changed=$($g.Changed)"
        }
    } catch { Write-Log WARN "Fortnite resolution: $($_.Exception.Message)" }
    return $out
}

# Fortnite closed: what was waiting is written. Returns a message or $null.
function Invoke-PendingGfxFile {
    $p = Get-PendingGfx
    if (-not $p) { return $null }
    if (-not $script:Store.state.active -and -not (Test-GameKept)) { Clear-PendingGfx; return $null }
    if (-not (Test-SettleElapsed)) { return $null }
    $res = [string]$p.res
    $changes = @(@($p.changes) | Where-Object { $_ -and $_.key } | ForEach-Object { New-GfxChange ([string]$_.section) ([string]$_.key) ([string]$_.value) ([bool]$_.only) })
    Clear-PendingGfx
    try {
        if (-not $changes.Count -or (Test-GameConfigBlocked)) { return $null }
        Update-GfxSnapshot $changes
        $g = Invoke-GfxApply $changes $null
        if (-not $g.Ok) { Write-Log WARN "Waiting Fortnite settings: $($g.Message)"; return $null }
        if (-not $g.Changed) { return $null }
        if ($res) { return (Tx 'Fortnite will open at {0}.' (Format-ScreenSize $res)) }
        return (Tx 'Fortnite settings applied')
    } catch { Write-Log WARN "Waiting Fortnite settings: $($_.Exception.Message)" }
    return $null
}

# ---------- In-game resolution when FastConfig stretches the screen ----------
# The game saves the stretched size by itself while the screen is stretched, Graphics part on or not: the resolution keys
# are snapshotted at every stretch, and what was stretched is remembered (state.stretchRes / stretchNative).
function Save-StretchOriginal([string]$Res, [string]$Device = '') {
    $n = @(& $script:DisplayIO.Native $Device)
    $script:Store.state | Add-Member -NotePropertyName stretchRes -NotePropertyValue $Res -Force
    $script:Store.state | Add-Member -NotePropertyName stretchNative -NotePropertyValue ('{0}x{1}' -f $n[0], $n[1]) -Force
    Update-GfxSnapshot @($script:GfxResKeys | ForEach-Object { New-GfxChange '*' $_ '' $true })
    Save-Store
}

# Fortnite settings of a preset chosen while the game was open (and could not be restarted): written once it closed.
function Invoke-PendingApply {
    $p = $script:PendingApply
    if (-not $p) { return $null }
    if (-not $script:Store.state.active -or -not $p.mGfx) { $script:PendingApply = $null; return $null }
    if (-not (Test-SettleElapsed)) { return $null }
    $script:PendingApply = $null
    try {
        $changes = @(Get-ProfileGfxChanges $p)
        Update-GfxSnapshot $changes
        $g = Invoke-GfxApply $changes $null
        if (-not $g.Ok) { Write-Log WARN "Deferred preset settings: $($g.Message)"; return $null }
        if ($g.Changed) { return (Tx 'Fortnite settings of "{0}" applied' ([string]$p.name)) }
    } catch { Write-Log ERROR "Deferred preset settings: $($_.Exception.Message)" }
    return $null
}

# ---------- Rendering mode (Performance / DirectX 12 / DirectX 11 / leave as in game) ----------
# The Fortnite game profile's own choice (gameProfiles 'fortnite'.renderer), independent of presets, the graphics module
# switches and Activate. Written to Fortnite's file at once when the game is closed, else right after it closes, and looked at
# again whenever it is closed, so the next launch is right. Back to normal leaves it; the emergency reset puts the original back.
$script:RendSawGame = $false; $script:RendGoneAt = $null; $script:RendWatcher = $false; $script:RendSeen = $null

# Fortnite's line now: '' = no line (the game's own default), $null = no file yet / unreadable. Read again only when it changed.
function Get-RendererInFile {
    try {
        $p = [string]$script:App.IniPath
        if (-not $p -or -not [IO.File]::Exists($p)) { return $null }
        $i = New-Object IO.FileInfo $p; $stamp = "$p|$($i.LastWriteTimeUtc.Ticks)|$($i.Length)"
        if (-not $script:RendSeen -or $script:RendSeen.Stamp -ne $stamp) { $script:RendSeen = @{ Stamp = $stamp; Value = [string](Get-IniValue (Read-IniLines $p) $script:SecRhi 'PreferredFeatureLevel') } }
        return [string]$script:RendSeen.Value
    } catch { return $null }
}

# What Activate wrote before 0.9.4 for the loaded preset ('' = it left the renderer alone). Only for the one-time migration.
function Get-LegacyRenderer($P) {
    try {
        $v = [string](Get-ModProp $P 'rend')
        if (-not $v -or $script:RendValues -notcontains $v -or -not (Test-ModTrue (Get-ModProp $P 'mGfx'))) { return '' }
        $raw = Get-ModProp $P 'gfxParts'
        $listed = ($null -eq $raw) -or @($raw).Count -eq 0 -or @($raw) -contains 'gfxrenderer'
        # what was off Home before the hearts went (0.9.4, Invoke-NavMigration) still counts as off here
        $was = @(Get-ModProp (Get-ModProp $script:Store.settings 'navLegacy') 'homeHidden')
        if (($listed -and (Test-HomeHeart 'gfxperf') -and $was -notcontains 'gfxperf') -or ($was -notcontains 'gfx' -and $was -notcontains 'gfxperf' -and (Test-RendererImplied $P))) { return $v }
    } catch { Write-Log WARN "Rendering mode, old setting: $($_.Exception.Message)" }
    return ''
}

# '' (leave as in game) | es31 | sm6 | sm5. Never chosen yet: Performance when the file says so (the player plays in it), else
# what Activate did before; decided once the first run is over, kept from then on.
function Get-RendererChoice {
    if (-not $script:Store -or -not (Get-Command Get-GameProfile -ErrorAction SilentlyContinue)) { return '' }
    $p = Get-GameProfile 'fortnite'
    if (-not $p -or -not $p.PSObject.Properties['renderer']) { return '' }
    if ($p.renderer -is [string]) { return [string]$p.renderer }
    if (-not (ConvertTo-FlagBool $script:Store.settings.firstRunDone $false)) { return '' }   # first run not over: nothing is written for the player
    $v = if ((Get-RendererInFile) -eq 'es31') { 'es31' } else { Get-LegacyRenderer $script:Cur }
    $p.renderer = [string]$v
    # FastConfig is on and already wrote a renderer: its original is kept for the emergency reset
    $old = @(@($script:Store.snapshot) | Where-Object { $_ -and $_.key -eq 'PreferredFeatureLevel' })
    if ($old.Count -and $null -eq $p.rendererOriginal) { $p.rendererOriginal = [string]$old[0].value }
    Save-Store
    Write-Log INFO "Rendering mode: starts as '$v'"
    return [string]$v
}

# The file brought to the choice. Returns off | nofile | blocked | ok | waiting | written | failed.
# -Now: asked by the player or just before a launch (no settle delay after the game closed).
function Sync-RendererChoice([switch]$Now) {
    try {
        if (-not $script:Store) { return 'off' }
        $ini = [string]$script:App.IniPath
        # a test run (its own data folder) never touches the player's real Fortnite file
        if ($env:TRYHARD_DATA -and $env:LOCALAPPDATA -and $ini.StartsWith((Join-Path $env:LOCALAPPDATA 'FortniteGame'), [StringComparison]::OrdinalIgnoreCase)) { return 'off' }
        $want = Get-RendererChoice
        if (-not $want) { Set-RendererPending ''; return 'off' }
        $have = Get-RendererInFile
        if ($null -eq $have) { return 'nofile' }
        if (Test-GameConfigBlocked) { Set-RendererPending ''; return 'blocked' }
        if ($have -ieq $want) { Set-RendererPending ''; $script:RendGoneAt = $null; return 'ok' }
        if (Test-FortniteRunning) {
            $script:RendSawGame = $true; $script:RendGoneAt = $null
            Set-RendererPending $want   # the game rewrites its file when it closes: written after that
            if (-not $script:RendWatcher) { $script:RendWatcher = [bool](Start-RestoreWatcher) }
            return 'waiting'
        }
        if (-not $Now -and $script:RendSawGame -and $script:GameSettleMs -gt 0) {
            if (-not $script:RendGoneAt) { $script:RendGoneAt = Get-Date }
            if (((Get-Date) - $script:RendGoneAt).TotalMilliseconds -lt $script:GameSettleMs) { return 'waiting' }
        }
        $p = Get-GameProfile 'fortnite'
        if ($null -eq $p.rendererOriginal) { $p.rendererOriginal = $(if ($have) { $have } else { 'sm6' }) }
        $g = Invoke-GfxApply @(New-GfxChange $script:SecRhi 'PreferredFeatureLevel' $want $false) $null   # creates the line when missing
        if (-not $g.Ok) { Write-Log WARN "Rendering mode: $($g.Message)"; return 'failed' }
        $script:RendSawGame = $false; $script:RendGoneAt = $null; $script:RendSeen = $null; $script:RendWatcher = $false
        Set-RendererPending ''
        Save-Store
        Write-Log INFO "Rendering mode written: $want"
        return 'written'
    } catch { Write-Log WARN "Rendering mode: $($_.Exception.Message)"; return 'failed' }
}

function Get-RendererName([string]$Value) {
    switch ($Value) { 'es31' { return (Tx 'Performance') } 'sm5' { return 'DirectX 11' } default { return 'DirectX 12' } }   # no line = the game's default, DirectX 12   # i18n-ok
}

# The line under the choice: what Fortnite's file says now, so the player knows what the next launch uses.
function Get-RendererStatusText([bool]$Running = $false) {
    $have = Get-RendererInFile
    if ($null -eq $have) { return (Tx 'Fortnite has no settings file yet: start the game once.') }
    if (Test-GameConfigBlocked) { return (Tx 'Game safety: FastConfig does not write Fortnite''s file.') }
    $want = Get-RendererChoice
    $now = Get-RendererName $have
    if (-not $want) { return (Tx 'Fortnite''s file says {0}. FastConfig leaves it that way.' $now) }
    if ($have -ieq $want -or ($want -eq 'sm6' -and -not $have)) { return (Tx 'Fortnite''s file says {0}: the next launch uses it.' $now) }
    if ($Running) { return (Tx 'Fortnite''s file says {0}. {1} is written when the game closes.' $now (Get-RendererName $want)) }
    return (Tx 'Fortnite''s file says {0}. {1} is not written yet.' $now (Get-RendererName $want))
}

# The player picked a mode (Home, Fortnite page, first run). Written at once when the game is closed.
function Set-RendererChoice([string]$Value) {
    if ($script:RendValues -notcontains $Value) { return 'failed' }
    $p = Get-GameProfile 'fortnite'
    $p.renderer = $Value
    Save-Store
    return (Sync-RendererChoice -Now)
}
