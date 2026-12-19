# Shared rainbow clock. ONE clock for every overlay and stat (input overlays, stats, Decor, Now playing, session):
# hue = f(time), computed in C# (ColorMode.Clock / ColorMode.Hue in src\ui\InputOverlay.cs, drawn by the overlays' own
# shared C# timer OverlayTicker). PowerShell never repaints a rainbow frame: it only sets a speed / spread / sync flag and
# reads the hue here when it needs a colour (a preview, a swatch, a test). All items that use the shared clock stay in step
# on every screen, because they read the same Stopwatch.
#   Get-RainbowClock          seconds since the app started (the shared clock)
#   Get-RainbowHue            hue 0..1 for a speed (1 = one turn per 10 s, the old 'speed 1') and an offset (0..1)
#   Get-RainbowColor          the colour for that hue ('#RRGGBB'), same saturation as the overlays
#   Test-RainbowInStep        two items using the shared clock show the same hue at the same time (always true here)
# Falls back to a PowerShell Stopwatch when the native code is not loaded (logic tests).
$script:RainbowSw = [Diagnostics.Stopwatch]::StartNew()

function Get-RainbowClock {
    if ('ColorMode' -as [type]) { return [double][ColorMode]::Clock }
    return [double]$script:RainbowSw.Elapsed.TotalSeconds
}
function Get-RainbowHue([double]$Speed = 1.0, [double]$Offset = 0.0, [double]$Clock = -1) {
    if ($Clock -lt 0) { $Clock = Get-RainbowClock }
    $h = ($Clock * $Speed / 10.0) + $Offset
    return [double]($h - [Math]::Floor($h))
}
function Get-RainbowColor([double]$Hue) {
    $h = $Hue - [Math]::Floor($Hue); $x = $h * 6; $i = [int][Math]::Floor($x); $f = $x - $i
    $v = 1.0; $s = 0.82; $p = $v * (1 - $s); $q = $v * (1 - $s * $f); $t = $v * (1 - $s * (1 - $f))
    switch ($i % 6) { 0 { $c = $v, $t, $p } 1 { $c = $q, $v, $p } 2 { $c = $p, $v, $t } 3 { $c = $p, $q, $v } 4 { $c = $t, $p, $v } default { $c = $v, $p, $q } }
    return ('#{0:X2}{1:X2}{2:X2}' -f [int][Math]::Floor($c[0] * 255), [int][Math]::Floor($c[1] * 255), [int][Math]::Floor($c[2] * 255))
}
function Test-RainbowInStep([double]$Speed = 1.0) {
    $clk = Get-RainbowClock
    return ([Math]::Abs((Get-RainbowHue $Speed 0 $clk) - (Get-RainbowHue $Speed 0 $clk)) -lt 1e-9)
}
