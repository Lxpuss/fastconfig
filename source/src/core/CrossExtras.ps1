# Crosshair extras (Wave D): "make a crosshair from a picture" and the reaction test. Pure functions, no window, no network.
# The library of pro-style crosshairs (dot, plus, small / thin / tight cross, T, gap cross, circle dot, chevron, scope...) is
# CrossTemplates in src\ui\CrossStudio.cs (16 ready-made, shown in Presets). Needs CrossLib.ps1 and src\ui\ShareTools.cs.

$script:CrossGenColors = @('#00FF78', '#FFFFFF', '#FF3B5C', '#FFD60A', '#00D9FF', '#A66BFF', '#FF8A00', '#000000')
$script:CrossGenBackgrounds = @('Dark', 'Light', 'Grass')   # i18n: keys
$script:CrossGenBgRgb = @(0x16161B, 0xD8DEE8, 0x4C7A3A)

# Loads a picture file for the generator: size / type checked from the bytes (PNG, JPG, GIF, BMP up to 4 MB and 2048 px).
# Returns { Ok; Message; Bitmap } (the caller disposes the bitmap).
function Open-CrossGenPicture([string]$Path) {
    $r = [pscustomobject]@{ Ok = $false; Message = ''; Bitmap = $null }
    try {
        if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { $r.Message = (Tx 'File not found'); return $r }
        $ext = [IO.Path]::GetExtension($Path).ToLowerInvariant()
        if ($script:CrossImageExt -notcontains $ext) { $r.Message = (Tx 'Use a PNG, JPG, GIF or BMP picture'); return $r }
        if ((Get-Item -LiteralPath $Path).Length -gt $script:CrossImageMaxBytes) { $r.Message = (Tx 'The picture is over 4 MB'); return $r }
        $bytes = Read-CrossFileBytes $Path $script:CrossImageMaxBytes
        if (-not $bytes) { $r.Message = (Tx 'The picture could not be read'); return $r }
        if (-not (Test-CrossImageBytes $bytes)) { $r.Message = (Tx 'Not a picture, or larger than 2048 x 2048 px'); return $r }
        $bmp = [CrossImageGen]::Load($bytes)
        if (-not $bmp) { $r.Message = (Tx 'The picture could not be decoded'); return $r }
        $r.Bitmap = $bmp; $r.Ok = $true
    } catch { $r.Message = (Tx 'The picture could not be opened') }
    return $r
}
# The cut-out: { Ok; Message; Bitmap; Ink; Warning }. Source = a Bitmap from Open-CrossGenPicture.
function Invoke-CrossImageCut($Source, [int]$Threshold, [bool]$Invert, [bool]$Outline, [int]$Size, [string]$Hex) {
    $r = [pscustomobject]@{ Ok = $false; Message = ''; Bitmap = $null; Ink = 0; Warning = '' }
    try {
        if (-not $Source) { $r.Message = (Tx 'Choose a picture first'); return $r }
        $h = if ($Hex -match '\A#[0-9A-Fa-f]{6}\z') { $Hex.Substring(1) } else { '00FF78' }
        $rgb = [Convert]::ToInt32($h, 16)
        $ink = 0
        $bmp = [CrossImageGen]::Process($Source, $Threshold, $Invert, $Outline, $Size, $rgb, [ref]$ink)
        if (-not $bmp) { $r.Message = (Tx 'The picture could not be processed'); return $r }
        $r.Bitmap = $bmp; $r.Ink = $ink
        $area = $bmp.Width * $bmp.Height
        if ($ink -lt 3) { $r.Message = (Tx 'Nothing is left: move the threshold or try Invert'); return $r }
        if ($ink * 100 -gt $area * 85) { $r.Warning = (Tx 'Almost everything is kept: try Invert or a lower threshold') }
        elseif ($ink * 1000 -lt $area) { $r.Warning = (Tx 'Very little is left: raise the threshold') }
        $r.Ok = $true
    } catch { $r.Message = (Tx 'The picture could not be processed') }
    return $r
}
# The cut-out becomes a crosshair: one picture layer (saved as a checked PNG in the crosshair folder). $null on failure.
function New-CrossFromCut($Cut, [string]$Name = (Tx 'From picture')) {
    if (-not $Cut -or -not $Cut.Ok -or -not $Cut.Bitmap) { return $null }
    $bytes = [CrossImageGen]::ToPng($Cut.Bitmap)
    $path = Save-ShareCrossPicture $bytes
    if (-not $path) { return $null }
    return (New-CrossConfig ([pscustomobject]@{ mode = 'draw'; layers = @(@{ type = 'image'; name = (ConvertTo-CrossName $Name (Tx 'From picture')); path = $path; scale = 100; opacity = 100 }) }))
}

# ---------- reaction test ----------
# times = milliseconds of the valid rounds. Early = how many clicks came before the cue.
function Get-ReactionStats($Times, [int]$Early = 0) {
    $t = @($Times | Where-Object { $null -ne $_ } | ForEach-Object { [double]$_ } | Where-Object { $_ -gt 0 -and $_ -lt 10000 })
    $o = [pscustomobject]@{ Count = $t.Count; Best = 0; Worst = 0; Average = 0; Median = 0; Early = $Early; Spread = 0 }
    if (-not $t.Count) { return $o }
    $s = @($t | Sort-Object)
    $o.Best = [int][Math]::Round($s[0]); $o.Worst = [int][Math]::Round($s[$s.Count - 1])
    $o.Average = [int][Math]::Round(($t | Measure-Object -Average).Average)
    $mid = [int][Math]::Floor($s.Count / 2)
    $o.Median = if ($s.Count % 2 -eq 1) { [int][Math]::Round($s[$mid]) } else { [int][Math]::Round(($s[$mid - 1] + $s[$mid]) / 2) }
    $o.Spread = $o.Worst - $o.Best
    return $o
}
function Get-ReactionVerdict([double]$Average) {
    if ($Average -le 0) { return '' }
    if ($Average -lt 190) { return (Tx 'Very fast') }
    if ($Average -lt 240) { return (Tx 'Fast') }
    if ($Average -lt 300) { return (Tx 'Average') }
    if ($Average -lt 380) { return (Tx 'A little slow') }
    return (Tx 'Slow: try again when you are warmed up')
}
# Random wait before the cue, 1.2 .. 3.8 s (a function of a [0,1) number so tests can feed it).
function Get-ReactionDelay([double]$Unit) { [int](1200 + 2600 * [Math]::Max(0.0, [Math]::Min(0.9999, $Unit))) }
