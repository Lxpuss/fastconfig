# Streamer mode (Settings > Streaming): FastConfig's own overlays are hidden from screen capture (src\ui\CaptureGuard.cs).
# settings.streamerMode = "Hide FastConfig from captures". settings.streamShow = the modules that stay visible to viewers (ids of
# $script:StreamShowIds: crosshair, overlays, stats, decor, nowplaying, mic). The older settings.streamOverlays (crosshair, input
# overlays and Decor visible, yes / no) is kept in step with it for code that still reads it (Set-StreamShow).

$script:StreamShowLabels = [ordered]@{ crosshair = 'Crosshair'; overlays = 'On-screen keys'; stats = 'Stats'; decor = 'Decor'; nowplaying = 'Now playing'; mic = 'Microphone' }   # i18n-ok (shown with Tx; entries in common.json)

# The modules that stay visible on stream: streamShow when it is a valid list, else (old data) all or none by streamOverlays.
function Get-StreamShow {
    $s = $script:Store.settings
    $p = $s.PSObject.Properties['streamShow']
    $old = if ($s.PSObject.Properties['streamOverlays'] -and $s.streamOverlays -is [bool]) { [bool]$s.streamOverlays } else { $null }
    if ($p -and $null -ne $p.Value) {
        $l = @(@($p.Value) | Where-Object { $_ -is [string] -and $script:StreamShowLabels.Contains($_) } | Select-Object -Unique)
        $three = @('crosshair', 'overlays', 'decor')
        $has = [bool]@($l | Where-Object { $_ -in $three }).Count
        # the older yes / no was changed by code that does not know the list (an older page, an old backup): it wins for the crosshair, input overlays and Decor
        # (an empty list with the yes / no on = a store nobody has migrated yet: everything is shown, as before)
        if ($null -ne $old -and $old -ne $has) { $l = if ($old -and -not $l.Count) { @($script:StreamShowLabels.Keys) } elseif ($old) { @($l + $three | Select-Object -Unique) } else { @($l | Where-Object { $_ -notin $three }) } }
        return $l   # callers wrap in @(): an empty list emits nothing
    }
    if ($null -ne $old -and -not $old) { return }
    return @($script:StreamShowLabels.Keys)
}
# Stores the list and the old yes / no (streamOverlays = a crosshair, input overlays or Decor item is allowed on stream).
function Set-StreamShow([string[]]$Ids) {
    $ok = @(@($Ids) | Where-Object { $script:StreamShowLabels.Contains($_) } | Select-Object -Unique)
    $s = $script:Store.settings
    $s | Add-Member -NotePropertyName streamShow -NotePropertyValue @($ok) -Force
    $s | Add-Member -NotePropertyName streamOverlays -NotePropertyValue ([bool](@($ok | Where-Object { $_ -in 'crosshair', 'overlays', 'decor' }).Count)) -Force
    Save-Store
}

function Update-CaptureGuard {
    if (-not ('CaptureGuard' -as [type]) -or -not $script:Form) { return }
    $s = $script:Store.settings
    try {
        $show = [string[]]@(Get-StreamShow)
        [CaptureGuard]::SetShown($show)
        [CaptureGuard]::Configure([bool]$s.streamerMode, [bool]@($show | Where-Object { $_ -in 'crosshair', 'overlays', 'decor' }).Count, $script:Form)
    } catch { Write-Log WARN "Streamer mode: $($_.Exception.Message)" }
    if (Get-Command Sync-SettingsStream -ErrorAction SilentlyContinue) { Sync-SettingsStream }
}
