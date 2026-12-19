# Decor module (src\core\Decor.ps1, src\ui\DecorOverlay.cs) and the notice cards (src\ui\QuickMenu.cs NoticeCard /
# QuickOsd, Controls.cs Toast). Dot-sourced by Run-Tests.ps1: model in this process, pictures / drawing / windows in a
# separate STA process (test pictures are drawn there, never downloaded; no window is ever shown).
Write-Host "Decor: items, pictures, text, windows; notice cards" -ForegroundColor Cyan
$keepDecor = @($script:Store.settings.decorItems)

# ---------- model: hostile data is rebuilt and clamped ----------
$hostile = @(
    [pscustomobject]@{ kind = 'image'; file = '..\..\Windows\evil.png' },
    [pscustomobject]@{ kind = 'exe'; file = 'img-0123456789abcdef.png' },
    'text',
    42,
    [pscustomobject]@{ id = 'd3'; kind = 'text'; text = "  hi`n`tthere  "; scale = 9999; alpha = -5; rot = 999; x = 'abc'; y = 1e30; show = 'BAD'; bold = 'false'; color = 'red'; outline = 99; font = 'Arial;del *'; on = 'yes' },
    [pscustomobject]@{ id = 'd3'; kind = 'image'; file = 'img-0123456789abcdef.gif'; frames = 100000; w = -4 },
    @{ kind = 'text'; text = ('x' * 500); name = ('n' * 99); color = '#00ff78'; font = 'Segoe UI Black'; show = 'Playing' }
)
$cl = @(ConvertTo-DecorItems $hostile)
Check "hostile items: bad kinds / paths / values dropped, 3 kept ($($cl.Count))" ($cl.Count -eq 3)
$t = $cl[0]
Check 'text item clamped: scale 400, alpha 10, rot 180, x 500, y 1000, show always, bold false' ($t.id -eq 'd3' -and $t.scale -eq 400 -and $t.alpha -eq 10 -and $t.rot -eq 180 -and $t.x -eq 500 -and $t.y -eq 1000 -and $t.show -eq 'always' -and $t.bold -eq $false)
Check "text item cleaned: lines kept (tabs / spaces cleaned), colour / font / outline safe ('$($t.text)' $($t.color) '$($t.font)' $($t.outline) $($t.on))" ($t.text -eq "hi`nthere" -and $t.color -eq '#FFFFFF' -and $t.font -eq 'Inter' -and $t.outline -eq 8 -and $t.on -eq $true)
Check 'duplicate id gets a free one, picture frames capped' ($cl[1].id -ne 'd3' -and $cl[1].frames -eq $script:DecorMaxFrames -and $cl[1].w -eq 0)
Check 'long text / name capped (60 / 24), colour kept upper-case, font kept, show case-insensitive' ($cl[2].text.Length -eq 60 -and $cl[2].name.Length -eq 24 -and $cl[2].color -eq '#00FF78' -and $cl[2].font -eq 'Segoe UI Black' -and $cl[2].show -eq 'playing')
Check 'not a list: nothing' (@(ConvertTo-DecorItems 'x').Count -eq 0 -and @(ConvertTo-DecorItems $null).Count -eq 0 -and @(ConvertTo-DecorItems 7).Count -eq 0)
$many = @(1..30 | ForEach-Object { [pscustomobject]@{ kind = 'text'; text = "t$_" } })
$m12 = @(ConvertTo-DecorItems $many)
Check "at most 12 items with ids d1..d12 ($($m12.Count))" ($m12.Count -eq 12 -and (@($m12 | ForEach-Object { $_.id } | Sort-Object -Unique)).Count -eq 12)
Check 'file names: only our own copies' ((Test-DecorFileName 'img-0123456789abcdef.png') -and (Test-DecorFileName 'img-abcdef01.gif') -and -not (Test-DecorFileName 'img-0123456789abcdef.png.exe') -and -not (Test-DecorFileName '..\img-0123456789abcdef.png') -and -not (Test-DecorFileName 'img-ZZ23456789abcdef.png') -and -not (Test-DecorFileName 'img-0123456789abcdef.webp') -and -not (Get-DecorFilePath 'C:\x.png'))

