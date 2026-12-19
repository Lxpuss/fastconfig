# Fortnite plugin: the "Fortnite" game page and the rendering mode controls (also on Home).

function Build-GamePage($pg) {
    $u = $script:UI
    Add-PageHeader $pg (Tx 'Game')
    $u.GmTitle = $pg.Controls['PageTitle']   # the game's name (Sync-GamePage)
    # one view with everything about the game (0.9.4): rendering mode, images, quality, window, launch, automatic, repair.
    # The cards use page coordinates minus the 88 px of header.
    $view = New-Object Windows.Forms.Panel; $view.SetBounds(0, 88, 840, 560); $view.BackColor = [Th]::Bg; $pg.Controls.Add($view)
    $view.AutoScroll = $true; [DarkScroll]::Apply($view)
    $u.FnPanels = @($view)
    # the rendering mode first (Fortnite only); the rest of the page sits in $o, moved up when the card is hidden
    $rc = Add-Card $view '' 40 8 760 112
    $u.FnRend = Add-RendererControls $rc 22 10 716
    $u.FnRend | Add-Member -NotePropertyName Card -NotePropertyValue $rc
    $o = New-Object Windows.Forms.Panel; $o.SetBounds(0, 120, 812, 708); $o.BackColor = [Th]::Bg; $view.Controls.Add($o); $u.FnBody = $o

    # Fortnite's own settings, one choice each ('Leave as is' = FastConfig does not write it): the loaded preset keeps them
    $gx = New-Object Windows.Forms.Panel; $gx.SetBounds(0, 0, 812, 328); $gx.BackColor = [Th]::Bg; $o.Controls.Add($gx); $u.FnGfx = $gx
    $c1 = Add-Card $gx '' 40 8 760 66
    [void](Add-Caption $c1 (Tx 'Preset for this game') 22 22 220)
    $u.GmPreset = Add-Combo $c1 @('') 250 16 240
    $u.GmPreset.Add_SelectionChangeCommitted({ if (-not $script:Loading) { Set-GamePresetFromPage } })
    $u.GmPresetNote = Add-Text $c1 '' 504 14 236 40 8.5 'Muted'
    $u.FnValues = @{}
    $im = Add-Card $gx '' 40 86 372 122
    [void](Add-Caption $im (Tx 'Images') 22 14 200)
    Add-FnRow $im 'gfxfps' 22 40 160 172
    Add-FnRow $im 'gfxvsync' 22 78 160 172
    $wn = Add-Card $gx '' 428 86 372 122
    [void](Add-Caption $wn (Tx 'Window') 22 14 200)
    Add-FnRow $wn 'gfxwindow' 22 40 150 182
    Add-FnRow $wn 'gfxblur' 22 78 150 182
    $q = Add-Card $gx '' 40 220 760 106; $u.FnQualCard = $q
    [void](Add-Caption $q (Tx 'Quality') 22 14 200)
    $l = Add-Text $q (Tx 'Quality preset') 22 40 130 30 9.5 'Text'; $l.TextAlign = 'MiddleLeft'
    $u.FnQuality = Add-Combo $q @('') 152 40 200; $u.FnQuality.AccessibleName = Tx 'Quality preset'
    $u.FnQuality.Add_SelectionChangeCommitted({ if (-not $script:Loading) { Set-FnQuality $this.SelectedIndex } })
    Add-FnRow $q 'gfxresolution' 390 40 130 200
    $u.FnDetailsBtn = Add-Btn $q (Tx 'Details') 14 74 150 28 -Flat
    $u.FnDetailsBtn.Add_Click({ Set-UiFold 'fngfx' (-not (Get-UiFold 'fngfx')); Sync-GamePage })
    $i = 0
    foreach ($part in (Get-SplitGroup 'gfx').Parts) {
        if ($part -eq 'gfxresolution') { continue }
        Add-FnRow $q $part (22 + ($i % 2) * 368) (110 + [int][Math]::Floor($i / 2) * 38) 150 200
        $i++
    }

    $rest = New-Object Windows.Forms.Panel; $rest.SetBounds(0, 328, 812, 380); $rest.BackColor = [Th]::Bg; $o.Controls.Add($rest); $u.FnRest = $rest
    $c2 = Add-Card $rest '' 40 8 372 190
    [void](Add-Caption $c2 (Tx 'Launch') 22 16 300)
    $u.GmLaunch = Add-Switch $c2 (Tx 'Launch after Activate') 17 42 340
    $u.GmLaunch.Add_CheckedChanged({ if (-not $script:Loading) { [void](Set-GameSetting (Get-ActiveGameId) 'launchAfter' ([bool]$this.Checked)); Sync-GamePage; if (Test-Path Function:\Update-HomeHero) { Update-HomeHero } } })
    $u.GmDelayLbl = Add-Text $c2 (Tx 'Start' -C launch) 22 88 80 36 9.5 'Text'; $u.GmDelayLbl.TextAlign = 'MiddleLeft'
    $u.GmDelay = Add-Combo $c2 @($script:GmDelayNames | ForEach-Object { Tx $_ }) 110 88 240
    $u.GmDelay.Add_SelectionChangeCommitted({ if (-not $script:Loading) { $i = [Math]::Max(0, $script:UI.GmDelay.SelectedIndex); [void](Set-GameSetting (Get-ActiveGameId) 'launchDelay' ([int]$script:GmDelaySteps[$i])) } })
    $u.GmAccLbl = Add-Text $c2 (Tx 'Account') 22 136 80 36 9.5 'Text'; $u.GmAccLbl.TextAlign = 'MiddleLeft'
    $u.GmAccount = Add-Combo $c2 @((Tx 'Current account')) 110 136 240
    $u.GmAccount.Add_SelectionChangeCommitted({ Set-LaunchAccountFromCombo $this })

    $c3 = Add-Card $rest '' 428 8 372 190
    [void](Add-Caption $c3 (Tx 'Automatic') 22 16 300)
    [void](Add-Text $c3 (Tx 'The two switches are on Home, at the top.') 22 42 328 34 9.5 'Text')
    $u.GmAutoHome = Add-Btn $c3 (Tx 'Home') 22 112 330 32
    $u.GmAutoHome.Add_Click({ Show-Page 'Home' })
    $u.GmAutoNote = Add-Text $c3 '' 22 74 328 36 8.5 'Muted'   # what the two switches do together (Get-GameAutoNote)
    # a game with its own 'With Activate' list (made in an older version, or by a Home change while it is the game shown)
    $u.GmModsReset = Add-Btn $c3 (Tx 'Use the common module list') 22 150 330 30
    $u.GmModsReset.Add_Click({ Clear-GameActivateModules (Get-ActiveGameId); Sync-GamePage })

    $u.GmKeys = Add-Btn $rest (Tx 'Key presets') 40 214 130 36; $u.GmKeys.Add_Click({ Show-Page 'KeyPresets' })
    $u.GmAccounts = Add-Btn $rest (Tx 'Account switcher') 182 214 140 36; $u.GmAccounts.Add_Click({ Show-Page 'Accounts' })
    $u.GmRepair = Add-Btn $rest (Tx 'Repair') 334 214 130 36; $u.GmRepair.Add_Click({ Show-GameRepair (-not $script:GmRepairOpen) })
    $u.GmAddGame = Add-Btn $rest (Tx 'Add a game') 650 214 150 36; $u.GmAddGame.Add_Click({ Show-FirstRun -Edit })   # same picker as Settings > Games
    $u.GmRepairCard = Add-Card $rest '' 40 262 760 112
    [void](Add-Caption $u.GmRepairCard (Tx 'Repair') 22 16 300)
    $rb = Add-Btn $u.GmRepairCard (Tx 'Restore original file') 22 42 200 36; $rb.Add_Click({ Invoke-RestoreFortniteFile })
    $rg = Add-Btn $u.GmRepairCard (Tx 'Read from Fortnite') 234 42 200 36; $rg.Add_Click({ Invoke-GameReadGfx })
    [void](Add-Text $u.GmRepairCard (Tx 'Restores the file as it was before FastConfig.') 22 86 716 18 8.5 'Muted')
    $u.GmRepairCard.Visible = $false

    $pg.Add_VisibleChanged({ if ($this.Visible) { Sync-GamePage } })
    Sync-GamePage
}

