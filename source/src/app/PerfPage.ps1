# Stats model glue (no page of its own any more: 'Optimization' became an alias, docs\REORG-PLAN.md WP4): the stats overlay
# window and its live numbers, real FPS (switch on the Stats page's Overlay tab), the target the numbers follow.
# Pages: src\app\StatsPage.ps1 (Overlay / Alerts / History / Live), src\app\BoostPage.ps1 (PC boost panel),
# src\app\PcCheckPage.ps1 (PC check). Logic and settings: src\core\Performance.ps1; the overlay is drawn by src\ui\Monitor.cs.
# Event handlers are not closures: they read $this.Tag and call script functions.
# The target app is no longer chosen on a page: it follows the active game (Get-PerfTarget in Performance.ps1).

$script:PerfOverlay = $null
$script:PerfOverlayManual = $false
$script:PerfFpsTimer = $null
$script:PerfFpsNow = -1.0
$script:PerfLowNow = -1.0
$script:StatsPanels = New-Object Collections.ArrayList
$script:PerfHz = @{ Value = 60; At = [datetime]::MinValue }

# Everything that names or follows the target app (the active game): called by Set-PerfTarget.
function Update-PerfTargetUi {
    if (Test-Path Function:\Sync-StatsLive) { Sync-StatsLive }
    Sync-StatsPanels
    Update-PerfUi -Force
}


function Get-StatsHostItems([string]$Current) {
    $items = New-Object Collections.Generic.List[string]
    foreach ($k in $script:StatsHosts.Keys) { $items.Add("$k  $([char]0x00B7)  $($script:StatsHosts[$k])") }
    if (-not $script:StatsHosts.Contains($Current)) { $items.Add($Current) }
    $items.Add((Tx 'Other server...'))
    return $items.ToArray()
}

function Select-StatsHost($Combo) {
    $t = [string]$Combo.Text
    $cur = (Get-StatsConfig).host
    if ($t -eq (Tx 'Other server...')) {
        $v = [Dlg]::Prompt($script:Form, (Tx 'Ping server'), (Tx 'Host name or IP address, e.g. 1.1.1.1'), $cur)
        if ($v) { $v = $v.Trim() }
        if (-not $v -or -not (Test-PingHost $v)) { if ($v) { Show-Toast (Tx 'Not a valid host name or IP address') 2 }; Sync-StatsPanels; return }
        Set-StatsField 'host' $v; return
    }
    $h = ($t -split '\s+')[0]
    if ((Test-PingHost $h) -and $h -ne $cur) { Set-StatsField 'host' $h }
}

