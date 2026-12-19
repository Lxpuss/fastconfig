# Hidden helper started by "Back to normal" when Fortnite is still open (src\core\TryhardService.ps1, Start-RestoreWatcher).
# Fortnite keeps its resolution until it restarts and rewrites its settings file when it closes, so the original in-game
# resolution can only be written back AFTER the game has closed. This helper waits for that moment and does it, even if
# FastConfig is closed or restarted meanwhile. While FastConfig is running, its own 2 s tick does the same job: the helper
# then just waits until the restore is done (data.json no longer asks for it) or FastConfig closes.
# One helper at a time per data folder (named mutex). Gives up after -MaxHours.
param(
    [Parameter(Mandatory = $true)][string]$DataFile,
    [Parameter(Mandatory = $true)][string]$IniPath,
    [string]$ProcName = 'FortniteClient-Win64-Shipping',
    [string]$AppMutex = "Local\TryhardSwitch.SingleInstance$(if ($env:TRYHARD_DATA) { '.test.' + ($env:TRYHARD_DATA.ToLowerInvariant().GetHashCode() -band 0x7fffffff) })",   # i18n-ok
    [double]$MaxHours = 12,
    [int]$SettleMs = 2000
)
$ErrorActionPreference = 'Stop'
$script:Root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$env:TRYHARD_DATA = Split-Path $DataFile -Parent
foreach ($f in 'Paths', 'Logger', 'IniFile', 'FortniteRestore') { . (Join-Path $script:Root "src\core\$f.ps1") }
$script:App.IniPath = $IniPath
$script:App.FortniteProc = $ProcName
$script:App.DataFile = $DataFile

$sha = [Security.Cryptography.SHA1]::Create()
$tag = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($DataFile.ToLowerInvariant()))[0..5] | ForEach-Object { $_.ToString('x2') })
$created = $false
$mutex = New-Object Threading.Mutex($true, "Local\TryhardSwitch.RestoreWatcher.$tag", [ref]$created)
if (-not $created) {
    # another helper already watches this data folder; it may be just leaving (Tryhard was on): wait a moment for it
    $got = $false
    try { $got = $mutex.WaitOne(4000) } catch [Threading.AbandonedMutexException] { $got = $true } catch { }
    if (-not $got) { return }
}

# data.json is replaced atomically by FastConfig; a read can still fail at the exact moment of the swap: retry
function Read-Data {
    for ($i = 0; $i -lt 5; $i++) {
        if (-not (Test-Path -LiteralPath $DataFile)) { return $null }
        try { return (Get-Content -Raw -Encoding UTF8 -LiteralPath $DataFile | ConvertFrom-Json) } catch { Start-Sleep -Milliseconds 300 }
    }
    return $null
}
function Save-Data($d) {
    $tmp = "$DataFile.watch.tmp"
    [IO.File]::WriteAllText($tmp, (ConvertTo-Json -InputObject $d -Depth 20 -Compress), (New-Object Text.UTF8Encoding $false))
    try { [IO.File]::Replace($tmp, $DataFile, "$DataFile.bak", $true) }   # same as Save-Store: the previous version stays
    catch { Move-Item -LiteralPath $tmp -Destination $DataFile -Force }
}
function Test-AppRunning {
    $m = $null
    try { if ([Threading.Mutex]::TryOpenExisting($AppMutex, [ref]$m)) { $m.Dispose(); return $true } } catch { }
    return $false
}

try {
    Write-Log INFO 'Restore watcher: waiting for Fortnite to close'
    $deadline = (Get-Date).AddHours($MaxHours)
    # Activate queues the settings a moment BEFORE it saves "active": an inactive state with something waiting is not final yet
    $grace = (Get-Date).AddSeconds(30)
    while ((Get-Date) -lt $deadline) {
        $d = Read-Data
        if (-not $d -or -not $d.state) { break }
        # two jobs: the originals back after "back to normal", or what waits while the screen stays stretched / while the
        # settings are kept for the next launch (state.gameKept: never restored here)
        $kept = [bool]((-not $d.state.active) -and $d.state.gameKept)
        $waiting = [bool](($d.state.active -or $kept) -and $d.state.pendingGfx)
        $rend = [string]$d.state.pendingRenderer   # the rendering mode chosen while the game ran (TryhardService.ps1)
        if (-not $d.state.active -and -not $kept -and $d.state.pendingGfx -and -not $d.state.pendingRestore -and (Get-Date) -lt $grace) { Start-Sleep -Milliseconds 500; continue }
        if (-not $rend -and -not $waiting -and ($d.state.active -or -not $d.state.pendingRestore -or -not $d.snapshot)) { break }   # nothing (left) to do
        if (Test-FortniteRunning) { Start-Sleep -Milliseconds 1500; continue }
        Start-Sleep -Milliseconds $SettleMs   # let the game finish writing its settings file
        if (Test-FortniteRunning) { continue }
        if (Test-AppRunning) { Start-Sleep -Milliseconds 1500; continue }   # FastConfig is open: its tick restores
        $d = Read-Data
        $rend = if ($d -and $d.state) { [string]$d.state.pendingRenderer } else { '' }
        if (@('es31', 'sm6', 'sm5') -ccontains $rend) {
            $g = Invoke-GfxApply @(New-GfxChange $script:SecRhi 'PreferredFeatureLevel' $rend $false) $null
            if (-not $g.Ok) { Write-Log WARN "Restore watcher: $($g.Message)"; break }
            $d.state.PSObject.Properties.Remove('pendingRenderer')
            Save-Data $d
            Write-Log INFO "Restore watcher: rendering mode written (changed=$($g.Changed))"
            continue   # anything else waiting
        }
        if ($d -and ($d.state.active -or $d.state.gameKept) -and $d.state.pendingGfx) {
            $ch = @(@($d.state.pendingGfx.changes) | Where-Object { $_ -and $_.key } | ForEach-Object { New-GfxChange ([string]$_.section) ([string]$_.key) ([string]$_.value) ([bool]$_.only) })
            $g = Invoke-GfxApply $ch $null
            if (-not $g.Ok) { Write-Log WARN "Restore watcher: $($g.Message)"; break }
            $d.state.PSObject.Properties.Remove('pendingGfx')
            Save-Data $d
            Write-Log INFO "Restore watcher: waiting Fortnite settings written (changed=$($g.Changed))"
            break
        }
        if (-not $d -or -not $d.state.pendingRestore -or -not $d.snapshot -or $d.state.active -or $d.state.gameKept) { break }
        $g = Invoke-GfxApply @(Protect-GfxRestore (Get-GfxRestoreChanges @($d.snapshot)) ([string]$d.state.stretchNative)) $null
        if ($g.Ok) {
            $d.snapshot = $null
            $d.state.pendingRestore = $false
            foreach ($n in 'stretchRes', 'stretchNative') { if ($d.state.PSObject.Properties[$n]) { $d.state.PSObject.Properties.Remove($n) } }   # as Clear-GfxSnapshot
            Save-Data $d
            Write-Log INFO "Restore watcher: original Fortnite resolution restored (changed=$($g.Changed))"
        } else { Write-Log WARN "Restore watcher: $($g.Message)" }
        break
    }
} catch { Write-Log ERROR "Restore watcher: $($_.Exception.Message)" }
finally { try { $mutex.ReleaseMutex() } catch { } }
