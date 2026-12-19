# Crosshair extras windows (Wave D): "make one from a picture" and the reaction test. Plain dark WinForms dialogs, opened from
# the Crosshair studio's More menu. Everything stays on this PC: the reaction test keeps nothing, the picture is only read.
# ASCII only: the file has no BOM.

$script:CrossGen = $null
$script:Reaction = $null

function Invoke-CrossFromPicture {
    $c = Show-CrossFromImage
    if (-not $c) { return }
    $script:UI.Studio.ApplyShared((ConvertTo-CrossDoc $c))
    Show-Toast (Tx 'Crosshair made. Save it to My crosshairs to keep it.') 1
}

function Update-CrossGenPreview {
    $g = $script:CrossGen; if (-not $g) { return }
    if ($g.Cut -and $g.Cut.Bitmap) { $g.Cut.Bitmap.Dispose() }
    $g.Cut = $null
    if (-not $g.Source) { $g.Status.Text = (Tx 'Choose a picture. A dark drawing on a light background works best.'); $g.UseBtn.Enabled = $false; return }
    $g.Cut = Invoke-CrossImageCut $g.Source ([int]$g.Thr.Value) ([bool]$g.Inv.Checked) ([bool]$g.Out.Checked) ([int]$g.Size.Value) ([string]$script:CrossGenColors[$g.ColorIdx])
    if ($g.Cut.Bitmap) {
        $composed = [CrossImageGen]::Compose($g.Cut.Bitmap, [Math]::Max(1, [int][Math]::Floor(300 / [Math]::Max($g.Cut.Bitmap.Width, $g.Cut.Bitmap.Height))), [int]$script:CrossGenBgRgb[$g.BgIdx])
        if ($g.Pic.Image) { $g.Pic.Image.Dispose() }
        $g.Pic.Image = $composed
    } else { if ($g.Pic.Image) { $g.Pic.Image.Dispose(); $g.Pic.Image = $null } }
    $g.UseBtn.Enabled = [bool]$g.Cut.Ok
    $g.Status.ForeColor = if ($g.Cut.Ok -and -not $g.Cut.Warning) { [Drawing.Color]::FromArgb(148, 148, 158) } else { [Drawing.Color]::FromArgb(255, 190, 90) }
    $g.Status.Text = if (-not $g.Cut.Ok) { $g.Cut.Message } elseif ($g.Cut.Warning) { $g.Cut.Warning } else { Tx '{0} px, the real size of your crosshair.' "$($g.Cut.Bitmap.Width)$([char]0x00D7)$($g.Cut.Bitmap.Height)" }
}
function Set-CrossGenPicture([string]$Path) {
    $g = $script:CrossGen; if (-not $g) { return }
    $r = Open-CrossGenPicture $Path
    if (-not $r.Ok) { $g.Status.ForeColor = [Drawing.Color]::FromArgb(255, 190, 90); $g.Status.Text = $r.Message; return }
    if ($g.Source) { $g.Source.Dispose() }
    $g.Source = $r.Bitmap
    $g.File.Text = [IO.Path]::GetFileName($Path)
    Update-CrossGenPreview
}
# Returns a clean crosshair config, or $null when cancelled.
function Show-CrossFromImage {
    $f = New-Object ThemedDialog
    $f.StartPosition = 'CenterParent'; $f.MaximizeBox = $false; $f.MinimizeBox = $false; $f.ShowInTaskbar = $false
    $f.ClientSize = New-Object Drawing.Size(700, 460); $f.BackColor = [Th]::Bg
    $g = @{ Form = $f; Source = $null; Cut = $null; ColorIdx = 0; BgIdx = 0; Result = $null }
    $script:CrossGen = $g
    $pic = New-Object Windows.Forms.PictureBox; $pic.SetBounds(16, 16, 320, 320); $pic.SizeMode = 'CenterImage'; $pic.BackColor = [Th]::Bg; $pic.BorderStyle = 'FixedSingle'
    $f.Controls.Add($pic); $g.Pic = $pic
    $pick = New-OvEdButton $f (Tx 'Choose a picture') 356 16 160 34 $true
    $pick.Add_Click({ $d = New-Object Windows.Forms.OpenFileDialog; $d.Filter = (Tx 'Pictures (PNG, JPG, GIF, BMP)') + '|*.png;*.jpg;*.jpeg;*.gif;*.bmp'; if ($d.ShowDialog($script:CrossGen.Form) -eq 'OK') { Set-CrossGenPicture $d.FileName } })
    $g.File = New-OvEdLabel $f '' 524 24 160 20 $true
    $mkTrack = {
        param($caption, $y, $min, $max, $val)
        [void](New-OvEdLabel $f $caption 356 $y 90 20 $true)
        $t = New-Object TSlider; $t.SetBounds(446, $y - 6, 238, 34); $t.Minimum = $min; $t.Maximum = $max; $t.Value = $val
        $t.Add_ValueChanged({ Update-CrossGenPreview }); $f.Controls.Add($t); return $t
    }
    $g.Thr = & $mkTrack (Tx 'Threshold') 70 1 254 128
    $g.Size = & $mkTrack (Tx 'Size (px)') 108 16 128 48
    $g.Inv = New-Object TToggle; $g.Inv.Text = (Tx 'Invert (keep the light part)'); $g.Inv.SetBounds(352, 150, 332, 28)   # i18n-ok
    $g.Inv.Add_CheckedChanged({ Update-CrossGenPreview }); $f.Controls.Add($g.Inv)
    $g.Out = New-Object TToggle; $g.Out.Text = (Tx 'Crisp black outline'); $g.Out.Checked = $true; $g.Out.SetBounds(352, 178, 332, 28)   # i18n-ok
    $g.Out.Add_CheckedChanged({ Update-CrossGenPreview }); $f.Controls.Add($g.Out)
    [void](New-OvEdLabel $f (Tx 'Colour') 356 214 90 20 $true)
    $sx = 446
    for ($i = 0; $i -lt $script:CrossGenColors.Count; $i++) {
        $b = New-Object Windows.Forms.Button; $b.SetBounds($sx, 210, 26, 26); $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderSize = 1; $b.FlatAppearance.BorderColor = [Drawing.Color]::FromArgb(90, 90, 100)   # i18n-ok
        $b.BackColor = [Drawing.ColorTranslator]::FromHtml($script:CrossGenColors[$i]); $b.UseVisualStyleBackColor = $false; $b.Tag = $i; $b.Cursor = [Windows.Forms.Cursors]::Hand
        $b.Add_Click({ $script:CrossGen.ColorIdx = [int]$this.Tag; Update-CrossGenPreview }); $f.Controls.Add($b); $sx += 30
    }
    [void](New-OvEdLabel $f (Tx 'Preview on') 356 250 90 20 $true)
    $bx = 446
    for ($i = 0; $i -lt $script:CrossGenBackgrounds.Count; $i++) {
        $b = New-OvEdButton $f (Tx $script:CrossGenBackgrounds[$i]) $bx 246 70 28; $b.Tag = $i
        $b.Add_Click({ $script:CrossGen.BgIdx = [int]$this.Tag; Update-CrossGenPreview }); $bx += 76
    }
    $g.Status = New-OvEdLabel $f '' 16 346 668 40 $true
    [void](New-OvEdLabel $f (Tx 'Everything stays on this PC. The picture is only read, never uploaded.') 16 392 560 20 $true)
    $g.UseBtn = New-OvEdButton $f (Tx 'Use this crosshair') 484 410 200 38 $true; $g.UseBtn.Enabled = $false
    $g.UseBtn.Add_Click({
        $gg = $script:CrossGen
        $c = New-CrossFromCut $gg.Cut (Tx 'From picture')
        if (-not $c) { $gg.Status.Text = (Tx 'Could not save the crosshair picture.'); return }
        $gg.Result = $c; $gg.Form.DialogResult = 'OK'; $gg.Form.Close()
    })
    $cancel = New-OvEdButton $f (Tx 'Cancel') 372 410 100 38
    $cancel.Add_Click({ $script:CrossGen.Form.DialogResult = 'Cancel'; $script:CrossGen.Form.Close() })   # i18n-ok
    Add-OvEdChrome $f (Tx 'Crosshair from a picture')
    Update-CrossGenPreview
    try { [void]$f.ShowDialog($script:Form) } finally {
        if ($g.Cut -and $g.Cut.Bitmap) { $g.Cut.Bitmap.Dispose() }
        if ($g.Source) { $g.Source.Dispose() }
        if ($pic.Image) { $pic.Image.Dispose() }
        $f.Dispose(); $script:CrossGen = $null
    }
    return $g.Result
}

