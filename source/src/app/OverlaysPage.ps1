# Page "Overlays": show the keys you press (keyboard, WASD, mouse, controller) on top of the game.
# Model and limits: src\core\Overlays.ps1; drawing and input reading: src\ui\InputOverlay.cs.
# Event handlers are not closures: they read .Tag and call script functions.
# Layout (shared grid, content x 40..800): title y 24, one tile per overlay (live preview + switch) at y 96, then the
# card of the selected overlay at y 280 with three tabs: Basics (position, look, size, opacity), Customise (key picker,
# keyboard layout, quick picks / parts), Colours (one colour per part, effects).

$script:OverSel = 1          # selected overlay (index in $script:OverKinds): WASD
$script:OverWins = @{}       # kind -> InputOverlayWindow
$script:OverEdit = $false    # "Move on screen" mode
$script:OverForced = $false  # shown from the quick menu
$script:OverHidden = $false  # hidden from the quick menu
$script:OverTab = 0          # 0 Basics, 1 Customise, 2 Colours
$script:OverTickOn = $false  # 2 s tick hooked (game started / closed -> "Show only while playing")
$script:OverPlayWas = $false
$script:OverColourKeys = @('Outline', 'Letters', 'Pressed key', 'Background', 'White', 'Black', 'Rainbow')   # i18n: keys
$script:OverColourRows = @(
    @{ n = 'Outline'; f = 'border' }, @{ n = 'Letters'; f = 'label' }, @{ n = 'Pressed key'; f = 'fillOn' }, @{ n = 'Background'; f = 'fill' })   # i18n-ok

function Get-OverKind { if ($script:OverCustom) { $script:OverCustom } else { $script:OverKinds[$script:OverSel] } }
function Get-OverLayout { if ($script:Cur -and $script:Cur.over) { [string]$script:Cur.over.layout } else { 'qwerty' } }
# ---------- Custom key overlays (settings.customOverlays, model in src\core\Overlays.ps1) ----------
$script:OverCustom = $null       # selected custom overlay id ('c1'..'c6'), $null = a built-in one
$script:OverTilePage = 0         # tile strip page (6 tiles per page)
function Test-OverCustomId([string]$Kind) { $Kind -match '\Ac[1-6]\z' }
# The stored list, cleaned once per session (every later change goes through the model functions).
function Get-OverCustomList {
    $s = $script:Store.settings
    if (-not $s.PSObject.Properties['customOverlays']) { $s | Add-Member -NotePropertyName customOverlays -NotePropertyValue @() -Force }
    if (-not $script:OverCustomClean) { $s.customOverlays = @(ConvertTo-CustomOverlays $s.customOverlays); $script:OverCustomClean = $true }
    return @($s.customOverlays)
}
function Get-OverCustomIds { @(Get-OverCustomList | ForEach-Object { $_.id }) }
function Get-OverAllKinds { @($script:OverKinds) + @(Get-OverCustomIds) }
function Get-OverItem([string]$Kind) {
    if (-not $Kind) { $Kind = Get-OverKind }
    if (Test-OverCustomId $Kind) { return (Get-CustomOverlay (Get-OverCustomList) $Kind) }
    $it = $script:Cur.over.$Kind
    # an item from an older build (no style / key fields) is completed once with the defaults
    if ($it -and (-not $it.PSObject.Properties['hide'] -or -not $it.PSObject.Properties['anim'] -or -not $it.PSObject.Properties['binds'] -or -not $it.PSObject.Properties['fade'] -or -not $it.PSObject.Properties['art'])) { $it = New-OverlayItem $Kind $it; $script:Cur.over.$Kind = $it }
    return $it
}

function Set-OverRenderer($R, [string]$Kind) {
    $i = Get-OverItem $Kind
    if (-not $i) { return }
    $R.Binds = [string]$i.binds
    $ki = [Array]::IndexOf($script:OverKinds, $Kind)
    $R.Art = ($Kind -eq 'pad') -and [bool]$i.art
    if (Test-OverCustomId $Kind) {
        $ki = [OverlayRenderer]::KindCustom; $R.CustomArr = [int]$i.arr
        if (Test-CustomFree $i) { $R.CustomKeys = [int[]]@(); $R.CustomFree = (ConvertTo-CustomCellArray $i.free) }   # free layout: every key where it was put
        else { $R.CustomKeys = [int[]]@($i.keys); $R.CustomFree = $null }
    }
    $R.ConfigureAll($ki, (Get-OverLayoutIndex $script:Cur.over), [int]$i.opt, [string]$i.hide, [bool]$i.keep,
        [int]$i.scale, [int]$i.alpha, [int]$i.radius, [int]$i.speed, [int]$i.spacing, [int]$i.bw, [int]$i.weight, [int]$i.font,
        [string]$i.fill, [string]$i.border, [string]$i.label, [string]$i.fillOn, [string]$i.labelOn,
        [int]$i.fillA, [int]$i.borderA, [int]$i.labelA, [int]$i.fillOnA, [int]$i.labelOnA)
    $R.Anim = [int]$i.anim
    $R.ArtFill = [int]$i.artFill
}

# ---------- Overlays on screen ----------
# One rule: the Overlays feature is on (+ the page's "Enabled" switch in the full build) and the overlay's own switch is
# on = on screen. "Show only while playing" (setting overOnlyTryhard) = only while Fortnite runs or Tryhard mode is on.
function Get-OverPlaying { Test-Playing }   # any picked game running, or Tryhard mode on (src\app\Actions.ps1)
function Test-OverFeatureOn {
    if (-not $script:Cur -or -not $script:Cur.over) { return $false }
    if ((Get-Command Test-FullProduct -ErrorAction SilentlyContinue) -and -not (Test-FullProduct)) { return [bool](Test-Feature 'overlays') }
    return [bool]$script:Cur.mOver
}
function Test-OverlaysWanted {
    if (-not (Test-OverFeatureOn)) { return $false }
    if (Test-AlwaysOn 'overlays') { return $true }
    return ((Get-OverlayState $true $true ([bool]$script:Store.settings.overOnlyTryhard) (Get-OverPlaying)) -eq 'Shown')
}
function Get-OverStateOf([string]$Kind) {
    $it = Get-OverItem $Kind
    if ($script:OverHidden) { return 'Off' }   # i18n-ok
    if (($script:OverForced -or (Test-AlwaysOn 'overlays')) -and $it.on) { return 'Shown' }   # i18n-ok
    return (Get-OverlayState ([bool]$it.on) (Test-OverFeatureOn) ([bool]$script:Store.settings.overOnlyTryhard) (Get-OverPlaying))
}

# The 2 s tick of the window tells when Fortnite starts / closes: overlays waiting for a game appear / go.
function Register-OverTick {
    if ($script:OverTickOn -or -not $script:UI -or -not $script:UI.Tick) { return }
    $script:OverTickOn = $true
    $script:OverPlayWas = Get-OverPlaying
    $script:UI.Tick.Add_Tick({ Update-OverPlaying })
}
function Update-OverPlaying {
    $p = Get-OverPlaying
    if ($p -eq $script:OverPlayWas) { return }
    $script:OverPlayWas = $p
    if ($script:Store.settings.overOnlyTryhard) { Update-OverlayWindows }
}

# The Overlays page is on screen (Move mode only makes sense there).
function Test-OverPageShown { [bool]($script:Pages -and $script:Pages.Contains('Overlays') -and $script:Pages['Overlays'].Visible) }
function Update-OverlayWindows {
    if (-not $script:Cur -or -not $script:Cur.over) { return }
    Register-OverTick
    if ((Test-Path Function:\Test-SafetyBlocked) -and (Test-SafetyBlocked 'inputOverlay')) {
        # Game safety: the windows are closed, not hidden; the switches keep their state and come back after the game
        $moving = $script:OverEdit
        Close-InputOverlays
        if ($moving) { Sync-OverMoveUi }
        Sync-OverTileStates
        return
    }
    $featureOff = (Get-Command Test-Feature -ErrorAction SilentlyContinue) -and -not (Test-Feature 'overlays')
    $base = (-not $featureOff) -and (-not $script:OverHidden) -and ($script:OverForced -or (Test-OverlaysWanted))
    if ($featureOff -and $script:OverEdit) { Set-OverlayEdit $false; return }
    if ($script:OverEdit -and -not (Test-OverPageShown)) { Set-OverlayEdit $false; return }
    $sel = Get-OverKind
    $lay = Get-OverLayout
    $all = @(Get-OverAllKinds)
    # a deleted custom overlay: its window goes
    foreach ($k in @($script:OverWins.Keys)) { if ($all -notcontains $k) { $w = $script:OverWins[$k]; if ($w -and -not $w.IsDisposed) { try { $w.Close(); $w.Dispose() } catch { } }; $script:OverWins.Remove($k) } }
    foreach ($k in $all) {
        $it = Get-OverItem $k
        $want = ($base -and $it.on) -or ($script:OverEdit -and ($it.on -or $k -eq $sel))
        $w = $script:OverWins[$k]
        if ($want) {
            if (-not $w -or $w.IsDisposed) {
                $w = New-Object InputOverlayWindow
                $w.Tag = $k
                $w.Add_PositionCommitted({ Save-OverPosition $this })
                $script:OverWins[$k] = $w
            }
            $w.Title = (Get-OverTitle $k $lay) + "  $([char]0x00B7)  " + (Tx 'drag to move')
            Set-OverRenderer $w.R $k
            if ($script:OverEdit) { $w.R.SetFade(0, 100) } else { $w.R.SetFade([int]$it.fade, [int]$it.fadeTo) }
            $w.PermX = [int]$it.x; $w.PermY = [int]$it.y
            if ($w.EditMode -ne $script:OverEdit) { $w.EditMode = $script:OverEdit }
            if ($script:Headless -and $w.GetType() -eq [InputOverlayWindow]) { continue }   # -Shots: never on the real screen
            if (-not $w.Visible) { $w.Show() }
            $w.Place()
        } elseif ($w -and -not $w.IsDisposed -and $w.Visible) { $w.Hide() }
    }
    [OverlayHost]::Refresh()
    Sync-OverTileStates
}

function Save-OverPosition($W) {
    $it = Get-OverItem ([string]$W.Tag)
    $it.x = [int]$W.PermX; $it.y = [int]$W.PermY
    Save-Working
    Sync-OverPlace
}

