# Sharing (Wave D): a short CODE for small things and a .fcshare FILE for things with pictures.
# Needs Profile.ps1 (ConvertTo-Profile, New-CrossConfig), Overlays.ps1 (New-CustomOverlay), Decor.ps1, CrossLib.ps1.
#
# CODE   : FCS1<kind>.<payload>.<checksum>     kind P preset | X crosshair | O input overlay
#          payload  = base64url of the raw-deflate compressed UTF-8 JSON { v = 1; k = kind; d = data }
#          checksum = first 8 hex characters (upper case) of the SHA-256 of the payload text
#          Import: size caps (text 80000 chars, unpacked 256 KB), checksum, then every field rebuilt by the model functions.
#          Nothing in a code is ever executed; only known fields are read and each one is clamped.
# FILE   : .fcshare = a zip holding manifest.json and images/imgN.<ext>.
#          manifest = { format = 'FCSHARE-1'; items = [ { type; name; data; images = [ { ref; entry } ] } ] }
#          Import never extracts to disk: it reads only 'manifest.json' and entries named exactly images/img<N>.<ext>, each through
#          a bounded read. An archive with a path trick ('..', ':', a back slash, a leading slash) is refused as a whole.
# NEVER inside: Epic accounts / tokens, keys, lyrics cache, secrets, local file paths, the monitor name. Data comes from white lists.

Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem, System.Drawing

$script:ShareCodeMaxChars = 80000
$script:ShareJsonMax = 262144
$script:ShareFileMax = 24MB
$script:ShareManifestMax = 262144
$script:ShareImageMax = 8MB
$script:ShareImagesMax = 12
$script:ShareEntriesMax = 40
$script:ShareItemsMax = 12
$script:ShareTotalMax = 40MB
$script:ShareTypes = @('preset', 'crosshair', 'overlay', 'decor')
$script:ShareImagePattern = '\Aimages/img\d{1,2}\.(png|jpg|jpeg|gif|webp|bmp)\z'
$script:ShareKinds = @{ P = 'preset'; X = 'crosshair'; O = 'overlay' }

