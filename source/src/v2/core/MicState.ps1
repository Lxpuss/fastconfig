# Mic overlay module: the state of the Windows default microphone (open / muted + live level) as a small overlay, plus its own
# global mute hotkey. Reading and drawing: src\ui\MicOverlay.cs (Core Audio, background thread, overlay UI thread); page:
# src\app\MicPage.ps1; optional experimental Discord mute state: src\ui\DiscordRpc.cs.
#   settings.micOverlay = ONE object, global; every field is rebuilt and clamped by ConvertTo-MicConfig:
#     on            master switch (Active). Off = no thread, no timer, no window, no hotkey
#     advanced      the page shows the Advanced level
#     icon          tile | mic | circle | dot | none          meter  bar | wave | ring | none        label  state | device | none
#     scale 50..300 %, pad 2..24, radius 0..40, opacity 20..100, liveOpacity 20..100 (opacity while live and silent)
#     live / muted / idle / text / plate   '#RRGGBB' or a colour effect 'fx:...' (rainbow etc.: the shared ColorFx clock)
#     plateStyle solid | outline | none, plateAlpha 10..100, rim, hot (top meter segments warm)
#     mode          always | muted (only while muted) | change (appears for 'seconds' after a change; holdMuted keeps it while muted)
#     fadeMs 0..1500, seconds 1..30, anchor tl|tr|bl|br|tc|bc|free + offX / offY 0..400 + x / y 0..1000 (free), onlyPlaying (game running)
#     beep          a short system sound when the hotkey toggles the microphone (off by default)
#     discord       EXPERIMENTAL, off by default: Discord's own mute state through Discord's local RPC (needs the player's own
#                   Discord developer application). discordId = application ID (digits). discordSecret / discordToken /
#                   discordRefresh = protected for this Windows user (DPAPI via ConvertFrom-SecureString), never in a backup.
#   settings.hotkeys.micToggle  global mute / unmute of the Windows default microphone (shared hotkey system, conflicts checked).
# Nothing is read from the audio system until the module is Active; nothing leaves the PC (Discord's RPC is local, the token
# exchange with discord.com happens only when the experimental option is on).

$script:MicNameKeys = @('Tile', 'Mic', 'Circle', 'Dot', 'None', 'Bars', 'Wave', 'Ring', 'Muted / Live', 'Device name', 'Always', 'Only when muted', 'On change')   # i18n: keys
$script:MicIcons = @('tile', 'mic', 'circle', 'dot', 'none'); $script:MicIconNames = @('Tile', 'Mic', 'Circle', 'Dot', 'None')   # i18n-ok
$script:MicMeters = @('bar', 'wave', 'ring', 'none'); $script:MicMeterNames = @('Bars', 'Wave', 'Ring', 'None')   # i18n-ok
$script:MicLabels = @('state', 'device', 'none'); $script:MicLabelNames = @('Muted / Live', 'Device name', 'None')   # i18n-ok
$script:MicModes = @('always', 'muted', 'change'); $script:MicModeNames = @('Always', 'Only when muted', 'On change')   # i18n-ok
$script:MicAnchors = @('tl', 'tr', 'bl', 'br', 'tc', 'bc', 'free')
$script:MicAnchorNames = @('Top left', 'Top right', 'Bottom left', 'Bottom right', 'Top centre', 'Bottom centre', 'Free (drag)')   # i18n: keys
$script:MicThemes = [ordered]@{
    green = @{ name = 'Green / red'; live = '#54DE8E'; muted = '#F05858' }
    white = @{ name = 'White / red'; live = '#FFFFFF'; muted = '#F05858' }
    blue  = @{ name = 'Cyan / pink'; live = '#00D9FF'; muted = '#FF3B8E' }
    rainbow = @{ name = 'Rainbow / red'; live = 'rainbow'; muted = '#F05858' }
}
$script:MicColors = @('#54DE8E', '#FFFFFF', '#00D9FF', '#FFD60A', '#A66BFF', '#FF8A00', '#F05858', '#FF3B8E')
$script:MicFields = @('on', 'advanced', 'icon', 'meter', 'label', 'scale', 'pad', 'radius', 'opacity', 'liveOpacity', 'live', 'muted', 'idle', 'text', 'plate', 'plateStyle', 'plateAlpha', 'rim', 'hot', 'mode', 'seconds', 'holdMuted', 'fadeMs', 'anchor', 'offX', 'offY', 'x', 'y', 'onlyPlaying', 'beep', 'discord', 'discordId', 'discordSecret', 'discordToken', 'discordRefresh')