function Test-InputOverlaysShown {
    foreach ($w in $script:OverWins.Values) { if ($w -and -not $w.IsDisposed -and $w.Visible -and -not $w.EditMode) { return $true } }
    return $false
}
# Quick menu: show / hide at once (even outside a game).
function Switch-InputOverlays {
    if (Test-InputOverlaysShown) { $script:OverHidden = $true; $script:OverForced = $false }
    else { $script:OverHidden = $false; $script:OverForced = $true }
    Update-OverlayWindows
}
# Called on activate / back to normal: the normal rule takes over again.
function Reset-OverlayToggles { $script:OverForced = $false; $script:OverHidden = $false; Update-OverlayWindows }

function Close-InputOverlays {
    $script:OverEdit = $false
    foreach ($w in @($script:OverWins.Values)) { if ($w -and -not $w.IsDisposed) { try { $w.Close(); $w.Dispose() } catch { } } }
    $script:OverWins = @{}
}

function Set-OverlayEdit([bool]$On) {
    $script:OverEdit = $On
    Sync-OverMoveUi
    Update-OverlayWindows
}

# ---------- Shared module page header (docs\REORG-PLAN.md 5.2; also used by Decor, Now playing and Microphone) ----------
# ONE header for Crosshair (the Crosshair studio), Overlays, Decor, Now playing, Mic and Stats: title at x 38 / y 24,
# the module switch (MainWindow Sync-ModuleHeaderPill, the app's one switch with On / Off) at title right + 16, 96 x 32,
# y 27, 'Only while playing' right after it (same switch, same centre line), and on the right, ending at x 800, the page
# tabs (Add-ModuleTabs) or the More menu (Add-ModuleMoreButton).
function Get-ModuleStripX($Page) {
    $t = @($Page.Controls.Find('PageTitle', $false)) | Select-Object -First 1
    if ($t) { return [int]($t.Right + 16 + 96 + 8 + 66 + 12) }   # switch, then the module's 'On Home' link
    return 300
}
function Add-ModulePlayingSwitch($Page, [string]$Text = (Tx 'Only while playing')) {
    $w = 70 + [Windows.Forms.TextRenderer]::MeasureText($Text, [Th]::F(9.5, [Drawing.FontStyle]::Regular)).Width
    return (Add-Switch $Page $Text (Get-ModuleStripX $Page) 29 $w)
}
function Add-ModuleTabs($Page, [string[]]$Items, [int]$W = 210) {
    $s = New-Object Segmented; $s.SetBounds(800 - $W, 26, $W, 36); $s.Font = [Th]::H(9)
    foreach ($n in $Items) { [void]$s.Items.Add($n) }
    $Page.Controls.Add($s); $s.BringToFront()
    return $s
}
# 'More' ghost button at the right end of the strip: one menu of { text, action } pairs (Import / Export / Share ...).
function Add-ModuleMoreButton($Page, $Entries) {
    $b = Add-Btn $Page (Tx 'More') 712 27 88 32
    $b.Tag = @($Entries)
    $b.Add_Click({ Show-ModuleMoreMenu $this })
    return $b
}
function Show-ModuleMoreMenu($Btn) {
    if ($script:Headless) { return }
    $m = New-Object Windows.Forms.ContextMenuStrip
    foreach ($e in @($Btn.Tag)) {
        $mi = $m.Items.Add([string]$e[0]); $act = $e[1]; $mi.Add_Click(({ & $act }).GetNewClosure())
    }
    $m.Add_Closed({ $this.Dispose() })
    $m.Show($Btn, 0, $Btn.Height + 2)
}

# ---------- Page ----------
function Add-OverClick($Ctl, [string]$Kind) {
    $Ctl.Tag = $Kind; $Ctl.Cursor = [Windows.Forms.Cursors]::Hand
    $Ctl.Add_Click({ Select-OverKind ([string]$this.Tag) })
}
function New-OverPanel($Card) {
    $p = New-Object Windows.Forms.Panel
    $p.BackColor = [Th]::Card; $p.SetBounds(1, 70, $Card.Width - 2, $Card.Height - 76)
    $Card.Controls.Add($p)
    return $p
}

