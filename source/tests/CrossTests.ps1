# Crosshair studio tests (dot-sourced by tests\Run-Tests.ps1: uses its Check, $tmp and core functions).
# Model validation and clamping, legacy conversion, share code, zip round trip and malicious zips, then the
# C# renderer (exact centring / pixel symmetry, overlay window styles, stick maths) in a separate STA process.

. (Join-Path $script:Root 'src\core\CrossLib.ps1')
. (Join-Path $script:Root 'plugins\fortnite\core\FortniteKeys.ps1')
Add-Type -AssemblyName System.Drawing

Write-Host "Crosshair studio: model" -ForegroundColor Cyan
$c = New-CrossConfig $null
Check 'default crosshair: draw mode, one lines layer, pad defaults' ($c.mode -eq 'draw' -and @($c.layers).Count -eq 1 -and $c.layers[0].type -eq 'lines' -and -not $c.pad -and $c.padRange -eq 40 -and $c.padTweakZone -eq 7 -and $c.padTweakSens -eq 8)

$evil = [pscustomobject]@{
    mode = 'hack'; padRange = 9999; padTweakZone = -5; padTweakSens = 'x'; pad = 'yes'
    layers = @(
        [pscustomobject]@{ type = 'lines'; name = ('A' * 80) + "`n"; x = 99999; y = -99999; rotation = 720; scale = 0; color = 'red'; opacity = 300; length = -4; thickness = 0; gap = 1e9; arms = 'zzz'; dot = @{ enabled = 'true'; size = 99 }; outline = @{ enabled = 1; width = 50; color = '#12345' } }
        [pscustomobject]@{ type = 'virus'; name = 'x' }
        'not a layer'
        $null
        [pscustomobject]@{ type = 'IMAGE'; path = '\\server\share\x.png' }
        [pscustomobject]@{ type = 'image'; path = 'relative\x.png' }
        [pscustomobject]@{ type = 'image'; path = 'C:\pics\x.exe' }
        [pscustomobject]@{ type = 'image'; path = 'C:\pics\ok.png' }
        [pscustomobject]@{ type = 'rect'; width = 0; height = 5000; thickness = 99; filled = 'maybe' }
        [pscustomobject]@{ type = 'dot'; style = 'weird'; size = 0 }
    )
}
$c = New-CrossConfig $evil
$l = $c.layers[0]
Check 'unknown mode -> draw; pad values clamped' ($c.mode -eq 'draw' -and $c.padRange -eq 150 -and $c.padTweakZone -eq 0 -and $c.padTweakSens -eq 8 -and -not $c.pad)
Check 'bad layer types / non-objects dropped' (@($c.layers).Count -eq 7 -and -not (@($c.layers) | Where-Object { $_.type -eq 'virus' }))
Check 'lines layer clamped' ($l.name.Length -le 32 -and $l.name -notmatch '\n' -and $l.x -eq 500 -and $l.y -eq -500 -and $l.rotation -eq 180 -and $l.scale -eq 10 -and $l.color -eq '#00FF78' -and $l.opacity -eq 100 -and $l.length -eq 0 -and $l.thickness -eq 1 -and $l.gap -eq 100)
Check 'lines sub-objects clamped' ($l.arms.top -and $l.arms.left -and $l.dot.enabled -and $l.dot.size -eq 30 -and $l.outline.enabled -and $l.outline.width -eq 6 -and $l.outline.color -eq '#000000')
$imgs = @($c.layers | Where-Object { $_.type -eq 'image' })
Check 'image paths: UNC, relative and non-picture rejected, plain local picture kept' ($imgs.Count -eq 4 -and $imgs[0].path -eq '' -and $imgs[1].path -eq '' -and $imgs[2].path -eq '' -and $imgs[3].path -eq 'C:\pics\ok.png')
$r = @($c.layers | Where-Object { $_.type -eq 'rect' })[0]; $d = @($c.layers | Where-Object { $_.type -eq 'dot' })[0]
Check 'shape layers clamped' ($r.width -eq 1 -and $r.height -eq 400 -and $r.thickness -eq 50 -and -not $r.filled -and $d.style -eq 'round' -and $d.size -eq 1)
$many = [pscustomobject]@{ layers = @(1..30 | ForEach-Object { @{ type = 'dot' } }) }
Check 'at most 16 layers' (@((New-CrossConfig $many).layers).Count -eq 16)
Check 'hashtable input accepted' ((New-CrossConfig @{ mode = 'classic'; classic = @{ shape = 3; ring = 2 } }).classic.ring -eq 4)
Check 'empty layer list stays empty (not the default)' (@((New-CrossConfig ([pscustomobject]@{ layers = @() })).layers).Count -eq 0)

Write-Host "Crosshair studio: old format" -ForegroundColor Cyan
$m = New-Profile -Name 'm' -MCross $true -Cross ([pscustomobject]@{ shape = 9; color = 'rouge'; arm = 500; pad = $true })
Check 'old flat crosshair clamped into classic settings' ($m.cross.mode -eq 'classic' -and $m.cross.classic.shape -eq 0 -and $m.cross.classic.color -eq '#00FF78' -and $m.cross.classic.arm -eq 60 -and $m.cross.pad)
$c = New-CrossConfig ([pscustomobject]@{ shape = 4; arm = 8; thick = 3; gap = 2; ring = 12; color = '#FF0000'; outline = $false; padDead = 25; padRange = 60 })
Check 'old cross + circle -> classic, lines + circle layers' ($c.mode -eq 'classic' -and $c.classic.shape -eq 4 -and @($c.layers).Count -eq 2 -and $c.layers[0].type -eq 'lines' -and $c.layers[0].length -eq 8 -and $c.layers[0].thickness -eq 3 -and $c.layers[1].type -eq 'circle' -and $c.layers[1].width -eq 25 -and $c.layers[0].color -eq '#FF0000')
Check 'old padDead -> tweak zone, padRange kept' ($c.padTweakZone -eq 25 -and $c.padRange -eq 60)
$c = New-CrossConfig ([pscustomobject]@{ shape = 2; dot = 3 })
Check 'old dot -> one dot layer' (@($c.layers).Count -eq 1 -and $c.layers[0].type -eq 'dot' -and $c.layers[0].size -eq 6)
$c = New-CrossConfig ([pscustomobject]@{ shape = 5; image = 'C:\pics\a.png'; imgScale = 150 })
Check 'old image crosshair -> image mode' ($c.mode -eq 'image' -and $c.image.path -eq 'C:\pics\a.png' -and $c.image.scale -eq 150)
$c = New-CrossConfig ([pscustomobject]@{ shape = 5; image = '\\evil\a.png' })
Check 'old image crosshair with a network path -> classic, no path' ($c.mode -eq 'classic' -and $c.image.path -eq '')

Write-Host "Crosshair studio: share codes" -ForegroundColor Cyan
$big = New-CrossConfig ([pscustomobject]@{ mode = 'draw'; layers = @(
    @{ type = 'lines'; name = 'Main'; length = 9; thickness = 3; gap = 2; arms = @{ top = $false }; dot = @{ enabled = $true; size = 3 }; outline = @{ enabled = $true; width = 2; color = '#112233' } }
    @{ type = 'circle'; width = 30; height = 20; rotation = 45; opacity = 40 }
    @{ type = 'image'; path = 'C:\pics\a.png' }) })
