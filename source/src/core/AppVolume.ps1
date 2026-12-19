# App volume (module 'appvolume', page src\app\AppVolumePage.ps1): volume and mute per program (src\native\AudioSessions.cs),
# three shortcuts for one chosen program, and optional levels set while Tryhard mode is on.
#   settings.appVolume    { on, target, targetName, levels: [{ key, name, level 0..100 }] }
#   store.volumeSnapshot  [{ key, name, original 0..1, set 0..1 }]   what FastConfig changed and still has to put back
# One rule (Sync-AppVolume): while the module is on AND Tryhard mode is on, each program with a level has it; otherwise every
# program in the snapshot gets its original back. The original is saved to disk BEFORE the volume changes, so a crash, a
# kill or a power cut cannot lose it; a program that is closed at restore time is restored when it shows up again.
# Windows remembers a program's volume, which is why nothing may be changed without its way back.
# A volume changed by hand (slider, shortcut, Windows mixer) is the player's own and is only replaced by Back to normal for
# the programs that have an Activate level.

$script:AppVolumeKeyPattern = '\A[^\\/:*?"<>|\r\n\t]{1,80}\z'
$script:AppVolumeStep = 10                 # shortcut step, in points
$script:AppVolumeChoices = @(0, 10, 25, 50, 75, 100)   # 'While active' choices on the page
$script:AppVolumeCfg = $null             # the normalised settings object in use (Get-AppVolumeConfig)
# The audio layer (tests replace it: they never touch a real program's volume).
$script:AppVolumeIO = @{
    List      = { if (-not ('AudioSessions' -as [type])) { return @() }; return [AudioSessions]::List() }
    SetVolume = { param([string]$Key, [double]$Level) if (-not ('AudioSessions' -as [type])) { return 0 }; return [AudioSessions]::SetVolume($Key, [float]$Level, 0) }
    SetMute   = { param([string]$Key, [bool]$Mute) if (-not ('AudioSessions' -as [type])) { return 0 }; return [AudioSessions]::SetMute($Key, $Mute, 0) }
}

function Test-AppVolumeKey([string]$Key) { return ([string]$Key -cmatch $script:AppVolumeKeyPattern) }

function ConvertTo-AppVolumeConfig($Raw) {
    $o = [pscustomobject]@{ on = $false; target = ''; targetName = ''; levels = @() }
    if ($null -eq $Raw) { return $o }
    $p = $Raw.PSObject.Properties
    if ($p['on']) { $o.on = ($p['on'].Value -is [bool] -and $p['on'].Value) }
    if ($p['target'] -and (Test-AppVolumeKey ([string]$p['target'].Value))) { $o.target = [string]$p['target'].Value }
    if ($o.target -and $p['targetName']) { $n = [string]$p['targetName'].Value; if ($n.Length -le 80) { $o.targetName = $n } }
    if ($p['levels']) {
        $seen = @{}; $list = New-Object Collections.Generic.List[object]
        foreach ($l in @($p['levels'].Value)) {
            if ($null -eq $l -or $list.Count -ge 40) { continue }
            $k = [string]$l.key
            $v = 0.0
            if (-not (Test-AppVolumeKey $k) -or $seen[$k] -or -not [double]::TryParse([string]$l.level, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$v)) { continue }
            if ($v -lt 0 -or $v -gt 100) { continue }
            $seen[$k] = $true
            $name = [string]$l.name; if ($name.Length -gt 80) { $name = $name.Substring(0, 80) }
            $list.Add([pscustomobject]@{ key = $k; name = $name; level = [int][Math]::Round($v) })
        }
        $o.levels = @($list.ToArray())
    }
    return $o
}

function ConvertTo-AppVolumeSnapshot($Raw) {
    $list = New-Object Collections.Generic.List[object]; $seen = @{}
    foreach ($e in @($Raw)) {
        if ($null -eq $e -or $list.Count -ge 80) { continue }
        $k = [string]$e.key
        if (-not (Test-AppVolumeKey $k) -or $seen[$k]) { continue }
        $orig = -1.0; $set = -1.0
        try { $orig = [double]$e.original; $set = [double]$e.set } catch { continue }
        if ($null -eq $e.original -or $orig -lt 0 -or $orig -gt 1) { continue }
        $seen[$k] = $true
        $list.Add([pscustomobject]@{ key = $k; name = [string]$e.name; original = $orig; set = $set })
    }
    return $list.ToArray()
}

# The live settings object (normalised once, then kept in settings.appVolume).
function Get-AppVolumeConfig {
    $s = $script:Store.settings
    $c = if ($s.PSObject.Properties['appVolume']) { $s.appVolume } else { $null }
    if ($null -ne $c -and [object]::ReferenceEquals($c, $script:AppVolumeCfg)) { return $c }
    $n = ConvertTo-AppVolumeConfig $c
    if ($s.PSObject.Properties['appVolume']) { $s.appVolume = $n } else { $s | Add-Member -NotePropertyName appVolume -NotePropertyValue $n -Force }
    $script:AppVolumeCfg = $n
    return $n
}