# ---------- one Fortnite setting: 'Leave as is' or a value ----------
$script:FnFpsSteps = @(0, 60, 120, 144, 165, 240, 360)

$script:Fn3dSteps = @(50, 60, 70, 75, 80, 90, 100)

function Add-FnRow($Card, [string]$Part, [int]$X, [int]$Y, [int]$LabelW, [int]$ComboW) {
    $d = Get-SplitModuleDef $Part
    $l = Add-Text $Card (Tx $d.Title) $X $Y $LabelW 32 9.5 'Text'; $l.TextAlign = 'MiddleLeft'; $l.AutoEllipsis = $true
    $cb = Add-Combo $Card @('') ($X + $LabelW) $Y $ComboW; $cb.Tag = $Part; $cb.AccessibleName = Tx $d.Title
    $cb.Add_SelectionChangeCommitted({ if (-not $script:Loading) { Set-FnValue ([string]$this.Tag) $this.SelectedIndex } })
    $script:UI.FnValues[$Part] = @{ Combo = $cb; Label = $l; Values = @() }
}

# The choices of a line: texts and the preset values behind them ($null = leave as is).
function Get-FnChoices([string]$Part, $P) {
    $e = ([string](Get-SplitModuleDef $Part).Edit).Split(':'); $field = $e[1]
    $texts = @((Tx 'Leave as is')); $vals = @($null)
    switch ($e[0]) {
        'level' { for ($i = 0; $i -lt 4; $i++) { $texts += (Tx ($script:QualityNames[$i]) -C quality); $vals += $i } }
        'vsync' { $field = 'gvs'; $texts += @((Tx 'Off'), (Tx 'On')); $vals += @($false, $true) }
        'combo' {
            if ($field -eq 'mblur') { $texts += @((Tx 'Off'), (Tx 'On')); $vals += @('off', 'on') }
            else { for ($i = 1; $i -lt @($script:WModeValues).Count; $i++) { $texts += (Tx $script:WModeNames[$i]); $vals += $script:WModeValues[$i] } }
        }
        'slider' {
            $steps = if ($field -eq 'gfps') { $script:FnFpsSteps } else { $script:Fn3dSteps }
            $cur = [int]$P.$field
            foreach ($v in @(@($steps) + $cur | Sort-Object -Unique)) { $texts += $(if ($field -ne 'gfps') { "$v %" } elseif ($v -le 0) { Tx 'No cap' } else { "$v fps" }); $vals += $v }   # i18n-ok (a unit)
        }
    }
    return @{ Field = $field; Texts = $texts; Values = $vals }
}