$p = New-Profile -Name 'p' -Cross $big
$p2 = Import-ProfileCode (Export-ProfileCode $p)
Check 'profile code keeps nested layers (depth)' ($p2 -and @($p2.cross.layers).Count -eq 3 -and $p2.cross.layers[0].outline.color -eq '#112233' -and -not $p2.cross.layers[0].arms.top -and $p2.cross.layers[1].rotation -eq 45)
$code = Export-CrossCode $big
$back = Import-CrossCode $code
Check 'XHAIR1 code round trip (draw)' ($code -match '^XHAIR1:' -and $back.mode -eq 'draw' -and @($back.layers).Count -eq 2 -and $back.layers[0].dot.size -eq 3 -and $back.layers[1].opacity -eq 40)
Check 'XHAIR1 code never carries image paths' ($code -notmatch 'pics' -and [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($code.Substring(7))) -notmatch 'pics')
$cl = New-CrossConfig ([pscustomobject]@{ mode = 'classic'; classic = @{ shape = 1; arm = 12; color = '#ABCDEF' } })
$back = Import-CrossCode (Export-CrossCode $cl)
Check 'XHAIR1 code round trip (classic)' ($back.mode -eq 'classic' -and $back.classic.shape -eq 1 -and $back.classic.arm -eq 12 -and $back.classic.color -eq '#ABCDEF')
$evilJson = '{"mode":"classic","classic":{"shape":99,"arm":-1,"color":"javascript:"}}'
$back = Import-CrossCode ('XHAIR1:' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($evilJson)))
Check 'XHAIR1 code values clamped' ($back.classic.shape -ge 0 -and $back.classic.shape -le 4 -and $back.classic.arm -eq 1 -and $back.classic.color -eq '#00FF78')
$b64 = { param($j) 'XHAIR1:' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($j)) }
Check 'invalid XHAIR1 codes rejected' (-not (Import-CrossCode 'hello') -and -not (Import-CrossCode 'XHAIR1:!!!!!!!!!') -and -not (Import-CrossCode (& $b64 'not json at all')) -and -not (Import-CrossCode (& $b64 '{"mode":"image","image":{"path":"C:\\a.png"}}')) -and -not (Import-CrossCode (& $b64 '{"mode":"draw","layers":[]}')) -and -not (Import-CrossCode ('XHAIR1:' + ('A' * 50000))))

Write-Host "Crosshair studio: zip files" -ForegroundColor Cyan
$zdir = Join-Path $tmp 'cross-zip'; New-Item -ItemType Directory -Force $zdir | Out-Null
function New-TestPng([string]$Path, [int]$W, [int]$H, [Drawing.Color]$Col) {
    $bm = New-Object Drawing.Bitmap $W, $H
    for ($x = 0; $x -lt $W; $x++) { for ($y = 0; $y -lt $H; $y++) { $bm.SetPixel($x, $y, $Col) } }
    $bm.Save($Path, [Drawing.Imaging.ImageFormat]::Png); $bm.Dispose()
}
New-TestPng (Join-Path $zdir 'a.png') 12 12 ([Drawing.Color]::Red)
New-TestPng (Join-Path $zdir 'b.png') 20 10 ([Drawing.Color]::Blue)
New-TestPng (Join-Path $zdir 'c.png') 9 9 ([Drawing.Color]::Lime)
$ia = Copy-CrossImage (Join-Path $zdir 'a.png'); $ib = Copy-CrossImage (Join-Path $zdir 'b.png'); $ic = Copy-CrossImage (Join-Path $zdir 'c.png')
Check 'pictures copied into the app folder' ($ia -and $ib -and $ic -and $ia.StartsWith((Get-CrossImageDir)))
$fake = Join-Path $zdir 'fake.png'; [IO.File]::WriteAllText($fake, 'this is not a picture at all')
Check 'fake picture refused' (-not (Copy-CrossImage $fake))
$src = New-CrossConfig ([pscustomobject]@{ mode = 'draw'; image = @{ path = $ic; scale = 200; opacity = 70 }; layers = @(
    @{ type = 'lines'; length = 7 }, @{ type = 'image'; path = $ia; x = 10 }, @{ type = 'image'; path = $ib; scale = 50 }, @{ type = 'image'; path = 'C:\missing\nope.png' }) })
$zip = Join-Path $zdir 'cross.zip'
$err = Export-CrossZip $src $zip 'My cross'
$names = @(); if (Test-Path $zip) { $zr = [IO.Compression.ZipFile]::OpenRead($zip); $names = @($zr.Entries | ForEach-Object FullName); $zr.Dispose() }
Check "zip export: json + 3 pictures ($($names -join ', '))" (-not $err -and $names.Count -eq 4 -and $names -contains 'crosshair.json' -and $names -contains 'image1.png' -and $names -contains 'image3.png')
$r = Import-CrossZip $zip
$il = @($r.Cross.layers | Where-Object { $_.type -eq 'image' })
Check 'zip import: layers and both image layers back' ($r.Ok -and $r.Name -eq 'My cross' -and $r.Cross.mode -eq 'draw' -and @($r.Cross.layers).Count -eq 3 -and $il.Count -eq 2 -and $il[0].x -eq 10 -and $il[1].scale -eq 50)
Check 'zip import: pictures copied under new names, same content' ($il[0].path -ne $ia -and (Test-Path $il[0].path) -and (Get-FileHash $il[0].path).Hash -eq (Get-FileHash $ia).Hash -and (Get-FileHash $il[1].path).Hash -eq (Get-FileHash $ib).Hash)
Check 'zip import: image mode picture back too' ($r.Cross.image.path -and (Get-FileHash $r.Cross.image.path).Hash -eq (Get-FileHash $ic).Hash -and $r.Cross.image.scale -eq 200 -and $r.Cross.image.opacity -eq 70)
$im = New-CrossConfig ([pscustomobject]@{ mode = 'image'; image = @{ path = $ic; scale = 120 } })
$zip2 = Join-Path $zdir 'image.zip'; [void](Export-CrossZip $im $zip2 'Pic')
$r = Import-CrossZip $zip2
Check 'image mode zip round trip' ($r.Ok -and $r.Cross.mode -eq 'image' -and $r.Cross.image.scale -eq 120 -and (Test-Path $r.Cross.image.path))

