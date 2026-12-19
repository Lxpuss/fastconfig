# Petites fonctions pour construire l'interface sans repeter le meme code partout.
Add-Type -AssemblyName System.Windows.Forms, System.Drawing

function New-Page($Parent) {
    $p = New-Object System.Windows.Forms.Panel
    $p.Dock = 'Fill'; $p.BackColor = [Th]::Bg; $p.Visible = $false; $p.AutoScroll = $false
    $Parent.Controls.Add($p)
    return $p
}

function Add-Text($Parent, [string]$Text, [int]$X, [int]$Y, [int]$W, [int]$H = 22, [double]$Size = 9.5, [string]$Tone = 'Text', [switch]$Bold) {
    $l = New-Object TLabel   # drawn like the custom controls (grayscale Inter, optically centred), src\ui\Controls.cs
    $l.Text = $Text; $l.UseMnemonic = $false; $l.AutoSize = $false
    $l.SetBounds($X, $Y, $W, $H)
    $style = if ($Bold) { [Drawing.FontStyle]::Bold } else { [Drawing.FontStyle]::Regular }
    # type scale: secondary (Muted) text in Inter Regular, labels Medium, titles SemiBold (docs\REVIEW-v1-beauty.md 14)
    $l.Font = if ($Bold -and $Size -ge 12) { [Th]::H($Size) } elseif ($Tone -eq 'Muted' -and -not $Bold) { [Th]::Reg($Size) } else { [Th]::F($Size, $style) }
    $l.ForeColor = [Th]::$Tone
    $l.BackColor = $Parent.BackColor
    $Parent.Controls.Add($l)
    return $l
}

function Add-Card($Parent, [string]$Title, [int]$X, [int]$Y, [int]$W, [int]$H) {
    $c = New-Object TCard
    $c.Title = $Title.ToUpper(); $c.SetBounds($X, $Y, $W, $H)
    $Parent.Controls.Add($c)
    return $c
}

# One button-size rule (docs\REVIEW-v1-beauty.md 17): three heights only, small 30 (inside cards and rows), regular 36
# (page actions, dialogs), hero 48 (Home, first run). A height asked between them snaps to the nearest size and the
# button keeps its vertical centre, so rows stay aligned. Icon-sized buttons (under 28 px) are left alone.
function Get-BtnHeight([int]$H) {
    if ($H -lt 28 -or $H -gt 56) { return $H }
    if ($H -le 33) { return 30 }
    if ($H -le 42) { return 36 }
    return 48
}

function Add-Btn($Parent, [string]$Text, [int]$X, [int]$Y, [int]$W, [int]$H = 36, [switch]$Primary, [switch]$Danger, [switch]$Flat, [switch]$NoSnap) {
    if (-not $NoSnap) { $h2 = Get-BtnHeight $H; $Y += [int][Math]::Floor(($H - $h2) / 2); $H = $h2 }
    $b = New-Object TButton
    $b.Text = $Text; $b.SetBounds($X, $Y, $W, $H)
    if ($Primary) { $b.Primary = $true }
    if ($Danger) { $b.Danger = $true }
    if ($Flat) { $b.Flat = $true }
    $Parent.Controls.Add($b)
    return $b
}

function Add-Switch($Parent, [string]$Text, [int]$X, [int]$Y, [int]$W = 340) {
    $t = New-Object TToggle
    $t.Text = $Text; $t.SetBounds($X, $Y, $W, 28)
    $Parent.Controls.Add($t)
    return $t
}

# Ligne "libelle  [=====o-----]  valeur". $Fmt : scriptblock qui transforme la valeur en texte.
function Add-SliderRow($Parent, [string]$Text, [int]$X, [int]$Y, [int]$W, [int]$Min, [int]$Max, [scriptblock]$Fmt = { param($v) "$v" }, [int]$LabelW = 150, [int]$ValW = 84) {
    # label and value share the slider's height and are centred on its track (same baseline on every row)
    $lab = Add-Text $Parent $Text $X $Y $LabelW 34 9.5 'Text'
    $lab.TextAlign = 'MiddleLeft'; $lab.AutoEllipsis = $true
    $s = New-Object TSlider
    $s.Minimum = $Min; $s.Maximum = $Max; $s.SetBounds($X + $LabelW - 10, $Y, $W - $LabelW - $ValW + 10, 34)
    $Parent.Controls.Add($s)
    $val = Add-Text $Parent '' ($X + $W - $ValW + 4) $Y ($ValW - 4) 34 9.5 'Text' -Bold
    $val.TextAlign = 'MiddleRight'
    $row = [pscustomobject]@{ Slider = $s; Label = $lab; Value = $val; Fmt = $Fmt }
    $show = { param($r) $r.Value.Text = [string](& $r.Fmt $r.Slider.Value); $r.Slider.BubbleText = $r.Value.Text }   # BubbleText: the box shown while dragging
    $s.Add_ValueChanged(({ & $show $row }).GetNewClosure())
    & $show $row
    return $row
}

function Set-SliderRow($Row, [int]$Value) {
    $Row.Slider.Value = $Value
    $Row.Value.Text = [string](& $Row.Fmt $Row.Slider.Value); $Row.Slider.BubbleText = $Row.Value.Text
}

function Add-Combo($Parent, [string[]]$Items, [int]$X, [int]$Y, [int]$W) {
    $c = New-Object TCombo
    foreach ($i in $Items) { [void]$c.Items.Add($i) }
    $c.SetBounds($X, $Y, $W, 36)
    if ($Items.Count -gt 0) { $c.SelectedIndex = 0 }
    $Parent.Controls.Add($c)
    return $c
}