function Get-MicProp($O, [string]$Name) {
    if ($null -eq $O -or $O -is [string] -or $O -is [ValueType] -or $O -is [array]) { return $null }
    if ($O -is [Collections.IDictionary]) { if ($O.Contains($Name)) { return $O[$Name] }; return $null }
    $p = $O.PSObject.Properties[$Name]; if ($p) { return $p.Value }; return $null
}
function ConvertTo-MicInt($V, [int]$Min, [int]$Max, [int]$Default) {
    if ($null -eq $V -or $V -is [bool] -or $V -is [array]) { return $Default }
    $d = 0.0
    if (-not [double]::TryParse([string]$V, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d) -or [double]::IsNaN($d) -or [double]::IsInfinity($d)) { return $Default }
    return [int][Math]::Max([double]$Min, [Math]::Min([double]$Max, [Math]::Round($d)))
}
function ConvertTo-MicBool($V, [bool]$Default) {
    if ($V -is [bool]) { return $V }
    if ($V -is [string]) { if ($V -ieq 'true') { return $true }; if ($V -ieq 'false') { return $false } }
    return $Default
}
function ConvertTo-MicChoice($V, [string[]]$List, [string]$Default) {
    if ($V -is [string]) { foreach ($m in $List) { if ($V.Trim() -ieq $m) { return $m } } }
    return $Default
}
# '#RRGGBB' or an effect 'fx:...' / 'rainbow' (shared ColorFx); anything else = the default
function ConvertTo-MicSpec($V, [string]$Default) {
    if ($V -is [string] -and $V.Trim() -match '\A#[0-9A-Fa-f]{6}\z') { return $V.Trim().ToUpperInvariant() }
    if ($V -is [string] -and $V.Trim() -ne '' -and (Get-Command ConvertTo-ColorSpec -ErrorAction SilentlyContinue)) { $r = ConvertTo-ColorSpec $V '' ; if ($r) { return $r } }
    return $Default
}
# Protected strings are base64-ish DPAPI hex: letters, digits only, bounded
function ConvertTo-MicBlob($V) { if ($V -is [string] -and $V.Length -le 4000 -and $V -match '\A[0-9A-Za-z+/=]*\z') { return $V }; return '' }