function Sync-StatsPanels {
    if (-not $script:Store) { return }
    $cfg = Get-StatsConfig; $o = Get-PerfOptions; $lv = Get-PerfLook $script:Store.settings; $pos = Get-StatsPosition
    $t = Get-PerfTarget; $moving = Test-StatsMoving
    $was = $script:Loading; $script:Loading = $true
    try {
        foreach ($P in $script:StatsPanels) {
            if ($P.Page -or $P.Card.IsDisposed) { continue }   # the Stats page syncs its own controls (Sync-StatsPage)
            $P.Monitor.Checked = [bool]$o.Monitor
            $P.Only.Checked = [bool]$cfg.onlyRunning
            $P.Only.Text = (Tx 'Only while playing')
            foreach ($k in $P.Chips.Keys) { $P.Chips[$k].Checked = [bool]$cfg.metrics.$k }
            $items = Get-StatsHostItems $cfg.host
            Set-ComboItems $P.Host $items
            $hi = 0; for ($i = 0; $i -lt $items.Count; $i++) { if (($items[$i] -split '\s+')[0] -eq $cfg.host) { $hi = $i } }
            $P.Host.SelectedIndex = $hi
            $net = [bool]($cfg.metrics.ping -or $cfg.metrics.jitter -or $cfg.metrics.loss)
            $P.Host.Enabled = $net -and (Test-NetAllowed)
            $P.Color.Value = $lv.color
            if ($P.Style) {
                $sty = if ($cfg.PSObject.Properties['style']) { [string]$cfg.style } else { 'cohesive' }
                $P.Style.SetSelectedSilently([array]::IndexOf($script:StatsStyles, $sty)); $P.Style.Invalidate()
                $P.Color.Visible = ($sty -eq 'accent')
                if ($P.StyleNote) { $P.StyleNote.Visible = ($sty -ne 'accent'); $P.StyleNote.Text = Get-StatsStyleNote $sty }
            }
            Set-SliderRow $P.Scale $lv.scale; Set-SliderRow $P.Alpha $lv.alpha
            $P.Row.Checked = ($cfg.layout -eq 'horizontal')
            if ($P.Shadow) { $P.Shadow.Checked = [bool]$cfg.shadow }
            $P.Presets.SetSelectedSilently([array]::IndexOf(@($script:StatsPresets.Keys), (Get-StatsPresetName $pos.X $pos.Y)))
            $P.Move.Text = if ($moving) { Tx 'Done' } else { Tx 'Move on screen' }
            $P.Move.Invalidate()
            $res = $pos.Key -replace 'x', ' x '
            $P.Help.Text = if ($moving) { Tx 'Drag the framed numbers on your screen, then click Done.' }
                elseif ($res -and $pos.Saved) { Tx 'Saved for {0}.' $res } elseif ($res) { Tx '{0}: using your last position.' $res } else { '' }
        }
    } finally { $script:Loading = $was }
}

function Get-StatsStyleNote([string]$Style) {
    switch ($Style) {
        'mono'     { Tx 'White numbers, dim labels.' }
        'gradient' { Tx 'A soft aurora across the numbers.' }
        'accent'   { Tx 'One colour for every number.' }
        default    { Tx 'Calm white. Amber or red only when a number gets bad.' }
    }
}

# Hook called by the model (Performance.ps1) after any stats setting changes.
function Update-StatsUi { Sync-StatsPanels; if (Test-Path Function:\Sync-StatsPage) { Sync-StatsPage }; Update-PerfUi -Force }

# ---------- Real FPS ----------
function Set-PerfFpsSwitch([bool]$On) {
    $script:Store.settings.perfShowFps = $On; Save-Store
    $u = $script:UI
    if ($u.PfFps) { $was = $script:Loading; $script:Loading = $true; try { $u.PfFps.Checked = $On } finally { $script:Loading = $was } }
}

# User turned "Measure real FPS" on or off. Turning it on asks first, then Windows asks for admin rights (UAC) once.
function Invoke-PerfFpsToggle {
    if (-not (Get-PerfOptions).ShowFps) { Stop-PerfFps; return }
    if (Test-FpsHelperOn) { Start-PerfFpsTimer; Update-PerfFps; return }
    if (-not (Test-IsAdmin)) {
        $msg = Tx "Real FPS are read from DirectX present events, the same passive method as PresentMon: nothing is injected into the game and nothing is sent to it.`n`nWindows only allows this with administrator rights, so a small helper will start and Windows will ask for permission once. It stops when you turn this off or quit FastConfig."
        if (-not [Dlg2]::Confirm($script:Form, (Tx 'Measure real FPS?'), $msg, (Tx 'Continue'), $false)) { Set-PerfFpsSwitch $false; return }
    }
    $r = Start-FpsHelper
    if (-not $r.Ok) { Set-PerfFpsSwitch $false; Show-Toast $r.Message $(if ($r.Cancelled) { 0 } else { 2 }); Update-PerfFps; return }
    Start-PerfFpsTimer
    Update-PerfUi -Force
    Update-PerfFps
}