# ---------- reaction test ----------
# Grey: click or press Space to start. Red: wait. Green: click / Space as fast as you can. Five rounds, then the numbers.
# The time is taken from the moment the green frame was painted; screen and mouse lag (about 10-30 ms in all) are included.
function Set-ReactionState([string]$State) {
    $r = $script:Reaction; if (-not $r) { return }
    $r.State = $State
    switch ($State) {
        'idle'  { $r.Panel.BackColor = [Drawing.Color]::FromArgb(40, 40, 48); $r.Big.Text = (Tx 'Click or press Space to start'); $r.Small.Text = Tx 'Round {0} of 5' ($r.Times.Count + 1) }
        'wait'  { $r.Panel.BackColor = [Drawing.Color]::FromArgb(170, 40, 56); $r.Big.Text = (Tx 'Wait for green'); $r.Small.Text = (Tx 'Do not click yet') }
        'go'    { $r.Panel.BackColor = [Drawing.Color]::FromArgb(30, 190, 100); $r.Big.Text = 'NOW'; $r.Small.Text = '' }
        'early' { $r.Panel.BackColor = [Drawing.Color]::FromArgb(40, 40, 48); $r.Big.Text = (Tx 'Too early'); $r.Small.Text = (Tx 'Click or press Space to try again') }
        'shown' { $r.Panel.BackColor = [Drawing.Color]::FromArgb(40, 40, 48) }
    }
    $r.Panel.Refresh()
}
function Invoke-ReactionInput {
    $r = $script:Reaction; if (-not $r) { return }
    switch ($r.State) {
        'idle'  { Start-ReactionWait }
        'early' { Start-ReactionWait }
        'wait'  { $r.Timer.Stop(); $r.Early++; Set-ReactionState 'early' }
        'go' {
            $ms = $r.Watch.Elapsed.TotalMilliseconds
            $r.Times += [Math]::Round($ms, 1)
            $n = @($r.Times).Count
            if ($n -ge 5) { Show-ReactionResult } else { $r.Big.Text = Tx '{0} ms' ([int][Math]::Round($ms)); $r.Small.Text = Tx 'Round {0} of 5: click or press Space' ($n + 1); $r.State = 'idle'; $r.Panel.BackColor = [Drawing.Color]::FromArgb(40, 40, 48); $r.Panel.Refresh() }
        }
        'shown' { $r.Times = @(); $r.Early = 0; Set-ReactionState 'idle' }
    }
}
function Start-ReactionWait {
    $r = $script:Reaction
    Set-ReactionState 'wait'
    $r.Timer.Interval = Get-ReactionDelay ($r.Rng.NextDouble())
    $r.Timer.Start()
}
function Show-ReactionResult {
    $r = $script:Reaction
    $s = Get-ReactionStats $r.Times $r.Early
    Set-ReactionState 'shown'
    $r.Big.Text = Tx 'Average {0} ms  -  {1}' $s.Average (Get-ReactionVerdict $s.Average)
    $r.Small.Text = (Tx 'Best {0} ms   Worst {1} ms   Median {2} ms' $s.Best $s.Worst $s.Median) + $(if ($s.Early) { '   ' + (Tx 'Too early: {0}' $s.Early) }) + "`n" + (Tx 'Click or press Space to run it again')
}
function Show-ReactionTest {
    $f = New-Object ThemedDialog
    $f.StartPosition = 'CenterParent'; $f.MaximizeBox = $false; $f.MinimizeBox = $false; $f.ShowInTaskbar = $false
    $f.ClientSize = New-Object Drawing.Size(620, 380); $f.BackColor = [Th]::Bg; $f.KeyPreview = $true
    $p = New-Object Windows.Forms.Panel; $p.SetBounds(16, 16, 588, 300); $p.BackColor = [Drawing.Color]::FromArgb(40, 40, 48); $p.Cursor = [Windows.Forms.Cursors]::Hand
    $f.Controls.Add($p)
    $big = New-Object Windows.Forms.Label; $big.SetBounds(0, 90, 588, 56); $big.TextAlign = 'MiddleCenter'; $big.Font = [Th]::H(22); $big.ForeColor = [Drawing.Color]::White; $big.BackColor = [Drawing.Color]::Transparent
    $small = New-Object Windows.Forms.Label; $small.SetBounds(0, 150, 588, 70); $small.TextAlign = 'TopCenter'; $small.Font = [Th]::F(11, 'Regular'); $small.ForeColor = [Drawing.Color]::FromArgb(225, 225, 232); $small.BackColor = [Drawing.Color]::Transparent
    $p.Controls.Add($big); $p.Controls.Add($small)
    $timer = New-Object Windows.Forms.Timer
    $script:Reaction = @{ Form = $f; Panel = $p; Big = $big; Small = $small; Timer = $timer; State = 'idle'; Times = @(); Early = 0; Watch = New-Object Diagnostics.Stopwatch; Rng = New-Object Random }
    $timer.Add_Tick({
        $r = $script:Reaction; $r.Timer.Stop()
        if ($r.State -ne 'wait') { return }
        Set-ReactionState 'go'      # paints the green frame ...
        $r.Watch.Restart()          # ... then the clock starts
    })
    foreach ($c in $p, $big, $small) { $c.Add_MouseDown({ Invoke-ReactionInput }) }
    $f.Add_KeyDown({ if ($_.KeyCode -eq 'Space') { $_.SuppressKeyPress = $true; Invoke-ReactionInput } })
    [void](New-OvEdLabel $f (Tx 'Local only: nothing is saved or sent. The times include your screen and mouse delay.') 16 330 460 20 $true)
    $close = New-OvEdButton $f (Tx 'Close') 504 326 100 32
    $close.Add_Click({ $script:Reaction.Form.Close() })
    Add-OvEdChrome $f (Tx 'Reaction test')
    Set-ReactionState 'idle'
    try { [void]$f.ShowDialog($script:Form) } finally { $timer.Stop(); $timer.Dispose(); $f.Dispose(); $script:Reaction = $null }
}