# add / remove, default spots on the right side
$l = @()
foreach ($i in 1..12) { $l = @(Add-DecorItem $l 'text' @{ text = "n$i" }) }
Check 'add: 12 items, the 13th refused' ($l.Count -eq 12 -and $null -eq (Add-DecorItem $l 'text'))
Check 'new items land on the sides, away from the centre, each at its own spot' ($l[0].x -eq 30 -and $l[1].x -eq 970 -and (@($l[0..5] | ForEach-Object { "$($_.x),$($_.y)" } | Sort-Object -Unique)).Count -eq 6 -and @($l | Where-Object { $_.x -gt 300 -and $_.x -lt 700 -and $_.y -gt 300 -and $_.y -lt 700 }).Count -eq 0)
# default slots: stats, Now playing, controller overlay, WASD and Decor items never start on top of each other
$resv = @(Get-OverlayReserved)
$npc = ConvertTo-NowPlayingConfig $null
$npSlot = @{ tl = @(0, 0); tr = @(1000, 0); bl = @(0, 1000); br = @(1000, 1000); tc = @(500, 0); bc = @(500, 1000) }[[string]$npc.anchor]
$stc = New-StatsConfig $null
$padD = $script:OverDefaults.pad; $wasdD = $script:OverDefaults.wasd
$slots = @(@('stats', $stc.x, $stc.y, 150, 140), @('nowplaying', $npSlot[0], $npSlot[1], 200, 120), @('pad', $padD.x, $padD.y, 150, 100), @('wasd', $wasdD.x, $wasdD.y, 150, 100))
$clash = @(); for ($i = 0; $i -lt $slots.Count; $i++) { for ($j = $i + 1; $j -lt $slots.Count; $j++) { $a1 = $slots[$i]; $b1 = $slots[$j]; if ([Math]::Abs($a1[1] - $b1[1]) -lt ($a1[3] + $b1[3]) / 2 -and [Math]::Abs($a1[2] - $b1[2]) -lt ($a1[4] + $b1[4]) / 2) { $clash += "$($a1[0])/$($b1[0])" } } }
Check "default slots: stats, Now playing, pad and WASD overlays do not overlap ($($clash -join ','))" ($clash.Count -eq 0 -and $resv.Count -ge 3)
Check 'default slots: the 12 Decor spots avoid the crosshair, stats, Now playing and the pad / WASD overlays' (@($script:DecorSpots | Where-Object { -not (Test-SpotFree $_[0] $_[1] (@($resv) + @(@(0, 0, 150, 140), @(500, 0, 200, 120), @(985, 930, 150, 100), @(15, 930, 150, 100)))) }).Count -eq 0)
$busy = @(Add-DecorItem @() 'text'); $busy = @(Add-DecorItem $busy 'text'); $busy[1].x = $busy[0].x; $busy[1].y = $busy[0].y; $nx = @(Add-DecorItem $busy 'text')[-1]
Check 'new item: not dropped on another item' ([Math]::Abs($nx.x - $busy[0].x) -ge 110 -or [Math]::Abs($nx.y - $busy[0].y) -ge 90)
$l = @(Remove-DecorItem $l 'd5')
Check 'remove: freed id reused' ($l.Count -eq 11 -and (Get-DecorFreeId $l) -eq 'd5' -and (@(Add-DecorItem $l 'text')[-1].id) -eq 'd5')
Check 'unknown kind cannot be added' ($null -eq (Add-DecorItem @() 'video'))
Check 'picture without a valid copy cannot be added' ($null -eq (Add-DecorItem @() 'image' @{ file = 'C:\Users\x\a.png' }))

