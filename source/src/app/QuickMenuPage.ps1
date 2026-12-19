# Quick menu page: what the in-game menu shows and in which order, where it opens (3 x 3 and screen), its size and
# opacity, its key, and a live preview. Choices are settings.quickMenu* (src\app\QuickMenu.ps1 reads them). Activate /
# Back to normal is always the first row of the menu.

function Build-QuickMenuPage($Page) {
    $u = $script:UI
    [void](Add-PageHeader $Page (Tx 'Quick menu'))
    $t = @($Page.Controls.Find('PageTitle', $false)) | Select-Object -First 1
    if ($t) { $t.Font = New-Object Drawing.Font([Th]::H(20).FontFamily, 20, [Drawing.FontStyle]::Italic) }
    $rule = Add-Divider $Page 38 72 762 2; $rule.BackColor = [Th]::Text
    $u.QmOn = Add-HeaderSwitch $Page (Tx 'Enabled')
    $u.QmOn.Add_CheckedChanged({ if (-not $script:Loading) { [void](Set-QuickMenuEnabled ([bool]$this.Checked)) } })

    # left: the live preview
    $u.QmPrev = New-Object MenuPreview; $u.QmPrev.SetBounds(38, 92, 380, 490); $Page.Controls.Add($u.QmPrev)
    [void](Add-Text $Page (Tx 'In game: arrows to choose, Enter to switch, Esc to close.') 38 590 380 18 8.5 'Muted')

    # right: place, size, opacity, screen, key, then the rows
    [void](Add-Caption $Page (Tx 'Position') 446 92 100)
    $u.QmPos = New-Object PositionPicker; $u.QmPos.SetBounds(446, 118, 108, 72); $u.QmPos.AccessibleName = (Tx 'Position')
    $u.QmPos.Add_Changed({ Set-QuickPref 'quickMenuPosition' ([int]$this.Value) })
    $Page.Controls.Add($u.QmPos)
    $u.QmSize = Add-SliderRow $Page (Tx 'Size') 568 118 232 80 130 { param($v) Format-Pct $v } 62 48
    $u.QmSize.Slider.Add_ValueChanged({ Set-QuickPref 'quickMenuSize' ([int]$this.Value) })
    $u.QmOpa = Add-SliderRow $Page (Tx 'Opacity') 568 158 232 50 100 { param($v) Format-Pct $v } 62 48
    $u.QmOpa.Slider.Add_ValueChanged({ Set-QuickPref 'quickMenuOpacity' ([int]$this.Value) })

    $y = 204
    $screens = @([Windows.Forms.Screen]::AllScreens)
    if ($screens.Count -gt 1) {
        $l = Add-Text $Page (Tx 'Screen') 446 $y 120 30; $l.TextAlign = 'MiddleLeft'
        $u.QmScreen = New-Object Segmented
        $i = 0; foreach ($s in $screens) { $i++; $u.QmScreen.Items.Add("$i") }
        $u.QmScreen.SetBounds(630, $y, 170, 30)
        $u.QmScreen.Add_SelectedChanged({ Set-QuickPref 'quickMenuScreen' ([int]$this.SelectedIndex) })
        $Page.Controls.Add($u.QmScreen)
        $y += 38
    }
    $l = Add-Text $Page (Tx 'Shortcut') 446 $y 160 30; $l.TextAlign = 'MiddleLeft'
    $b = New-Object HotkeyBox; $b.SetBounds(630, $y, 170, 30); $b.Tag = 'quick'
    $b.Add_Committed({ Set-HotkeyFromBox $this; Sync-QuickMenuKeyBox })
    $b.Add_CaptureChanged({ if ($this.Capturing) { Suspend-AppHotkeys } else { Complete-HotkeyCapture } })
    $Page.Controls.Add($b); $u.QmKey = $b
    $y += 48

    [void](Add-Caption $Page (Tx 'In the menu') 446 $y 300)
    $rows = New-Object Windows.Forms.Panel; $rows.SetBounds(446, ($y + 24), 354, (608 - $y - 24)); $rows.BackColor = [Th]::Bg; $rows.AutoScroll = $true; [DarkScroll]::Apply($rows)
    $Page.Controls.Add($rows); $u.QmRows = $rows

    $Page.Add_VisibleChanged({ if ($this.Visible) { Sync-QuickMenuPage } })
    Sync-QuickMenuPage
}

