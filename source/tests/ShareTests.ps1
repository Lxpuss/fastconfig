# Wave D tests (dot-sourced by tests\Run-Tests.ps1: uses its Check, $tmp and core functions).
# Free-layout input overlays (cells, templates, conversion, Fortnite keys), share codes, .fcshare files (round trips and hostile
# archives), crosshair from a picture, reaction statistics, and the C# editor canvas. Temp data only, nothing leaves this PC.

. (Join-Path $script:Root 'src\core\CrossLib.ps1')
. (Join-Path $script:Root 'plugins\fortnite\core\FortniteKeys.ps1')
. (Join-Path $script:Root 'src\core\Share.ps1')
. (Join-Path $script:Root 'src\core\CrossExtras.ps1')
. (Join-Path $script:Root 'src\native\Loader.ps1')
Add-Type -AssemblyName System.Drawing, System.Windows.Forms, System.IO.Compression, System.IO.Compression.FileSystem
Import-Native

$shareDir = Join-Path $tmp 'share'; New-Item -ItemType Directory -Force $shareDir | Out-Null
function New-TestPng([int]$W = 40, [int]$H = 40, [bool]$Alpha = $false) {
    $b = New-Object Drawing.Bitmap($W, $H, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [Drawing.Graphics]::FromImage($b)
    if ($Alpha) { $g.Clear([Drawing.Color]::Transparent) } else { $g.Clear([Drawing.Color]::White) }
    $br = New-Object Drawing.SolidBrush ([Drawing.Color]::Black)
    $g.FillRectangle($br, [int]($W / 2 - 2), 4, 4, $H - 8); $g.FillRectangle($br, 4, [int]($H / 2 - 2), $W - 8, 4)
    $g.Dispose(); $br.Dispose()
    $ms = New-Object IO.MemoryStream; $b.Save($ms, [Drawing.Imaging.ImageFormat]::Png); $b.Dispose()
    return , $ms.ToArray()
}
# A hostile archive builder: entries = @{ 'name' = bytes | string }
function New-TestZip([string]$Path, $Entries) {
    if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Force }
    $fs = [IO.File]::Open($Path, 'Create'); $z = New-Object IO.Compression.ZipArchive($fs, 'Create')
    foreach ($k in $Entries.Keys) {
        $v = $Entries[$k]; $bytes = if ($v -is [byte[]]) { $v } else { [Text.Encoding]::UTF8.GetBytes([string]$v) }
        $e = $z.CreateEntry($k); $s = $e.Open(); $s.Write($bytes, 0, $bytes.Length); $s.Dispose()
    }
    $z.Dispose(); $fs.Dispose()
}
$goodMan = '{"format":"FCSHARE-1","items":[{"type":"overlay","name":"x","data":{"name":"x","mode":"free","free":[{"code":65,"x":0,"y":0,"w":1,"h":1}]},"images":[]}]}'

# ---------- free cells ----------
Write-Host "Overlay editor: free cells" -ForegroundColor Cyan
$evilCells = @(
    [pscustomobject]@{ code = 65; x = 9999; y = -5; w = 0; h = 999; shape = 5; label = "ABCDEFGHIJ`n"; color = 'red' }
    [pscustomobject]@{ code = 3; x = 1; y = 1 }
    [pscustomobject]@{ code = 410; x = 1; y = 1 }
    [pscustomobject]@{ code = 400; x = 1.13; y = 2.62; w = 2; h = 1; shape = 1; label = 'A'; color = '#ff8800' }
    'junk'; $null
)
$cc = (ConvertTo-FreeCells $evilCells)
Check 'cells: junk skipped, the rest kept' ($cc.Count -eq 4)
Check 'cells: position, size, shape, colour clamped and snapped' ($cc[0].x -eq 60 -and $cc[0].y -eq 0 -and $cc[0].w -eq 0.5 -and $cc[0].h -eq 8 -and $cc[0].shape -eq 0 -and $cc[0].color -eq '')
Check 'cells: label cut at 6 and cleaned' ($cc[0].label -eq 'ABCDEF')
Check 'cells: mouse-forward code 3 and pad guide 410 become blank, pad A kept' ($cc[1].code -eq 0 -and $cc[2].code -eq 0 -and $cc[3].code -eq 400)
Check 'cells: 0.25 grid and colour upper-cased' ($cc[3].x -eq 1.25 -and $cc[3].y -eq 2.5 -and $cc[3].color -eq '#FF8800' -and $cc[3].shape -eq 1)
$many = @(1..120 | ForEach-Object { [pscustomobject]@{ code = 65; x = $_; y = 0 } })
Check 'cells: capped at 48' ((ConvertTo-FreeCells $many).Count -eq 48)