function Build-OverlaysPage($pg) {
    $u = $script:UI
    $u.OverSub = Add-PageHeader $pg (Tx 'On-screen keys') ' '
    # leaving the page (other page, window hidden) always ends "Move on screen": no overlay stays grabbing clicks
    $pg.Add_VisibleChanged({ if (-not $this.Visible) { if ($script:OverEdit) { Set-OverlayEdit $false }; if ($script:OverCapture) { Stop-OverCapture } } })
    if ($script:Form) { $script:Form.Add_VisibleChanged({ if (-not $script:Form.Visible) { if ($script:OverEdit) { Set-OverlayEdit $false } } }) }
    if ((Get-Command Test-FullProduct -ErrorAction SilentlyContinue) -and -not (Test-FullProduct)) {
        $u.OverOnly = Add-ModulePlayingSwitch $pg (Tx 'Only while playing')
        $u.OverOnly.Checked = [bool]$script:Store.settings.overOnlyTryhard
        Bind-Setting $u.OverOnly 'overOnlyTryhard' { Sync-OverlaysUi }
    } else {
        $u.OverOn = Add-HeaderSwitch $pg 'Enabled'
        Bind-Switch $u.OverOn 'mOver' { Sync-OverlaysUi }
    }

    # one tile per overlay (keyboard, WASD, mouse, controller, custom ones; Stats has its own page, StatsPage.ps1) + "New overlay": live preview, name,
    # state, switch. Six tiles per page; the arrows page through the rest (Sync-OverTileLayout).
    $u.OverTiles = @{}
    $tk = @($script:OverKinds) + @('c1', 'c2', 'c3', 'c4', 'c5', 'c6')
    foreach ($k in $tk) {
        $t = New-Object OverTile; $t.SetBounds(40, 96, 118, 168); $pg.Controls.Add($t)
        Add-OverClick $t $k
        $pv = New-Object InputPreview; $pv.SetBounds(8, 8, 102, 92); $pv.Pad = 8
        $t.Controls.Add($pv)
        Add-OverClick $pv $k
        $nm = Add-Text $t '' 11 106 100 24 10.5 'Text' -Bold; $nm.Font = [Th]::H(10.5); $nm.AutoEllipsis = $true
        Add-OverClick $nm $k
        $st = Add-Text $t '' 11 133 56 18 8.5 'Muted'
        Add-OverClick $st $k
        $sw = Add-Switch $t '' 62 128 50
        $sw.Tag = $k
        $sw.Add_CheckedChanged({ if (-not $script:Loading) { Set-OverOn ([string]$this.Tag) ([bool]$this.Checked) } })
        $u.OverTiles[$k] = [pscustomobject]@{ Tile = $t; Preview = $pv; Name = $nm; State = $st; Switch = $sw }
    }
    # "+ New overlay": a custom overlay of your own keys (up to 6)
    $t = New-Object OverTile; $t.SetBounds(40, 96, 118, 168); $pg.Controls.Add($t)
    $t.Cursor = [Windows.Forms.Cursors]::Hand; $t.Add_Click({ New-OverCustom })
    $plus = Add-Text $t '+' 0 26 118 56 30 'Muted'; $plus.TextAlign = 'MiddleCenter'; $plus.Font = [Th]::H(30); $plus.Cursor = [Windows.Forms.Cursors]::Hand; $plus.Add_Click({ New-OverCustom })
    $nl = Add-Text $t (Tx 'New overlay') 0 100 118 24 10.5 'Text'; $nl.TextAlign = 'MiddleCenter'; $nl.Font = [Th]::H(10.5); $nl.Cursor = [Windows.Forms.Cursors]::Hand; $nl.Add_Click({ New-OverCustom })
    $nh = Add-Text $t (Tx 'Your own keys') 0 126 118 18 8.5 'Muted'; $nh.TextAlign = 'MiddleCenter'; $nh.Cursor = [Windows.Forms.Cursors]::Hand; $nh.Add_Click({ New-OverCustom })
    $u.OverNewTile = $t
    # Share lives in one More menu (same as the other module pages); the pages of tiles use the arrows below it
    $u.OverMore = Add-ModuleMoreButton $pg @(@((Tx 'Import overlays...'), { Import-OverlaysShare }), @((Tx 'Export overlays...'), { Export-OverlaysShare }), @((Tx 'Copy share code'), { Copy-OverlayShareCode }))
    $u.OverPrev = Add-Btn $pg '<' 714 58 40 30; $u.OverPrev.Add_Click({ $script:OverTilePage--; Sync-OverTileLayout })
    $u.OverNext = Add-Btn $pg '>' 760 58 40 30; $u.OverNext.Add_Click({ $script:OverTilePage++; Sync-OverTileLayout })

    # card of the selected overlay
    $c = Add-Card $pg '' 40 280 760 360
    $u.OverType = $c   # MainWindow: profile changes call Sync-OverlaysUi when this exists
    $u.OverName = Add-Text $c '' 21 18 150 32 13 'Text' -Bold; $u.OverName.Font = [Th]::H(13)
    # hotkey of the selected overlay (global, same system and checks as Settings > Hotkeys)
    $hl = Add-Text $c (Tx 'Shortcut') 164 18 68 32 9 'Muted'; $hl.TextAlign = 'MiddleRight'
    $u.OverHk = New-Object HotkeyBox; $u.OverHk.SetBounds(238, 19, 170, 30); $u.OverHk.Tag = 'ovWasd'
    $u.OverHk.Add_Committed({ Set-HotkeyFromBox $this })
    $u.OverHk.Add_CaptureChanged({ if ($this.Capturing) { Suspend-AppHotkeys } else { Complete-HotkeyCapture } })
    $c.Controls.Add($u.OverHk)
    $u.OverTabs = New-Object Segmented; $u.OverTabs.SetBounds(438, 16, 300, 36); $u.OverTabs.Font = [Th]::H(9)
    foreach ($n in (Tx 'Basics'), (Tx 'Customise'), (Tx 'Colours')) { [void]$u.OverTabs.Items.Add($n) }
    $c.Controls.Add($u.OverTabs)
    $u.OverTabs.Add_SelectedChanged({ if ($script:UI.OverTabs.SelectedIndex -ge 0) { $script:OverTab = $script:UI.OverTabs.SelectedIndex; Show-OverTab } })
    [void](Add-Divider $c 22 66 716)
    $u.OverPanels = @((New-OverPanel $c), (New-OverPanel $c), (New-OverPanel $c))
    $pct = { param($v) "$v%" }

    # --- Basics: position | look, size, opacity
    $p = $u.OverPanels[0]
    [void](Add-Caption $p (Tx 'Position on screen') 22 14 300)
    $u.OverMoveBtn = Add-PrimaryBtn $p (Tx 'Move on screen') 22 40 168 38
    $u.OverMoveBtn.Add_Click({ Set-OverlayEdit (-not $script:OverEdit) })
    $rp = Add-Btn $p (Tx 'Reset position') 202 40 138 38
    $rp.Add_Click({ Reset-OverPosition })
    $u.OverMoveHelp = Add-Text $p '' 23 86 330 36 9 'Muted'
    $u.OverPlace = Add-Text $p '' 23 118 330 20 9 'Muted'
    [void](Add-Divider $p 22 150 336)
    [void](Add-Caption $p (Tx 'Fade when idle') 22 162 200)
    $u.OverFade = New-Object Segmented; $u.OverFade.SetBounds(22, 186, 206, 34); $u.OverFade.Font = [Th]::H(8.5)
    foreach ($n in $script:OverFadeDelays) { [void]$u.OverFade.Items.Add($(if ($n -eq 0) { Tx 'Off' -C fade } else { Tx '{0} s' $n })) }
    $p.Controls.Add($u.OverFade)
    $u.OverFade.Add_SelectedChanged({ if ($script:UI.OverFade.SelectedIndex -ge 0) { Set-OverField 'fade' $script:OverFadeDelays[$script:UI.OverFade.SelectedIndex]; Sync-OverFadeUi } })
    $u.OverFadeTo = New-Object Segmented; $u.OverFadeTo.SetBounds(236, 186, 122, 34); $u.OverFadeTo.Font = [Th]::H(8.5)
    foreach ($n in 'Hide', 'Dim') { [void]$u.OverFadeTo.Items.Add((Tx $n)) }   # i18n: keys
    $p.Controls.Add($u.OverFadeTo)
    $u.OverFadeTo.Add_SelectedChanged({ if ($script:UI.OverFadeTo.SelectedIndex -ge 0) { Set-OverField 'fadeTo' @(0, $script:OverFadeDim)[$script:UI.OverFadeTo.SelectedIndex] } })
    $u.OverFadeNote = Add-Text $p '' 23 226 336 18 8.5 'Muted'
    [void](Add-Divider $p 380 14 1 228)
    [void](Add-Caption $p (Tx 'Look') 402 14 200)
    $u.OverLook = New-Object Segmented; $u.OverLook.SetBounds(402, 38, 336, 34); $u.OverLook.Font = [Th]::H(9)
    foreach ($n in $script:OverLooks.Keys) { [void]$u.OverLook.Items.Add((Tx $n)) }
    $p.Controls.Add($u.OverLook)
    $u.OverLook.Add_SelectedChanged({ Set-OverLookByIndex $script:UI.OverLook.SelectedIndex })
    $u.OverScale = Add-SliderRow $p (Tx 'Size') 402 80 336 50 200 $pct 90 60
    $u.OverScale.Slider.Tag = 'scale'; $u.OverScale.Slider.Add_ValueChanged({ Set-OverField $this.Tag $this.Value })
    $u.OverAlpha = Add-SliderRow $p (Tx 'Opacity') 402 116 336 20 100 $pct 90 60
    $u.OverAlpha.Slider.Tag = 'alpha'; $u.OverAlpha.Slider.Add_ValueChanged({ Set-OverField $this.Tag $this.Value })
    $u.OverLookNote = Add-Text $p '' 538 14 200 18 9 'Muted'; $u.OverLookNote.TextAlign = 'TopRight'
    # press effect: one live key per effect, all pressed together in this overlay's colours (click one to use it)
    [void](Add-Caption $p (Tx 'Press effect') 402 156 200)
    $u.OverAnim = New-Object PressFxPicker; $u.OverAnim.SetBounds(400, 176, 340, 76)
    $p.Controls.Add($u.OverAnim)
    $u.OverAnim.Add_SelectedChanged({ if ($script:UI.OverAnim.SelectedIndex -ge 0) { Set-OverField 'anim' $script:UI.OverAnim.SelectedIndex } })

    # --- Customise: key picker | keyboard layout + quick picks (keyboard, WASD) or parts (mouse, controller)
    $p = $u.OverPanels[1]
    $u.OverPickCap = Add-Caption $p '' 22 14 440
    $u.OverPicker = New-Object InputPreview; $u.OverPicker.SetBounds(22, 38, 440, 172); $u.OverPicker.Pad = 14; $p.Controls.Add($u.OverPicker)
    $u.OverPicker.PickMode = $true
    $u.OverPicker.Add_Picked({ Switch-OverPicked ([string]$this.PickedId) })
    $u.OverKeep = Add-Switch $p (Tx 'Keep the gaps of hidden keys') 17 218 440
    $u.OverKeep.Tag = 'keep'
    $u.OverKeep.Add_CheckedChanged({ Set-OverField $this.Tag ([bool]$this.Checked) })
    $u.OverOptCap = Add-Caption $p '' 486 14 252
    $u.OverOpt = New-Object Segmented; $u.OverOpt.SetBounds(486, 38, 252, 34); $u.OverOpt.Font = [Th]::H(8.5); $p.Controls.Add($u.OverOpt)
    $u.OverOpt.Add_SelectedChanged({ Set-OverOption $script:UI.OverOpt.SelectedIndex })
    $u.OverOptNote = Add-Text $p (Tx 'Same for the Keyboard and WASD overlays.') 487 76 252 18 8.5 'Muted'
    $u.OverPresetCap = Add-Caption $p (Tx 'Quick picks') 486 104 252
    $u.OverPresetBtns = @{}
    foreach ($n in $script:OverKeyPresets.Keys) {
        $btn = Add-Btn $p $n 486 128 100 30 -NoSnap
        $btn.Font = [Th]::F(8.5, [Drawing.FontStyle]::Regular); $btn.KeepPad = $true; $btn.Tag = $n
        $btn.Add_Click({ Set-OverPresetByName ([string]$this.Tag) })
        $u.OverPresetBtns[$n] = $btn
    }
    # controller look: ready-made line-art styles as ONE row of chips, in the Basics tab where the other overlays have their Look list
    $u.OverArtBtns = @()
    $ax = 402
    for ($ai = 0; $ai -lt $script:OverArtLabels.Count; $ai++) {
        $ab = Add-Btn $u.OverPanels[0] (Tx $script:OverArtLabels[$ai]) 402 38 60 30 -NoSnap
        $ab.Font = [Th]::F(9, [Drawing.FontStyle]::Regular); $ab.KeepPad = $true; $ab.Tag = $ai
        $aw = [Windows.Forms.TextRenderer]::MeasureText($ab.Text, $ab.Font).Width + 24
        $ab.SetBounds($ax - 6, 32, $aw + 12, 43); $ax += $aw + 6
        $ab.Add_Click({ Set-OverArtPresetUi ([int]$this.Tag) })
        $ab.Visible = $false
        $u.OverArtBtns += $ab
    }
    # controller paddles: pick one, then press the key / pad button it sends
    $u.OverPadSel = New-Object Segmented; $u.OverPadSel.SetBounds(22, 200, 176, 32); $u.OverPadSel.Font = [Th]::H(8.5)
    foreach ($n in $script:OverPaddles) { [void]$u.OverPadSel.Items.Add($n) }
    $u.OverPadSel.SetSelectedSilently(0); $p.Controls.Add($u.OverPadSel)
    $u.OverPadSel.Add_SelectedChanged({ Stop-OverCapture; Sync-OverBindUi })
    $u.OverBindBtn = Add-Btn $p (Tx 'Bind') 200 194 96 44 -NoSnap
    $u.OverBindBtn.Font = [Th]::F(8.5, [Drawing.FontStyle]::Regular); $u.OverBindBtn.KeepPad = $true
    $u.OverBindBtn.Add_Click({ if ($script:OverCapture) { Stop-OverCapture; Sync-OverBindUi } else { Start-OverCapture } })
    $u.OverBindTxt = Add-Text $p '' 300 200 162 32 8.5 'Text'; $u.OverBindTxt.TextAlign = 'MiddleLeft'
    $u.OverBindNote = Add-Text $p (Tx 'XInput cannot see paddles: bind each to its mapped button or key.') 23 234 440 20 9.5 'Muted'
    # custom overlay: add keys by pressing them, remove them in the preview, rename / delete
    $u.OverAddKey = Add-Btn $p (Tx 'Add key') 480 98 133 51 -NoSnap; $u.OverAddKey.KeepPad = $true   # one primary here: 'Edit layout'
    $u.OverAddKey.Add_Click({ if ($script:OverCapture) { Stop-OverCapture; Sync-OverCustomUi } else { Start-OverKeyCapture } })
    $u.OverAddTxt = Add-Text $p '' 614 104 126 38 8.5 'Muted'; $u.OverAddTxt.TextAlign = 'MiddleLeft'
    $u.OverCustNote = Add-Text $p '' 487 148 252 34 8.5 'Muted'
    $u.OverEditLayout = Add-PrimaryBtn $p (Tx 'Edit layout') 486 144 124 38
    $u.OverEditLayout.Add_Click({ Show-OverlayEditor (Get-OverKind) })
    $u.OverCopyPc = Add-Btn $p (Tx 'From Fortnite') 618 144 120 38 -NoSnap
    $u.OverCopyPc.Font = [Th]::F(8.5, [Drawing.FontStyle]::Regular); $u.OverCopyPc.KeepPad = $true
    $u.OverCopyPc.Add_Click({ Invoke-OverCopyPcKeys })
    if (-not $script:FortnitePart) { $u.OverCopyPc.Visible = $false; $u.OverCopyPc = $null }   # reads Fortnite's keys: its plugin only
    $u.OverCopyCode = Add-Btn $p (Tx 'Copy share code') 486 236 252 34 -NoSnap
    $u.OverCopyCode.Font = [Th]::F(8.5, [Drawing.FontStyle]::Regular); $u.OverCopyCode.KeepPad = $true
    $u.OverCopyCode.Add_Click({ Copy-OverlayShareCode })
    $u.OverCopyPad = Add-Btn $p (Tx 'Copy controller buttons from Fortnite') 22 166 440 30 -NoSnap
    $u.OverCopyPad.Font = [Th]::F(8.5, [Drawing.FontStyle]::Regular); $u.OverCopyPad.KeepPad = $true
    $u.OverCopyPad.Add_Click({ Invoke-OverCopyPadButtons })
    if (-not $script:FortnitePart) { $u.OverCopyPad.Visible = $false; $u.OverCopyPad = $null }
    $u.OverRename = Add-Btn $p (Tx 'Rename') 486 194 120 34
    $u.OverRename.Add_Click({ Rename-OverCustom (Get-OverKind) })
    $u.OverDelete = Add-Btn $p (Tx 'Delete') 614 194 124 34
    $u.OverDelete.Add_Click({ Remove-OverCustom (Get-OverKind) })
    $u.OverPartsCap = Add-Caption $p (Tx 'Show') 486 14 252
    $u.OverPartSw = @()
    for ($i = 0; $i -lt 6; $i++) {
        $sw = Add-Switch $p '' 481 (38 + $i * 30) 257
        $sw.Add_CheckedChanged({ if (-not $script:Loading -and $this.Tag) { Set-OverGroupShown @($this.Tag) ([bool]$this.Checked) } })
        $u.OverPartSw += $sw
    }

    # --- Colours: one row per part (white, black, rainbow, colours, your own, effects) + background opacity, live preview
    $p = $u.OverPanels[2]
    $u.OverSw = @{}
    for ($i = 0; $i -lt $script:OverColourRows.Count; $i++) {
        $row = $script:OverColourRows[$i]; $y = 14 + $i * 42
        $l = Add-Text $p (Tx $row.n) 22 $y 140 32 9.5 'Text'; $l.TextAlign = 'MiddleLeft'
        $s = New-Object FcSwatches; $s.SetBounds(150, $y, 330, 32); $s.Tag = $row.f; $p.Controls.Add($s)
        $s.Add_ValueChanged({ Set-OverColour ([string]$this.Tag) $this.Value })
        $u.OverSw[$row.f] = $s
    }
    $u.OverFillA = Add-SliderRow $p (Tx 'Background opacity') 22 182 448 0 100 { param($v) if ($v -eq 0) { 'None' } else { "$v%" } } 148 60
    $u.OverFillA.Slider.Tag = 'fillA'; $u.OverFillA.Slider.Add_ValueChanged({ Set-OverField $this.Tag $this.Value })
    $u.OverColReset = Add-Btn $p (Tx 'Reset colours') 22 232 150 36; $u.OverColReset.Add_Click({ Reset-OverColours })
    $u.OverColPreview = New-Object InputPreview; $u.OverColPreview.SetBounds(498, 14, 240, 210); $u.OverColPreview.Pad = 16; $u.OverColPreview.MaxScale = 1.4
    $p.Controls.Add($u.OverColPreview)
    Show-OverTab
}

