# Three modules over one capture engine (src\native\Capture.cs, docs\CLIPS-STUDY.md):
#   clips      : the last N seconds are kept in memory, a shortcut writes them to an MP4   (settings.clips)
#   screenrec  : a shortcut starts and stops a recording to an MP4                          (settings.screenRec)
#   screenshot : a shortcut saves the screen as a PNG                                      (settings.screenshot)
# Each has its own page (src\app\CapturePages.ps1), settings, folder and shortcut, and is off until switched on.
# Nothing runs for a module that is off: the 500 ms timer lives only while clips is on, a recording or a screenshot is
# under way, or a file is being closed. The shortcuts are held only while their module is on (src\app\Hotkeys.ps1).

$script:CaptureModuleIds = @('clips', 'screenrec', 'screenshot')
$script:CaptureKeys = @{ clips = 'clips'; screenrec = 'screenRec'; screenshot = 'screenshot' }   # module id -> settings key
$script:CaptureHotkeys = @{ clips = 'clipSave'; screenrec = 'recToggle'; screenshot = 'shot' }
$script:CaptureDefaultKeys = @{ clipSave = 'Ctrl + F8'; recToggle = 'Ctrl + F7'; shot = 'Ctrl + F6' }   # i18n-ok (stored form, shown with Format-HotkeyLabel)
$script:ClipLengths = @(15, 30, 60, 120, 180, 300)
$script:CaptureHeights = @{ source = 0; '1440' = 1440; '1080' = 1080; '720' = 720 }
$script:CaptureQualities = @{ low = 0; medium = 1; high = 2 }
$script:Cap = @{ Replay = $null; ReplayKey = ''; ReplayTarget = $null; RetryAt = [DateTime]::MinValue; ReplayError = ''
    Rec = $null; RecTarget = $null; RecError = ''; Closing = (New-Object Collections.ArrayList); Last = @{}; Timer = $null; Used = @{}; Ticks = 0; CfgRef = @{} }

# Everything that touches the real PC, replaced by the tests (their own window, never the desktop).
$script:CapIO = @{
    Live = { -not $script:Headless }   # -Shots and tests never start a capture on their own
    GameWindow = {   # the window of a picked game that runs, else $null (the process list only: the game is never opened)
        foreach ($gid in @(Get-SelectedGameIds)) {
            $g = Get-GameInfo $gid; if (-not $g) { continue }
            foreach ($exe in @($g.Exes)) {
                $name = [IO.Path]::GetFileNameWithoutExtension([string]$exe)
                if (('ProcCache' -as [type]) -and -not [ProcCache]::Running($name)) { continue }   # the cached process list: this runs on the window thread
                foreach ($p in @(Get-Process -Name $name -ErrorAction SilentlyContinue)) {
                    if ($p.MainWindowHandle -ne [IntPtr]::Zero) { return [pscustomobject]@{ Window = $p.MainWindowHandle; Monitor = [IntPtr]::Zero; ProcessId = $p.Id; Name = [string]$g.Name } }
                }
            }
        }
        return $null
    }
    Shape = {   # how the screen of a target is scaled, read only: desktop size, panel size, scaling (Cap.ScreenShape)
        param($Target)
        $v = [Cap]::ScreenShape($Target.Window, $Target.Monitor)
        if (-not $v) { return $null }
        return [pscustomobject]@{ W = $v[0]; H = $v[1]; PanelW = $v[2]; PanelH = $v[3]; Scaling = $v[4]; Fixed = $v[5] }
    }
    Screen = {   # the screen with the window in front
        $m = [Cap]::MonitorFromWindow([Cap]::GetForegroundWindow(), 2)
        return [pscustomobject]@{ Window = [IntPtr]::Zero; Monitor = $m; ProcessId = 0; Name = '' }
    }
    FreeBytes = { param($dir) try { (New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($dir))).AvailableFreeSpace } catch { [long]::MaxValue } }
    Cue = { try { [Media.SystemSounds]::Asterisk.Play() } catch { } }
}