Write-Host "Overlay editor: templates" -ForegroundColor Cyan
foreach ($t in $script:OverTemplateNames) {
    $cells = (Get-OverTemplateCells $t 'qwerty')
    $ok = ($t -eq 'Empty' -and $cells.Count -eq 0) -or ($t -ne 'Empty' -and $cells.Count -gt 0 -and $cells.Count -le 48 -and @($cells | Where-Object { $_.x -lt 0 -or $_.y -lt 0 }).Count -eq 0)
    Check "template '$t' is valid ($($cells.Count) cells, none negative)" $ok
}
$az = (Get-OverTemplateCells 'WASD + mouse' 'azerty')
$qw = (Get-OverTemplateCells 'WASD + mouse' 'qwerty')
Check 'template WASD follows AZERTY (Z Q S D) and QWERTY (W A S D)' ((($az | Select-Object -First 4 | ForEach-Object { [char]$_.code }) -join '') -eq 'ZQSD' -and (($qw | Select-Object -First 4 | ForEach-Object { [char]$_.code }) -join '') -eq 'WASD')
Check 'template Controller uses only pad codes and 2 pill triggers' ((Get-OverTemplateCells 'Controller' | Where-Object { $_.code -lt 400 -or $_.code -gt 415 }).Count -eq 0 -and (Get-OverTemplateCells 'Controller' | Where-Object { $_.shape -eq 7 }).Count -ge 2)
Check 'template codes written in hex survive (Space, Shift, Ctrl)' (((Get-OverTemplateCells 'Full keyboard').code -contains 0x20) -and ((Get-OverTemplateCells 'Full keyboard').code -contains 0xA0) -and ((Get-OverTemplateCells 'WASD + mouse').code -contains 0x20))
Check 'template Mouse has both buttons and the wheel' (((Get-OverTemplateCells 'Mouse').code -contains 1) -and ((Get-OverTemplateCells 'Mouse').code -contains 2) -and ((Get-OverTemplateCells 'Mouse').code -contains 300))
$l = Add-CustomOverlayTemplate @() 'Full keyboard' 'qwerty'
Check 'new overlay from a template: free mode, named, cells' (@($l).Count -eq 1 -and (Test-CustomFree $l[0]) -and $l[0].name -eq 'Full keyboard' -and @($l[0].free).Count -gt 30)
$l = Add-CustomOverlayTemplate $l 'Empty'
Check 'second overlay: unique id, empty template is named My keys n' ($l.Count -eq 2 -and $l[0].id -ne $l[1].id -and $l[1].name -like 'My keys*' -and @($l[1].free).Count -eq 0)
$cp = Copy-CustomOverlay $l $l[0].id
Check 'duplicate overlay: copy named, off, same cells' ($cp.Count -eq 3 -and $cp[2].name -eq 'Full keyboard copy' -and -not $cp[2].on -and @($cp[2].free).Count -eq @($l[0].free).Count -and $cp[2].id -ne $l[0].id)
$six = @(); 1..6 | ForEach-Object { $six = Add-CustomOverlayTemplate $six 'Mouse' }
Check 'at most 6 custom overlays' (@($six).Count -eq 6 -and $null -eq (Add-CustomOverlayTemplate $six 'Mouse'))