# ---------- Stream / capture (streamer mode, src\app\Streamer.ps1 + src\ui\CaptureGuard.cs) ----------
# The two stream switches are gone from this page (they sit in Settings > Streaming, REORG-PLAN 7 / WP6, which calls
# Set-OverStream below). Sync-OverStreamUi stays a no-op while $u.OverStream does not exist.
# Hide = streamer mode on with input overlays and crosshair hidden too; "Show overlays on stream" brings those back.
function Set-OverStream($Hide, $ShowOverlays) {
    $s = $script:Store.settings
    if ($null -ne $Hide) { $s.streamerMode = [bool]$Hide; if ($Hide) { $s.streamOverlays = $false } }
    if ($null -ne $ShowOverlays) { $s.streamOverlays = [bool]$ShowOverlays }
    Save-Store
    Update-CaptureGuard
    Sync-OverStreamUi
}
function Sync-OverStreamUi {
    $u = $script:UI
    if (-not $u.OverStream) { return }
    $s = $script:Store.settings
    $was = $script:Loading; $script:Loading = $true
    try {
        $u.OverStream.Checked = [bool]$s.streamerMode
        $u.OverStreamOv.Checked = [bool]$s.streamerMode -and [bool]$s.streamOverlays
        $u.OverStreamOv.Enabled = [bool]$s.streamerMode
        $u.OverStream.Invalidate(); $u.OverStreamOv.Invalidate()
    } finally { $script:Loading = $was }
}

function Show-OverTab {
    $u = $script:UI
    if (-not $u.OverPanels) { return }
    for ($i = 0; $i -lt 3; $i++) {
        $u.OverPanels[$i].Visible = ($i -eq $script:OverTab)
    }
}

function Select-OverKind([string]$Kind) {
    if (Test-OverCustomId $Kind) {
        if (-not (Get-OverItem $Kind) -or $script:OverCustom -eq $Kind) { return }
        Stop-OverCapture; $script:OverCustom = $Kind
        Sync-OverlaysUi; return
    }
    $i = [Array]::IndexOf($script:OverKinds, $Kind)
    if ($i -lt 0 -or ($i -eq $script:OverSel -and -not $script:OverCustom)) { return }
    Stop-OverCapture; $script:OverSel = $i; $script:OverCustom = $null
    Sync-OverlaysUi
}

# ---------- Custom overlays: new, rename, delete, keys ----------
function Save-OverCustomList($List) { $script:Store.settings.customOverlays = @($List); Save-Store }
function New-OverCustom([string]$Template = '') {
    if (@(Get-OverCustomIds).Count -ge $script:CustomOverMax) { Show-Toast (Tx 'You have {0} custom overlays already. Delete one first.' $script:CustomOverMax) 2; return $null }
    # on screen the player picks a starting layout (free layout, see OverlayEditorPage.ps1); headless / tests keep the W A S D Space start
    if (-not $Template -and -not $script:Headless -and (Get-Command Show-OverTemplateChooser -ErrorAction SilentlyContinue)) { $Template = Show-OverTemplateChooser; if (-not $Template) { return $null } }
    $l = if ($Template) { Add-CustomOverlayTemplate (Get-OverCustomList) $Template (Get-OverLayout) } else { Add-CustomOverlay (Get-OverCustomList) '' (Get-OverLayout) }
    if ($null -eq $l) { Show-Toast (Tx 'You have {0} custom overlays already. Delete one first.' $script:CustomOverMax) 2; return $null }
    $l = @($l); Save-OverCustomList $l
    $new = $l[$l.Count - 1]
    $script:OverCustom = $new.id; $script:OverTab = 1
    if ((Get-Command Test-FullProduct -ErrorAction SilentlyContinue) -and (Test-FullProduct)) { $script:Cur.mOver = $true; Save-Working }
    Show-OverTilePageOf $new.id
    Sync-OverlaysUi
    if ($Template -eq 'Empty' -and -not $script:Headless -and (Get-Command Show-OverlayEditor -ErrorAction SilentlyContinue)) { Show-OverlayEditor $new.id }
    return $new.id
}
function Rename-OverCustom([string]$Id, $Name = $null) {
    $it = Get-OverItem $Id
    if (-not $it -or -not (Test-OverCustomId $Id)) { return }
    if ($null -eq $Name) { $Name = [Dlg]::Prompt($script:Form, (Tx 'Rename overlay'), (Tx 'Name'), [string]$it.name) }
    if (-not $Name) { return }
    $it.name = ConvertTo-CustomOverlayName ([string]$Name) ([string]$it.name)
    Save-Store
    Sync-OverlaysUi
}
function Remove-OverCustom([string]$Id, [switch]$Force) {
    $it = Get-OverItem $Id
    if (-not $it -or -not (Test-OverCustomId $Id)) { return }
    if (-not $Force -and -not [Dlg2]::Confirm($script:Form, (Tx 'Delete this overlay?'), (Tx '"{0}" and its keys will be removed.' $it.name), (Tx 'Delete'), $true)) { return }
    Stop-OverCapture
    if ($script:UI.OverTiles -and $script:UI.OverTiles[$Id]) { [Fx]::Delete($script:UI.OverTiles[$Id].Tile) }
    Save-OverCustomList @(Remove-CustomOverlay (Get-OverCustomList) $Id)
    $hk = "ovC$($Id.Substring(1))"
    if ((Get-Command Set-HotkeyBinding -ErrorAction SilentlyContinue) -and (Get-HotkeyBinding $hk)) { Set-HotkeyBinding $hk ''; if (Get-Command Update-ModuleHotkeys -ErrorAction SilentlyContinue) { [void](Update-ModuleHotkeys) } }
    if ($script:OverCustom -eq $Id) { $script:OverCustom = $null }
    Sync-OverlaysUi
}
function Add-OverCustomKey([int]$Code) {
    $id = Get-OverKind; $it = Get-OverItem $id
    if (-not (Test-OverCustomId $id) -or -not $it) { return $false }
    $ok = if (Test-CustomFree $it) { Add-CustomFreeKey $it $Code } else { Add-CustomOverlayKey $it $Code }
    if ($ok) { Save-Store; Update-OverAfterEdit }
    Sync-OverCustomUi
    return $ok
}
# "Copy PC keys from Fortnite": the custom overlay gets the keys the player really uses in Fortnite (read-only read of
# ClientSettings.Sav), laid out in the order of the keyboard overlay. Replaces the current keys (at most 24).
function Invoke-OverCopyPcKeys {
    $id = Get-OverKind; $it = Get-OverItem $id
    if (-not (Test-OverCustomId $id) -or -not $it) { return }
    $r = Read-FortniteKeyBindings
    if (-not $r.Ok) { Show-Toast $r.Message 2; return }
    if (Test-CustomFree $it) {   # free layout: the keys land on the Fortnite key grid
        $res = Get-OverFortniteCells $r
        if (-not $res.Count) { Show-Toast (Tx 'No usable keys found in the Fortnite settings.') 2; return }
        Set-CustomFree $it $res.Cells
        Save-Store; Update-OverAfterEdit; Sync-OverKeysUi
        Show-Toast (Tx '{0} PC keys copied from Fortnite.' $res.Count) 1; return
    }
    $vks = @(Get-FortniteOverlayKeys $r | ForEach-Object { [int]$_.Vk })
    $keys = ConvertTo-CustomKeys $vks
    if (-not $keys.Count) { Show-Toast (Tx 'No usable keys found in the Fortnite settings.') 2; return }
    $it.keys = [int[]]$keys; $it.arr = 0
    Save-Store; Update-OverAfterEdit; Sync-OverKeysUi
    Show-Toast (Tx '{0} PC keys copied from Fortnite.' $keys.Count) 1
}
# "Copy controller buttons from Fortnite": stores the button mapping (Fortnite's own, read-only) and sets the pad overlay
# style (Xbox or PlayStation look) from the chosen pad type. The overlay draws the pad; the map is the legend.
function Invoke-OverCopyPadButtons {
    $r = Copy-FortnitePadButtons
    if (-not $r.Ok) { Show-Toast $r.Message 2; return }
    if ((Get-OverKind) -eq 'pad' -and $script:Cur.over) { Set-OverField 'opt' (Get-PadOverlayOpt $r.Map.layout); Sync-OverKeysUi }
    Show-Toast (Tx 'Controller buttons copied ({0} buttons, {1} names).' @($r.Lines).Count $script:PadLayoutNames[[Math]::Max(0, [array]::IndexOf($script:PadLayoutIds, $r.Map.layout))]) 1
}
function Remove-OverCustomKey([int]$Code) {
    $id = Get-OverKind; $it = Get-OverItem $id
    if (-not (Test-OverCustomId $id) -or -not $it) { return }
    Remove-CustomOverlayKey $it $Code
    Save-Store; Update-OverAfterEdit; Sync-OverCustomUi
}
function Remove-OverFreeCell([int]$Index) {
    $id = Get-OverKind; $it = Get-OverItem $id
    if (-not (Test-OverCustomId $id) -or -not $it) { return }
    Remove-CustomFreeCell $it $Index
    Save-Store; Update-OverAfterEdit; Sync-OverCustomUi
}
# "Add key": a 40 ms poll runs only while waiting (never headless, stops by itself after 8 s). It reads which key is
# down right now (GetAsyncKeyState), keeps only that one code, and stops: nothing is logged, no text is kept.
function Start-OverKeyCapture {
    if (-not (Test-OverCustomId (Get-OverKind))) { return }
    $script:OverCapture = 'key'; $script:OverCapArmed = $false; $script:OverCapUntil = (Get-Date).AddSeconds(8)
    if (-not $script:OverCapTimer) {
        $script:OverCapTimer = New-Object Windows.Forms.Timer; $script:OverCapTimer.Interval = 40
        $script:OverCapTimer.Add_Tick({ Step-OverCapture })
    }
    if (-not $script:Headless) { $script:OverCapTimer.Start() }
    Sync-OverCustomUi
}
function Step-OverKeyCapture([int]$Held = [int]::MinValue) {
    if ($script:OverCapture -ne 'key') { return }
    if ($Held -eq [int]::MinValue) { $Held = [InputCapture]::HeldKey() }
    if ((Get-Date) -gt $script:OverCapUntil -or $Held -eq 0x1B) { Stop-OverCapture; Sync-OverCustomUi; return }   # Esc cancels
    if (-not $script:OverCapArmed) { if ($Held -eq 0) { $script:OverCapArmed = $true }; return }   # wait for the click on "Add key" to end
    if ($Held -eq 0) { return }
    Stop-OverCapture
    if (-not (Add-OverCustomKey $Held)) { Sync-OverCustomUi }
}
function Sync-OverCustomUi {
    $u = $script:UI
    if (-not $u.OverAddKey) { return }
    $k = Get-OverKind; $cust = Test-OverCustomId $k
    foreach ($c in $u.OverAddKey, $u.OverAddTxt, $u.OverCopyPc, $u.OverRename, $u.OverDelete, $u.OverEditLayout, $u.OverCopyCode) { if ($c) { $c.Visible = $cust } }
    $u.OverCustNote.Visible = $false
    if (-not $cust) { if ($script:OverCapture -eq 'key') { Stop-OverCapture }; return }
    $it = Get-OverItem $k
    $free = Test-CustomFree $it
    $cap = if ($free) { $script:FreeCellMax } else { $script:CustomKeyMax }
    $n = if ($free) { @($it.free).Count } else { @($it.keys).Count }
    if ($script:OverCapture -eq 'key') {
        $u.OverAddKey.Text = (Tx 'Cancel'); $u.OverAddKey.Primary = $false
        $u.OverAddTxt.Text = (Tx 'Press a key or mouse button (Esc cancels)'); $u.OverAddTxt.ForeColor = [Th]::Text
    } else {
        $u.OverAddKey.Text = (Tx 'Add key'); $u.OverAddKey.Enabled = ($n -lt $cap)
        $u.OverAddTxt.Text = if ($n -ge $cap) { Tx 'Full ({0} keys)' $cap } else { Tx '{0} of {1} keys' $n $cap }; $u.OverAddTxt.ForeColor = [Th]::Muted
    }
    $u.OverAddKey.Invalidate()
}
# Hotkey of one overlay: shows it if hidden, hides it if shown.
function Switch-OverlayKind([string]$Kind) {
    $it = Get-OverItem $Kind
    if (-not $it) { return $false }
    $on = ((Get-OverStateOf $Kind) -ne 'Shown')
    if ($on -and (Test-Path Function:\Deny-IfBlocked) -and (Deny-IfBlocked 'inputOverlay')) { return $false }
    $it.on = $on
    if ($on) { $script:OverHidden = $false }
    Save-Working
    if ($script:UI.OverTiles) { Sync-OverlaysUi } else { Update-OverlayWindows }
    return $on
}

