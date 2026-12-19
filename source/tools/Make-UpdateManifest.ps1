# Writes latest.json for an update zip (docs\UPDATES.md).
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\Make-UpdateManifest.ps1 -Zip dist\FastConfig-0.9.2.zip -ZipUrl https://github.com/OWNER/REPO/releases/download/v0.9.2/FastConfig-0.9.2.zip [-Version 0.9.2] [-Notes "What changed"] [-Out dist\latest.json]
#       [-Flag '0.9.0=No automatic updates|minor|0.9.1' ...] [-FlaggedFile flagged.json] [-ReleasesFile releases.json] [-KeepFrom old\latest.json]
# Version defaults to the one in the zip name (FastConfig-x.y.z.zip). Prints the SHA256 and the file written.
# Problem versions (optional "flagged" array):
#   -Flag 'version=reason|severity|fixedIn'   repeatable. severity = minor | major | extreme (default major; old names bug = major,
#                                             security = extreme); fixedIn optional. The reason cannot contain '|'.
#   -FlaggedFile   JSON array of { version, reason, severity, fixedIn }.
#   -KeepFrom      a previous latest.json: its flagged entries and its releases (and its own version, as a release) are kept.
# Installable versions (optional "releases" array, lets the app offer the version just above a flagged one):
#   -ReleasesFile  JSON array of { version, zip, sha256, notes }; -KeepFrom adds the old ones. When there is at least one other
#                  release, the one made now is listed as well. No flagged / releases given = the old four-field file.
#   -Importance small|normal   small = a minor bug-fix update: the app shows it quietly in Settings only (no Home banner). Written only when small (per release, not carried by -KeepFrom).
# Later sources win on the same version: -KeepFrom, then -FlaggedFile, then -Flag.
param(
    [Parameter(Mandatory)][string]$Zip,
    [Parameter(Mandatory)][string]$ZipUrl,
    [string]$Version = '',
    [string]$Notes = '',
    [string]$Out = '',
    [string[]]$Flag = @(),
    [string]$FlaggedFile = '',
    [string]$ReleasesFile = '',
    [string]$KeepFrom = '',
    [ValidateSet('small', 'normal')][string]$Importance = 'normal'
)
$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $Zip)) { throw "Zip not found: $Zip" }
$Zip = (Resolve-Path -LiteralPath $Zip).Path
if (-not $Version) { $m = [regex]::Match((Split-Path -Leaf $Zip), '(\d+(\.\d+){1,3})'); if (-not $m.Success) { throw 'Pass -Version (none in the zip name).' }; $Version = $m.Groups[1].Value }
if ($Version -notmatch '^\d+(\.\d+){1,3}$') { throw "Bad version: $Version" }
if ($ZipUrl -notmatch '^https://\S+$') { throw 'ZipUrl must be an https:// address.' }
if (-not $Out) { $Out = Join-Path (Split-Path -Parent $Zip) 'latest.json' }
$sha = (Get-FileHash -Algorithm SHA256 -LiteralPath $Zip).Hash.ToLowerInvariant()