function Set-FnValue([string]$Part, [int]$Index) {
    if (-not $script:Cur -or $Index -lt 0) { return }
    $v = @($script:UI.FnValues[$Part].Values)
    if ($Index -ge $v.Count) { return }
    if ($Index -eq 0) { if (Test-SplitPartOn $Part) { [void](Set-SplitPartOn $Part $false) } }
    else {
        $field = (Get-FnChoices $Part $script:Cur).Field
        Set-ProfileField $field $v[$Index]
        if (-not (Test-SplitPartOn $Part)) { [void](Set-SplitPartOn $Part $true) }   # applies at once while Active
        elseif ($script:Store.state.active -and (Test-Path Function:\Invoke-HomeLiveApply)) { Invoke-HomeLiveApply }
    }
    Update-FnViews
}

# Item 0 = leave every quality setting as it is; 1..4 = that level everywhere.
function Set-FnQuality([int]$Index) {
    if (-not $script:Cur -or $Index -lt 0 -or $Index -gt 4) { return }
    if ($Index -eq 0) { [void](Set-SplitGroupOn 'gfx' $false) }
    else {
        Set-GroupQuality ($Index - 1)
        if ($script:Store.state.active -and (Test-Path Function:\Invoke-HomeLiveApply)) { Invoke-HomeLiveApply }
    }
    Update-FnViews
}

function Update-FnViews {
    if (Test-Path Function:\Sync-UiFromProfile) { Sync-UiFromProfile }
    Sync-GamePage
    if (Test-Path Function:\Update-HomeRows) { if ($script:UI.HomePage -and -not $script:UI.HomePage.Visible) { $script:HomeDirty = $true } else { Update-HomeRows } }
}