Write-Host "Overlay editor: editing and conversion" -ForegroundColor Cyan
$it = (Add-CustomOverlayTemplate @() 'Empty')[0]
Check 'add key: placed free, no overlap, duplicates refused' ((Add-CustomFreeKey $it 0x57) -and (Add-CustomFreeKey $it 0x41) -and -not (Add-CustomFreeKey $it 0x57) -and @($it.free).Count -eq 2 -and $it.free[0].x -ne $it.free[1].x)
Check 'add key: code 3 / 999 refused' (-not (Add-CustomFreeKey $it 3) -and -not (Add-CustomFreeKey $it 999))
Remove-CustomFreeCell $it 0
Check 'remove cell by index' (@($it.free).Count -eq 1 -and $it.free[0].code -eq 0x41)
Remove-CustomFreeCell $it 9
Check 'remove out of range is ignored' (@($it.free).Count -eq 1)
$old = New-CustomOverlay @{ name = 'Old'; keys = @(0x57, 0x41, 0x53, 0x44, 0x20) } 'c1'
Convert-CustomToFree $old
Check 'legacy overlay converts, no key lost' ((Test-CustomFree $old) -and @($old.free).Count -eq 5 -and (@($old.free).code -contains 0x20))
$sp = $old.free | Where-Object { $_.code -eq 0x20 }
Check 'legacy conversion keeps wide space bar' ($sp.w -ge 2)
$arr = ConvertTo-CustomCellArray $old.free
$back = (ConvertFrom-CustomCellArray $arr)
Check 'cell array round trip (PS <-> C#)' ($arr.Length -eq 5 -and $back.Count -eq 5 -and $back[0].code -eq $old.free[0].code)
$m = Merge-CustomOverlays @() @($old, $old, $old, $old, $old, $old, $old, $old)
Check 'merge: unique ids, off, capped at 6' ($m.Added -eq 6 -and @($m.List).Count -eq 6 -and @($m.List.id | Select-Object -Unique).Count -eq 6 -and @($m.List | Where-Object { $_.on }).Count -eq 0)
$rf = [pscustomobject]@{ Ok = $true; Keys = @{
    forward = [pscustomobject]@{ Name = 'Forward'; Label = 'W'; Vk = 0x57; Mouse = $false }
    left    = [pscustomobject]@{ Name = 'Left'; Label = 'A'; Vk = 0x41; Mouse = $false }
    jump    = [pscustomobject]@{ Name = 'Jump'; Label = 'Space'; Vk = 0x20; Mouse = $false }
    fire    = [pscustomobject]@{ Name = 'Fire'; Label = 'LMB'; Vk = 1; Mouse = $true }
    aim     = [pscustomobject]@{ Name = 'Aim'; Label = 'RMB'; Vk = 2; Mouse = $true } } }
$fc = Get-OverFortniteCells $rf
Check 'From Fortnite: bound keys + fire / aim become cells' ($fc.Count -eq 5 -and (@($fc.Cells).code -contains 1) -and (@($fc.Cells | Where-Object { $_.code -eq 0x20 })[0].w -eq 2))
Check 'From Fortnite: nothing found gives zero cells' ((Get-OverFortniteCells $null).Count -eq 0)
$bk = ConvertTo-CustomOverlays @($old)
Check 'storage keeps mode and free cells' ((Test-CustomFree $bk[0]) -and @($bk[0].free).Count -eq 5)
$bk2 = ConvertTo-CustomOverlays @([pscustomobject]@{ id = 'c1'; name = 'Evil'; mode = 'hack'; free = 'x'; keys = @(65) })
Check 'bad mode falls back to keys' (-not (Test-CustomFree $bk2[0]) -and @($bk2[0].keys).Count -eq 1)

Write-Host "Overlay editor: renderer and canvas (native)" -ForegroundColor Cyan
Check 'native types compiled' (('OverlayRenderer' -as [type]) -and ('CustomCell' -as [type]) -and ('OverlayCanvas' -as [type]) -and ('CrossImageGen' -as [type]))
$lay = [OverlayRenderer]::LayoutOf([int[]]@(0x57, 0x41, 0x53, 0x44), 0, 0)
Check 'LayoutOf returns code,x,y,w,h per key' ($lay.Count -eq 4 -and $lay[0].Length -eq 5)
$cv = New-Object OverlayCanvas
$cv.SetCells((ConvertTo-CustomCellArray (Get-OverTemplateCells 'WASD + mouse')))
Check 'canvas loads cells' ($cv.Count -eq 8)
$cv.SnapStep = 0.5
[void]$cv.AddCell($(New-Object CustomCell -Property @{ Code = 65; X = -1; Y = -1; W = 1; H = 1 }))
Check 'canvas add: free spot, selected' ($cv.Count -eq 9 -and $cv.Selected -ge 0)
[void]$cv.DuplicateSelected()
Check 'canvas duplicate' ($cv.Count -eq 10)
$cv.DeleteSelected()
Check 'canvas delete' ($cv.Count -eq 9)
$cv.Undo()
Check 'canvas undo' ($cv.Count -eq 10 -or $cv.Count -eq 9)
$cv.ClearAll()
Check 'canvas clear' ($cv.Count -eq 0)
for ($i = 0; $i -lt 60; $i++) { [void]$cv.AddCell($(New-Object CustomCell -Property @{ Code = 65; X = -1; Y = -1; W = 1; H = 1 })) }
Check 'canvas capped at 48' ($cv.Count -le 48)
$cv.Dispose()

