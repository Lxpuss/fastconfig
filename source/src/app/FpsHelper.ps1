# FPS helper: started by FastConfig ONLY when the user turns "Show FPS" on (Windows asks for admin rights once).
# Runs the passive ETW session (src\native\FpsEtw.cs) and writes the FPS of every process that presents frames
# to a small text file read by the main app every second. No injection, nothing is sent to any game.
# Stops by itself when FastConfig exits (parent process gone), when the stop file appears, or on error.
#   -ParentPid  pid of the FastConfig window process
#   -OutFile    text file to write (the stop file is "<OutFile>.stop")
#   -Synthetic  test only: feeds fake presents (pid 4242 at 120 FPS) instead of ETW, works without admin
param([int]$ParentPid = 0, [string]$OutFile = '', [switch]$Synthetic)

$ErrorActionPreference = 'Stop'
if ($ParentPid -le 0 -or -not $OutFile) { exit 2 }
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$stopFile = "$OutFile.stop"

function Write-FpsOut([string]$Text) {
    try {
        $tmp = "$OutFile.tmp"
        [IO.File]::WriteAllText($tmp, $Text, (New-Object Text.UTF8Encoding $false))
        Move-Item -LiteralPath $tmp -Destination $OutFile -Force
    } catch { }
}
function Write-FpsError([string]$Msg) { Write-FpsOut ("FPSHELPER 1`ntime $([DateTime]::UtcNow.ToFileTimeUtc())`nstatus error $($Msg -replace '[\r\n]+', ' ')`n") }   # i18n-ok

$parent = $null
try { $parent = [Diagnostics.Process]::GetProcessById($ParentPid) } catch { exit 3 }
$loaded = $false
try {
    Add-Type -Path (Join-Path $root 'src\native\FpsEtw.cs') -ErrorAction Stop
    $loaded = $true
    if ($Synthetic) {
        $t = [DateTime]::UtcNow.ToFileTimeUtc()
    } elseif (-not [FpsEtw]::Start()) {
        Write-FpsOut ([FpsEtw]::Snapshot()); exit 4
    }
    while ($true) {
        if ($parent.HasExited -or (Test-Path -LiteralPath $stopFile)) { break }
        if ($Synthetic) {
            for ($i = 0; $i -lt 60; $i++) { $t += 83333; [FpsEtw]::Feed(4242, $t) }
            Write-FpsOut ([FpsEtw]::Format([FpsEtw]::Counter, [DateTime]::UtcNow.Ticks, 'ok'))
        } else {
            Write-FpsOut ([FpsEtw]::Snapshot())
            if (-not [FpsEtw]::Running) { break }      # session stopped from outside
        }
        Start-Sleep -Milliseconds 500
    }
    Write-FpsError 'stopped'
} catch {
    Write-FpsError $_.Exception.Message
} finally {
    if ($loaded) { try { [FpsEtw]::Stop() } catch { } }
    Remove-Item -LiteralPath $stopFile -Force -ErrorAction SilentlyContinue
}
