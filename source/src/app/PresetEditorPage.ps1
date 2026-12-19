# Preset editor (page key 'Presets', opened from Home "Edit" and the Game page; 'Screen' and 'Optimization' are aliases of it,
# see $script:PageAliases in src\app\Product.ps1). Owner: WP3 (docs\REORG-PLAN.md 2.2).
# Layout: title + tabs Screen / Colours / Graphics / PC boost (top right), then the row "Editing [preset v] [...]" with the
# tab's "Use in Activate" switch (the preset's part switch: mStretch / mColors / mGfx / mBoost), then the tab panel.
# The edited preset: $script:PeName ('' = the selected one, $script:Cur). Editing another preset only saves it: nothing is ever
# applied for it (Set-PeField). Editing the selected one goes through Set-ProfileField, as before (live colours while Active,
# 'Keep this resolution?' for a new resolution while Active).
# Requested tab: Pop-PendingPageTab 'Presets' ('Screen' / 'Colours' / 'Graphics' / 'Boost'), or Show-PresetEditor -Tab.
# The graphics part of the Game page is Build-GfxPanel (below; the Game page calls it, src\app\GamesPage.ps1).
# Event handlers are not closures: they read $script:UI / $script:Pe* and .Tag. ASCII only.

$script:PeName = ''           # preset being edited ('' = the selected one)
$script:PeTab = 'Screen'   # i18n-ok
$script:PeShown = @()         # tab keys in the strip, in order
$script:PePendingName = ''    # Show-PresetEditor -Name
$script:PePendingTab = ''     # Show-PresetEditor -Tab
$script:PeFormat = ''         # Screen tab format filter ('' = the edited preset's own format)
$script:PeAdvOpen = $false
$script:PeGfxDetails = $false
$script:PeTabTitles = [ordered]@{ Screen = 'Screen'; Colours = 'Colours'; Graphics = 'Graphics'; Boost = 'PC boost' }   # i18n: keys
$script:PeTabPart = @{ Screen = 'screen'; Colours = 'colours'; Graphics = 'graphics'; Boost = 'boost' }
$script:PeFormatItems = @('4:3', '5:4', '16:10', '16:9', 'All')   # i18n-ok
$script:PeX = [string][char]0x00D7   # the multiplication sign of "1440x1080"

# Opens the editor on one preset / tab (Home preset card menu "Edit", WP2). '' = the selected preset / the first tab.
function Show-PresetEditor([string]$Name = '', [string]$Tab = '') {
    # graphics and PC boost have their own pages: opened straight, not from inside this page's own opening
    if ($Tab) { switch (ConvertTo-PeTabKey $Tab) { 'Graphics' { Show-Page 'Game'; return } 'Boost' { Show-Page 'PcBoost'; return } } }   # i18n-ok
    $open = $script:CurrentPage -eq 'Presets' -and $script:Pages.Contains('Presets') -and $script:Pages['Presets'].Visible
    $script:PePendingName = [string]$Name; $script:PePendingTab = [string]$Tab
    Show-Page 'Presets'
    if ($open) { Enter-PresetEditor -Force }   # page already open: no visibility change to catch
}

# 'Screen and colours' (0.9.4): one page, the screen card with its preview, the colour sliders under it, each with its own
# 'With Activate' switch. It edits the selected preset; picking another one in the list selects it.
function Build-PresetEditorPage($pg) {
    $u = $script:UI
    Add-PageHeader $pg (Tx 'Screen and colours')
    $pg.AutoScroll = $true; if ('DarkScroll' -as [type]) { [DarkScroll]::Apply($pg) }
    $u.PeTabs = New-Object Segmented; $u.PeTabs.Tabs = $true; $u.PeTabs.SetBounds(440, 26, 360, 36); $pg.Controls.Add($u.PeTabs)
    $u.PeTabs.Visible = $false   # one page now (the tab keys stay for Show-PresetTab: 'Screen' / 'Colours' scroll to the part)
    # picker row
    $l = Add-Text $pg (Tx 'Preset') 40 80 64 36 9.5 'Muted'; $l.TextAlign = 'MiddleLeft'
    $u.PePick = Add-Combo $pg @('') 104 80 220
    $u.PePick.Add_SelectionChangeCommitted({ $i = $script:UI.PePick.SelectedIndex; if (-not $script:Loading -and $i -ge 0 -and $i -lt @($script:PeNames).Count) { Select-PresetToEdit ([string]$script:PeNames[$i]) } })   # the picker shows translated names
    $u.PeMore = Add-Btn $pg ([string][char]0x2026) 332 80 44 36
    $u.PeMore.Add_Click({ Show-PresetEditMenu $script:UI.PeMore })
    $u.PeNote = Add-Text $pg '' 388 80 412 36 9 'Muted'; $u.PeNote.TextAlign = 'MiddleLeft'; $u.PeNote.AutoEllipsis = $true
    $u.PeTip = New-Object TTip
    $u.PePanels = @{}
    foreach ($k in 'Screen', 'Colours') {   # i18n-ok
        $p = New-Object Windows.Forms.Panel; $p.SetBounds(0, $(if ($k -eq 'Screen') { 124 } else { 490 }), 812, 360); $p.BackColor = [Th]::Bg; $p.Tag = 'built'
        $pg.Controls.Add($p); $u.PePanels[$k] = $p
    }
    Build-PeScreenTab $u.PePanels['Screen']
    Build-PeColoursTab $u.PePanels['Colours']
    $sw = Tx 'With Activate'; $w = 70 + [Windows.Forms.TextRenderer]::MeasureText($sw, [Th]::F(9.5, [Drawing.FontStyle]::Regular)).Width
    $u.PePart = Add-Switch $u.PeScrCard $sw (428 - $w) 10 $w
    $u.PePart.Add_CheckedChanged({ if (-not $script:Loading) { Set-PePart 'screen' ([bool]$this.Checked) } })
    $u.PePartCol = Add-Switch $u.PeColCard $sw (428 - $w) 10 $w
    $u.PePartCol.Add_CheckedChanged({ if (-not $script:Loading) { Set-PePart 'colours' ([bool]$this.Checked) } })
    foreach ($c in $u.PePart, $u.PePartCol) { $u.PeTip.SetToolTip($c, (Tx 'Off: Activate leaves this part as it is.')) }
    Update-PeStack
    $pg.Add_VisibleChanged({ if ($this.Visible) { Enter-PresetEditor } })
    Update-PresetTabStrip
    Show-PresetTab 'Screen'   # i18n-ok
}
# The colours part sits right under the screen part (its height follows the monitor row and the vibrance row).
function Update-PeStack {
    $u = $script:UI; if (-not $u.PePanels -or -not $u.PePanels['Colours']) { return }
    $sc = $u.PePanels['Screen']; $co = $u.PePanels['Colours']
    $h = 8 + $u.PeScrCard.Height + $(if ($u.ScreenWModeNote -and $u.ScreenWModeNote.Visible) { 36 } else { 8 })
    if ($sc.Height -ne $h) { $sc.Height = $h }
    $top = $sc.Top + $h
    if ($co.Top -ne $top) { $co.Top = $top }
    if ($u.PeColCard) { $co.Height = 8 + $u.PeColCard.Height + 24 }
}