function Stop-PerfFps {
    Stop-FpsHelper
    if ($script:PerfFpsTimer) { $script:PerfFpsTimer.Stop() }
    $script:PerfFpsNow = -1.0; $script:PerfLowNow = -1.0
    if ('StatsFeed' -as [type]) { [StatsFeed]::Fps = -1; [StatsFeed]::Low = -1; [StatsFeed]::FrameMs = -1 }
    if ($script:PerfOverlay -and -not $script:PerfOverlay.IsDisposed) { $script:PerfOverlay.SetFps(-1, -1) }
    Update-PerfFps
}

# FPS refresh: every second while the counter is on (the main tick is only every 2 s).
function Start-PerfFpsTimer {
    if (-not $script:PerfFpsTimer) {
        $script:PerfFpsTimer = New-Object Windows.Forms.Timer
        $script:PerfFpsTimer.Interval = 1000
        $script:PerfFpsTimer.Add_Tick({ Update-PerfFps })
    }
    $script:PerfFpsTimer.Start()
}

function Format-FpsStatus($R) {
    switch ($R.State) {
        'ok'       { $n = $(if ($R.Name) { $R.Name } else { Tx 'pid {0}' $R.Pid }); if ($R.Low1 -ge 0) { Tx 'FPS {0}    1% low {1}    ({2})' ([Math]::Round($R.Fps)) ([Math]::Round($R.Low1)) $n } else { Tx 'FPS {0}    ({1})' ([Math]::Round($R.Fps)) $n } }
        'starting' { Tx 'FPS: starting...' }
        'waiting'  { Tx 'FPS: waiting for {0} to draw frames (DirectX 11/12)' ((Get-PerfTarget).Name) }
        'error'    { Tx 'FPS unavailable: {0}' (Tx ([string]$R.Message)) }
        default    { if (Test-IsAdmin) { Tx 'FPS off' } else { Tx 'Needs admin rights: Windows asks once.' } }
    }
}

# Reads the helper output and updates the overlay + the page status. Shows nothing when unsure.
function Update-PerfFps {
    $u = $script:UI
    $r = Get-FpsReading
    if ($r.State -eq 'error' -and (Get-PerfOptions).ShowFps) {
        # the helper died or was refused: switch off, say why once
        Stop-FpsHelper
        if ($script:PerfFpsTimer) { $script:PerfFpsTimer.Stop() }
        Set-PerfFpsSwitch $false
        Show-Toast (Format-FpsStatus $r) 2
    }
    if ($u.PfFpsStatus) { $u.PfFpsStatus.Text = Format-FpsStatus $r }
    if ($r.State -eq 'ok') { $script:PerfFpsNow = [double]$r.Fps; $script:PerfLowNow = [double]$r.Low1 } else { $script:PerfFpsNow = -1.0; $script:PerfLowNow = -1.0 }
    if ('StatsFeed' -as [type]) { [StatsFeed]::FpsHint = (Get-FpsHint $r (Test-IsAdmin)) }
    if ('StatsFeed' -as [type]) { [StatsFeed]::Fps = $script:PerfFpsNow; [StatsFeed]::Low = $script:PerfLowNow; [StatsFeed]::FrameMs = $(if ($r.State -eq 'ok' -and $null -ne $r.FrameMs) { [double]$r.FrameMs } else { -1.0 }) }
    if ($script:PerfOverlay -and -not $script:PerfOverlay.IsDisposed) { $script:PerfOverlay.SetFps($script:PerfFpsNow, $script:PerfLowNow) }
}

# Keeps the switches in line when the overlay is toggled from elsewhere (quick menu).
function Sync-PerfMonitorSwitch { Sync-StatsPanels }

function Format-PerfValue($V) { if ($null -eq $V) { '--' } else { "$V%" } }

function Get-PerfHz {
    $c = $script:PerfHz
    if (((Get-Date) - $c.At).TotalSeconds -gt 10) {
        $c.At = Get-Date
        try { if ('Display' -as [type]) { $hz = [int]([Display]::Current())[2]; if ($hz -ge 30 -and $hz -le 1000) { $c.Value = $hz } } } catch { }
    }
    return $c.Value
}

