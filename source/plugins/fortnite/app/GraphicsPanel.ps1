# Fortnite plugin: the graphics panel of the Fortnite page, 'Read from Fortnite' and the Engine.ini switch.

# ---------------- GRAPHICS TAB (the edited preset) ----------------
function Build-PeGraphicsTab($P) {
    $u = $script:UI
    $a = Add-Card $P '' 40 8 440 392
    [void](Add-Caption $a (Tx 'Quality') 22 18 200)
    $u.PeGfxFold = Add-Btn $a (Tx 'More options' -C gfx) 288 10 130 30 -Flat
    $u.PeGfxFold.Add_Click({ $script:PeGfxDetails = -not $script:PeGfxDetails; Sync-PresetEditor })
    $u.PeGq = New-Object Segmented; $u.PeGq.SetBounds(22, 42, 396, 36); foreach ($q in $script:QualityNames) { [void]$u.PeGq.Items.Add((Tx $q)) }
    $a.Controls.Add($u.PeGq)
    $u.PeGq.Add_SelectedChanged({ if (-not $script:Loading -and $script:UI.PeGq.SelectedIndex -ge 0) { Set-PeQuality $script:UI.PeGq.SelectedIndex } })
    $simple = New-Object Collections.Generic.List[object]
    # the rendering mode is not a preset setting: one choice for Fortnite (Home, Fortnite page)
    $simple.Add((Add-Text $a (Tx 'Rendering mode (Performance or DirectX) is chosen on Home or on the Fortnite page.') 22 102 396 48 9 'Muted'))
    $u.PeG3d = Add-SliderRow $a (Tx '3D resolution') 22 170 396 50 100 { param($v) Format-Pct $v } 120 84
    $u.PeGfps = Add-SliderRow $a (Tx 'FPS limit') 22 214 396 0 360 { param($v) if ($v -eq 0) { Tx 'Unlimited' } else { Tx '{0} fps' -C limit $v } } 120 84
    foreach ($r in @(@($u.PeG3d, 'g3d'), @($u.PeGfps, 'gfps'))) {
        $simple.Add($r[0].Label); $simple.Add($r[0].Slider); $simple.Add($r[0].Value)
        $r[0].Slider.Tag = $r[1]
        $r[0].Slider.Add_ValueChanged({ if (-not $script:Loading) { Set-PeGfx ([string]$this.Tag) ([int]$this.Value) } })
    }
    $u.PeGfxSimple = $simple.ToArray()
    # details: one row per detailed setting, in place of the simple rows
    $det = New-Object Collections.Generic.List[object]
    $u.PeGfxSeg = @{}
    $y = 94
    foreach ($k in $script:GfxDetail.Keys) {
        $lb = Add-Text $a (Tx $script:GfxDetailNames[$k]) 22 $y 130 34 9.5 'Text'; $lb.TextAlign = 'MiddleLeft'; $lb.Visible = $false; $det.Add($lb)
        $sg = New-Object Segmented; $sg.SetBounds(152, $y, 266, 34); foreach ($q in $script:QualityNames) { [void]$sg.Items.Add((Tx $q)) }
        $sg.Tag = $k; $sg.Visible = $false; $a.Controls.Add($sg); $det.Add($sg); $u.PeGfxSeg[$k] = $sg
        $sg.Add_SelectedChanged({ if (-not $script:Loading -and $this.SelectedIndex -ge 0) { Set-PeGfx ([string]$this.Tag) ([int]$this.SelectedIndex) } })
        $y += 38
    }
    $dn = Add-Text $a (Tx 'Quality sets all of these at once.') 22 ($y + 4) 396 18 8.5 'Muted'; $dn.Visible = $false; $det.Add($dn)
    $u.PeGfxDetail = $det.ToArray()

    $b = Add-Card $P '' 496 8 304 392
    [void](Add-Caption $b (Tx 'Motion blur') 20 18 200)
    $u.PeMblur = New-Object Segmented; $u.PeMblur.SetBounds(20, 42, 264, 34); foreach ($q in (Tx 'As in game'), (Tx 'On'), (Tx 'Off')) { [void]$u.PeMblur.Items.Add($q) }
    $b.Controls.Add($u.PeMblur)
    $u.PeMblur.Add_SelectedChanged({ if (-not $script:Loading -and $script:UI.PeMblur.SelectedIndex -ge 0) { Set-PeGfx 'mblur' @('keep', 'on', 'off')[$script:UI.PeMblur.SelectedIndex] } })
    [void](Add-Caption $b (Tx 'Window mode') 20 92 200)
    $u.PeWMode = Add-Combo $b @($script:WModeNames | ForEach-Object { Tx $_ }) 20 116 264
    $u.PeWMode.Add_SelectionChangeCommitted({ $i = $script:UI.PeWMode.SelectedIndex; if (-not $script:Loading -and $i -ge 0) { Set-PeGfx 'wmode' $script:WModeValues[$i] } })
    if ($u.PeTip) { $u.PeTip.SetToolTip($u.PeWMode, (Tx 'Windowed fullscreen fills a stretched screen exactly.')) }
    $u.PeGvs = Add-Switch $b 'V-Sync' 15 166 270
    $u.PeGvs.Add_CheckedChanged({ if (-not $script:Loading) { Set-PeGfx 'gvs' ([bool]$this.Checked) } })
    $u.PeWModeNote = Add-Text $b '' 20 200 264 36 8.5 'Muted'
    [void](Add-Divider $b 20 246 264)
    $u.PeAdv = Add-Btn $b (Tx 'Advanced') 14 256 130 30 -Flat
    $u.PeAdv.Add_Click({ $script:PeAdvOpen = -not $script:PeAdvOpen; Sync-PresetEditor })
    # forced motion blur off (Engine.ini, written only on this click, see src\core\FortniteGfx.ps1). Not part of a preset.
    $u.PeEngMb = Add-Switch $b (Tx 'Motion blur off (Engine.ini)') 15 294 270
    $u.PeEngMb.Add_CheckedChanged({ if (-not $script:Loading) { Invoke-EngineMotionBlurSwitch ([bool]$this.Checked) } })
    $u.PeEngMbNote = Add-Text $b '' 20 326 264 54 8.5 'Muted'
    Sync-EngineMotionBlurUi
}