function Read-JsonFile([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { throw "File not found: $Path" }
    return (([IO.File]::ReadAllText((Resolve-Path -LiteralPath $Path).Path)).TrimStart([char]0xFEFF) | ConvertFrom-Json)
}
function Test-VerText([string]$V) { return ($V -match '^\d+(\.\d+){0,3}$') }
function Get-VerKey([string]$V) { $p = @($V.Split('.') | ForEach-Object { [int]$_ }); while ($p.Count -lt 4) { $p += 0 }; return (($p | ForEach-Object { $_.ToString('D6') }) -join '.') }
function Get-Sev([string]$S) {
    switch ($S.Trim().ToLowerInvariant()) { 'minor' { 'minor' } 'extreme' { 'extreme' } 'security' { 'extreme' } 'major' { 'major' } 'bug' { 'major' } '' { 'major' } default { throw "Bad severity '$S' (minor, major or extreme)." } }
}
function New-FlagEntry([string]$V, [string]$Reason, [string]$Sev, [string]$Fixed) {
    $V = $V.Trim().TrimStart('v', 'V'); $Fixed = $Fixed.Trim().TrimStart('v', 'V')
    if (-not (Test-VerText $V)) { throw "Bad flagged version: $V" }
    if ($Fixed -and -not (Test-VerText $Fixed)) { throw "Bad fixedIn version: $Fixed" }
    $e = [ordered]@{ version = $V; reason = (($Reason -replace '[\r\n\t]+', ' ').Trim()); severity = (Get-Sev $Sev) }
    if ($Fixed) { $e['fixedIn'] = $Fixed }
    return $e
}

$flagged = @{}    # version -> entry
$releases = @{}   # version -> entry
if ($KeepFrom) {
    $old = Read-JsonFile $KeepFrom
    foreach ($f in @($old.flagged)) { if ($f -and $f.version) { $e = New-FlagEntry ([string]$f.version) ([string]$f.reason) ([string]$f.severity) ([string]$f.fixedIn); $flagged[$e.version] = $e } }
    foreach ($r in @($old.releases)) { if ($r -and $r.version -and $r.zip -and $r.sha256) { $releases[([string]$r.version)] = [ordered]@{ version = [string]$r.version; zip = [string]$r.zip; sha256 = [string]$r.sha256; notes = [string]$r.notes } } }
    if ($old.version -and $old.zip -and $old.sha256 -and ([string]$old.version) -ne $Version) { $releases[([string]$old.version)] = [ordered]@{ version = [string]$old.version; zip = [string]$old.zip; sha256 = [string]$old.sha256; notes = [string]$old.notes } }
}
if ($FlaggedFile) { foreach ($f in @(Read-JsonFile $FlaggedFile)) { if ($f) { $e = New-FlagEntry ([string]$f.version) ([string]$f.reason) ([string]$f.severity) ([string]$f.fixedIn); $flagged[$e.version] = $e } } }
foreach ($spec in $Flag) {
    $i = $spec.IndexOf('=')
    if ($i -lt 1) { throw "Bad -Flag '$spec' (use version=reason|severity|fixedIn)." }
    $parts = @($spec.Substring($i + 1).Split('|'))
    if ($parts.Count -gt 3) { throw "Bad -Flag '$spec': the reason cannot contain '|'." }
    $e = New-FlagEntry $spec.Substring(0, $i) $parts[0] $(if ($parts.Count -ge 2) { $parts[1] } else { '' }) $(if ($parts.Count -ge 3) { $parts[2] } else { '' })
    $flagged[$e.version] = $e
}
if ($ReleasesFile) {
    foreach ($r in @(Read-JsonFile $ReleasesFile)) {
        if (-not $r) { continue }
        if (-not (Test-VerText ([string]$r.version)) -or ([string]$r.zip) -notmatch '^https://\S+$' -or ([string]$r.sha256) -notmatch '^[0-9a-fA-F]{64}$') { throw "Bad release entry: $($r | ConvertTo-Json -Compress)" }
        $releases[([string]$r.version)] = [ordered]@{ version = [string]$r.version; zip = [string]$r.zip; sha256 = ([string]$r.sha256).ToLowerInvariant(); notes = [string]$r.notes }
    }
}

$doc = [ordered]@{ version = $Version; zip = $ZipUrl; sha256 = $sha; notes = $Notes }
if ($Importance -eq 'small') { $doc['importance'] = 'small' }
if ($flagged.Count) { $doc['flagged'] = @($flagged.Values | Sort-Object { Get-VerKey $_.version }) }
if ($releases.Count) {
    $releases[$Version] = [ordered]@{ version = $Version; zip = $ZipUrl; sha256 = $sha; notes = $Notes }
    $doc['releases'] = @($releases.Values | Sort-Object { Get-VerKey $_.version })
}
$json = $doc | ConvertTo-Json -Depth 5
[IO.File]::WriteAllText($Out, $json, (New-Object Text.UTF8Encoding $false))
Write-Host "sha256  $sha"
if ($flagged.Count) { Write-Host ("flagged " + (@($flagged.Keys | Sort-Object { Get-VerKey $_ }) -join ', ')) }
Write-Host "written $Out"