# Page shown: a fresh visit (not a tray restore) starts on the selected preset and the asked tab (else Screen).
function Enter-PresetEditor([switch]$Force) {
    if (-not $script:UI.PePick) { return }
    $t = Pop-PendingPageTab 'Presets'   # i18n-ok
    if ($script:PePendingTab) { $t = $script:PePendingTab }
    if ($Force -or $script:CurrentPage -ne 'Presets' -or $t -or $script:PePendingName) {
        $script:PeName = if ($script:PePendingName -and @(Get-Presets | Where-Object { [string]$_.name -eq $script:PePendingName }).Count) { $script:PePendingName } else { '' }
        $script:PeFormat = ''
        Update-PresetTabStrip
        Show-PresetTab $(if ($t) { ConvertTo-PeTabKey $t } else { 'Screen' })   # i18n-ok
    }
    $script:PePendingName = ''; $script:PePendingTab = ''
    Sync-PresetEditor
}
function ConvertTo-PeTabKey([string]$T) {
    switch -regex (([string]$T).Trim()) { '^(?i)screen$' { 'Screen' } '^(?i)colou?rs?$' { 'Colours' } '^(?i)(graphics|gfx)$' { 'Graphics' } '^(?i)(boost|pc ?boost|optimi[sz]ation)$' { 'Boost' } default { 'Screen' } }   # i18n-ok
}

# Tabs for the active game: Graphics only for a game whose settings file FastConfig writes.
function Update-PresetTabStrip {
    $u = $script:UI; if (-not $u.PeTabs) { return }
    $keys = @('Screen', 'Colours')   # i18n-ok
    if ((@($script:PeShown) -join ',') -ne ($keys -join ',')) {
        $script:PeShown = $keys
        $u.PeTabs.Items.Clear(); foreach ($k in $keys) { [void]$u.PeTabs.Items.Add((Tx ([string]$script:PeTabTitles[$k]))) }
        $w = 90 * $keys.Count; $u.PeTabs.SetBounds(800 - $w, 26, $w, 36); $u.PeTabs.Invalidate()
    }
}

function Show-PresetTab([string]$Key) {
    $u = $script:UI; if (-not $u.PePanels) { return }
    if ($Key -eq 'Graphics') { Show-Page 'Game'; return }   # i18n-ok
    if ($Key -eq 'Boost') { Show-Page 'PcBoost'; return }   # i18n-ok
    if (@($script:PeShown) -notcontains $Key) { $Key = 'Screen' }   # i18n-ok
    $script:PeTab = $Key
    Sync-PresetEditor
    $pg = $u.PePanels[$Key].Parent
    if ($pg) { $pg.AutoScrollPosition = New-Object Drawing.Point 0, ($(if ($Key -eq 'Colours') { $u.PePanels[$Key].Top - $pg.AutoScrollPosition.Y - 80 } else { 0 })) }
}

# ---------- the edited preset ----------
function Test-PeCurrent { return (-not $script:PeName -or -not $script:Cur -or [string]$script:PeName -eq [string]$script:Cur.name) }
function Get-PeTarget {
    if (Test-PeCurrent) { return $script:Cur }
    $ps = @($script:Store.presets)
    for ($i = 0; $i -lt $ps.Count; $i++) {
        if ($ps[$i] -and [string]$ps[$i].name -eq [string]$script:PeName) {
            if (-not $ps[$i].PSObject.Properties['stretchMode'] -or -not $ps[$i].PSObject.Properties['mBoost'] -or -not $ps[$i].PSObject.Properties['gView']) {
                $ps[$i] = ConvertTo-Profile $ps[$i]; $script:Store.presets = $ps   # an old entry: every field present before it is edited
            }
            return $ps[$i]
        }
    }
    $script:PeName = ''   # deleted or renamed elsewhere: back to the selected preset
    return $script:Cur
}
function Select-PresetToEdit([string]$Name) {
    if (-not $Name) { return }
    if ($script:PeSaveTimer -and $script:PeSaveTimer.Enabled) { Invoke-PeSaveNow }
    # one preset at a time: the one shown here is the one Activate uses
    if ($script:Cur -and $Name -ne [string]$script:Cur.name -and (Test-Path Function:\Open-Preset)) { Open-Preset $Name -Quiet }
    $script:PeName = if ($script:Cur -and $Name -eq [string]$script:Cur.name) { '' } else { $Name }
    $script:PeFormat = ''
    Sync-PresetEditor
}

# One value of the edited preset. The selected preset: Set-ProfileField (saved with the working copy, Home follows).
# Any other preset: saved only (never applied), Home cards refreshed after a short pause.
function Set-PeField([string]$Path, $Value) {
    if ($script:Loading) { return }
    if (Test-PeCurrent) { Set-ProfileField $Path $Value; return }
    $p = Get-PeTarget
    if ($p.PSObject.Properties[$Path]) { $p.$Path = $Value } else { $p | Add-Member -NotePropertyName $Path -NotePropertyValue $Value -Force }
    Request-PeSave
}
function Request-PeSave {
    if ($script:SaveTimer) {   # the window: deferred like Save-Working (dragging a slider does not rewrite data.json each tick)
        if (-not $script:PeSaveTimer) { $script:PeSaveTimer = New-Object Windows.Forms.Timer; $script:PeSaveTimer.Interval = 500; $script:PeSaveTimer.Add_Tick({ Invoke-PeSaveNow }) }
        $script:PeSaveTimer.Stop(); $script:PeSaveTimer.Start()
    } else { Invoke-PeSaveNow }
}
function Invoke-PeSaveNow {
    if ($script:PeSaveTimer) { $script:PeSaveTimer.Stop() }
    try { Save-Store; if (Test-Path Function:\Refresh-PresetList) { Refresh-PresetList } } catch { Write-Log ERROR "Preset save: $($_.Exception.Message)" }
}