# ---------- Settings ----------
function Get-CaptureValue($Raw, [string]$Name) { if ($null -eq $Raw -or $Raw -is [string]) { return $null }; $p = $Raw.PSObject.Properties[$Name]; if ($p) { return $p.Value }; return $null }
function Get-CaptureChoice($Raw, [string]$Name, [object[]]$Allowed, $Default) {
    $v = Get-CaptureValue $Raw $Name
    foreach ($a in $Allowed) { if ([string]$v -ceq [string]$a) { return $a } }
    return $Default
}
function Get-CaptureFlag($Raw, [string]$Name, [bool]$Default) { $v = Get-CaptureValue $Raw $Name; if ($v -is [bool]) { return $v }; return $Default }
function Get-CaptureFolderValue($Raw) {
    $v = Get-CaptureValue $Raw 'folder'
    if ($v -is [string] -and $v.Length -le 200 -and $v -match '^[A-Za-z]:\\[^<>:"|?*\x00-\x1F]*$') { return $v }   # a local folder, else the default
    return ''
}
# The stored object of one module -> a complete, clean one (missing or odd values take their default).
function ConvertTo-CaptureConfig([string]$Id, $Raw) {
    $o = [ordered]@{ on = (Get-CaptureFlag $Raw 'on' $false); folder = (Get-CaptureFolderValue $Raw); cue = (Get-CaptureFlag $Raw 'cue' $true); keysSet = (Get-CaptureFlag $Raw 'keysSet' $false) }
    $o.stretch = Get-CaptureFlag $Raw 'stretch' $true   # "As on screen (stretched)"
    if ($Id -eq 'screenshot') { $o.cursor = (Get-CaptureFlag $Raw 'cursor' $false); return [pscustomobject]$o }
    $clips = $Id -eq 'clips'
    $o.source = Get-CaptureChoice $Raw 'source' @('game', 'screen') $(if ($clips) { 'game' } else { 'screen' })
    $o.res = Get-CaptureChoice $Raw 'res' @('source', '1440', '1080', '720') '1080'
    $o.quality = Get-CaptureChoice $Raw 'quality' @('low', 'medium', 'high') 'medium'
    $o.fps = [int](Get-CaptureChoice $Raw 'fps' @(30, 60) 60)
    $o.sound = Get-CaptureFlag $Raw 'sound' $true
    $o.soundFrom = Get-CaptureChoice $Raw 'soundFrom' @('game', 'all') $(if ($clips) { 'game' } else { 'all' })
    $o.mic = Get-CaptureFlag $Raw 'mic' $false
    if ($clips) { $o.seconds = [int](Get-CaptureChoice $Raw 'seconds' $script:ClipLengths 30) }
    $o.cursor = Get-CaptureFlag $Raw 'cursor' (-not $clips)
    return [pscustomobject]$o
}
function Get-CaptureConfig([string]$Id) {
    $k = $script:CaptureKeys[$Id]
    $s = $script:Store.settings
    $p = $s.PSObject.Properties[$k]
    if ($p -and $null -ne $p.Value -and [object]::ReferenceEquals($p.Value, $script:Cap.CfgRef[$Id])) { return $p.Value }   # already cleaned
    $c = ConvertTo-CaptureConfig $Id $(if ($p) { $p.Value } else { $null })
    if ($p) { $s.$k = $c } else { $s | Add-Member -NotePropertyName $k -NotePropertyValue $c -Force }
    $script:Cap.CfgRef[$Id] = $c
    return $c
}

function Get-CaptureDefaultFolder([string]$Id) {
    if ($env:TRYHARD_DATA) { $root = Join-Path $env:TRYHARD_DATA 'media' }   # tests: never the real Videos / Pictures
    else { $root = [Environment]::GetFolderPath($(if ($Id -eq 'screenshot') { 'MyPictures' } else { 'MyVideos' })) }
    switch ($Id) {
        'clips' { return (Join-Path $root 'FastConfig\Clips') }
        'screenrec' { return (Join-Path $root 'FastConfig\Recordings') }
        default { return (Join-Path $root 'FastConfig') }
    }
}
function Get-CaptureFolder([string]$Id) { $f = (Get-CaptureConfig $Id).folder; if ($f) { return $f }; return (Get-CaptureDefaultFolder $Id) }

