# Liquid glass preview: builds the glass controls in a hidden test form, forces animation states
# (drag at several positions / speeds, toggle mid-slide, segmented mid-move, sidebar pill gliding...)
# and saves one PNG per state plus a contact sheet (contact.png). Nothing touches user data.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -STA -File tests\Glass-Preview.ps1 [-Out <dir>] [-Flat] [-LowFx]
param([string]$Out = (Join-Path ([IO.Path]::GetTempPath()) 'fastconfig-glass-preview'), [switch]$Flat, [switch]$LowFx)
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'   # English UI text in this test process (docs\I18N-PLAN.md)
$Root = Split-Path $PSScriptRoot -Parent
$loader = [IO.File]::ReadAllText((Join-Path $Root 'src\native\Loader.ps1'))
$files = @([regex]::Matches($loader, "'(src\\[\w\\]+\.cs)'") | ForEach-Object { Join-Path $Root $_.Groups[1].Value })
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -Path $files -ReferencedAssemblies 'System.Windows.Forms', 'System.Drawing' -ErrorAction Stop
[Th]::LoadFonts((Join-Path $Root 'assets\fonts'))
[Th]::GlassOn = -not $Flat
[Th]::LowFx = [bool]$LowFx
New-Item -ItemType Directory -Force -Path $Out | Out-Null
Get-ChildItem $Out -Filter '*.png' -ErrorAction SilentlyContinue | Remove-Item -Force

$form = New-Object Windows.Forms.Form
$form.FormBorderStyle = 'None'; $form.StartPosition = 'Manual'; $form.Location = New-Object Drawing.Point(-3000, -3000)
$form.ClientSize = New-Object Drawing.Size(900, 640); $form.BackColor = [Th]::Bg; $form.ShowInTaskbar = $false
$card = New-Object TCard; $card.SetBounds(220, 10, 660, 600); $form.Controls.Add($card)

$slider = New-Object TSlider; $slider.Minimum = 0; $slider.Maximum = 100; $slider.SetBounds(20, 30, 400, 34); $card.Controls.Add($slider)
$tog = New-Object TToggle; $tog.Text = 'Liquid glass effects'; $tog.SetBounds(20, 90, 260, 28); $card.Controls.Add($tog)
$seg = New-Object Segmented; foreach ($q in 'Low', 'Medium', 'High', 'Epic') { [void]$seg.Items.Add($q) }; $seg.SetBounds(20, 140, 520, 44); $card.Controls.Add($seg)
$btn = New-Object TButton; $btn.Text = 'Read from Fortnite'; $btn.SetBounds(20, 210, 210, 40); $card.Controls.Add($btn)

$side = New-Object Windows.Forms.Panel; $side.SetBounds(0, 0, 200, 640); $side.BackColor = [Th]::Side; $form.Controls.Add($side)
$navNames = 'Home', 'Screen', 'Game', 'Crosshair', 'Overlays', 'Session'
$nav = @{}; $y = 18
foreach ($n in $navNames) { $b = New-Object TButton; $b.Flat = $true; $b.LeftAlign = $true; $b.Text = $n; $b.SetBounds(10, $y, 180, 40); $side.Controls.Add($b); $nav[$n] = $b; $y += 44 }
$nav['Session'].Badge = 'beta'
$ng = New-Object NavGlass; $side.Controls.Add($ng); $ng.Bind()
$nav['Screen'].Selected = $true

