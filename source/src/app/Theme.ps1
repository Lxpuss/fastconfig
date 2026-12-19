# The app's colours, applied live (docs\THEME-API.md). Dot-sourced by src\app\MainWindow.ps1.
# Saved: settings.theme / bgColor / textColor / accent / accent2 / accent3 / themeAreas / userThemes. A "look" is a hashtable
# @{ A; B; C; Bg; Text; Theme; X }: accent (name or '#RRGGBB'), the gradient's other stops, background, text, 'dark' | 'light',
# and the other colour areas as text (ConvertTo-ThemeAreaText, src\core\Storage.ps1: gradients, side bar, panels, titles).
# A change never restarts anything: Th gets the new colours and the window on screen follows (src\ui\ThemeLive.cs).

$script:Accents = [ordered]@{
    'Lime' = @(184, 221, 60); 'White' = @(255, 255, 255); 'Blue' = @(64, 140, 255); 'Green' = @(60, 200, 120); 'Purple' = @(150, 100, 255); 'Orange' = @(255, 145, 60); 'Pink' = @(245, 90, 160)   # i18n: keys
}
$script:ThemeColours = @{ dark = @('#101110', '#ECEEE7'); light = @('#F6F6F1', '#191A16') }
$script:ThemePreview = $null   # a look shown but not saved
$script:ThemeLiveLight = $false   # the colour picker is open: previews skip Update-ThemedViews (it runs once when the picker closes)

function Test-ThemeHex([string]$V) { $V -match '\A#[0-9A-Fa-f]{6}\z' }
function ConvertTo-ThemeColor([string]$V) { [Drawing.ColorTranslator]::FromHtml($V) }
function Test-LightColor([Drawing.Color]$C) { [Th]::Contrast($C, [Drawing.Color]::Black) -ge [Th]::Contrast($C, [Drawing.Color]::White) }

function Get-SavedTheme {
    $s = $script:Store.settings
    @{ A = [string]$s.accent; B = [string]$s.accent2; C = [string]$s.accent3; Bg = [string]$s.bgColor; Text = [string]$s.textColor; X = [string]$s.themeAreas
       Theme = $(if ([string]$s.theme -eq 'light' -or $env:TRYHARD_THEME -eq 'light') { 'light' } else { 'dark' }) }   # i18n-ok
}
# What is on screen: the preview if there is one, else what is saved.
function Get-CurrentTheme { if ($script:ThemePreview) { return $script:ThemePreview.Clone() }; return (Get-SavedTheme) }
function Test-SameTheme($X, $Y) { foreach ($k in 'A', 'B', 'C', 'Bg', 'Text', 'X') { if ([string]$X[$k] -ne [string]$Y[$k]) { return $false } }; return $true }   # i18n-ok

# Background and text of a look, the theme's own where it has none.
function Get-LookColours($Look = $null) {
    if (-not $Look) { $Look = Get-CurrentTheme }
    $d = $script:ThemeColours[$(if ([string]$Look.Theme -eq 'light') { 'light' } else { 'dark' })]
    $bg = [string]$Look.Bg; $tx = [string]$Look.Text
    [pscustomobject]@{
        Custom = ((Test-ThemeHex $bg) -or (Test-ThemeHex $tx))
        Bg = ConvertTo-ThemeColor $(if (Test-ThemeHex $bg) { $bg } else { $d[0] })
        Text = ConvertTo-ThemeColor $(if (Test-ThemeHex $tx) { $tx } else { $d[1] })
    }
}
function Get-LookKey { $s = $script:Store.settings; '{0}|{1}|{2}|{3}' -f $s.theme, $s.bgColor, $s.textColor, $s.themeAreas }

# The areas text as a table: name -> @{ C = colours; Angle }.
function ConvertTo-ThemeAreaMap([string]$Text) {
    $map = @{}
    foreach ($part in (ConvertTo-ThemeAreaText $Text).Split(';')) {
        if ($part -notmatch '\A([a-z]+)=([^@]*)@(\d+)\z') { continue }
        $map[$Matches[1]] = @{ C = [string[]]@(([string]$Matches[2]).Split(',') | Where-Object { $_ }); Angle = [int]$Matches[3] }
    }
    return $map
}
function ConvertFrom-ThemeAreaMap($Map) {
    return (ConvertTo-ThemeAreaText (@(foreach ($k in @($Map.Keys)) { '{0}={1}@{2}' -f $k, (@($Map[$k].C) -join ','), $Map[$k].Angle }) -join ';'))
}

# The accent of a look as the app will paint it (before the readability safeguard of [Th]::SetAccent).
function Get-ThemeAccentColor([string]$Name, [bool]$Light) {
    if (Test-ThemeHex $Name) { return (ConvertTo-ThemeColor $Name) }
    $c = $script:Accents[$Name]; if (-not $c) { $Name = 'Lime'; $c = $script:Accents['Lime'] }   # i18n-ok
    if ($Name -eq 'Lime' -and $Light) { $c = @(180, 218, 46) }
    return [Drawing.Color]::FromArgb($c[0], $c[1], $c[2])
}