function New-CapturePath([string]$Id) {
    $dir = Get-CaptureFolder $Id
    $word = switch ($Id) { 'clips' { Tx 'Clip' } 'screenrec' { Tx 'Recording' } default { Tx 'Screenshot' } }
    $ext = if ($Id -eq 'screenshot') { 'png' } else { 'mp4' }
    $base = "$word $((Get-Date).ToString('yyyy-MM-dd HH-mm-ss'))"   # i18n-ok (file name, the word is translated above)
    $path = Join-Path $dir "$base.$ext"; $n = 2
    while ($script:Cap.Used.ContainsKey($path) -or [IO.File]::Exists($path)) { $path = Join-Path $dir "$base ($n).$ext"; $n++ }
    $script:Cap.Used[$path] = $true
    return $path
}

# Megabytes the replay buffer takes at most (the picture is compressed before it is kept; sound adds about 11 MB a minute).
function Get-ClipMemoryMB($Cfg) {
    $h = $script:CaptureHeights[[string]$Cfg.res]; if (-not $h) { $h = 1080 }
    $rate = [CaptureEngine]::Bitrate([int]($h * 16 / 9), $h, [int]$Cfg.fps, [int]$script:CaptureQualities[[string]$Cfg.quality])
    $mb = $rate / 8.0 * ([int]$Cfg.seconds + 1) / 1MB
    if ($Cfg.sound) { $mb += 192000.0 * ([int]$Cfg.seconds + 10) / 1MB }
    if ($Cfg.mic) { $mb += 192000.0 * ([int]$Cfg.seconds + 10) / 1MB }
    return [int][Math]::Ceiling($mb)
}

# ---------- Stretched screen ----------
# A 1440x1080 picture that fills a 16:9 screen is seen wider than the game draws it. -> how much wider a pixel is shown
# (1.333 here), or 1 to leave the picture as it is (same shape as the screen, or black bars).
#   1. the desktop has the screen's own shape: nothing to do
#   2. Windows says stretched: stretched. Windows says centred or "keep the ratio": black bars
#   3. Windows says nothing (the screen or the graphics driver scales by itself): black bars if the preset on this
#      resolution asks for them; else stretched when the resolution is narrower than a 16:9 / 16:10 screen
function Resolve-CaptureStretch($Shape, [bool]$WantsBars = $false) {
    if (-not $Shape -or $Shape.W -le 0 -or $Shape.H -le 0 -or $Shape.PanelW -le 0 -or $Shape.PanelH -le 0) { return 1.0 }
    $panel = [double]$Shape.PanelW / $Shape.PanelH
    $a = $panel / ([double]$Shape.W / $Shape.H)
    if ([Math]::Abs($a - 1) -lt 0.01) { return 1.0 }
    if ($Shape.Scaling -eq 3) { return $a }
    if ($Shape.Scaling -eq 2 -or $Shape.Scaling -eq 4) { return 1.0 }
    if ($Shape.Fixed -eq 1) { return $a }
    if ($Shape.Fixed -eq 2) { return 1.0 }
    if (-not $WantsBars -and $a -gt 1 -and $panel -gt 1.55 -and $panel -lt 1.85) { return $a }
    return 1.0
}
# The same for a target, as the screen is now. 1 when the module's "stretched" switch is off or Windows cannot say.
function Get-CaptureStretch($Cfg, $Target) {
    if (-not $Cfg.stretch -or -not $Target) { return 1.0 }
    try {
        $s = & $script:CapIO.Shape $Target
        if (-not $s) { return 1.0 }
        $p = $script:Cur
        $bars = [bool]($p -and [string]$p.res -eq "$($s.W)x$($s.H)" -and -not (Get-PresetStretch $p ([bool]$script:Store.settings.stretch)))
        return [double](Resolve-CaptureStretch $s $bars)
    } catch { Write-Log WARN "Capture, screen shape: $($_.Exception.Message)"; return 1.0 }
}