function ConvertTo-MicConfig($Raw = $null) {
    $g = { param($n) Get-MicProp $Raw $n }
    [pscustomobject]@{
        on = ConvertTo-MicBool (& $g 'on') $false
        advanced = ConvertTo-MicBool (& $g 'advanced') $false
        icon = ConvertTo-MicChoice (& $g 'icon') $script:MicIcons 'tile'
        meter = ConvertTo-MicChoice (& $g 'meter') $script:MicMeters 'bar'
        label = ConvertTo-MicChoice (& $g 'label') $script:MicLabels 'state'
        scale = ConvertTo-MicInt (& $g 'scale') 50 300 100
        pad = ConvertTo-MicInt (& $g 'pad') 2 24 8
        radius = ConvertTo-MicInt (& $g 'radius') 0 40 14
        opacity = ConvertTo-MicInt (& $g 'opacity') 20 100 100
        liveOpacity = ConvertTo-MicInt (& $g 'liveOpacity') 20 100 100
        live = ConvertTo-MicSpec (& $g 'live') '#54DE8E'
        muted = ConvertTo-MicSpec (& $g 'muted') '#F05858'
        idle = ConvertTo-MicSpec (& $g 'idle') '#8A8A94'
        text = ConvertTo-MicSpec (& $g 'text') '#FFFFFF'
        plate = ConvertTo-MicSpec (& $g 'plate') '#121216'
        plateStyle = ConvertTo-MicChoice (& $g 'plateStyle') @('solid', 'outline', 'none') 'solid'
        plateAlpha = ConvertTo-MicInt (& $g 'plateAlpha') 10 100 90
        rim = ConvertTo-MicBool (& $g 'rim') $true
        hot = ConvertTo-MicBool (& $g 'hot') $true
        mode = ConvertTo-MicChoice (& $g 'mode') $script:MicModes 'always'
        seconds = ConvertTo-MicInt (& $g 'seconds') 1 30 3
        holdMuted = ConvertTo-MicBool (& $g 'holdMuted') $true
        fadeMs = ConvertTo-MicInt (& $g 'fadeMs') 0 1500 250
        anchor = ConvertTo-MicChoice (& $g 'anchor') $script:MicAnchors 'tl'
        offX = ConvertTo-MicInt (& $g 'offX') 0 400 24
        offY = ConvertTo-MicInt (& $g 'offY') 0 400 24
        x = ConvertTo-MicInt (& $g 'x') 0 1000 20
        y = ConvertTo-MicInt (& $g 'y') 0 1000 20
        onlyPlaying = ConvertTo-MicBool (& $g 'onlyPlaying') $false
        beep = ConvertTo-MicBool (& $g 'beep') $false
        discord = ConvertTo-MicBool (& $g 'discord') $false
        discordId = $(& { $v = & $g 'discordId'; if ($v -is [string] -and $v.Trim() -match '\A[0-9]{15,25}\z') { $v.Trim() } else { '' } })
        discordSecret = ConvertTo-MicBlob (& $g 'discordSecret')
        discordToken = ConvertTo-MicBlob (& $g 'discordToken')
        discordRefresh = ConvertTo-MicBlob (& $g 'discordRefresh')
    }
}
# The config for a backup / share: never the Discord secret or tokens
function Get-MicConfigPublic($Cfg) { $c = ConvertTo-MicConfig $Cfg; $c.discordSecret = ''; $c.discordToken = ''; $c.discordRefresh = ''; return $c }

$script:MicCfgRef = $null
function Get-MicConfig {
    $s = $script:Store.settings
    $p = $s.PSObject.Properties['micOverlay']
    if ($p -and $null -ne $p.Value -and [object]::ReferenceEquals($p.Value, $script:MicCfgRef)) { return $p.Value }
    $c = ConvertTo-MicConfig $(if ($p) { $p.Value } else { $null })
    if ($p) { $s.micOverlay = $c } else { $s | Add-Member -NotePropertyName micOverlay -NotePropertyValue $c -Force }
    $script:MicCfgRef = $c
    return $c
}
function Save-MicSoon { if ($script:SaveTimer) { $script:SaveDirty = $true; $script:SaveTimer.Stop(); $script:SaveTimer.Start() } else { Save-Store } }

function Set-MicTheme($Cfg, [string]$Theme) {
    $t = $script:MicThemes[$Theme]; if (-not $t) { return $false }
    $Cfg.live = $t.live; $Cfg.muted = $t.muted; return $true
}

# Discord secrets are protected for this Windows user (DPAPI); a blob from another user / PC simply reads back as ''.
function Protect-MicText([string]$Plain) {
    if (-not $Plain) { return '' }
    try { return (ConvertTo-SecureString $Plain -AsPlainText -Force | ConvertFrom-SecureString) } catch { return '' }
}
function Unprotect-MicText([string]$Blob) {
    if (-not $Blob) { return '' }
    try {
        $ss = ConvertTo-SecureString $Blob
        $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($ss)
        try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b) }
    } catch { return '' }
}

