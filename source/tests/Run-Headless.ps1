# Headless suites only: the core suites of Run-Tests.ps1 (no window, not even off-screen) plus the own-process suites that use a fake
# display / ini. Use it while the game is running on the PC. The window suites (Click-Harness, HomeTests, WindowTests, V1Tests,
# ModuleStateTests, WaveBTests, QuickMenuTests, PresetEditorTests, ReviewFixTests, FinalFixTests, ThemeTests, ScenarioTests,
# I18nTests, ScreenFadeTests) are NOT run here: run tests\Run-Tests.ps1 once the PC is free.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File tests\Run-Headless.ps1
$ErrorActionPreference = 'Stop'
$src = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Run-Tests.ps1'), [Text.Encoding]::UTF8)
$cut = $src.IndexOf('# one click per control on the real window')
if ($cut -lt 0) { throw 'Run-Tests.ps1 layout changed' }
$head = $src.Substring(0, $cut)
# suites that create a window handle (overlay forms) stay out
$head = ($head -split "`r?`n" | Where-Object { $_ -notmatch "SystemTests\.ps1|NowPlayingTests\.ps1" }) -join "`n"
$tail = @'
foreach ($n in 'ScreenStretchTests', 'FortniteScreenTests', 'GameSafetyTests', 'DisplayLockTests', 'VibranceTests', 'SplitModulesTests', 'DisplayChangeTests', 'PluginTests') {
    $f = Join-Path $PSScriptRoot "$n.ps1"; if (-not (Test-Path $f)) { continue }
    $o = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $f 2>&1 | ForEach-Object { [string]$_ })
    $oCode = $LASTEXITCODE
    foreach ($l in $o) { if ($l -match 'FAIL') { Write-Host "   $l" -ForegroundColor Red } }
    Check "$n : $(@($o | Where-Object { $_ -match ' ok, \d+ failed$|tests: ' })[-1])" ($oCode -eq 0)
}
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
Write-Host ''
Write-Host "$pass passed, $fail failed" -ForegroundColor $(if ($fail) { 'Red' } else { 'Green' })
exit $(if ($fail) { 1 } else { 0 })
'@
$gen = Join-Path $PSScriptRoot '_headless-gen.ps1'
[IO.File]::WriteAllText($gen, $head + "`n" + $tail, (New-Object Text.UTF8Encoding $true))
try { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $gen; exit $LASTEXITCODE } finally { Remove-Item $gen -Force -ErrorAction SilentlyContinue }