# The Enabled switch. Switching on is refused while the menu's key was meanwhile given to something else: two actions would
# hold one key. The Menu key box then takes a new one (which switches the menu on). Returns $false when refused.
function Set-QuickMenuEnabled([bool]$On) {
    if ($On) {
        $key = [string]$script:Store.settings.quickMenuKey
        $other = Find-HotkeyConflict 'quick' $key
        if ($other) {
            Show-Toast (Tx '{0} is already used by {1}. Pick another shortcut.' (Format-HotkeyLabel $key) $other) 2
            Sync-QuickMenuKeyBox
            return $false
        }
    }
    $script:Store.settings.quickMenu = $On; Save-Store
    if (-not (Update-QuickMenuHotkey)) { Show-Toast (Tx 'That quick menu key could not be registered (already used?)') 2 }
    if (-not $On) { Close-QuickMenu }
    Sync-QuickMenuKeyBox
    return $true
}

function Sync-QuickMenuKeyBox {
    $u = $script:UI
    if (-not $u.QmKey) { return }
    $u.QmKey.Value = Get-HotkeyBinding 'quick'
    $was = $script:Loading; $script:Loading = $true
    try { $u.QmOn.Checked = [bool]$script:Store.settings.quickMenu } finally { $script:Loading = $was }
    if (Get-Command Sync-HotkeysCard -ErrorAction SilentlyContinue) { Sync-HotkeysCard }
}

function Set-QuickPref([string]$Name, $Value) {
    if ($script:Loading) { return }
    $script:Store.settings.$Name = $Value
    Save-Store
    Update-QuickPreview
}

function Set-QuickRow([string]$Id, [bool]$Shown) {
    if ($script:Loading) { return }
    $hide = @(@($script:Store.settings.quickMenuHide) | Where-Object { $_ -ne $Id })
    if (-not $Shown) { $hide += $Id }
    Set-QuickPref 'quickMenuHide' @($hide)
}

# One module row up (-1) or down (+1).
function Move-QuickModule([string]$Id, [int]$Dir) {
    $ids = @(Get-QuickModuleIds)
    $i = [Array]::IndexOf($ids, $Id); $j = $i + $Dir
    if ($i -lt 0 -or $j -lt 0 -or $j -ge $ids.Count) { return }
    $ids[$i] = $ids[$j]; $ids[$j] = $Id
    Set-QuickPref 'quickMenuOrder' @($ids)
    Build-QuickRows
}

function Add-QuickRowSwitch($Panel, [string]$Text, [string]$Id, [int]$Y) {
    $sw = Add-Switch $Panel $Text 0 ($Y + 5) 250
    $sw.Checked = Test-QuickRow $Id; $sw.Tag = $Id
    $sw.Add_CheckedChanged({ Set-QuickRow ([string]$this.Tag) ([bool]$this.Checked) })
    $script:UI.QmSwitch[$Id] = $sw
    [void](Add-Divider $Panel 0 ($Y + 39) 326)
}