function New-EvilZip([string]$Path, [string]$Json, [hashtable]$Entries = @{}) {
    if (Test-Path $Path) { Remove-Item $Path -Force }
    $z = [IO.Compression.ZipFile]::Open($Path, 'Create')
    try {
        if ($null -ne $Json) { $e = $z.CreateEntry('crosshair.json'); $w = New-Object IO.StreamWriter($e.Open()); $w.Write($Json); $w.Dispose() }
        foreach ($k in $Entries.Keys) { $e = $z.CreateEntry($k); $s = $e.Open(); $bytes = $Entries[$k]; $s.Write($bytes, 0, $bytes.Length); $s.Dispose() }
    } finally { $z.Dispose() }
}
$png = [IO.File]::ReadAllBytes((Join-Path $zdir 'a.png'))
$before = @(Get-ChildItem (Get-CrossImageDir)).Count
$ez = Join-Path $zdir 'evil1.zip'
New-EvilZip $ez '{"format":"TRYHARD-CROSSHAIR-2","name":"x","cross":{"mode":"image","image":{"path":"../../evil.png"}}}' @{ '../../evil.png' = $png }
$r = Import-CrossZip $ez
Check 'malicious zip: path traversal entry never read' (-not $r.Ok -and -not (Test-Path (Join-Path $zdir '..\..\evil.png')))
New-EvilZip $ez '{"format":"TRYHARD-CROSSHAIR-2","cross":{"mode":"draw","layers":[{"type":"image","path":"image1.png"},{"type":"lines"}]}}' @{ 'image1.png' = [Text.Encoding]::ASCII.GetBytes('MZ fake executable pretending to be a png file') }
$r = Import-CrossZip $ez
Check 'malicious zip: fake picture dropped, other layers kept' ($r.Ok -and @($r.Cross.layers).Count -eq 1 -and $r.Cross.layers[0].type -eq 'lines')
New-EvilZip $ez '{"format":"TRYHARD-CROSSHAIR-2","cross":{"mode":"draw","layers":[{"type":"image","path":"IMAGE1.PNG"},{"type":"image","path":"C:\\Windows\\a.png"}]}}' @{ 'IMAGE1.PNG' = $png }
$r = Import-CrossZip $ez
Check 'malicious zip: wrong-case / absolute names refused' (-not $r.Ok)
New-EvilZip $ez '{"format":"SOMETHING-ELSE","cross":{}}'
Check 'unknown zip format refused' (-not (Import-CrossZip $ez).Ok)
New-EvilZip $ez $null @{ 'readme.txt' = $png }
Check 'zip without crosshair.json refused' (-not (Import-CrossZip $ez).Ok)
New-EvilZip $ez ('{"format":"TRYHARD-CROSSHAIR-2","pad":"' + ('x' * 70000) + '"}')
Check 'oversized crosshair.json refused' (-not (Import-CrossZip $ez).Ok)
[IO.File]::WriteAllText($ez, 'not a zip')
Check 'corrupt zip -> clean error' (-not (Import-CrossZip $ez).Ok)
$huge = Join-Path $zdir 'huge.zip'; $fs = [IO.File]::Create($huge); $fs.SetLength(17MB); $fs.Dispose()
Check 'zip over 16 MB refused before opening' ((Import-CrossZip $huge).Message -eq 'File too large')
Check 'refused zips leave no picture behind' (@(Get-ChildItem (Get-CrossImageDir)).Count -eq $before)
New-EvilZip $ez '{"format":"TRYHARD-CROSSHAIR-1","name":"Old","image":"image.png","cross":{"shape":5,"arm":7,"imgScale":80}}' @{ 'image.png' = $png }
$r = Import-CrossZip $ez
Check 'old v1 zip (single picture) still imported' ($r.Ok -and $r.Cross.mode -eq 'image' -and $r.Cross.image.scale -eq 80 -and (Test-Path $r.Cross.image.path))

Write-Host "Crosshair: when it is shown" -ForegroundColor Cyan
$v = Get-CrossVisibility $false $true $true $false
Check 'visibility: switch off -> hidden even with Fortnite and Tryhard' (-not $v.Show -and $v.Reason -eq 'off')
$v = Get-CrossVisibility $true $false $false $false
Check 'visibility: "only while playing", no game, Tryhard off -> waiting' (-not $v.Show -and $v.Reason -eq 'waiting')
$v = Get-CrossVisibility $true $false $false $false $true $false
Check 'visibility: switch on, "only while playing" off -> on screen all the time (desktop too)' ($v.Show -and $v.Reason -eq 'always')
Check 'visibility: "only while playing" off, switch off -> hidden' (-not (Get-CrossVisibility $false $true $true $false $true $false).Show)
Check 'visibility: "only while playing" off, feature disabled -> hidden' (-not (Get-CrossVisibility $true $false $false $false $false $false).Show)
Check 'visibility: setting crossOnlyPlaying exists, off by default' ((New-DefaultSettings).PSObject.Properties['crossOnlyPlaying'] -and -not (New-DefaultSettings).crossOnlyPlaying -and (Merge-Settings ([pscustomobject]@{ crossOnlyPlaying = $true })).crossOnlyPlaying)
Check 'visibility: switch on + Fortnite running -> shown' ((Get-CrossVisibility $true $false $true $false).Reason -eq 'fortnite')
Check 'visibility: switch on + Tryhard mode -> shown' ((Get-CrossVisibility $true $true $false $false).Show)
Check 'visibility: preview shows it even with the switch off' ((Get-CrossVisibility $false $false $false $true).Reason -eq 'preview')
Check 'visibility: feature disabled -> never shown, even in preview' (-not (Get-CrossVisibility $true $true $true $true $false).Show)
Write-Host "Crosshair: My crosshairs library" -ForegroundColor Cyan
$raw = @($null, 'text', 5, [pscustomobject]@{ name = "A`nB"; json = '{"mode":"classic","classic":{"shape":2}}' }, [pscustomobject]@{ name = 'bad'; json = '{not json' }, @{ name = ''; json = '{"mode":"draw"}' }, [pscustomobject]@{ name = ('x' * 60); json = '' })
$lib = @(ConvertTo-CrossLibrary $raw)
Check 'library: bad items skipped, names cleaned' ($lib.Count -eq 2 -and $lib[0].name -eq 'A B' -and $lib[1].name -eq 'My crosshair' -and (ConvertFrom-Json $lib[0].json).mode -eq 'classic')
$lib2 = @(Add-CrossLibraryItem $lib 'Sniper' (New-CrossConfig $null))
Check 'library: item added at the end, crosshair stored as clean JSON' (@($lib2).Count -eq 3 -and $lib2[2].name -eq 'Sniper' -and (New-CrossConfig (ConvertFrom-Json $lib2[2].json)).mode -eq 'draw')
Check 'library: default name is unique' ((Get-CrossLibraryName @([pscustomobject]@{ name = 'My crosshair 2'; json = '{}' })) -eq 'My crosshair 3')
$full = @(1..30 | ForEach-Object { [pscustomobject]@{ name = "n$_"; json = '{}' } })
Check 'library: capped at 24, adding to a full library refused' (@(ConvertTo-CrossLibrary $full).Count -eq 24 -and @(Add-CrossLibraryItem $full 'x' $null).Count -eq 0)
Check 'library key exists in default settings' ($null -ne (New-DefaultSettings).PSObject.Properties['crossLibrary'])
Write-Host "Crosshair: version 2 (new layers, reaction, stick smoothing)" -ForegroundColor Cyan
$c = New-CrossConfig $null
Check 'v2: version, no reaction, smoothing 50 by default (old crosshairs follow the stick as before)' ($c.version -eq 2 -and $c.react.kind -eq 'none' -and $c.react.hold -and $c.react.strength -eq 50 -and $c.padSmooth -eq 50 -and $c.layers[0].copies -eq 1)
$v2 = New-CrossConfig ([pscustomobject]@{ padSmooth = 500; react = @{ kind = 'EVIL'; what = 9; strength = -3; speed = 'x'; ease = 7; move = 'true' }; layers = @(
    @{ type = 'line'; length = 999; thickness = 0; style = 'round'; copies = 9 }
    @{ type = 'arc'; width = 30; height = 30; start = 999; sweep = 1; copies = 0 }
    @{ type = 'chevron'; width = 14; height = 7; style = 'x' }
    @{ type = 'text'; text = ("A" + [char]7 + "B" + ('z' * 40)); size = 99; bold = 'false' }
    @{ type = 'text'; text = "`t  " }) })
