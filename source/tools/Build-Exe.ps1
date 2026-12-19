# Builds the FastConfig program folder (dist\FastConfig by default) with the .NET Framework C# compiler only (no SDK, no third-party tools).
#   FastConfig.exe                    in-process PowerShell host (src\host\Host.cs): no console, icon, version info, one instance, crash safety
#   FastConfig - Emergency reset.exe  same host + -Reset
#   TryhardSwitch.ps1, src\, assets\  the app (loaded by the host from the folder next to the exe)
#   (no lang\: V1 is English only; no src\v2: V2 features are not shipped, docs\V1-PLAN.md)
#   bin\Tryhard.<hash>.dll            native code compiled ONCE here (same hash as src\native\Loader.ps1), so no Add-Type at start
# Usage: powershell -ExecutionPolicy Bypass -File tools\Build-Exe.ps1 [-OutDir <folder>] [-NoZip] [-AppOnly] [-Force] [-RegenIcon] [-Version x.y.z]
#   -OutDir    where to build (default dist\FastConfig, cleaned first). Another folder must be empty or missing, or pass -Force.
#   -NoZip     do not make dist\FastConfig-portable.zip (default only when -OutDir is the default)
#   -AppOnly   only exe + app + bin (no README / bat / Install-Shortcut): used by tools\Build-Installer.ps1
param([string]$OutDir = '', [switch]$NoZip, [switch]$AppOnly, [switch]$Force, [switch]$RegenIcon, [string]$Version = '', [string]$PluginOut = '')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$root = Split-Path -Parent $PSScriptRoot
$tools = $PSScriptRoot
$dist = Join-Path $root 'dist'
$defaultOut = Join-Path $dist 'FastConfig'
$isDefault = -not $OutDir
if ($isDefault) { $OutDir = $defaultOut }
$out = [IO.Path]::GetFullPath($OutDir)
$zip = Join-Path $dist 'FastConfig-portable.zip'
if (-not $isDefault) { $NoZip = $true }
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe' }
if (-not (Test-Path $csc)) { throw 'csc.exe (.NET Framework 4) not found.' }
$sma = Get-ChildItem (Join-Path $env:WINDIR 'Microsoft.NET\assembly\GAC_MSIL\System.Management.Automation') -Recurse -Filter System.Management.Automation.dll -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -match '\\v4\.0_3\.0\.0\.0__31bf3856ad364e35\\' } | Select-Object -First 1
if (-not $sma) { throw 'System.Management.Automation.dll (Windows PowerShell 5.1, GAC) not found.' }

if (-not $Version) {
    $m = [regex]::Match((Get-Content -Raw -LiteralPath (Join-Path $root 'src\core\Paths.ps1')), "Version\s*=\s*'([0-9]+(\.[0-9]+){1,3})'")
    $Version = if ($m.Success) { $m.Groups[1].Value } else { '0.9.0' }
}
$vp = @($Version.Split('.')); while ($vp.Count -lt 4) { $vp += '0' }
$versionNum = $vp -join '.'

