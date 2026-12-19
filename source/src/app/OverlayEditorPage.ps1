# Custom input overlay editor (Wave D): a window with a canvas (src\ui\OverlayEditor.cs) where every key is dragged anywhere,
# resized from its corners, snapped to a grid, duplicated or deleted, with its own label, colour and shape.
#   Simple  : Add key (press it) / Add mouse or pad button, label, shape, colour, duplicate, delete.
#   Advanced: exact X / Y / Width / Height, snap all, bring to front, move to the top-left corner.
# Templates (Empty, Mouse, Full keyboard, WASD + mouse, Controller) and "From Fortnite" (the player's real key binds, read-only,
# src\core\FortniteKeys.ps1) fill the canvas. Every change is saved at once and the real overlay follows live; Cancel puts the
# layout back as it was when the window opened.
# ASCII only: the file has no BOM.
# Dialog look: the app's own controls (TButton / TCombo / TToggle, Inter) and its own title strip, no Windows caption.

$script:OvEd = $null
$script:OvEdColors = @('#FFFFFF', '#FF3B5C', '#FFD60A', '#00FF78', '#00D9FF', '#A66BFF', '#FF8A00')
$script:OvTemplateInfo = [ordered]@{
    'Empty'         = 'Start from nothing'   # i18n: keys
    'Mouse'         = 'Left, middle, right, side buttons, wheel'   # i18n: keys
    'Full keyboard' = 'Numbers and letters, Shift, Ctrl, Alt, Space'   # i18n: keys
    'WASD + mouse'  = 'Move keys, Shift, Space and the two mouse buttons'   # i18n: keys
    'Controller'    = 'A B X Y, bumpers, d-pad, sticks, View, Menu'   # i18n: keys
}

# The dialogs use the app's own dark controls (TButton, TCombo, TToggle, Inter) and a dark title bar, not stock WinForms ones.
function New-OvEdLabel($Parent, [string]$Text, [int]$X, [int]$Y, [int]$W, [int]$H = 20, [bool]$Muted = $false) {
    $l = New-Object Windows.Forms.Label; $l.Text = $Text; $l.SetBounds($X, $Y, $W, $H); $l.AutoSize = $false; $l.UseMnemonic = $false
    $l.ForeColor = if ($Muted) { [Th]::Muted } else { [Th]::Text }
    $l.BackColor = [Drawing.Color]::Transparent; $l.Font = [Th]::F(9, [Drawing.FontStyle]::Regular)
    $Parent.Controls.Add($l); return $l
}
function New-OvEdButton($Parent, [string]$Text, [int]$X, [int]$Y, [int]$W, [int]$H = 30, [bool]$Primary = $false) {
    $b = New-Object TButton; $b.Text = $Text
    if ($Primary) { $b.Primary = $true; $b.KeepPad = $true; $b.SetBounds($X - 6, $Y - 6, $W + 13, $H + 13) }   # a primary button keeps a 6 px glow margin (Add-PrimaryBtn)
    else { $b.SetBounds($X, $Y, $W, $H) }
    $Parent.Controls.Add($b); return $b
}
# The window's own title strip instead of the Windows caption: title, close, drag to move, a hairline round the window.
# Call it LAST: everything already on the form moves down by the strip's height.
$script:OvEdBarH = 40
function Add-OvEdChrome($Form, [string]$Title) {
    $h = $script:OvEdBarH
    $Form.Text = $Title; $Form.FormBorderStyle = 'None'
    foreach ($c in @($Form.Controls)) { $c.Top += $h }
    $Form.ClientSize = New-Object Drawing.Size($Form.ClientSize.Width, ($Form.ClientSize.Height + $h))
    $themed = $Form -is [ThemedDialog]; $barY = if ($themed) { 6 } else { 1 }
    $bar = New-Object Windows.Forms.Panel; $bar.SetBounds(1, $barY, ($Form.ClientSize.Width - 2), ($h - $barY)); $bar.BackColor = [Th]::Card
    $l = New-OvEdLabel $bar $Title 15 10 300 22; $l.Font = [Th]::H(10)
    $x = New-OvEdButton $bar ([string][char]0x00D7) ($bar.Width - 38) 5 32 30
    $x.Add_Click({ $this.FindForm().Close() })
    $down = { if ($_.Button -eq 'Left') { $script:OvEdDrag = $_.Location } }
    $move = { if ($_.Button -eq 'Left' -and $script:OvEdDrag) { $w = $this.FindForm(); $w.Location = New-Object Drawing.Point(($w.Left + $_.X - $script:OvEdDrag.X), ($w.Top + $_.Y - $script:OvEdDrag.Y)) } }
    foreach ($c in $bar, $l) { $c.Add_MouseDown($down); $c.Add_MouseMove($move) }
    $Form.Controls.Add($bar)
    if (-not $themed) { $Form.Add_Paint({ param($s, $e) $p = New-Object Drawing.Pen([Th]::Line); $e.Graphics.DrawRectangle($p, 0, 0, ($s.ClientSize.Width - 1), ($s.ClientSize.Height - 1)); $p.Dispose() }) }
}