$ln = $v2.layers[0]; $ar = $v2.layers[1]; $ch = $v2.layers[2]; $tx = $v2.layers[3]
Check 'v2: reaction clamped (unknown kind -> none)' ($v2.react.kind -eq 'none' -and $v2.react.what -eq 2 -and $v2.react.strength -eq 0 -and $v2.react.speed -eq 60 -and $v2.react.ease -eq 2 -and $v2.react.move -and $v2.padSmooth -eq 100)
Check 'v2: line / arc / chevron clamped, copies 1-4' ($ln.length -eq 200 -and $ln.thickness -eq 1 -and $ln.style -eq 'round' -and $ln.copies -eq 4 -and $ar.start -eq 180 -and $ar.sweep -eq 10 -and $ar.copies -eq 1 -and $ch.style -eq 'rect')
Check 'v2: text cleaned (no control characters, 24 max, never empty)' ($tx.text -eq ('AB' + ('z' * 22)) -and $tx.size -eq 60 -and -not $tx.bold -and $v2.layers[4].text -eq 'GG')
$rc = New-CrossConfig ([pscustomobject]@{ layers = @(@{ type = 'arc'; copies = 4 }); react = @{ kind = 'both'; move = $true; shoot = $true; strength = 70 } })
$back = Import-CrossCode (Export-CrossCode $rc)
Check 'v2: share code carries the reaction and the new layers' ($back.react.kind -eq 'both' -and $back.react.shoot -and $back.react.strength -eq 70 -and $back.layers[0].type -eq 'arc' -and $back.layers[0].copies -eq 4)
$zip3 = Join-Path $zdir 'v3.zip'; [void](Export-CrossZip $rc $zip3 'React')
$r = Import-CrossZip $zip3
Check 'v2: zip (format 3) carries the reaction' ($r.Ok -and $r.Cross.react.kind -eq 'both' -and $r.Cross.layers[0].type -eq 'arc')
$old1 = New-CrossConfig ([pscustomobject]@{ mode = 'draw'; layers = @(@{ type = 'lines'; length = 7 }); pad = $true; padRange = 50 })
Check 'v2: a version 1 crosshair reads the same (+ defaults only)' ($old1.layers[0].length -eq 7 -and $old1.pad -and $old1.padRange -eq 50 -and $old1.react.kind -eq 'none')

Write-Host "Crosshair: pictures (4 MB, decoded in memory)" -ForegroundColor Cyan
$bigp = Join-Path $zdir 'big.png'; $bb = New-Object byte[] (4MB + 10); $png[0..15].CopyTo($bb, 0); [IO.File]::WriteAllBytes($bigp, $bb)
Check 'picture over 4 MB refused' (-not (Copy-CrossImage $bigp))
$renamed = Join-Path $zdir 'really-a-png.jpg'; [IO.File]::WriteAllBytes($renamed, $png)
$cp = Copy-CrossImage $renamed
Check 'copy named after the real format (first bytes), not the file name' ($cp -and $cp.EndsWith('.png'))
$locked = Join-Path $zdir 'locked.png'; [IO.File]::WriteAllBytes($locked, $png)
$fs = [IO.File]::Open($locked, 'Open', 'ReadWrite', 'ReadWrite'); try { $okLocked = [bool](Copy-CrossImage $locked) } finally { $fs.Dispose() }
Check 'a picture another app keeps open is still read' $okLocked
Check 'image kind from bytes' ((Get-CrossImageKind $png) -eq '.png' -and (Get-CrossImageKind ([Text.Encoding]::ASCII.GetBytes('GIF89a......'))) -eq '.gif' -and (Get-CrossImageKind ([Text.Encoding]::ASCII.GetBytes('MZ......'))) -eq '')

Write-Host "Crosshair: Fortnite values (read-only, synthetic file)" -ForegroundColor Cyan
function New-SavProp([string]$Name, [single]$V, [bool]$NewLayout = $true) {
    $ms = New-Object IO.MemoryStream; $w = New-Object IO.BinaryWriter($ms)
    $n = [Text.Encoding]::ASCII.GetBytes($Name + [char]0); $w.Write([int]$n.Length); $w.Write($n)
    $tp = [Text.Encoding]::ASCII.GetBytes('FloatProperty' + [char]0); $w.Write([int]$tp.Length); $w.Write($tp)
    if ($NewLayout) { $w.Write([int]0); $w.Write([int]4) } else { $w.Write([int]4); $w.Write([int]0) }
    $w.Write([byte]0); $w.Write($V); $w.Flush(); return , $ms.ToArray()
}
$junk = [Text.Encoding]::ASCII.GetBytes('GVAS....++Fortnite+Release-43.11....')
$sav = Join-Path $zdir 'ClientSettings.Sav'
[IO.File]::WriteAllBytes($sav, [byte[]]($junk + (New-SavProp 'GamepadMoveStickDeadZone' 0.2) + (New-SavProp 'GamepadLookStickDeadZone' 0.15) + $junk))
$before = (Get-FileHash $sav).Hash; $t0 = (Get-Item $sav).LastWriteTimeUtc
$fr = Read-FortnitePadValues $sav
Check "Fortnite: look dead zone read (new Unreal layout) ($($fr.LookDeadZone) %)" ($fr.Ok -and $fr.LookDeadZone -eq 15 -and $fr.MoveDeadZone -eq 20 -and $fr.Message -match 'no follow distance')
Check 'Fortnite: the file is never written' ((Get-FileHash $sav).Hash -eq $before -and (Get-Item $sav).LastWriteTimeUtc -eq $t0)
[IO.File]::WriteAllBytes($sav, [byte[]]($junk + (New-SavProp 'GamepadLookStickDeadZone' 0.3 $false)))
Check 'Fortnite: old Unreal layout read too' ((Read-FortnitePadValues $sav).LookDeadZone -eq 30)
[IO.File]::WriteAllBytes($sav, [byte[]]((New-SavProp 'GamepadLookStickDeadZone' 0.3) + (New-SavProp 'GamepadLookStickDeadZone' 0.5)))
Check 'Fortnite: a name found twice is not trusted' (-not (Read-FortnitePadValues $sav).Ok)
[IO.File]::WriteAllBytes($sav, [byte[]](New-SavProp 'GamepadLookStickDeadZone' 7.5))
Check 'Fortnite: value out of 0..1 refused' (-not (Read-FortnitePadValues $sav).Ok)
$f2 = Read-FortnitePadValues (Join-Path $zdir 'nope.Sav')
Check 'Fortnite: no file -> one clear line, type it instead' (-not $f2.Ok -and $f2.Message -match 'Type your value')
# Newer Unreal tags as Fortnite 43.x writes them: type name + parameter count (recursive), size, flags (0x10 = bool true).
function New-SavTag([string]$Name, [string]$Type, [object[]]$TypeParams, [byte]$Flags, [byte[]]$Value) {
    $ms = New-Object IO.MemoryStream; $w = New-Object IO.BinaryWriter($ms)
    $str = { param($s) $n = [Text.Encoding]::ASCII.GetBytes($s + [char]0); $w.Write([int]$n.Length); $w.Write($n) }
    & $str $Name; & $str $Type; $w.Write([int]@($TypeParams).Count)
    foreach ($tp in @($TypeParams)) { & $str $tp; $w.Write([int]0) }
    $w.Write([int]$Value.Length); $w.Write($Flags); $w.Write($Value); $w.Flush(); return , $ms.ToArray()
}
function New-SavFStr([string]$S) { $n = [Text.Encoding]::ASCII.GetBytes($S + [char]0); return , ([BitConverter]::GetBytes([int]$n.Length) + $n) }
$tags = [byte[]]($junk + (New-SavProp 'GamepadLookStickDeadZone' 0.15) + (New-SavProp 'TweakZoneOverlap' 0.18) + (New-SavProp 'TweakZoneScale' 2.4) +
    (New-SavTag 'CombatTweakZone' 'EnumProperty' @('EActiveCombatMode', 'ByteProperty') 0 (New-SavFStr 'EActiveCombatMode::Aiming')) +
    (New-SavTag 'bHasChangedTweakZoneSettings' 'BoolProperty' @() 0x10 ([byte[]]@())) +
    (New-SavTag 'bForceFeedbackEnabled' 'BoolProperty' @() 0 ([byte[]]@())) +
    (New-SavTag 'LookHorizontalSpeed' 'UInt32Property' @() 0 ([BitConverter]::GetBytes([uint32]40))) +
    (New-SavTag 'ControllerPlatform' 'StrProperty' @() 0 (New-SavFStr 'XBX')) + $junk)