function Sync-PeGraphics {
    $u = $script:UI; if (-not $u.PeGq) { return }
    $p = Get-PeTarget
    $u.PeGq.SetSelectedSilently([int]$p.gq)
    Set-SliderRow $u.PeG3d ([int]$p.g3d); Set-SliderRow $u.PeGfps ([Math]::Min(360, [int]$p.gfps))
    $u.PeMblur.SetSelectedSilently([Math]::Max(0, [Array]::IndexOf(@('keep', 'on', 'off'), [string]$p.mblur)))
    $u.PeWMode.SelectedIndex = [Math]::Max(0, [Array]::IndexOf($script:WModeValues, [string]$p.wmode))
    $u.PeGvs.Checked = [bool]$p.gvs; $u.PeGvs.Invalidate()
    foreach ($k in $script:GfxDetail.Keys) { $v = if ($p.PSObject.Properties[$k]) { [int]$p.$k } else { [int]$p.gq }; $u.PeGfxSeg[$k].SetSelectedSilently($v) }
    $open = [bool]$script:PeGfxDetails
    foreach ($c in $u.PeGfxSimple) { $c.Visible = -not $open }
    foreach ($c in $u.PeGfxDetail) { $c.Visible = $open }
    $u.PeGfxFold.Text = if ($open) { Tx 'Fewer options' -C gfx } elseif (Test-ProfileCustomQuality $p) { Tx 'More options (custom)' } else { Tx 'More options' -C gfx }
    $u.PeGfxFold.Invalidate()
    $u.PeAdv.Text = if ($script:PeAdvOpen) { Tx 'Hide advanced' } else { Tx 'Advanced' }; $u.PeAdv.Invalidate()
    $u.PeEngMb.Visible = [bool]$script:PeAdvOpen; $u.PeEngMbNote.Visible = [bool]$script:PeAdvOpen
}

function Set-PeGfx([string]$Field, $Value) {
    Set-PeField $Field $Value
    if ($Field -eq 'wmode') { Update-WModeNotes }
    if ($script:GfxDetail.Contains($Field) -and $script:UI.PeGfxFold) { $script:UI.PeGfxFold.Text = if ($script:PeGfxDetails) { Tx 'Fewer options' -C gfx } elseif (Test-ProfileCustomQuality (Get-PeTarget)) { Tx 'More options (custom)' } else { Tx 'More options' -C gfx }; $script:UI.PeGfxFold.Invalidate() }
    if (Test-PeCurrent) { Sync-GfxPanelFromCur; if (@('g3d', 'gfps') -notcontains $Field) { Update-Ui } }
}