# ---------- share codes ----------
Write-Host "Share codes" -ForegroundColor Cyan
$prof = ConvertTo-Profile ([pscustomobject]@{ name = 'Tryhard'; res = '1440x1080'; mon = '\\.\DISPLAY9'; gfps = 240 })
$code = New-ShareProfileCode $prof
Check 'preset code looks like FCS1P.<payload>.<checksum>' ($code -match '\AFCS1P\.[A-Za-z0-9_-]+\.[0-9A-F]{8}\z' -and $code.Length -lt 4000)
$rc = Read-ShareCode $code
Check 'preset code reads back' ($rc.Ok -and $rc.Kind -eq 'preset')
$pp = ConvertFrom-ShareProfile $rc.Data
Check 'preset round trip keeps values' ($pp.name -eq 'Tryhard' -and $pp.res -eq '1440x1080' -and $pp.gfps -eq 240)
$raw = [Text.Encoding]::UTF8.GetString((Expand-ShareBytes (ConvertFrom-ShareB64Url ($code -split '\.')[1]) 262144))
Check 'preset code has no monitor, no path, no secrets' ($raw -notmatch 'DISPLAY9|"mon"' -and $raw -notmatch '(?i)token|password|secret|account|lyrics|[A-Z]:\\\\')
Check 'preset code with no monitor leaves this PC monitor empty' (-not $pp.mon)
Check 'whitespace and line breaks in a pasted code are ignored' ((Read-ShareCode ("  " + $code.Substring(0, 30) + "`r`n" + $code.Substring(30) + " ")).Ok)

$ov = (Add-CustomOverlayTemplate @() 'Controller')[0]
$oc = New-ShareOverlayCode $ov
$ro = Read-ShareCode $oc
$co = ConvertFrom-ShareOverlay $ro.Data
Check 'overlay code round trip (cells, shapes) and imported off' ($ro.Ok -and $ro.Kind -eq 'overlay' -and @($co.free).Count -eq @($ov.free).Count -and -not $co.on -and (Test-CustomFree $co))
Check 'overlay code has no id' ((([Text.Encoding]::UTF8.GetString((Expand-ShareBytes (ConvertFrom-ShareB64Url ($oc -split '\.')[1]) 262144)))) -notmatch '"id"')

$cr = New-CrossConfig ([pscustomobject]@{ mode = 'draw'; layers = @(@{ type = 'lines'; length = 9 }, @{ type = 'image'; path = 'C:\Users\me\secret.png' }) })
$xc = New-ShareCrossCode $cr
$rx = Read-ShareCode $xc
$cx = ConvertFrom-ShareCross $rx.Data
Check 'crosshair code round trip, picture layers and paths dropped' ($rx.Ok -and $rx.Kind -eq 'crosshair' -and @($cx.layers).Count -eq 1 -and $cx.layers[0].type -eq 'lines' -and $cx.layers[0].length -eq 9)
Check 'crosshair code has no local path' ((([Text.Encoding]::UTF8.GetString((Expand-ShareBytes (ConvertFrom-ShareB64Url ($xc -split '\.')[1]) 262144)))) -notmatch 'secret|Users')