# ---------- template chooser ("New overlay") ----------
# Returns the template name, or $null when the window is closed.
function Show-OverTemplateChooser {
    $f = New-Object ThemedDialog
    $f.StartPosition = 'CenterParent'; $f.MaximizeBox = $false; $f.MinimizeBox = $false; $f.ShowInTaskbar = $false
    $f.ClientSize = New-Object Drawing.Size(640, 238); $f.BackColor = [Th]::Bg
    $h1 = New-OvEdLabel $f (Tx 'Pick a starting layout') 20 14 400 26; $h1.Font = [Th]::H(12)
    [void](New-OvEdLabel $f (Tx 'Every key can be moved, resized and deleted afterwards.') 20 44 560 20 $true)
    $script:OvTplChoice = $null
    $x = 20
    foreach ($n in $script:OverTemplateNames) {
        $b = New-OvEdButton $f (Tx $n) $x 80 116 40 ($n -eq 'WASD + mouse')
        $b.Tag = $n
        $d = New-OvEdLabel $f (Tx ([string]$script:OvTemplateInfo[$n])) ($x + 4) 128 110 60 $true
        $d.Font = [Th]::F(8.5, [Drawing.FontStyle]::Regular); $d.BringToFront()
        $d.Tag = $n; $d.Add_Click({ $script:OvTplChoice = [string]$this.Tag; $this.FindForm().Close() })
        $b.Add_Click({ $script:OvTplChoice = [string]$this.Tag; $this.FindForm().Close() })
        $x += 122
    }
    $c = New-OvEdButton $f (Tx 'Cancel') 520 196 100 30
    $c.Add_Click({ $this.FindForm().Close() })
    Add-OvEdChrome $f (Tx 'New overlay')
    [void]$f.ShowDialog($script:Form)
    $f.Dispose()
    return $script:OvTplChoice
}

