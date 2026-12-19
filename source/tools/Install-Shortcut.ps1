# Optional: creates Start Menu and/or Desktop shortcuts to FastConfig.exe (run from the extracted folder or from tools\).
param([switch]$Desktop, [switch]$NoStartMenu)
$ErrorActionPreference = 'Stop'
$base = $PSScriptRoot
$exe = $null
foreach ($c in @((Join-Path $base 'FastConfig.exe'), (Join-Path (Split-Path -Parent $base) 'dist\FastConfig\FastConfig.exe'))) { if (Test-Path $c) { $exe = $c; break } }
if (-not $exe) { throw 'FastConfig.exe not found. Run tools\Build-Exe.ps1 first.' }
$sh = New-Object -ComObject WScript.Shell
function New-Lnk([string]$dir) {
    $l = $sh.CreateShortcut((Join-Path $dir 'FastConfig.lnk'))
    $l.TargetPath = $exe; $l.WorkingDirectory = Split-Path -Parent $exe; $l.IconLocation = "$exe,0"; $l.Description = 'FastConfig'
    $l.Save(); Write-Host "Shortcut: $dir\FastConfig.lnk"
}
if (-not $NoStartMenu) { New-Lnk ([Environment]::GetFolderPath('Programs')) }
if ($Desktop) { New-Lnk ([Environment]::GetFolderPath('Desktop')) }