# ---------- Notices ----------
function Show-CaptureNotice([string]$Id, [string]$State, [bool]$Good = $true) {
    $script:Cap.Notice = "$Id|$State"
    if (Get-Command Show-ModuleOsd -ErrorAction SilentlyContinue) {
        $m = Get-Module $Id
        Show-ModuleOsd (Tx ([string]$m.Title)) $Good $State $(if ($Good) { 'check' } else { 'warn' })   # hidden where notices over the game are not allowed (Fortnite)
    }
}
function Sync-CaptureViews { if (Test-Path Function:\Sync-CapturePages) { try { Sync-CapturePages } catch { Write-Log WARN "Capture pages: $($_.Exception.Message)" } } }

# One result from the engine: a file written, or why not.
function Write-CaptureResult([string]$Id, $Ev) {
    $ok = $Ev.Kind -ne 'error'
    $script:Cap.Last[$Id] = [pscustomobject]@{ Ok = $ok; Path = [string]$Ev.Path; Message = [string]$Ev.Message; Seconds = [double]$Ev.Seconds; Bytes = [long]$Ev.Bytes }
    if ($ok) {
        Write-Log INFO "Capture $Id : $($Ev.Path) ($([Math]::Round($Ev.Seconds,1)) s, $($Ev.Bytes) bytes)"
        if ($Ev.Message) { Write-Log WARN "Capture $Id stopped early: $($Ev.Message)" }
        $cfg = Get-CaptureConfig $Id
        if ($cfg.cue) { & $script:CapIO.Cue }
        $text = switch ($Id) { 'clips' { Tx 'Clip saved' } 'screenrec' { Tx 'Recording saved' } default { Tx 'Screenshot saved' } }
        if ($Ev.Message) { $text = Tx 'Recording stopped early, what was filmed is saved' }
        Show-CaptureNotice $Id $text
    } else {
        Write-Log WARN "Capture $Id : $($Ev.Message)"
        Show-CaptureNotice $Id (Tx 'Capture failed') $false
    }
    Sync-CaptureViews
}

# ---------- Engines ----------
function New-CaptureOptions([string]$Id, $Cfg, $Target) {
    $o = New-Object CaptureOptions
    $o.Window = $Target.Window; $o.Monitor = $Target.Monitor
    $o.Fps = [int]$Cfg.fps
    $o.MaxHeight = [int]$script:CaptureHeights[[string]$Cfg.res]
    $o.Quality = [int]$script:CaptureQualities[[string]$Cfg.quality]
    $o.Cursor = [bool]$Cfg.cursor
    $o.PixelAspect = Get-CaptureStretch $Cfg $Target
    if ($Id -eq 'clips') { $o.ReplaySeconds = [int]$Cfg.seconds }
    # "the game only" needs a game: filming the screen records everything the PC plays
    if ($Cfg.sound) {
        if ($Cfg.source -eq 'game' -and $Cfg.soundFrom -eq 'game' -and $Target.ProcessId) { $o.Sound = 'process'; $o.SoundProcessId = [int]$Target.ProcessId } else { $o.Sound = 'pc' }
    }
    $o.Microphone = [bool]$Cfg.mic
    return $o
}
function Get-CaptureTarget($Cfg) { if ($Cfg.source -eq 'game') { return (& $script:CapIO.GameWindow) }; return (& $script:CapIO.Screen) }
# The engine stops on its own thread (files are closed there): kept in a list until it is done.
function Close-CaptureEngine($Engine, [string]$Id) {
    if (-not $Engine) { return }
    $Engine.BeginStop()
    [void]$script:Cap.Closing.Add([pscustomobject]@{ Engine = $Engine; Id = $Id })
}
function Stop-ClipBuffer {
    if ($script:Cap.Replay) { Close-CaptureEngine $script:Cap.Replay 'clips'; $script:Cap.Replay = $null }
    $script:Cap.ReplayKey = ''; $script:Cap.ReplayTarget = $null
}