# A part's 'With Activate' switch ('screen' | 'colours' | 'graphics' | 'boost'); applied at once while Active.
function Set-PePart([string]$Part, [bool]$On) {
    if (Test-PeCurrent) {
        if ($Part -eq 'boost') { Set-PresetBoostIncluded $script:Cur $On }
        else { Set-ProfileField ([string]$script:PresetPartFields[$Part]) $On }
        Sync-UiFromProfile   # Home switches follow
        if (Test-Path Function:\Invoke-HomeLiveApply) { Invoke-HomeLiveApply }
    } else {
        if ($Part -eq 'boost') { Set-PresetBoostIncluded (Get-PeTarget) $On } else { [void](Set-PresetPart (Get-PeTarget) $Part $On) }
        Request-PeSave
    }
    Sync-PeHeader
}

# Everything on the page from the edited preset (events muted). Also reached through Sync-UiFromProfile -> Sync-ScreenPage.
function Sync-ScreenPage { Sync-PresetEditor }
function Sync-PresetEditor {
    $u = $script:UI; if (-not $u.PePick) { return }
    $was = $script:Loading; $script:Loading = $true
    try {
        Sync-PeHeader
        Sync-PeScreen
        Sync-PeColours
        if (Test-Path Function:\Sync-PeGraphics) { Sync-PeGraphics }   # Fortnite plugin
    } finally { $script:Loading = $was }
    Update-WModeNotes
    Update-PeStack
}
function Sync-PeHeader {
    $u = $script:UI; if (-not $u.PePick) { return }
    $p = Get-PeTarget
    $was = $script:Loading; $script:Loading = $true
    try {
        $names = @(Get-Presets | ForEach-Object { [string]$_.name })
        if ($script:Cur -and $names -notcontains [string]$script:Cur.name) { $names += [string]$script:Cur.name }
        $script:PeNames = $names
        Set-ComboItems $u.PePick ([string[]]@($names | ForEach-Object { Get-PresetLabel $_ }))
        $u.PePick.SelectedIndex = [Math]::Max(0, [Array]::IndexOf([string[]]$names, [string]$p.name))
        $u.PeNote.Text = if (Test-PeCurrent) { Tx 'Changes are saved in this preset.' } else { Tx 'Not selected: changes are only saved.' }
        if ($u.PePart) { $u.PePart.Checked = [bool](Get-PresetPart $p 'screen'); $u.PePart.Invalidate() }
        if ($u.PePartCol) { $u.PePartCol.Checked = [bool](Get-PresetPart $p 'colours'); $u.PePartCol.Invalidate() }
    } finally { $script:Loading = $was }
}

# ---------------- SCREEN TAB ----------------
function Build-PeScreenTab($P) {
    $u = $script:UI
    $a = Add-Card $P '' 40 8 440 300; $u.PeScrCard = $a
    [void](Add-Caption $a (Tx 'Format') 22 18 160)
    $u.PeFmt = New-Object Segmented; $u.PeFmt.SetBounds(22, 42, 396, 34); foreach ($q in $script:PeFormatItems) { [void]$u.PeFmt.Items.Add($(if ($q -eq 'All') { Tx 'Any' -C format } else { $q })) }   # 'All' is a filter, not a format
    $a.Controls.Add($u.PeFmt)
    $u.PeFmt.Add_SelectedChanged({ if (-not $script:Loading -and $script:UI.PeFmt.SelectedIndex -ge 0) { $script:PeFormat = $script:PeFormatItems[$script:UI.PeFmt.SelectedIndex]; Sync-PresetEditor } })
    [void](Add-Caption $a (Tx 'Resolution') 22 92 200)
    [void](Add-Caption $a (Tx 'Refresh rate') 254 92 160)
    $u.Res = Add-Combo $a @((Tx 'Native resolution')) 22 116 222
    $u.Res.Add_SelectionChangeCommitted({ if (-not $script:Loading) { Select-Resolution } })
    $u.PeHz = Add-Combo $a @((Tx 'Current Hz')) 254 116 164
    $u.PeHz.Add_SelectionChangeCommitted({ if (-not $script:Loading) { Select-RefreshRate } })
    # monitor (only with several monitors)
    $u.PeMonCap = Add-Caption $a (Tx 'Monitor') 22 166 200
    $u.PeMon = Add-Combo $a @((Tx 'Main screen')) 22 190 396
    $u.PeMon.Add_SelectionChangeCommitted({ if (-not $script:Loading) { Select-Monitor } })
    $u.PeScreens = @(Get-ScreenList)
    $u.PePicCap = Add-Caption $a (Tx 'Picture') 22 166 200
    $u.PeStretch = New-Object Segmented; $u.PeStretch.SetBounds(22, 190, 396, 36)
    foreach ($q in (Tx 'Stretch to fill'), (Tx 'Black bars')) { [void]$u.PeStretch.Items.Add($q) }
    $a.Controls.Add($u.PeStretch)
    $u.PeStretch.Add_SelectedChanged({ if (-not $script:Loading -and $script:UI.PeStretch.SelectedIndex -ge 0) { Set-PeStretchMode $(if ($script:UI.PeStretch.SelectedIndex -eq 0) { 'fill' } else { 'bars' }) } })
    $u.PeResNote = Add-Text $a '' 22 236 396 36 8.5 'Muted'
    Set-PeScreenLayout
    # preview: how the picture sits on this monitor
    $b = Add-Card $P '' 496 8 304 300; $u.PePrevCard = $b
    [void](Add-Caption $b (Tx 'Preview' -C pane) 20 18 200)
    $u.PeShape = New-Object Windows.Forms.PictureBox; $u.PeShape.SetBounds(20, 42, 264, 168); $u.PeShape.BackColor = [Th]::Card; $u.PeShape.SizeMode = 'Normal'   # i18n-ok
    $b.Controls.Add($u.PeShape)
    $u.PeShapeText = Add-Text $b '' 20 220 264 40 9 'Muted'
    # warning line (Windowed kept with a stretched screen, Update-WModeNotes)
    $u.ScreenWModeNote = Add-Text $P '' 40 320 760 20 9 'Bad'; $u.ScreenWModeNote.ForeColor = [Th]::Bad; $u.ScreenWModeNote.Visible = $false
}
# Monitor row only with several monitors; the Picture row moves up without it.
function Set-PeScreenLayout {
    $u = $script:UI; if (-not $u.PeScrCard) { return }
    $multi = @($u.PeScreens).Count -gt 1
    $u.PeMonCap.Visible = $multi; $u.PeMon.Visible = $multi
    $y = if ($multi) { 240 } else { 166 }
    $u.PePicCap.Top = $y; $u.PeStretch.Top = $y + 24; $u.PeResNote.Top = $y + 70
    $u.PeScrCard.Height = [Math]::Max(300, $y + 70 + 40 + 14)   # both cards end on the same line
    if ($u.PePrevCard) { $u.PePrevCard.Height = $u.PeScrCard.Height }
    if ($u.ScreenWModeNote) { $u.ScreenWModeNote.Top = 8 + $u.PeScrCard.Height + 12 }
}
function Get-PeDevice { $p = Get-PeTarget; if ($p -and $p.PSObject.Properties['mon']) { return (Resolve-ScreenDevice ([string]$p.mon)) }; return '' }
function Get-ScreenDeviceOfCur { Resolve-ScreenDevice ([string]$script:Cur.mon) }
function Format-PeRes([string]$Res) { if (-not $Res) { return '' }; return (([string]$Res) -replace 'x', $script:PeX) }

