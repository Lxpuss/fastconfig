# Crash recovery. A small "running" marker is written at launch and deleted on a clean exit.
# If it is still there at the next launch AND Tryhard left something changed (screen, image, Fortnite
# graphics, session optimizer), the app asks before restoring. Nothing is ever applied at launch.

function Get-RunMarkerPath { Join-Path $script:App.DataDir 'running.lock' }

function Set-RunMarker {
    try { [IO.File]::WriteAllText((Get-RunMarkerPath), "$PID $((Get-Date).ToString('o'))", (New-Object Text.UTF8Encoding $false)) } catch { Write-Log WARN "Run marker: $($_.Exception.Message)" }
}

function Clear-RunMarker { Remove-Item -LiteralPath (Get-RunMarkerPath) -Force -ErrorAction SilentlyContinue }

function Test-UncleanExit { Test-Path -LiteralPath (Get-RunMarkerPath) }

function Test-LeftoverState {
    $s = $script:Store
    $perf = if (Get-Command Test-PerfSnapshot -ErrorAction SilentlyContinue) { Test-PerfSnapshot } else { $null -ne $s.perfSnapshot }
    $kept = (Get-Command Test-GameKept -ErrorAction SilentlyContinue) -and (Test-GameKept)   # Fortnite's settings kept on purpose: nothing left over
    [bool]($s.state.active -or ($s.snapshot -and -not $kept) -or $s.state.pendingRestore -or $perf)
}

# The screen is not at the mode saved before Activate (<data>\screen-recovery.json, src\core\ScreenMode.ps1) while Tryhard mode is
# off: a crash / kill / power cut left it stretched. A saved mode the screen already has (a reboot reset it) is dropped here.
function Test-ScreenRecoveryLeft {
    try {
        if (-not (Get-Command Test-ScreenRecoveryNeeded -ErrorAction SilentlyContinue)) { return $false }
        $f = Get-ScreenRecoveryPath
        if (-not $f -or -not (Test-Path -LiteralPath $f)) { return $false }
        if (Test-ScreenRecoveryNeeded) { return (-not [bool]$script:Store.state.active) }
        Write-ScreenRecovery @()
    } catch { }
    return $false
}

function Test-RecoveryNeeded {
    if (Get-Command Remove-UserChangedScreenRecovery -ErrorAction SilentlyContinue) { Remove-UserChangedScreenRecovery }
    ((Test-UncleanExit) -and (Test-LeftoverState)) -or (Test-ScreenRecoveryLeft)
}

# ---------- Emergency reset while FastConfig is running ----------
# The running app would write its own state back over the reset's, and its overlays would stay: it is asked to go back to
# normal and quit first (Step-EmergencyResetRequest, src\app\Actions.ps1); when it does not answer, it is stopped.
$script:AppMutexName = "Local\TryhardSwitch.SingleInstance$(if ($env:TRYHARD_DATA) { '.test.' + ($env:TRYHARD_DATA.ToLowerInvariant().GetHashCode() -band 0x7fffffff) })"   # i18n-ok
# One request event per data folder: a test or portable copy with its own data never reaches the user's FastConfig.
function Get-ResetEventName {
    $sha = [Security.Cryptography.SHA1]::Create()
    $tag = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(([string]$script:App.DataDir).ToLowerInvariant()))[0..5] | ForEach-Object { $_.ToString('x2') })
    return "Local\TryhardSwitch.EmergencyReset.$tag"
}
# Second launch while running: the running instance is asked to show its window (src\ui\Intro.cs ShowSignal, same names in
# src\host\Host.cs).
function Get-ShowSignalName { (Get-ResetEventName) -replace '\.EmergencyReset\.', '.Show.' }
function New-ResetRequestEvent { New-Object Threading.EventWaitHandle($false, [Threading.EventResetMode]::ManualReset, (Get-ResetEventName)) }
function Test-NamedMutex([string]$Name) {
    $m = $null
    try { if ([Threading.Mutex]::TryOpenExisting($Name, [ref]$m)) { $m.Dispose(); return $true } } catch { return $true }   # it exists but is not ours to open
    return $false
}
# The process that wrote the run marker, only while it still is that process (not a reused id).
function Get-MarkedAppProcess {
    try {
        $part = [IO.File]::ReadAllText((Get-RunMarkerPath)).Trim() -split ' ', 2
        $p = Get-Process -Id ([int]$part[0]) -ErrorAction Stop
        if ($p.Id -eq $PID -or @('FastConfig', 'powershell', 'pwsh') -notcontains $p.ProcessName) { return $null }
        $marked = [datetime]::Parse($part[1], [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)
        if ($p.StartTime -gt $marked.AddSeconds(2)) { return $null }
        return $p
    } catch { return $null }
}
# 'none' (it was not running) | 'closed' (it quit by itself) | 'stopped' (ended by force) | 'running' (still there)
function Stop-RunningApp([int]$TimeoutMs = 25000, [string]$MutexName = $script:AppMutexName) {
    if (-not (Test-NamedMutex $MutexName)) { return 'none' }
    $p = Get-MarkedAppProcess
    $ev = $null
    try {
        if ([Threading.EventWaitHandle]::TryOpenExisting((Get-ResetEventName), [ref]$ev)) {
            [void]$ev.Set()
            $sw = [Diagnostics.Stopwatch]::StartNew()
            while ($sw.ElapsedMilliseconds -lt $TimeoutMs) {
                if (-not (Test-NamedMutex $MutexName)) { if ($p) { [void]$p.WaitForExit(5000) }; return 'closed' }
                Start-Sleep -Milliseconds 100
            }
        }
    } catch { Write-Log WARN "Reset, asking FastConfig to close: $($_.Exception.Message)" }
    finally { if ($ev) { $ev.Dispose() } }
    if ($p) {
        try { $p.Kill(); [void]$p.WaitForExit(5000) } catch { Write-Log WARN "Reset, stopping FastConfig: $($_.Exception.Message)" }
        if (-not (Test-NamedMutex $MutexName)) { return 'stopped' }
    }
    return 'running'
}

# Screen, gamma, Fortnite graphics (deferred until the game closes if it is open) and session optimizer.
function Invoke-CrashRestore {
    Reset-Screen
    if (Get-Command Restore-ScreenFromRecovery -ErrorAction SilentlyContinue) { [void](Restore-ScreenFromRecovery) }   # exact saved mode if Windows' own setting differs
    $r = Invoke-Deactivate @{}
    if (Get-Command Stop-PerfSession -ErrorAction SilentlyContinue) {
        $pr = Stop-PerfSession
        foreach ($m in $pr.Messages) { $r.Messages.Add($m) }
        if (-not $pr.Ok) { $r.Ok = $false }
    }
    # overlays / modules the lost session had switched on (remembered in settings.modulesMemo): off again
    if (Get-Command Stop-ActivateModules -ErrorAction SilentlyContinue) { try { foreach ($m in @(Stop-ActivateModules)) { $r.Messages.Add($m) } } catch { Write-Log WARN "Crash restore, modules: $($_.Exception.Message)" } }
    [void](Add-HistoryChange 'recover' (Tx 'Restored after an unexpected close'))
    Write-Log INFO "Crash restore: $($r.Messages -join ' | ')"
    return $r
}
