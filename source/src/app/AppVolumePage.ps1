# Page "App volume" (module 'appvolume'; service: src\core\AppVolume.ps1). All of the module's settings: one row per
# program with sound (slider, mute, the level while Tryhard mode is on) and the three shortcuts with their program.
# The module's On / Off pill and Home heart are in the header (Sync-ModuleHeaderPill). The sliders and mute buttons work
# whether the module is on or off (a click is the player's own change); the switch governs what happens by itself:
# the shortcuts and the levels on Activate.
# The list is read once a second, only while the page is on screen. Event handlers are not closures: they read $this.Tag.

$script:AppVolTimer = $null

function Build-AppVolumePage($pg) {
    $u = $script:UI
    Add-PageHeader $pg (Tx 'App volume')
    $u.VolState = Add-Text $pg '' 42 70 756 20 9 'Muted'

    $c = Add-Card $pg '' 40 96 760 340
    [void](Add-Caption $c (Tx 'App') 22 14 160)
    [void](Add-Caption $c (Tx 'Volume now') 214 14 200)
    [void](Add-Caption $c (Tx 'On Activate') 628 14 120)
    $list = New-Object Windows.Forms.Panel; $list.BackColor = [Th]::Card; $list.SetBounds(1, 40, 758, 292); $list.AutoScroll = $true
    $c.Controls.Add($list); [DarkScroll]::Apply($list)
    $u.VolList = $list
    $u.VolRows = @{}; $u.VolSig = $null

    $k = Add-Card $pg '' 40 444 760 152
    [void](Add-Caption $k (Tx 'Shortcuts') 22 14 200)
    $l = Add-Text $k (Tx 'For this app') 22 40 110 36 9.5 'Text'; $l.TextAlign = 'MiddleLeft'
    $u.VolTarget = Add-Combo $k @('') 138 40 240
    $u.VolTargetKeys = @('')
    $u.VolTarget.Add_SelectionChangeCommitted({ Select-AppVolumeTarget })
    [void](Add-Text $k (Tx 'While this module is on. 10% per press.') 394 48 344 20 8.5 'Muted')
    $x = 22
    foreach ($h in @(@('volDown', (Tx 'Quieter')), @('volUp', (Tx 'Louder')), @('volMute', (Tx 'Mute' -C volume)))) {
        [void](Add-Text $k $h[1] $x 84 228 18 8.5 'Muted')
        $b = New-Object HotkeyBox; $b.SetBounds($x, 104, 228, 30); $b.Tag = $h[0]
        $b.Add_Committed({ Set-HotkeyFromBox $this })
        $b.Add_CaptureChanged({ if ($this.Capturing) { Suspend-AppHotkeys } else { Complete-HotkeyCapture } })
        $k.Controls.Add($b); $u["HkBox_$($h[0])"] = $b
        $x += 244
    }
    [void](Add-Text $pg (Tx 'Windows remembers each app''s volume. What Activate changes comes back on Back to normal, after a crash too.') 42 604 756 20 8.5 'Muted')

    $pg.Add_VisibleChanged({ if ($this.Visible) { Sync-AppVolumePage; Start-AppVolumeTimer } elseif ($script:AppVolTimer) { $script:AppVolTimer.Stop() } })
    Sync-AppVolumePage
    if (-not $script:Headless) { Start-AppVolumeTimer }
}

function Start-AppVolumeTimer {
    if ($script:Headless) { return }
    if (-not $script:AppVolTimer) {
        $script:AppVolTimer = New-Object Windows.Forms.Timer
        $script:AppVolTimer.Interval = 1000
        $script:AppVolTimer.Add_Tick({
                if ($script:CurrentPage -ne 'AppVolume' -or -not $script:Form -or -not $script:Form.Visible -or $script:Form.WindowState -eq 'Minimized') { return }
                try { Sync-AppVolumePage } catch { Write-Log WARN "App volume page: $($_.Exception.Message)" }
            })
    }
    $script:AppVolTimer.Start()
}