function Sync-FnGfx {
    $u = $script:UI; $p = $script:Cur
    if (-not $u.FnValues -or -not $p) { return }
    foreach ($part in @($u.FnValues.Keys)) {
        $r = $u.FnValues[$part]; $c = Get-FnChoices $part $p
        $r.Values = $c.Values
        Set-ComboItems $r.Combo ([string[]]$c.Texts)
        $i = 0
        if (Test-SplitPartOn $part) { for ($k = 1; $k -lt @($c.Values).Count; $k++) { if ($c.Values[$k] -eq $p.($c.Field)) { $i = $k } } }
        $r.Combo.SelectedIndex = $i
    }
    $names = @((Tx 'Leave as is')) + @($script:QualityNames | ForEach-Object { Tx $_ -C quality })
    $on = @(Get-SplitPartsOn 'gfx' | Where-Object { $_ -ne 'gfxresolution' }).Count
    $levels = @(Get-SplitPartsOn 'gfx' | Where-Object { $_ -ne 'gfxresolution' } | ForEach-Object { [int]$p.(([string](Get-SplitModuleDef $_).Edit).Split(':')[1]) } | Sort-Object -Unique)
    $total = @((Get-SplitGroup 'gfx').Parts).Count - 1
    $sel = if (-not $on) { 0 } elseif ($on -eq $total -and $levels.Count -eq 1) { $levels[0] + 1 } else { 5 }
    if ($sel -eq 5) { $names += (Tx 'Custom') }
    Set-ComboItems $u.FnQuality ([string[]]$names)
    $u.FnQuality.SelectedIndex = $sel
    $open = [bool](Get-UiFold 'fngfx')
    foreach ($part in (Get-SplitGroup 'gfx').Parts) { if ($part -ne 'gfxresolution') { $u.FnValues[$part].Combo.Visible = $open; $u.FnValues[$part].Label.Visible = $open } }
    $u.FnDetailsBtn.Text = if ($open) { Tx 'Hide details' } else { Tx 'Details' }
    $u.FnQualCard.Height = $(if ($open) { 110 + 4 * 38 + 10 } else { 106 })
    $u.FnGfx.Height = $u.FnQualCard.Bottom + 2
}

function Show-FortniteTab([int]$i) {
    $u = $script:UI; if ($i -lt 0 -or -not $u.FnPanels -or $i -ge @($u.FnPanels).Count) { return }
    for ($k = 0; $k -lt @($u.FnPanels).Count; $k++) { $u.FnPanels[$k].Visible = ($k -eq $i) }
    $u.FnPanels[$i].BringToFront()
}

# ---- Rendering mode: one choice for Fortnite, the same control on Home and at the top of the Fortnite page ----
$script:RendererValues = @('es31', 'sm6', 'sm5', '')   # the order of the four buttons

# $W = the width of the control; $X, $Y inside $Parent. Returns { Seg; Note }.
function Add-RendererControls($Parent, [int]$X, [int]$Y, [int]$W) {
    [void](Add-Caption $Parent (Tx 'Rendering mode') $X $Y $W)
    $seg = New-Object Segmented; $seg.SetBounds($X, ($Y + 22), $W, 36)
    foreach ($t in (Tx 'Performance'), 'DirectX 12', 'DirectX 11', (Tx 'Leave as in game')) { [void]$seg.Items.Add($t) }   # i18n-ok
    $Parent.Controls.Add($seg)
    $seg.Add_SelectedChanged({ if (-not $script:Loading -and $this.SelectedIndex -ge 0) { Set-RendererFromUi $script:RendererValues[$this.SelectedIndex] } })
    $note = Add-Text $Parent '' $X ($Y + 62) $W 34 8.5 'Muted'
    return [pscustomobject]@{ Seg = $seg; Note = $note }
}

function Set-RendererFromUi([string]$Value) {
    if ((Set-RendererChoice $Value) -eq 'failed') { Show-Toast (Tx 'Fortnite''s file could not be written. Details in the log.') 2 }
    Sync-RendererControls
    Update-Ui
}

function Sync-RendererControls {
    $u = $script:UI
    if (-not $u.HomeRend -and -not $u.FnRend) { return }
    $text = Get-RendererStatusText ([bool]$script:FnWas)
    $i = [Array]::IndexOf($script:RendererValues, [string](Get-RendererChoice))
    foreach ($r in $u.HomeRend, $u.FnRend) {
        if (-not $r) { continue }
        $r.Seg.SetSelectedSilently($i)
        if ($r.Note.Text -ne $text) { $r.Note.Text = $text }
    }
}

