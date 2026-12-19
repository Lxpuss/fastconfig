# Crosshair sharing as a file: a .zip holding crosshair.json plus the pictures it uses (image mode picture and
# every image layer of the Draw mode). On import ONLY entries named by the JSON with a strict pattern are read
# (never a free extraction: no path tricks), sizes are capped, the JSON goes through New-CrossConfig (clamped)
# and each picture is checked and copied into the app folder under a new random name.

Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem, System.Drawing

$script:CrossImageMaxBytes = 4MB
$script:CrossImageMaxSide = 2048
$script:CrossZipMaxBytes = 16MB
$script:CrossZipMaxImages = 8
$script:CrossImageExt = @('.png', '.jpg', '.jpeg', '.gif', '.bmp')

function Get-CrossImageDir {
    $d = Join-Path $script:App.DataDir 'crosshairs'
    New-Item -ItemType Directory -Force -Path $d | Out-Null
    return $d
}

# The picture format from its first bytes ('.png', '.jpg', '.gif', '.bmp') or '' : the file name is never trusted.
function Get-CrossImageKind([byte[]]$Bytes) {
    if ($null -eq $Bytes -or $Bytes.Length -lt 8) { return '' }
    if ($Bytes[0] -eq 0x89 -and $Bytes[1] -eq 0x50 -and $Bytes[2] -eq 0x4E -and $Bytes[3] -eq 0x47) { return '.png' }
    if ($Bytes[0] -eq 0xFF -and $Bytes[1] -eq 0xD8 -and $Bytes[2] -eq 0xFF) { return '.jpg' }
    if ($Bytes[0] -eq 0x47 -and $Bytes[1] -eq 0x49 -and $Bytes[2] -eq 0x46 -and $Bytes[3] -eq 0x38) { return '.gif' }
    if ($Bytes[0] -eq 0x42 -and $Bytes[1] -eq 0x4D) { return '.bmp' }
    return ''
}
# Decodes the bytes in memory with validation (no file lock, nothing kept): $true when it is a real picture within the caps.
function Test-CrossImageBytes([byte[]]$Bytes) {
    if ($null -eq $Bytes -or $Bytes.Length -lt 8 -or $Bytes.Length -gt $script:CrossImageMaxBytes) { return $false }
    if (-not (Get-CrossImageKind $Bytes)) { return $false }
    $ms = $null; $img = $null
    try {
        $ms = New-Object IO.MemoryStream(, $Bytes)
        $img = [Drawing.Image]::FromStream($ms, $false, $true)
        return ($img.Width -ge 1 -and $img.Height -ge 1 -and $img.Width -le $script:CrossImageMaxSide -and $img.Height -le $script:CrossImageMaxSide)
    } catch { return $false }
    finally { if ($img) { $img.Dispose() }; if ($ms) { $ms.Dispose() } }
}
# Reads a whole file without locking it (other apps can keep writing or deleting it); $null when missing or larger than Max.
function Read-CrossFileBytes([string]$Path, [long]$Max) {
    try {
        if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
        $fs = [IO.File]::Open($Path, 'Open', 'Read', ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))   # i18n-ok
        try {
            if ($fs.Length -gt $Max -or $fs.Length -lt 1) { return $null }
            $buf = New-Object byte[] ([int]$fs.Length); $off = 0
            while ($off -lt $buf.Length) { $n = $fs.Read($buf, $off, $buf.Length - $off); if ($n -le 0) { break }; $off += $n }
            if ($off -ne $buf.Length) { return $null }
            return , $buf
        } finally { $fs.Dispose() }
    } catch { return $null }
}

function Test-CrossImageFile([string]$Path) {
    if (-not $Path -or $script:CrossImageExt -notcontains ([IO.Path]::GetExtension($Path).ToLower())) { return $false }
    return (Test-CrossImageBytes (Read-CrossFileBytes $Path $script:CrossImageMaxBytes))
}

# Copies a chosen picture into the app folder (the preset keeps working if the original moves). Returns the new path or $null.
# The copy is written from the bytes that were checked (the original can change in between: it is not read twice).
function Copy-CrossImage([string]$Path) {
    if (-not $Path -or $script:CrossImageExt -notcontains ([IO.Path]::GetExtension($Path).ToLower())) { return $null }
    $bytes = Read-CrossFileBytes $Path $script:CrossImageMaxBytes
    if (-not (Test-CrossImageBytes $bytes)) { return $null }
    $dest = Join-Path (Get-CrossImageDir) ([guid]::NewGuid().ToString('N').Substring(0, 12) + (Get-CrossImageKind $bytes))
    [IO.File]::WriteAllBytes($dest, $bytes)
    return $dest
}