function Sync-PeScreen {
    $u = $script:UI; if (-not $u.Res) { return }
    $p = Get-PeTarget; $dev = Get-PeDevice
    # screens plugged in or out since the page was built: the row appears / goes away by itself
    $hadMany = @($u.PeScreens).Count -gt 1; $u.PeScreens = @(Get-ScreenList)
    if ((@($u.PeScreens).Count -gt 1) -ne $hadMany) { Set-PeScreenLayout }
    if (@($u.PeScreens).Count -gt 1) {
        Set-ComboItems $u.PeMon ([string[]]@($u.PeScreens | ForEach-Object { Get-ScreenChoiceLabel $_ }))
        $mi = 0; for ($k = 0; $k -lt @($u.PeScreens).Count; $k++) { if (($dev -and $u.PeScreens[$k].Device -ieq $dev) -or (-not $dev -and $u.PeScreens[$k].Primary)) { $mi = $k } }   # a saved screen that is gone shows the main screen (the note below says so)
        $u.PeMon.SelectedIndex = $mi
    }
    $res = [string]$p.res
    $fmt = $script:PeFormat
    if (-not $fmt) { $f = Get-ResFormat $res; $fmt = if ($script:PeFormatItems -contains $f) { $f } elseif ($res) { 'All' } else { '4:3' } }   # i18n-ok
    $u.PeFmt.SetSelectedSilently([Array]::IndexOf([string[]]$script:PeFormatItems, $fmt))
    $list = @(Get-FormatResolutions $fmt $dev)
    $items = @((Tx 'Native resolution')) + @($list | ForEach-Object { Format-PeRes $_ })
    if ($res -and $list -notcontains $res) { $items += (Format-PeRes $res) }
    $script:PeResItems = @('') + @($list) + $(if ($res -and $list -notcontains $res) { @($res) } else { @() })
    Set-ComboItems $u.Res ([string[]]($items + @((Tx 'Custom...') -replace '\.\.\.$', [string][char]0x2026)))
    $u.Res.SelectedIndex = $(if ($res) { [Math]::Max(0, [Array]::IndexOf([string[]]$script:PeResItems, $res)) } else { 0 })
    $rates = @(if ($res) { Get-RefreshRates $res $dev })
    $hzItems = @((Tx 'Current Hz')) + @($rates | ForEach-Object { "$_ Hz" })   # i18n-ok
    if ($res -and [int]$p.hz -gt 0 -and $rates -notcontains [int]$p.hz) { $hzItems += "$($p.hz) Hz" }   # i18n-ok
    Set-ComboItems $u.PeHz ([string[]]$hzItems)
    $u.PeHz.SelectedIndex = $(if ($res -and [int]$p.hz -gt 0) { [Math]::Max(0, [Array]::IndexOf([string[]]$hzItems, "$($p.hz) Hz")) } else { 0 })
    $u.PeHz.Enabled = [bool]$res
    $fill = Get-PresetStretch $p $true
    $u.PeStretch.SetSelectedSilently($(if ($fill) { 0 } else { 1 }))
    $u.PeStretch.Enabled = [bool]$res
    $u.PeResNote.Text = if ($res -and -not (Test-ResolutionListed $res $dev)) { Tx '{0} is not offered by your driver: add it as a custom resolution in {1}.' (Format-PeRes $res) (Get-ScalingPanelNames) } else { Get-ScreenFallbackNote $p }
    $u.PeResNote.ForeColor = [Th]::Muted
    foreach ($c in $u.Res, $u.PeHz, $u.PeMon, $u.PeFmt, $u.PeStretch) { $c.Invalidate() }
    Update-PeShape
}