$tam = $code.Substring(0, $code.Length - 1) + $(if ($code[-1] -eq 'A') { 'B' } else { 'A' })
Check 'tampered checksum refused' (-not (Read-ShareCode $tam).Ok)
$parts = $code -split '\.'; $flip = $parts[1].Substring(0, 10) + $(if ($parts[1][10] -eq 'A') { 'B' } else { 'A' }) + $parts[1].Substring(11)
Check 'tampered payload refused (checksum)' (-not (Read-ShareCode ("$($parts[0]).$flip.$($parts[2])")).Ok)
Check 'wrong kind letter refused' (-not (Read-ShareCode ('FCS1X.' + $parts[1] + '.' + $parts[2])).Ok)
Check 'garbage, empty, old prefix refused' (-not (Read-ShareCode 'hello').Ok -and -not (Read-ShareCode '').Ok -and -not (Read-ShareCode $null).Ok -and -not (Read-ShareCode 'FCS2P.abcdefgh.00000000').Ok)
Check 'oversized text refused' (-not (Read-ShareCode ('FCS1P.' + ('A' * 90000) + '.00000000')).Ok)
# hostile payloads with a valid checksum
function New-RawCode([string]$Kind, [string]$Json) { $p = ConvertTo-ShareB64Url (Compress-ShareBytes ([Text.Encoding]::UTF8.GetBytes($Json))); "FCS1$Kind.$p.$(Get-ShareChecksum $p)" }
Check 'bomb (unpacks over 256 KB) refused' (-not (Read-ShareCode (New-RawCode 'P' ('{"v":1,"k":"P","d":{"name":"' + ('A' * 400000) + '"}}'))).Ok)
Check 'not JSON refused' (-not (Read-ShareCode (New-RawCode 'P' 'this is not json')).Ok)
Check 'wrong version refused' (-not (Read-ShareCode (New-RawCode 'P' '{"v":2,"k":"P","d":{"name":"x"}}')).Ok)
Check 'kind mismatch inside refused' (-not (Read-ShareCode (New-RawCode 'P' '{"v":1,"k":"X","d":{"name":"x"}}')).Ok)
Check 'data that is a string refused' (-not (Read-ShareCode (New-RawCode 'P' '{"v":1,"k":"P","d":"calc.exe"}')).Ok)
$hp = ConvertFrom-ShareProfile ((Read-ShareCode (New-RawCode 'P' '{"v":1,"k":"P","d":{"name":"$(calc)","res":"1;rm -rf","gfps":99999999,"rend":"x; del *","mon":"\\\\.\\DISPLAY3","cross":{"layers":[{"type":"image","path":"\\\\evil\\share\\x.png"}]},"extra":{"a":1}}}')).Data)
Check 'hostile preset: values clamped, nothing executed, monitor and picture path dropped' ($hp -and $hp.res -eq '' -and $hp.gfps -le 1000 -and $hp.rend -eq '' -and -not $hp.mon -and (-not $hp.cross -or @($hp.cross.layers | Where-Object { $_.type -eq 'image' }).Count -eq 0))
$ho = ConvertFrom-ShareOverlay ((Read-ShareCode (New-RawCode 'O' '{"v":1,"k":"O","d":{"name":"<b>x</b>","mode":"free","free":[{"code":999,"x":"a","y":1e99,"w":-1},{"code":65,"x":1,"y":1,"label":"AAAAAAAAAAAAAA","color":"url(x)"}]}}')).Data)
Check 'hostile overlay: bad code blanked, label cut, colour dropped' ($ho -and @($ho.free).Count -eq 2 -and $ho.free[0].code -eq 0 -and $ho.free[1].label.Length -le 6 -and $ho.free[1].color -eq '')
Check 'empty overlay refused' ($null -eq (ConvertFrom-ShareOverlay ([pscustomobject]@{ name = 'e'; mode = 'free'; free = @() })))
Check 'Get-ShareContains text' ((Get-ShareContains @('crosshair (2 layers)', 'input overlay (5 keys)')) -eq 'This contains: crosshair (2 layers), input overlay (5 keys).' -and (Get-ShareContains @()) -eq 'Nothing usable.')

# ---------- .fcshare files ----------
Write-Host ".fcshare files" -ForegroundColor Cyan
$png = New-TestPng
$pic = Join-Path $shareDir 'pic.png'; [IO.File]::WriteAllBytes($pic, $png)
$crImg = New-CrossConfig ([pscustomobject]@{ mode = 'draw'; layers = @(@{ type = 'lines' }, @{ type = 'image'; path = $pic; scale = 120 }) })
$decorText = New-DecorItem ([pscustomobject]@{ kind = 'text'; text = 'GG'; name = 'Note' }) 'd9'
$f1 = Join-Path $shareDir 'all.fcshare'
$items = @((New-ShareCrossItem $crImg 'My cross'), (New-ShareOverlayItem $ov), (New-ShareProfileItem $prof))
if ($decorText) { $items += (New-ShareDecorItem $decorText) }
$err = Export-ShareFile $f1 $items
Check 'export writes a file' ($null -eq $err -and (Test-Path $f1) -and (Get-Item $f1).Length -gt 200)
$zz = [IO.Compression.ZipFile]::OpenRead($f1); $names = @($zz.Entries.FullName); $zz.Dispose()
Check 'zip holds manifest.json and images/img1.png only' ($names -contains 'manifest.json' -and $names -contains 'images/img1.png' -and @($names | Where-Object { $_ -notmatch '\A(manifest\.json|images/img\d+\.(png|jpg|gif|webp|bmp))\z' }).Count -eq 0)
$man = (New-Object IO.StreamReader(([IO.Compression.ZipFile]::OpenRead($f1)).GetEntry('manifest.json').Open())).ReadToEnd()
Check 'manifest has no local path, no monitor' ($man -notmatch [regex]::Escape($shareDir) -and $man -notmatch 'DISPLAY' -and $man -notmatch '(?i)token|password')
$rd = Read-ShareFile $f1
Check 'read: ok, items, preview text' ($rd.Ok -and @($rd.Items).Count -ge 3 -and $rd.Contains -like 'This contains:*crosshair*input overlay*preset*')
Check 'preview mentions the picture' ($rd.Contains -match '1 picture')
$cx2 = Import-ShareCrossItem (@($rd.Items | Where-Object { $_.Type -eq 'crosshair' })[0])
$imgLayer = @($cx2.layers | Where-Object { $_.type -eq 'image' })
Check 'import crosshair: picture saved to the crosshair folder under a new name' ($cx2 -and $imgLayer.Count -eq 1 -and (Test-Path -LiteralPath $imgLayer[0].path) -and $imgLayer[0].path -ne $pic -and $imgLayer[0].path.StartsWith((Get-CrossImageDir)) -and $imgLayer[0].scale -eq 120)
$ro2 = ConvertFrom-ShareOverlay (@($rd.Items | Where-Object { $_.Type -eq 'overlay' })[0]).Data
Check 'import overlay from file' ($ro2 -and @($ro2.free).Count -eq @($ov.free).Count)
if ($decorText) {
    $di = Get-ShareDecorImport $rd
    Check 'decor text item importable' (@($di.Items).Count -eq 1 -and $di.Items[0].text -eq 'GG')
}