# Creates the .zip. Returns $null on success, otherwise an error message.
function Export-CrossZip($Cross, [string]$ZipPath, [string]$Name = 'Crosshair') {   # i18n-ok
    try {
        $c = New-CrossConfig $Cross
        $files = New-Object System.Collections.ArrayList
        $add = {
            param($src)
            if ($files.Count -ge $script:CrossZipMaxImages -or -not (Test-CrossImageFile $src)) { return '' }
            $entry = 'image' + ($files.Count + 1) + [IO.Path]::GetExtension($src).ToLower()
            [void]$files.Add(@{ Src = $src; Entry = $entry })
            return $entry
        }
        $layers = @(foreach ($l in @($c.layers)) {
            $k = $l.PSObject.Copy()
            if ($k.type -eq 'image') { $k.path = & $add $k.path }
            $k
        })
        $img = $c.image.PSObject.Copy(); $img.path = & $add $c.image.path
        $meta = [pscustomobject][ordered]@{
            format = 'TRYHARD-CROSSHAIR-3'; name = $Name
            cross  = [pscustomobject][ordered]@{ version = 2; mode = $c.mode; layers = $layers; classic = $c.classic; image = $img; react = $c.react }
        }
        if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force }
        $zip = [IO.Compression.ZipFile]::Open($ZipPath, 'Create')   # i18n-ok
        try {
            $e = $zip.CreateEntry('crosshair.json')
            $w = New-Object IO.StreamWriter($e.Open(), (New-Object Text.UTF8Encoding $false))
            $w.Write((ConvertTo-Json -InputObject $meta -Depth 10)); $w.Dispose()
            foreach ($f in $files) { [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $f.Src, $f.Entry) }
        } finally { $zip.Dispose() }
        return $null
    } catch { return (Tx 'Export failed: {0}' $_.Exception.Message) }
}

# Extracts one named picture entry; returns the validated local path or ''.
function Get-CrossZipImage($Zip, [string]$Entry, [string]$Pattern, [ref]$Count) {
    if ($Entry -cnotmatch $Pattern -or $Count.Value -ge $script:CrossZipMaxImages) { return '' }
    $ie = $Zip.Entries | Where-Object { $_.FullName -ceq $Entry } | Select-Object -First 1
    if (-not $ie -or $ie.Length -gt $script:CrossImageMaxBytes -or $ie.Length -lt 8) { return '' }
    $Count.Value++
    $dest = Join-Path (Get-CrossImageDir) ([guid]::NewGuid().ToString('N').Substring(0, 12) + [IO.Path]::GetExtension($Entry).ToLower())
    [IO.Compression.ZipFileExtensions]::ExtractToFile($ie, $dest)
    [void]$script:CrossZipExtracted.Add($dest)
    if (Test-CrossImageFile $dest) { return $dest }
    Remove-Item -LiteralPath $dest -Force -ErrorAction SilentlyContinue
    return ''
}

