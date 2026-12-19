# The test lock in src\native\Display.cs: a run with its own data folder (TRYHARD_DATA) never changes the real screen.
# Reads the real gamma ramp with its own GetDeviceGammaRamp (read only), asks Display for a strong colour change and for a
# resolution change, then checks the real ramp did not move. Own process: Display's lock is read once per process.
# Never sets TRYHARD_REAL_DISPLAY. Prints "display lock tests: N passed, M failed"; exit code = failures.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
if (-not $env:TRYHARD_DATA) { $env:TRYHARD_DATA = Join-Path ([IO.Path]::GetTempPath()) ('tryhard-lock-' + [guid]::NewGuid().ToString('N').Substring(0, 8)) }
Remove-Item Env:\TRYHARD_REAL_DISPLAY -ErrorAction SilentlyContinue
$pass = 0; $fail = 0
function Check([string]$Name, [bool]$Ok) { if ($Ok) { $script:pass++; Write-Host "  ok   $Name" } else { $script:fail++; Write-Host "  FAIL $Name" } }
Add-Type -Path (Join-Path $root 'src\native\Display.cs') -ReferencedAssemblies 'System.Windows.Forms', 'System.Drawing'
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class RealRamp {
    [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr h);
    [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr h, IntPtr dc);
    [DllImport("gdi32.dll")] static extern bool GetDeviceGammaRamp(IntPtr dc, ushort[] r);
    public static ushort[] Read() { var r = new ushort[768]; IntPtr dc = GetDC(IntPtr.Zero); try { GetDeviceGammaRamp(dc, r); } finally { ReleaseDC(IntPtr.Zero, dc); } return r; }
}
'@
# the lock flag first (reflection, read only): nothing is asked of the screen unless it is on
$fl = [Display].GetField('Locked', [Reflection.BindingFlags]'NonPublic,Static')
$locked = $fl -and [bool]$fl.GetValue($null)
Check 'lock on when TRYHARD_DATA is set' $locked
if ($locked) {
    $before = [RealRamp]::Read()
    $ok = [Display]::Gamma(0.08, 1.4, 1.3)
    $after = [RealRamp]::Read()
    $same = $true; for ($i = 0; $i -lt 768; $i++) { if ($before[$i] -ne $after[$i]) { $same = $false; break } }
    $fake = [Display].GetField('fakeRamp', [Reflection.BindingFlags]'NonPublic,Static').GetValue($null)
    Check 'colour change kept in memory only' ([bool]$ok -and $null -ne $fake)
    Check 'the real gamma ramp did not change' $same
    [void][Display]::Gamma(0, 1, 1)
    # resolution: every ChangeDisplaySettings* call goes through the locked wrappers (source check, nothing is called)
    $src = [IO.File]::ReadAllText((Join-Path $root 'src\native\Display.cs'))
    $raw = @($src -split "`n" | Where-Object { $_ -match '(?<![\w])ChangeDisplaySettings\w*_\(' -and $_ -notmatch 'extern|Locked \?' }).Count
    Check "resolution writes only through the locked wrappers ($raw unguarded calls)" ($raw -eq 0)
}
Write-Host "display lock tests: $pass passed, $fail failed"
exit $fail