function Set-ComboItems($Combo, [string[]]$Items) {
    $Combo.Items.Clear()
    foreach ($i in $Items) { [void]$Combo.Items.Add($i) }
}

function ConvertTo-Color([string]$Hex) {
    try { return [Drawing.ColorTranslator]::FromHtml($Hex) } catch { return [Drawing.Color]::FromArgb(0, 255, 120) }
}

function ConvertFrom-Color([Drawing.Color]$C) { '#{0:X2}{1:X2}{2:X2}' -f $C.R, $C.G, $C.B }

# Icone de la zone de notification (dessinee, pas de fichier .ico a fournir).
function New-AppIcon {
    $bmp = New-Object Drawing.Bitmap 32, 32
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAliasGridFit'
    [Th]::DrawLogo($g, 1, 1, 30, $false)
    $g.Dispose()
    return [Drawing.Icon]::FromHandle($bmp.GetHicon())
}

# ---------------- Page layout helpers (moved from Pages.ps1, unchanged) ----------------
# Layout grid shared by the pages (v1, plain): content x 40..800, title at y 28, first card at y 88,
# 16 px between cards, 22 px inside a card, captions at y 20, first control at y 46.
function Add-PageHeader($Page, [string]$Title, [string]$Sub = '') {
    # The page title (docs\looks\v2.html): big italic Bahnschrift, drawn by PageTitle (HomeViews.cs). As wide as its text
    # (it follows Text), so it never hides a tab strip or switch placed at the top right; it slides in when the page opens.
    $t = New-Object PageTitle; $t.Rule = $false; $t.AutoWidth = $true; $t.Name = 'PageTitle'; $t.Text = $Title
    $t.SetBounds(38, 18, $t.TextRight + 4, 50); $Page.Controls.Add($t)
    if ($Sub) { return (Add-Text $Page $Sub 40 62 700 20 9.5 'Muted') }
}

# Switch in the page header, its label ending on the right edge of the content.
function Add-HeaderSwitch($Page, [string]$Text, [int]$Right = 800) {
    $w = 70 + [Windows.Forms.TextRenderer]::MeasureText($Text, [Th]::F(9.5, [Drawing.FontStyle]::Regular)).Width   # GDI+ draws a bit wider than GDI measures
    return (Add-Switch $Page $Text ($Right - $w) 30 $w)
}

# Interrupteur du module, en haut a droite de la page (full product only).
function Add-ModuleHeaderSwitch($Page, [string]$Key, [string]$Path) {
    $sw = Add-HeaderSwitch $Page 'Enabled'
    $script:UI[$Key] = $sw
    Bind-Switch $sw $Path { Sync-ModuleSwitches }
    return $sw
}

# Quiet sentence-case label above a group of controls.
function Add-Caption($Parent, [string]$Text, [int]$X, [int]$Y, [int]$W = 300) {
    $l = Add-Text $Parent $Text $X $Y $W 18 9 'Text'   # not dimmer than the rows under it
    $l.Font = [Th]::H(9.5)
    return $l
}

# Hairline between two groups inside a card (instead of another box).
function Add-Divider($Parent, [int]$X, [int]$Y, [int]$W, [int]$H = 1) {
    $d = New-Object Windows.Forms.Label
    $d.AutoSize = $false; $d.SetBounds($X, $Y, $W, $H); $d.BackColor = [Th]::Line; $d.Text = ''
    $Parent.Controls.Add($d)
    return $d
}

# Muted helper line placed under a switch label (aligned with the label text, not the switch).
function Add-SwitchNote($Parent, [string]$Text, $Switch, [int]$W = 300) {
    return (Add-Text $Parent $Text ($Switch.Left + 58) ($Switch.Top + 26) $W 18 8.5 'Muted')
}

# Primary button laid out by its visible rectangle (the control keeps a 6 px margin, used by the full build's glow).
function Add-PrimaryBtn($Parent, [string]$Text, [int]$X, [int]$Y, [int]$W, [int]$H = 36) {
    $h2 = Get-BtnHeight $H; $Y += [int][Math]::Floor(($H - $h2) / 2); $H = $h2
    $b = Add-Btn $Parent $Text ($X - 6) ($Y - 6) ($W + 13) ($H + 13) -Primary -NoSnap
    $b.KeepPad = $true
    return $b
}

# A fold header: a flat row "> More options" that opens / closes what sits under it. The state is remembered between runs
# (settings.uiOpen, Get-UiFold / Set-UiFold in src\core\Storage.ps1). $OnChange runs after each toggle with the new state
# (the page shows / hides its controls and re-stacks). Returns the button; Set-FoldHeader redraws it for a state.
function Set-FoldHeader($Btn, [bool]$Open) {
    $Btn.Text = $(if ($Open) { [string][char]0x25BE } else { [string][char]0x25B8 }) + '  ' + [string]$Btn.Tag.Text
    $Btn.Invalidate()
}
function Add-FoldHeader($Parent, [string]$Name, [string]$Text, [int]$X, [int]$Y, [int]$W, [scriptblock]$OnChange) {
    $b = Add-Btn $Parent '' $X $Y $W 36 -Flat
    $b.Tag = [pscustomobject]@{ Name = $Name; Text = $Text; After = $OnChange }
    $b.AccessibleName = $Text
    Set-FoldHeader $b (Get-UiFold $Name)
    $b.Add_Click({
        $o = -not (Get-UiFold $this.Tag.Name)
        Set-UiFold $this.Tag.Name $o
        Set-FoldHeader $this $o
        if ($this.Tag.After) { & $this.Tag.After $o }
    })
    return $b
}
