# Animation timing: every animation must last its nominal time on the wall clock, whatever the frame rate or frame pacing
# (docs\PERF.md, "animation speed"). A Tween (time based) and Th.Approach (eased, "s per 15.6 ms") are run on the real
# FrameClock, with frames that are fast, normal and slow (the frame handler burns 0 / 12 / 30 ms), and the wall time is
# compared with the nominal one. Nothing is shown: no window is created (the frame clock has an invisible message window).
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -STA -File tests\AnimTimingTests.ps1   (exit code 0 = all passed)
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { Write-Host 'Run with -STA'; exit 2 }
$script:Root = Split-Path $PSScriptRoot -Parent
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('tryhard-anim-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force (Join-Path $tmp 'data') | Out-Null
$env:TRYHARD_DATA = Join-Path $tmp 'data'
$env:APPDATA = Join-Path $tmp 'roaming'; $env:LOCALAPPDATA = Join-Path $tmp 'local'
New-Item -ItemType Directory -Force $env:APPDATA, $env:LOCALAPPDATA | Out-Null
$env:TRYHARD_REAL_DISPLAY = ''
foreach ($f in 'Paths', 'Logger') { . (Join-Path $script:Root "src\core\$f.ps1") }
. (Join-Path $script:Root 'src\native\Loader.ps1')
$script:Pass = 0; $script:Fail = 0
function T([string]$Name, $Cond) { if ($Cond) { $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor Green } else { $script:Fail++; Write-Host "  FAIL $Name" -ForegroundColor Red } }
Import-Native

$dllPath = [FrameClock].Assembly.Location
Add-Type -ReferencedAssemblies 'System.Windows.Forms', 'System.Drawing', $dllPath -TypeDefinition @'
using System;
using System.Diagnostics;
using System.Threading;
using System.Windows.Forms;

public static class AnimProbe {
    static void Spin(int burn) { if (burn <= 0) return; var s = Stopwatch.StartNew(); while (s.ElapsedMilliseconds < burn) { } }
    // wall ms from Start() to the first frame that sees the Tween finished; burn = ms of work in every frame
    public static double Tween(float ms, int burn, bool oddStep) {
        var w = new Tween(); double done = -1; var sw = Stopwatch.StartNew(); int n = 0;
        FrameTimer tm = new FrameTimer { Interval = 15 };
        tm.Tick += delegate { n++; Spin(oddStep && (n % 3 == 0) ? burn * 3 : burn); if (done < 0 && w.P >= 1f) done = sw.Elapsed.TotalMilliseconds; };
        w.Start(ms); tm.Start();
        while (done < 0 && sw.ElapsedMilliseconds < 8000) { Application.DoEvents(); Thread.Sleep(1); }
        tm.Dispose(); return done;
    }
    // wall ms for Th.Approach(s) to bring 0 within 1 % of 1 (snaps at 0.01), from a FrameTimer tick (the way every control does)
    public static double Approach(float s, int burn) {
        float v = 0f; double done = -1; var sw = Stopwatch.StartNew();
        FrameTimer tm = new FrameTimer { Interval = 15 };
        tm.Tick += delegate { Spin(burn); if (done < 0 && !Th.Approach(ref v, 1f, s)) done = sw.Elapsed.TotalMilliseconds; };
        tm.Start();
        while (done < 0 && sw.ElapsedMilliseconds < 8000) { Application.DoEvents(); Thread.Sleep(1); }
        tm.Dispose(); return done;
    }
    // the same from a plain WinForms Timer (no frame clock): StepMs falls back to 15.6 per call, i.e. the Timer's own pace
    public static double ApproachWinFormsTimer(float s) {
        float v = 0f; double done = -1; var sw = Stopwatch.StartNew();
        var tm = new System.Windows.Forms.Timer { Interval = 15 };
        tm.Tick += delegate { if (done < 0 && !Th.Approach(ref v, 1f, s)) done = sw.Elapsed.TotalMilliseconds; };
        tm.Start();
        while (done < 0 && sw.ElapsedMilliseconds < 8000) { Application.DoEvents(); Thread.Sleep(1); }
        tm.Dispose(); return done;
    }
}
'@

if (Get-Process 'FortniteClient-Win64-Shipping' -ErrorAction SilentlyContinue) { Write-Host 'animation timing tests: skipped (Fortnite is running), 0 ok, 0 failed'; exit 0 }
[Th]::LowFx = $false
[FrameClock]::Current | Out-Null
[FrameClock]::Current.Measure()
Write-Host 'Tween: wall time against nominal' -ForegroundColor Cyan
foreach ($nom in 260, 300, 560) {
    foreach ($burn in 0, 12, 30) {
        $ms = [AnimProbe]::Tween([float]$nom, $burn, $false)
        T "Tween $nom ms, $burn ms of work per frame: $([int]$ms) ms" ($ms -ge $nom - 2 -and $ms -le $nom + 20 + 2 * $burn + 20)
    }
}
$ms = [AnimProbe]::Tween(300, 12, $true)
T "Tween 300 ms, uneven frames: $([int]$ms) ms" ($ms -ge 298 -and $ms -le 400)

Write-Host 'Th.Approach: wall time against the nominal curve' -ForegroundColor Cyan
foreach ($s in 0.14, 0.22, 0.3) {
    $nom = 15.6 * [Math]::Log(0.01) / [Math]::Log(1 - $s)   # time for (1-s)^(t/15.6) to reach 1 %
    foreach ($burn in 0, 12, 30) {
        $ms = [AnimProbe]::Approach([float]$s, $burn)
        T ("Approach s=$s ($([int]$nom) ms nominal), $burn ms of work per frame: $([int]$ms) ms") ($ms -ge $nom * 0.8 -and $ms -le $nom * 1.25 + 40 + 2 * $burn)
    }
}
$ms = [AnimProbe]::ApproachWinFormsTimer(0.22)
$nom = 15.6 * [Math]::Log(0.01) / [Math]::Log(1 - 0.22)
T "Approach from a WinForms Timer (15 ms): $([int]$ms) ms, nominal $([int]$nom)" ($ms -ge $nom * 0.6 -and $ms -le $nom * 1.6)
Write-Host 'Sources: no per-frame constant that would make the speed depend on the frame rate' -ForegroundColor Cyan
$ui = Get-ChildItem -LiteralPath (Join-Path $script:Root 'src\ui') -Filter *.cs
$bad = @($ui | Select-String -Pattern '\.Step\(0\.016f\)|FrameMs\s*\)\s*;\s*tm\.Tick\s*\+=\s*OnTick' | ForEach-Object { "$($_.Filename):$($_.LineNumber)" })
T "no Spring.Step(0.016f) left ($($bad -join ', '))" ($bad.Count -eq 0)
$apply = (Get-Content -LiteralPath (Join-Path $script:Root 'src\ui\Controls.cs') -Raw)
T 'ApplyOverlay runs on the frame clock and scales its steps' ($apply -match 'bool closing, done, doneOk; FrameTimer tm' -and $apply -match 'spin = \(spin \+ 9f \* k\)')
Write-Host ("  frame clock: " + [FrameClock]::Current.Report()) -ForegroundColor DarkGray

try { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }
Write-Host "animation timing tests: $($script:Pass) ok, $($script:Fail) failed"
exit $(if ($script:Fail -eq 0) { 0 } else { 1 })