# The line under the Automatic switches: what happens when the game starts / closes, in plain words.
function Get-GameAutoNote([bool]$Activate, [bool]$Revert, [bool]$KeepsSettings = $false) {
    if ($Activate -and $Revert -and $KeepsSettings) { return (Tx 'Screen back when it closes, Fortnite settings kept.') }
    if ($Activate -and $Revert) { return (Tx 'On when it starts, back to normal when it closes.') }
    if ($Activate) { return (Tx 'Stays active after the game closes. Use Back to normal.') }
    if ($Revert) { return (Tx 'Only undoes an automatic activation. Yours stays.') }
    return (Tx 'Nothing happens by itself.')
}

# 'Edit preset' / 'Edit graphics': the Presets editor on the preset chosen in this page's combo (not always the selected one).
function Open-GamePresetEditor([string]$Tab = '') {
    $u = $script:UI; $n = ''
    if ($u.GmPreset) { $i = $u.GmPreset.SelectedIndex; if ($i -ge 0 -and $i -lt @($script:GmPresetNames).Count) { $n = [string]$script:GmPresetNames[$i] } }
    if ($Tab -eq 'Graphics') { Show-Page 'Game'; return }   # graphics are on the game's own page
    if (Test-Path Function:\Show-PresetEditor) { Show-PresetEditor $n $Tab } else { Show-Page 'Presets' }
}

function Show-GameRepair([bool]$Open) {
    $u = $script:UI; $script:GmRepairOpen = $Open
    if ($u.GmRepairCard) { $u.GmRepairCard.Visible = $Open }
    if ($u.GmRepair) { $u.GmRepair.Text = $(if ($Open) { Tx 'Hide repair' } else { Tx 'Repair' }) }
}

# The graphics of a game's file go through WP3's function when it exists (Invoke-ReadGfxFromGame), else the one it replaces.
function Invoke-GameReadGfx {
    if (Test-Path 'function:Invoke-ReadGfxFromGame') { Invoke-ReadGfxFromGame }
    elseif (Test-Path 'function:Read-FromFortnite') { Read-FromFortnite }
}