# Reads the .zip. Returns { Ok, Message, Name, Cross }.
function Import-CrossZip([string]$ZipPath) {
    $out = [pscustomobject]@{ Ok = $false; Message = ''; Name = ''; Cross = $null }
    $zip = $null
    $script:CrossZipExtracted = New-Object System.Collections.ArrayList
    try {
        if (-not (Test-Path -LiteralPath $ZipPath)) { $out.Message = (Tx 'File not found'); return $out }
        if ((Get-Item -LiteralPath $ZipPath).Length -gt $script:CrossZipMaxBytes) { $out.Message = (Tx 'File too large'); return $out }
        $zip = [IO.Compression.ZipFile]::OpenRead($ZipPath)
        $je = $zip.Entries | Where-Object { $_.FullName -ceq 'crosshair.json' } | Select-Object -First 1
        if (-not $je -or $je.Length -gt 64KB) { $out.Message = (Tx 'This zip is not a Tryhard Switch crosshair'); return $out }
        $r = New-Object IO.StreamReader($je.Open(), [Text.Encoding]::UTF8); $txt = $r.ReadToEnd(); $r.Dispose()
        $meta = $txt | ConvertFrom-Json
        $n = 0
        if ($meta.format -eq 'TRYHARD-CROSSHAIR-1') {
            # old single-picture format (flat crosshair settings)
            $raw = $meta.cross
            if ($null -eq $raw) { $out.Message = (Tx 'Unknown format'); return $out }
            $p = Get-CrossZipImage $zip ([string]$meta.image) '^image\.(png|jpg|jpeg|gif|bmp)$' ([ref]$n)
            $raw | Add-Member -NotePropertyName image -NotePropertyValue $p -Force
            $c = New-CrossConfig $raw
        } elseif ($meta.format -eq 'TRYHARD-CROSSHAIR-2' -or $meta.format -eq 'TRYHARD-CROSSHAIR-3') {
            # 3 = 2 + the reactive behaviour and the newer layer types (all read by New-CrossConfig)
            $raw = $meta.cross
            if ($null -eq $raw) { $out.Message = (Tx 'Unknown format'); return $out }
            $pat = '^image\d{1,2}\.(png|jpg|jpeg|gif|bmp)$'
            $layers = @(foreach ($l in @($raw.layers)) {
                if ($null -eq $l -or $l -is [string]) { continue }
                if ([string]$l.type -eq 'image') {
                    $p = Get-CrossZipImage $zip ([string]$l.path) $pat ([ref]$n)
                    if (-not $p) { continue }          # picture missing or invalid: the layer is dropped
                    $l.path = $p
                }
                $l
            })
            $img = $raw.image
            if ($null -ne $img -and $img -isnot [string]) { $img.path = Get-CrossZipImage $zip ([string]$img.path) $pat ([ref]$n) }
            $c = New-CrossConfig ([pscustomobject]@{ mode = $raw.mode; layers = $layers; classic = $raw.classic; image = $img; react = $raw.react })
            if ($c.mode -eq 'image' -and -not $c.image.path) { $out.Message = (Tx 'The picture in this zip is missing or invalid'); return $out }
            if ($c.mode -eq 'draw' -and @($c.layers).Count -eq 0) { $out.Message = (Tx 'Nothing to import'); return $out }
        } else { $out.Message = (Tx 'Unknown format'); return $out }
        $nm = ([string]$meta.name -replace '[\x00-\x1F\x7F]', '').Trim(); if (-not $nm) { $nm = (Tx 'Crosshair') }; if ($nm.Length -gt 40) { $nm = $nm.Substring(0, 40) }
        $out.Ok = $true; $out.Name = $nm; $out.Cross = $c
        $out.Message = if ($n -gt 0) { Txn $n 'Crosshair imported ({0} picture)' 'Crosshair imported ({0} pictures)' } else { Tx 'Crosshair imported' }
    } catch { $out.Message = Tx 'Import failed: {0}' $_.Exception.Message }
    finally {
        if ($zip) { $zip.Dispose() }
        # a refused zip leaves nothing behind; an accepted one keeps only the pictures it really uses
        $keep = @(); if ($out.Ok) { $keep = @(@($out.Cross.layers | Where-Object { $_.type -eq 'image' } | ForEach-Object { $_.path }) + $out.Cross.image.path) }
        foreach ($f in $script:CrossZipExtracted) { if ($keep -notcontains $f) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue } }
    }
    return $out
}

