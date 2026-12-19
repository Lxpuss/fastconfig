# Start-up bench: starts the real TryhardSwitch.ps1 (-Shots = off-screen window, no tray icon, no hotkey, never activated) in a child
# process with a temporary TRYHARD_DATA and TRYHARD_PERF, waits for the 'started' mark, then kills the child.
# Run 1 = fresh data (first start, native DLL compiled if no bin cache); runs 2.. = warm data (the usual start).
# -Real: no -Shots: the real window opens (on screen, with the opening animation, tray icon) and the bench stops at the 'first-idle' mark
# (the first time the message loop is idle with the window shown = the window answers clicks); APPDATA / LOCALAPPDATA are temporary too.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File tests\PerfStart.ps1 [-Runs 4]
param([int]$Runs = 4, [switch]$Real)
$root = Split-Path $PSScriptRoot -Parent
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('fastconfig-perfstart-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$data = Join-Path $tmp 'data'; New-Item -ItemType Directory -Force $data | Out-Null
$env:TRYHARD_DATA = $data; $env:TRYHARD_LANG = 'en'
if ($Real) { $env:APPDATA = Join-Path $tmp 'appdata'; $env:LOCALAPPDATA = Join-Path $tmp 'localappdata'; New-Item -ItemType Directory -Force $env:APPDATA, $env:LOCALAPPDATA | Out-Null }
$rows = @()
if ($Real) {   # a user past the first-run screen: one off-screen start makes the data, then the first-run flag is set (the screen would add its own build time)
    $env:TRYHARD_PERF = ''; $p0 = Start-Process powershell.exe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', ('"{0}"' -f (Join-Path $root 'TryhardSwitch.ps1')), '-Shots', ('"{0}"' -f (Join-Path $tmp 'shots0'))) -WindowStyle Hidden -PassThru -Wait
    $df = Join-Path $data 'data.json'
    if (Test-Path $df) { $j = Get-Content $df -Raw -Encoding UTF8 | ConvertFrom-Json; $j.settings | Add-Member -NotePropertyName firstRunDone -NotePropertyValue $true -Force; [IO.File]::WriteAllText($df, ($j | ConvertTo-Json -Depth 12 -Compress), (New-Object Text.UTF8Encoding $false)) }
}
try {
    for ($i = 1; $i -le $Runs; $i++) {
        $perf = Join-Path $tmp "perf$i.txt"; $env:TRYHARD_PERF = $perf
        $shots = Join-Path $tmp "shots$i"
        $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', ('"{0}"' -f (Join-Path $root 'TryhardSwitch.ps1')))
        if (-not $Real) { $argv += @('-Shots', ('"{0}"' -f $shots)) }
        $p = Start-Process powershell.exe -ArgumentList $argv -WindowStyle Hidden -PassThru
        $sw = [Diagnostics.Stopwatch]::StartNew()
        while ($sw.Elapsed.TotalSeconds -lt 120 -and -not $p.HasExited) {
            if ((Test-Path $perf) -and ((Get-Content $perf -Raw) -match $(if ($Real) { 'first-idle' } else { 'started' }))) { break }
            Start-Sleep -Milliseconds 100
        }
        $m = [ordered]@{ run = $i }
        if (Test-Path $perf) { foreach ($l in Get-Content $perf) { $a = $l -split ' '; $m[$a[0]] = [int]$a[1] } }
        try { if (-not $p.HasExited) { $p.Kill() } } catch { }
        Start-Sleep -Milliseconds 800
        $rows += [pscustomobject]$m
    }
} finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
$cols = @(); foreach ($r in $rows) { foreach ($n in $r.PSObject.Properties.Name) { if ($cols -notcontains $n) { $cols += $n } } }   # union of the marks (a mark may be missing in one run)
$rows | Format-Table -AutoSize -Property $cols | Out-String -Width 250
$med = foreach ($c in $cols | Where-Object { $_ -ne 'run' }) { $v = @($rows | Where-Object { $null -ne $_.$c } | ForEach-Object { [int]$_.$c } | Sort-Object); if ($v.Count) { '{0}={1}' -f $c, $v[[int][math]::Floor(($v.Count - 1) / 2)] } }
'median: ' + ($med -join '  ')