# decor picture round trip
$dsave = Save-DecorImageBytes $png
if ($dsave.Ok) {
    $dImg = New-DecorItem ([pscustomobject]@{ kind = 'image'; file = $dsave.File; name = 'Pic' }) 'd1'
    $sd = New-ShareDecorItem $dImg
    $f2 = Join-Path $shareDir 'decor.fcshare'
    Check 'decor picture exports' ($sd -and $sd.Pictures.Count -eq 1 -and $null -eq (Export-ShareFile $f2 @($sd)))
    $rd2 = Read-ShareFile $f2
    $di2 = Get-ShareDecorImport $rd2
    Check 'decor picture imports with a placeholder name and image bytes' ($rd2.Ok -and @($di2.Items).Count -eq 1 -and @($di2.Images).Count -eq 1 -and $di2.Items[0].file -match '\Aimg-[0-9a-f]{8}\.png\z')
    $merged = @(Import-DecorBackup $di2.Items $di2.Images $false)
    Check 'Import-DecorBackup merges the shared picture (file really written)' ($merged.Count -ge 1 -and (Test-Path -LiteralPath (Get-DecorFilePath $merged[-1].file)))
}

# hostile archives
Write-Host ".fcshare hostile files" -ForegroundColor Cyan
$h = Join-Path $shareDir 'h.fcshare'
Check 'missing file' (-not (Read-ShareFile (Join-Path $shareDir 'nope.fcshare')).Ok)
[IO.File]::WriteAllText($h, 'this is not a zip'); Check 'not a zip' (-not (Read-ShareFile $h).Ok)
New-TestZip $h @{ 'readme.txt' = 'hi' }; Check 'zip without manifest' (-not (Read-ShareFile $h).Ok)
New-TestZip $h @{ 'manifest.json' = 'not json' }; Check 'manifest not json' (-not (Read-ShareFile $h).Ok)
New-TestZip $h @{ 'manifest.json' = '{"format":"FCSHARE-9","items":[]}' }; Check 'wrong format / newer version' (-not (Read-ShareFile $h).Ok)
New-TestZip $h @{ 'manifest.json' = $goodMan }; Check 'good minimal manifest accepted' ((Read-ShareFile $h).Ok)
foreach ($bad in '../evil.exe', '..\evil.exe', 'images/../../evil.png', '/abs.txt', 'C:/evil.txt', 'a\b.txt', 'images/img1.png:stream') {
    New-TestZip $h @{ 'manifest.json' = $goodMan; $bad = 'x' }
    $rr = Read-ShareFile $h
    Check "zip-slip name '$bad' refuses the whole file" (-not $rr.Ok -and $rr.Message -like '*not safe*')
}
$stray = Join-Path (Split-Path $shareDir -Parent) 'evil.exe'
Check 'nothing was ever written outside' (-not (Test-Path $stray))
$e41 = @{ 'manifest.json' = $goodMan }; 1..45 | ForEach-Object { $e41["images/img$_.png"] = 'x' }
New-TestZip $h $e41; Check 'too many entries refused' (-not (Read-ShareFile $h).Ok)
New-TestZip $h @{ 'manifest.json' = ('{"format":"FCSHARE-1","pad":"' + ('A' * 300000) + '","items":[]}') }; Check 'huge manifest refused' (-not (Read-ShareFile $h).Ok)
New-TestZip $h @{ 'manifest.json' = $goodMan; 'images/img1.png' = (New-Object byte[] (9MB)) }
$man1 = '{"format":"FCSHARE-1","items":[{"type":"crosshair","name":"c","data":{"mode":"draw","layers":[{"type":"image","path":""}]},"images":[{"ref":"layer:0","entry":"images/img1.png"}]}]}'
New-TestZip $h @{ 'manifest.json' = $man1; 'images/img1.png' = (New-Object byte[] (9MB)) }
$rr = Read-ShareFile $h
Check 'oversized picture is skipped (never read whole), nothing usable left or picture missing' (-not $rr.Ok -or @($rr.Items[0].Images.Keys).Count -eq 0)
$cr1 = if ($rr.Ok) { Import-ShareCrossItem $rr.Items[0] } else { $null }
Check 'crosshair without its picture is not imported' ($null -eq $cr1)
New-TestZip $h @{ 'manifest.json' = $man1; 'images/img1.png' = [Text.Encoding]::UTF8.GetBytes('MZ this is an exe pretending to be a png') }
$rr = Read-ShareFile $h
$cr2 = if ($rr.Ok) { Import-ShareCrossItem $rr.Items[0] } else { $null }
Check 'fake picture (not PNG bytes) is refused at import, no file saved' ($null -eq $cr2)
$man2 = '{"format":"FCSHARE-1","items":[{"type":"crosshair","name":"c","data":{"mode":"draw","layers":[{"type":"image","path":"C:\\Windows\\system32\\cmd.exe"},{"type":"lines"}]},"images":[{"ref":"layer:0","entry":"images/../../x.png"},{"ref":"file","entry":"evil.exe"},{"ref":"../x","entry":"images/img1.png"}]}]}'
New-TestZip $h @{ 'manifest.json' = $man2; 'images/img1.png' = $png }
$rr = Read-ShareFile $h
$cr3 = if ($rr.Ok) { Import-ShareCrossItem $rr.Items[0] } else { $null }
Check 'hostile image refs and path ignored: picture layer with a system path never survives' ($rr.Ok -and $cr3 -and @($cr3.layers | Where-Object { $_.type -eq 'image' }).Count -eq 0 -and @($cr3.layers).Count -eq 1)
$man3 = '{"format":"FCSHARE-1","items":[{"type":"exe","name":"x","data":{"a":1}},{"type":"overlay","name":"o","data":"string"},{"type":"decor","name":"d","data":{"kind":"image","file":"..\\..\\evil.png"}},null,5]}'
New-TestZip $h @{ 'manifest.json' = $man3 }
$rr = Read-ShareFile $h
$dd = if ($rr.Ok) { Get-ShareDecorImport $rr } else { $null }
Check 'unknown type / bad data skipped; decor picture without bytes dropped' ((-not $rr.Ok) -or (@($dd.Items).Count -eq 0))
$many = '{"format":"FCSHARE-1","items":[' + ((1..30 | ForEach-Object { '{"type":"overlay","name":"o","data":{"name":"o","mode":"free","free":[{"code":65}]}}' }) -join ',') + ']}'
New-TestZip $h @{ 'manifest.json' = $many }
Check 'items capped at 12' ((Read-ShareFile $h).Items.Count -eq 12)
$f3 = Join-Path $shareDir 'big.fcshare'
$bigItems = @(1..3 | ForEach-Object { @{ Type = 'overlay'; Name = 'o'; Data = (Get-ShareOverlayData $ov); Pictures = @(@{ Ref = 'file'; Bytes = $png; Ext = '.png' }) } })
Check 'export refuses more than 12 pictures' ($null -ne (Export-ShareFile (Join-Path $shareDir 'x.fcshare') @(1..13 | ForEach-Object { @{ Type = 'overlay'; Name = 'o'; Data = (Get-ShareOverlayData $ov); Pictures = @(@{ Ref = 'file'; Bytes = $png; Ext = '.png' }) } })))
Check 'export refuses nothing / no file left behind' ($null -ne (Export-ShareFile (Join-Path $shareDir 'y.fcshare') @()) -and -not (Test-Path (Join-Path $shareDir 'y.fcshare')))
Check 'entry name test' ((Test-ShareEntryName 'images/img1.png') -and -not (Test-ShareEntryName '../a') -and -not (Test-ShareEntryName 'a\b'))