function Get-AppVolumeSnapshot { if ($script:Store.PSObject.Properties['volumeSnapshot']) { return @($script:Store.volumeSnapshot | Where-Object { $_ }) }; return @() }
function Set-AppVolumeSnapshot($Entries) {
    $v = @($Entries | Where-Object { $_ })
    if ($script:Store.PSObject.Properties['volumeSnapshot']) { $script:Store.volumeSnapshot = $v } else { $script:Store | Add-Member -NotePropertyName volumeSnapshot -NotePropertyValue $v -Force }
    Save-Store
}

# The programs with sound, ordered by name, Windows sounds last. FastConfig itself is left out. A failure = empty list.
function Get-AppVolumeList {
    try {
        $all = @(& $script:AppVolumeIO.List) | Where-Object { $_ }
        $out = @($all | Where-Object { -not ($_.Pids -and @($_.Pids).Count -eq 1 -and @($_.Pids)[0] -eq $PID) -and [string]$_.Key -ne 'fastconfig' })
        return @($out | Sort-Object @{ e = { [bool]$_.System } }, @{ e = { [string]$_.Name } })
    } catch { Write-Log WARN "App volume, list: $($_.Exception.Message)"; return @() }
}
function Get-AppVolumeName($App) { if ($App.System) { return (Tx 'System sounds') }; if ($App.Name) { return [string]$App.Name }; return [string]$App.Key }
function ConvertTo-AppVolumePercent([double]$Level) { return [int][Math]::Round([Math]::Max(0.0, [Math]::Min(1.0, $Level)) * 100) }

# Now, by hand. $true = the program has a session and took it.
function Set-AppVolumeLevel([string]$Key, [int]$Percent) {
    try { return ([int](& $script:AppVolumeIO.SetVolume $Key ([Math]::Max(0, [Math]::Min(100, $Percent)) / 100.0)) -gt 0) }
    catch { Write-Log WARN "App volume, set '$Key': $($_.Exception.Message)"; return $false }
}
function Set-AppVolumeMuted([string]$Key, [bool]$Mute) {
    try { return ([int](& $script:AppVolumeIO.SetMute $Key $Mute) -gt 0) }
    catch { Write-Log WARN "App volume, mute '$Key': $($_.Exception.Message)" ; return $false }
}

function Get-AppVolumeWanted([string]$Key) { foreach ($l in @((Get-AppVolumeConfig).levels)) { if ($l.key -eq $Key) { return $l } }; return $null }
# The 'While active' level of a program: 0..100, $null = leave it alone. Applied or undone at once when Tryhard mode is on.
function Set-AppVolumeWanted([string]$Key, [string]$Name, $Level) {
    if (-not (Test-AppVolumeKey $Key)) { return }
    $c = Get-AppVolumeConfig
    $list = @($c.levels | Where-Object { $_.key -ne $Key })
    if ($null -ne $Level) { $list += [pscustomobject]@{ key = $Key; name = $Name; level = [Math]::Max(0, [Math]::Min(100, [int]$Level)) } }
    $c.levels = @($list)
    Save-Store
    [void](Sync-AppVolume)
}