# ---------- the editor ----------
function Get-OvEdItem { if ($script:OvEd) { Get-OverItem $script:OvEd.Id } }
function Save-OvEdCells {
    $e = $script:OvEd; if (-not $e) { return }
    $it = Get-OverItem $e.Id; if (-not $it) { return }
    Set-CustomFree $it (ConvertFrom-CustomCellArray $e.Canvas.GetCells())
    Save-Store
    if (Get-Command Update-OverAfterEdit -ErrorAction SilentlyContinue) { Update-OverAfterEdit }
}
function Sync-OvEdPanel {
    $e = $script:OvEd; if (-not $e) { return }
    $c = $e.Canvas.Current
    $e.Loading = $true
    try {
        $has = ($null -ne $c)
        foreach ($ctl in $e.Label, $e.Shape, $e.Dup, $e.Del) { $ctl.Enabled = $has }
        foreach ($b in $e.Swatches) { $b.Enabled = $has }
        foreach ($n in $e.NumX, $e.NumY, $e.NumW, $e.NumH) { $n.Enabled = $has }
        $e.Colours.Value = if ($has -and [string]$c.Color) { [Drawing.ColorTranslator]::FromHtml([string]$c.Color) } else { [Drawing.Color]::Empty }
        if ($has) {
            $e.Label.Text = [string]$c.Label
            $e.Shape.SelectedIndex = [Math]::Max(0, [Array]::IndexOf($script:FreeShapes, [int]$c.Shape))
            Set-OvEdNumBox $e.NumX $c.X; Set-OvEdNumBox $e.NumY $c.Y; Set-OvEdNumBox $e.NumW $c.W; Set-OvEdNumBox $e.NumH $c.H
            $e.Name.Text = Tx 'Selected: {0}' (Get-OvEdCellName $c)
        } else { $e.Label.Text = ''; $e.Name.Text = (Tx 'Click a key to edit it') }
        $e.CountLbl.Text = Tx '{0} / {1} keys' $e.Canvas.Count ([OverlayCanvas]::MaxCells)
        $e.UndoBtn.Enabled = $e.Canvas.CanUndo
    } finally { $e.Loading = $false }
}
function Get-OvEdCellName($Cell) {
    if (-not $Cell) { return '' }
    if ([int]$Cell.Code -eq 0) { return $(if ([string]$Cell.Label) { [string]$Cell.Label } else { Tx 'Label' }) }
    $l = [OverlayRenderer]::CustomLabel([int]$Cell.Code, 0)
    switch ($l) { '#up' { return (Tx 'Up') } '#dn' { return (Tx 'Down') } '#lt' { return (Tx 'Left') } '#rt' { return (Tx 'Right') } }
    return $l
}
function Add-OvEdCode([int]$Code) {
    $e = $script:OvEd; if (-not $e) { return }
    if (-not (Test-FreeCode $Code) -or $Code -eq 0) { $e.Status.Text = (Tx 'This key cannot be shown.'); return }
    if ($e.Canvas.Count -ge [OverlayCanvas]::MaxCells) { $e.Status.Text = Tx 'The overlay is full ({0} keys).' ([OverlayCanvas]::MaxCells); return }
    $sz = Get-FreeCellSize $Code
    $cell = New-Object CustomCell $Code, -1, -1, $sz[0], $sz[1]
    if ($e.Canvas.AddCell($cell) -ge 0) { $e.Status.Text = Tx 'Added {0}. Drag it where you want it.' (Get-OvEdCellName $cell) } else { $e.Status.Text = (Tx 'No room left.') }
}
# "Add key": waits (max 8 s) for the first key pressed, keeps only its code, nothing is logged.
function Start-OvEdCapture {
    $e = $script:OvEd; if (-not $e) { return }
    $e.CapArmed = $false; $e.CapUntil = (Get-Date).AddSeconds(8); $e.Capturing = $true
    $e.AddKey.Text = (Tx 'Cancel'); $e.Status.Text = (Tx 'Press a key (Esc cancels)...')
    if (-not $e.CapTimer) { $t = New-Object Windows.Forms.Timer; $t.Interval = 40; $t.Add_Tick({ Step-OvEdCapture }); $e.CapTimer = $t }
    $e.CapTimer.Start()
}
function Stop-OvEdCapture {
    $e = $script:OvEd; if (-not $e) { return }
    $e.Capturing = $false; if ($e.CapTimer) { $e.CapTimer.Stop() }
    if ($e.AddKey) { $e.AddKey.Text = (Tx 'Add key') }
}
function Step-OvEdCapture {
    $e = $script:OvEd; if (-not $e -or -not $e.Capturing) { return }
    $held = [InputCapture]::HeldKey()
    if ((Get-Date) -gt $e.CapUntil -or $held -eq 0x1B) { Stop-OvEdCapture; $e.Status.Text = (Tx 'Cancelled.'); return }
    if (-not $e.CapArmed) { if ($held -eq 0) { $e.CapArmed = $true }; return }   # wait for the click on the button to end
    if ($held -eq 0) { return }
    Stop-OvEdCapture
    Add-OvEdCode $held
}
function Show-OvEdAddMenu {
    $e = $script:OvEd
    $m = New-Object Windows.Forms.ContextMenuStrip
    $add = { param($text, $code) $i = $m.Items.Add($text); $i.Tag = $code; $i.Add_Click({ Add-OvEdCode ([int]$this.Tag) }) }
    foreach ($p in @(@('Mouse left', 1), @('Mouse right', 2), @('Mouse middle', 4), @('Mouse side 1', 5), @('Mouse side 2', 6), @('Wheel up', 300), @('Wheel down', 301))) { & $add (Tx $p[0]) $p[1] }   # i18n: keys
    [void]$m.Items.Add('-')
    foreach ($p in @(@('Controller A', 412), @('Controller B', 413), @('Controller X', 414), @('Controller Y', 415), @('Bumper LB', 408), @('Bumper RB', 409), @('D-pad up', 400), @('D-pad down', 401), @('D-pad left', 402), @('D-pad right', 403), @('View', 405), @('Menu', 404), @('Stick press L3', 406), @('Stick press R3', 407))) { & $add (Tx $p[0]) $p[1] }   # i18n: keys
    [void]$m.Items.Add('-')
    $t = $m.Items.Add((Tx 'Text label')); $t.Add_Click({
        $cell = New-Object CustomCell 0, -1, -1, 1.5, 1
        $cell.Label = (Tx 'Text')
        [void]$script:OvEd.Canvas.AddCell($cell)
    })
    $m.Show($e.AddMore, 0, $e.AddMore.Height)
}
function Set-OvEdCells($Cells, [string]$Message) {
    $e = $script:OvEd
    $e.Canvas.SetCells((ConvertTo-CustomCellArray $Cells))
    Save-OvEdCells; Sync-OvEdPanel
    if ($Message) { $e.Status.Text = $Message }
}
function Confirm-OvEdReplace {
    $e = $script:OvEd
    if ($e.Canvas.Count -eq 0) { return $true }
    return [Dlg2]::Confirm($e.Form, (Tx 'Replace the layout?'), (Tx 'The keys you have now are replaced.'), (Tx 'Replace'), $false)
}
function Invoke-OvEdFortnite {
    $e = $script:OvEd
    $r = Read-FortniteKeyBindings
    if (-not $r.Ok) { $e.Status.Text = [string]$r.Message; return }
    $res = Get-OverFortniteCells $r
    if (-not $res.Count) { $e.Status.Text = (Tx 'No usable keys found in the Fortnite settings.'); return }
    if (-not (Confirm-OvEdReplace)) { return }
    Set-OvEdCells $res.Cells (Tx '{0} keys from your Fortnite settings. {1}' $res.Count $r.Message)
}
function Show-OvEdTemplateMenu {
    $e = $script:OvEd
    $m = New-Object Windows.Forms.ContextMenuStrip
    foreach ($n in $script:OverTemplateNames) { $i = $m.Items.Add((Tx $n)); $i.Tag = $n; $i.Add_Click({ Invoke-OvEdTemplate ([string]$this.Tag) }) }
    $m.Show($e.TplBtn, 0, $e.TplBtn.Height)
}
function Invoke-OvEdTemplate([string]$Name) {
    if (-not (Confirm-OvEdReplace)) { return }
    $lay = if (Get-Command Get-OverLayout -ErrorAction SilentlyContinue) { Get-OverLayout } else { 'qwerty' }
    Set-OvEdCells (Get-OverTemplateCells $Name $lay) (Tx 'Template: {0}.' (Tx $Name))
}

