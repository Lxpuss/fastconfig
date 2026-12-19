# Minimal .ini file read / write (Unreal Engine style).
# On travaille sur une liste de lignes : le reste du fichier n'est jamais reformate.

function Read-IniLines([string]$Path) {
    $l = New-Object 'Collections.Generic.List[string]'
    # Get-Content cost 6-8 ms per read; the stream is opened shared (the game may have the file open), UTF-8 with BOM detection
    if (-not [IO.File]::Exists($Path)) { foreach ($x in @(Get-Content -LiteralPath $Path -Encoding UTF8)) { $l.Add([string]$x) }; return , $l }   # missing: Get-Content reports it as before
    $fs = New-Object IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
    try {
        $sr = New-Object IO.StreamReader($fs, (New-Object Text.UTF8Encoding $false), $true)
        while ($null -ne ($x = $sr.ReadLine())) { $l.Add($x) }
    } finally { $fs.Dispose() }
    return , $l
}

function Save-IniLines([string]$Path, $Lines) {
    [IO.File]::WriteAllLines($Path, $Lines, (New-Object Text.UTF8Encoding $false))
}

function Get-IniRange($Lines, [string]$Section) {
    $s = -1
    for ($i = 0; $i -lt $Lines.Count; $i++) { if ($Lines[$i].Trim() -ieq "[$Section]") { $s = $i; break } }
    if ($s -lt 0) { return $null }
    $e = $Lines.Count
    for ($i = $s + 1; $i -lt $Lines.Count; $i++) { if ($Lines[$i].Trim().StartsWith('[')) { $e = $i; break } }
    return @($s, $e)
}

function Get-IniValue($Lines, [string]$Section, [string]$Key) {
    $r = Get-IniRange $Lines $Section
    if (-not $r) { return $null }
    $rx = '^\s*' + [regex]::Escape($Key) + '\s*=\s*(.*)$'
    for ($i = $r[0] + 1; $i -lt $r[1]; $i++) { if ($Lines[$i] -match $rx) { return $Matches[1].Trim() } }
    return $null
}

# Cherche la cle dans n'importe quelle section (premiere occurrence).
function Get-IniAnyValue($Lines, [string]$Key) {
    $rx = '^\s*' + [regex]::Escape($Key) + '\s*=\s*(.*)$'
    for ($i = 0; $i -lt $Lines.Count; $i++) { if ($Lines[$i] -match $rx) { return $Matches[1].Trim() } }
    return $null
}

# OnlyIfExists : ne cree jamais la cle ni la section si elles n'existent pas deja.
function Set-IniValue($Lines, [string]$Section, [string]$Key, [string]$Value, [bool]$OnlyIfExists) {
    $r = Get-IniRange $Lines $Section
    if (-not $r) {
        if ($OnlyIfExists) { return }
        $Lines.Add(''); $Lines.Add("[$Section]"); $Lines.Add("$Key=$Value"); return
    }
    $rx = '^\s*' + [regex]::Escape($Key) + '\s*='
    for ($i = $r[0] + 1; $i -lt $r[1]; $i++) { if ($Lines[$i] -match $rx) { $Lines[$i] = "$Key=$Value"; return } }
    if (-not $OnlyIfExists) { $Lines.Insert($r[0] + 1, "$Key=$Value") }
}

# Remplace la valeur de la cle partout ou elle existe (toutes sections).
function Set-IniAnywhere($Lines, [string]$Key, [string]$Value) {
    $rx = '^\s*' + [regex]::Escape($Key) + '\s*='
    for ($i = 0; $i -lt $Lines.Count; $i++) { if ($Lines[$i] -match $rx) { $Lines[$i] = "$Key=$Value" } }
}