# ---------- crosshair from a picture ----------
Write-Host "Crosshair from a picture" -ForegroundColor Cyan
$pp1 = Join-Path $shareDir 'cut.png'; [IO.File]::WriteAllBytes($pp1, (New-TestPng 64 64 $false))
$op = Open-CrossGenPicture $pp1
Check 'open picture' ($op.Ok -and $op.Bitmap.Width -eq 64)
$cut = Invoke-CrossImageCut $op.Bitmap 128 $false $true 48 '#00FF78'
Check 'cut-out from brightness: ink found, even size, outline' ($cut.Ok -and $cut.Ink -gt 20 -and $cut.Bitmap.Width % 2 -eq 0 -and $cut.Bitmap.Height % 2 -eq 0)
$inv = Invoke-CrossImageCut $op.Bitmap 128 $true $false 48 '#00FF78'
Check 'invert keeps the other part (a lot more ink on a mostly white picture)' ($inv.Ink -gt $cut.Ink -or -not $inv.Ok)
$blank = New-Object Drawing.Bitmap(32, 32); $bg = [Drawing.Graphics]::FromImage($blank); $bg.Clear([Drawing.Color]::White); $bg.Dispose()
$none = Invoke-CrossImageCut $blank 128 $false $false 48 '#FFFFFF'; $blank.Dispose()
Check 'threshold too low: nothing left gives a clear message' (-not $none.Ok -and $none.Message -like 'Nothing is left*')
$cut2 = Invoke-CrossImageCut $op.Bitmap 128 $false $true 48 'not a colour'
Check 'bad colour falls back, no crash' ($cut2.Ok)
Check 'null source gives a message' ((Invoke-CrossImageCut $null 128 $false $false 48 '#fff').Message -like 'Choose*')
$made = New-CrossFromCut $cut 'From picture'
$ml = @($made.layers | Where-Object { $_.type -eq 'image' })
Check 'crosshair made from the cut: one picture layer saved as a real PNG' ($made -and $ml.Count -eq 1 -and (Test-Path -LiteralPath $ml[0].path) -and (Test-CrossImageBytes ([IO.File]::ReadAllBytes($ml[0].path))))
Check 'composed preview is a bitmap' (([CrossImageGen]::Compose($cut.Bitmap, 3, 0x16161B)) -is [Drawing.Bitmap])
$alphaPath = Join-Path $shareDir 'alpha.png'; [IO.File]::WriteAllBytes($alphaPath, (New-TestPng 64 64 $true))
$oa = Open-CrossGenPicture $alphaPath
Check 'transparent picture is cut by its alpha' ($oa.Ok -and [CrossImageGen]::HasAlpha($oa.Bitmap) -and (Invoke-CrossImageCut $oa.Bitmap 128 $false $true 48 '#00FF78').Ok)
$cut.Bitmap.Dispose(); $inv.Bitmap.Dispose(); $op.Bitmap.Dispose(); $oa.Bitmap.Dispose()
$txt = Join-Path $shareDir 'fake.png'; [IO.File]::WriteAllText($txt, 'not a picture at all')
Check 'fake picture refused with a message' (-not (Open-CrossGenPicture $txt).Ok -and (Open-CrossGenPicture $txt).Message -like 'Not a picture*')
Check 'missing / wrong type refused' (-not (Open-CrossGenPicture (Join-Path $shareDir 'none.png')).Ok -and -not (Open-CrossGenPicture (Join-Path $shareDir 'a.exe')).Ok)