function Set-AppColours {
    $c = Get-LookColours
    if ($c.Custom) { [Th]::SetColors($c.Bg, $c.Text) }   # no custom colour: the theme's own tokens, unchanged
    [Areas]::Apply([string](Get-CurrentTheme).X)
    $script:LookApplied = Get-LookKey
}
# Sets every Th token from the look, then moves the window that is already built over to them.
function Set-LookNow {
    $t = $script:LookNext
    $before = [ThemeLive]::Capture()
    [Th]::ApplyTheme(([string]$t.Theme -eq 'light'))
    $c = Get-LookColours $t
    if ($c.Custom) { [Th]::SetColors($c.Bg, $c.Text) }
    [Areas]::Apply([string]$t.X)
    [Th]::SetAccent((Get-ThemeAccentColor ([string]$t.A) ([Th]::Light)))
    $two = foreach ($v in @([string]$t.B, [string]$t.C)) { if (Test-ThemeHex $v) { ConvertTo-ThemeColor $v } else { [Drawing.Color]::Empty } }
    [Th]::SetStops($two[0], $two[1])
    $script:LookApplied = Get-LookKey
    if (-not $script:Form -or $script:Form.IsDisposed) { return }
    $u = $script:UI
    # the window, its menus, and anything built but not attached to it right now
    $roots = New-Object 'Collections.Generic.List[System.Windows.Forms.Control]'
    $roots.Add($script:Form)
    foreach ($m in @($u.TrayMenu, $script:NavMenu)) { if ($m) { $roots.Add($m) } }
    foreach ($v in @($u.Values)) { if ($v -is [Windows.Forms.Control] -and $v -isnot [Windows.Forms.Form] -and -not $v.IsDisposed -and -not $v.Parent) { $roots.Add($v) } }
    [void][ThemeLive]::Recolor($roots.ToArray(), $script:Side, $before)
    if (-not $script:ThemeLiveLight) { Update-ThemedViews }   # a colour being dragged in the picker: the views follow once, when it closes
}
# Views that keep a colour in their data or in a picture: drawn again. Only those already built.
function Update-ThemedViews {
    $u = $script:UI
    foreach ($step in @(
            @('Update-Ui', [bool]$u.StateTitle), @('Sync-SettingsAccent', [bool]($u.SAccent -or $u.SEditor)), @('Sync-PeScreen', [bool]$u.PeShape),
            @('Update-GamesUi', [bool]$u.GameList), @('Update-HistoryUi', [bool]($script:Pages -and $script:Pages.Contains('History'))))) {   # i18n-ok
        if ($step[1] -and (Test-Path ('Function:\' + $step[0]))) { try { & $step[0] } catch { Write-Log WARN "$($step[0]) after a theme change: $($_.Exception.Message)" } }
    }
}
function Update-AppLook($Look, [switch]$Animate) {
    $script:LookNext = $Look
    if ($script:Form -and -not $script:Form.IsDisposed) { [ThemeFade]::Run($script:Form, [bool]$Animate, [Action] { Set-LookNow }) }
    else { Set-LookNow }
}
# The saved look, with this accent (startup, after a backup import).
function Set-AppAccent([string]$Name) {
    $script:ThemePreview = $null
    $t = Get-SavedTheme; if ($Name) { $t.A = $Name }
    Update-AppLook $t
}
# Cancel a preview.
function Restore-AppTheme([switch]$Animate) {
    $script:ThemePreview = $null
    Update-AppLook (Get-SavedTheme) -Animate:$Animate
}

# Readability, the same rule everywhere. Text that cannot be read is replaced; an area's colours the text cannot be read
# on are pulled away from it. $script:ThemeAdjusted says that something was changed (the editor tells the player).
function Repair-ThemeLook($look, [string]$Areas) {
    $script:ThemeAdjusted = $false
    $map = ConvertTo-ThemeAreaMap $Areas
    if (-not $look.B) { $map.Remove('accent') }
    $toColors = { param($hex) , [Drawing.Color[]]@($hex | ForEach-Object { ConvertTo-ThemeColor $_ }) }
    $tone = { param($name, $ink, $min)
        $was = [string[]]@($map[$name].C)
        $now = [string[]]@([Th]::Tone((& $toColors $was), $ink, $min) | ForEach-Object { [ColorPick]::Hex($_) })
        if (($now -join ',') -ne ($was -join ',')) { $script:ThemeAdjusted = $true; $map[$name].C = $now }
    }
    if ($map.bg) {
        $stops = & $toColors $map.bg.C
        $mid = (New-Object AreaFill -Property @{ C = $stops }).Average
        $look.Theme = if (Test-LightColor $mid) { 'light' } else { 'dark' }   # i18n-ok
        $want = ConvertTo-ThemeColor $(if ($look.Text) { $look.Text } else { $script:ThemeColours[$look.Theme][1] })
        $ink = [Th]::InkOver($stops, $want)
        if ($look.Text -and $ink.ToArgb() -ne $want.ToArgb()) { $script:ThemeAdjusted = $true }
        & $tone 'bg' $ink 4.5
        $look.Bg = $map.bg.C[0]; $look.Text = [ColorPick]::Hex($ink)
    } elseif ($look.Bg -or $look.Text) {
        $c = Get-LookColours $look
        $ok = [Th]::ReadableText($c.Bg, $c.Text)
        if ($ok.ToArgb() -ne $c.Text.ToArgb()) { $look.Text = [ColorPick]::Hex($ok); $script:ThemeAdjusted = $true }
    }
    $c = Get-LookColours $look
    $behind = if ($map.bg) { (New-Object AreaFill -Property @{ C = (& $toColors $map.bg.C) }).Average } else { $c.Bg }
    $text = if ($look.Text) { ConvertTo-ThemeColor $look.Text } else { $c.Text }
    if ($map.side) { & $tone 'side' ([Th]::InkOver((& $toColors $map.side.C), $text)) 4.5 }   # the side bar picks its own ink
    if ($map.panel) { & $tone 'panel' $text 4.5 }
    if ($map.title) { & $tone 'title' $behind 3.0 }   # large text on the background
    $look.X = ConvertFrom-ThemeAreaMap $map
}

function Set-AppTheme {
    param([string]$Accent = '', [string]$Accent2 = '', [string]$Accent3 = '', [string]$Background = '', [string]$Text = '', [string]$Theme = '', [string]$Areas = '', [switch]$Animate, [switch]$Save)
    $now = Get-CurrentTheme
    if (-not $Accent) { $Accent = $now.A }
    if (-not (Test-ThemeHex $Accent) -and -not $script:Accents.Contains($Accent)) { $Accent = 'Lime' }   # i18n-ok
    if ((Test-ThemeHex $Accent) -and $Accent -ieq '#B8DE3C') { $Accent = 'Lime' }   # i18n-ok
    if (-not (Test-ThemeHex $Accent2)) { $Accent2 = ''; $Accent3 = '' }
    if (-not (Test-ThemeHex $Accent3)) { $Accent3 = '' }
    if (-not (Test-ThemeHex $Background)) { $Background = '' }
    if (-not (Test-ThemeHex $Text)) { $Text = '' }
    if (@('dark', 'light') -notcontains $Theme) {   # i18n-ok
        $Theme = if ($Background) { if (Test-LightColor (ConvertTo-ThemeColor $Background)) { 'light' } else { 'dark' } }   # i18n-ok
            elseif ($now.Bg) { 'dark' } else { $now.Theme }   # i18n-ok
    }
    $look = @{ A = $Accent; B = $Accent2; C = $Accent3; Bg = $Background; Text = $Text; Theme = $Theme; X = '' }
    Repair-ThemeLook $look $Areas
    if ($Save) {
        $s = $script:Store.settings
        $s.theme = $look.Theme; $s.bgColor = $look.Bg; $s.textColor = $look.Text; $s.accent = $look.A; $s.accent2 = $look.B; $s.accent3 = $look.C; $s.themeAreas = $look.X
        Save-Store
        $script:ThemePreview = $null
    } else { $script:ThemePreview = $look }
    Update-AppLook $look -Animate:$Animate
}

# ---------------- palettes: the 2 built-ins, then the user's saved themes ----------------
# Bg '' = the theme's own colours.
function Get-BuiltInPalettes {
    @(
        @{ Name = (Tx 'Lime'); A = 'Lime'; B = ''; C = ''; Bg = ''; Text = ''; Theme = ''; X = ''; BuiltIn = $true },   # i18n-ok
        @{ Name = (Tx 'Cherry blossom'); A = '#FF9EC0'; B = '#F2689C'; C = '#B94E8C'; Bg = '#FFF4F7'; Text = '#3A1426'; Theme = ''; X = ''; BuiltIn = $true }
    )
}
function Get-UserThemes { @($script:Store.settings.userThemes | Where-Object { $_ }) }
function Get-ThemePalettes {
    $l = @(Get-BuiltInPalettes)
    foreach ($t in @(Get-UserThemes)) { $l += @{ Name = [string]$t.name; A = [string]$t.accent; B = [string]$t.accent2; C = [string]$t.accent3; Bg = [string]$t.bg; Text = [string]$t.text; Theme = [string]$t.theme; X = [string]$t.areas; BuiltIn = $false } }
    return $l
}
function Use-ThemePalette($Palette, [switch]$Animate, [switch]$Save) {
    if (-not $Palette) { return }
    Set-AppTheme -Accent ([string]$Palette.A) -Accent2 ([string]$Palette.B) -Accent3 ([string]$Palette.C) -Background ([string]$Palette.Bg) -Text ([string]$Palette.Text) -Theme $(if ($Palette.Bg) { '' } else { [string]$Palette.Theme }) -Areas ([string]$Palette.X) -Animate:$Animate -Save:$Save
}
function Set-ThemeTile($Tile, $P) {
    $light = ([string]$P.Theme -eq 'light')
    $c = Get-LookColours @{ Bg = [string]$P.Bg; Text = [string]$P.Text; Theme = [string]$P.Theme }
    $Tile.Back = $c.Bg
    $Tile.Ink = [Th]::ReadableText($c.Bg, $c.Text)
    $Tile.A1 = [Th]::ReadableAccent((Get-ThemeAccentColor ([string]$P.A) $light))
    $Tile.A2 = if (Test-ThemeHex ([string]$P.B)) { ConvertTo-ThemeColor $P.B } else { [Drawing.Color]::Empty }
    $Tile.A3 = if (Test-ThemeHex ([string]$P.C)) { ConvertTo-ThemeColor $P.C } else { [Drawing.Color]::Empty }
    $map = ConvertTo-ThemeAreaMap ([string]$P.X)
    $Tile.Angle = if ($map.accent) { $map.accent.Angle } else { 35 }
    $Tile.Back2 = [Drawing.Color]::Empty; $Tile.Back3 = [Drawing.Color]::Empty; $Tile.SideBar = [Drawing.Color]::Empty
    if ($map.bg) {
        $Tile.Back = ConvertTo-ThemeColor $map.bg.C[0]; $Tile.Back2 = ConvertTo-ThemeColor $map.bg.C[1]; $Tile.BackAngle = $map.bg.Angle
        if ($map.bg.C.Count -gt 2) { $Tile.Back3 = ConvertTo-ThemeColor $map.bg.C[2] }
    }
    if ($map.side) { $Tile.SideBar = ConvertTo-ThemeColor $map.side.C[0] }
    $Tile.Invalidate()
}

# Saves the colours shown now under a name (the same name is overwritten). Returns @{ Ok; Name; Message }.
function Save-UserTheme([string]$Name) {
    $n = ($Name -replace '[\x00-\x1F\x7F]', ' ').Trim()
    if (-not $n) { return @{ Ok = $false; Name = ''; Message = (Tx 'Give the theme a name') } }
    if ($n.Length -gt 24) { $n = $n.Substring(0, 24).Trim() }
    if (@(Get-BuiltInPalettes | Where-Object { $_.Name -eq $n }).Count) { return @{ Ok = $false; Name = $n; Message = (Tx '"{0}" is a built-in theme. Pick another name.' $n) } }
    $t = Get-CurrentTheme
    $new = [pscustomobject]@{ name = $n; accent = $t.A; accent2 = $t.B; accent3 = $t.C; bg = $t.Bg; text = $t.Text; theme = $t.Theme; areas = $t.X }
    $list = @(Get-UserThemes)
    $at = -1; for ($i = 0; $i -lt $list.Count; $i++) { if ([string]$list[$i].name -eq $n) { $at = $i } }
    if ($at -ge 0) { $list[$at] = $new }
    elseif ($list.Count -ge $script:MaxUserThemes) { return @{ Ok = $false; Name = $n; Message = (Tx 'You have {0} saved themes already. Delete one first.' $script:MaxUserThemes) } }
    else { $list += $new }
    $script:Store.settings.userThemes = @($list)
    Save-Store
    if (Test-Path Function:\Sync-SettingsThemes) { Sync-SettingsThemes }
    return @{ Ok = $true; Name = $n; Message = (Tx 'Theme "{0}" saved' $n) }
}
# Built-in palettes are not in the saved list: they cannot be removed.
function Remove-UserTheme([string]$Name) {
    $list = @(Get-UserThemes)
    $keep = @($list | Where-Object { [string]$_.name -ne $Name })
    if ($keep.Count -eq $list.Count) { return $false }
    $script:Store.settings.userThemes = @($keep)
    Save-Store
    if (Test-Path Function:\Sync-SettingsThemes) { Sync-SettingsThemes }
    return $true
}

# ---------------- Theme editor (Settings > Appearance and the first run): each colour area solid or your own gradient ----------------
$script:ThemeAreaIds = @('accent', 'bg', 'side', 'panel', 'title', 'text')
$script:ThemeAngles = @(0, 90, 45, 135)   # Across, Down, Diagonal, Rising

# What one area shows in a look (the one on screen): @{ Colours = '#RRGGBB'[]; Angle; Own (not the theme's own colour) }.
function Get-LookArea($Look, [string]$Area) {
    $map = ConvertTo-ThemeAreaMap ([string]$Look.X)
    $c = Get-LookColours $Look
    $angle = if ($map[$Area]) { $map[$Area].Angle } else { 45 }
    $cols = @(); $own = $true
    switch ($Area) {
        'accent' {
            $cols = @([ColorPick]::Hex([Th]::Accent))
            if ($Look.B) { $cols += [string]$Look.B; if ($Look.C) { $cols += [string]$Look.C } }
        }
        'bg' { if ($map.bg) { $cols = $map.bg.C } else { $cols = @([ColorPick]::Hex($c.Bg)); $own = [bool]$Look.Bg } }
        'text' { $cols = @([ColorPick]::Hex([Th]::ReadableText($c.Bg, $c.Text))); $own = [bool]$Look.Text }
        default {
            if ($map[$Area]) { $cols = $map[$Area].C }
            else { $own = $false; $cols = @([ColorPick]::Hex($(if ($Area -eq 'side') { [Th]::Side } elseif ($Area -eq 'panel') { [Th]::Card2 } else { [Th]::Text }))) }
        }
    }
    return @{ Colours = [string[]]@($cols); Angle = $angle; Own = $own }
}
# The look with one area replaced. No colours: that area goes back to the theme's own.
function Set-LookArea($Look, [string]$Area, [string[]]$Colours, [int]$Angle = 45) {
    $new = $Look.Clone()
    $map = ConvertTo-ThemeAreaMap ([string]$Look.X)
    $list = @($Colours | Where-Object { Test-ThemeHex $_ })
    switch ($Area) {
        'accent' {
            $new.A = if ($list.Count) { $list[0] } else { 'Lime' }   # i18n-ok
            $new.B = if ($list.Count -gt 1) { $list[1] } else { '' }
            $new.C = if ($list.Count -gt 2) { $list[2] } else { '' }
            if ($list.Count -gt 1) { $map.accent = @{ C = @(); Angle = $Angle } } else { $map.Remove('accent') }
        }
        'bg' {
            $new.Bg = if ($list.Count) { $list[0] } else { '' }
            if (-not $list.Count) { $new.Text = '' } else { $new.Theme = '' }
            if ($list.Count -gt 1) { $map.bg = @{ C = $list; Angle = $Angle } } else { $map.Remove('bg') }
        }
        'text' { $new.Text = if ($list.Count) { $list[0] } else { '' } }
        default { if ($list.Count) { $map[$Area] = @{ C = $list; Angle = $Angle } } else { $map.Remove($Area) } }
    }
    $new.X = ConvertFrom-ThemeAreaMap $map
    return $new
}

# Mode 'settings': every change is saved. Mode 'first': shown only; Finish saves it (src\app\Onboarding.ps1).
# Simple first: Accent and Background, one colour each. "All parts" (a fold, remembered as 'themeadv') adds the other parts
# (Side bar, Panels, Titles, Text) and the gradient choices (2 / 3 colours, direction). $OnLayout runs with the height change
# when the fold moves (the page moves what sits under the editor).
function Add-ThemeEditor($Parent, [int]$X, [int]$Y, [int]$W, [string]$Mode, [scriptblock]$OnLayout = $null) {
    $ed = New-Object Windows.Forms.Panel; $ed.SetBounds($X, $Y, $W, 156); $ed.BackColor = $Parent.BackColor; $Parent.Controls.Add($ed)
    $st = @{ Mode = $Mode; Area = 'accent'; Swatches = @(); W = $W; OnLayout = $OnLayout }
    $areaH = { if ($this.SelectedIndex -ge 0) { $this.Parent.Tag.Area = $script:ThemeAreaIds[$this.SelectedIndex]; Sync-ThemeEditor $this.Parent } }
    $area = New-Object Segmented; $area.SetBounds(0, 0, ($W - 150), 34); $area.Font = [Th]::H(9)
    foreach ($n in 'Accent', 'Background', 'Side bar', 'Panels', 'Titles', 'Text') { [void]$area.Items.Add((Tx $n)) }   # i18n: keys
    $area.Add_SelectedChanged($areaH)
    $areaS = New-Object Segmented; $areaS.SetBounds(0, 0, 280, 34); $areaS.Font = [Th]::H(9)   # the simple choice: two parts
    foreach ($n in 'Accent', 'Background') { [void]$areaS.Items.Add((Tx $n)) }   # i18n: keys
    $areaS.Add_SelectedChanged($areaH)
    $kind = New-Object Segmented; $kind.SetBounds(0, 42, 280, 34); $kind.Font = [Th]::H(9)
    foreach ($n in 'Solid', '2 colours', '3 colours') { [void]$kind.Items.Add((Tx $n)) }   # i18n: keys
    $kind.Add_SelectedChanged({ if ($this.SelectedIndex -ge 0) { Set-ThemeEditorKind $this.Parent $this.SelectedIndex } })
    $dir = New-Object Segmented; $dir.SetBounds(($W - 340), 42, 340, 34); $dir.Font = [Th]::H(9)
    foreach ($n in 'Across', 'Down', 'Diagonal', 'Rising') { [void]$dir.Items.Add((Tx $n)) }   # i18n: keys
    $dir.Add_SelectedChanged({ if ($this.SelectedIndex -ge 0) { Set-ThemeEditorDirection $this.Parent $this.SelectedIndex } })
    foreach ($c in $area, $areaS, $kind, $dir) { $ed.Controls.Add($c) }
    foreach ($i in 0..2) {
        $sw = New-Object ColorSwatch; $sw.Inline = $true; $sw.Text = (Tx 'Colour {0}' ($i + 1)); $sw.AccessibleName = $sw.Text; $sw.Tag = $i
        $sw.SetBounds($i * 130, 84, 112, 34); $ed.Controls.Add($sw)
        $sw.Add_Click({ Select-ThemeEditorColour $this.Parent ([int]$this.Tag) })
        $st.Swatches += $sw
    }
    $st.Reset = Add-Btn $ed (Tx 'Theme colour') ($W - 140) 86 140 30
    $st.Reset.Add_Click({ Reset-ThemeEditorArea $this.Parent })
    $st.Note = Add-Text $ed '' 0 124 $W 32 9 'Muted'
    $st.AreaSeg = $area; $st.AreaSegS = $areaS; $st.KindSeg = $kind; $st.DirSeg = $dir
    $ed.Tag = $st
    $edLocal = $ed
    $st.Fold = Add-FoldHeader $ed 'themeadv' (Tx 'All parts') ($W - 140) 0 140 { param($o) }
    $st.Fold.Tag.After = ({ param($o) Update-ThemeEditorLayout $edLocal -Fold $o }).GetNewClosure()
    Update-ThemeEditorLayout $ed -Quiet
    Sync-ThemeEditor $ed
    return $ed
}
# Simple or advanced: which segments show, and where the colours sit. Closing the fold takes the editor back to a simple part.
function Update-ThemeEditorLayout($ed, [switch]$Quiet, [object]$Fold = $null) {
    $st = $ed.Tag; $adv = if ($null -ne $Fold) { [bool]$Fold } else { Get-UiFold 'themeadv' }
    if (-not $adv -and @('accent', 'bg') -notcontains $st.Area) { $st.Area = 'accent' }
    $st.Adv = $adv; $old = $ed.Height
    $st.AreaSeg.Visible = $adv; $st.AreaSegS.Visible = -not $adv
    $dy = if ($adv) { 84 } else { 42 }
    foreach ($sw in $st.Swatches) { $sw.Top = $dy }
    $st.Reset.Top = $dy + 2
    $st.Note.Top = $dy + 40
    $ed.Height = if ($adv) { 156 } else { 118 }
    Set-FoldHeader $st.Fold $adv
    Sync-ThemeEditor $ed
    if (-not $Quiet -and $st.OnLayout -and $ed.Height -ne $old) { & $st.OnLayout $ed ($ed.Height - $old) }
}
function Get-ThemeAreaNote([string]$Area) {
    switch ($Area) {
        'accent' { return (Tx 'Buttons, switches and what is selected.') }
        'bg' { return (Tx 'The window behind everything.') }
        'side' { return (Tx 'The menu on the left and the top bar.') }
        'panel' { return (Tx 'Buttons, selectors and boxes. Text boxes and list highlights show the middle colour.') }
        'title' { return (Tx 'Page titles and the preset name on Home.') }
        'text' { return (Tx 'Body text stays one colour. For a gradient on headings, use Titles.') }
    }
}
# The controls show the area picked, as it is on screen.
function Sync-ThemeEditor($ed) {
    if (-not $ed -or $ed.IsDisposed) { return }
    if ($ed.Tag.Mode -eq 'create') { Sync-ThemeCreator $ed; return }   # i18n-ok
    $st = $ed.Tag; $a = Get-LookArea (Get-CurrentTheme) $st.Area
    $kind = $a.Colours.Count - 1
    $adv = [bool]$st.Adv
    $idx = [Array]::IndexOf([string[]]$script:ThemeAreaIds, [string]$st.Area)
    $st.AreaSeg.SetSelectedSilently($idx); $st.AreaSegS.SetSelectedSilently($(if ($idx -le 1) { $idx } else { -1 }))
    $st.KindSeg.SetSelectedSilently($kind); $st.KindSeg.Visible = ($adv -and $st.Area -ne 'text')
    $st.DirSeg.SetSelectedSilently([Math]::Max(0, [Array]::IndexOf([int[]]$script:ThemeAngles, [int]$a.Angle))); $st.DirSeg.Visible = ($adv -and $kind -ge 1)
    foreach ($i in 0..2) {
        $sw = $st.Swatches[$i]; $sw.Visible = ($i -le $kind)
        if ($i -le $kind) { $sw.Value = ConvertTo-ThemeColor $a.Colours[$i] }
        $sw.Invalidate()
    }
    $st.Reset.Visible = ($st.Area -ne 'accent' -and $a.Own)
    $st.Note.Text = Get-ThemeAreaNote $st.Area
}
# Applies a look made by the editor. -Preview: shown only, whatever the mode (a colour being picked).
function Set-ThemeEditorLook($ed, $Look, [switch]$Preview, [switch]$Animate) {
    $first = ($ed.Tag.Mode -eq 'first')   # i18n-ok
    $create = ($ed.Tag.Mode -eq 'create')   # i18n-ok: the theme creator only shows the look; "Save theme" keeps it
    Set-AppTheme -Accent $Look.A -Accent2 $Look.B -Accent3 $Look.C -Background $Look.Bg -Text $Look.Text -Theme $Look.Theme -Areas $Look.X -Animate:$Animate -Save:(-not $first -and -not $create -and -not $Preview)
    if (-not $Preview) {
        if ($first) { Set-FirstRunOwnTheme } elseif (-not $create) { Sync-SettingsAccent }
        if ($script:ThemeAdjusted) { Show-Toast (Tx 'Some colours were adjusted so text stays readable') 2 }
    }
    Sync-ThemeEditor $ed
}
function Set-ThemeEditorKind($ed, [int]$Kind) {
    $st = $ed.Tag; $look = Get-CurrentTheme; $a = Get-LookArea $look $st.Area
    $cols = @($a.Colours)
    $first = ConvertTo-ThemeColor $cols[0]
    # new stops start near the first colour until the player picks them
    $with = switch ($st.Area) {
        'accent' { @([Drawing.Color]::DeepPink, 0.45), @([Drawing.Color]::Blue, 0.6) }
        'title' { @([Th]::Accent, 0.9), @([Drawing.Color]::DeepPink, 0.6) }
        default { @([Th]::Accent, 0.2), @([Drawing.Color]::Blue, 0.28) }
    }
    while ($cols.Count -le $Kind) { $m = $with[$cols.Count - 1]; $cols += [ColorPick]::Hex([Th]::Mix($first, $m[0], $m[1])) }
    $cols = @($cols | Select-Object -First ($Kind + 1))
    Set-ThemeEditorLook $ed (Set-LookArea $look $st.Area $cols $a.Angle) -Animate
}
function Set-ThemeEditorDirection($ed, [int]$Index) {
    $st = $ed.Tag; $look = Get-CurrentTheme; $a = Get-LookArea $look $st.Area
    Set-ThemeEditorLook $ed (Set-LookArea $look $st.Area $a.Colours $script:ThemeAngles[$Index]) -Animate
}
function Set-ThemeEditorColour($ed, [int]$Index, [Drawing.Color]$Colour, [switch]$Preview) {
    $st = $ed.Tag; $look = Get-CurrentTheme; $a = Get-LookArea $look $st.Area
    if ($Index -ge $a.Colours.Count) { return }
    $cols = [string[]]@($a.Colours); $cols[$Index] = [ColorPick]::Hex($Colour)
    Set-ThemeEditorLook $ed (Set-LookArea $look $st.Area $cols $a.Angle) -Preview:$Preview
}
function Reset-ThemeEditorArea($ed) {
    Set-ThemeEditorLook $ed (Set-LookArea (Get-CurrentTheme) $ed.Tag.Area @()) -Animate
}
# One swatch clicked: the app's colour picker; the app follows the colour while it is being chosen (kept on "Use colour").
function Select-ThemeEditorColour($ed, [int]$Index) {
    $st = $ed.Tag; $before = Get-CurrentTheme; $had = [bool]$script:ThemePreview
    $a = Get-LookArea $before $st.Area
    $accent = ($st.Area -eq 'accent')   # i18n-ok
    $sw = $null
    if ($accent) { $sw = [Drawing.Color[]]@($script:Accents.Values | ForEach-Object { [Drawing.Color]::FromArgb($_[0], $_[1], $_[2]) }) }
    $script:SPick = @{ Editor = $ed; Index = $Index; Next = $null; Before = $before; Busy = $false; Still = [Diagnostics.Stopwatch]::StartNew() }
    # while dragging: the newest colour only, and never faster than the app can follow. A preview costs 50 to 150 ms with a
    # gradient theme (every control is recoloured, the window is painted again): the timer waits 3 times the last cost
    # (60 ms at least, 400 ms at most), so the picker itself always has the time to paint and answer the mouse.
    # The views that keep colours in their data (Update-ThemedViews) wait for the picker to close.
    $tm = New-Object Windows.Forms.Timer; $tm.Interval = 60
    $tm.Add_Tick({
        $p = $script:SPick
        if ($null -eq $p -or $null -eq $p.Next -or $p.Busy) { return }
        if ($p.Still.ElapsedMilliseconds -lt 350) { return }   # the colour is still moving (a drag round the hue strip): the app does not follow each step, it would flash through every hue
        $p.Busy = $true; $clock = [Diagnostics.Stopwatch]::StartNew()
        try {
            $col = $p.Next; $p.Next = $null
            # every preview starts from the look before the picker: nothing is adjusted twice
            $a = Get-LookArea $p.Before $p.Editor.Tag.Area
            $cols = [string[]]@($a.Colours); $cols[$p.Index] = [ColorPick]::Hex($col)
            Set-ThemeEditorLook $p.Editor (Set-LookArea $p.Before $p.Editor.Tag.Area $cols $a.Angle) -Preview
        } catch { Write-Log WARN "Colour picker preview: $($_.Exception.Message)" }   # the picker stays open and usable
        finally {
            $p.Busy = $false
            $this.Interval = [int][Math]::Min(400, [Math]::Max(60, 3 * $clock.Elapsed.TotalMilliseconds))
        }
    })
    $tm.Start()
    $script:ThemeLiveLight = $true
    try { $got = [ColorPick]::Pick($script:Form, (ConvertTo-ThemeColor $a.Colours[$Index]), $sw, $accent, [Action[Drawing.Color]] { param($col) $script:SPick.Next = $col; $script:SPick.Still.Restart() }) }
    finally { $script:ThemeLiveLight = $false; $tm.Stop(); $tm.Dispose() }
    # back to the look before the picker, then the choice (if any) once
    if ($had) { Set-ThemeEditorLook $ed $before -Preview } else { Restore-AppTheme; Sync-ThemeEditor $ed }
    if ($null -ne $got) {
        $cols = [string[]]@($a.Colours); $cols[$Index] = [ColorPick]::Hex($got)
        Set-ThemeEditorLook $ed (Set-LookArea $before $st.Area $cols $a.Angle)
    } elseif ($st.Mode -eq 'settings') { Sync-SettingsAccent }   # i18n-ok
}

# ---------------- Theme creator (Settings > Themes > Create a theme): only what a player wants ----------------
# A name, dark or light, a main colour, a background, and (optional) a second colour that blends into the main one.
# Every change is a preview on the whole window (nothing is saved): the owner of the panel keeps it with Save-UserTheme
# or goes back with Restore-AppTheme. The colour picker is the editor's own (Select-ThemeEditorColour: it follows the
# colour only once it has stood still for 350 ms). Mode 'create' in the editor functions above = preview only.
function Add-ThemeCreator($Parent, [int]$X, [int]$Y, [int]$W) {
    $ed = New-Object Windows.Forms.Panel; $ed.SetBounds($X, $Y, $W, 196); $ed.BackColor = $Parent.BackColor; $Parent.Controls.Add($ed)
    $st = @{ Mode = 'create'; Area = 'accent'; W = $W; Swatches = @() }
    $l = Add-Text $ed (Tx 'Name') 0 0 84 34 10 'Text'; $l.TextAlign = 'MiddleLeft'
    $st.Name = New-Object TInput; $st.Name.SetBounds(90, 0, 300, 34); $st.Name.MaxLength = 24; $st.Name.Placeholder = (Tx 'Name of your theme'); $ed.Controls.Add($st.Name)
    $l = Add-Text $ed (Tx 'Style') 0 48 84 34 10 'Text'; $l.TextAlign = 'MiddleLeft'
    $st.Style = New-Object Segmented; $st.Style.SetBounds(90, 48, 220, 34); $st.Style.Font = [Th]::H(9)
    foreach ($n in 'Dark', 'Light') { [void]$st.Style.Items.Add((Tx $n)) }   # i18n: keys
    $st.Style.Add_SelectedChanged({ if (-not $script:Loading -and $this.SelectedIndex -ge 0) { Set-ThemeCreatorStyle $this.Parent ([string]@('dark', 'light')[$this.SelectedIndex]) } })
    $ed.Controls.Add($st.Style)
    $swNames = @((Tx 'Main colour'), (Tx 'Background'), (Tx 'Second colour'))
    foreach ($i in 0..2) {
        $sw = New-Object ColorSwatch; $sw.Inline = $true; $sw.Text = $swNames[$i]; $sw.AccessibleName = $sw.Text; $sw.Tag = $i
        $sw.SetBounds($(if ($i -eq 2) { 580 } else { $i * 170 }), 98, $(if ($i -eq 2) { 136 } else { 150 }), 34); $ed.Controls.Add($sw)
        $sw.Add_Click({ Select-ThemeCreatorColour $this.Parent ([int]$this.Tag) })
        $st.Swatches += $sw
    }
    $st.Blend = Add-Switch $ed (Tx 'Blend in a second colour') 346 98 230
    $st.Blend.Add_CheckedChanged({ if (-not $script:Loading) { Set-ThemeCreatorBlend $this.Parent ([bool]$this.Checked) } })
    # live preview: the app's own button and switches, in the colours being tried (they change nothing)
    $go = Add-PrimaryBtn $ed (Tx 'Activate') 6 152 130 36
    $t1 = Add-Switch $ed '' 160 156 52; $t1.Checked = $true
    $t2 = Add-Switch $ed '' 220 156 52
    $hint = Add-Text $ed (Tx 'Live preview: the whole window shows your colours.') 290 158 426 20 9 'Muted'
    $st.Preview = @($go, $t1, $t2, $hint)
    $ed.Tag = $st
    Sync-ThemeCreator $ed
    return $ed
}
# The controls show the look on screen (the preview, or what is saved).
function Sync-ThemeCreator($ed) {
    if (-not $ed -or $ed.IsDisposed) { return }
    $st = $ed.Tag; $t = Get-CurrentTheme
    $acc = Get-LookArea $t 'accent'; $bg = Get-LookArea $t 'bg'
    $two = ($acc.Colours.Count -gt 1)
    $st.Swatches[0].Value = ConvertTo-ThemeColor $acc.Colours[0]
    $st.Swatches[1].Value = ConvertTo-ThemeColor $bg.Colours[0]
    $st.Swatches[2].Visible = $two
    if ($two) { $st.Swatches[2].Value = ConvertTo-ThemeColor $acc.Colours[1] }
    $was = $script:Loading; $script:Loading = $true
    try { $st.Blend.Checked = $two; $st.Style.SetSelectedSilently($(if ([string]$t.Theme -eq 'light') { 1 } else { 0 })) } finally { $script:Loading = $was }
    foreach ($c in @($st.Swatches) + @($st.Preview)) { $c.Invalidate() }
}
function Select-ThemeCreatorColour($ed, [int]$Which) {
    $i = 0
    switch ($Which) { 0 { $ed.Tag.Area = 'accent' } 1 { $ed.Tag.Area = 'bg' } default { $ed.Tag.Area = 'accent'; $i = 1 } }
    Select-ThemeEditorColour $ed $i
}
function Set-ThemeCreatorBlend($ed, [bool]$On) {
    $ed.Tag.Area = 'accent'
    Set-ThemeEditorKind $ed $(if ($On) { 1 } else { 0 })
}
# Dark or light: the surfaces go back to the theme's, the accent (its direction too) and the titles stay.
function Set-ThemeCreatorStyle($ed, [string]$Theme) {
    $t = Get-CurrentTheme
    $map = ConvertTo-ThemeAreaMap $t.X; foreach ($k in 'bg', 'side', 'panel') { $map.Remove($k) }
    Set-AppTheme -Accent $t.A -Accent2 $t.B -Accent3 $t.C -Theme $Theme -Areas (ConvertFrom-ThemeAreaMap $map) -Animate
    Sync-ThemeCreator $ed
}