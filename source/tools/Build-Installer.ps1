# Builds the per-user installer and the portable zip from the current sources. Only the .NET Framework C# compiler, no third-party tools.
# Output (in -OutDir, default dist\installer):
#   FastConfig-Setup-<ver>.exe (+ .sha256)    self-contained setup: per-user, no admin, Start Menu, Installed apps entry, uninstaller
#   FastConfig-<ver>-portable.zip (+ .sha256) extract-and-run copy
# Never overwrites an existing artifact unless -Force. Never touches dist\FastConfig or tools\FastConfig.ico.
# Usage: powershell -ExecutionPolicy Bypass -File tools\Build-Installer.ps1 [-OutDir <folder>] [-Version 1.2.3] [-Force] [-NoPortable]
param([string]$OutDir = '', [string]$Version = '', [string]$Publisher = 'FastConfig', [switch]$Force, [switch]$NoPortable)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$root = Split-Path -Parent $PSScriptRoot
$tools = $PSScriptRoot
$inst = Join-Path $root 'installer'
if (-not $OutDir) { $OutDir = Join-Path $root 'dist\installer' }
$OutDir = [IO.Path]::GetFullPath($OutDir)
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe' }
if (-not (Test-Path $csc)) { throw 'csc.exe (.NET Framework 4) not found.' }
$fx = Split-Path -Parent $csc
$ico = Join-Path $tools 'FastConfig.ico'
if (-not (Test-Path $ico)) { throw "Icon not found: $ico (run tools\Build-Exe.ps1 once, it generates it)" }

# --- version: src\core\Paths.ps1 (Version = 'x.y.z') unless given ---
if (-not $Version) {
    $m = [regex]::Match((Get-Content -Raw (Join-Path $root 'src\core\Paths.ps1')), "Version\s*=\s*'([0-9]+(\.[0-9]+){1,3})'")
    if (-not $m.Success) { throw 'Version not found in src\core\Paths.ps1; pass -Version.' }
    $Version = $m.Groups[1].Value
}
if ($Version -notmatch '^[0-9]+(\.[0-9]+){1,3}$') { throw "Bad version: $Version" }
$parts = @($Version.Split('.')); while ($parts.Count -lt 4) { $parts += '0' }
$versionNum = $parts -join '.'

$setupName = "FastConfig-Setup-$Version.exe"
$zipName = "FastConfig-$Version-portable.zip"
$targets = @($setupName, "$setupName.sha256")
if (-not $NoPortable) { $targets += @($zipName, "$zipName.sha256") }
New-Item -ItemType Directory -Force $OutDir | Out-Null
foreach ($t in $targets) {
    $p = Join-Path $OutDir $t
    if ((Test-Path -LiteralPath $p) -and -not $Force) { throw "Already exists (use -Force or another -OutDir): $p" }
}