# ---------- text for the page (pure) ----------
function Get-MicStatusText($Mon, $Cfg) {
    if (-not $Cfg.on) { return (Tx 'Off. Turn Active on to read the microphone.') }
    if (-not $Mon) { return (Tx 'Starting...') }
    if (-not $Mon.Available) { $e = [string]$Mon.Error; if ($e) { return $e }; return (Tx 'Looking for the microphone...') }
    if ($Mon.Muted) { return (Tx '{0}: muted' $Mon.Name) }
    return (Tx '{0}: open' $Mon.Name)
}
function Get-MicDiscordText($Rpc, $Cfg) {
    if (-not $Cfg.discord) { return (Tx 'Off.') }
    if (-not $Rpc) { return (Tx 'Starts with the module (Active).') }
    return [string]$Rpc.Text
}

# ---------- the style the C# overlay draws ----------
function New-MicStyle($Cfg, [bool]$GameOk = $true) {
    $s = New-Object MicStyle
    $s.Icon = $Cfg.icon; $s.Meter = $Cfg.meter; $s.Label = $Cfg.label; $s.Scale = $Cfg.scale; $s.Pad = $Cfg.pad; $s.Radius = $Cfg.radius
    $s.Opacity = $Cfg.opacity; $s.LiveOpacity = $Cfg.liveOpacity; $s.PlateAlpha = $Cfg.plateAlpha; $s.FadeMs = $Cfg.fadeMs; $s.Seconds = $Cfg.seconds
    $s.LiveSpec = $Cfg.live; $s.MutedSpec = $Cfg.muted; $s.IdleSpec = $Cfg.idle; $s.TextSpec = $Cfg.text; $s.PlateSpec = $Cfg.plate
    $s.PlateStyle = $Cfg.plateStyle; $s.Rim = $Cfg.rim; $s.Hot = $Cfg.hot; $s.Discord = [bool]$Cfg.discord; $s.HoldMuted = $Cfg.holdMuted
    $s.Mode = $Cfg.mode; $s.Anchor = $Cfg.anchor; $s.OffX = $Cfg.offX; $s.OffY = $Cfg.offY; $s.GameOk = $GameOk
    return $s
}

# ---------- service ----------
# Exists only while the module is Active: the monitor thread, the overlay window, and (only with 'only in a game' or Discord on)
# a 1 s timer. Module Active but the overlay hidden by its own rule: only the monitor thread (250 ms, a few COM calls).
$script:Mic = @{ Mon = $null; Win = $null; Rpc = $null; Timer = $null; Started = $false; Moving = $false; Backend = $null; TokenSeen = 0 }