# --- icon: the app's own mark (Th.DrawLogo, assets\brand\fastconfig-icon-1024.png): white rounded tile, dark slanted F.
# Drawn as vectors at every size (sharp at 16 px). Only when missing or with -RegenIcon: the installer needs the same file. ---
function New-IconPng([int]$s) {
    $bmp = New-Object Drawing.Bitmap $s, $s, ([Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'; $g.PixelOffsetMode = 'HighQuality'; $g.Clear([Drawing.Color]::Transparent)
    $m = [single]($s / 32.0); $size = [single]($s - 2 * $m); $k = $size / 22.0; $d = [single](12 * $k)
    $p = New-Object Drawing.Drawing2D.GraphicsPath
    $p.AddArc($m, $m, $d, $d, 180, 90); $p.AddArc([single]($m + $size - $d), $m, $d, $d, 270, 90)
    $p.AddArc([single]($m + $size - $d), [single]($m + $size - $d), $d, $d, 0, 90); $p.AddArc($m, [single]($m + $size - $d), $d, $d, 90, 90); $p.CloseFigure()
    $g.FillPath([Drawing.Brushes]::White, $p)
    $pts = foreach ($v in @(@(7.6, 5), @(16.6, 5), @(16.6, 8), @(10.6, 8), @(10.6, 10.2), @(13.8, 10.2), @(13.8, 12.8), @(10.6, 12.8), @(10.6, 17.4), @(7.6, 17.4))) {
        New-Object Drawing.PointF ([single]($m + ($v[0] - 0.22 * ($v[1] - 11)) * $k)), ([single]($m + $v[1] * $k))
    }
    $ink = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(8, 8, 10)); $g.FillPolygon($ink, [Drawing.PointF[]]$pts); $ink.Dispose()
    $g.Dispose()
    $ms = New-Object IO.MemoryStream; $bmp.Save($ms, [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
    return , $ms.ToArray()
}
function Write-Ico([string]$path, [int[]]$sizes) {
    $imgs = foreach ($s in $sizes) { , (New-IconPng $s) }
    $fs = [IO.File]::Create($path); $w = New-Object IO.BinaryWriter $fs
    $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$sizes.Count)
    $off = 6 + 16 * $sizes.Count
    for ($i = 0; $i -lt $sizes.Count; $i++) {
        $s = $sizes[$i]; $b = if ($s -ge 256) { 0 } else { $s }
        $w.Write([byte]$b); $w.Write([byte]$b); $w.Write([byte]0); $w.Write([byte]0)
        $w.Write([uint16]1); $w.Write([uint16]32); $w.Write([uint32]$imgs[$i].Length); $w.Write([uint32]$off)
        $off += $imgs[$i].Length
    }
    foreach ($i in $imgs) { $w.Write($i) }
    $w.Close(); $fs.Close()
}
$ico = Join-Path $tools 'FastConfig.ico'
if ($RegenIcon -or -not (Test-Path -LiteralPath $ico)) { Write-Ico $ico @(16, 20, 24, 32, 40, 48, 64, 128, 256) }

# --- output folder ---
if (Test-Path -LiteralPath $out) {
    $has = @(Get-ChildItem -LiteralPath $out -Force -ErrorAction SilentlyContinue).Count -gt 0
    if ($has -and -not $isDefault -and -not $Force) { throw "Output folder is not empty (use -Force or another -OutDir): $out" }
    if ($has) { Remove-Item -LiteralPath $out -Recurse -Force }
}
New-Item -ItemType Directory -Force $out | Out-Null
$work = Join-Path ([IO.Path]::GetTempPath()) ('FastConfig-exe-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $work | Out-Null
try {
    # --- the two programs: same source, the reset one adds -Reset ---
    $ver = Join-Path $work 'HostVersion.g.cs'
    @"
using System.Reflection;
[assembly: AssemblyTitle("FastConfig")]
[assembly: AssemblyProduct("FastConfig")]
[assembly: AssemblyDescription("FastConfig")]
[assembly: AssemblyCompany("FastConfig")]
[assembly: AssemblyCopyright("FastConfig")]
[assembly: AssemblyVersion("$versionNum")]
[assembly: AssemblyFileVersion("$versionNum")]
"@ | Set-Content -LiteralPath $ver -Encoding UTF8
    function Invoke-Csc([string]$target, [string[]]$extra) {
        $a = @('/nologo', '/target:winexe', '/platform:anycpu', '/optimize+', "/win32icon:$ico", "/win32manifest:$(Join-Path $root 'src\host\FastConfig.manifest')", "/out:$target",
            '/r:System.dll', '/r:System.Windows.Forms.dll', '/r:System.Drawing.dll', "/r:$($sma.FullName)") + $extra + @((Join-Path $root 'src\host\Host.cs'), (Join-Path $root 'src\ui\IntroShapes.cs'), $ver)   # IntroShapes: the loading cover
        & $csc @a
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $target)) { throw "csc failed for $target" }
    }
    Invoke-Csc (Join-Path $out 'FastConfig.exe') @()
    Invoke-Csc (Join-Path $out 'FastConfig - Emergency reset.exe') @('/define:RESETEXE')

    # --- app files (no tests/docs/user data) ---
    Copy-Item -LiteralPath (Join-Path $root 'TryhardSwitch.ps1') -Destination $out
    Copy-Item -LiteralPath (Join-Path $root 'src') -Destination (Join-Path $out 'src') -Recurse
    if (Test-Path -LiteralPath (Join-Path $root 'assets')) { Copy-Item -LiteralPath (Join-Path $root 'assets') -Destination (Join-Path $out 'assets') -Recurse }
    # V1 (docs\V1-PLAN.md): English only, so lang\ is not shipped (the Tx calls fall back to the English keys), and the V2
    # features (src\v2) stay out of the exe / installer / zip: the app runs without them.
    Remove-Item -LiteralPath (Join-Path $out 'src\host') -Recurse -Force -ErrorAction SilentlyContinue   # host source is not needed at run time
    Remove-Item -LiteralPath (Join-Path $out 'src\v2') -Recurse -Force -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath (Join-Path $out 'src\v2')) { throw 'src\v2 is still in the build folder: V2 features must not ship.' }
    # the owner's private folder (supporter-code key, docs\SUPPORT.md) lives outside the repository and must never be in a build
    if (@(Get-ChildItem -LiteralPath $out -Recurse -Force | Where-Object { $_.Name -match '^PRIVATE$|^support-key' }).Count) { throw 'A PRIVATE folder or support-key file is in the build folder: the supporter key must never ship.' }
    Get-ChildItem -LiteralPath $out -Recurse -Force -File | Where-Object { $_.Name -match '^(data|tryhard-data)\.json$|\.log$|\.tmp$|\.bak$' } | Remove-Item -Force

    # --- plugins: each zip is built (dist\plugins) and its SHA-256 written into the shipped catalog: the app installs no other file ---
    $plugin = & (Join-Path $tools 'Build-Plugin.ps1') -Id 'fortnite' -OutDir $(if ($PluginOut) { $PluginOut } else { Join-Path $dist 'plugins' })
    $catalog = Join-Path $out 'src\core\PluginCatalog.ps1'
    $text = [IO.File]::ReadAllText($catalog)
    if (([regex]::Matches($text, "Sha256\s*=\s*''")).Count -ne 1) { throw 'PluginCatalog.ps1: expected exactly one empty Sha256.' }
    [IO.File]::WriteAllText($catalog, [regex]::Replace($text, "Sha256\s*=\s*''", "Sha256 = '$($plugin.Sha256)'"), (New-Object Text.UTF8Encoding $true))
    Write-Host ("Plugin: {0}  sha256 {1}" -f $plugin.Path, $plugin.Sha256)
    if (Test-Path -LiteralPath (Join-Path $out 'plugins')) { throw 'A plugins folder is in the build folder: the base app ships without plugins.' }

    # --- native DLL, compiled once: run the app's own loader in a throw-away process with a throw-away data folder, then ship its DLL ---
    $tmpData = Join-Path $work 'data'
    New-Item -ItemType Directory -Force $tmpData | Out-Null
    $loaderRun = @"
`$ErrorActionPreference = 'Stop'
`$env:TRYHARD_DATA = '$($tmpData.Replace("'", "''"))'
`$script:Root = '$($out.Replace("'", "''"))'
. (Join-Path `$script:Root 'src\core\Paths.ps1'); . (Join-Path `$script:Root 'src\core\Logger.ps1'); . (Join-Path `$script:Root 'src\native\Loader.ps1')
Import-Native
"@
    $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($loaderRun))
    & powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -EncodedCommand $enc
    if ($LASTEXITCODE -ne 0) { throw 'Native DLL build failed (Import-Native).' }
    $dlls = @(Get-ChildItem -LiteralPath (Join-Path $tmpData 'bin') -Filter 'Tryhard.*.dll' -ErrorAction SilentlyContinue)
    if ($dlls.Count -ne 1) { throw "Expected one native DLL, found $($dlls.Count). See $tmpData\app.log" }
    New-Item -ItemType Directory -Force (Join-Path $out 'bin') | Out-Null
    Copy-Item -LiteralPath $dlls[0].FullName -Destination (Join-Path $out 'bin')
    Write-Host ("Native DLL: bin\{0} ({1:N0} KB)" -f $dlls[0].Name, ($dlls[0].Length / 1KB))

    if (-not $AppOnly) {
        Copy-Item -LiteralPath (Join-Path $tools 'Install-Shortcut.ps1') -Destination $out
        @'
@echo off
rem Rescue button: resets screen, image and Fortnite graphics to normal.
start "" "%~dp0FastConfig - Emergency reset.exe"
'@ | Set-Content -LiteralPath (Join-Path $out 'FastConfig - Emergency reset.bat') -Encoding ASCII
        @'
FastConfig
1. HOW TO RUN: extract the whole zip anywhere, then double-click FastConfig.exe (Windows PowerShell 5.1, included in Windows 10/11, is required).
2. WHAT IT CHANGES (only what you switch on, only while Active): screen resolution and colours, Fortnite's graphics settings (a copy of the original file is kept), PC boost options. Back to normal puts everything back.
3. SAFETY: if anything looks wrong (black screen, odd resolution), double-click "FastConfig - Emergency reset.exe" to put everything back to normal.
4. OVERLAYS: the crosshair and on-screen keys are separate windows over the game; nothing is injected into it. Anti-cheat rules can change: use them at your own risk.
5. REMOVE: in FastConfig use Settings > More options > Remove my data and quit, then delete this folder.
6. The app is not code-signed: Windows SmartScreen may warn on first launch.
'@ | Set-Content -LiteralPath (Join-Path $out 'README.txt') -Encoding ASCII
    }
    if (-not $NoZip) {
        if (Test-Path $zip) { Remove-Item $zip -Force }
        Compress-Archive -LiteralPath $out -DestinationPath $zip -CompressionLevel Optimal
        Write-Host "Zip:   $zip"
    }
    Write-Host "Built: $out"
} finally {
    Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
}