# What the replay buffer is doing now, and why: off | waiting (no game) | starting | on | error
function Get-ClipState {
    $c = Get-CaptureConfig 'clips'
    if (-not $c.on) { return [pscustomobject]@{ State = 'off'; Message = ''; Seconds = 0.0; MB = 0.0 } }
    $e = $script:Cap.Replay
    if ($e -and $e.State -eq 'running') { return [pscustomobject]@{ State = 'on'; Message = [string]$script:Cap.ReplayTarget.Name; Seconds = [Math]::Min([double]$e.BufferedSeconds, [double]$c.seconds); MB = $e.BufferedBytes / 1MB } }
    if ($e) { return [pscustomobject]@{ State = 'starting'; Message = ''; Seconds = 0.0; MB = 0.0 } }
    if ($script:Cap.ReplayError) { return [pscustomobject]@{ State = 'error'; Message = $script:Cap.ReplayError; Seconds = 0.0; MB = 0.0 } }
    return [pscustomobject]@{ State = 'waiting'; Message = ''; Seconds = 0.0; MB = 0.0 }
}

# Starts, restarts or stops the replay buffer so that it matches the settings and what runs.
function Update-ClipBuffer {
    $cap = $script:Cap; $c = Get-CaptureConfig 'clips'
    if (-not $c.on -or -not (& $script:CapIO.Live)) { Stop-ClipBuffer; return }
    $e = $cap.Replay
    if ($e -and ($e.State -eq 'failed' -or $e.State -eq 'stopped' -or $e.TargetLost)) {
        if ($e.State -eq 'failed') { $cap.ReplayError = [string]$e.Error; $cap.RetryAt = [DateTime]::UtcNow.AddSeconds(10) }
        Receive-CaptureEvents $e 'clips'
        Stop-ClipBuffer; $e = $null
    }
    # the game window being filmed still exists: not looked for again
    $t = if ($e -and $c.source -eq 'game' -and $cap.ReplayTarget -and [Cap]::IsWindow($cap.ReplayTarget.Window)) { $cap.ReplayTarget } else { Get-CaptureTarget $c }
    if (-not $t) { Stop-ClipBuffer; $cap.ReplayError = ''; return }
    # a screen is chosen when the buffer starts and kept (a window in front elsewhere must not empty the buffer)
    $key = "$($c.source)|$($c.seconds)|$($c.res)|$($c.quality)|$($c.fps)|$($c.sound)|$($c.soundFrom)|$($c.mic)|$($c.cursor)|$($c.stretch)|$(if ($c.source -eq 'game') { $t.Window })"   # i18n-ok (compared, never shown)
    # the screen went from stretched to black bars or back: the picture has another size, the buffer starts over
    $reshaped = [bool]($e -and $cap.ReplayTarget -and [Math]::Abs((Get-CaptureStretch $c $cap.ReplayTarget) - $e.PixelAspect) -gt 0.01)
    if ($e -and ($cap.ReplayKey -cne $key -or (($e.SizeChanged -or $reshaped) -and -not $e.Saving))) { Stop-ClipBuffer; $cap.RetryAt = [DateTime]::MinValue; $e = $null }
    if ($e) { if ($e.State -eq 'running') { $cap.ReplayError = '' }; return }
    if ([DateTime]::UtcNow -lt $cap.RetryAt) { return }
    $cap.Replay = New-Object CaptureEngine (New-CaptureOptions 'clips' $c $t)
    $cap.ReplayKey = $key; $cap.ReplayTarget = $t
}