function Select-Resolution {
    $u = $script:UI; $i = $u.Res.SelectedIndex
    $items = @($script:PeResItems)
    if ($i -lt 0) { return }
    if ($i -ge $items.Count) {   # Custom...
        $v = [Dlg]::Prompt($script:Form, (Tx 'Custom resolution'), (Tx 'Width x height, for example 1440x1080'), '')
        $r = if ($v) { ConvertTo-Resolution $v } else { $null }
        if (-not $r -or $r.W -lt 640 -or $r.H -lt 480) { if ($v) { Show-Toast (Tx 'Invalid resolution. Example: 1440x1080.') 2 }; Sync-PresetEditor; return }
        $t = "$($r.W)x$($r.H)"
        $script:PeFormat = ''
    } else { $t = [string]$items[$i] }
    $p = Get-PeTarget; $dev = Get-PeDevice
    if ($t -eq '') { Set-PeField 'hz' 0; Set-PeField 'res' ''; Sync-PresetEditor; return }
    Set-PeField 'res' $t
    # a refresh rate the new resolution does not offer goes back to the normal rate
    if ([int]$p.hz -gt 0 -and (@(Get-RefreshRates $t $dev) -notcontains [int]$p.hz)) { Set-PeField 'hz' 0 }
    Sync-PresetEditor
    if (Test-PeCurrent) { Invoke-ScreenManualAfterChange }   # Active: applied now with a 10 s 'Keep this resolution?' (src\app\Actions.ps1)
}
function Select-RefreshRate {
    $t = [string]$script:UI.PeHz.Text
    $hz = if ($t -match '^(\d+) Hz$') { [int]$Matches[1] } else { 0 }
    Set-PeField 'hz' $hz
    Sync-PresetEditor
    if (Test-PeCurrent) { Update-Ui; Invoke-ScreenManualAfterChange }
}
function Select-Monitor {
    $i = $script:UI.PeMon.SelectedIndex
    $l = @($script:UI.PeScreens)
    if ($i -lt 0 -or $i -ge $l.Count) { return }
    $dev = if ($l[$i].Primary) { '' } else { [string]$l[$i].Device }
    $p = Get-PeTarget
    Set-PeField 'mon' $dev
    Set-PeField 'monName' $(if ($dev) { [string]$l[$i].Name } else { '' })   # the model name: finds the screen again if Windows renumbers it
    Set-PeVibranceRow
    # resolution / rate the other monitor does not offer: back to native / normal rate
    if ($p.res -and -not (@(Get-RefreshRates $p.res $dev).Count)) { Set-PeField 'res' '' }
    if ([int]$p.hz -gt 0 -and (@(Get-RefreshRates $p.res $dev) -notcontains [int]$p.hz)) { Set-PeField 'hz' 0 }
    Sync-PresetEditor
}
function Set-PeStretchMode([string]$Mode) {
    if (@('fill', 'bars') -notcontains $Mode) { return }
    Set-PeField 'stretchMode' $Mode
    if (Test-PeCurrent) {
        # the old global flag follows the selected preset until Home / History read stretchMode (hand-off in docs\BACKLOG.md)
        if ($script:Store.settings.PSObject.Properties['stretch']) { $script:Store.settings.stretch = ($Mode -eq 'fill') } else { $script:Store.settings | Add-Member -NotePropertyName stretch -NotePropertyValue ($Mode -eq 'fill') -Force }
        Save-Working
        if (Test-Path Function:\Update-HomeRows) { Update-HomeRows }
        Invoke-ScreenManualAfterChange
    }
    Update-PeShape
}

# Preview of the Screen tab: the monitor, and the game picture on it (stretched to fill or with black bars).
function Update-PeShape {
    $u = $script:UI; if (-not $u.PeShape) { return }
    $p = Get-PeTarget; $dev = Get-PeDevice
    $nw = 1920; $nh = 1080
    try { $n = @(& $script:DisplayIO.Native $dev); if ($n.Count -ge 2 -and [int]$n[0] -gt 0 -and [int]$n[1] -gt 0) { $nw = [int]$n[0]; $nh = [int]$n[1] } } catch { }
    $r = ConvertTo-Resolution ([string]$p.res)
    $fill = Get-PresetStretch $p $true
    $old = $u.PeShape.Image
    $u.PeShape.Image = New-PeShapeBitmap $u.PeShape.Width $u.PeShape.Height $nw $nh $r $fill
    if ($old) { $old.Dispose() }
    $nf = Get-ResolutionFormat $nw $nh
    $u.PeShapeText.Text = if (-not $r) { Tx 'Native resolution, {0} ({1}).' "$nw$($script:PeX)$nh" $nf }
        elseif ($fill) { Tx '{0} ({1}) stretched to fill your {2} screen.' (Format-PeRes $p.res) (Get-ResolutionFormat $r.W $r.H) $nf }
        else { Tx '{0} ({1}) with black bars on your {2} screen.' (Format-PeRes $p.res) (Get-ResolutionFormat $r.W $r.H) $nf }
}
function New-PeShapeBitmap([int]$W, [int]$H, [int]$NW, [int]$NH, $R, [bool]$Fill) {
    $bm = New-Object Drawing.Bitmap ([Math]::Max(10, $W)), ([Math]::Max(10, $H))
    $g = [Drawing.Graphics]::FromImage($bm)
    try {
        $g.SmoothingMode = 'AntiAlias'; $g.Clear([Th]::Card)
        # monitor: native shape, centred, with a stand
        $sc = [Math]::Min(($W - 16) / [double]$NW, ($H - 30) / [double]$NH)
        $mw = [int]($NW * $sc); $mh = [int]($NH * $sc); $mx = [int](($W - $mw) / 2); $my = 6
        $rim = New-Object Drawing.Pen ([Th]::Line), 3
        $stand = New-Object Drawing.SolidBrush ([Th]::Line)
        $g.FillRectangle($stand, [int]($W / 2 - 18), $my + $mh + 4, 36, 4); $g.FillRectangle($stand, [int]($W / 2 - 3), $my + $mh, 6, 6)
        $g.FillRectangle([Drawing.Brushes]::Black, $mx, $my, $mw, $mh)
        # the game picture area (game pixels -> screen)
        $gx = $mx; $gy = $my; $gw = $mw; $gh = $mh; $gwPx = $NW; $ghPx = $NH
        if ($R) {
            $gwPx = $R.W; $ghPx = $R.H
            if (-not $Fill) { $s2 = [Math]::Min($mw / [double]$R.W, $mh / [double]$R.H); $gw = [int]($R.W * $s2); $gh = [int]($R.H * $s2); $gx = $mx + [int](($mw - $gw) / 2); $gy = $my + [int](($mh - $gh) / 2) }
        }
        $sky = New-Object Drawing.Drawing2D.LinearGradientBrush ((New-Object Drawing.Rectangle $gx, $gy, ([Math]::Max(1, $gw)), ([Math]::Max(1, $gh)))), ([Drawing.Color]::FromArgb(64, 74, 96)), ([Drawing.Color]::FromArgb(30, 33, 42)), 90.0
        $g.FillRectangle($sky, $gx, $gy, $gw, $gh)
        $ground = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(44, 52, 46))
        $g.FillRectangle($ground, $gx, $gy + [int]($gh * 0.66), $gw, $gh - [int]($gh * 0.66))
        # a round target, 1/5 of the game height: round in the game, wider when stretched
        $kx = $gw / [double]$gwPx; $ky = $gh / [double]$ghPx
        $d = $ghPx * 0.2
        $tw = [float]($d * $kx); $th = [float]($d * $ky)
        $tc = New-Object Drawing.Pen ([Drawing.Color]::FromArgb(235, 236, 240)), 2
        $g.DrawEllipse($tc, [float]($gx + $gw * 0.5 - $tw / 2), [float]($gy + $gh * 0.45 - $th / 2), $tw, $th)
        $cr = New-Object Drawing.Pen ([Th]::Ok), 1.6
        $cx = $gx + $gw / 2.0; $cy = $gy + $gh * 0.45
        $g.DrawLine($cr, [float]($cx - 6), [float]$cy, [float]($cx - 2), [float]$cy); $g.DrawLine($cr, [float]($cx + 2), [float]$cy, [float]($cx + 6), [float]$cy)
        $g.DrawLine($cr, [float]$cx, [float]($cy - 6), [float]$cx, [float]($cy - 2)); $g.DrawLine($cr, [float]$cx, [float]($cy + 2), [float]$cx, [float]($cy + 6))
        # HUD: health bar, hotbar, minimap
        $hud = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(200, 210, 214, 222))
        $g.FillRectangle($hud, [float]($gx + $gw * 0.04), [float]($gy + $gh * 0.88), [float]($gw * 0.22), [float]([Math]::Max(2, $gh * 0.025)))
        for ($i = 0; $i -lt 5; $i++) { $g.FillRectangle($hud, [float]($gx + $gw * (0.62 + $i * 0.065)), [float]($gy + $gh * 0.85), [float]($gw * 0.05), [float]($gh * 0.08)) }
        $mm = [float]($ghPx * 0.14)
        $g.DrawEllipse($tc, [float]($gx + $gw - $mm * $kx - $gw * 0.03), [float]($gy + $gh * 0.04), [float]($mm * $kx), [float]($mm * $ky))
        $g.DrawRectangle($rim, $mx - 1, $my - 1, $mw + 1, $mh + 1)
        foreach ($o in $rim, $stand, $sky, $ground, $tc, $cr, $hud) { $o.Dispose() }
    } finally { $g.Dispose() }
    return $bm
}