function Get-PerfNum($V) { if ($null -eq $V) { return -1.0 }; return [double]$V }

# Fills a renderer from the settings and the latest measurements.
function Set-PerfRenderer($R, $Cfg, $Look, $S, $Net) {
    $m = $Cfg.metrics
    $R.ShowFps = [bool]$m.fps; $R.ShowLow = [bool]$m.low; $R.ShowCpu = [bool]$m.cpu; $R.ShowGpu = [bool]$m.gpu; $R.ShowRam = [bool]$m.ram
    $R.ShowPing = [bool]$m.ping; $R.ShowJitter = [bool]$m.jitter; $R.ShowLoss = [bool]$m.loss
    $R.ShowFrame = [bool]$m.frametime; $R.ShowVram = [bool]$m.vram; $R.ShowGpuTemp = [bool]$m.gputemp; $R.ShowDown = [bool]$m.down; $R.ShowUp = [bool]$m.up
    $R.ShowClock = [bool]$m.clock; $R.ShowSession = [bool]$m.session
    $g = { param($n, $d) if ($Cfg.PSObject.Properties[$n] -and $null -ne $Cfg.$n) { $Cfg.$n } else { $d } }
    $R.SetOrder([string[]]@(& $g 'order' @()))
    $R.Layout = [Math]::Max(0, [Array]::IndexOf($script:StatsChoices.layout, [string](& $g 'layout' 'vertical')))
    $R.Labels = [Math]::Max(0, [Array]::IndexOf($script:StatsChoices.labels, [string](& $g 'labels' 'full')))
    $R.FontName = [string](& $g 'font' 'Inter')
    $wt = @{ medium = 0; semibold = 1; bold = 2 }[[string](& $g 'weight' 'semibold')]; $R.Weight = $(if ($null -eq $wt) { 1 } else { $wt })
    $R.Track = [float](& $g 'track' 0)
    $R.AlignMode = [Array]::IndexOf($script:StatsChoices.align, [string](& $g 'align' 'auto')) - 1
    $R.Sep = [Math]::Max(0, [Array]::IndexOf($script:StatsChoices.sep, [string](& $g 'sep' 'none')))
    $R.Units = [Math]::Max(0, [Array]::IndexOf($script:StatsChoices.units, [string](& $g 'units' 'normal')))
    $R.Decimals = [int](& $g 'decimals' 0)
    $R.Bg = [bool](& $g 'bg' $false); $R.BgRadius = [int](& $g 'bgRadius' 8); $R.BgAlpha = [int](& $g 'bgAlpha' 60); $R.BgPad = [int](& $g 'bgPad' 8)
    $R.Shadow = [bool](& $g 'shadow' $false)
    $R.SetLook([string]$Look.color, [int]$Look.scale, [int]$Look.alpha)
    $R.SetStyle([string](& $g 'style' 'cohesive'))
    $R.ClearMetricColors(); $R.ClearThresholds(); $R.ClearOnlyWorse()
    $c = & $g 'colors' $null; if ($c) { foreach ($p in $c.PSObject.Properties) { $R.SetMetricColor($p.Name, [string]$p.Value) } }
    $t = & $g 'thresholds' $null; if ($t) { foreach ($p in $t.PSObject.Properties) { $R.SetThreshold($p.Name, [double]$p.Value.warn, [double]$p.Value.bad) } }
    $w = & $g 'onlyWorse' $null; if ($w) { foreach ($p in $w.PSObject.Properties) { $R.SetOnlyWorse($p.Name, [double]$p.Value) } }
    $R.Hz = Get-PerfHz
    $R.Fps = $script:PerfFpsNow; $R.Low = $script:PerfLowNow
    if ($S) { $R.Cpu = Get-PerfNum $S.Cpu; $R.Gpu = Get-PerfNum $S.Gpu; $R.RamPct = Get-PerfNum $S.Ram; $R.RamGb = Get-PerfNum $S.RamGb }
    if ($Net) { $R.Ping = Get-PerfNum $Net.Ping; $R.Jitter = Get-PerfNum $Net.Jitter; $R.Loss = Get-PerfNum $Net.Loss }
}
# Placement of a stats view (overlay window or page preview) from the settings: a corner + distances, or the free spot.
function Set-StatsPlacement($V, $Cfg, $Pos) {
    $V.PermX = $Pos.X; $V.PermY = $Pos.Y
    $V.Corner = Get-StatsCornerIndex $Cfg
    $V.OffX = [int]$Cfg.offX; $V.OffY = [int]$Cfg.offY
}
# Session timer: from when the followed app was first seen running (else from when the overlay came on).
$script:StatsSession = @{ At = [datetime]::MinValue; Game = $false }
function Update-StatsSession($Cfg) {
    if (-not ('StatsFeed' -as [type])) { return }
    if (-not $Cfg.metrics.session) { $script:StatsSession.At = [datetime]::MinValue; [StatsFeed]::SessionStart = 0; return }
    $run = Test-PerfTargetRunning
    if ($run -and -not $script:StatsSession.Game) { $script:StatsSession.At = [datetime]::UtcNow; $script:StatsSession.Game = $true }
    elseif (-not $run -and $script:StatsSession.Game) { $script:StatsSession.At = [datetime]::UtcNow; $script:StatsSession.Game = $false }
    elseif ($script:StatsSession.At -eq [datetime]::MinValue) { $script:StatsSession.At = [datetime]::UtcNow }
    [StatsFeed]::SessionStart = $script:StatsSession.At.Ticks
}