# ---------- small helpers ----------
function ConvertTo-ShareB64Url([byte[]]$Bytes) { [Convert]::ToBase64String($Bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_') }
function ConvertFrom-ShareB64Url([string]$Text) {
    if ($Text -notmatch '\A[A-Za-z0-9_-]+\z') { return $null }
    $s = $Text.Replace('-', '+').Replace('_', '/')
    switch ($s.Length % 4) { 2 { $s += '==' } 3 { $s += '=' } 1 { return $null } }
    try { return , [Convert]::FromBase64String($s) } catch { return $null }
}
function Compress-ShareBytes([byte[]]$Bytes) {
    $ms = New-Object IO.MemoryStream
    $ds = New-Object IO.Compression.DeflateStream($ms, [IO.Compression.CompressionLevel]::Optimal, $true)
    $ds.Write($Bytes, 0, $Bytes.Length); $ds.Dispose()
    return , $ms.ToArray()
}
# $null when the data is not valid deflate or would unpack to more than $Max bytes (a "zip bomb" never gets that far).
function Expand-ShareBytes([byte[]]$Bytes, [int]$Max) {
    try {
        $in = New-Object IO.MemoryStream (, $Bytes)
        $ds = New-Object IO.Compression.DeflateStream($in, [IO.Compression.CompressionMode]::Decompress)
        $out = New-Object IO.MemoryStream; $buf = New-Object byte[] 8192
        while ($true) {
            $n = $ds.Read($buf, 0, $buf.Length)
            if ($n -le 0) { break }
            $out.Write($buf, 0, $n)
            if ($out.Length -gt $Max) { return $null }
        }
        return , $out.ToArray()
    } catch { return $null }
}
function Get-ShareChecksum([string]$Payload) {
    $sha = [Security.Cryptography.SHA256]::Create()
    $h = $sha.ComputeHash([Text.Encoding]::ASCII.GetBytes($Payload))
    return (-join ($h[0..3] | ForEach-Object { $_.ToString('X2') }))
}
function ConvertTo-ShareName($Value, [string]$Default) {
    $n = (([string]$Value -replace '[\x00-\x1F\x7F-\x9F]', ' ') -replace '\s+', ' ').Trim()
    if ($n.Length -gt 40) { $n = $n.Substring(0, 40).Trim() }
    if (-not $n) { $n = $Default }
    return $n
}
function Copy-ShareObject($O) { ConvertFrom-Json (ConvertTo-Json -InputObject $O -Depth 10 -Compress) }

# ---------- data builders (white lists) ----------
# Preset: every field of the profile except the monitor (this PC) and anything with a path. The crosshair keeps its drawing only.
function Get-ShareProfileData($Profile) {
    $p = ConvertTo-Profile $Profile
    if (-not $p) { return $null }
    $o = [ordered]@{}
    foreach ($n in 'name', 'res', 'bri', 'con', 'gam', 'vib', 'gq', 'g3d', 'gfps', 'gvs', 'rend', 'mblur', 'mStretch', 'mColors', 'mGfx', 'mCross', 'mOver', 'stretchMode', 'hz', 'gView', 'gShadow', 'gAA', 'gTex', 'gFx', 'gPost', 'gFoliage', 'wmode', 'gfxParts', 'colParts') { $o[$n] = $p.$n }
    $o['cross'] = Get-ShareCrossData $p.cross
    if ($p.over) { $o['over'] = $p.over }
    return [pscustomobject]$o
}
# Crosshair: mode + drawing + reaction. Pictures never travel inside a code (no local paths).
function Get-ShareCrossData($Cross, [switch]$KeepPictures) {
    $c = New-CrossConfig $Cross
    $o = [ordered]@{ mode = $c.mode }
    if ($c.mode -eq 'classic') { $o.classic = $c.classic }
    elseif ($c.mode -eq 'image' -and $KeepPictures) { $o.image = $c.image }
    else { $o.mode = 'draw'; $o.layers = @($c.layers | Where-Object { $_.type -ne 'image' }) }
    if ($KeepPictures -and $c.mode -eq 'draw') { $o.layers = @($c.layers) }
    if ($c.react.kind -ne 'none') { $o.react = $c.react }
    return [pscustomobject]$o
}
function Get-ShareOverlayData($Item) {
    $x = New-CustomOverlay $Item 'c1'
    $o = Copy-ShareObject $x
    foreach ($n in 'id', 'on') { $o.PSObject.Properties.Remove($n) }
    return $o
}

# ---------- the code ----------
function New-ShareCode([string]$Kind, $Data) {
    if (-not $script:ShareKinds.ContainsKey($Kind)) { return $null }
    $json = ConvertTo-Json -InputObject ([pscustomobject]@{ v = 1; k = $Kind; d = $Data }) -Depth 10 -Compress
    $payload = ConvertTo-ShareB64Url (Compress-ShareBytes ([Text.Encoding]::UTF8.GetBytes($json)))
    return "FCS1$Kind.$payload.$(Get-ShareChecksum $payload)"   # i18n-ok
}
function New-ShareProfileCode($Profile) { New-ShareCode 'P' (Get-ShareProfileData $Profile) }
function New-ShareCrossCode($Cross) { New-ShareCode 'X' (Get-ShareCrossData $Cross) }
function New-ShareOverlayCode($Item) { New-ShareCode 'O' (Get-ShareOverlayData $Item) }

# Reads a code: { Ok; Message; Kind ('preset' | 'crosshair' | 'overlay'); Data (raw, still unchecked) }.
function Read-ShareCode([string]$Text) {
    $r = [pscustomobject]@{ Ok = $false; Message = (Tx 'This is not a share code'); Kind = ''; Data = $null }
    try {
        if ($null -eq $Text -or $Text.Length -gt $script:ShareCodeMaxChars + 4000) { $r.Message = (Tx 'This code is too long'); return $r }
        $t = ($Text -replace '\s', '')
        if ($t.Length -gt $script:ShareCodeMaxChars) { $r.Message = (Tx 'This code is too long'); return $r }
        if ($t -notmatch '\AFCS1([PXO])\.([A-Za-z0-9_-]{8,80000})\.([0-9A-F]{8})\z') { return $r }
        $kind = $Matches[1]; $payload = $Matches[2]; $sum = $Matches[3]
        if ((Get-ShareChecksum $payload) -ne $sum) { $r.Message = (Tx 'The code is damaged (checksum). Copy it again'); return $r }
        $raw = ConvertFrom-ShareB64Url $payload
        if (-not $raw) { return $r }
        $bytes = Expand-ShareBytes $raw $script:ShareJsonMax
        if (-not $bytes) { $r.Message = (Tx 'The code cannot be read'); return $r }
        $o = [Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json
        if ($null -eq $o -or $o.v -ne 1 -or [string]$o.k -cne $kind -or $null -eq $o.d -or $o.d -is [string] -or $o.d -is [ValueType]) { $r.Message = (Tx 'This code is from a newer version or not valid'); return $r }
        $r.Ok = $true; $r.Message = ''; $r.Kind = $script:ShareKinds[$kind]; $r.Data = $o.d
    } catch { $r.Message = (Tx 'The code cannot be read') }
    return $r
}

# ---------- applying clean data ----------
# Raw data -> a clean profile (or $null).
function ConvertFrom-ShareProfile($Data) {
    if ($null -eq $Data -or $Data -is [string] -or $Data -is [ValueType]) { return $null }
    $o = $Data.PSObject.Copy()
    if ($o.PSObject.Properties['mon']) { $o.PSObject.Properties.Remove('mon') }   # never a monitor of another PC
    if ($o.PSObject.Properties['monName']) { $o.PSObject.Properties.Remove('monName') }
    $cross = $o.cross
    if ($null -ne $cross -and $cross -isnot [string] -and $cross -isnot [ValueType]) { $o.cross = (ConvertFrom-ShareCross $cross) }
    try { return (ConvertTo-Profile $o) } catch { return $null }
}
# Raw data -> a clean crosshair config. Picture layers are dropped here (pictures only come through a file, see below).
function ConvertFrom-ShareCross($Data) {
    if ($null -eq $Data -or $Data -is [string] -or $Data -is [ValueType]) { return $null }
    $mode = [string](Get-CrossProp $Data 'mode' '')
    if (@('draw', 'classic') -notcontains $mode) { $mode = 'draw' }
    $c = New-CrossConfig ([pscustomobject]@{ mode = $mode; layers = @(Get-CrossProp $Data 'layers' @()); classic = (Get-CrossProp $Data 'classic'); react = (Get-CrossProp $Data 'react') })
    $c.layers = @($c.layers | Where-Object { $_.type -ne 'image' })
    if ($c.mode -eq 'draw' -and @($c.layers).Count -eq 0) { return $null }
    return $c
}
function ConvertFrom-ShareOverlay($Data) {
    if ($null -eq $Data -or $Data -is [string] -or $Data -is [ValueType]) { return $null }
    $it = New-CustomOverlay $Data 'c1' (Tx 'Shared overlay')
    $it.on = $false
    if (-not (Test-CustomFree $it) -and @($it.keys).Count -eq 0) { return $null }
    if ((Test-CustomFree $it) -and @($it.free).Count -eq 0) { return $null }
    return $it
}
# One summary line for a clean thing (the import preview).
function Get-ShareItemSummary([string]$Type, $Clean) {
    switch ($Type) {
        'preset'    { return (Tx 'preset') }
        'crosshair' { $n = @($Clean.layers).Count; if ($Clean.mode -eq 'draw') { return (Txn $n 'crosshair ({0} layer)' 'crosshair ({0} layers)') } else { return (Tx 'crosshair') } }
        'overlay'   { $n = if (Test-CustomFree $Clean) { @($Clean.free).Count } else { @($Clean.keys).Count }; return (Txn $n 'input overlay ({0} key)' 'input overlay ({0} keys)') }
    }
    return $Type
}
# 'This contains: 1 crosshair (3 layers), 1 input overlay (12 keys)' from a list of type strings.
function Get-ShareContains($Parts) {
    $p = @($Parts | Where-Object { $_ })
    if (-not $p.Count) { return (Tx 'Nothing usable.') }
    return (Tx 'This contains: {0}.' ($p -join ', '))
}

# ---------- the .fcshare file ----------
# Item builders. Pictures: { Ref; Bytes; Ext } (Ref 'layer:<n>' | 'image' | 'file'); the data holds no path at all.
function New-ShareCrossItem($Cross, [string]$Name = 'Crosshair') {   # i18n-ok (default item name, stored in the file)
    $c = New-CrossConfig $Cross
    $data = Copy-ShareObject ([pscustomobject][ordered]@{ mode = $c.mode; layers = @($c.layers); classic = $c.classic; image = $c.image; react = $c.react })
    $pics = New-Object Collections.Generic.List[object]
    $keepLayers = New-Object Collections.Generic.List[object]
    for ($i = 0; $i -lt @($data.layers).Count; $i++) {
        $l = @($data.layers)[$i]
        if ($l.type -eq 'image') {
            $path = [string]@($c.layers)[$i].path
            $b = if ($path) { Read-CrossFileBytes $path $script:CrossImageMaxBytes } else { $null }
            if ($b -and (Test-CrossImageBytes $b)) { $l.path = ''; $pics.Add(@{ Ref = "layer:$($keepLayers.Count)"; Bytes = $b; Ext = (Get-CrossImageKind $b) }) } else { continue }
        }
        $keepLayers.Add($l)
    }
    $data.layers = $keepLayers.ToArray()
    if ($c.mode -eq 'image' -and $c.image.path) {
        $b = Read-CrossFileBytes $c.image.path $script:CrossImageMaxBytes
        if ($b -and (Test-CrossImageBytes $b)) { $pics.Add(@{ Ref = 'image'; Bytes = $b; Ext = (Get-CrossImageKind $b) }) }
    }
    $data.image.path = ''
    @{ Type = 'crosshair'; Name = (ConvertTo-ShareName $Name 'Crosshair'); Data = $data; Pictures = $pics.ToArray() }   # i18n-ok
}
function New-ShareOverlayItem($Item) { @{ Type = 'overlay'; Name = (ConvertTo-ShareName $Item.name 'Overlay'); Data = (Get-ShareOverlayData $Item); Pictures = @() } }   # i18n-ok
function New-ShareProfileItem($Profile) { $d = Get-ShareProfileData $Profile; @{ Type = 'preset'; Name = (ConvertTo-ShareName $d.name 'Preset'); Data = $d; Pictures = @() } }   # i18n-ok
function New-ShareDecorItem($Item) {
    $it = New-DecorItem $Item ([string]$Item.id)
    if (-not $it) { return $null }
    $data = Copy-ShareObject $it
    foreach ($n in 'id') { $data.PSObject.Properties.Remove($n) }
    $pics = @()
    if ($it.kind -eq 'image') {
        $p = Get-DecorFilePath $it.file
        $b = if ($p -and (Test-Path -LiteralPath $p)) { Read-CrossFileBytes $p $script:DecorMaxBytes } else { $null }
        if (-not $b) { return $null }
        $fmt = Get-DecorImageFormat $b
        if (-not $fmt) { return $null }
        $pics = @(@{ Ref = 'file'; Bytes = $b; Ext = ".$fmt" })
    }
    $data.file = ''
    @{ Type = 'decor'; Name = (ConvertTo-ShareName $it.name 'Decor'); Data = $data; Pictures = $pics }   # i18n-ok
}

# Writes the file. $Items = builder results. Returns $null on success, otherwise a short error.
function Export-ShareFile([string]$Path, $Items) {
    $fs = $null; $zip = $null
    try {
        $list = @($Items | Where-Object { $_ })
        if (-not $list.Count) { return (Tx 'Nothing to export') }
        if ($list.Count -gt $script:ShareItemsMax) { return (Tx 'At most {0} things in one file' $script:ShareItemsMax) }
        $n = 0; $total = 0
        $man = New-Object Collections.Generic.List[object]; $blobs = New-Object Collections.Generic.List[object]
        foreach ($it in $list) {
            $imgs = New-Object Collections.Generic.List[object]
            foreach ($p in @($it.Pictures)) {
                $ext = ([string]$p.Ext).ToLowerInvariant()
                if ($ext -eq '.jpeg') { $ext = '.jpg' }
                if (@('.png', '.jpg', '.gif', '.webp', '.bmp') -notcontains $ext -or $p.Bytes.Length -gt $script:ShareImageMax) { continue }
                if ($n -ge $script:ShareImagesMax) { return (Tx 'At most {0} pictures in one file' $script:ShareImagesMax) }
                $n++; $total += $p.Bytes.Length
                if ($total -gt $script:ShareTotalMax) { return (Tx 'The pictures are too big for one file') }
                $entry = "images/img$n$ext"
                $imgs.Add([pscustomobject]@{ ref = [string]$p.Ref; entry = $entry }); $blobs.Add(@{ Entry = $entry; Bytes = $p.Bytes })
            }
            $man.Add([pscustomobject][ordered]@{ type = [string]$it.Type; name = [string]$it.Name; data = $it.Data; images = $imgs.ToArray() })
        }
        $manifest = [pscustomobject][ordered]@{ format = 'FCSHARE-1'; app = 'FastConfig'; created = (Get-Date -Format 'yyyy-MM-dd'); items = $man.ToArray() }
        $json = ConvertTo-Json -InputObject $manifest -Depth 12
        $jb = (New-Object Text.UTF8Encoding $false).GetBytes($json)
        if ($jb.Length -gt $script:ShareManifestMax) { return (Tx 'Too much data for one file') }
        if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Force }
        $fs = [IO.File]::Open($Path, [IO.FileMode]::Create, [IO.FileAccess]::Write)
        $zip = New-Object IO.Compression.ZipArchive($fs, [IO.Compression.ZipArchiveMode]::Create)
        $e = $zip.CreateEntry('manifest.json'); $s = $e.Open(); $s.Write($jb, 0, $jb.Length); $s.Dispose()
        foreach ($b in $blobs) { $e = $zip.CreateEntry($b.Entry, [IO.Compression.CompressionLevel]::NoCompression); $s = $e.Open(); $s.Write($b.Bytes, 0, $b.Bytes.Length); $s.Dispose() }
        $zip.Dispose(); $zip = $null; $fs.Dispose(); $fs = $null
        return $null
    } catch {
        try { if ($zip) { $zip.Dispose() }; if ($fs) { $fs.Dispose() }; if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Force } } catch { }
        return (Tx 'Export failed: {0}' $_.Exception.Message)
    }
}

# A bounded read of one zip entry ($null when it holds more than $Max bytes whatever the header says).
function Read-ShareEntry($Entry, [int]$Max) {
    $s = $Entry.Open()
    try {
        $ms = New-Object IO.MemoryStream; $buf = New-Object byte[] 16384
        while ($true) {
            $n = $s.Read($buf, 0, $buf.Length)
            if ($n -le 0) { break }
            $ms.Write($buf, 0, $n)
            if ($ms.Length -gt $Max) { return $null }
        }
        return , $ms.ToArray()
    } finally { $s.Dispose() }
}
function Test-ShareEntryName([string]$Name) { -not ($Name -match '\.\.' -or $Name -match '\A[\\/]' -or $Name -match ':' -or $Name -match '\\' -or $Name -match '[\x00-\x1F]') }

# Reads a file WITHOUT writing anything: { Ok; Message; Items = [ { Type; Name; Data; Images = @{ ref = bytes } } ]; Contains }.
function Read-ShareFile([string]$Path) {
    $out = [pscustomobject]@{ Ok = $false; Message = ''; Items = @(); Contains = '' }
    $zip = $null
    try {
        if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { $out.Message = (Tx 'File not found'); return $out }
        if ((Get-Item -LiteralPath $Path).Length -gt $script:ShareFileMax) { $out.Message = (Tx 'This file is too big'); return $out }
        $zip = [IO.Compression.ZipFile]::OpenRead($Path)
        $entries = @($zip.Entries)
        if ($entries.Count -gt $script:ShareEntriesMax) { $out.Message = (Tx 'This file has too many parts'); return $out }
        $declared = 0
        foreach ($e in $entries) {
            if (-not (Test-ShareEntryName $e.FullName)) { $out.Message = (Tx 'This file is not safe to open'); return $out }
            $declared += $e.Length
        }
        if ($declared -gt $script:ShareTotalMax) { $out.Message = (Tx 'This file unpacks to too much data'); return $out }
        $me = @($entries | Where-Object { $_.FullName -ceq 'manifest.json' })
        if ($me.Count -ne 1) { $out.Message = (Tx 'This is not a FastConfig share file'); return $out }
        $mb = Read-ShareEntry $me[0] $script:ShareManifestMax
        if (-not $mb) { $out.Message = (Tx 'This file is not valid'); return $out }
        $man = [Text.Encoding]::UTF8.GetString($mb) | ConvertFrom-Json
        if ($null -eq $man -or [string]$man.format -cne 'FCSHARE-1') { $out.Message = (Tx 'This is not a FastConfig share file (or it is from a newer version)'); return $out }
        $items = New-Object Collections.Generic.List[object]; $parts = New-Object Collections.Generic.List[string]
        $total = 0; $count = 0
        foreach ($mi in @($man.items | Select-Object -First $script:ShareItemsMax)) {
            if ($null -eq $mi -or $mi -is [string] -or $mi -is [ValueType]) { continue }
            $type = [string]$mi.type
            if ($script:ShareTypes -notcontains $type -or $null -eq $mi.data -or $mi.data -is [string] -or $mi.data -is [ValueType]) { continue }
            $imgs = @{}
            foreach ($im in @($mi.images | Select-Object -First 12)) {
                if ($null -eq $im -or $im -is [string]) { continue }
                $ref = [string]$im.ref; $entry = [string]$im.entry
                if ($ref -notmatch '\A(file|image|layer:\d{1,2})\z' -or $entry -cnotmatch $script:ShareImagePattern -or $imgs.ContainsKey($ref)) { continue }
                $ie = @($entries | Where-Object { $_.FullName -ceq $entry })
                if ($ie.Count -ne 1 -or $count -ge $script:ShareImagesMax) { continue }
                $b = Read-ShareEntry $ie[0] $script:ShareImageMax
                if (-not $b -or $b.Length -lt 8) { continue }
                $total += $b.Length; if ($total -gt $script:ShareTotalMax) { $out.Message = (Tx 'This file unpacks to too much data'); return $out }
                $count++; $imgs[$ref] = $b
            }
            $nm = ConvertTo-ShareName $mi.name $type
            $items.Add([pscustomobject]@{ Type = $type; Name = $nm; Data = $mi.data; Images = $imgs })
            $parts.Add((Get-ShareRawSummary $type $mi.data $imgs.Count))
        }
        if (-not $items.Count) { $out.Message = (Tx 'There is nothing usable in this file'); return $out }
        $out.Items = $items.ToArray(); $out.Ok = $true
        $out.Contains = Get-ShareContains (@($parts) | Group-Object | ForEach-Object { if ($_.Count -gt 1) { "$($_.Count) x $($_.Name)" } else { $_.Name } })
    } catch { $out.Message = (Tx 'This file cannot be read') }
    finally { if ($zip) { $zip.Dispose() } }
    return $out
}
# Summary of a raw item before anything is validated (counts are capped, nothing is trusted).
function Get-ShareRawSummary([string]$Type, $Data, [int]$Pics) {
    switch ($Type) {
        'preset'    { return (Tx 'preset') }
        'crosshair' {
            $n = [Math]::Min(16, @($Data.layers).Count)
            $layers = Txn $n '{0} layer' '{0} layers'
            if ($Pics -gt 0) { return (Tx 'crosshair ({0}, {1})' $layers (Txn $Pics '{0} picture' '{0} pictures')) }
            return (Tx 'crosshair ({0})' $layers)
        }
        'overlay'   { $n = [Math]::Min(48, [Math]::Max(@($Data.free).Count, @($Data.keys).Count)); return (Txn $n 'input overlay ({0} key)' 'input overlay ({0} keys)') }
        'decor'     { if ([string]$Data.kind -eq 'text') { return (Tx 'Decor text') }; return (Tx 'Decor picture') }
    }
    return $Type
}

# ---------- importing the things of a read file (pictures are checked and saved only here) ----------
function Import-ShareCrossItem($Item) {
    $d = $Item.Data
    $layers = New-Object Collections.Generic.List[object]
    $i = 0
    foreach ($l in @($d.layers | Select-Object -First 16)) {
        if ($null -eq $l -or $l -is [string]) { continue }
        if ([string]$l.type -eq 'image') {
            $b = $Item.Images["layer:$i"]
            $p = if ($b) { Save-ShareCrossPicture $b } else { '' }
            $i++
            if (-not $p) { continue }
            $l.path = $p
        } else { $i++ }
        $layers.Add($l)
    }
    $img = $d.image
    if ($null -ne $img -and $img -isnot [string] -and $Item.Images.ContainsKey('image')) { $img.path = Save-ShareCrossPicture $Item.Images['image'] }
    $mode = [string](Get-CrossProp $d 'mode' 'draw')
    $c = New-CrossConfig ([pscustomobject]@{ mode = $mode; layers = $layers.ToArray(); classic = $d.classic; image = $img; react = $d.react })
    if ($c.mode -eq 'image' -and -not $c.image.path) { return $null }
    if ($c.mode -eq 'draw' -and @($c.layers).Count -eq 0) { return $null }
    return $c
}
# Checks the bytes as a picture and writes them to the crosshair picture folder under a new random name. '' when refused.
function Save-ShareCrossPicture([byte[]]$Bytes) {
    try {
        if (-not (Test-CrossImageBytes $Bytes)) { return '' }
        $dest = Join-Path (Get-CrossImageDir) ([guid]::NewGuid().ToString('N').Substring(0, 12) + (Get-CrossImageKind $Bytes))
        [IO.File]::WriteAllBytes($dest, $Bytes)
        return $dest
    } catch { return '' }
}
# Decor items of a read file -> { Items; Images } for Import-DecorBackup (it writes the pictures and merges the items).
function Get-ShareDecorImport($Read) {
    $items = @(); $images = @(); $n = 0
    foreach ($it in @($Read.Items | Where-Object { $_.Type -eq 'decor' })) {
        $d = $it.Data.PSObject.Copy()
        if ([string]$d.kind -eq 'image') {
            $b = $it.Images['file']
            if (-not $b) { continue }
            $fmt = Get-DecorImageFormat $b
            if ($fmt -eq 'webp') { $png = ConvertFrom-DecorWebp $b; if (-not $png) { continue }; $b = $png; $fmt = 'png' }
            if (-not $fmt) { continue }
            $n++
            $fn = 'img-{0:x8}.{1}' -f $n, $fmt
            $d.file = $fn
            $images += [pscustomobject]@{ File = $fn; Bytes = $b }
        }
        $d | Add-Member -NotePropertyName id -NotePropertyValue '' -Force
        $items += $d
    }
    return [pscustomobject]@{ Items = @(@(ConvertTo-DecorItemsLoose $items)); Images = $images }
}
# Like ConvertTo-DecorItems but keeps picture items whose file is not saved yet (the placeholder name is valid).
function ConvertTo-DecorItemsLoose($Items) { @($Items | ForEach-Object { New-DecorItem $_ 'd1' } | Where-Object { $_ }) }