# The Game page graphics panel (same selected preset) follows an edit made here, cheaply (no full Sync-UiFromProfile).
function Sync-GfxPanelFromCur {
    $u = $script:UI; $p = $script:Cur; if (-not $u.Gq -or -not $p) { return }
    $was = $script:Loading; $script:Loading = $true
    try {
        $u.Gq.SetSelectedSilently([int]$p.gq); Set-SliderRow $u.G3d ([int]$p.g3d); Set-SliderRow $u.Gfps ([Math]::Min(360, [int]$p.gfps))
        $u.Gvs.Checked = [bool]$p.gvs; $u.Gvs.Invalidate()
        if ($u.Mblur) { $u.Mblur.SetSelectedSilently([Math]::Max(0, [Array]::IndexOf(@('keep', 'on', 'off'), [string]$p.mblur))) }
    } finally { $script:Loading = $was }
    Sync-GfxDetails
}

function Set-PeQuality([int]$Q) {
    if ($script:Loading) { return }
    $p = Get-PeTarget
    Set-ProfileQuality $p $Q
    if (Test-PeCurrent) { Save-Working; Sync-UiFromProfile } else { Request-PeSave; Sync-PresetEditor }
}

# 'Read from Fortnite': the game's current graphics into a preset (default: the selected one). Called by the Game page
# Repair (WP5, src\app\GamesPage.ps1) and kept under its old name Read-FromFortnite.
function Invoke-ReadGfxFromGame($Profile = $null) {
    $g = Read-GfxSettings
    if (-not $g) { Show-Toast (Tx 'Fortnite settings not found. Launch the game once first.') 2; return $false }
    $p = if ($Profile) { $Profile } else { $script:Cur }
    [void](Set-ProfileFromGfx $p $g)
    if ([object]::ReferenceEquals($p, $script:Cur)) { Save-Working; Sync-UiFromProfile } else { Request-PeSave; Sync-PresetEditor }
    Show-Toast (Tx 'Settings read from Fortnite') 1
    return $true
}

function Read-FromFortnite { [void](Invoke-ReadGfxFromGame) }