# Called by Invoke-PerfTick (every 2 s) and when an option changes.
# Only measures when someone is looking (page open or overlay on): otherwise zero cost.
function Update-PerfUi([switch]$Force) {
    $u = $script:UI
    if (-not $script:Form -or $script:Form.IsDisposed) { return }
    # tools switched off in Settings: no overlay window, nothing measured
    if ((Test-Path Function:\Test-Feature) -and -not (Test-Feature 'perf')) { Hide-PerfOverlay; return }
    $o = Get-PerfOptions
    $formOn = $script:Form.Visible -and ($script:Form.WindowState -ne 'Minimized')
    $views = @()
    if ($formOn) {
        foreach ($P in $script:StatsPanels) { if (-not $P.Preview.IsDisposed -and $P.Preview.Visible) { $views += $P.Preview } }
        if ($u.PfNow -and -not $u.PfNow.IsDisposed -and $u.PfNow.Visible) { $views += $u.PfNow }
        # Live tab open: the followed game can start / close
        if ($u.PfNow -and $u.PfNow.Visible -and (Test-Path Function:\Sync-StatsLive)) { Sync-StatsLive }
    }
    $want = Test-StatsOverlayWanted ([bool]$o.Monitor)
    if ($want -and ((Test-Path Function:\Test-SafetyBlocked) -and (Test-SafetyBlocked 'otherOverlays'))) { $want = $false }
    if (-not $want -and $views.Count -eq 0) { Hide-PerfOverlay; return }   # nothing shows numbers: nothing measured (the FPS hint below is only read by a view)
    $cfg = Get-StatsConfig   # (after the early return: the 2 s tick used to build the whole stats config just to find that nothing is shown)
    if (-not (Test-FpsHelperOn) -and ('StatsFeed' -as [type])) { [StatsFeed]::FpsHint = (Get-FpsHint (Get-FpsReading) (Test-IsAdmin)) }   # helper not running: say why there is no FPS
    $s = Get-PerfSample
    $netOn = [bool]($cfg.metrics.ping -or $cfg.metrics.jitter -or $cfg.metrics.loss)
    $net = if ($netOn) { Get-NetSample $cfg.host } else { $null }
    $look = Get-PerfLook $script:Store.settings
    $pos = Get-StatsPosition
    $live = [bool]('StatsFeed' -as [type])
    if ($live) { [StatsFeed]::Host = [string]$cfg.host; Update-StatsSession $cfg }
    foreach ($v in $views) {
        if ($v.Plain) {
            # live readout: every number, in a row, coloured by value
            $all = [pscustomobject]@{ layout = 'horizontal'; metrics = [pscustomobject]@{ fps = $true; low = $false; cpu = $true; gpu = $true; ram = $true; ping = $netOn; jitter = $false; loss = $false } }
            Set-PerfRenderer $v.R $all ([pscustomobject]@{ color = 'auto'; scale = 100; alpha = 100 }) $s $net
        } else {
            Set-PerfRenderer $v.R $cfg $look $s $net
            Set-StatsPlacement $v $cfg $pos
            if ($v.Live -and $live) { $v.RefreshMs = [int]$cfg.refresh; [StatsFeed]::Fill($v.R) }
        }
        $v.SyncTick(); $v.Invalidate()
    }
    if (-not $want) { Hide-PerfOverlay; return }
    $w = $script:PerfOverlay
    if (-not $w -or $w.IsDisposed) {
        $w = New-Object PerfOverlay
        $w.Add_PositionCommitted({ if ($this.Corner -ge 0) { Save-StatsAnchor $this.Corner $this.OffX $this.OffY } else { Save-StatsPosition $this.PermX $this.PermY } })
        $script:PerfOverlay = $w
    }
    Set-PerfRenderer $w.R $cfg $look $s $net
    Set-StatsPlacement $w $cfg $pos
    if ($live) { $w.Live = $true; $w.RefreshMs = [int]$cfg.refresh; [StatsFeed]::Fill($w.R) }
    if ($w.EditMode -ne (Test-StatsMoving)) { $w.EditMode = (Test-StatsMoving) }
    if (-not $w.Visible) { $w.Show() }
    $w.Place(); $w.SyncTick()
}