# The clips shortcut: writes what is in the buffer. $true = the file is being written.
function Save-Clip {
    $c = Get-CaptureConfig 'clips'
    if (-not $c.on) { return $false }
    $e = $script:Cap.Replay
    if (-not $e -or $e.State -ne 'running' -or $e.BufferedSeconds -lt 1) {
        Update-Capture
        $why = if ($c.source -eq 'game' -and -not (& $script:CapIO.GameWindow)) { Tx 'No game is running' } else { Tx 'Nothing recorded yet' }
        Show-CaptureNotice 'clips' $why $false
        return $false
    }
    $ok = $e.SaveReplay((New-CapturePath 'clips'))
    Start-CaptureTimer
    return $ok
}

function Test-Recording { return [bool]$script:Cap.Rec }
# The recording shortcut. $true = recording now.
function Switch-Recording {
    $cap = $script:Cap
    if ($cap.Rec) { Stop-Recording; return $false }
    $c = Get-CaptureConfig 'screenrec'
    if (-not $c.on -or -not (& $script:CapIO.Live)) { return $false }
    $t = Get-CaptureTarget $c
    if (-not $t) { Show-CaptureNotice 'screenrec' (Tx 'No game is running') $false; return $false }
    $path = New-CapturePath 'screenrec'
    if ((& $script:CapIO.FreeBytes (Split-Path $path)) -lt 1GB) { Show-CaptureNotice 'screenrec' (Tx 'Not enough disk space') $false; return $false }
    $o = New-CaptureOptions 'screenrec' $c $t
    $o.RecordTo = $path
    $cap.Rec = New-Object CaptureEngine $o
    $cap.RecTarget = $t
    $cap.RecError = ''
    Start-CaptureTimer
    if ($c.cue) { & $script:CapIO.Cue }
    Show-CaptureNotice 'screenrec' (Tx 'Recording')
    Sync-CaptureViews
    return $true
}
function Stop-Recording {
    $e = $script:Cap.Rec
    if (-not $e) { return }
    $script:Cap.Rec = $null
    Close-CaptureEngine $e 'screenrec'
    Start-CaptureTimer
    Sync-CaptureViews
}
function Get-RecordingSeconds { $e = $script:Cap.Rec; if ($e) { return [double]$e.RecordingSeconds }; return 0.0 }

# The screenshot shortcut: the screen with the window in front, to a PNG. $true = being written.
function Save-Screenshot {
    $c = Get-CaptureConfig 'screenshot'
    if (-not $c.on -or -not (& $script:CapIO.Live) -or [ScreenGrab]::Pending -ge 3) { return $false }
    $t = & $script:CapIO.Screen
    [ScreenGrab]::SaveAsync($t.Window, $t.Monitor, (New-CapturePath 'screenshot'), [bool]$c.cursor, (Get-CaptureStretch $c $t))
    Start-CaptureTimer
    return $true
}

# ---------- Timer ----------
function Receive-CaptureEvents($Engine, [string]$Id) { while ($Engine) { $ev = $Engine.NextEvent(); if (-not $ev) { break }; Write-CaptureResult $Id $ev } }