# The rows: programs with sound now, then those with a level that are not running (so it can still be seen and removed).
function Get-AppVolumeRows {
    $rows = New-Object Collections.Generic.List[object]; $seen = @{}
    foreach ($a in @(Get-AppVolumeList)) {
        $seen[[string]$a.Key] = $true
        $rows.Add([pscustomobject]@{ Key = [string]$a.Key; Name = (Get-AppVolumeName $a); Running = $true; Playing = [bool]$a.Playing; Volume = (ConvertTo-AppVolumePercent $a.Volume); Muted = [bool]$a.Muted })
    }
    foreach ($l in @((Get-AppVolumeConfig).levels)) {
        if ($seen[[string]$l.key]) { continue }
        $rows.Add([pscustomobject]@{ Key = [string]$l.key; Name = $(if ($l.key -eq 'system') { Tx 'System sounds' } elseif ($l.name) { [string]$l.name } else { [string]$l.key }); Running = $false; Playing = $false; Volume = 0; Muted = $false })
    }
    return $rows.ToArray()
}

function New-AppVolumeRow($List, $Row, [int]$Y) {
    $r = @{}
    $p = New-Object Windows.Forms.Panel; $p.BackColor = [Th]::Card; $p.SetBounds(0, $Y, 736, 46); $List.Controls.Add($p)
    $r.Panel = $p
    $r.Name = Add-Text $p '' 21 4 180 20 9.5 'Text'; $r.Name.AutoEllipsis = $true
    $r.Note = Add-Text $p '' 21 24 180 16 8 'Muted'
    $s = New-Object TSlider; $s.Minimum = 0; $s.Maximum = 100; $s.SetBounds(205, 6, 270, 34); $s.Tag = $Row.Key; $p.Controls.Add($s); $r.Slider = $s
    $r.Value = Add-Text $p '' 480 6 46 34 9.5 'Text' -Bold; $r.Value.TextAlign = 'MiddleRight'
    $s.Add_ValueChanged({ if (-not $script:Loading) { Set-AppVolumeFromRow ([string]$this.Tag) ([int]$this.Value) } })
    $r.Mute = Add-Btn $p (Tx 'Mute' -C volume) 536 8 82 30; $r.Mute.Tag = $Row.Key
    $r.Mute.Add_Click({ Switch-AppVolumeMuteRow ([string]$this.Tag) })
    $r.Active = Add-Combo $p @('') 627 5 108; $r.Active.Tag = $Row.Key
    $r.Levels = @($null)
    $r.Active.Add_SelectionChangeCommitted({ Select-AppVolumeWanted ([string]$this.Tag) })
    return $r
}

function Set-AppVolumeFromRow([string]$Key, [int]$Value) {
    $r = $script:UI.VolRows[$Key]; if (-not $r) { return }
    $r.Value.Text = Tx '{0}%' $Value; $r.Slider.BubbleText = $r.Value.Text
    [void](Set-AppVolumeLevel $Key $Value)
}
function Switch-AppVolumeMuteRow([string]$Key) {
    $a = @(Get-AppVolumeList | Where-Object { $_.Key -eq $Key }) | Select-Object -First 1
    if (-not $a) { Sync-AppVolumePage; return }
    if (-not (Set-AppVolumeMuted $Key (-not [bool]$a.Muted))) { Show-Toast (Tx 'Could not change it') 2 }
    Sync-AppVolumePage
}
function Select-AppVolumeWanted([string]$Key) {
    $r = $script:UI.VolRows[$Key]; if (-not $r -or $r.Active.SelectedIndex -lt 0) { return }
    $level = $r.Levels[$r.Active.SelectedIndex]
    Set-AppVolumeWanted $Key ([string]$r.Name.Text) $level
    # picking a level is asking for it on Activate: the module switches on with it
    if ($null -ne $level -and -not (Get-AppVolumeConfig).on -and (Test-Path Function:\Invoke-ModuleActiveSwitch)) { [void](Invoke-ModuleActiveSwitch 'appvolume') }
    Sync-AppVolumePage
}
function Select-AppVolumeTarget {
    $u = $script:UI; $i = $u.VolTarget.SelectedIndex
    if ($i -lt 0 -or $i -ge $u.VolTargetKeys.Count) { return }
    Set-AppVolumeTarget ([string]$u.VolTargetKeys[$i]) $(if ($i -gt 0) { [string]$u.VolTarget.Items[$i] } else { '' })
    Sync-AppVolumePage
}