[IO.File]::WriteAllBytes($sav, $tags)
$fr = Read-FortnitePadValues $sav
Check "Fortnite: enum / bool / uint32 / string tags read (mode $($fr.TweakMode))" ($fr.Ok -and $fr.TweakMode -eq 'Aiming' -and $fr.TweakAimOnly -and -not $fr.TweakOff -and $fr.TweakOverlap -eq 18 -and [Math]::Abs($fr.TweakScale - 2.4) -lt 0.001 -and $fr.Values['bHasChangedTweakZoneSettings'] -eq 'true' -and $fr.Values['bForceFeedbackEnabled'] -eq 'false' -and $fr.Values['LookHorizontalSpeed'] -eq '40' -and $fr.Values['ControllerPlatform'] -eq 'XBX')
$fp = Get-CrossPadFromFortnite $fr
Check "Fortnite -> Stick: tweak zone = dead zone + overlap ($($fp.Zone)), aiming only, old sens 24" ($fp.Zone -eq 33 -and $fp.Aim -eq 1 -and $fp.LegacyZone -eq 15 -and $fp.LegacySens -eq 24 -and -not $fp.Off)
[IO.File]::WriteAllBytes($sav, [byte[]]((New-SavProp 'GamepadLookStickDeadZone' 0.1) + (New-SavTag 'CombatTweakZone' 'EnumProperty' @('EActiveCombatMode', 'ByteProperty') 0 (New-SavFStr 'EActiveCombatMode::All'))))
$fa = Read-FortnitePadValues $sav; $fpa = Get-CrossPadFromFortnite $fa
Check 'Fortnite: tweak "All" -> always (not aiming only), zone = dead zone when no overlap' ($fpa.Aim -eq 0 -and $fpa.Zone -eq 10 -and $null -eq $fpa.LegacySens)
[IO.File]::WriteAllBytes($sav, [byte[]]((New-SavProp 'GamepadLookStickDeadZone' 0.1) + (New-SavTag 'CombatTweakZone' 'EnumProperty' @('EActiveCombatMode', 'ByteProperty') 0 (New-SavFStr 'EActiveCombatMode::None'))))
Check 'Fortnite: tweak off is reported' ((Get-CrossPadFromFortnite (Read-FortnitePadValues $sav)).Off)
$cut = $tags[0..($tags.Length - 60)]; [IO.File]::WriteAllBytes($sav, [byte[]]$cut)
Check 'Fortnite: a cut file reads what is whole, never throws' ((Read-FortnitePadValues $sav).LookDeadZone -eq 15)
[IO.File]::WriteAllBytes($sav, [byte[]](1..200 | ForEach-Object { [byte](($_ * 37) % 256) }))
$rnd = Read-FortnitePadValues $sav
Check 'Fortnite: random bytes -> not ok, no crash' (-not $rnd.Ok -and $null -eq (Get-CrossPadFromFortnite $rnd))
Check 'Fortnite: no reading -> no Stick values' ($null -eq (Get-CrossPadFromFortnite $null) -and $null -eq (Get-CrossPadFromFortnite $f2))

Write-Host "Crosshair: stick follow, centre and outline settings" -ForegroundColor Cyan
$c = New-CrossConfig $null
Check 'stick defaults: small max offset (8 px), zone 33 %, drift 3 %, stays at edge, always, typed' ($c.padMax -eq 8 -and $c.padZone -eq 33 -and $c.padInner -eq 3 -and $c.padPast -eq 0 -and $c.padAim -eq 0 -and $c.padSource -eq 0)
$c = New-CrossConfig ([pscustomobject]@{ padMax = 9999; padZone = 1; padInner = 'x'; padPast = 7; padAim = -1; padSource = 9 })
Check 'stick values clamped' ($c.padMax -eq 200 -and $c.padZone -eq 5 -and $c.padInner -eq 3 -and $c.padPast -eq 1 -and $c.padAim -eq 0 -and $c.padSource -eq 2)
$c = New-CrossConfig ([pscustomobject]@{ layers = @(@{ type = 'lines'; outline = @{ enabled = $true } }, @{ type = 'text'; shadow = $true }, @{ type = 'dot'; shadow = 'maybe' }) })
Check 'outline is crisp by default: soft shadow off unless saved on' (-not $c.layers[0].shadow -and $c.layers[1].shadow -and -not $c.layers[2].shadow)
$old = New-CrossConfig ([pscustomobject]@{ layers = @(@{ type = 'lines'; outline = @{ enabled = $true; width = 2 } }) })
Check 'an old save (no shadow flag) maps to a crisp outline' ($old.layers[0].outline.enabled -and $old.layers[0].outline.width -eq 2 -and -not $old.layers[0].shadow)
$sh = Import-CrossCode (Export-CrossCode (New-CrossConfig ([pscustomobject]@{ padMax = 14; padAim = 1; layers = @(@{ type = 'dot'; shadow = $true }) })))
Check 'share code carries the soft shadow (the look), not the personal stick values' ($sh.layers[0].shadow -and $sh.padMax -eq 8 -and $sh.padAim -eq 0)
$ds = New-DefaultSettings
Check 'settings: Centre on game window, no nudge by default' ($ds.crossCentreOn -eq 'game' -and $ds.crossNudgeX -eq 0 -and $ds.crossNudgeY -eq 0)

