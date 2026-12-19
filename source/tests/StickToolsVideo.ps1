# Decor video import, run in a separate STA process by tests\StickToolsTests.ps1 (needs the native picture decoder).
# Uses the real ffmpeg of this PC when there is one (test videos are made with ffmpeg's own test source). Prints "ok <name>" / "FAIL <name>".
param($Root, $Work)
. (Join-Path $Root 'src\core\Paths.ps1')   # Tx
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'   # English UI text in this test process (docs\I18N-PLAN.md)
$loader = [IO.File]::ReadAllText((Join-Path $Root 'src\native\Loader.ps1'))
$files = @([regex]::Matches($loader, "'(src\\[\w\\]+\.cs)'") | ForEach-Object { Join-Path $Root $_.Groups[1].Value })
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -Path $files -ReferencedAssemblies 'System.Windows.Forms', 'System.Drawing' -ErrorAction Stop
$script:Root = $Root
$script:App = @{ DataDir = (Join-Path $Work 'data') }
function Write-Log { }
function Out-Check([string]$Name, $Cond) { if ($Cond) { "ok $Name" } else { "FAIL $Name" } }
. (Join-Path $Root 'src\core\Decor.ps1')

$ff = Find-DecorFfmpeg
if (-not $ff) { 'ok video: ffmpeg not installed on this PC, import not run'; return }
foreach ($ext in 'mp4', 'webm') {
    $vf = Join-Path $Work "t.$ext"
    $codec = if ($ext -eq 'webm') { @('-c:v', 'libvpx') } else { @('-c:v', 'libx264', '-pix_fmt', 'yuv420p') }
    & $ff -hide_banner -loglevel error -y -f lavfi -i 'testsrc=size=320x240:rate=15:duration=2' @codec $vf 2>$null
    $imp = if (Test-Path $vf) { Import-DecorMedia $vf } else { $null }
    Out-Check "video: $ext becomes a looping GIF picture (frames $($imp.Frames), $($imp.W)x$($imp.H), $($imp.Format), $($imp.Message))" ($imp -and $imp.Ok -and $imp.FromVideo -and $imp.Format -eq 'gif' -and $imp.Frames -gt 5 -and $imp.W -gt 0)
}
$bad = Join-Path $Work 'bad.mp4'; [IO.File]::WriteAllBytes($bad, [byte[]](1..2000 | ForEach-Object { [byte](($_ * 31) % 256) }))
$ib = Import-DecorMedia $bad
Out-Check "video: a broken video is refused with a plain line ($($ib.Message))" (-not $ib.Ok -and $ib.Message -match 'could not be read')
Out-Check 'video: a picture still goes the normal way (not a video)' (-not (Test-DecorVideoPath (Join-Path $Work 'a.png')))
Out-Check 'video: support says ffmpeg is there' ((Get-DecorVideoSupport).Ok)
$big = Join-Path $Work 'big.mp4'; $fs = [IO.File]::Create($big); $fs.SetLength($script:DecorVideoMaxBytes + 1); $fs.Close()
$ibig = Import-DecorMedia $big
Out-Check "video: a file over the size limit is refused before ffmpeg runs ($($ibig.Message))" (-not $ibig.Ok -and $ibig.Message -match 'MB')
Remove-Item $big -Force