function Sync-AppVolumePage {
    $u = $script:UI
    if (-not $u.VolList -or $u.VolList.IsDisposed -or -not $script:Store) { return }
    $cfg = Get-AppVolumeConfig
    $rows = @(Get-AppVolumeRows)
    $sig = 'x' + (@($rows | ForEach-Object { "$($_.Key)=$([int]$_.Running)" }) -join '|')
    $was = $script:Loading; $script:Loading = $true
    try {
        if ($sig -cne $u.VolSig) {
            $u.VolSig = $sig
            $u.VolList.SuspendLayout()
            foreach ($c in @($u.VolList.Controls)) { $u.VolList.Controls.Remove($c); $c.Dispose() }
            $u.VolList.AutoScrollPosition = New-Object Drawing.Point 0, 0
            $u.VolRows = @{}
            $y = 0
            foreach ($row in $rows) { $u.VolRows[$row.Key] = New-AppVolumeRow $u.VolList $row $y; $y += 46 }
            if (-not $rows.Count) { [void](Add-Text $u.VolList (Tx 'No app has sound right now. Start your music or voice chat: it shows up here.') 21 12 700 20 9.5 'Muted') }
            $u.VolList.ResumeLayout()
        }
        foreach ($row in $rows) {
            $r = $u.VolRows[$row.Key]; if (-not $r) { continue }
            $r.Name.Text = $row.Name
            $r.Note.Text = if (-not $row.Running) { Tx 'not running' } elseif ($row.Muted) { Tx 'muted' -C volume } elseif ($row.Playing) { Tx 'playing' } else { Tx 'quiet' }
            $r.Slider.Enabled = $row.Running
            if (-not $r.Slider.Capture) {
                if ($r.Slider.Value -ne $row.Volume) { $r.Slider.Value = $row.Volume }
                $r.Value.Text = if ($row.Running) { Tx '{0}%' $row.Volume } else { '--' }
                $r.Slider.BubbleText = $r.Value.Text
            }
            $mt = if ($row.Muted) { Tx 'Unmute' } else { Tx 'Mute' -C volume }
            if ($r.Mute.Text -ne $mt) { $r.Mute.Text = $mt; $r.Mute.Invalidate() }
            $r.Mute.Enabled = $row.Running
            $want = Get-AppVolumeWanted $row.Key
            $levels = @($null) + @($script:AppVolumeChoices)
            if ($want -and $levels -notcontains [int]$want.level) { $levels += [int]$want.level }
            $names = [string[]]@($levels | ForEach-Object { if ($null -eq $_) { Tx 'No change' -C volume } else { Tx '{0}%' $_ } })
            if ((@($r.Active.Items) -join '|') -cne ($names -join '|')) { Set-ComboItems $r.Active $names; $r.Active.SelectedIndex = -1 }
            $r.Levels = $levels
            $sel = 0; if ($want) { for ($i = 1; $i -lt $levels.Count; $i++) { if ([int]$levels[$i] -eq [int]$want.level) { $sel = $i } } }
            if ($r.Active.SelectedIndex -ne $sel) { $r.Active.SelectedIndex = $sel; $r.Active.Invalidate() }
        }
        # shortcuts
        $keys = @(''); $names = @(Tx 'No app chosen')
        foreach ($row in $rows) { $keys += $row.Key; $names += $row.Name }
        if ($cfg.target -and $keys -notcontains $cfg.target) { $keys += $cfg.target; $names += $(if ($cfg.targetName) { $cfg.targetName } else { $cfg.target }) }
        if ((@($u.VolTarget.Items) -join '|') -cne ($names -join '|')) { Set-ComboItems $u.VolTarget $names; $u.VolTarget.Invalidate() }
        $u.VolTargetKeys = $keys
        $ti = [Math]::Max(0, [Array]::IndexOf([string[]]$keys, [string]$cfg.target))
        if ($u.VolTarget.SelectedIndex -ne $ti) { $u.VolTarget.SelectedIndex = $ti; $u.VolTarget.Invalidate() }
        foreach ($h in 'volDown', 'volUp', 'volMute') { $b = $u["HkBox_$h"]; if ($b -and -not $b.Capturing) { $b.Value = Get-HotkeyBinding $h } }
        # state line
        $levelsSet = @($cfg.levels).Count
        $pending = @(Get-AppVolumePending)
        $u.VolState.Text = if ($pending.Count) { Tx 'Waiting to put back the volume of {0}: it happens when it opens.' ($pending -join ', ') }
        elseif (-not $cfg.on) { Tx 'Off: no shortcuts, nothing changes on Activate. The sliders work anyway.' }
        elseif ($script:Store.state.active -and $levelsSet) { Tx 'Active: your levels are applied.' }
        elseif ($levelsSet) { Tx 'On. Your levels apply when you press Activate.' }
        else { Tx 'On. Pick a level under On Activate to lower an app when you press Activate.' }
    } finally { $script:Loading = $was }
}