# One beat: results, engines that ended, the replay buffer, the disk of a running recording.
function Invoke-CaptureTick {
    $cap = $script:Cap; $cap.Ticks++
    if ($cap.Replay) { Receive-CaptureEvents $cap.Replay 'clips' }
    $e = $cap.Rec
    if ($e) {
        Receive-CaptureEvents $e 'screenrec'
        if ($e.State -eq 'running') { $e.SetPixelAspect((Get-CaptureStretch (Get-CaptureConfig 'screenrec') $cap.RecTarget)) }   # the file keeps its size, the picture its shape
        if ($e.State -eq 'failed' -or $e.State -eq 'stopped' -or $e.TargetLost) { Stop-Recording }   # the window closed: the file is closed with what was filmed
        elseif ($e.State -eq 'running' -and $e.RecordingPath -and ($cap.Ticks % 10) -eq 0 -and (& $script:CapIO.FreeBytes (Split-Path $e.RecordingPath)) -lt 500MB) {
            Stop-Recording; Show-CaptureNotice 'screenrec' (Tx 'Not enough disk space') $false
        }
    }
    foreach ($x in @($cap.Closing)) {
        $done = $x.Engine.Stopped   # read before the events: an event raised while ending is not lost
        Receive-CaptureEvents $x.Engine $x.Id
        if ($done) { $x.Engine.Dispose(); $cap.Closing.Remove($x) }
    }
    while ($true) { $ev = [ScreenGrab]::NextEvent(); if (-not $ev) { break }; Write-CaptureResult 'screenshot' $ev }
    Update-ClipBuffer
    Sync-CaptureViews
    if (-not (Test-CaptureBusy) -and $cap.Timer) { $cap.Timer.Stop() }
}
function Test-CaptureBusy {
    return [bool]((Get-CaptureConfig 'clips').on -or $script:Cap.Rec -or $script:Cap.Closing.Count -or [ScreenGrab]::Pending -gt 0)
}
function Start-CaptureTimer {
    $cap = $script:Cap
    if (-not $cap.Timer) {
        $cap.Timer = New-Object Windows.Forms.Timer; $cap.Timer.Interval = 500
        $cap.Timer.Add_Tick({ try { Invoke-CaptureTick } catch { Write-Log WARN "Capture: $($_.Exception.Message)" } })
    }
    if (-not $cap.Timer.Enabled) { $cap.Timer.Start() }
}
# At start and after a settings change: what must run runs, what must not stops.
function Update-Capture {
    if (-not ('CaptureEngine' -as [type])) { return }
    Update-ClipBuffer
    if (Test-CaptureBusy) { Start-CaptureTimer }
}

# The module's master switch (pill on its page, Library card). Turning on the first time gives it its shortcut, when free.
function Set-CaptureOn([string]$Id, [bool]$On) {
    $c = Get-CaptureConfig $Id
    $c.on = $On
    if ($On -and -not $c.keysSet -and (Get-Command Set-HotkeyBinding -ErrorAction SilentlyContinue)) {
        $k = $script:CaptureHotkeys[$Id]
        if (-not (Get-HotkeyBinding $k)) { Set-HotkeyBinding $k $script:CaptureDefaultKeys[$k] }   # a combo already used is left alone
        $c.keysSet = $true
    }
    Save-Store
    if (-not $On) {
        if ($Id -eq 'clips') { Stop-ClipBuffer; $script:Cap.ReplayError = '' }
        if ($Id -eq 'screenrec') { Stop-Recording }
        if (Test-CaptureBusy) { Start-CaptureTimer }
    } else { $script:Cap.RetryAt = [DateTime]::MinValue; Update-Capture }
    if (Get-Command Update-ModuleHotkeys -ErrorAction SilentlyContinue) { try { [void](Update-ModuleHotkeys) } catch { } }   # its keys are held only while it is on
    Sync-CaptureViews
}

# Quit: every file is closed before the process ends.
function Stop-CaptureAll {
    $cap = $script:Cap
    if ($cap.Timer) { try { $cap.Timer.Stop(); $cap.Timer.Dispose() } catch { }; $cap.Timer = $null }
    Stop-ClipBuffer
    if ($cap.Rec) { Close-CaptureEngine $cap.Rec 'screenrec'; $cap.Rec = $null }
    foreach ($x in @($cap.Closing)) {
        $x.Engine.Dispose()   # waits for the file
        while ($true) { $ev = $x.Engine.NextEvent(); if (-not $ev) { break }; if ($ev.Kind -eq 'error') { Write-Log WARN "Capture $($x.Id): $($ev.Message)" } else { Write-Log INFO "Capture $($x.Id): $($ev.Path)" } }
    }
    $cap.Closing.Clear()
    if ('ScreenGrab' -as [type]) { $n = 0; while ([ScreenGrab]::Pending -gt 0 -and $n -lt 150) { Start-Sleep -Milliseconds 20; $n++ } }
}