# A tile switch: shows / hides that overlay and selects it.
function Set-OverOn([string]$Kind, [bool]$On) {
    if (-not $script:Cur.over) { return }
    $it = Get-OverItem $Kind
    if ($On -and (Test-Path Function:\Deny-IfBlocked) -and (Deny-IfBlocked 'inputOverlay')) { Sync-OverlaysUi; return }
    $it.on = $On
    if ($On -and $script:OverHidden) { $script:OverHidden = $false }
    if ($On -and (Get-Command Test-FullProduct -ErrorAction SilentlyContinue) -and (Test-FullProduct)) { $script:Cur.mOver = $true }
    Save-Working
    if (Test-OverCustomId $Kind) { $script:OverCustom = $Kind } else { $script:OverSel = [Math]::Max(0, [Array]::IndexOf($script:OverKinds, $Kind)); $script:OverCustom = $null }
    Sync-OverlaysUi
}

# Any change of the selected overlay: save, refresh what shows it.
function Set-OverField([string]$Name, $Value) {
    if ($script:Loading -or -not $script:Cur.over) { return }
    $it = Get-OverItem
    $it.$Name = $Value
    Save-Working
    if ($Name -eq 'hide' -or $Name -eq 'keep') { Sync-OverKeysUi }
    Update-OverAfterEdit
}
function Update-OverAfterEdit {
    $u = $script:UI; $k = Get-OverKind
    if ($u.OverTiles) { $t = $u.OverTiles[$k]; Set-OverRenderer $t.Preview.R $k; $t.Preview.Invalidate() }
    if ($u.OverPicker) { Set-OverRenderer $u.OverPicker.R $k; $u.OverPicker.Invalidate() }
    if ($u.OverColPreview) { Set-OverRenderer $u.OverColPreview.R $k; $u.OverColPreview.Invalidate() }
    if ($u.OverAnim -and $u.OverColPreview) { $u.OverAnim.CopyLook($u.OverColPreview.R) }
    Sync-OverLookUi
    Update-OverlayWindows
}

# Colours tab: a pressed-key colour also picks readable letters; a background colour on a see-through key makes it solid.
function Set-OverColour([string]$Field, [string]$Value) {
    if ($script:Loading -or -not $script:Cur.over) { return }
    $it = Get-OverItem
    $it.$Field = $Value
    if ($Field -eq 'fillOn') { $it.labelOn = Get-OverContrastLabel $Value }
    if ($Field -eq 'fill' -and [int]$it.fillA -eq 0) { $it.fillA = 100 }
    Save-Working
    Sync-OverColoursUi
    Update-OverAfterEdit
}

# Picker: a click on a key / part of the preview shows or hides it.
function Switch-OverPicked([string]$Id) {
    if (-not $Id -or -not $script:Cur.over) { return }
    if ($Id -match '\AK(\d+)\z' -and (Test-OverCustomId (Get-OverKind))) { Remove-OverCustomKey ([int]$Matches[1]); return }   # custom: a click removes the key
    if ($Id -match '\AF(\d+)\z' -and (Test-OverCustomId (Get-OverKind))) { Remove-OverFreeCell ([int]$Matches[1]); return }   # free layout: same, by position
    $k = Get-OverKind; $it = Get-OverItem $k
    $tmp = [pscustomobject]@{ hide = $it.hide }
    Switch-OverId $tmp $k $Id
    Set-OverField 'hide' $tmp.hide
}
function Set-OverArtPresetUi([int]$Index) {
    if ($script:Loading -or -not $script:Cur.over) { return }
    $it = Get-OverItem 'pad'
    if (Set-OverArtPreset $it $Index) { Save-Working; Sync-OverColoursUi; Sync-OverKeysUi; Update-OverAfterEdit }
}
function Set-OverPresetByName([string]$Name) {
    $k = Get-OverKind; $it = Get-OverItem $k
    $tmp = [pscustomobject]@{ hide = $it.hide }
    if (Set-OverKeyPreset $tmp $k $Name) { Set-OverField 'hide' $tmp.hide }
}
function Set-OverGroupShown([string[]]$Ids, [bool]$Shown) {
    $k = Get-OverKind; $it = Get-OverItem $k
    $tmp = [pscustomobject]@{ hide = $it.hide }
    Set-OverIdsShown $tmp $k $Ids $Shown
    Set-OverField 'hide' $tmp.hide
}

# Layout segment: QWERTY / AZERTY / QWERTZ (keyboard, WASD) or Xbox / PlayStation (controller).
function Set-OverOption([int]$Index) {
    if ($script:Loading -or $Index -lt 0) { return }
    if ((Get-OverKind) -eq 'pad') { Set-OverField 'opt' @(0, 1, 3)[[Math]::Min($Index, 2)]; Sync-OverKeysUi; return }   # Xbox, PS, Generic (stored 0, 1, 3: no Switch Pro)
    if (Test-OverCustomId (Get-OverKind)) { Set-OverField 'arr' $Index; return }
    $script:Cur.over.layout = $script:OverLayouts[[Math]::Min($Index, $script:OverLayouts.Count - 1)]
    Save-Working
    Sync-OverlaysUi   # names (WASD / ZQSD), previews of both keyboard overlays, quick picks
}