function Build-OverlayEditorForm([string]$Id) {
    $it = Get-OverItem $Id
    if (-not $it -or -not (Test-OverCustomId $Id)) { return $null }
    $lay = if (Get-Command Get-OverLayout -ErrorAction SilentlyContinue) { Get-OverLayout } else { 'qwerty' }
    if (-not (Test-CustomFree $it)) { Convert-CustomToFree $it $lay; Save-Store }   # older overlay: its keys keep their places
    $f = New-Object Windows.Forms.Form
    $f.StartPosition = 'CenterParent'; $f.MaximizeBox = $false; $f.MinimizeBox = $false; $f.ShowInTaskbar = $false
    $f.ClientSize = New-Object Drawing.Size(960, 620); $f.BackColor = [Th]::Bg; $f.KeyPreview = $false
    $e = @{ Form = $f; Id = $Id; Loading = $false; Capturing = $false; CapTimer = $null; CapArmed = $false; CapUntil = [DateTime]::MinValue; Orig = (ConvertTo-FreeCells @($it.free)) }
    $script:OvEd = $e

    # toolbar
    $e.UndoBtn = New-OvEdButton $f (Tx 'Undo') 16 14 70 30
    $e.UndoBtn.Add_Click({ $script:OvEd.Canvas.Undo(); Sync-OvEdPanel })
    [void](New-OvEdLabel $f (Tx 'Snap') 100 20 36 20 $true)
    $snap = Add-Combo $f @((Tx 'Off' -C snap), (Tx '1/4 key'), (Tx '1/2 key'), (Tx '1 key')) 138 14 100; $snap.Height = 30
    $snap.SelectedIndex = 1; $e.SnapBox = $snap
    $snap.Add_SelectionChangeCommitted({ $script:OvEd.Canvas.SnapStep = @(0, 0.25, 0.5, 1)[$this.SelectedIndex] })
    $e.TplBtn = New-OvEdButton $f (Tx 'Template') 250 14 90 30
    $e.TplBtn.Add_Click({ Show-OvEdTemplateMenu })
    $e.FortBtn = New-OvEdButton $f (Tx 'From Fortnite') 348 14 120 30
    $e.FortBtn.Add_Click({ Invoke-OvEdFortnite })
    $e.FortBtn.Visible = [bool]$script:FortnitePart   # reads Fortnite's keys: its plugin only
    $e.ClearBtn = New-OvEdButton $f (Tx 'Clear') 476 14 64 30
    $e.ClearBtn.Add_Click({ if (Confirm-OvEdReplace) { $script:OvEd.Canvas.ClearAll(); Save-OvEdCells; Sync-OvEdPanel } })

    # canvas
    $cv = New-Object OverlayCanvas; $cv.SetBounds(16, 56, 656, 440); $f.Controls.Add($cv); $e.Canvas = $cv
    $cv.SetCells((ConvertTo-CustomCellArray $it.free))
    $cv.Add_Changed({ if (-not $script:OvEd.Loading) { Save-OvEdCells; Sync-OvEdPanel } })
    $cv.Add_SelectionChanged({ Sync-OvEdPanel })
    $e.Hint = New-OvEdLabel $f (Tx 'Drag to move. Corners resize. Arrows nudge. Alt ignores the grid.') 16 502 656 20 $true

    # right panel: simple
    $x = 684
    [void](New-OvEdLabel $f (Tx 'Add') $x 14 240 20 $true)
    $e.AddKey = New-OvEdButton $f (Tx 'Add key') $x 38 116 34 $true
    $e.AddKey.Add_Click({ if ($script:OvEd.Capturing) { Stop-OvEdCapture; $script:OvEd.Status.Text = (Tx 'Cancelled.') } else { Start-OvEdCapture } })
    $e.AddMore = New-OvEdButton $f (Tx 'Mouse, pad or text') ($x + 124) 38 136 34
    $e.AddMore.Add_Click({ Show-OvEdAddMenu })
    $e.CountLbl = New-OvEdLabel $f '' $x 76 260 18 $true
    $div = New-Object Windows.Forms.Panel; $div.BackColor = [Th]::Line; $div.SetBounds($x, 100, 260, 1); $f.Controls.Add($div)
    $e.Name = New-OvEdLabel $f '' $x 110 260 22
    $e.Name.Font = [Th]::Semi(10)
    [void](New-OvEdLabel $f (Tx 'Label (max 6 characters)') $x 138 262 18 $true)
    $tb = New-Object TInput; $tb.SetBounds($x, 156, 260, 32); $tb.MaxLength = 6
    $f.Controls.Add($tb); $e.Label = $tb
    $tb.Add_TextChanged({ $e2 = $script:OvEd; if ($e2.Loading) { return }; $c = $e2.Canvas.Current; if ($c) { $c.Label = $this.Text; $e2.Canvas.Touch($false); Save-OvEdCells } })
    [void](New-OvEdLabel $f (Tx 'Shape') $x 194 100 18 $true)
    $sh = Add-Combo $f @($script:FreeShapeNames | ForEach-Object { Tx $_ }) $x 212 130; $sh.Height = 30
    $e.Shape = $sh
    $sh.Add_SelectionChangeCommitted({ $e2 = $script:OvEd; if ($e2.Loading) { return }; $c = $e2.Canvas.Current; if ($c -and $this.SelectedIndex -ge 0) { $c.Shape = $script:FreeShapes[$this.SelectedIndex]; $e2.Canvas.Touch($true); Save-OvEdCells } })
    [void](New-OvEdLabel $f (Tx 'Colour') $x 250 100 18 $true)
    # the app's round swatches
    $sw = New-Object Swatches; $sw.Colors = [Drawing.Color[]]@($script:OvEdColors | ForEach-Object { [Drawing.ColorTranslator]::FromHtml($_) })
    $sw.SetBounds(($x - 5), 270, (34 * @($script:OvEdColors).Count), 32); $sw.Value = [Drawing.Color]::Empty; $f.Controls.Add($sw)
    $sw.Add_ValueChanged({ $v = $this.Value; Set-OvEdColor ('#{0:X2}{1:X2}{2:X2}' -f [int]$v.R, [int]$v.G, [int]$v.B) })
    $e.Colours = $sw; $e.Swatches = @($sw)
    $auto = New-OvEdButton $f (Tx 'Auto') $x 306 62 28
    $auto.Add_Click({ Set-OvEdColor '' }); $e.Swatches += $auto
    $own = New-OvEdButton $f (Tx 'Pick...') ($x + 68) 306 70 28
    $own.Add_Click({ $got = [ColorPick]::Pick($script:OvEd.Form, [Th]::Accent, $null, $false); if ($null -ne $got) { Set-OvEdColor ([ColorPick]::Hex($got)) } })
    $e.Swatches += $own
    $e.Dup = New-OvEdButton $f (Tx 'Duplicate') $x 348 126 32
    $e.Dup.Add_Click({ [void]$script:OvEd.Canvas.DuplicateSelected() })
    $e.Del = New-OvEdButton $f (Tx 'Delete') ($x + 134) 348 126 32
    $e.Del.Add_Click({ $script:OvEd.Canvas.DeleteSelected() })

    # advanced
    $adv = Add-Switch $f (Tx 'Advanced') $x 390 140
    $e.AdvBox = $adv
    $e.AdvControls = @()
    # the app's own boxes, with a dot decimal whatever the Windows language (the stock spinners showed '1,00')
    foreach ($m in @(@('NumX', 'X', 0, 60, 0, 0), @('NumY', 'Y', 0, 40, 130, 0), @('NumW', 'W', 0.5, 12, 0, 34), @('NumH', 'H', 0.5, 8, 130, 34))) {
        $l = New-OvEdLabel $f $m[1] ($x + $m[4]) (427 + $m[5]) 20 20 $true
        $n = New-Object TInput; $n.SetBounds(($x + $m[4] + 20), (421 + $m[5]), 96, 30); $n.Tag = @([double]$m[2], [double]$m[3])
        $f.Controls.Add($n); $n.Add_TextChanged({ Set-OvEdNumbers }); $n.Add_Leave({ Sync-OvEdPanel })
        $e[$m[0]] = $n; $e.AdvControls += $l, $n
    }
    $b1 = New-OvEdButton $f (Tx 'Snap all') $x 494 82 28; $b1.Add_Click({ $script:OvEd.Canvas.SnapAll() }); $e.AdvControls += $b1
    $b2 = New-OvEdButton $f (Tx 'To front') ($x + 88) 494 82 28; $b2.Add_Click({ $script:OvEd.Canvas.MoveToFront() }); $e.AdvControls += $b2
    $b3 = New-OvEdButton $f (Tx 'Top left') ($x + 176) 494 84 28; $b3.Add_Click({ $script:OvEd.Canvas.Normalize() }); $e.AdvControls += $b3
    $adv.Add_CheckedChanged({ foreach ($c in $script:OvEd.AdvControls) { $c.Visible = [bool]$this.Checked } })
    foreach ($c in $e.AdvControls) { $c.Visible = $false }

    # bottom
    $e.Status = New-OvEdLabel $f '' 16 580 640 24 $true
    $done = New-OvEdButton $f (Tx 'Done') 842 576 100 34 $true
    $done.Add_Click({ Stop-OvEdCapture; $script:OvEd.Form.DialogResult = 'OK'; $script:OvEd.Form.Close() })
    $cancel = New-OvEdButton $f (Tx 'Cancel') 734 576 100 34
    $cancel.Add_Click({ Stop-OvEdCapture; Set-OvEdCells $script:OvEd.Orig ''; $script:OvEd.Form.DialogResult = 'Cancel'; $script:OvEd.Form.Close() })   # i18n-ok
    $f.Add_FormClosing({ Stop-OvEdCapture; if ($script:OvEd -and $script:OvEd.CapTimer) { $script:OvEd.CapTimer.Dispose() } })
    Add-OvEdChrome $f (Tx 'Edit layout')
    Sync-OvEdPanel
    return $f
}
function Set-OvEdColor([string]$Hex) {
    $e = $script:OvEd; if (-not $e -or $e.Loading) { return }
    $c = $e.Canvas.Current; if (-not $c) { return }
    $c.Color = $Hex; $e.Canvas.Touch($true); Save-OvEdCells; Sync-OvEdPanel
}
# One typed number: a dot or a comma, inside the box's range, else $null (half-typed text changes nothing).
function Get-OvEdNumber($Box) {
    $t = ([string]$Box.Text).Trim().Replace(',', '.')
    if ($t -notmatch '\A\d{1,3}(\.\d{0,4})?\z') { return $null }
    $v = [double]::Parse($t, [Globalization.CultureInfo]::InvariantCulture)
    if ($v -lt $Box.Tag[0] -or $v -gt $Box.Tag[1]) { return $null }
    return $v
}
# Shows a cell value in its box; the box being typed in keeps its text while it already means that value.
function Set-OvEdNumBox($Box, [double]$Value) {
    $v = Get-OvEdNumber $Box
    if ($Box.ContainsFocus -and $null -ne $v -and [Math]::Abs($v - $Value) -lt 0.005) { return }
    $Box.Text = $Value.ToString('0.00', [Globalization.CultureInfo]::InvariantCulture)
}
function Set-OvEdNumbers {
    $e = $script:OvEd; if (-not $e -or $e.Loading) { return }
    $c = $e.Canvas.Current; if (-not $c) { return }
    $x = Get-OvEdNumber $e.NumX; $y = Get-OvEdNumber $e.NumY; $w = Get-OvEdNumber $e.NumW; $h = Get-OvEdNumber $e.NumH
    if ($null -eq $x -or $null -eq $y -or $null -eq $w -or $null -eq $h) { return }
    if ([Math]::Abs($c.X - $x) -lt 0.005 -and [Math]::Abs($c.Y - $y) -lt 0.005 -and [Math]::Abs($c.W - $w) -lt 0.005 -and [Math]::Abs($c.H - $h) -lt 0.005) { return }
    $c.X = [single]$x; $c.Y = [single]$y; $c.W = [single]$w; $c.H = [single]$h
    $e.Canvas.Touch($true); Save-OvEdCells; Sync-OvEdPanel
}
# Opens the editor for one custom overlay (modal). The overlay stays live while it is open.
function Show-OverlayEditor([string]$Id) {
    $f = Build-OverlayEditorForm $Id
    if (-not $f) { return }
    try { [void]$f.ShowDialog($script:Form) } finally { $f.Dispose(); $script:OvEd = $null }
    if (Get-Command Sync-OverlaysUi -ErrorAction SilentlyContinue) { Sync-OverlaysUi }
}
# -Shots: the editor window drawn off-screen with a sample layout (never shown on the real screen).
function Save-OverlayEditorShots([string]$Dir) {
    $ids = @(Get-OverCustomIds)
    $made = $null
    if (-not $ids.Count) { $made = New-OverCustom 'WASD + mouse' }   # i18n-ok
    $id = @(Get-OverCustomIds)[0]
    if (-not $id) { return }
    try {
        $f = Build-OverlayEditorForm $id
        $f.StartPosition = 'Manual'; $f.Location = New-Object Drawing.Point(-30000, -30000); $f.Show()   # i18n-ok
        $e = $script:OvEd; $e.Canvas.Selected = 0; Sync-OvEdPanel
        $e.AdvBox.Checked = $true
        $f.Refresh()
        $bmp = New-Object Drawing.Bitmap($f.Width, $f.Height)   # whole window (title bar included)
        $f.DrawToBitmap($bmp, (New-Object Drawing.Rectangle(0, 0, $bmp.Width, $bmp.Height)))
        $bmp.Save((Join-Path $Dir 'OverlayEditor-advanced.png')); $bmp.Dispose()
        # simple mode with a coloured controller layout (the original cells come back afterwards)
        $e.AdvBox.Checked = $false
        $cells = Get-OverTemplateCells 'Controller' 'qwerty'   # i18n-ok
        $cols = '#FF3B5C', '#FFD60A', '#00D9FF', '#00FF78'
        for ($i = 0; $i -lt [Math]::Min(4, @($cells).Count); $i++) { $cells[$i].color = $cols[$i] }
        Set-OvEdCells $cells ''
        $e.Canvas.Selected = 0; Sync-OvEdPanel
        $f.Refresh()
        $bmp = New-Object Drawing.Bitmap($f.Width, $f.Height)
        $f.DrawToBitmap($bmp, (New-Object Drawing.Rectangle(0, 0, $bmp.Width, $bmp.Height)))
        $bmp.Save((Join-Path $Dir 'OverlayEditor-simple.png')); $bmp.Dispose()
        $f.Close(); $f.Dispose(); $script:OvEd = $null
    } catch { Write-Log WARN "Overlay editor shot: $($_.Exception.Message)" }
    if ($made) { Remove-OverCustom $made -Force }
}