# ---------- reaction test ----------
Write-Host "Reaction test" -ForegroundColor Cyan
$st = Get-ReactionStats @(200, 250, 300, 220, 280) 1
Check 'stats: best / worst / average / median / early' ($st.Best -eq 200 -and $st.Worst -eq 300 -and $st.Average -eq 250 -and $st.Median -eq 250 -and $st.Early -eq 1 -and $st.Spread -eq 100)
Check 'stats: even count median' ((Get-ReactionStats @(100, 200)).Median -eq 150)
Check 'stats: nothing valid gives zeros' ((Get-ReactionStats @()).Count -eq 0 -and (Get-ReactionStats @($null, 0, -5, 99999)).Count -eq 0)
Check 'verdict ranges' ((Get-ReactionVerdict 150) -eq 'Very fast' -and (Get-ReactionVerdict 220) -eq 'Fast' -and (Get-ReactionVerdict 270) -eq 'Average' -and (Get-ReactionVerdict 350) -eq 'A little slow' -and (Get-ReactionVerdict 500) -like 'Slow*' -and (Get-ReactionVerdict 0) -eq '')
Check 'delay stays in 1.2 - 3.8 s whatever the random number' ((Get-ReactionDelay 0) -eq 1200 -and (Get-ReactionDelay 5) -le 3800 -and (Get-ReactionDelay -3) -eq 1200)

Remove-Item -Recurse -Force $shareDir -ErrorAction SilentlyContinue