# ---------------- COLOURS TAB ----------------
function Build-PeColoursTab($P) {
    $u = $script:UI
    $a = Add-Card $P '' 40 8 440 300; $u.PeColCard = $a
    [void](Add-Caption $a (Tx 'Colours') 22 18 200)
    $u.PeBri = Add-SliderRow $a (Tx 'Brightness') 22 44 396 -30 30 { param($v) if ($v -gt 0) { "+$v" } else { "$v" } } 124 76
    $u.PeCon = Add-SliderRow $a (Tx 'Contrast') 22 90 396 50 200 { param($v) Format-Pct $v } 124 76
    $u.PeGam = Add-SliderRow $a (Tx 'Gamma') 22 136 396 50 200 { param($v) Format-Num ($v / 100.0) '0.00' } 124 76
    # NVIDIA only (Set-PeVibranceRow hides it elsewhere). The notch under 50 % = vib 0: the preset leaves it as it is
    $u.PeVib = Add-SliderRow $a (Tx 'Digital vibrance') 22 182 396 49 100 { param($v) if ($v -lt 50) { Tx 'Unchanged' -C look } else { Format-Pct $v } } 124 76
    $u.PeVib.Slider.Add_ValueChanged({ if (-not $script:Loading) { $v = [int]$this.Value; Set-PeColour 'vib' $(if ($v -lt 50) { 0 } else { $v }) } })
    foreach ($r in @(@($u.PeBri, 'bri'), @($u.PeCon, 'con'), @($u.PeGam, 'gam'))) {
        $r[0].Slider.Tag = $r[1]
        $r[0].Slider.Add_ValueChanged({ if (-not $script:Loading) { Set-PeColour ([string]$this.Tag) ([int]$this.Value) } })
    }
    $rs = Add-Btn $a (Tx 'Reset colours') 22 196 150 36; $u.PeColReset = $rs
    $rs.Add_Click({ Reset-PeColours })
    $u.PeColNote = Add-Text $a '' 22 244 396 36 8.5 'Muted'
    $b = Add-Card $P '' 496 8 304 300; $u.PeColPrevCard = $b
    [void](Add-Caption $b (Tx 'Before / after') 20 18 200)
    $u.PePreview = New-Object PreviewBox; $u.PePreview.SetBounds(20, 42, 264, 150); $b.Controls.Add($u.PePreview)
    $cap = Add-Btn $b (Tx 'Take a new picture') 20 206 170 36
    $cap.Add_Click({ Invoke-ScreenCapture })
    [void](Add-Text $b (Tx 'Waits 4 s so you can switch to your game.') 20 250 264 36 8.5 'Muted')
}
# The vibrance row only where the preset's monitor has it; the button and the note move down to make room.
function Set-PeVibranceRow {
    $u = $script:UI; if (-not $u.PeVib) { return }
    $on = Test-VibranceSupported (Get-PeDevice)
    foreach ($c in $u.PeVib.Label, $u.PeVib.Slider, $u.PeVib.Value) { $c.Visible = $on }
    $d = if ($on) { 46 } else { 0 }
    $u.PeColReset.Top = 196 + $d; $u.PeColNote.Top = 244 + $d
    $u.PeColCard.Height = 300 + $d; $u.PeColPrevCard.Height = 300 + $d
}
function Sync-PeColours {
    $u = $script:UI; if (-not $u.PeBri) { return }
    $p = Get-PeTarget
    Set-SliderRow $u.PeBri ([int]$p.bri); Set-SliderRow $u.PeCon ([int]$p.con); Set-SliderRow $u.PeGam ([int]$p.gam)
    Set-SliderRow $u.PeVib $(if ([int]$p.vib -ge 50) { [int]$p.vib } else { 49 }); Set-PeVibranceRow
    $u.PePreview.SetValues([int]$p.bri, [int]$p.con, [int]$p.gam)
    $u.PeColNote.Text = if ([int]$p.con -gt 150) { Tx 'Above 150% bright areas lose detail. Windows may refuse very strong values.' } else { '' }
}
function Set-PeColour([string]$Field, [int]$Value) {
    Set-PeField $Field $Value
    if (-not (Get-PresetPart (Get-PeTarget) 'colours')) { Set-PePart 'colours' $true }
    $p = Get-PeTarget; $u = $script:UI
    if ($u.PePreview) { $u.PePreview.SetValues([int]$p.bri, [int]$p.con, [int]$p.gam) }
    if ($u.PeColNote) { $u.PeColNote.Text = if ([int]$p.con -gt 150) { Tx 'Above 150% bright areas lose detail. Windows may refuse very strong values.' } else { '' } }
    if (Test-PeCurrent) { Update-PeLiveColours $(if ($Field -eq 'vib') { 'vib' } else { '' }); Update-Ui }
}
# Active with the colours part on: the selected preset's colours are shown on screen at once.
function Update-PeLiveColours([string]$Field = '') {
    $c = $script:Cur
    if (-not $script:Store.state.active -or -not $c -or -not (Test-ColoursWithActivate)) { return }
    # the driver is only asked when the vibrance itself moved
    $cv = Get-ColourValues (Get-HeartedProfile $c)
    if ($Field -eq 'vib') { [void](Set-Vibrance ([int]$cv.Vib)); return }
    if (Test-Path Function:\Set-ImageAdjustSoon) { Set-ImageAdjustSoon ([int]$cv.Bri) ([int]$cv.Con) ([int]$cv.Gam) } else { [void](Set-ImageAdjust ([int]$cv.Bri) ([int]$cv.Con) ([int]$cv.Gam)) }
    if (Test-Path Function:\Register-ImageChange) { Register-ImageChange }
}
function Reset-PeColours {
    if (Test-PeCurrent) {
        if (Test-Path Function:\Reset-ImageSliders) { Reset-ImageSliders } else { $script:Cur.bri = 0; $script:Cur.con = 100; $script:Cur.gam = 100; $script:Cur.vib = 0; Save-Working; Update-PeLiveColours; Update-PeLiveColours 'vib' }
    } else {
        $p = Get-PeTarget; $p.bri = 0; $p.con = 100; $p.gam = 100; $p.vib = 0; Request-PeSave
    }
    Sync-PresetEditor
}
# Capture for the preview: 4 s to switch to the game, the window minimises, then the screen is captured.
function Invoke-ScreenCapture($Preview = $script:UI.PePreview) {
    if ($script:Busy -or -not $Preview) { return }
    $script:Busy = $true
    $f = $script:Form
    $wait = { param($ms) $e = [DateTime]::Now.AddMilliseconds($ms); while ([DateTime]::Now -lt $e) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 15 } }
    try {
        Show-Toast (Tx 'Picture in 4 s. Switch to your game.')
        & $wait 900
        $f.WindowState = 'Minimized'
        & $wait 3300
        $wasOn = [bool]$script:Store.state.active
        if ($wasOn) { [void](Set-ImageAdjust 0 100 100); & $wait 250 }   # the original picture, without our colours
        $b = Get-ScreenBounds (Get-PeDevice)   # the screen this preset applies to
        if (-not $b) { $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds }
        $bmp = New-Object Drawing.Bitmap $b.Width, $b.Height
        $g = [Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($b.X, $b.Y, 0, 0, $b.Size); $g.Dispose()
        if ($wasOn -and $script:Cur.mColors) { [void](Set-ImageAdjust $script:Cur.bri $script:Cur.con $script:Cur.gam) }
        Restore-MainWindowState; $f.Activate()   # i18n-ok (a maximised window comes back maximised)
        [ScreenPic]::Shutter($Preview, $bmp)   # shared by every preview, memory only; the service owns $bmp
        Show-Toast (Tx 'New picture taken') 1
    } finally { Restore-MainWindowState; $script:Busy = $false }   # i18n-ok
}