Write-Host "Crosshair: Follow Fortnite settings (synthetic files)" -ForegroundColor Cyan
Check 'settings: Follow Fortnite on, Override off by default' ($ds.crossFollowFortnite -eq $true -and $ds.crossPadOverride -eq $false)
$c = New-CrossConfig ([pscustomobject]@{ padMaxPct = 99999; padCalScale = -4 })
Check 'max offset share of the height clamped, none by default' ($c.padMaxPct -eq 2000 -and $c.padCalScale -eq 0 -and (New-CrossConfig $null).padMaxPct -eq 0)
function New-FnSav([double]$Dead, [double]$Ov, [double]$Scale, [string]$Mode) {
    [byte[]]((New-SavProp 'GamepadLookStickDeadZone' $Dead) + (New-SavProp 'TweakZoneOverlap' $Ov) + (New-SavProp 'TweakZoneScale' $Scale) +
        (New-SavTag 'CombatTweakZone' 'EnumProperty' @('EActiveCombatMode', 'ByteProperty') 0 (New-SavFStr "EActiveCombatMode::$Mode")))
}
[IO.File]::WriteAllBytes($sav, (New-FnSav 0.15 0.18 2.4 'All'))
$R = Read-FortnitePadValues $sav
$cfg = New-CrossConfig ([pscustomobject]@{ pad = $true; padZone = 50; padAim = 1; padInner = 3 })
$e = Get-CrossPadEffective $cfg $R $true $false '14:02'
Check "auto: tweak zone 33 %, always, max 0.72 % of the height from scale 2.4 ($($e.Zone), $($e.Aim), $($e.MaxPct))" ($e.Auto -and $e.Available -and $e.Zone -eq 33 -and $e.Aim -eq 0 -and $e.MaxPct -eq 72 -and $e.Scale100 -eq 240 -and $e.Pad)
Check "auto summary names dead zone, zone, when, read time: $($e.Summary)" ($e.Summary -match 'dead zone 15 %' -and $e.Summary -match 'Tweak zone 33 %' -and $e.Summary -match 'always' -and $e.Summary -match 'Read 14:02')
$e = Get-CrossPadEffective $cfg $R $true $true
Check 'Override: typed values used, Fortnite values still summarised' (-not $e.Auto -and $e.Zone -eq 50 -and $e.Aim -eq 1 -and $e.Summary -match 'Override')
$e = Get-CrossPadEffective $cfg $R $false $false
Check 'Follow off: typed values, no summary' (-not $e.Auto -and -not $e.Available -and $e.Zone -eq 50 -and $e.Summary -eq '')
$e = Get-CrossPadEffective $cfg $null $true $false
Check 'no Fortnite file (other game / not installed): typed values, one clear line' (-not $e.Auto -and -not $e.Available -and $e.Zone -eq 50 -and $e.Summary -match 'not found')
[IO.File]::WriteAllBytes($sav, (New-FnSav 0.10 0.05 4.8 'Aiming'))
$e = Get-CrossPadEffective $cfg (Read-FortnitePadValues $sav) $true $false
Check "auto: Fortnite changed -> zone 15 %, aiming only, scale 4.8 -> 1.44 % ($($e.Zone), $($e.Aim), $($e.MaxPct))" ($e.Auto -and $e.Zone -eq 15 -and $e.Aim -eq 1 -and $e.MaxPct -eq 144 -and $e.Summary -match 'while aiming')
$cal = New-CrossConfig ([pscustomobject]@{ pad = $true; padMaxPct = 100; padCalScale = 240; padSource = 2 })
$e = Get-CrossPadEffective $cal (Read-FortnitePadValues $sav) $true $false
Check "calibration (1.00 % matched at scale 2.4) follows Fortnite's new scale 4.8 -> 2.00 % ($($e.MaxPct))" ($e.MaxPct -eq 200)
$cal2 = New-CrossConfig ([pscustomobject]@{ pad = $true; padMaxPct = 90; padSource = 2 })
Check 'matched without a scale: kept as is' ((Get-CrossPadEffective $cal2 (Read-FortnitePadValues $sav) $true $false).MaxPct -eq 90)
[IO.File]::WriteAllBytes($sav, (New-FnSav 0.10 0.05 2.0 'None'))
$e = Get-CrossPadEffective $cfg (Read-FortnitePadValues $sav) $true $false
Check 'Tweak Zone off in Fortnite: the crosshair does not follow' ($e.Auto -and -not $e.Pad -and $e.Summary -match 'off in Fortnite')
[IO.File]::WriteAllBytes($sav, [byte[]](New-SavProp 'GamepadLookStickDeadZone' 0.2))
$e = Get-CrossPadEffective $cfg (Read-FortnitePadValues $sav) $true $false
Check "only a dead zone: zone 20 %, default scale 2.4 -> 0.72 % ($($e.Zone), $($e.MaxPct))" ($e.Auto -and $e.Zone -eq 20 -and $e.MaxPct -eq 72)
$cfgI = New-CrossConfig ([pscustomobject]@{ pad = $true; padInner = 30 })
Check 'drift never wider than the tweak zone' ((Get-CrossPadEffective $cfgI (Read-FortnitePadValues $sav) $true $false).Inner -eq 18)
$ini = Join-Path $zdir 'GameUserSettings.ini'
[IO.File]::WriteAllText($ini, "[/Script/FortniteGame.FortGameUserSettings]`r`nResolutionSizeX=1456`r`nResolutionSizeY=1080`r`nFullscreenMode=2`r`n")
$gs = Read-FortniteGameSize $ini
Check "game size from GameUserSettings.ini (read-only): $($gs.W)x$($gs.H) mode $($gs.Mode)" ($gs.W -eq 1456 -and $gs.H -eq 1080 -and $gs.Mode -eq 2)
[IO.File]::WriteAllText($ini, "ResolutionSizeX=12`r`nResolutionSizeY=x`r`n")
Check 'bad / missing game size -> nothing' ($null -eq (Read-FortniteGameSize $ini) -and $null -eq (Read-FortniteGameSize (Join-Path $zdir 'none.ini')))