# When the in-game crosshair is drawn: the "Show crosshair" switch is on. With "Only while playing" (setting
# crossOnlyPlaying, off by default) it waits for Tryhard mode or Fortnite; without it the crosshair stays on all the
# time, desktop included. "Preview on screen" shows it a few seconds even with the switch off.
# Reason: off | preview | always | tryhard | fortnite | waiting.
function Get-CrossVisibility([bool]$SwitchOn, [bool]$Tryhard, [bool]$Fortnite, [bool]$Preview, [bool]$Feature = $true, [bool]$OnlyPlaying = $true) {
    if (-not $Feature) { return [pscustomobject]@{ Show = $false; Reason = 'off' } }
    if ($Preview) { return [pscustomobject]@{ Show = $true; Reason = 'preview' } }
    if (-not $SwitchOn) { return [pscustomobject]@{ Show = $false; Reason = 'off' } }
    if (-not $OnlyPlaying) { return [pscustomobject]@{ Show = $true; Reason = 'always' } }
    if ($Fortnite) { return [pscustomobject]@{ Show = $true; Reason = 'fortnite' } }
    if ($Tryhard) { return [pscustomobject]@{ Show = $true; Reason = 'tryhard' } }
    return [pscustomobject]@{ Show = $false; Reason = 'waiting' }
}
# "My crosshairs": the player's own saved crosshairs (settings.crossLibrary, independent from the Tryhard presets).
# Each item is { name, json } where json is a crosshair (New-CrossConfig) as compact JSON. Reading is tolerant:
# bad items are skipped, names cleaned, at most $script:CrossLibraryMax items.
$script:CrossLibraryMax = 24
function ConvertTo-CrossLibraryName([string]$Name) {
    $n = (($Name -replace '[\x00-\x1F\x7F]', ' ') -replace '\s+', ' ').Trim()
    if ($n.Length -gt 24) { $n = $n.Substring(0, 24).Trim() }
    if (-not $n) { $n = (Tx 'My crosshair') }
    return $n
}
function ConvertTo-CrossLibrary($Raw) {
    $out = New-Object Collections.ArrayList
    foreach ($it in @($Raw)) {
        if ($null -eq $it -or $it -is [string] -or $it -is [ValueType]) { continue }
        $j = try { [string]$it.json } catch { '' }
        if (-not $j -or $j.Length -gt 65536) { continue }
        try { $o = ConvertFrom-Json $j } catch { continue }
        if ($null -eq $o) { continue }
        $c = New-CrossConfig $o
        $n = try { [string]$it.name } catch { '' }
        [void]$out.Add([pscustomobject]@{ name = (ConvertTo-CrossLibraryName $n); json = (ConvertTo-Json $c -Depth 10 -Compress) })
        if ($out.Count -ge $script:CrossLibraryMax) { break }
    }
    return $out.ToArray()
}
function Add-CrossLibraryItem($Library, [string]$Name, $Cross) {
    $l = @(ConvertTo-CrossLibrary $Library)
    if ($l.Count -ge $script:CrossLibraryMax) { return }
    $c = New-CrossConfig $Cross
    return (@($l) + @([pscustomobject]@{ name = (ConvertTo-CrossLibraryName $Name); json = (ConvertTo-Json $c -Depth 10 -Compress) }))
}
function Get-CrossLibraryName($Library) {
    $names = @(@(ConvertTo-CrossLibrary $Library) | ForEach-Object { $_.name })
    $i = $names.Count + 1
    while ($names -contains (Tx 'My crosshair {0}' $i)) { $i++ }
    return (Tx 'My crosshair {0}' $i)
}

# ---------- Follow Fortnite settings (automatic) ----------
# What Fortnite's values mean (Epic documents none of them; found from the real file, the in-game menu and guides, see
# docs\BACKLOG.md "Fortnite Tweak Zone"):
#   GamepadLookStickDeadZone 0..1  stick travel ignored by the camera. The Tweak Zone uses exactly these small moves.
#   TweakZoneOverlap 0..1          how far the tweak zone reaches PAST the dead zone (the reticle keeps floating while the
#                                  camera already starts to turn) -> tweak zone = dead zone + overlap.
#   TweakZoneScale (about 1..5)    the in-menu tweak "sensitivity": how far the reticle floats at the zone edge. Not in px:
#                                  FastConfig turns it into a share of the game height (CrossScalePct per unit, below).
#   CombatTweakZone EActiveCombatMode::All | Aiming | None   when it applies (always / while aiming = LT / off).
#   BuildingTweakZone (Edit ...)   build / edit modes only: FastConfig cannot know the game mode, so not used.
#   Look speeds / multipliers      turn the camera only: they do not change where the reticle floats, so not used.
# 0.30 % of the game height per scale unit: Fortnite's 2.4 -> 0.72 % = 8 px at 1080 p (the old default).
$script:CrossScalePct = 30
$script:CrossDefaultScale = 2.4