function Test-MicOn {
    $c = Get-MicConfig
    if (-not $c.on) { return $false }
    if (Get-Command Test-Feature -ErrorAction SilentlyContinue) { return [bool](Test-Feature 'mic') }
    return $true
}
function Test-MicRunning { [bool]$script:Mic.Started }
function Get-MicGameOk([bool]$Need) {
    if (-not $Need) { return $true }
    if (Get-Command Test-Playing -ErrorAction SilentlyContinue) { return [bool](Test-Playing) }
    return $true
}
function Start-MicOverlay {
    $m = $script:Mic
    if ($m.Started -or $script:Headless) { return $false }
    if (-not ('MicMonitor' -as [type])) { return $false }
    $m.Started = $true
    $m.Mon = if ($m.Backend) { [MicMonitor]::new($m.Backend) } else { [MicMonitor]::new() }
    $m.Mon.Start()
    Sync-MicOverlay   # creates the window, unless Game safety blocks it
    return $true
}
function Stop-MicOverlay {
    $m = $script:Mic
    if ($m.Timer) { try { $m.Timer.Stop(); $m.Timer.Dispose() } catch { }; $m.Timer = $null }
    $w = $m.Win
    if ($w -and -not $w.IsDisposed) { try { $w.Hide(); $w.Close(); $w.Dispose() } catch { } }
    $m.Win = $null
    if ($m.Rpc) { try { $m.Rpc.Stop() } catch { }; $m.Rpc = $null }
    if ($m.Mon) { try { $m.Mon.Dispose() } catch { }; $m.Mon = $null }
    $m.Started = $false; $m.Moving = $false
}
function Update-MicOverlay {
    if (Test-MicOn) { [void](Start-MicOverlay); if ($script:Mic.Started) { Sync-MicOverlay } } elseif ($script:Mic.Started -or $script:Mic.Win) { Stop-MicOverlay }
}
# The settings changed: new style, Discord started / stopped, the 1 s timer only if something needs it.
function Sync-MicOverlay {
    $m = $script:Mic; $c = Get-MicConfig
    if (-not $m.Started) { if (Get-Command Update-MicPreview -ErrorAction SilentlyContinue) { Update-MicPreview }; return }
    # Game safety: no window while a protected game runs (the mute key keeps working), back after it
    if ((Test-Path Function:\Test-SafetyBlocked) -and (Test-SafetyBlocked 'otherOverlays')) {
        if ($m.Win -and -not $m.Win.IsDisposed) { try { $m.Win.Hide(); $m.Win.Close(); $m.Win.Dispose() } catch { } }
        $m.Win = $null; $m.Moving = $false
    } elseif (-not $m.Win -or $m.Win.IsDisposed) {
        $m.Win = New-Object MicWindow
        $m.Win.PermX = $c.x; $m.Win.PermY = $c.y
        $m.Win.add_PositionCommitted({ Save-MicPosition })
    }
    # Discord (experimental): only while the option is on
    if ($c.discord -and -not $m.Rpc -and ('DiscordRpc' -as [type])) {
        $r = New-Object DiscordRpc
        $r.ClientId = [string]$c.discordId; $r.ClientSecret = Unprotect-MicText $c.discordSecret
        $r.AccessToken = Unprotect-MicText $c.discordToken; $r.RefreshToken = Unprotect-MicText $c.discordRefresh
        $m.Rpc = $r; $m.TokenSeen = $r.TokenVersion; $r.Start()
    } elseif (-not $c.discord -and $m.Rpc) { try { $m.Rpc.Stop() } catch { }; $m.Rpc = $null }
    elseif ($c.discord -and $m.Rpc -and ($m.Rpc.ClientId -ne $c.discordId -or $m.Rpc.ClientSecret -ne (Unprotect-MicText $c.discordSecret))) {
        $m.Rpc.Stop(); $m.Rpc.ClientId = [string]$c.discordId; $m.Rpc.ClientSecret = Unprotect-MicText $c.discordSecret; $m.Rpc.Start()
    }
    $w = $m.Win
    if ($w -and -not $w.IsDisposed) {
        $w.PermX = $c.x; $w.PermY = $c.y
        $w.Attach($m.Mon, $m.Rpc)
        $w.Apply((New-MicStyle $c (Get-MicGameOk $c.onlyPlaying)))
    }
    $need = ($c.onlyPlaying -or $c.discord)
    if ($need -and -not $m.Timer) {
        $t = New-Object Windows.Forms.Timer; $t.Interval = 1000; $t.Add_Tick({ Invoke-MicTick }); $m.Timer = $t; $t.Start()
    } elseif (-not $need -and $m.Timer) { try { $m.Timer.Stop(); $m.Timer.Dispose() } catch { }; $m.Timer = $null }
    if (Get-Command Update-MicPreview -ErrorAction SilentlyContinue) { Update-MicPreview }
}
function Invoke-MicTick {
    try {
        $m = $script:Mic; if (-not $m.Started) { return }
        $c = Get-MicConfig
        if (-not (Test-MicOn)) { Stop-MicOverlay; return }
        if ($m.Win -and -not $m.Win.IsDisposed -and $c.onlyPlaying) { $m.Win.Apply((New-MicStyle $c (Get-MicGameOk $true))) }
        # Discord handed us new tokens: keep them, protected for this Windows user
        if ($m.Rpc -and $m.Rpc.TokenVersion -ne $m.TokenSeen) {
            $m.TokenSeen = $m.Rpc.TokenVersion
            $c.discordToken = Protect-MicText $m.Rpc.AccessToken; $c.discordRefresh = Protect-MicText $m.Rpc.RefreshToken
            Save-MicSoon
        }
        if (Get-Command Update-MicPreview -ErrorAction SilentlyContinue) { Update-MicPreview }
    } catch { try { Write-Log WARN "Mic tick: $($_.Exception.Message)" } catch { } }
}
function Save-MicPosition {
    $w = $script:Mic.Win; if (-not $w -or $w.IsDisposed) { return }
    $c = Get-MicConfig; $c.anchor = 'free'; $c.x = [int]$w.PermX; $c.y = [int]$w.PermY
    Save-MicSoon
    if (Get-Command Sync-MicPage -ErrorAction SilentlyContinue) { Sync-MicPage }
}