Write-Host "Crosshair: calibration from Fortnite (stored per game size)" -ForegroundColor Cyan
Check 'settings: no calibration, weapon-key switch off by default' (@($ds.crossCal).Count -eq 0 -and $ds.crossSlotsOn -eq $false -and @($ds.crossSlots).Count -eq 0)
$cm = [pscustomobject]@{ w = 1920; h = 1080; maxPct = 80; zone = 30; inner = 2; exp100 = 150; smooth = 40; at = '2026-12-01 10:00' }
[IO.File]::WriteAllBytes($sav, (New-FnSav 0.15 0.18 2.4 'All'))
$e = Get-CrossPadEffective $cfg (Read-FortnitePadValues $sav) $true $false '' $null $cm
Check "calibration wins over the file: 0.80 %, zone 30, drift 2, curve 1.5, smoothing 40 ($($e.MaxPct), $($e.Zone), $($e.Inner), $($e.Exp100), $($e.Smooth))" ($e.Auto -and $e.Calibrated -and $e.MaxPct -eq 80 -and $e.Zone -eq 30 -and $e.Inner -eq 2 -and $e.Exp100 -eq 150 -and $e.Smooth -eq 40 -and $e.Summary -match 'Calibrated on screen \(1920x1080\)')
$e = Get-CrossPadEffective $cfg $null $true $false '' $null $cm
Check 'calibration without a Fortnite file: still used, said in one line' ($e.Available -and $e.Calibrated -and $e.MaxPct -eq 80 -and $e.Summary -match 'Fortnite settings not found')
$e = Get-CrossPadEffective $cfg $null $true $true '' $null $cm
Check 'calibration + Override: typed values' (-not $e.Calibrated -and $e.Zone -eq 50 -and $e.Summary -match 'Override')
$e = Get-CrossPadEffective $cfg $null $false $false '' $null $cm
Check 'calibration + Follow off: typed values' (-not $e.Available -and -not $e.Calibrated -and $e.Zone -eq 50)
$bad = [pscustomobject]@{ w = 1920; h = 1080; maxPct = 80; zone = 999; inner = -1; exp100 = 9000; smooth = 500 }
$e = Get-CrossPadEffective $cfg (Read-FortnitePadValues $sav) $true $false '' $null $bad
Check 'out-of-range measured values ignored (zone from the file, no curve / smoothing)' ($e.MaxPct -eq 80 -and $e.Zone -eq 33 -and $e.Exp100 -eq 0 -and $e.Smooth -eq -1)
$c1 = [pscustomobject]@{ w = 1920; h = 1080; maxPct = 70; at = '2026-12-01 10:00' }
$c2 = [pscustomobject]@{ w = 2560; h = 1440; maxPct = 75; at = '2026-12-02 10:00' }
$c3 = [pscustomobject]@{ w = 1920; h = 1080; maxPct = 72; at = '2026-12-03 10:00' }
$lst = Add-CrossCal (Add-CrossCal (Add-CrossCal @() $c1) $c2) $c3
Check 'a new calibration replaces the one of the same size' ($lst.Count -eq 2 -and (Get-CrossCalFor $lst 1920 1080).maxPct -eq 72)
Check 'same size first, else the latest one (share of the height scales)' ((Get-CrossCalFor $lst 2560 1440).maxPct -eq 75 -and (Get-CrossCalFor $lst 1280 720).maxPct -eq 72 -and $null -eq (Get-CrossCalFor @() 1920 1080))
$many = @(); foreach ($i in 1..12) { $many = Add-CrossCal $many ([pscustomobject]@{ w = 1000 + $i; h = 700; maxPct = $i; at = "$i" }) }
Check 'at most 8 game sizes kept' ($many.Count -eq 8 -and $many[-1].maxPct -eq 12)

Write-Host "Crosshair: Fortnite key bindings (read-only, synthetic file)" -ForegroundColor Cyan
Check 'Unreal key names: letters, F keys, num pad, mouse, wheel' ((ConvertFrom-UnrealKey 'Z').Vk -eq 0x5A -and (ConvertFrom-UnrealKey 'F5').Vk -eq 0x74 -and (ConvertFrom-UnrealKey 'NumPadThree').Label -eq 'Num 3' -and (ConvertFrom-UnrealKey 'NumPadThree').Vk -eq 0x63 -and (ConvertFrom-UnrealKey 'ThumbMouseButton').Vk -eq 5 -and (ConvertFrom-UnrealKey 'ThumbMouseButton').Mouse -and (ConvertFrom-UnrealKey 'MouseScrollUp').Wheel -and (ConvertFrom-UnrealKey 'MouseScrollUp').Vk -eq 0)
Check 'gamepad / None / empty -> no key' ($null -eq (ConvertFrom-UnrealKey 'Gamepad_FaceButton_Bottom') -and $null -eq (ConvertFrom-UnrealKey 'None') -and $null -eq (ConvertFrom-UnrealKey ''))
Check 'AZERTY number row: Ampersand = key 1, Hyphen = key 6 on AZERTY only' ((ConvertFrom-UnrealKey 'Ampersand').Vk -eq 0x31 -and (ConvertFrom-UnrealKey 'Hyphen' 'azerty').Vk -eq 0x36 -and (ConvertFrom-UnrealKey 'Hyphen').Vk -eq 0xBD -and (ConvertFrom-UnrealKey 'Apostrophe' 'azerty').Vk -eq 0x34)
Check 'unknown key name: shown cleaned, never watched' ((ConvertFrom-UnrealKey 'Foo-Bar!').Label -eq 'FooBar' -and (ConvertFrom-UnrealKey 'Foo-Bar!').Vk -eq 0)
function New-KeyRec([string]$Action, [string]$K1, [string]$K2, [single]$Scale = 1) {
    [byte[]]((New-SavTag 'ActionName' 'NameProperty' @() 0 (New-SavFStr $Action)) + (New-SavTag 'ActionGroup' 'EnumProperty' @('EFortInputActionGroup', 'ByteProperty') 0 (New-SavFStr 'EFortInputActionGroup::Max')) +
        (New-SavTag 'KeyName' 'NameProperty' @() 0 (New-SavFStr $K1)) + (New-SavTag 'KeyName' 'NameProperty' @() 0 (New-SavFStr $K2)) +
        (New-SavTag 'InputScale' 'FloatProperty' @() 0 ([BitConverter]::GetBytes($Scale))) + (New-SavTag 'bIsAxisMapping' 'BoolProperty' @() 0 ([byte[]]@())))
}
function New-KeySection([string]$Sub) { [byte[]]((New-SavFStr "ESubGame::$Sub") + (New-SavFStr 'UserActionBindings')) }
$keySav = [byte[]]($junk + (New-KeySection 'Invalid') +
    (New-KeyRec 'MoveForward' 'W' 'Up' 1) + (New-KeyRec 'MoveForward' 'S' 'Down' -1) + (New-KeyRec 'MoveRight' 'A' 'None' -1) + (New-KeyRec 'MoveRight' 'D' 'None' 1) +
    (New-KeyRec 'Jump' 'SpaceBar' 'None') + (New-KeyRec 'Fire' 'LeftMouseButton' 'None') + (New-KeyRec 'TogglePickAxe' 'F' 'None') + (New-KeyRec 'HotbarKey1' 'One' 'None') +
    (New-KeyRec 'HotbarKeyF1' 'ThumbMouseButton' 'None') + (New-KeyRec 'SwitchQuickbar' 'Q' 'None') + (New-KeyRec 'Use' 'MouseScrollUp' 'None') +
    (New-KeySection 'Athena') +
    (New-KeyRec 'MoveForward' 'Z' 'None' 1) + (New-KeyRec 'MoveRight' 'Q' 'None' -1) + (New-KeyRec 'HotbarKey1' 'Ampersand' 'None') + (New-KeyRec 'HotbarKey2' 'E_AccentAigu' 'None') +
    (New-KeyRec 'HotbarKey3' 'Quote' 'None') + (New-KeyRec 'HotbarKey4' 'Apostrophe' 'None') + (New-KeyRec 'TogglePickAxe' 'None' 'Gamepad_FaceButton_Left') +
    (New-KeyRec 'Jump' 'Gamepad_FaceButton_Bottom' 'SpaceBar') + (New-KeyRec 'HotbarKey5' 'Gamepad_DPad_Up' 'None') +
    (New-SavFStr 'CustomGamepadActionBindings') + (New-KeyRec 'Reload' 'R' 'None') + $junk)