function Build-QuickRows {
    $u = $script:UI; $p = $u.QmRows
    if (-not $p) { return }
    $was = $script:Loading; $script:Loading = $true
    $p.SuspendLayout()
    try {
        $p.AutoScrollPosition = New-Object Drawing.Point(0, 0)
        foreach ($c in @($p.Controls)) { $p.Controls.Remove($c); $c.Dispose() }
        $u.QmSwitch = @{}
        $a = Add-Text $p (Tx 'Activate / Back to normal') 0 0 240 38; $a.TextAlign = 'MiddleLeft'
        $n = Add-Text $p (Tx 'Always') 248 0 78 38 8.5 'Muted'; $n.TextAlign = 'MiddleRight'
        [void](Add-Divider $p 0 39 326)
        $y = 40
        Add-QuickRowSwitch $p (Tx 'Preset') 'preset' $y; $y += 40
        if (Test-GameFeature 'stretch') { Add-QuickRowSwitch $p (Tx 'Stretched screen') 'stretch' $y; $y += 40 }
        $ids = @(Get-QuickModuleIds)
        for ($i = 0; $i -lt $ids.Count; $i++) {
            $m = Get-Module $ids[$i]
            if (-not $m) { continue }
            Add-QuickRowSwitch $p (Tx ([string]$m.Title)) "mod:$($ids[$i])" $y
            foreach ($d in @(@(-1, 0x25B2, 262, (Tx 'Move up')), @(1, 0x25BC, 294, (Tx 'Move down')))) {
                $b = Add-Btn $p ([string][char]$d[1]) $d[2] ($y + 6) 28 26 -Flat -NoSnap
                $b.Tag = @{ Id = $ids[$i]; Dir = $d[0] }; $b.AccessibleName = $d[3]
                $b.Enabled = -not (($d[0] -lt 0 -and $i -eq 0) -or ($d[0] -gt 0 -and $i -eq $ids.Count - 1))
                $b.Add_Click({ Move-QuickModule $this.Tag.Id $this.Tag.Dir })
            }
            $y += 40
        }
        if ($ids.Count -eq 0) { [void](Add-Text $p (Tx 'Add modules from the Library to see them here.') 0 ($y + 10) 308 20 8.5 'Muted'); $y += 40 }
        [void](Add-Caption $p (Tx 'On the "More" page') 0 ($y + 14) 300); $y += 38
        if (Test-GameFeature 'colours') { Add-QuickRowSwitch $p (Tx 'Colours') 'colours' $y; $y += 40 }
        Add-QuickRowSwitch $p (Tx 'Crosshair style') 'xstyle' $y; $y += 40
        Add-QuickRowSwitch $p (Tx 'Each input overlay') 'overkinds' $y; $y += 40
        if (Test-Feature 'macros') { Add-QuickRowSwitch $p (Tx 'Macros') 'macros' $y; $y += 40 }
        if (Test-Feature 'session') { Add-QuickRowSwitch $p (Tx 'Session overlay') 'session' $y; $y += 40 }
    } finally { $p.ResumeLayout(); $script:Loading = $was }
}

function Sync-QuickMenuPage {
    $u = $script:UI
    if (-not $u.QmPrev) { return }
    $s = $script:Store.settings
    $was = $script:Loading; $script:Loading = $true
    try {
        $u.QmPos.Value = [int]$s.quickMenuPosition
        Set-SliderRow $u.QmSize ([int]$s.quickMenuSize)
        Set-SliderRow $u.QmOpa ([int]$s.quickMenuOpacity)
        if ($u.QmScreen) { $u.QmScreen.SetSelectedSilently($(if ([int]$s.quickMenuScreen -lt $u.QmScreen.Items.Count) { [int]$s.quickMenuScreen } else { 0 })) }
    } finally { $script:Loading = $was }
    Sync-QuickMenuKeyBox
    Build-QuickRows
    Update-QuickPreview
}

# The preview is a real menu that is never shown: same items, same drawing.
function Update-QuickPreview {
    $u = $script:UI
    if (-not $u.QmPrev) { return }
    try {
        if (-not $u.QmDraw -or $u.QmDraw.IsDisposed) { $u.QmDraw = New-Object QuickMenu }
        $m = $u.QmDraw
        Set-QuickMenuLook $m
        $items = Get-QuickItems
        $m.SetItems([int[]]@($items | ForEach-Object { $_.Kind }), [string[]]@($items | ForEach-Object { $_.Name }), [string[]]@($items | ForEach-Object { $_.Note }))
        $m.SetIcons([string[]]@($items | ForEach-Object { [string]$_.Icon }))
        for ($i = 0; $i -lt $items.Count; $i++) { if ($items[$i].Kind -eq [QuickMenu]::Toggle -and $items[$i].Page -eq 0) { $m.Selected = $i; break } }
        Set-QuickItemStates $m $items 0
        $u.QmPrev.Set($m.Snapshot(), [int]$script:Store.settings.quickMenuPosition, [single]([int]$script:Store.settings.quickMenuOpacity / 100.0))
    } catch { Write-Log WARN "Quick menu preview: $($_.Exception.Message)" }
}