function Hide-PerfOverlay { if ($script:PerfOverlay -and -not $script:PerfOverlay.IsDisposed -and $script:PerfOverlay.Visible) { $script:PerfOverlay.Hide() } }

function Close-PerfOverlay {
    Stop-FpsHelper      # quitting: the helper also stops by itself when this process exits
    $script:StatsEdit = $false
    if ($script:PerfFpsTimer) { $script:PerfFpsTimer.Stop(); $script:PerfFpsTimer.Dispose(); $script:PerfFpsTimer = $null }
    if ($script:PerfOverlay -and -not $script:PerfOverlay.IsDisposed) { $script:PerfOverlay.Close(); $script:PerfOverlay.Dispose() }
    $script:PerfOverlay = $null
    if (Get-Command Close-OptSession -ErrorAction SilentlyContinue) { Close-OptSession; Close-OptAlertWindow }   # session history + alert window (Optimize)
    if (Get-Command Close-BoostSession -ErrorAction SilentlyContinue) { Close-BoostSession }   # Boost tweaks always put back on quit
}

function Invoke-PerfClearShaders {
    if ((Get-PerfTarget).Mode -ne 'fortnite') { Show-Toast (Tx 'The shader cache tool only knows Fortnite''s cache') 0; return }
    if (Test-FortniteRunning) { Show-Toast (Tx 'Close Fortnite before clearing the shader cache') 2; return }
    $dirs = @(Get-ShaderCacheDirs)
    if ($dirs.Count -eq 0) { Show-Toast (Tx 'No Fortnite shader cache found: nothing to delete') 0; return }
    $total = [long]0; foreach ($d in $dirs) { $total += $d.Bytes }
    $msg = Txn $dirs.Count "{0} cache folder(s) will be deleted (about {1}).`nFortnite rebuilds them on next launch, so the first load can be a bit slower.`nYour settings, logs and saves are not touched." "{0} cache folder(s) will be deleted (about {1}).`nFortnite rebuilds them on next launch, so the first load can be a bit slower.`nYour settings, logs and saves are not touched." (Format-Bytes $total)
    if (-not [Dlg2]::Confirm($script:Form, (Tx 'Clear the shader cache?'), $msg, (Tx 'Clear cache'), $false)) { return }
    $r = Clear-ShaderCache
    Show-Toast $r.Message $(if ($r.Ok) { 1 } else { 2 })
}