# Fills the page from the active game's profile.
function Sync-GamePage {
    $u = $script:UI; if (-not $u.GmPreset) { return }
    $id = Get-ActiveGameId; $info = Get-GameInfo $id
    if (-not $info) { return }
    $was = $script:Loading; $script:Loading = $true
    try {
        if ($u.GmTitle -and $u.GmTitle.Text -ne $info.Name) { $u.GmTitle.Text = [string]$info.Name }
        $gfx = Test-GameFeature 'graphics' $id
        if ($u.FnRend) {
            $fn = ($id -eq 'fortnite')
            $u.FnRend.Card.Visible = $fn
            $top = $(if ($fn) { $u.FnRend.Card.Bottom } else { 0 })
            if ($u.FnBody.Top -ne $top) { $u.FnBody.Top = $top }
            Sync-RendererControls
        }
        # preset
        $names = @(Get-PresetsForGame $id | ForEach-Object { [string]$_.name })
        $script:GmPresetNames = $names
        $gp = Find-GameProfile $id
        $sel = if ($gp -and $gp.preset -and $names -contains [string]$gp.preset) { [string]$gp.preset } elseif ($script:Cur -and $names -contains [string]$script:Cur.name) { [string]$script:Cur.name } elseif ($names.Count) { $names[0] } else { '' }
        Set-ComboItems $u.GmPreset ([string[]]$(if ($names.Count) { @($names | ForEach-Object { Get-PresetLabel $_ }) } else { @((Tx 'No preset yet')) }))
        $u.GmPreset.SelectedIndex = $(if ($sel) { [Math]::Max(0, [Array]::IndexOf([string[]]$names, $sel)) } else { 0 })
        $u.GmPreset.Enabled = ($names.Count -gt 0)
        $u.GmPresetNote.Text = $(if ($names.Count) { '' } else { Tx 'Add a preset on Home.' })
        # Fortnite's settings (only for a game whose file FastConfig writes); what follows sits right under them
        $u.FnGfx.Visible = $gfx
        if ($gfx) { Sync-FnGfx }
        $ry = $(if ($gfx) { $u.FnGfx.Height } else { 0 })
        if ($u.FnRest.Top -ne $ry) { $u.FnRest.Top = $ry }
        $u.FnBody.Height = $ry + $u.FnRest.Height
        # launch
        $on = [bool](Get-GameSetting $id 'launchAfter')
        # no Epic Games Launcher on this PC: Fortnite cannot be started, the switch shows off and says why (the saved choice is kept)
        $noEpic = (-not $info.Custom) -and (Test-Path Function:\Test-EpicInstalled) -and -not (Test-EpicInstalled)
        if ($noEpic) { $on = $false }
        $u.GmLaunch.Text = $(if ($noEpic) { Tx 'Launch skipped: Epic Games Launcher not found' } else { Tx 'Launch {0} after Activate' $info.Name })
        $u.GmLaunch.Enabled = -not $noEpic
        $u.GmLaunch.Checked = $on
        $d = [int](Get-GameSetting $id 'launchDelay'); $di = 0
        for ($k = 0; $k -lt $script:GmDelaySteps.Count; $k++) { if ($d -ge $script:GmDelaySteps[$k]) { $di = $k } }
        $u.GmDelay.SelectedIndex = $di
        foreach ($c in $u.GmDelayLbl, $u.GmDelay) { $c.Visible = $on }
        $acc = (Test-GameFeature 'accounts' $id)
        foreach ($c in $u.GmAccLbl, $u.GmAccount) { $c.Visible = $acc -and $on }
        # automatic
        $a = Get-GameAutoOptions $id
        if ($u.GmAutoNote) {
            $u.GmAutoNote.Text = Get-GameAutoNote (Test-HomeAutoActivate $id) $a.Revert ($id -eq 'fortnite' -and (Test-GameKeepWanted))
            $u.GmAutoNote.ForeColor = if ((Test-HomeAutoActivate $id) -and -not $a.Revert) { [Th]::Bad } else { [Th]::Muted }
        }
        $u.GmModsReset.Visible = [bool]($gp -and $gp.PSObject.Properties['modules'] -and $null -ne $gp.modules)
        # tools and repair
        $u.GmKeys.Visible = (Test-GameFeature 'keys' $id); $u.GmAccounts.Visible = $acc
        $u.GmRepair.Visible = $gfx
        if (-not $gfx) { Show-GameRepair $false }
    } finally { $script:Loading = $was }
    if ($acc -and $on) { Update-LaunchAccountCombo }
}

function Set-GameModuleChoice([string]$Id, [bool]$On) {
    $g = Get-ActiveGameId
    $l = @(Get-ActivateModuleIds $g | Where-Object { $_ -ne $Id })
    if ($On) { $l += $Id }
    Set-ActivateModuleIds $l $g
    Sync-GamePage
}

# The preset chooser = the Home selection for this game: remembered in the game's profile and opened like a Home click.
function Set-GamePresetFromPage {
    $u = $script:UI; $i = $u.GmPreset.SelectedIndex
    if ($i -lt 0 -or $i -ge $script:GmPresetNames.Count) { return }
    $n = [string]$script:GmPresetNames[$i]; $g = Get-ActiveGameId
    [void](Set-GameActivePreset $g $n)
    if ([string]$script:Cur.name -ne $n) { Open-Preset $n }
    Sync-GamePage
}

# ---------- Home: the 'Fortnite graphics' row (Set-HomeRowIncluded, src\app\Pages.ps1) ----------
function Test-FortniteIncluded { return [bool]((Test-SplitGroupOn 'gfx') -or (Test-SplitGroupOn 'gfxperf')) }

# Off remembers the lines of both groups; on puts them back (nothing remembered: the graphics lines).
function Set-FortniteIncluded([bool]$On) {
    if ($On) {
        $gids = @('gfx', 'gfxperf' | Where-Object { @(Get-ModuleMemoList $_).Count })
        if (-not $gids.Count) { $gids = @('gfx') }
        foreach ($g in $gids) { [void](Set-SplitGroupOn $g $true) }
    } else { foreach ($g in 'gfx', 'gfxperf') { [void](Set-SplitGroupOn $g $false) } }
    if (Test-Path Function:\Sync-ModuleSwitches) { Sync-ModuleSwitches }
    Update-HomeRows; Update-Ui
}