# ---------- actions ----------
function Set-MicOn([bool]$On) {
    $c = Get-MicConfig; $c.on = $On; Save-Store
    if ($On) { Update-MicOverlay } else { Stop-MicOverlay }
    if (Get-Command Update-ModuleHotkeys -ErrorAction SilentlyContinue) { try { [void](Update-ModuleHotkeys) } catch { } }   # its key is held only while it is on
}
# Hotkey / button: mute <-> unmute the Windows default microphone. Returns $true when it is MUTED now, $null when it cannot.
function Switch-MicMute {
    $m = $script:Mic
    if (-not $m.Mon) { return $null }
    $was = [bool]$m.Mon.Muted
    $now = [bool]$m.Mon.Toggle()
    if (-not $m.Mon.LastRequestOk -and $now -eq $was) { return $null }
    if ((Get-MicConfig).beep) { try { if ($now) { [Media.SystemSounds]::Hand.Play() } else { [Media.SystemSounds]::Asterisk.Play() } } catch { } }
    return $now
}
function Show-MicTest {
    $w = $script:Mic.Win; if (-not $w -or $w.IsDisposed) { return $false }
    $w.Demo(4, $false); return $true
}
function Start-MicMove {
    $m = $script:Mic; if (-not $m.Started -or -not $m.Win) { return $false }
    $m.Moving = $true; $m.Win.EditMode = $true; return $true
}
function Stop-MicMove {
    $m = $script:Mic; if (-not $m.Moving) { return }
    $m.Moving = $false; if ($m.Win -and -not $m.Win.IsDisposed) { $m.Win.EditMode = $false }
}
function Test-MicMoving { [bool]$script:Mic.Moving }
function Reset-MicPosition { $c = Get-MicConfig; $c.anchor = 'tl'; $c.offX = 24; $c.offY = 24; $c.x = 20; $c.y = 20; Save-Store; Sync-MicOverlay }

function Get-MicHotkeyLabels { [ordered]@{ micToggle = 'Mute / unmute the microphone' } }   # i18n: keys
function Invoke-MicHotkey([string]$Key) {
    if (-not (Test-MicOn)) { return }
    if ($Key -eq 'micToggle') {
        $r = Switch-MicMute
        if ($null -eq $r) { if (Get-Command Show-ModuleOsd -ErrorAction SilentlyContinue) { Show-ModuleOsd (Tx 'Microphone') $false (Tx 'Not found') 'mic' }; return }
        if (Get-Command Show-ModuleOsd -ErrorAction SilentlyContinue) { Show-ModuleOsd (Tx 'Microphone') (-not $r) $(if ($r) { Tx 'Muted' -C mic } else { Tx 'Live' -C mic }) 'mic' }
    }
}