# Graphics part of the Game page (quality, 3D resolution, FPS limit, motion blur, window mode, V-Sync; the details fold
# holds the six detailed values and the Engine.ini switch). $g = the panel it fills (Game page, tab Graphics). 'Read from
# Fortnite' lives in the Game page Repair (Invoke-ReadGfxFromGame).
function Build-GfxPanel($g) {
    $u = $script:UI
    $a = Add-Card $g '' 292 8 508 468
    [void](Add-Caption $a (Tx 'Quality') 22 20 200)
    # the detailed values sit behind this fold: the default view stays simple
    $u.GfxFold = Add-Btn $a (Tx 'More options' -C gfx) 346 10 140 30
    $u.GfxFold.Add_Click({ Show-GfxDetails (-not $script:GfxDetailsOpen) })
    $u.Gq = New-Object Segmented; $u.Gq.SetBounds(22, 46, 464, 40); foreach ($q in $script:QualityNames) { [void]$u.Gq.Items.Add((Tx $q)) }
    $a.Controls.Add($u.Gq)
    $u.Gq.Add_SelectedChanged({ if (-not $script:Loading -and $script:UI.Gq.SelectedIndex -ge 0) { Set-ProfileQuality $script:Cur $script:UI.Gq.SelectedIndex; Save-Working; Sync-GfxDetails; Update-Ui } })
    $simple = New-Object Collections.Generic.List[object]
    $u.G3d = Add-SliderRow $a (Tx '3D resolution') 22 186 464 50 100 { param($v) Format-Pct $v } 120 84
    $u.Gfps = Add-SliderRow $a (Tx 'FPS limit') 22 226 464 0 360 { param($v) if ($v -eq 0) { Tx 'Unlimited' } else { Tx '{0} fps' -C limit $v } } 120 84
    foreach ($r in $u.G3d, $u.Gfps) { $simple.Add($r.Label); $simple.Add($r.Slider); $simple.Add($r.Value) }
    Bind-Slider $u.G3d 'g3d' { Update-Ui }; Bind-Slider $u.Gfps 'gfps' { Update-Ui }
    $ml = Add-Text $a (Tx 'Motion blur') 22 270 120 36 9.5 'Text'; $ml.TextAlign = 'MiddleLeft'; $simple.Add($ml)
    $u.Mblur = New-Object Segmented; $u.Mblur.SetBounds(142, 270, 344, 36); foreach ($q in (Tx 'As in game'), (Tx 'On'), (Tx 'Off')) { [void]$u.Mblur.Items.Add($q) }
    $a.Controls.Add($u.Mblur); $simple.Add($u.Mblur)
    $u.Mblur.Add_SelectedChanged({ if ($script:UI.Mblur.SelectedIndex -ge 0 -and $script:Cur.PSObject.Properties['mblur']) { Set-ProfileField 'mblur' @('keep', 'on', 'off')[$script:UI.Mblur.SelectedIndex]; Update-Ui } })
    $wl = Add-Text $a (Tx 'Window mode') 22 316 120 36 9.5 'Text'; $wl.TextAlign = 'MiddleLeft'; $simple.Add($wl)
    $u.WMode = Add-Combo $a @($script:WModeNames | ForEach-Object { Tx $_ }) 142 316 344; $simple.Add($u.WMode)
    $u.WMode.Add_SelectionChangeCommitted({ $i = $script:UI.WMode.SelectedIndex; if ($i -ge 0) { Set-ProfileField 'wmode' $script:WModeValues[$i]; Update-Ui } })
    $u.Gvs = Add-Switch $a 'V-Sync' 17 362 200; $simple.Add($u.Gvs)
    # window mode note next to V-Sync: the stretched-screen warning (Windowed) or what 'As in game' does (Update-WModeNotes)
    $u.WModeNote = Add-Text $a '' 222 362 264 34 8.5 'Muted'; $u.WModeNote.TextAlign = 'MiddleLeft'; $simple.Add($u.WModeNote)
    Bind-Switch $u.Gvs 'gvs'
    $u.GfxSimpleCtl = $simple.ToArray()
    # Details: one row per Fortnite setting (the other quality settings follow Quality), then the Engine.ini switch
    $det = New-Object Collections.Generic.List[object]
    $u.GfxDetailSeg = @{}
    $y = 102
    foreach ($k in $script:GfxDetail.Keys) {
        $lb = Add-Text $a (Tx $script:GfxDetailNames[$k]) 22 $y 140 34 9.5 'Text'; $lb.TextAlign = 'MiddleLeft'; $lb.Visible = $false; $det.Add($lb)
        $sg = New-Object Segmented; $sg.SetBounds(162, $y, 324, 34); foreach ($q in $script:QualityNames) { [void]$sg.Items.Add((Tx $q)) }
        $sg.Tag = $k; $sg.Visible = $false; $a.Controls.Add($sg); $det.Add($sg); $u.GfxDetailSeg[$k] = $sg
        $sg.Add_SelectedChanged({ if (-not $script:Loading -and $this.SelectedIndex -ge 0) { Set-ProfileField ([string]$this.Tag) $this.SelectedIndex; Update-Ui } })
        $y += 38
    }
    $dn = Add-Text $a (Tx 'Quality sets all of these at once.') 24 ($y + 2) 460 18 8.5 'Muted'; $dn.Visible = $false; $det.Add($dn)
    # forced motion blur off (Engine.ini, written only on this click, see FortniteGfx.ps1)
    $u.EngMb = Add-Switch $a (Tx 'Motion blur off (Engine.ini)') 17 ($y + 26) 464; $u.EngMb.Visible = $false; $det.Add($u.EngMb)
    $u.EngMbNote = Add-Text $a '' 22 ($y + 56) 464 34 8.5 'Muted'; $u.EngMbNote.Visible = $false; $det.Add($u.EngMbNote)
    $u.EngMb.Add_CheckedChanged({ if (-not $script:Loading) { Invoke-EngineMotionBlurSwitch ([bool]$this.Checked) } })
    $u.GfxDetailCtl = $det.ToArray()
    Sync-EngineMotionBlurUi
    $script:GfxDetailsOpen = $false
}