# The stick values the overlay uses (pure). $Cross = the crosshair config, $R = Read-FortnitePadValues result (or $null),
# $Follow = 'Follow Fortnite settings' is on (and Fortnite is a picked game), $Override = typed values win.
# Returns { Auto (Fortnite values in use), Available, Pad, Zone, Inner, Aim, MaxPct, Scale100, Summary }.
# $Cal = an accepted "Calibrate from Fortnite" measure { w, h, maxPct, zone, inner, exp100, smooth } (wins over the file).
function Get-CrossPadEffective($Cross, $R, [bool]$Follow, [bool]$Override, [string]$ReadAt = '', $Size = $null, $Cal = $null) {
    $c = New-CrossConfig $Cross
    $ok = $null -ne $R -and $R.Ok -and $null -ne $R.LookDeadZone
    $scale = if ($ok -and $null -ne $R.TweakScale -and $R.TweakScale -gt 0) { [double]$R.TweakScale } else { $null }
    $cal = if ($Cal -and [int](Get-CrossProp $Cal 'maxPct' 0) -gt 0) { $Cal } else { $null }
    $out = [pscustomobject]@{ Auto = $false; Available = [bool]($Follow -and ($ok -or $cal)); Pad = [bool]$c.pad; Zone = $c.padZone; Inner = $c.padInner; Aim = $c.padAim
        MaxPct = $c.padMaxPct; Scale100 = $(if ($scale) { [int][Math]::Round($scale * 100) } else { 0 }); Exp100 = 0; Smooth = -1; Calibrated = $false; Summary = '' }
    if (-not $Follow) { return $out }
    if (-not $ok -and -not $cal) { $out.Summary = (Tx 'Fortnite settings not found: your own values are used.'); return $out }
    if (-not $ok) {   # calibrated on screen, no file: the measure alone
        $out.Summary = Tx 'Calibrated on screen ({0}x{1}). Fortnite settings not found.' ([int](Get-CrossProp $cal 'w' 0)) ([int](Get-CrossProp $cal 'h' 0))
        if ($Override) { $out.Summary += ' ' + (Tx 'Override is on: your own values are used.'); return $out }
        Set-CrossCalValues $out $cal $c; return $out
    }
    $fp = Get-CrossPadFromFortnite $R
    # max offset: a calibration (Match on screen) scaled with Fortnite's tweak scale, else derived from that scale
    $sc = if ($scale) { $scale } else { $script:CrossDefaultScale }
    if ($c.padCalScale -gt 0 -and $c.padMaxPct -gt 0) { $pct = [int][Math]::Round($c.padMaxPct * ($sc * 100) / $c.padCalScale) }
    elseif ($c.padSource -eq 2 -and $c.padMaxPct -gt 0) { $pct = $c.padMaxPct }
    else { $pct = [int][Math]::Round($sc * $script:CrossScalePct) }
    $pct = [Math]::Max(0, [Math]::Min(2000, $pct))
    $when = if ($fp.Off) { 'off in Fortnite' } elseif ($fp.Aim -eq 1) { 'while aiming (LT)' } else { 'always' }   # i18n: keys
    $ov = if ($null -ne $R.TweakOverlap) { " ($($R.LookDeadZone) + $($R.TweakOverlap) overlap)" } else { '' }   # i18n-ok
    $sz = if ($Size) { ", game $($Size.W)x$($Size.H)" } else { '' }   # i18n-ok
    $ci = [Globalization.CultureInfo]::InvariantCulture
    $lines = @("Look dead zone $($R.LookDeadZone) %. Tweak zone $($fp.Zone) %$ov, $when.",   # i18n-ok
        "Max offset $(($pct / 100.0).ToString('0.00', $ci)) % of the game height$(if ($scale) { ' (scale ' + $scale.ToString('0.##', $ci) + ')' })$sz.")   # i18n-ok
    if ($ReadAt) { $lines += "Read $ReadAt." }   # i18n-ok
    if ($Override) { $lines += 'Override is on: your own values are used.' }   # i18n-ok
    if ($cal) { $lines += "Calibrated on screen ($([int](Get-CrossProp $cal 'w' 0))x$([int](Get-CrossProp $cal 'h' 0))): the measure is used." }   # i18n-ok
    $out.Summary = $lines -join ' '
    if ($Override) { return $out }
    $out.Auto = $true; $out.Pad = [bool]($c.pad -and -not $fp.Off); $out.Zone = $fp.Zone; $out.Aim = $fp.Aim; $out.MaxPct = $pct
    $out.Inner = [Math]::Min($c.padInner, [Math]::Max(0, $fp.Zone - 2))
    if ($cal) { Set-CrossCalValues $out $cal $c }
    return $out
}
# Puts a calibration's measured values into an effective result (max offset share, zone, drift, curve, smoothing).
function Set-CrossCalValues($Out, $Cal, $C) {
    $Out.Auto = $true; $Out.Calibrated = $true
    $Out.MaxPct = [Math]::Max(1, [Math]::Min(2000, [int](Get-CrossProp $Cal 'maxPct' 72)))
    $z = [int](Get-CrossProp $Cal 'zone' -1); if ($z -ge 5 -and $z -le 100) { $Out.Zone = $z }
    $i = [int](Get-CrossProp $Cal 'inner' -1); if ($i -ge 0) { $Out.Inner = [Math]::Min($i, [Math]::Max(0, $Out.Zone - 2)) } else { $Out.Inner = [Math]::Min($C.padInner, [Math]::Max(0, $Out.Zone - 2)) }
    $e = [int](Get-CrossProp $Cal 'exp100' 0); if ($e -ge 30 -and $e -le 400) { $Out.Exp100 = $e }
    $s = [int](Get-CrossProp $Cal 'smooth' -1); if ($s -ge 0 -and $s -le 100) { $Out.Smooth = $s }
}
# The calibration for a game size: the one measured at that size, else the latest one (a share of the height scales).
function Get-CrossCalFor($List, [int]$W, [int]$H) {
    $all = @($List | Where-Object { $_ -and [int](Get-CrossProp $_ 'maxPct' 0) -gt 0 })
    if ($all.Count -eq 0) { return $null }
    $same = @($all | Where-Object { [int](Get-CrossProp $_ 'w' 0) -eq $W -and [int](Get-CrossProp $_ 'h' 0) -eq $H })
    if ($same.Count) { return $same[-1] }
    return @($all | Sort-Object { [string](Get-CrossProp $_ 'at' '') })[-1]
}
# Adds / replaces the calibration of one game size (8 sizes kept at most).
function Add-CrossCal($List, $Cal) {
    $w = [int](Get-CrossProp $Cal 'w' 0); $h = [int](Get-CrossProp $Cal 'h' 0)
    $keep = @($List | Where-Object { $_ -and -not ([int](Get-CrossProp $_ 'w' 0) -eq $w -and [int](Get-CrossProp $_ 'h' 0) -eq $h) })
    return , @(@($keep | Select-Object -Last 7) + @($Cal))
}