# Brings the volumes in line with the rule at the top of this file. -Restore: everything back, whatever the state says
# (Back to normal, emergency reset). Returns plain messages about what changed. Costs nothing when there is nothing to do.
function Sync-AppVolume([switch]$Restore) {
    $msgs = @()
    if (-not $script:Store) { return $msgs }
    $cfg = Get-AppVolumeConfig
    $want = @{}
    if (-not $Restore -and $cfg.on -and $script:Store.state -and $script:Store.state.active) { foreach ($l in @($cfg.levels)) { $want[[string]$l.key] = $l } }
    $snap = @(Get-AppVolumeSnapshot)
    if (-not $want.Count -and -not $snap.Count) { return $msgs }
    $apps = @{}; foreach ($a in @(Get-AppVolumeList)) { $apps[[string]$a.Key] = $a }

    # originals back: programs that no longer have a level to hold
    $keep = New-Object Collections.Generic.List[object]; $back = @(); $changed = $false
    foreach ($e in $snap) {
        if ($want.ContainsKey([string]$e.key)) { $keep.Add($e); continue }
        $ok = $false
        if ($apps.ContainsKey([string]$e.key)) {
            try { $ok = [int](& $script:AppVolumeIO.SetVolume ([string]$e.key) ([double]$e.original)) -gt 0 } catch { Write-Log WARN "App volume, restore '$($e.key)': $($_.Exception.Message)" }
        }
        if ($ok) { $back += [string]$e.name; $changed = $true } else { $keep.Add($e) }   # closed: it waits
    }
    if ($changed) { Set-AppVolumeSnapshot $keep.ToArray() }
    if ($back.Count) { $msgs += (Tx 'Volume back: {0}' ($back -join ', ')) }

    # levels: once per program and per chosen value, so a slider moved by hand afterwards is left alone
    $set = @()
    foreach ($key in @($want.Keys)) {
        if (-not $apps.ContainsKey($key)) { continue }   # not running: applied when it shows up
        $a = $apps[$key]; $l = $want[$key]; $target = [double]$l.level / 100.0
        $now = @(Get-AppVolumeSnapshot)
        $e = $now | Where-Object { $_.key -eq $key } | Select-Object -First 1
        if ($e -and [Math]::Abs([double]$e.set - $target) -lt 0.005) { continue }
        $name = Get-AppVolumeName $a
        # the way back is on disk before the volume moves
        if ($e) { $e.set = $target; Set-AppVolumeSnapshot $now }
        else { Set-AppVolumeSnapshot (@($now) + [pscustomobject]@{ key = $key; name = $name; original = [double]$a.Volume; set = $target }) }
        try { if ([int](& $script:AppVolumeIO.SetVolume $key $target) -gt 0) { $set += (Tx '{0} at {1}%' $name ([int]$l.level)) } } catch { Write-Log WARN "App volume, set '$key': $($_.Exception.Message)" }
    }
    if ($set.Count) { $msgs += ($set -join ', ') }
    return $msgs
}

# Programs still waiting for their original volume (closed when Back to normal ran).
function Get-AppVolumePending { if ($script:Store.state.active -and (Get-AppVolumeConfig).on) { return @() }; return @(Get-AppVolumeSnapshot | ForEach-Object { [string]$_.name }) }

# The module has something to do when Activate runs (Test-ActivateHasWork).
function Test-AppVolumeHasWork { $c = Get-AppVolumeConfig; return ([bool]$c.on -and @($c.levels).Count -gt 0) }

function Set-AppVolumeOn([bool]$On) {
    $c = Get-AppVolumeConfig
    $c.on = $On
    Save-Store
    [void](Sync-AppVolume)   # off: every original comes back now
    if (Get-Command Update-ModuleHotkeys -ErrorAction SilentlyContinue) { try { [void](Update-ModuleHotkeys) } catch { } }   # its keys are held only while it is on
    if (Get-Command Sync-AppVolumePage -ErrorAction SilentlyContinue) { try { Sync-AppVolumePage } catch { } }
}

function Set-AppVolumeTarget([string]$Key, [string]$Name) {
    $c = Get-AppVolumeConfig
    $c.target = $(if (Test-AppVolumeKey $Key) { $Key } else { '' }); $c.targetName = $(if ($c.target) { $Name } else { '' })
    Save-Store
}

# A shortcut (volDown, volUp, volMute) on the chosen program. Returns { Title; Ok; State } for the on-screen card.
function Invoke-AppVolumeKey([string]$Key) {
    $c = Get-AppVolumeConfig
    $r = [pscustomobject]@{ Title = (Tx 'App volume'); Ok = $false; State = (Tx 'Pick an app on the App volume page') }
    if (-not $c.target) { return $r }
    $r.Title = $(if ($c.target -eq 'system') { Tx 'System sounds' } elseif ($c.targetName) { $c.targetName } else { $c.target })
    $a = @(Get-AppVolumeList | Where-Object { $_.Key -eq $c.target }) | Select-Object -First 1
    if (-not $a) { $r.State = (Tx 'No sound from this app right now'); return $r }
    if ($Key -eq 'volMute') {
        $mute = -not [bool]$a.Muted
        if (Set-AppVolumeMuted $c.target $mute) { $r.Ok = -not $mute; $r.State = $(if ($mute) { Tx 'Muted' } else { Tx 'Sound on' }) } else { $r.State = (Tx 'Could not change it') }
    } else {
        $p = (ConvertTo-AppVolumePercent $a.Volume) + $(if ($Key -eq 'volUp') { $script:AppVolumeStep } else { -$script:AppVolumeStep })
        $p = [Math]::Max(0, [Math]::Min(100, $p))
        if (Set-AppVolumeLevel $c.target $p) {
            if ($a.Muted -and $Key -eq 'volUp') { [void](Set-AppVolumeMuted $c.target $false) }
            $r.Ok = $true; $r.State = (Tx '{0}%' $p)
        } else { $r.State = (Tx 'Could not change it') }
    }
    if (Get-Command Sync-AppVolumePage -ErrorAction SilentlyContinue) { try { Sync-AppVolumePage } catch { } }
    return $r
}