$script:GfxDetailNames = @{ gView = 'View distance'; gShadow = 'Shadows'; gAA = 'Anti-aliasing'; gTex = 'Textures'; gFx = 'Effects'; gPost = 'Post-processing'; gFoliage = 'Foliage' }   # i18n: keys

# Details fold (Game page): shows the six detailed settings and the Engine.ini switch in place of the simple ones (and back).
function Show-GfxDetails([bool]$Open) {
    $u = $script:UI; if (-not $u.GfxDetailCtl) { return }
    $script:GfxDetailsOpen = $Open
    foreach ($c in $u.GfxSimpleCtl) { $c.Visible = -not $Open }
    foreach ($c in $u.GfxDetailCtl) { $c.Visible = $Open }
    Sync-GfxDetails
}

function Sync-GfxDetails {
    $u = $script:UI; if (-not $u.GfxDetailSeg) { return }
    $p = $script:Cur
    $was = $script:Loading; $script:Loading = $true
    try {
        foreach ($k in $script:GfxDetail.Keys) { $v = if ($p.PSObject.Properties[$k]) { [int]$p.$k } else { [int]$p.gq }; $u.GfxDetailSeg[$k].SetSelectedSilently($v); $u.GfxDetailSeg[$k].Invalidate() }
        if ($u.WMode) { $u.WMode.SelectedIndex = [Math]::Max(0, [Array]::IndexOf($script:WModeValues, [string]$p.wmode)) }
        if ($u.GfxFold) { $u.GfxFold.Text = if ($script:GfxDetailsOpen) { Tx 'Fewer options' -C gfx } elseif (Test-ProfileCustomQuality $p) { Tx 'More options (custom)' } else { Tx 'More options' -C gfx }; $u.GfxFold.Invalidate() }
    } finally { $script:Loading = $was }
}

function Apply-QuickPreset([int]$Index) {
    if ($script:Loading -or $Index -lt 0) { return }
    $q = $script:QuickPresets[$Index]
    foreach ($k in 'gq', 'g3d', 'gfps', 'gvs') { $script:Cur.$k = $q[$k] }
    Set-ProfileQuality $script:Cur $q.gq
    Save-Working
    Sync-UiFromProfile
}

function Sync-QuickMatch {
    if ($script:Loading) { return }
    $script:Loading = $true
    try { if ($script:UI.GQuick) { $script:UI.GQuick.SetSelectedSilently((Get-QuickMatch)) } } finally { $script:Loading = $false }
}

function Get-QuickMatch {
    $p = $script:Cur
    for ($i = 0; $i -lt $script:QuickPresets.Count; $i++) {
        $q = $script:QuickPresets[$i]
        if ($p.gq -eq $q.gq -and $p.g3d -eq $q.g3d -and $p.gfps -eq $q.gfps -and [bool]$p.gvs -eq $q.gvs) { return $i }
    }
    return -1
}

# Engine.ini switch: the Game page fold and Presets > Graphics > Advanced show the same file state.
$script:EngMbWarn = 'Unsupported by Epic: Fortnite may ignore it, anti-cheat risk unknown. Backed up first.'   # i18n: keys

function Sync-EngineMotionBlurUi {
    $u = $script:UI; if (-not $u.EngMb -and -not $u.PeEngMb) { return }
    $st = Get-EngineMotionBlurState; $was = $script:Loading; $script:Loading = $true
    $txt = if ($st.State -eq 'Other') { Tx 'Your Engine.ini has its own motion blur lines. FastConfig leaves them alone.' } else { Tx $script:EngMbWarn }
    try {
        foreach ($k in @(@('EngMb', 'EngMbNote'), @('PeEngMb', 'PeEngMbNote'))) {
            $sw = $u[$k[0]]; if (-not $sw) { continue }
            $sw.Checked = ($st.State -eq 'On'); $sw.Enabled = ($st.State -ne 'Other'); $sw.Invalidate()
            if ($u[$k[1]]) { $u[$k[1]].Text = $txt }
        }
    } finally { $script:Loading = $was }
}

function Invoke-EngineMotionBlurSwitch([bool]$On) {
    $r = Set-EngineMotionBlurOff $On
    Show-Toast $r.Message $(if ($r.Ok) { 0 } else { 2 })
    Sync-EngineMotionBlurUi
}