function Set-OverLookByIndex([int]$Index) {
    if ($script:Loading -or $Index -lt 0) { return }
    if (Set-OverLook (Get-OverItem) $Index) { Save-Working; Sync-OverColoursUi; Update-OverAfterEdit }
}

# Colours tab > "Reset colours": the first look again (White; Neon for the controller). Position, size and keys stay.
function Reset-OverColours {
    if ((Get-OverKind) -eq 'pad') { Set-OverArtPresetUi 0 } else { Set-OverLookByIndex 0 }
    Show-Toast (Tx 'Colours back to default') 1
}

function Reset-OverPosition {
    $k = Get-OverKind; $it = Get-OverItem $k; $d = if (Test-OverCustomId $k) { $script:OverDefaults.custom } else { $script:OverDefaults[$k] }
    $it.x = $d.x; $it.y = $d.y
    Save-Working
    Sync-OverPlace
    Update-OverlayWindows
}

# ---------- Sync (profile -> page) ----------
function Sync-OverTileStates {
    $u = $script:UI
    if (-not $u.OverTiles -or -not $script:Cur -or -not $script:Cur.over) { return }
    $only = [bool]$script:Store.settings.overOnlyTryhard
    foreach ($k in (Get-OverAllKinds)) {
        $t = $u.OverTiles[$k]; if (-not $t) { continue }
        $s = Get-OverStateOf $k
        $t.State.Text = switch ($s) { 'Shown' { '' } 'Waiting' { Tx 'Waiting' } default { if ((Get-OverItem $k).on) { Tx 'Hidden' } else { '' } } }   # the switch says on / off: only the exceptions are written
        $t.State.ForeColor = [Th]::Muted
        $dim = if ($s -eq 'Off') { 0.75 } elseif ($s -eq 'Waiting') { 0.3 } else { 0 }
        if ($t.Preview.Dim -ne $dim) { $t.Preview.Dim = $dim; $t.Preview.Invalidate() }
    }
    if ($u.OverSub) {
        $u.OverSub.Text = ''
    }
}

function Sync-OverFadeUi {
    $u = $script:UI
    if (-not $u.OverFade -or -not $script:Cur.over) { return }
    $it = Get-OverItem
    $was = $script:Loading; $script:Loading = $true
    try {
        $fi = [Array]::IndexOf($script:OverFadeDelays, [int]$it.fade)
        if ($fi -lt 0) { $fi = 0; for ($i = 1; $i -lt $script:OverFadeDelays.Count; $i++) { if ([int]$it.fade -ge $script:OverFadeDelays[$i]) { $fi = $i } } }
        $u.OverFade.SetSelectedSilently($fi)
        $u.OverFadeTo.SetSelectedSilently($(if ([int]$it.fadeTo -gt 0) { 1 } else { 0 }))
        $u.OverFadeTo.Enabled = ([int]$it.fade -gt 0); $u.OverFadeTo.Visible = ([int]$it.fade -gt 0); $u.OverFadeTo.Invalidate()   # no greyed-out choice while Off
        $u.OverFadeNote.Text = ''
    } finally { $script:Loading = $was }
}
function Sync-OverPlace {
    $u = $script:UI
    if (-not $u.OverPlace -or -not $script:Cur.over) { return }
    $it = Get-OverItem
    $u.OverPlace.Text = Tx 'Now: {0}' ((Get-OverPlaceName ([int]$it.x) ([int]$it.y)).ToLower())
}
function Sync-OverMoveUi {
    $u = $script:UI
    if (-not $u.OverMoveBtn) { return }
    $b = $u.OverMoveBtn
    $b.Text = if ($script:OverEdit) { (Tx 'Done') } else { (Tx 'Move on screen') }
    $b.Invalidate()
    $u.OverMoveHelp.Text = if ($script:OverEdit) { (Tx 'Drag it, then click Done.') } else { (Tx 'Drag it on your screen.') }
}
function Sync-OverLookUi {
    $u = $script:UI
    if (-not $u.OverLook -or -not $script:Cur.over) { return }
    $was = $script:Loading; $script:Loading = $true
    try {
        $li = Get-OverLookIndex (Get-OverItem)
        $u.OverLook.SetSelectedSilently($li)
        $u.OverLookNote.Text = if ($li -lt 0 -and (Get-OverKind) -ne 'pad') { (Tx 'Own colours (Colours tab)') } else { '' }
    } finally { $script:Loading = $was }
}
function Sync-OverColoursUi {
    $u = $script:UI
    if (-not $u.OverSw -or -not $script:Cur.over) { return }
    $it = Get-OverItem
    $was = $script:Loading; $script:Loading = $true
    try {
        foreach ($f in @($u.OverSw.Keys)) { $u.OverSw[$f].Value = [string]$it.$f }
        Set-SliderRow $u.OverFillA ([int]$it.fillA)
    } finally { $script:Loading = $was }
}

# Customise tab: picker caption and size, layout segment, quick picks (keyboard / WASD) or part switches (mouse / controller).
function Sync-OverKeysUi {
    $u = $script:UI
    if (-not $u.OverPresetBtns -or -not $script:Cur -or -not $script:Cur.over) { return }
    $k = Get-OverKind; $it = Get-OverItem $k; $lay = Get-OverLayout
    $keys = ($k -eq 'kb' -or $k -eq 'wasd')
    $was = $script:Loading; $script:Loading = $true
    try {
        $cust = Test-OverCustomId $k
        $u.OverPickCap.Text = if ($cust) { (Tx 'Your keys (click one to remove it)') } elseif ($keys) { (Tx 'Click a key to show or hide it') } else { (Tx 'Click a part to show or hide it') }
        $u.OverPicker.Height = if ($keys -or $cust) { 172 } elseif ($k -eq 'pad') { 124 } else { 204 }
        foreach ($c in $u.OverPadSel, $u.OverBindBtn, $u.OverBindTxt, $u.OverBindNote, $u.OverCopyPad) { if ($c) { $c.Visible = ($k -eq 'pad') } }
        $u.OverLook.Visible = ($k -ne 'pad')   # the controller has its own look row (line-art chips)
        if ($u.OverArtBtns) {
            $ai = if ($k -eq 'pad') { Get-OverArtPresetIndex $it } else { -1 }
            foreach ($ab in $u.OverArtBtns) { $ab.Visible = ($k -eq 'pad'); $ab.Primary = ([int]$ab.Tag -eq $ai); $ab.Invalidate() }
        }
        $u.OverKeep.Visible = $keys -and ([bool]$it.keep -or @(Get-OverHidden $it).Count -gt 0)   # only once a key is hidden
        $u.OverKeep.Checked = [bool]$it.keep; $u.OverKeep.Invalidate()
        # layout segment
        $u.OverOpt.Items.Clear()
        if ($k -eq 'pad') {
            $u.OverOptCap.Text = (Tx 'Buttons')
            foreach ($ln in 'Xbox', 'PS', (Tx 'Generic')) { [void]$u.OverOpt.Items.Add($ln) }   # i18n-ok
            $u.OverOpt.SetSelectedSilently($(if ([int]$it.opt -ge 2) { 2 } else { [int]$it.opt }))
        } elseif ($cust) {
            $u.OverOptCap.Text = (Tx 'Arrange')
            foreach ($n in $script:CustomArrNames) { [void]$u.OverOpt.Items.Add((Tx $n)) }
            $u.OverOpt.SetSelectedSilently([int]$it.arr)
        } elseif ($keys) {
            $u.OverOptCap.Text = (Tx 'Keyboard layout')
            foreach ($l in $script:OverLayouts) { [void]$u.OverOpt.Items.Add($l.ToUpper()) }
            $u.OverOpt.SetSelectedSilently((Get-OverLayoutIndex $script:Cur.over))
        }
        $u.OverOptCap.Visible = ($k -ne 'mouse'); $u.OverOpt.Visible = ($k -ne 'mouse'); $u.OverOpt.Invalidate()
        if ($cust -and (Test-CustomFree $it)) { $u.OverOptCap.Visible = $false; $u.OverOpt.Visible = $false }   # free layout: keys sit where the player put them
        $u.OverOptNote.Visible = $keys
        $u.OverOptNote.Text = if ($k -eq 'kb') { Tx 'Also changes the {0} overlay.' (Get-OverTitle 'wasd' $lay) } else { Tx 'Also changes the Keyboard overlay.' }
        # quick picks: flow layout, the active one in white
        $u.OverPresetCap.Visible = $keys
        $names = @(Get-OverPresetNames $k)
        $active = Get-OverKeyPresetName $it $k
        $x = 486; $y = 128
        foreach ($n in $script:OverKeyPresets.Keys) {
            $btn = $u.OverPresetBtns[$n]
            if (-not $keys -or $names -notcontains $n) { $btn.Visible = $false; continue }
            $btn.Text = Get-OverPresetLabel $n $lay
            $w = [Windows.Forms.TextRenderer]::MeasureText($btn.Text, $btn.Font).Width + 26
            if ($x + $w -gt 738) { $x = 486; $y += 38 }
            $btn.SetBounds($x - 6, $y - 6, $w + 13, 43); $btn.Primary = ($n -eq $active); $btn.Visible = $true; $btn.Invalidate()
            $x += $w + 8
        }
        # part switches
        $groups = $script:OverPartSwitches[$k]
        $gn = if ($groups) { @($groups.Keys) } else { @() }
        $u.OverPartsCap.Visible = ($gn.Count -gt 0)
        $top = if ($k -eq 'pad') { 80 } else { 14 }
        $step = if ($k -eq 'pad') { 25 } else { 30 }
        $u.OverPartsCap.Top = $top
        $hid = @(Get-OverHidden $it)
        for ($i = 0; $i -lt $u.OverPartSw.Count; $i++) {
            $sw = $u.OverPartSw[$i]
            if ($i -lt $gn.Count) {
                $ids = @($groups[$gn[$i]])
                $sw.Text = (Tx $gn[$i]); $sw.Tag = $ids; $sw.Top = $top + 24 + $i * $step
                $sw.Checked = (@($ids | Where-Object { $hid -contains $_ }).Count -eq 0)
                $sw.Visible = $true; $sw.Invalidate()
            } else { $sw.Visible = $false; $sw.Tag = $null }
        }
    } finally { $script:Loading = $was }
    Sync-OverBindUi
    Sync-OverCustomUi
}