# ---------------- "..." menu of the edited preset ----------------
function Show-PresetEditMenu($Ctl) {
    if ($script:Headless) { return }
    $m = New-Object Windows.Forms.ContextMenuStrip
    $items = @(@('dup', (Tx 'Duplicate')), @('ren', (Tx 'Rename')), @('share', ((Tx 'Share...') -replace '\.\.\.$', [string][char]0x2026)))
    if (Test-PeShipped) { $items += , @('reset', (Tx 'Reset')) }
    $items += , @('del', (Tx 'Delete'))
    foreach ($e in $items) { $mi = $m.Items.Add([string]$e[1]); $mi.Tag = [string]$e[0]; $mi.Add_Click({ Invoke-PresetEditAction ([string]$this.Tag) }) }
    $m.Add_Closed({ $this.Dispose() })
    $m.Show($Ctl, (New-Object Drawing.Point 0, ($Ctl.Height + 4)))
}
function Get-PeShippedPreset {
    if (-not (Test-Path Function:\Get-ShippedPresets)) { return $null }
    $n = [string](Get-PeTarget).name
    return (@(Get-ShippedPresets (Get-BestStretchResolution (Get-StretchCandidates (Get-PeDevice)))) | Where-Object { [string]$_.name -eq $n } | Select-Object -First 1)
}
function Test-PeShipped { return [bool](Get-PeShippedPreset) }
function Invoke-PresetEditAction([string]$Action) {
    $p = Get-PeTarget; $n = [string]$p.name
    switch ($Action) {
        'dup' {
            $new = [Dlg]::Prompt($script:Form, (Tx 'Duplicate preset'), (Tx 'Name'), (Get-UniquePresetName (Tx '{0} copy' $n)))
            if (-not $new) { return }
            $new = $new.Trim(); if (-not $new) { return }
            if (@(Get-Presets | Where-Object { $_.name -eq $new }).Count) { Show-Toast (Tx 'A preset called "{0}" already exists' $new) 2; return }
            if (Test-Path Function:\Flush-StoreSave) { Flush-StoreSave }
            $c = ConvertTo-Profile $p; $c.name = $new
            Save-Preset $c
            $script:PeName = $new
            if (Test-Path Function:\Refresh-PresetList) { Refresh-PresetList }
            Sync-PresetEditor
            Show-Toast (Tx 'Preset "{0}" created' $new) 1
        }
        'ren' {
            if (Test-PeCurrent) { if (Test-Path Function:\Rename-CurrentPreset) { Rename-CurrentPreset }; Sync-PresetEditor; return }
            $new = [Dlg]::Prompt($script:Form, (Tx 'Rename preset'), (Tx 'New name'), $n)
            if (-not $new) { return }
            $new = $new.Trim(); if (-not $new -or $new -eq $n) { return }
            if (@(Get-Presets | Where-Object { $_.name -eq $new }).Count) { Show-Toast (Tx 'A preset called "{0}" already exists' $new) 2; return }
            $p.name = $new; $script:PeName = $new
            [void](Update-PresetRefs $n $new)
            Invoke-PeSaveNow; Sync-PresetEditor
        }
        'share' {
            $done = $false
            if (Test-Path Function:\Open-SharingPage) { try { Open-SharingPage -Kind 'preset' -Id $n; $done = $true } catch { Write-Log WARN "Share preset: $($_.Exception.Message)" } }
            if (-not $done -and (Test-Path Function:\New-ShareProfileCode)) {
                try { [Windows.Forms.Clipboard]::SetText((New-ShareProfileCode (ConvertTo-Profile $p))); Show-Toast (Tx 'Code copied. Paste it to a friend.') 1 } catch { Show-Toast (Tx "Couldn't copy the code. Details in the log.") 2; Write-Log WARN "Share code: $($_.Exception.Message)" }
            }
        }
        'reset' {
            $s = Get-PeShippedPreset; if (-not $s) { return }
            if (-not [Dlg2]::Confirm($script:Form, (Tx 'Reset "{0}"?' $n), (Tx 'Its screen, colours and graphics go back to the shipped values.'), (Tx 'Reset'), $false)) { return }
            foreach ($f in 'res', 'hz', 'bri', 'con', 'gam', 'vib', 'gq', 'g3d', 'gfps', 'gvs', 'rend', 'mblur', 'wmode', 'stretchMode', 'gView', 'gShadow', 'gAA', 'gTex', 'gFx', 'gPost', 'gFoliage') {
                if ($p.PSObject.Properties[$f]) { $p.$f = $s.$f } else { $p | Add-Member -NotePropertyName $f -NotePropertyValue $s.$f -Force }
            }
            foreach ($f in 'gfxParts', 'colParts') { Set-ModProp $p $f $null }   # a reset puts every part back
            if (Test-PeCurrent) { Save-Working; Sync-UiFromProfile; if (Test-Path Function:\Invoke-HomeLiveApply) { Invoke-HomeLiveApply } } else { Invoke-PeSaveNow; Sync-PresetEditor }
            Show-Toast (Tx 'Preset "{0}" reset' $n) 1
        }
        'del' {
            if (Test-PeCurrent) { if (Test-Path Function:\Remove-CurrentPreset) { Remove-CurrentPreset }; $script:PeName = ''; Sync-PresetEditor; return }
            if (@(Get-Presets).Count -le 1) { Show-Toast (Tx 'Keep at least one preset') 2; return }
            if (-not [Dlg2]::Confirm($script:Form, (Tx 'Delete this preset?'), (Tx '"{0}" is deleted. This can''t be undone.' $n), (Tx 'Delete'), $true)) { return }
            if ($script:UI.PePreview) { [Fx]::Delete($script:UI.PePreview) }
            [void](Remove-Preset $n); $script:PeName = ''
            if (Test-Path Function:\Refresh-PresetList) { Refresh-PresetList }
            Sync-PresetEditor
            Show-Toast (Tx 'Preset deleted')
        }
    }
}