$form.Show(); [Windows.Forms.Application]::DoEvents()
$slider.Value = 40; $tog.Checked = $false; $seg.SetSelectedSilently(1)
[Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 50; [Windows.Forms.Application]::DoEvents()

$shots = New-Object System.Collections.ArrayList
function Save-Shot($Ctl, [string]$Name, [int]$Zoom = 3) {
    $bmp = New-Object Drawing.Bitmap $Ctl.Width, $Ctl.Height
    $Ctl.DrawToBitmap($bmp, (New-Object Drawing.Rectangle 0, 0, $Ctl.Width, $Ctl.Height))
    $big = New-Object Drawing.Bitmap ($Ctl.Width * $Zoom), ($Ctl.Height * $Zoom)
    $g = [Drawing.Graphics]::FromImage($big); $g.InterpolationMode = 'NearestNeighbor'; $g.PixelOffsetMode = 'Half'
    $g.DrawImage($bmp, 0, 0, $big.Width, $big.Height); $g.Dispose(); $bmp.Dispose()
    $path = Join-Path $Out "$Name.png"; $big.Save($path, [Drawing.Imaging.ImageFormat]::Png)
    [void]$shots.Add([pscustomobject]@{ Name = $Name; Bmp = $big })
}

# ---- slider ----
$x40 = 10 + (400 - 20) * 0.4
Save-Shot $slider '01-slider-rest'
$slider.Pose($x40, 1.0, 0); Save-Shot $slider '02-slider-grabbed'
$slider.Pose($x40, 1.12, 0); Save-Shot $slider '03-slider-grab-overshoot'
$slider.Pose(10 + 380 * 0.62, 1.0, 1400); Save-Shot $slider '04-slider-drag-fast-right'
$slider.Pose(10 + 380 * 0.85, 1.0, -2400); Save-Shot $slider '05-slider-drag-very-fast-left'
$slider.Pose($x40, 0.45, 0); Save-Shot $slider '06-slider-releasing'
$slider.Pose($x40, -0.12, 0); Save-Shot $slider '07-slider-release-undershoot'
$slider.Pose(12, 1.0, 0); Save-Shot $slider '08-slider-grabbed-at-min'
# ---- toggle ----
$tog.Pose(0, 0, 0, 0); Save-Shot $tog '10-toggle-off'
$tog.Pose(0, 1, 1, 0); Save-Shot $tog '11-toggle-pressed-off'
$tog.Pose(0.5, 0.6, 1, 7); Save-Shot $tog '12-toggle-mid-slide'
$tog.Pose(1.08, 0.2, 1, 1); Save-Shot $tog '13-toggle-overshoot'
$tog.Pose(1, 0, 0, 0); Save-Shot $tog '14-toggle-on'
# ---- segmented ----
$w = (520 - 8) / 4.0
$seg.Pose(4 + 1.5 * $w, 0); Save-Shot $seg '20-seg-rest' 2
$seg.Pose(4 + 2.0 * $w, 900); Save-Shot $seg '21-seg-mid-move' 2
$seg.Pose(4 + 2.35 * $w, 400); Save-Shot $seg '22-seg-arriving' 2
$seg.Pose(4 + 2.6 * $w, -120); Save-Shot $seg '23-seg-overshoot' 2
$seg.Pose(4 + 1.5 * $w, 0, 0.5); Save-Shot $seg '24-seg-rest-shimmer' 2
# ---- button sheen ----
$btn.PoseHover(60, 12); Save-Shot $btn '30-button-hover-sheen'
# ---- sidebar ----
Save-Shot $side '40-nav-rest' 2
$sy = 18 + 44 * 2 + 20
$ng.Pose($sy + 22, 650); Save-Shot $side '41-nav-gliding' 2
$ng.Pose($sy + 44 + 6, 120); Save-Shot $side '42-nav-arriving' 2
$ng.Pose(18 + 44 + 20 - 12, 0, 0.45); Save-Shot $side '43-nav-rest-shimmer' 2

# ---- contact sheet ----
$pad = 10; $colW = 1250; $yy = $pad; $xx = $pad; $rowH = 0
$layout = @()
foreach ($s in $shots) {
    if ($xx + $s.Bmp.Width + $pad -gt $colW) { $xx = $pad; $yy += $rowH + 26; $rowH = 0 }
    $layout += [pscustomobject]@{ S = $s; X = $xx; Y = $yy }
    $xx += $s.Bmp.Width + $pad; $rowH = [Math]::Max($rowH, $s.Bmp.Height)
}
$sheet = New-Object Drawing.Bitmap $colW, ($yy + $rowH + 30)
$g = [Drawing.Graphics]::FromImage($sheet); $g.Clear([Drawing.Color]::FromArgb(30, 30, 34))
$f = New-Object Drawing.Font('Segoe UI', 9)
foreach ($l in $layout) {
    $g.DrawString($l.S.Name, $f, [Drawing.Brushes]::Gray, $l.X, $l.Y)
    $g.DrawImage($l.S.Bmp, $l.X, $l.Y + 16, $l.S.Bmp.Width, $l.S.Bmp.Height)
}
$g.Dispose(); $sheet.Save((Join-Path $Out 'contact.png'), [Drawing.Imaging.ImageFormat]::Png); $sheet.Dispose()
foreach ($s in $shots) { $s.Bmp.Dispose() }
$form.Close(); $form.Dispose()
"Saved $($shots.Count) states + contact.png in $Out"