# ---------- Design check (-Shots): stats overlay looks + the stats tab, rendered off screen ----------
function Save-StatsShot([string]$Dir) {
    $s = [pscustomobject]@{ Cpu = 23; Gpu = 78; Ram = 52; RamGb = 8.2 }
    $net = [pscustomobject]@{ Ping = 18; Jitter = 3; Loss = 0 }
    $script:PerfFpsNow = 143.6; $script:PerfLowNow = 97.8
    $looks = @(
        @{ n = 'stats-default'; cfg = (New-StatsConfig $null); look = @{ color = 'auto'; scale = 100; alpha = 100 } },
        @{ n = 'stats-all'; cfg = (New-StatsConfig ([pscustomobject]@{ metrics = [pscustomobject]@{ low = $true; ping = $true; jitter = $true; loss = $true } })); look = @{ color = 'auto'; scale = 100; alpha = 100 } },
        @{ n = 'stats-row'; cfg = (New-StatsConfig ([pscustomobject]@{ layout = 'horizontal'; metrics = [pscustomobject]@{ ping = $true } })); look = @{ color = 'auto'; scale = 100; alpha = 100 } },
        @{ n = 'stats-mono'; cfg = (New-StatsConfig ([pscustomobject]@{ style = 'mono' })); look = @{ color = 'auto'; scale = 120; alpha = 100 } },
        @{ n = 'stats-gradient'; cfg = (New-StatsConfig ([pscustomobject]@{ style = 'gradient'; metrics = [pscustomobject]@{ ping = $true } })); look = @{ color = 'auto'; scale = 100; alpha = 100 } },
        @{ n = 'stats-accent'; cfg = (New-StatsConfig ([pscustomobject]@{ style = 'accent'; metrics = [pscustomobject]@{ ping = $true } })); look = @{ color = '#FFB86B'; scale = 100; alpha = 100 } })
    foreach ($l in $looks) {
        $r = New-Object PerfRenderer
        $lk = [pscustomobject]$l.look; $lk.color = [string](Get-PerfLook ([pscustomobject]@{ perfColor = $lk.color })).color
        Set-PerfRenderer $r $l.cfg $lk $s $net
        $r.Hz = 144; $r.Clock = 1.5
        $bmp = $r.Picture()
        if (Get-Command Save-OverlayShots -ErrorAction SilentlyContinue) { Save-OverlayShots $bmp $Dir $l.n } else { $bmp.Save((Join-Path $Dir "$($l.n).png")) }
        $bmp.Dispose()
    }
    # bad values (red / amber)
    $r = New-Object PerfRenderer
    Set-PerfRenderer $r (New-StatsConfig ([pscustomobject]@{ metrics = [pscustomobject]@{ ping = $true; loss = $true } })) ([pscustomobject]@{ color = 'auto'; scale = 100; alpha = 100 }) ([pscustomobject]@{ Cpu = 95; Gpu = 74; Ram = 91; RamGb = 29.4 }) ([pscustomobject]@{ Ping = 112; Jitter = 30; Loss = 5 })
    $r.Hz = 144; $r.Fps = 48; $r.Low = 20
    $bmp = $r.Picture(); if (Get-Command Save-OverlayShots -ErrorAction SilentlyContinue) { Save-OverlayShots $bmp $Dir 'stats-bad' } else { $bmp.Save((Join-Path $Dir 'stats-bad.png')) }; $bmp.Dispose()
    $script:PerfFpsNow = -1.0; $script:PerfLowNow = -1.0
    # the stats settings now live on the Overlays page (Save-InputOverlayShots takes the Stats tile shots)
}
