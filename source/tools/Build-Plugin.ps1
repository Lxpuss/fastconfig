# Builds a plugin's zip from plugins\<id>: <OutDir>\<id>-<version>.zip, holding plugin.json and the scripts it lists.
# The zip is reproducible (same sources = same bytes: entry order, fixed dates), because the app is built with its SHA-256
# (src\core\PluginCatalog.ps1) and the zip published on github.com/Lxpuss/fastconfig-plugins must be that very file.
# Usage: powershell -ExecutionPolicy Bypass -File tools\Build-Plugin.ps1 [-Id fortnite] [-OutDir dist\plugins]
# Returns { Id, Version, Path, Sha256 }.
param([string]$Id = 'fortnite', [string]$OutDir = '')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$root = Split-Path -Parent $PSScriptRoot
if (-not $OutDir) { $OutDir = Join-Path $root 'dist\plugins' }
$OutDir = [IO.Path]::GetFullPath($OutDir)
$src = Join-Path $root "plugins\$Id"
$manifest = Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $src 'plugin.json') | ConvertFrom-Json
if ($manifest.id -cne $Id) { throw "plugin.json id '$($manifest.id)' is not the folder name '$Id'" }
$version = [string]$manifest.version

$app = [regex]::Match((Get-Content -Raw -LiteralPath (Join-Path $root 'src\core\Paths.ps1')), "Version\s*=\s*'([0-9]+(\.[0-9]+){1,3})'").Groups[1].Value
if ($version -ne $app) { throw "Plugin version $version and app version $app differ (plugins\$Id\plugin.json)" }
$script:PluginCatalog = @()
. (Join-Path $root 'src\core\PluginCatalog.ps1')
$entry = @($script:PluginCatalog | Where-Object { $_.Id -ceq $Id })[0]
if (-not $entry -or $entry.Version -ne $version -or $entry.Url -notlike "*/v$version/$Id-$version.zip") { throw "src\core\PluginCatalog.ps1 does not describe $Id $version" }

$files = New-Object Collections.Generic.List[string]
$files.Add('plugin.json')
foreach ($layer in 'core', 'app') {
    foreach ($n in @($manifest.$layer)) { $files.Add("$layer/$n.ps1") }
    # a script that the manifest forgets would silently be missing from the zip
    foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $src $layer) -File -ErrorAction SilentlyContinue)) {
        if (@($manifest.$layer) -cnotcontains $f.BaseName) { throw "plugins\$Id\$layer\$($f.Name) is not listed in plugin.json" }
    }
}
$names = [string[]]$files.ToArray(); [Array]::Sort($names, [StringComparer]::Ordinal)

New-Item -ItemType Directory -Force $OutDir | Out-Null
$zip = Join-Path $OutDir "$Id-$version.zip"
if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
$stamp = New-Object DateTimeOffset (2000, 1, 1, 0, 0, 0, [TimeSpan]::Zero)
$fs = [IO.File]::Open($zip, [IO.FileMode]::CreateNew)
try {
    $z = New-Object IO.Compression.ZipArchive($fs, [IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($n in $names) {
            $e = $z.CreateEntry($n, [IO.Compression.CompressionLevel]::Optimal)
            $e.LastWriteTime = $stamp
            $bytes = [IO.File]::ReadAllBytes((Join-Path $src ($n.Replace('/', '\'))))
            $s = $e.Open(); try { $s.Write($bytes, 0, $bytes.Length) } finally { $s.Dispose() }
        }
    } finally { $z.Dispose() }
} finally { $fs.Dispose() }
$sha = (Get-FileHash -Algorithm SHA256 -LiteralPath $zip).Hash.ToLowerInvariant()
Set-Content -LiteralPath "$zip.sha256" -Value "$sha  $Id-$version.zip" -Encoding ASCII
[pscustomobject]@{ Id = $Id; Version = $version; Path = $zip; Sha256 = $sha }