# -Shots: one picture per tab (Presets-Screen, -Colours, -Graphics, -Boost). Wired into the -Shots list by a later WP.
function Save-PresetEditorShots([string]$Dir) {
    Show-Page 'Presets'
    foreach ($k in @($script:PeShown)) {
        Show-PresetTab $k
        [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 200; [Windows.Forms.Application]::DoEvents()
        Save-FormShot $Dir "Presets-$k"   # i18n-ok
    }
    Show-PresetTab 'Screen'   # i18n-ok
}

# ---------------- GRAPHICS PANEL OF THE GAME PAGE (selected preset) ----------------
$script:QuickPresets = @(
    @{ name = 'Performance'; gq = 0; g3d = 100; gfps = 0; gvs = $false; rend = 'es31' },
    @{ name = 'Balanced'; gq = 2; g3d = 100; gfps = 0; gvs = $false; rend = 'sm6' },
    @{ name = 'Max quality'; gq = 3; g3d = 100; gfps = 0; gvs = $false; rend = 'sm6' })

$script:WModeNames = @('As in game', 'Fullscreen', 'Windowed fullscreen', 'Windowed')   # i18n: keys

# Window mode notes (Game page next to V-Sync, Presets > Graphics and Screen); the Home hint uses Get-WModeWarning -Applied
# (src\app\MainWindow.ps1 Update-Ui). Get-WModeWarning / Get-EffectiveWMode: src\core\FortniteGfx.ps1
function Get-WModeNote($P) {
    if ((Test-Path Function:\Test-GameFeature) -and -not (Test-GameFeature 'graphics')) { return @('', 'Muted') }
    $w = Get-WModeWarning $P
    if ($w) { return @($w, 'Bad') }
    if ($P.res -and [string]$P.wmode -eq 'keep') { return @((Tx 'As in game uses Windowed fullscreen while the screen is stretched.'), 'Muted') }
    return @('', 'Muted')
}
function Update-WModeNotes {
    $u = $script:UI
    if ($script:Cur -and $u.WModeNote) { $n = Get-WModeNote $script:Cur; $u.WModeNote.Text = $n[0]; $u.WModeNote.ForeColor = if ($n[1] -eq 'Bad') { [Th]::Bad } else { [Th]::Muted } }
    if (-not $u.PePick) { return }
    $p = Get-PeTarget; if (-not $p) { return }
    $n = Get-WModeNote $p
    if ($u.PeWModeNote) { $u.PeWModeNote.Text = $n[0]; $u.PeWModeNote.ForeColor = if ($n[1] -eq 'Bad') { [Th]::Bad } else { [Th]::Muted } }
    if ($u.ScreenWModeNote) { $w = if ($n[1] -eq 'Bad') { $n[0] } else { '' }; $u.ScreenWModeNote.Text = $w; $u.ScreenWModeNote.Visible = [bool]$w }
}