# ---------- Pictures inside a backup (.fcbackup) ----------
# Export: every picture used by My crosshairs is put in the backup as base64 (each at most 4 MB, 16 MB in all) and its
# path replaced by a token "img:<n>". Import: each picture is decoded and checked in memory first; nothing is written
# until the whole backup is accepted, then the files go to <data>\crosshairs\bk-<sha>.<ext> (same picture = same file).
$script:CrossBackupMaxTotal = 16MB
function Get-CrossLibraryImagePaths($Items) {
    $paths = New-Object Collections.ArrayList
    foreach ($it in @($Items)) {
        try { $c = New-CrossConfig (ConvertFrom-Json ([string]$it.json)) } catch { continue }
        foreach ($p in @(@($c.layers | Where-Object { $_.type -eq 'image' } | ForEach-Object { $_.path }) + $c.image.path)) {
            if ($p -and -not $paths.Contains($p)) { [void]$paths.Add($p) }
        }
    }
    return , $paths.ToArray()
}
# Returns { Items (library with tokens), Images ([{id, data}]) }. Pictures that are missing or too big lose their layer path.
function Export-CrossBackupImages($Items) {
    $images = New-Object Collections.ArrayList; $map = @{}; $total = 0
    foreach ($p in (Get-CrossLibraryImagePaths $Items)) {
        $b = Read-CrossFileBytes $p $script:CrossImageMaxBytes
        if (-not (Test-CrossImageBytes $b) -or $total + $b.Length -gt $script:CrossBackupMaxTotal) { continue }
        $total += $b.Length
        $id = 'img:' + ($images.Count + 1)
        $map[$p] = $id
        [void]$images.Add([pscustomobject][ordered]@{ id = $id; data = [Convert]::ToBase64String($b) })
    }
    $out = @(foreach ($it in @($Items)) {
        $c = try { New-CrossConfig (ConvertFrom-Json ([string]$it.json)) } catch { $null }
        if ($null -eq $c) { continue }
        foreach ($l in @($c.layers)) { if ($l.type -eq 'image') { $l.path = if ($map.ContainsKey($l.path)) { $map[$l.path] } else { '' } } }
        $c.image.path = if ($c.image.path -and $map.ContainsKey($c.image.path)) { $map[$c.image.path] } else { '' }
        [pscustomobject]@{ name = $it.name; json = (ConvertTo-Json $c -Depth 10 -Compress) }
    })
    return [pscustomobject]@{ Items = @($out); Images = @($images) }
}
# Strict read of a backup's crosshair pictures: returns { Ok, Message, Items (paths rewritten to the final files), Files ([{Path, Bytes}]) }.
# Writes nothing (Save-CrossBackupImages does, once the whole backup is accepted).
function Read-CrossBackupImages($Items, $Images) {
    $out = [pscustomobject]@{ Ok = $false; Message = ''; Items = @(); Files = @() }
    $dir = Join-Path $script:App.DataDir 'crosshairs'
    $map = @{}; $files = New-Object Collections.ArrayList; $total = 0
    $list = @($Images)
    if ($list.Count -gt 64) { $out.Message = (Tx 'Too many crosshair pictures'); return $out }
    foreach ($im in $list) {
        if ($null -eq $im -or $im -is [string]) { continue }
        $id = [string]$im.id; $data = [string]$im.data
        if ($id -cnotmatch '^img:\d{1,2}$' -or $map.ContainsKey($id)) { $out.Message = (Tx 'Invalid crosshair picture'); return $out }
        if ($data.Length -gt [Math]::Ceiling($script:CrossImageMaxBytes / 3) * 4 -or $data -notmatch '^[A-Za-z0-9+/]+={0,2}$') { $out.Message = (Tx 'Invalid crosshair picture'); return $out }
        try { $b = [Convert]::FromBase64String($data) } catch { $out.Message = (Tx 'Invalid crosshair picture'); return $out }
        if (-not (Test-CrossImageBytes $b)) { $out.Message = (Tx 'Invalid crosshair picture'); return $out }
        $total += $b.Length
        if ($total -gt $script:CrossBackupMaxTotal) { $out.Message = (Tx 'Crosshair pictures too large'); return $out }
        $sha = [Security.Cryptography.SHA256]::Create()
        $h = -join ($sha.ComputeHash($b)[0..7] | ForEach-Object { $_.ToString('x2') }); $sha.Dispose()
        $path = Join-Path $dir ('bk-' + $h + (Get-CrossImageKind $b))
        $map[$id] = $path
        [void]$files.Add([pscustomobject]@{ Path = $path; Bytes = $b })
    }
    $fix = { param($v) $s = [string]$v; if ($s -cmatch '^img:\d{1,2}$') { if ($map.ContainsKey($s)) { $map[$s] } else { '' } } else { $s } }
    $res = @(foreach ($it in @($Items)) {
        if ($null -eq $it -or $it -is [string]) { continue }
        try { $o = ConvertFrom-Json ([string]$it.json) } catch { continue }
        if ($null -eq $o) { continue }
        foreach ($l in @(Get-CrossProp $o 'layers' @())) { if ($null -ne $l -and $l -isnot [string] -and (Test-CrossProp $l 'path')) { $l.path = & $fix $l.path } }
        $im = Get-CrossProp $o 'image'; if ($null -ne $im -and $im -isnot [string] -and (Test-CrossProp $im 'path')) { $im.path = & $fix $im.path }
        [pscustomobject]@{ name = $it.name; json = (ConvertTo-Json $o -Depth 10 -Compress) }
    })
    $out.Ok = $true; $out.Items = @($res); $out.Files = @($files)
    return $out
}
function Save-CrossBackupImages($Files) {
    foreach ($f in @($Files)) {
        if ($null -eq $f -or -not $f.Path) { continue }
        if (Test-Path -LiteralPath $f.Path) { continue }   # same content hash: already there
        $null = Get-CrossImageDir
        [IO.File]::WriteAllBytes($f.Path, $f.Bytes)
    }
}