$ksav = Join-Path $zdir 'ClientSettings-keys.Sav'; [IO.File]::WriteAllBytes($ksav, $keySav)
$kh = (Get-FileHash $ksav).Hash; $kt = (Get-Item $ksav).LastWriteTimeUtc
$kr = Read-FortniteKeyBindings $ksav
Check "keys: read, AZERTY found from forward Z / left Q ($($kr.Message))" ($kr.Ok -and $kr.Layout -eq 'azerty' -and $kr.Keys['forward'].Label -eq 'Z' -and $kr.Keys['left'].Label -eq 'Q')
Check 'keys: Battle Royale wins, defaults fill what it does not set (back S, right D)' ($kr.Keys['back'].Label -eq 'S' -and $kr.Keys['right'].Label -eq 'D' -and $kr.Keys['fire'].Vk -eq 1)
Check 'keys: a BR record with no keyboard key keeps the default (pickaxe F), gamepad keys skipped (jump Space)' ($kr.Keys['pickaxe'].Label -eq 'F' -and $kr.Keys['jump'].Vk -eq 0x20)
Check 'keys: AZERTY slots 1-4 = VK 1-4, wall = Mouse 4' ($kr.Keys['slot1'].Vk -eq 0x31 -and $kr.Keys['slot2'].Vk -eq 0x32 -and $kr.Keys['slot3'].Vk -eq 0x33 -and $kr.Keys['slot4'].Vk -eq 0x34 -and $kr.Keys['wall'].Vk -eq 5 -and $kr.Keys['wall'].Mouse)
Check 'keys: gamepad-only slot 5 and the custom gamepad list (Reload) are reported missing' (-not $kr.Keys.ContainsKey('slot5') -and -not $kr.Keys.ContainsKey('reload') -and $kr.Message -match 'Not found: .*Reload' -and $kr.Message -match 'Slot 5' -and $kr.Found.Count + $kr.Missing.Count -eq 28)
Check 'keys: the .sav is never written' ((Get-FileHash $ksav).Hash -eq $kh -and (Get-Item $ksav).LastWriteTimeUtc -eq $kt)
$sk = Get-FortniteSlotKeys $kr
Check 'slot keys: 5 entries, none where not bound' ($sk.Count -eq 5 -and $sk[0].Vk -eq 0x31 -and $null -eq $sk[4] -and (Get-FortniteSlotKeys $null).Count -eq 5)
$ok = Get-FortniteOverlayKeys $kr
Check "overlay keys: bound, watchable keys only, on a grid ($($ok.Count))" ($ok.Count -gt 8 -and @($ok | Where-Object { $_.Vk -le 0 }).Count -eq 0 -and @($ok | Where-Object { $_.Role -eq 'use' }).Count -eq 0 -and ($ok | Where-Object { $_.Role -eq 'forward' }).Col -eq 2 -and ($ok | Where-Object { $_.Role -eq 'slot1' }).Row -eq 0)
Check 'key lines for the list' ((Get-FortniteKeyLines $kr) -contains 'Forward: Z' -and (Get-FortniteKeyLines $null).Count -eq 0)
$kn = Read-FortniteKeyBindings (Join-Path $zdir 'none.Sav')
Check 'keys: no file -> one clear line, all 28 missing' (-not $kn.Ok -and $kn.Message -match 'not found' -and $kn.Missing.Count -eq 28)
[IO.File]::WriteAllBytes($ksav, [byte[]](1..300 | ForEach-Object { [byte](($_ * 53) % 256) }))
$kx = Read-FortniteKeyBindings $ksav
Check 'keys: random bytes -> not ok, no crash' (-not $kx.Ok -and $kx.Message -match 'No key bindings')

Write-Host "Crosshair: pictures in a backup" -ForegroundColor Cyan
$libB = @(Add-CrossLibraryItem @() 'Pic' (New-CrossConfig ([pscustomobject]@{ layers = @(@{ type = 'image'; path = $ia }, @{ type = 'lines' }) })))
$x = Export-CrossBackupImages $libB
Check 'backup: picture as base64, path replaced by a token' (@($x.Images).Count -eq 1 -and $x.Images[0].id -eq 'img:1' -and $x.Items[0].json -match 'img:1' -and $x.Items[0].json -notmatch 'cross-zip')
$rb = Read-CrossBackupImages $x.Items $x.Images
$bp = (ConvertFrom-Json $rb.Items[0].json).layers[0].path
Check 'backup read: nothing written yet, path points to the final file' ($rb.Ok -and $bp -match '\\crosshairs\\bk-[0-9a-f]{16}\.png$' -and -not (Test-Path $bp))
Save-CrossBackupImages $rb.Files
Check 'backup import: picture written once, same bytes' ((Test-Path $bp) -and (Get-FileHash $bp).Hash -eq (Get-FileHash $ia).Hash -and (New-CrossConfig (ConvertFrom-Json $rb.Items[0].json)).layers[0].path -eq $bp)
$badImg = @([pscustomobject]@{ id = 'img:1'; data = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes('MZ not a picture at all, sorry')) })
Check 'backup read: a fake picture refuses the pictures' (-not (Read-CrossBackupImages $x.Items $badImg).Ok)
Check 'backup read: bad ids / base64 refused' (-not (Read-CrossBackupImages $x.Items @([pscustomobject]@{ id = '..\x'; data = $x.Images[0].data })).Ok -and -not (Read-CrossBackupImages $x.Items @([pscustomobject]@{ id = 'img:1'; data = '!!!' })).Ok)

Write-Host "Crosshair studio: renderer, overlay, stick (separate process)" -ForegroundColor Cyan
$rw = Join-Path $tmp 'cross-render'; New-Item -ItemType Directory -Force $rw | Out-Null
$lines = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File (Join-Path $PSScriptRoot 'CrossRender-Tests.ps1') -Root $script:Root -Work $rw 2>&1 | ForEach-Object { [string]$_ })
$n = 0
foreach ($ln in $lines) {
    if ($ln -match '^ok (.+)$') { Check $Matches[1] $true; $n++ }
    elseif ($ln -match '^FAIL (.+)$') { Check $Matches[1] $false; $n++ }
}
if ($n -lt 20) { Check "renderer tests ran ($n results): $(($lines | Select-Object -Last 3) -join ' / ')" $false }