# --- staging (temp, removed at the end) ---
$work = Join-Path ([IO.Path]::GetTempPath()) ("FastConfig-build-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
$app = Join-Path $work 'FastConfig'
New-Item -ItemType Directory -Force $app | Out-Null
try {
    function Invoke-Csc([string[]]$a) {
        & $csc @(@('/nologo', '/optimize+', "/win32icon:$ico") + $a)
        if ($LASTEXITCODE -ne 0) { throw "csc failed: $($a -join ' ')" }
    }

    # 1. app files: built by tools\Build-Exe.ps1 (in-process PowerShell host exe + reset exe + script + src + assets + precompiled native DLL)
    $pluginOut = Join-Path $work 'plugins'
    & (Join-Path $tools 'Build-Exe.ps1') -OutDir $app -AppOnly -Force -NoZip -PluginOut $pluginOut
    if ($LASTEXITCODE -ne 0 -and $null -ne $LASTEXITCODE) { throw 'Build-Exe.ps1 failed' }
    # stray pictures (screenshots) stay out; assets\ ships whole (the title bar wordmark is a .png, as in the portable zip)
    Get-ChildItem $app -Recurse -Force -File | Where-Object { $_.Name -match '^(data|tryhard-data)\.json$|\.log$|\.tmp$|\.bak$' -or ($_.Extension -eq '.png' -and $_.FullName -notlike "$app\assets\*") } | Remove-Item -Force
    @'
@echo off
rem Rescue button: resets screen, image and Fortnite graphics to normal.
start "" "%~dp0FastConfig - Emergency reset.exe"
'@ | Set-Content (Join-Path $app 'FastConfig - Emergency reset.bat') -Encoding ASCII
    if (@(Get-ChildItem -LiteralPath $app -Recurse -Force | Where-Object { $_.Name -match '^PRIVATE$|^support-key' }).Count) { throw 'A PRIVATE folder or support-key file is in the installer files: the supporter key must never ship.' }

    # 2. setup + uninstaller
    $gen = Join-Path $work 'Version.cs'
    $pubCs = $Publisher.Replace('\', '\\').Replace('"', '\"')
    "static partial class Env { public const string Version = `"$Version`"; public const string VersionNum = `"$versionNum`"; public const string Publisher = `"$pubCs`"; }" |
        Set-Content $gen -Encoding UTF8
    $common = @('/target:winexe', '/platform:anycpu', '/r:System.dll', '/r:System.Windows.Forms.dll', '/r:System.Drawing.dll', '/r:System.Management.dll',
        "/r:$(Join-Path $fx 'System.IO.Compression.dll')", "/r:$(Join-Path $fx 'System.IO.Compression.FileSystem.dll')")
    $un = Join-Path $app 'uninstall.exe'
    Invoke-Csc (@("/out:$un", '/define:UNINSTALLER') + $common + @((Join-Path $inst 'Setup.cs'), $gen))

    $payload = Join-Path $work 'payload.zip'
    [IO.Compression.ZipFile]::CreateFromDirectory($app, $payload, [IO.Compression.CompressionLevel]::Optimal, $false)
    $setup = Join-Path $work $setupName
    $pluginZip = @(Get-ChildItem -LiteralPath $pluginOut -Filter 'fortnite-*.zip')[0].FullName   # the setup's "Fortnite plugin" box: works with no internet
    Invoke-Csc (@("/out:$setup", "/resource:$payload,payload.zip", "/resource:$pluginZip,plugin-fortnite.zip") + $common + @((Join-Path $inst 'Setup.cs'), $gen))

    # 3. portable zip (no uninstaller; Install-Shortcut + README instead)
    if (-not $NoPortable) {
        Remove-Item $un -Force
        Copy-Item (Join-Path $tools 'Install-Shortcut.ps1') $app
        @'
FastConfig (portable)
1. HOW TO RUN: extract the whole zip anywhere, then double-click FastConfig.exe (Windows PowerShell 5.1, included in Windows 10/11, is required).
2. WHAT IT CHANGES (only what you switch on, only while Active): screen resolution and colours, Fortnite's graphics settings (a copy of the original file is kept), PC boost options. Back to normal puts everything back.
3. SAFETY: if anything looks wrong (black screen, odd resolution), double-click "FastConfig - Emergency reset.exe" to put everything back to normal.
4. OVERLAYS: the crosshair and on-screen keys are separate windows over the game; nothing is injected into it. Anti-cheat rules can change: use them at your own risk.
5. REMOVE: in FastConfig use Settings > More options > Remove my data and quit, then delete this folder.
6. The app is not code-signed: Windows SmartScreen may warn on first launch.
'@ | Set-Content (Join-Path $app 'README.txt') -Encoding ASCII
        $zipTmp = Join-Path $work $zipName
        [IO.Compression.ZipFile]::CreateFromDirectory($app, $zipTmp, [IO.Compression.CompressionLevel]::Optimal, $true)
    }

    # 4. publish + SHA256 (format: "<hash> *<file>", readable by sha256sum -c and by eye)
    $published = @($setup)
    if (-not $NoPortable) { $published += $zipTmp }
    foreach ($f in $published) {
        $dest = Join-Path $OutDir (Split-Path -Leaf $f)
        Copy-Item -LiteralPath $f -Destination $dest -Force
        $h = (Get-FileHash -Algorithm SHA256 -LiteralPath $dest).Hash.ToLowerInvariant()
        "$h *$(Split-Path -Leaf $dest)" | Set-Content -LiteralPath "$dest.sha256" -Encoding ASCII
        Write-Host ("{0,-40} {1,8:N0} KB  sha256 {2}" -f (Split-Path -Leaf $dest), ((Get-Item -LiteralPath $dest).Length / 1KB), $h)
    }
    Write-Host "Output: $OutDir"
} finally {
    Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
}