# ---------- Controller paddles: bind P1..P4 to the key / pad button they send ----------
$script:OverCapture = $null; $script:OverCapTimer = $null; $script:OverCapArmed = $false; $script:OverCapUntil = [DateTime]::MinValue
function Get-OverPaddleSel { $i = [int]$script:UI.OverPadSel.SelectedIndex; if ($i -lt 0) { $i = 0 }; $script:OverPaddles[$i] }
function Sync-OverBindUi {
    $u = $script:UI
    if (-not $u.OverBindBtn) { return }
    if ((Get-OverKind) -ne 'pad') { if ($script:OverCapture -and $script:OverCapture -ne 'key') { Stop-OverCapture }; return }
    $id = Get-OverPaddleSel
    if ($script:OverCapture) {
        $u.OverBindBtn.Text = (Tx 'Cancel'); $u.OverBindBtn.Primary = $false
        $u.OverBindTxt.Text = Tx 'Press the key or pad button for {0} (Esc cancels)' $id
    } else {
        $code = Get-OverBind (Get-OverItem 'pad') $id
        $u.OverBindBtn.Text = (Tx 'Bind {0}' $id); $u.OverBindBtn.Primary = ($code -le 0)
        $u.OverBindTxt.Text = if ($code -gt 0) { "$id = $([InputCapture]::Name($code))" } else { Tx '{0} is not bound' $id }   # i18n-ok
    }
    $u.OverBindBtn.Invalidate()
}
# A short timer runs only while waiting for the key (stops by itself after 8 s).
function Start-OverCapture {
    $script:OverCapture = Get-OverPaddleSel; $script:OverCapArmed = $false; $script:OverCapUntil = (Get-Date).AddSeconds(8)
    if (-not $script:OverCapTimer) {
        $script:OverCapTimer = New-Object Windows.Forms.Timer; $script:OverCapTimer.Interval = 40
        $script:OverCapTimer.Add_Tick({ Step-OverCapture })
    }
    if (-not $script:Headless) { $script:OverCapTimer.Start() }
    Sync-OverBindUi
}
function Stop-OverCapture { if ($script:OverCapTimer) { $script:OverCapTimer.Stop() }; $script:OverCapture = $null }
# One poll: wait until nothing is held (the click on the button), then take the first key / button pressed.
function Step-OverCapture([int]$Held = [int]::MinValue) {
    if ($script:OverCapture -eq 'key') { Step-OverKeyCapture $Held; return }   # custom overlay: Add key
    if (-not $script:OverCapture) { Stop-OverCapture; return }
    if ($Held -eq [int]::MinValue) { $Held = [InputCapture]::Held() }
    if ((Get-Date) -gt $script:OverCapUntil -or $Held -lt 0) { Stop-OverCapture; Sync-OverBindUi; return }
    if (-not $script:OverCapArmed) { if ($Held -eq 0) { $script:OverCapArmed = $true }; return }
    if ($Held -eq 0) { return }
    Set-OverPaddleBind $script:OverCapture $Held
}
function Set-OverPaddleBind([string]$Id, [int]$Code) {
    Stop-OverCapture
    $it = Get-OverItem 'pad'
    Set-OverBind $it $Id $Code
    if ($Code -gt 0) { Set-OverIdsShown $it 'pad' @($Id) $true }   # a paddle you just bound is shown
    Save-Working
    Update-OverAfterEdit; Sync-OverKeysUi
}

# Fills the page from the profile, then updates the overlays on screen.
function Sync-OverlaysUi {
    $u = $script:UI
    if (-not $u.OverTiles -or -not $script:Cur -or -not $script:Cur.over) { Update-OverlayWindows; return }
    $lay = Get-OverLayout
    $k = Get-OverKind; $it = Get-OverItem $k
    $was = $script:Loading; $script:Loading = $true
    try {
        if ($u.OverOn) { $u.OverOn.Checked = [bool]$script:Cur.mOver }
        if ($u.OverOnly) { $u.OverOnly.Checked = [bool]$script:Store.settings.overOnlyTryhard }
        if ($script:OverCustom -and -not (Get-OverItem $script:OverCustom)) { $script:OverCustom = $null; $k = Get-OverKind; $it = Get-OverItem $k }
        foreach ($kk in (Get-OverAllKinds)) {
            $t = $u.OverTiles[$kk]
            $t.Name.Text = Get-OverTitle $kk $lay
            $t.Switch.Checked = [bool](Get-OverItem $kk).on; $t.Switch.Invalidate()
            $t.Tile.Selected = ($kk -eq $k)
            Set-OverRenderer $t.Preview.R $kk; $t.Preview.Invalidate()
        }
        $u.OverName.Text = Get-OverTitle $k $lay
        $tabs = @((Tx 'Basics'), (Tx 'Customise'), (Tx 'Colours'))
        if ($u.OverTabs.Items[2] -ne $tabs[2]) { $u.OverTabs.Items.Clear(); foreach ($n in $tabs) { [void]$u.OverTabs.Items.Add($n) } }
        $u.OverTabs.SetSelectedSilently($script:OverTab); $u.OverTabs.Invalidate()
        $u.OverHk.Tag = if (Test-OverCustomId $k) { "ovC$($k.Substring(1))" } else { @{ kb = 'ovKb'; wasd = 'ovWasd'; mouse = 'ovMouse'; pad = 'ovPad' }[$k] }
        $u.OverHk.Value = Get-HotkeyBinding ([string]$u.OverHk.Tag)
        Set-SliderRow $u.OverScale $it.scale; Set-SliderRow $u.OverAlpha $it.alpha
        $u.OverAnim.SetSelectedSilently([int]$it.anim)
    } finally { $script:Loading = $was }
    Sync-OverFadeUi
    Sync-OverStreamUi
    Sync-OverPlace
    Sync-OverMoveUi
    Sync-OverLookUi
    Sync-OverColoursUi
    Sync-OverKeysUi
    Set-OverRenderer $u.OverPicker.R $k; $u.OverPicker.Invalidate()
    Set-OverRenderer $u.OverColPreview.R $k; $u.OverColPreview.Invalidate()
    $u.OverAnim.CopyLook($u.OverColPreview.R)
    Sync-OverTileLayout
    Show-OverTab
    Update-OverlayWindows
}

# Tile strip: built-in overlays, custom ones, then "New overlay" (while fewer than 6), six per page. The page that
# holds the selected tile is shown after a selection change; the arrows page through the rest.
function Get-OverTileKeys {
    $k = @($script:OverKinds)
    $k += @(Get-OverCustomIds)
    if (@(Get-OverCustomIds).Count -lt $script:CustomOverMax) { $k += 'new' }
    return $k
}
function Sync-OverTileLayout([switch]$KeepPage) {
    $u = $script:UI
    if (-not $u.OverTiles -or -not $u.OverNewTile) { return }
    $keys = @(Get-OverTileKeys); $per = 6
    $pages = [Math]::Max(1, [int][Math]::Ceiling($keys.Count / $per))
    $script:OverTilePage = [Math]::Max(0, [Math]::Min($pages - 1, $script:OverTilePage))
    $all = @($u.OverTiles.Values | ForEach-Object { $_.Tile }) + $u.OverNewTile
    $show = @{}
    for ($i = $script:OverTilePage * $per; $i -lt [Math]::Min($keys.Count, ($script:OverTilePage + 1) * $per); $i++) {
        $kk = $keys[$i]; $tile = if ($kk -eq 'new') { $u.OverNewTile } else { $u.OverTiles[$kk].Tile }
        $tile.SetBounds(40 + ($i % $per) * 128, 96, 118, 168); $show[$tile] = $true
    }
    foreach ($tile in $all) { $tile.Visible = $show.ContainsKey($tile) }
    $u.OverPrev.Visible = ($pages -gt 1); $u.OverNext.Visible = ($pages -gt 1)
    $u.OverPrev.Enabled = ($script:OverTilePage -gt 0); $u.OverNext.Enabled = ($script:OverTilePage -lt $pages - 1)
    $u.OverPrev.Invalidate(); $u.OverNext.Invalidate()
}
# Shows the page that holds this tile.
function Show-OverTilePageOf([string]$Key) {
    $i = [Array]::IndexOf(@(Get-OverTileKeys), $Key)
    if ($i -ge 0) { $script:OverTilePage = [int][Math]::Floor($i / 6) }
}

# -Shots: colour effects editor + every overlay type with gradient / cycle / both (checks the drawing, never shown on screen).
function Save-ColorFxShots([string]$Dir) {
    $e = New-Object ColorFxEditor; $e.Value = 'fx:gc:0:4:4:1E6BFF,FF8A00:00D9FF,FF3B5C'; $e.ClockOverride = 0.7
    $b = New-Object Drawing.Bitmap $e.Width, $e.Height
    $e.DrawToBitmap($b, (New-Object Drawing.Rectangle 0, 0, $e.Width, $e.Height)); $b.Save((Join-Path $Dir 'ColorFx-editor.png')); $b.Dispose(); $e.Dispose()
    $specs = [ordered]@{ gradient = 'fx:gf:0:4:4:1E6BFF,FF8A00:00D9FF,FF3B5C'; cycle = 'fx:c:0:4:4:1E6BFF,FF8A00:00D9FF,FF3B5C'; both = 'fx:gc:0:4:4:1E6BFF,FF8A00:00D9FF,FF3B5C' }
    $snap = New-Object InputSnapshot
    foreach ($k in 0..3) {
        foreach ($n in $specs.Keys) {
            $r = New-Object OverlayRenderer; $s = $specs[$n]
            $r.Configure($k, $false, 1, 100, 100, 6, 4, '#0A0A0C', $s, $s, $s, '#000000')
            $r.FillDemo($snap, 0.1)
            $b = $r.RenderBitmap($snap, [Drawing.Color]::FromArgb(40, 44, 52), 1.2)
            $b.Save((Join-Path $Dir "ColorFx-$($script:OverKinds[$k])-$n.png")); $b.Dispose()
        }
    }
    Save-InputOverlayShots $Dir
}