# when an item is on screen
$it = New-DecorItem @{ kind = 'text'; show = 'always' } 'd1'
$ip = New-DecorItem @{ kind = 'text'; show = 'playing' } 'd2'
$ih = New-DecorItem @{ kind = 'text'; show = 'hotkey' } 'd3'
$io = New-DecorItem @{ kind = 'text'; on = $false } 'd4'
$st = @((Get-DecorState $it $true $false $false), (Get-DecorState $it $false $true $true), (Get-DecorState $ip $true $false $false), (Get-DecorState $ip $true $true $false), (Get-DecorState $ih $true $true $false), (Get-DecorState $ih $true $false $true), (Get-DecorState $io $true $true $true)) -join ','
Check "states: always / module off / waiting / playing / hotkey / toggled / off ($st)" ($st -eq 'Shown,Off,Waiting,Shown,Hotkey,Shown,Off')
Check 'start size of a big picture: long side about 360 px' (-not (Get-Command Get-DecorStartScale -ErrorAction SilentlyContinue) -or ((Get-DecorStartScale 4096 100) -eq 10 -and (Get-DecorStartScale 200 100) -eq 100))

# settings: data.json with junk is cleaned when loaded
$ms = Merge-Settings ([pscustomobject]@{ decorItems = @([pscustomobject]@{ kind = 'text'; text = 'ok'; alpha = 500 }, 'junk', [pscustomobject]@{ kind = 'image'; file = 'C:\evil.png' }) })
Check 'data.json: decor items rebuilt on load' (@($ms.decorItems).Count -eq 1 -and @($ms.decorItems)[0].alpha -eq 100)
Check 'settings: decorItems declared (kept by Merge-Settings)' ($null -ne (New-DefaultSettings).PSObject.Properties['decorItems'])
# text look / picture / effects fields: defaults (pill, shadow, animations off), clamping, lines, duplicate, font lists
$d = New-DecorItem @{ kind = 'text'; text = "a

b
c
d
e
" } 'd1'
Check "text: at most 4 lines, empty lines inside kept ('$($d.text -replace "`n", '|')')" ($d.text -eq "a`n`nb`nc" -and $d.name -eq 'a')
Check 'new look fields off by default (pill, shadow, gradient, animations, live, lock, tint, border)' (-not $d.pill -and -not $d.shadow -and -not $d.gradient -and $d.enter -eq 'none' -and $d.idle -eq 'none' -and $d.live -eq 'none' -and -not $d.locked -and $d.tintAmt -eq 0 -and $d.border -eq 0 -and $d.align -eq 'center' -and $d.gifSpeed -eq 100)
$h = New-DecorItem @{ kind = 'text'; spacing = 999; lineSpacing = 1; gradAngle = 720; pillAlpha = 0; enter = 'EXPLODE'; idle = 'Rainbow'; live = 'fps'; align = 'RIGHT'; color2 = 'blue'; mask = 'star'; gifSpeed = 9000 } 'd2'
Check 'new fields clamped / checked' ($h.spacing -eq 40 -and $h.lineSpacing -eq 60 -and $h.gradAngle -eq 359 -and $h.pillAlpha -eq 10 -and $h.enter -eq 'none' -and $h.idle -eq 'rainbow' -and $h.live -eq 'fps' -and $h.align -eq 'right' -and $h.color2 -eq '#00D9FF' -and $h.mask -eq 'none' -and $h.gifSpeed -eq 400)
$lm = New-DecorItem @{ kind = 'text'; live = 'Countdown'; liveSecs = 1 } 'd2'; $lm2 = New-DecorItem @{ kind = 'text'; live = 'STOPWATCH'; liveSecs = 99999 } 'd3'; $lm3 = New-DecorItem @{ kind = 'text'; live = 'sundial' } 'd4'
Check "stopwatch / countdown: modes known, length 5 s .. 99:59, default 5:00 ($($lm.live) $($lm.liveSecs) $($lm2.live) $($lm2.liveSecs) $($lm3.live) $($lm3.liveSecs))" ($lm.live -eq 'countdown' -and $lm.liveSecs -eq 5 -and $lm2.live -eq 'stopwatch' -and $lm2.liveSecs -eq 5999 -and $lm3.live -eq 'none' -and $lm3.liveSecs -eq 300 -and $script:DecorLiveModes -contains 'stopwatch')
Check 'Decor segment names fit three equal parts ("While playing", no clipped "Only while playing")' ($script:DecorShowNames[1] -eq 'While playing')
$dl = @(Add-DecorItem @() 'text' @{ text = 'dup me'; locked = $true; x = 990 })
$dl2 = @(Copy-DecorItem $dl 'd1')
Check 'duplicate: new id, same look, unlocked, a little lower right, named copy' ($dl2.Count -eq 2 -and $dl2[1].id -eq 'd2' -and $dl2[1].text -eq 'dup me' -and -not $dl2[1].locked -and $dl2[1].x -eq 1000 -and $dl2[1].name -eq 'dup me copy')
Check 'font lists: clean names only, unique, capped' ((@(ConvertTo-DecorFontList @('Arial', 'arial', 'Bad;name', 7, 'Segoe UI') 30) -join ',') -eq 'Arial,Segoe UI' -and @(ConvertTo-DecorFontList @(1..50 | ForEach-Object { "F$_" }) 8).Count -eq 8)
Check 'settings: decorFontFav / decorFontRecent declared' ($null -ne (New-DefaultSettings).PSObject.Properties['decorFontFav'] -and $null -ne (New-DefaultSettings).PSObject.Properties['decorFontRecent'])

# pictures checked from their bytes (core process: no decoder loaded -> refused, never trusted)
$fakeExe = [byte[]](@(0x4D, 0x5A) + @(0) * 40)
Check 'bytes: an .exe is not a picture' (-not (Test-DecorImageBytes $fakeExe).Ok -and $null -eq (Get-DecorImageFormat $fakeExe))
Check 'bytes: formats from signatures' ((Get-DecorImageFormat ([byte[]](0x89, 0x50, 0x4E, 0x47, 0, 0, 0, 0, 0, 0, 0, 0))) -eq 'png' -and (Get-DecorImageFormat ([byte[]](0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0, 0, 0, 0, 0, 0))) -eq 'gif' -and (Get-DecorImageFormat ([byte[]](0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50))) -eq 'webp')
$big = Join-Path $tmp 'decor-big.png'; $fs = [IO.File]::Create($big); $fs.SetLength(9MB); $fs.Dispose()
Check "import: a 9 MB file is refused before being read ($((Import-DecorPicture $big).Message))" (-not (Import-DecorPicture $big).Ok -and (Import-DecorPicture $big).Message -match '8 MB')
Check 'import: missing file' ((Import-DecorPicture (Join-Path $tmp 'nope.png')).Message -eq 'File not found')

# backup: pictures part is strict
$imgs = @(ConvertTo-DecorBackupImages @(
    [pscustomobject]@{ file = '..\x.png'; data = 'iVBORw0KGgo=' },
    [pscustomobject]@{ file = 'img-0123456789abcdef.png'; data = 'not base64!' },
    [pscustomobject]@{ file = 'img-0123456789abcdef.gif'; data = [Convert]::ToBase64String([byte[]](0x89, 0x50, 0x4E, 0x47, 0, 0, 0, 0, 0, 0, 0, 0)) },
    [pscustomobject]@{ file = 'img-0123456789abcdef.png'; data = [Convert]::ToBase64String([byte[]](0x89, 0x50, 0x4E, 0x47, 0, 0, 0, 0, 0, 0, 0, 0)) },
    'junk'))
Check "backup pictures: bad name / base64 / name not matching the content skipped ($($imgs.Count))" ($imgs.Count -eq 1 -and $imgs[0].File -eq 'img-0123456789abcdef.png')
$script:Store.settings.decorItems = @(Add-DecorItem @() 'text' @{ text = 'mine' })
$merged = @(Import-DecorBackup @(New-DecorItem @{ kind = 'text'; text = 'mine' } 'd1'; New-DecorItem @{ kind = 'text'; text = 'theirs' } 'd1'; New-DecorItem @{ kind = 'image'; file = 'img-0123456789abcdef.png' } 'd2') @() $false)
Check "backup merge: same text skipped, new text added, picture without its file dropped ($(@($merged | ForEach-Object { $_.text }) -join ','))" ($merged.Count -eq 2 -and $merged[1].text -eq 'theirs' -and $merged[1].id -eq 'd2')
$repl = @(Import-DecorBackup @(New-DecorItem @{ kind = 'text'; text = 'only' } 'd7') @() $true)
Check 'backup replace: the file''s items' ($repl.Count -eq 1 -and $repl[0].text -eq 'only' -and $repl[0].id -eq 'd7')
$sum = Format-BackupSummary ([pscustomobject]@{ Presets = @(); CrossLibrary = @(); KeyPresets = @(); PadTune = $null; PadHistory = @(); CustomOverlays = @(); StatsOverlay = $null; SessionOverlay = $null; DecorItems = @(1, 2) })
Check "backup summary names decor items ($sum)" ($sum -match '2 decor items')

# ---------- pictures, drawing, windows, notices: separate STA process ----------
Write-Host "Decor: pictures and windows (separate process, nothing shown)" -ForegroundColor Cyan
$dw = Join-Path $tmp 'decor-views'; New-Item -ItemType Directory -Force $dw | Out-Null
$dv = Join-Path $tmp 'decor-views.ps1'
@'
param($Root, $Work)
. (Join-Path $Root 'src\core\Paths.ps1')   # Tx
$ErrorActionPreference = 'Stop'
$loader = [IO.File]::ReadAllText((Join-Path $Root 'src\native\Loader.ps1'))
$files = @([regex]::Matches($loader, "'(src\\[\w\\]+\.cs)'") | ForEach-Object { Join-Path $Root $_.Groups[1].Value })
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -Path $files -ReferencedAssemblies 'System.Windows.Forms','System.Drawing' -ErrorAction Stop
$script:App = @{ DataDir = (Join-Path $Work 'data') }
function Write-Log { }
. (Join-Path $Root 'src\core\Decor.ps1')
$out = [ordered]@{}
$D = 'System.Drawing'
# test pictures: PNG (left half red, right half transparent), JPG, animated GIF (5 frames), too wide PNG, fake PNG
$b = New-Object Drawing.Bitmap 64, 48, ([Drawing.Imaging.PixelFormat]::Format32bppArgb)
for ($x = 0; $x -lt 32; $x++) { for ($y = 0; $y -lt 48; $y++) { $b.SetPixel($x, $y, [Drawing.Color]::FromArgb(255, 255, 0, 0)) } }
$png = Join-Path $Work 'half.png'; $b.Save($png, [Drawing.Imaging.ImageFormat]::Png); $b.Dispose()
$b = New-Object Drawing.Bitmap 300, 200; $g = [Drawing.Graphics]::FromImage($b); $g.Clear([Drawing.Color]::SteelBlue); $g.Dispose()
$jpg = Join-Path $Work 'photo.jpg'; $b.Save($jpg, [Drawing.Imaging.ImageFormat]::Jpeg); $b.Dispose()
. (Join-Path $Root 'src\app\DecorPage.ps1')   # New-DecorTestGif (function definitions only)
$frames = @(foreach ($i in 0..4) { $fb = New-Object Drawing.Bitmap 40, 40; $g = [Drawing.Graphics]::FromImage($fb); $g.Clear([Drawing.Color]::FromArgb(255, 40 * $i, 20, 200)); $g.Dispose(); $fb })
$gif = Join-Path $Work 'anim.gif'; New-DecorTestGif $frames 8 $gif
$b = New-Object Drawing.Bitmap 4100, 4; $wide = Join-Path $Work 'wide.png'; $b.Save($wide, [Drawing.Imaging.ImageFormat]::Png); $b.Dispose()
$fake = Join-Path $Work 'fake.png'; [IO.File]::WriteAllBytes($fake, [byte[]](@(0x89, 0x50, 0x4E, 0x47) + @(1..60)))
$txt = Join-Path $Work 'note.png'; [IO.File]::WriteAllText($txt, 'hello this is not a picture at all')

$rp = Import-DecorPicture $png; $rj = Import-DecorPicture $jpg; $rg = Import-DecorPicture $gif
$out.import = "$($rp.Ok)/$($rp.Format)/$($rp.W)x$($rp.H) $($rj.Ok)/$($rj.Format) $($rg.Ok)/$($rg.Format)/$($rg.Frames)"
$out.refused = "$((Import-DecorPicture $wide).Message)|$((Import-DecorPicture $fake).Message)|$((Import-DecorPicture $txt).Message)"
$rp2 = Import-DecorPicture $png
$dir = Get-DecorDir
$out.copy = "$($rp.File -eq $rp2.File) $(@(Get-ChildItem $dir).Count) $(Test-DecorFileName $rp.File) $((Get-Item (Join-Path $dir $rp.File)).Length -eq (Get-Item $png).Length)"
$l = @(Add-DecorItem @() 'image' @{ file = $rp.File }); $l = @(Add-DecorItem $l 'image' @{ file = $rg.File })
$out.cleanup = "$(Remove-DecorUnusedFiles $l) $(@(Get-ChildItem $dir).Count)"

# decoding
$di = [DecorImage]::FromFile((Join-Path $dir $rg.File), 8MB)
$out.gif = "$($di.Frames) $($di.Delays[0]) $($di.Format)"
$di.Dispose()
# renderer: size, scale, rotation, transparency kept, a still picture drawn once
$r = New-Object DecorRenderer; $r.Img = [DecorImage]::FromFile((Join-Path $dir $rp.File), 8MB)
$s1 = $r.PixelSize; $r.Scale = 200; $r.Invalidate(); $s2 = $r.PixelSize; $r.Rot = 90; $r.Invalidate(); $s3 = $r.PixelSize; $r.Rot = 0; $r.Scale = 100; $r.Invalidate()
$out.size = "$($s1.Width)x$($s1.Height) $($s2.Width)x$($s2.Height) $($s3.Width)x$($s3.Height)"
$f = $r.Frame(0); $f2 = $r.Frame(0)
$out.alpha = "$($f.GetPixel(0, 0).A) $($f.GetPixel($r.Pad + 10, $r.Pad + 20).A -gt 200) $($f.GetPixel($r.Pad + 50, $r.Pad + 20).A) $([object]::ReferenceEquals($f, $f2))"
# text: longer = wider, outline = bigger, never empty
$t = New-Object DecorRenderer; $t.Kind = 1; $t.Text = 'gg'; $w1 = $t.PixelSize.Width
$t.Text = 'gg well played'; $t.Invalidate(); $w2 = $t.PixelSize.Width
$t.Outline = 0; $t.Invalidate(); $w3 = $t.PixelSize.Width; $t.Outline = 6; $t.Invalidate(); $w4 = $t.PixelSize.Width
$t.Text = ''; $t.Invalidate(); $w5 = $t.PixelSize.Width
$t.FontName = 'No Such Font 123'; $t.Text = 'x'; $t.Invalidate(); $fx = $t.Frame(0)
$ink = 0; for ($x = 0; $x -lt $fx.Width; $x++) { for ($y = 0; $y -lt $fx.Height; $y++) { if ($fx.GetPixel($x, $y).A -gt 200) { $ink++ } } }
$out.text = "$($w2 -gt $w1) $($w4 -gt $w3) $($w5 -gt 0) $($ink -gt 20)"
# live text: stopwatch counts up, countdown counts down and stops at 0:00 (offsets of .5 s: no flicker at a boundary)
$lv = New-Object DecorRenderer; $lv.Kind = 1; $lv.Text = 'Run {}'; $lv.Live = 'stopwatch'
$lv.LiveStart = [DateTime]::UtcNow.Ticks - 755000000L; $ls1 = $lv.ShownText
$lv.Text = '{}'; $lv.Live = 'countdown'; $lv.LiveSeconds = 125; $lv.LiveStart = [DateTime]::UtcNow.Ticks - 55000000L; $ls2 = $lv.ShownText
$lv.LiveStart = [DateTime]::UtcNow.Ticks - 5000000000L; $ls3 = $lv.ShownText
$lv.Live = 'stopwatch'; $lv.LiveStart = [DateTime]::UtcNow.Ticks - 37005000000L; $ls4 = $lv.ShownText
$lv.RestartLive(); $ls5 = $lv.ShownText
$out.live = "$ls1|$ls2|$ls3|$ls4|$ls5"
# window: click-through, never activated, layered, topmost; Move mode takes the mouse; nothing shown, GIF timer off
$w = New-Object DecorWindow
$cpProp = [Windows.Forms.Form].GetProperty('CreateParams', [Reflection.BindingFlags]'NonPublic,Instance')
$ex = $cpProp.GetValue($w, $null).ExStyle
$w.EditMode = $true; $ex2 = $cpProp.GetValue($w, $null).ExStyle
$out.window = "$(($ex -band 0x20) -ne 0) $(($ex -band 0x08000000) -ne 0) $(($ex -band 0x80000) -ne 0) $(($ex -band 0x8) -ne 0) $(($ex2 -band 0x20) -ne 0) $($w.Visible)"
$w.R.Img = [DecorImage]::FromFile((Join-Path $dir $rg.File), 8MB); $w.Changed()
$out.anim = "$($w.R.Animated) $($w.AnimRunning) $($w.Renders)"
$w.Dispose()
$pv = New-Object DecorPreview; $pv.R = $r
$out.preview = "$($pv.Animating)"
# streamer mode: Decor follows "Show overlays on stream", notices always hidden
[CaptureGuard]::Configure($true, $true, $null); $a1 = [CaptureGuard]::ShouldHide((New-Object DecorWindow)); $a2 = [CaptureGuard]::ShouldHide((New-Object QuickOsd))
[CaptureGuard]::Configure($true, $false, $null); $a3 = [CaptureGuard]::ShouldHide((New-Object DecorWindow))
[CaptureGuard]::Configure($false, $true, $null)
$out.stream = "$a1 $a2 $a3 $([CaptureGuard]::IsStreamOverlay((New-Object DecorWindow)))"
# backup round trip of a picture (bytes checked again, same content = same file)
$bi = @(Get-DecorBackupImages $l)
$back = @(ConvertTo-DecorBackupImages @($bi | ForEach-Object { [pscustomobject]@{ file = $_.file; data = $_.data } }))
$script:Store = [pscustomobject]@{ settings = [pscustomobject]@{ decorItems = @() } }
Remove-Item (Join-Path $dir '*') -Force
$imp = @(Import-DecorBackup $l $back $true)
$out.backup = "$($bi.Count) $($back.Count) $($imp.Count) $(@(Get-ChildItem $dir).Count)"

# notices: card size, stacking, same title replaces, never shown, transparent edges, click-through
$o = New-Object QuickOsd
$cp = $cpProp.GetValue($o, $null).ExStyle
$o.Prepare('Crosshair', 'On', $true); $o.Prepare('decor', 'Logo', 'Off', 0); $o.Prepare('Crosshair', 'Off', $false)
$n1 = "$($o.Count) $($o.Subs[0]) $($o.Visible)"
foreach ($i in 1..6) { $o.Prepare("Item $i", 'On', $true) }
for ($i = 0; $i -lt 40; $i++) { [void]$o.Advance(10) }
$snap = $o.Snapshot(); $op = 0; for ($x = 0; $x -lt $snap.Width; $x += 2) { for ($y = 0; $y -lt $snap.Height; $y += 2) { if ($snap.GetPixel($x, $y).A -gt 200) { $op++ } } }
$out.osd = "$n1|$($o.Count -le 4) $($snap.GetPixel(0, 0).A) $($op -gt 100) $(($cp -band 0x20) -ne 0) $(($cp -band 0x08000000) -ne 0)"
$o.Dispose()
$m1 = [NoticeCard]::Measure('Crosshair', 'On'); $m2 = [NoticeCard]::Measure('Crosshair', ''); $m3 = [NoticeCard]::Measure(('Very long title ' * 10), 'x')
$out.card = "$($m1.Height -gt $m2.Height) $($m1.Width -ge [NoticeCard]::MinW) $($m3.Width -le [NoticeCard]::MaxW)"
$tt = ''; $ts = ''
[Toast]::Split('Picture added. Use Move on screen to place it', [ref]$tt, [ref]$ts); $s1 = "$tt|$ts"
[Toast]::Split('Hotkey: F5', [ref]$tt, [ref]$ts); $s2 = "$tt|$ts"
[Toast]::Split('Saved.', [ref]$tt, [ref]$ts); $s3 = "$tt|$ts"
$out.toast = "$s1;$s2;$s3"
($out.Keys | ForEach-Object { "$_=$($out[$_])" }) -join "`n"
'@ | Set-Content -Path $dv -Encoding UTF8
$res = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File $dv -Root $script:Root -Work $dw 2>&1 | ForEach-Object { [string]$_ })
$kv = @{}; foreach ($line in $res) { $i = $line.IndexOf('='); if ($i -gt 0 -and $line -match '^\w+=') { $kv[$line.Substring(0, $i)] = $line.Substring($i + 1).Trim() } }
if (-not $kv.Count) { Write-Host ($res -join "`n") -ForegroundColor Red }
Check "pictures: PNG / JPG / animated GIF checked and copied ($($kv.import))" ($kv.import -eq 'True/png/64x48 True/jpg True/gif/5')
Check "pictures: too wide, fake and text files refused ($($kv.refused))" ($kv.refused -match '^Pictures up to 4096 px' -and $kv.refused -match '\|This picture could not be read\|Not a PNG, JPG or GIF picture$')
Check "copy: same picture = one file, our own name, exact bytes ($($kv.copy))" ($kv.copy -eq 'True 3 True True')
Check "unused copies deleted ($($kv.cleanup))" ($kv.cleanup -eq '1 2')
Check "GIF: frames and delays read ($($kv.gif))" ($kv.gif -eq '5 80 gif')
Check "renderer: size follows scale and rotation ($($kv.size))" ($kv.size -eq '88x72 152x120 120x152')
Check "renderer: transparency kept, edges clear, a still picture drawn once ($($kv.alpha))" ($kv.alpha -eq '0 True 0 True')
Check "text: longer = wider, outline counts, empty / unknown font still drawn ($($kv.text))" ($kv.text -eq 'True True True True')
Check "live text: stopwatch up, countdown down to 0:00, hours, restart ($($kv.live))" ($kv.live -eq 'Run 1:15|2:00|0:00|1:01:40|0:00')
Check "window: click-through, no focus, layered, topmost; Move mode takes the mouse; never shown ($($kv.window))" ($kv.window -eq 'True True True True False False')
Check "window: GIF timer off while hidden, nothing pushed ($($kv.anim))" ($kv.anim -eq 'True False 0')
Check "preview: no timer for a still picture ($($kv.preview))" ($kv.preview -eq 'False')
Check "streamer mode: Decor follows 'Show overlays on stream', notices hidden ($($kv.stream))" ($kv.stream -eq 'False True True True')
Check "backup: picture round trip, checked again ($($kv.backup))" ($kv.backup -eq '2 2 2 2')
Check "notices: same title replaces, stack of 4 at most, never shown, transparent edges, click-through ($($kv.osd))" ($kv.osd -eq '2 Off False|True 0 True True True')
Check "notice card: two lines taller, width capped ($($kv.card))" ($kv.card -eq 'True True True')
Check "toast: title + one short line ($($kv.toast))" ($kv.toast -eq 'Picture added|Use Move on screen to place it;Hotkey|F5;Saved|')

$script:Store.settings.decorItems = @($keepDecor)
Save-Store