# Busy picture (colour blobs, stripes, text) to judge transparent overlays on.
function New-OverBackdrop([int]$W, [int]$H, [string]$Kind = 'busy') {
    $bmp = New-Object Drawing.Bitmap $W, $H
    $g = [Drawing.Graphics]::FromImage($bmp)
    if ($Kind -eq 'white') { $g.Clear([Drawing.Color]::White) }
    elseif ($Kind -eq 'black') { $g.Clear([Drawing.Color]::Black) }
    else {
        $rnd = New-Object Random 7
        $lg = New-Object Drawing.Drawing2D.LinearGradientBrush((New-Object Drawing.Rectangle 0, 0, $W, $H), [Drawing.Color]::FromArgb(40, 90, 160), [Drawing.Color]::FromArgb(200, 120, 40), 35)
        $g.FillRectangle($lg, 0, 0, $W, $H); $lg.Dispose()
        $g.SmoothingMode = 'AntiAlias'
        for ($i = 0; $i -lt 60; $i++) {
            $c = [Drawing.Color]::FromArgb(150, $rnd.Next(256), $rnd.Next(256), $rnd.Next(256))
            $br = New-Object Drawing.SolidBrush $c; $d = $rnd.Next(10, 90)
            $g.FillEllipse($br, $rnd.Next(-20, $W), $rnd.Next(-20, $H), $d, $d); $br.Dispose()
        }
        $pen = New-Object Drawing.Pen ([Drawing.Color]::FromArgb(90, 255, 255, 255)), 3
        for ($x = -$H; $x -lt $W; $x += 26) { $g.DrawLine($pen, $x, 0, $x + $H, $H) }
        $pen.Dispose()
        $f = New-Object Drawing.Font 'Segoe UI', 11
        for ($y = 4; $y -lt $H; $y += 22) { $g.DrawString('Victory Royale  12 kills  storm closing  ', $f, [Drawing.Brushes]::White, -10, $y) }   # i18n-ok
        $f.Dispose()
    }
    $g.Dispose()
    return $bmp
}

# -Shots: every overlay type with the default (transparent) look, pressed demo state, over a busy picture / white / black,
# a few key selections (compacted, AZERTY, QWERTZ) and the page on each tab.
function Save-InputOverlayShots([string]$Dir) {
    $snap = New-Object InputSnapshot
    $cases = @(
        @{ n = 'kb'; k = 'kb'; lay = 0; o = @{} },
        @{ n = 'wasd'; k = 'wasd'; lay = 0; o = @{} },
        @{ n = 'mouse'; k = 'mouse'; lay = 0; o = @{} },
        @{ n = 'pad'; k = 'pad'; lay = 0; o = @{} },
        @{ n = 'pad-ps'; k = 'pad'; lay = 0; o = @{ opt = 1 } },
        @{ n = 'wasd-azerty'; k = 'wasd'; lay = 1; o = @{} },
        @{ n = 'kb-wasd-arrows-azerty'; k = 'kb'; lay = 1; o = @{ hide = (@($script:OverIds.kb | Where-Object { $_ -notin @('W', 'A', 'S', 'D', 'LShift', 'LCtrl', 'Space', 'Up', 'Down', 'Left', 'Right', 'D1', 'D2', 'D3', 'D4') }) -join ',') } },   # i18n-ok
        @{ n = 'kb-qwertz-keep'; k = 'kb'; lay = 2; o = @{ keep = $true; hide = 'F1,F2,F3,F4,F5,F6,F7,F8,F9,F10,F11,F12,Esc,Ins,Home,PgUp,Del,End,PgDn' } },
        @{ n = 'wasd-solid-medium'; k = 'wasd'; lay = 0; o = @{ fillA = 100; weight = 0; spacing = 8; radius = 12 } }
    )
    foreach ($cs in $cases) {
        $it = New-OverlayItem $cs.k ([pscustomobject]$cs.o)
        $r = New-Object OverlayRenderer
        $r.Art = ($cs.k -eq 'pad') -and [bool]$it.art; $r.ArtFill = [int]$it.artFill
        $r.ConfigureAll([Array]::IndexOf($script:OverKinds, $cs.k), $cs.lay, [int]$it.opt, [string]$it.hide, [bool]$it.keep, [int]$it.scale, [int]$it.alpha, [int]$it.radius, [int]$it.speed,
            [int]$it.spacing, [int]$it.bw, [int]$it.weight, [int]$it.font, $it.fill, $it.border, $it.label, $it.fillOn, $it.labelOn,
            [int]$it.fillA, [int]$it.borderA, [int]$it.labelA, [int]$it.fillOnA, [int]$it.labelOnA)
        $r.FillDemo($snap, 0.1); $r.Snap($snap)
        $ps = $r.PixelSize
        foreach ($bg in 'busy', 'white', 'black') {
            $bmp = New-OverBackdrop ($ps.Width + 32) ($ps.Height + 32) $bg
            $g = [Drawing.Graphics]::FromImage($bmp); $r.Draw($g, 16, 16, 0.5); $g.Dispose()
            $bmp.Save((Join-Path $Dir "input-$($cs.n)-$bg.png")); $bmp.Dispose()
        }
    }
    # custom overlay (W A S D Space Shift LMB RMB), each arrangement, pressed demo state
    $ci = New-CustomOverlay @{ keys = @(0x57, 0x41, 0x53, 0x44, 0x20, 0xA0, 0x01, 0x02) } 'c1'
    foreach ($arr in 0..2) {
        $r = New-Object OverlayRenderer; $r.CustomKeys = [int[]]@($ci.keys); $r.CustomArr = $arr
        $r.ConfigureAll(4, 0, 0, '', $false, 100, 100, [int]$ci.radius, 4, [int]$ci.spacing, [int]$ci.bw, [int]$ci.weight, [int]$ci.font, $ci.fill, $ci.border, $ci.label, $ci.fillOn, $ci.labelOn,
            [int]$ci.fillA, [int]$ci.borderA, [int]$ci.labelA, [int]$ci.fillOnA, [int]$ci.labelOnA)
        $snap.Clear(); $snap.Key[0x57] = $true; $snap.Key[1] = $true; $r.Snap($snap)
        $ps = $r.PixelSize
        $bmp = New-OverBackdrop ($ps.Width + 32) ($ps.Height + 32) 'busy'
        $g = [Drawing.Graphics]::FromImage($bmp); $r.Draw($g, 16, 16, 0.5); $g.Dispose()
        $bmp.Save((Join-Path $Dir "input-custom-$(@('keyboard', 'row', 'grid')[$arr]).png")); $bmp.Dispose()
    }
    # press effects: the picker along one press (rows = 0.03 / 0.08 / 0.15 / 0.3 s after the press, then 0.1 / 0.25 s after the release)
    $pk = New-Object PressFxPicker; $pk.Size = New-Object Drawing.Size 340, 76
    $t = 0.0; $frames = @(0.28, 0.33, 0.40, 0.55, 0.90, 1.05)
    $strip = New-Object Drawing.Bitmap 340, (76 * $frames.Count); $gs = [Drawing.Graphics]::FromImage($strip); $gs.Clear([Th]::Card)
    for ($i = 0; $i -lt $frames.Count; $i++) {
        while ($t -lt $frames[$i]) { $pk.Advance(0.01); $t += 0.01 }
        $bm = New-Object Drawing.Bitmap 340, 76; $pk.DrawToBitmap($bm, (New-Object Drawing.Rectangle 0, 0, 340, 76)); $gs.DrawImage($bm, 0, 76 * $i); $bm.Dispose()
    }
    $gs.Dispose(); $strip.Save((Join-Path $Dir 'input-press-effects.png')); $strip.Dispose(); $pk.Dispose()
    # the page: each tab, the picker of each type, everything switched on, "Show only while playing" waiting, move mode
    if ($script:Pages -and $script:Form -and $script:AllPages.Contains('Overlays')) {
        $u = $script:UI; $oldSel = $script:OverSel; $oldTab = $script:OverTab
        $shot = { param($name)
            [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 150; [Windows.Forms.Application]::DoEvents()
            $bm = New-Object Drawing.Bitmap $script:Form.Width, $script:Form.Height
            $script:Form.DrawToBitmap($bm, (New-Object Drawing.Rectangle 0, 0, $script:Form.Width, $script:Form.Height))
            $bm.Save((Join-Path $Dir "Overlays-$name.png")); $bm.Dispose() }
        $saved = ConvertTo-Json $script:Cur.over -Depth 6 -Compress
        $onlyWas = [bool]$script:Store.settings.overOnlyTryhard
        try {
            Show-Page 'Overlays'
            foreach ($t in 0..2) { $script:OverSel = 1; $script:OverTab = $t; Sync-OverlaysUi; & $shot @('basics', 'customise', 'colours')[$t] }
            foreach ($s in 0, 2, 3) { $script:OverSel = $s; $script:OverTab = 1; Sync-OverlaysUi; & $shot "customise-$($script:OverKinds[$s])" }
            $script:OverSel = 3; $script:OverTab = 0; Sync-OverlaysUi; & $shot 'basics-pad'   # controller: line-art look chips
            [void](Set-OverArtPreset (Get-OverItem 'pad') 0); [void](Get-OverItem 'pad'); Sync-OverlaysUi; & $shot 'basics-pad-neon'
            foreach ($kk in $script:OverKinds) { (Get-OverItem $kk).on = $true }
            $script:OverSel = 3; $script:OverTab = 0; Set-OverLook (Get-OverItem 'pad') 2 | Out-Null; Sync-OverlaysUi; & $shot 'all-on'
            $script:OverTab = 2; Sync-OverlaysUi; & $shot 'colours-pad-rainbow'
            $script:Store.settings.overOnlyTryhard = $true; $script:OverSel = 0; $script:OverTab = 0; Sync-OverlaysUi; & $shot 'only-playing'
            $script:Store.settings.overOnlyTryhard = $onlyWas
            Sync-OverlaysUi; Set-OverlayEdit $true; & $shot 'moving'; Set-OverlayEdit $false
            # a custom overlay: Customise (keys, Add key, arrange, rename / delete) and Basics, then removed again
            $custWas = @(Get-OverCustomList)
            $cid = New-OverCustom
            if ($cid) {
                $ci = Get-OverItem $cid; foreach ($code in 0xA0, 0x01, 0x02) { [void](Add-CustomOverlayKey $ci $code) }
                $script:OverTab = 1; Sync-OverlaysUi; & $shot 'custom-customise'
                $script:OverTab = 0; Sync-OverlaysUi; & $shot 'custom-basics'
                $script:Store.settings.customOverlays = $custWas; $script:OverCustom = $null; $script:OverSel = 1
            }
        } finally {
            $script:Store.settings.overOnlyTryhard = $onlyWas
            $script:Cur.over = New-OverlayConfig ($saved | ConvertFrom-Json)
            $script:OverSel = $oldSel; $script:OverTab = $oldTab; Sync-OverlaysUi
        }
    }
}
