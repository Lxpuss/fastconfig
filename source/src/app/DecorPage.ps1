# Decor page: pictures, GIFs and text on top of the screen (model and files: src\core\Decor.ps1, drawing and windows:
# src\ui\DecorOverlay.cs). Same layout as the Overlays page: one tile per item (live preview, name, state, switch) +
# "New", and a card for the selected item (Basics: position, when it shows, size, opacity, rotation, lock, duplicate |
# Look: the picture (flips, shape, border) or the text (lines, any installed font, style, colour or gradient, outline) |
# Effects: entrance / idle animation, live text or GIF speed and tint, background pill, spacing, soft shadow).
# Items are global (settings.decorItems), not per preset.
#   On screen: module on + item switch on + its show mode ('always', 'playing' = Fortnite running or Tryhard mode on,
#   'hotkey' = hidden until its hotkey shows it, for this session). Windows are click-through, never take the focus,
#   always fully on screen, hidden from capture in streamer mode unless "Show overlays on stream" (CaptureGuard).
#   Cost when idle: a still picture is drawn once; a GIF timer runs only while its window is visible.
# Event handlers are not closures: they read $this.Tag and call script functions.

$script:DecorSel = $null
$script:DecorTab = 0
$script:DecorEdit = $false
$script:DecorWins = @{}       # id -> DecorWindow
$script:DecorR = @{}          # id -> DecorRenderer (shared by the window and the previews of that item)
$script:DecorSig = @{}        # id -> what the renderer was last built from
$script:DecorLiveSig = @{}    # id -> 'live|liveSecs' the renderer's stopwatch / countdown was last started for
$script:DecorWinSig = @{}     # id -> what the window last showed
$script:DecorToggled = @{}    # id -> shown by its hotkey ('hotkey' items, this session)
$script:DecorTilePage = 0

# ---------- Model glue ----------
function Get-DecorList {
    $s = $script:Store.settings
    if ($null -eq $s.PSObject.Properties['decorItems']) { $s | Add-Member -NotePropertyName decorItems -NotePropertyValue @() -Force }
    return @(@($s.decorItems) | Where-Object { $_ })
}
function Set-DecorList($List) { $script:Store.settings.decorItems = @($List); Save-Store }
# Small edits (sliders): saved ~0.5 s after the last change in the window, at once without one (tests).
function Save-DecorSoon {
    if ($script:SaveTimer) { $script:SaveDirty = $true; $script:SaveTimer.Stop(); $script:SaveTimer.Start() } else { Save-Store }
}
function Get-DecorSelected {
    $l = @(Get-DecorList)
    if (-not $l.Count) { $script:DecorSel = $null; return $null }
    $it = Get-DecorItem $l $script:DecorSel
    if (-not $it) { $it = $l[0]; $script:DecorSel = $it.id }
    return $it
}
function Get-DecorPlaying { Test-Playing }   # any picked game running, or Tryhard mode on (src\app\Actions.ps1)
function Test-DecorFeatureOn { if (Get-Command Test-Feature -ErrorAction SilentlyContinue) { [bool](Test-Feature 'decor') } else { $true } }
function Get-DecorStateOf($It) { Get-DecorState $It (Test-DecorFeatureOn) (Get-DecorPlaying) ([bool]$script:DecorToggled[[string]$It.id]) }
function Get-DecorHotkeyKey([string]$Id) { if ($Id -match '\Ad(\d+)\z') { "ovD$($Matches[1])" } else { '' } }

# Renderer of an item, rebuilt only when something it draws changed. $true when it changed.
function Sync-DecorRenderer($It) {
    $id = [string]$It.id
    $r = $script:DecorR[$id]
    if (-not $r) { $r = New-Object DecorRenderer; $script:DecorR[$id] = $r }
    $r.Alpha = [int]$It.alpha
    $v = { param($n, $d) $p = $It.PSObject.Properties[$n]; if ($p -and $null -ne $p.Value) { $p.Value } else { $d } }   # older objects: defaults
    $soft = [bool](& $v 'shadow' $false)
    $look = foreach ($n in 'italic', 'underline', 'spacing', 'lineSpacing', 'align', 'gradient', 'color2', 'gradAngle', 'pill', 'pillColor', 'pillAlpha', 'pillRadius', 'pillPad', 'live', 'liveSecs', 'flipH', 'flipV', 'mask', 'tint', 'tintAmt', 'border', 'borderColor', 'gifSpeed') { & $v $n '' }
    $rbk = "$(& $v 'rainbowSat' 100)|$(& $v 'rainbowSpread' 0)"
    $sig = "$rbk|$($It.kind)|$($It.file)|$($It.text)|$($It.font)|$($It.bold)|$($It.color)|$($It.outlineColor)|$($It.outline)|$($It.scale)|$($It.rot)|$soft|$($look -join '|')"
    if ($script:DecorSig[$id] -eq $sig) { return $false }
    $script:DecorSig[$id] = $sig
    $r.SoftShadow = $soft
    if ($It.kind -eq 'image') {
        $r.Kind = [DecorRenderer]::KindImage
        if ($r.Source -ne [string]$It.file -or -not $r.Img) {
            if ($r.Img) { $r.Img.Dispose(); $r.Img = $null }
            $r.Source = [string]$It.file
            $p = Get-DecorFilePath $It.file
            try { if ($p) { $r.Img = [DecorImage]::FromFile($p, $script:DecorMaxBytes) } } catch { Write-Log WARN "Decor picture $($It.file): $($_.Exception.Message)" }
        }
        $r.FlipH = [bool](& $v 'flipH' $false); $r.FlipV = [bool](& $v 'flipV' $false)
        $r.Mask = [Math]::Max(0, [Array]::IndexOf($script:DecorMasks, [string](& $v 'mask' 'none')))
        $ta = [int](& $v 'tintAmt' 0); $r.TintAmt = $ta; $r.Tint = if ($ta -gt 0) { ConvertTo-Color (& $v 'tint' '#FF3B5C') } else { [Drawing.Color]::Empty }
        $r.Border = [float](& $v 'border' 0); $r.BorderColor = ConvertTo-Color (& $v 'borderColor' '#FFFFFF')
        $r.GifSpeed = [int](& $v 'gifSpeed' 100)
        $r.Live = ''
    } else {
        $r.Kind = [DecorRenderer]::KindText
        if ($r.Img) { $r.Img.Dispose(); $r.Img = $null }; $r.Source = ''
        $r.Text = [string]$It.text; $r.FontName = [string]$It.font; $r.Bold = [bool]$It.bold
        $r.Italic = [bool](& $v 'italic' $false); $r.Underline = [bool](& $v 'underline' $false)
        $r.Spacing = [float](& $v 'spacing' 0); $r.LineSpacing = [int](& $v 'lineSpacing' 100)
        $r.AlignText = [Math]::Max(0, [Array]::IndexOf($script:DecorAligns, [string](& $v 'align' 'center')))
        $r.Fill = ConvertTo-Color $It.color; $r.OutlineColor = ConvertTo-Color $It.outlineColor; $r.Outline = [float]$It.outline
        $r.Gradient = [bool](& $v 'gradient' $false); $r.Fill2 = ConvertTo-Color (& $v 'color2' '#00D9FF'); $r.GradAngle = [int](& $v 'gradAngle' 90)
        $r.Pill = [bool](& $v 'pill' $false); $r.PillColor = ConvertTo-Color (& $v 'pillColor' '#0E0E11')
        $r.PillAlpha = [int](& $v 'pillAlpha' 70); $r.PillRadius = [int](& $v 'pillRadius' 12); $r.PillPad = [int](& $v 'pillPad' 10)
        $lv = [string](& $v 'live' 'none'); $r.Live = if ($lv -and $lv -ne 'none') { $lv } else { '' }
        # stopwatch / countdown begin again when their mode or length changes (and each time the window shows, DecorWindow)
        $r.LiveSeconds = [int](& $v 'liveSecs' 300)
        $lsig = "$lv|$($r.LiveSeconds)"
        if ($script:DecorLiveSig[$id] -ne $lsig) { $script:DecorLiveSig[$id] = $lsig; $r.RestartLive() }
    }
    $r.RainbowSat = [single]([int](& $v 'rainbowSat' 100) / 100.0); $r.RainbowSpread = [single]([int](& $v 'rainbowSpread' 0) / 100.0)
    $r.Scale = [int]$It.scale; $r.Rot = [float]$It.rot
    $r.Invalidate()
    return $true
}

# 'Play it' on the Animation tab: the item leaves (if it has an exit) and comes back, or plays its entrance again.
function Invoke-DecorPlayFx {
    $it = Get-DecorSelected; if (-not $it) { return }
    $w = $script:DecorWins[[string]$it.id]
    if (-not $w -or $w.IsDisposed) { Show-Toast (Tx 'Turn it on, or use Preview on screen, to see it') 1; return }
    $script:DecorPlayCalls++
    if ($script:Headless) { return }
    if ($w.Visible) { $w.Replay() }
}

# ---------- Windows on screen ----------
function Test-DecorPageShown { [bool]($script:Pages -and $script:Pages.Contains('Decor') -and $script:Pages['Decor'].Visible) }

# The 2 s tick of the window: Fortnite starts / closes, Tryhard mode, the module switched off elsewhere.
function Register-DecorTick {
    if ($script:DecorTickOn -or -not $script:UI -or -not $script:UI.Tick) { return }
    $script:DecorTickOn = $true
    $script:DecorTickWas = Get-DecorTickKey
    $script:UI.Tick.Add_Tick({ Update-DecorPlaying })
}
function Get-DecorTickKey { "$(Get-DecorPlaying)|$(Test-DecorFeatureOn)" }
function Update-DecorPlaying {
    $k = Get-DecorTickKey
    if ($k -eq $script:DecorTickWas) { return }
    # live 'session' text counts from when the game started
    if ($k -like 'True|*' -and $script:DecorTickWas -notlike 'True|*' -and ('DecorLive' -as [type])) { [DecorLive]::SessionStart = [DateTime]::UtcNow.Ticks }
    $script:DecorTickWas = $k
    if (@(Get-DecorList).Count -or $script:DecorWins.Count) { Update-DecorWindows }
}

function Close-DecorWindow([string]$Id) {
    $w = $script:DecorWins[$Id]
    if ($w -and -not $w.IsDisposed) { try { $w.Hide(); $w.R = $null; $w.Close(); $w.Dispose() } catch { } }   # the renderer is shared: not disposed with the window
    $script:DecorWins.Remove($Id); $script:DecorWinSig.Remove($Id)
}

function Update-DecorWindows {
    if (-not $script:Store) { return }
    Register-DecorTick
    if ((Test-Path Function:\Test-SafetyBlocked) -and (Test-SafetyBlocked 'otherOverlays')) {
        # Game safety: item windows closed for good; the items stay switched on and come back after the game
        if ($script:DecorEdit) { $script:DecorEdit = $false; Sync-DecorMoveUi }
        if ($script:DecorPreviewId) { Stop-DecorPreview -NoUpdate }
        if (('DecorMoveKeys' -as [type]) -and [DecorMoveKeys]::Running) { [DecorMoveKeys]::Stop() }
        foreach ($k in @($script:DecorWins.Keys)) { Close-DecorWindow $k }
        Sync-DecorTileStates
        return
    }
    $list = @(Get-DecorList)
    $ids = @($list | ForEach-Object { [string]$_.id })
    foreach ($k in @($script:DecorWins.Keys)) { if ($ids -notcontains $k) { Close-DecorWindow $k } }
    foreach ($k in @($script:DecorR.Keys)) { if ($ids -notcontains $k) { try { $script:DecorR[$k].Dispose() } catch { }; $script:DecorR.Remove($k); $script:DecorSig.Remove($k); $script:DecorToggled.Remove($k) } }
    $feature = Test-DecorFeatureOn
    if ($script:DecorEdit -and (-not $feature -or -not (Test-DecorPageShown) -or -not $list.Count)) { $script:DecorEdit = $false; Sync-DecorMoveUi }
    # "Preview on screen" is a page tool: it ends with the page, the module or the item
    if ($script:DecorPreviewId -and (-not $feature -or -not (Test-DecorPageShown) -or $ids -notcontains $script:DecorPreviewId)) { Stop-DecorPreview -NoUpdate }
    foreach ($it in $list) {
        $id = [string]$it.id
        $st = Get-DecorStateOf $it
        $want = ($st -eq 'Shown') -or ($script:DecorEdit -and ([bool]$it.on -or $id -eq $script:DecorSel)) -or ($id -eq $script:DecorPreviewId)
        $w = $script:DecorWins[$id]
        if ($want) {
            [void](Sync-DecorRenderer $it)
            if (-not $w -or $w.IsDisposed) {
                $w = New-Object DecorWindow
                $old = $w.R; $w.R = $script:DecorR[$id]; if ($old) { $old.Dispose() }
                $w.Tag = $id
                $w.Add_PositionCommitted({ Save-DecorPosition $this })
                $script:DecorWins[$id] = $w
            }
            $w.Title = Get-DecorDisplayName $it   # Move mode chip: the selected item adds "Drag to move · Enter: done · Esc: undo"
            $w.HintFocus = ($script:DecorEdit -and $id -eq $script:DecorSel)
            $w.PermX = [int]$it.x; $w.PermY = [int]$it.y
            $w.Locked = [bool]($it.PSObject.Properties['locked'] -and $it.locked)
            $fxWas = "$($w.EnterFx)|$($w.IdleFx)|$($w.EnterMs)|$($w.SlideFrom)"
            $w.EnterFx = [Math]::Max(0, [Array]::IndexOf($script:DecorEnterModes, [string]$it.enter))
            $w.IdleFx = [Math]::Max(0, [Array]::IndexOf($script:DecorIdleModes, [string]$it.idle))
            $w.ExitFx = [Math]::Max(0, [Array]::IndexOf($script:DecorExitModes, [string](Get-DecorProp $it 'exit')))
            $w.EnterMs = Limit-DecorInt (Get-DecorProp $it 'enterMs') 100 2000 450
            $w.RainbowSpeed = Limit-DecorInt (Get-DecorProp $it 'rainbowSpeed') 10 400 100; $w.RainbowSync = [bool](Get-DecorProp $it 'rainbowSync')
            $w.ExitMs = Limit-DecorInt (Get-DecorProp $it 'exitMs') 100 2000 350
            $w.SlideFrom = [Math]::Max(0, [Array]::IndexOf($script:DecorSlideModes, [string](Get-DecorProp $it 'slideFrom')))
            if ($w.EditMode -ne $script:DecorEdit) { $w.EditMode = $script:DecorEdit }
            $wsig = "$($script:DecorSig[$id])|$($it.alpha)|$($w.HintFocus)|$($w.Title)|$($w.Locked)|$($w.EnterFx)|$($w.IdleFx)|$($w.ExitFx)|$($w.EnterMs)|$($w.ExitMs)|$($w.SlideFrom)|$($w.RainbowSpeed)|$($w.RainbowSync)"   # the Move chip follows the selection
            if ($script:Headless -and $w.GetType() -eq [DecorWindow]) { $script:DecorWinSig[$id] = $wsig; continue }   # -Shots: never on the real screen
            if ($w.Exiting) { $w.CancelExit() }   # it came back while it was leaving
            if (-not $w.Visible) { $w.Show(); $script:DecorWinSig[$id] = $wsig }
            if ($script:DecorWinSig[$id] -ne $wsig) { $script:DecorWinSig[$id] = $wsig; $w.Changed() } else { $w.Place() }
            if ($fxWas -ne "$($w.EnterFx)|$($w.IdleFx)|$($w.EnterMs)|$($w.SlideFrom)") { $w.Replay() }   # a new animation plays at once
        } elseif ($w -and -not $w.IsDisposed -and $w.Visible) { $w.HideAnimated() }   # leaves with its exit animation (none = at once)
    }
    Sync-DecorTileStates
}

function Save-DecorPosition($W) {
    $it = Get-DecorItem (Get-DecorList) ([string]$W.Tag)
    if (-not $it) { return }
    $it.x = [int]$W.PermX; $it.y = [int]$W.PermY
    Save-DecorSoon
    Sync-DecorPlaceUi
}

function Set-DecorEdit([bool]$On) {
    $was = $script:DecorEdit
    $script:DecorEdit = $On -and (@(Get-DecorList).Count -gt 0)
    # where every item was when Move mode started (Esc puts them back)
    if ($script:DecorEdit -and -not $was) { $script:DecorMoveStart = @{}; foreach ($it in @(Get-DecorList)) { $script:DecorMoveStart[[string]$it.id] = @([int]$it.x, [int]$it.y) } }
    Sync-DecorMoveUi
    Update-DecorWindows
}
# Enter (keep) / Esc (undo) while moving, or the Done button (keep).
function Complete-DecorMove([bool]$Undo) {
    if (-not $script:DecorEdit) { return }
    if ($Undo -and $script:DecorMoveStart) {
        foreach ($it in @(Get-DecorList)) { $p = $script:DecorMoveStart[[string]$it.id]; if ($p) { $it.x = $p[0]; $it.y = $p[1] } }
        Save-DecorSoon
    }
    $script:DecorMoveEndAt = Get-Date
    Set-DecorEdit $false
    Sync-DecorPlaceUi
    Show-Toast $(if ($Undo) { (Tx 'Moves undone') } else { (Tx 'Position saved') }) $(if ($Undo) { 0 } else { 1 })
}
# The Move on screen / Done button. Enter also "clicks" a focused button on key up: right after Enter ended Move mode,
# that click must not start it again.
$script:DecorMoveEndAt = [datetime]::MinValue
function Switch-DecorEdit {
    if (-not $script:DecorEdit -and ((Get-Date) - $script:DecorMoveEndAt).TotalMilliseconds -lt 700) { return }
    Set-DecorEdit (-not $script:DecorEdit)
}
# The Enter / Esc poll (DecorMoveKeys, 50 ms) runs only while Move mode is on, never headless.
function Sync-DecorMoveKeys {
    if (-not ('DecorMoveKeys' -as [type])) { return }
    if (-not $script:DecorKeysHooked) {
        $script:DecorKeysHooked = $true
        [DecorMoveKeys]::add_Pressed([EventHandler[Windows.Forms.KeyEventArgs]]{ param($s, $e) Complete-DecorMove ($e.KeyCode -eq [Windows.Forms.Keys]::Escape) })
    }
    if ($script:DecorEdit -and -not $script:Headless) { if (-not [DecorMoveKeys]::Running) { [DecorMoveKeys]::Start() } }
    elseif ([DecorMoveKeys]::Running) { [DecorMoveKeys]::Stop() }
}

# ---------- Preview on screen: the real item window at its true place, ~8 s after the last change or until stopped ----------
$script:DecorPreviewId = $null
$script:DecorPreviewSecs = 8
function Start-DecorPreview {
    $it = Get-DecorSelected
    if (-not $it) { return }
    $script:DecorPreviewId = [string]$it.id
    Restart-DecorPreviewTimer
    Update-DecorWindows
    Sync-DecorPreviewUi
}
function Restart-DecorPreviewTimer {
    if (-not $script:DecorPreviewTimer) {
        $script:DecorPreviewTimer = New-Object Windows.Forms.Timer
        $script:DecorPreviewTimer.Add_Tick({ Stop-DecorPreview })
    }
    $script:DecorPreviewTimer.Stop(); $script:DecorPreviewTimer.Interval = $script:DecorPreviewSecs * 1000
    if (-not $script:Headless) { $script:DecorPreviewTimer.Start() }
}
function Stop-DecorPreview([switch]$NoUpdate) {
    if ($script:DecorPreviewTimer) { $script:DecorPreviewTimer.Stop() }
    if (-not $script:DecorPreviewId) { return }
    $script:DecorPreviewId = $null
    if (-not $NoUpdate) { Update-DecorWindows }
    Sync-DecorPreviewUi
}
function Sync-DecorPreviewUi {
    $u = $script:UI
    if (-not $u -or -not $u.DecorPrevBtn) { return }
    $it = Get-DecorSelected
    $on = [bool]($it -and $script:DecorPreviewId -eq [string]$it.id)
    $u.DecorPrevBtn.Text = if ($on) { (Tx 'Stop preview') } else { (Tx 'Preview on screen') }
    $u.DecorPrevBtn.Primary = -not $on; $u.DecorPrevBtn.Invalidate()
    $u.DecorPrevNote.Text = if ($on) { Tx 'On screen now. Hides {0} s after a change.' $script:DecorPreviewSecs } else { Tx 'Shows it at its real spot and size.' }
}

# ---------- Exact position in pixels (top-left of the item on the main screen's working area) ----------
function Get-DecorPixelSpot($It) {
    [void](Sync-DecorRenderer $It)
    $r = $script:DecorR[[string]$It.id]; $box = $r.PixelSize; $a = [ScreenFit]::Primary
    $pt = [ScreenFit]::At($a, $box, [int]$It.x, [int]$It.y)
    [pscustomobject]@{ X = $pt.X - $a.X + $r.Pad; Y = $pt.Y - $a.Y + $r.Pad; Area = $a; Box = $box; Pad = $r.Pad }
}
function Set-DecorPixel([string]$Axis, [string]$Text) {
    if ($script:Loading) { return }
    $n = 0
    if (-not [int]::TryParse(([string]$Text).Trim(), [ref]$n)) { return }
    $it = Get-DecorSelected
    if (-not $it) { return }
    $s = Get-DecorPixelSpot $it
    $px = if ($Axis -eq 'x') { $n } else { $s.X }; $py = if ($Axis -eq 'y') { $n } else { $s.Y }
    $pt = [ScreenFit]::Clamp((New-Object Drawing.Point ([int]($s.Area.X + $px - $s.Pad)), ([int]($s.Area.Y + $py - $s.Pad))), $s.Box, $s.Area)
    $ox = 0; $oy = 0; [ScreenFit]::ToPerm($s.Area, $s.Box, $pt, [ref]$ox, [ref]$oy)
    if ($ox -eq [int]$it.x -and $oy -eq [int]$it.y) { return }
    $it.x = $ox; $it.y = $oy
    Save-DecorSoon
    Sync-DecorPlaceUi
    Update-DecorWindows
}

# Quit: every window closed, every picture released.
function Close-DecorWindows {
    $script:DecorEdit = $false
    Stop-DecorPreview -NoUpdate
    if (('DecorMoveKeys' -as [type]) -and [DecorMoveKeys]::Running) { [DecorMoveKeys]::Stop() }
    foreach ($k in @($script:DecorWins.Keys)) { Close-DecorWindow $k }
    foreach ($r in @($script:DecorR.Values)) { try { $r.Dispose() } catch { } }
    $script:DecorR = @{}; $script:DecorSig = @{}; $script:DecorWinSig = @{}; $script:DecorLiveSig = @{}
    # (Decor switched off from its page: Actions.ps1 Close-ModuleLeftovers closes the windows only, the renderers stay - REVIEW-bugs P2-2)
}

# Hotkey of an item: 'hotkey' items appear / go (this session), the others are switched on / off. { Name; On } or $null.
function Switch-DecorItem([string]$Id) {
    $it = Get-DecorItem (Get-DecorList) $Id
    if (-not $it) { return $null }
    if ((Test-Path Function:\Deny-IfBlocked) -and (Deny-IfBlocked 'otherOverlays')) { return $null }
    if ($it.show -eq 'hotkey') {
        $on = -not [bool]$script:DecorToggled[$Id]
        $script:DecorToggled[$Id] = $on
        if ($on -and -not $it.on) { $it.on = $true; Save-DecorSoon }
    } else {
        $it.on = -not [bool]$it.on; $on = [bool]$it.on
        Save-DecorSoon
    }
    Update-DecorWindows
    Sync-DecorUi
    return [pscustomobject]@{ Name = (Get-DecorDisplayName $it); On = $on }
}

# ---------- Adding, replacing, renaming, deleting ----------
# Start size of a picture: its long side at most ~360 px on screen.
function Get-DecorStartScale([int]$W, [int]$H) {
    $side = [Math]::Max($W, $H)
    if ($side -le 360) { return 100 }
    return [int][Math]::Max(10, [Math]::Floor(36000 / $side))
}
function Select-DecorPictureFile {
    if ($script:Headless) { return '' }   # -Shots / tests: no dialog
    $d = New-Object Windows.Forms.OpenFileDialog
    $d.Title = (Tx 'Pick a picture or a video')
    $d.Filter = (Tx 'Pictures and videos') + '|*.png;*.jpg;*.jpeg;*.gif;*.webp;*.mp4;*.m4v;*.mov;*.webm;*.wmv;*.avi;*.mkv|' + (Tx 'Pictures (PNG, JPG, GIF, WebP)') + '|*.png;*.jpg;*.jpeg;*.gif;*.webp|' + (Tx 'Videos (MP4, WebM, WMV...)') + '|*.mp4;*.m4v;*.mov;*.webm;*.wmv;*.avi;*.mkv'
    $d.Multiselect = $false
    try { if ($d.ShowDialog($script:Form) -eq [Windows.Forms.DialogResult]::OK) { return $d.FileName } } finally { $d.Dispose() }
    return ''
}
# New picture item (or, with -Replace, a new picture for the selected one). The file is checked and COPIED to the data
# folder; the original is never used again. Returns the item or $null.
function New-DecorPicture([string]$Path = '', [switch]$Replace) {
    $list = @(Get-DecorList)
    if (-not $Replace -and $list.Count -ge $script:DecorMax) { Show-Toast (Tx 'Up to {0} items. Delete one first' $script:DecorMax) 2; return $null }
    if (-not $Path) { $Path = Select-DecorPictureFile }
    if (-not $Path) { return $null }
    $isVideo = Test-DecorVideoPath $Path
    if ($isVideo) {
        $sup = Get-DecorVideoSupport
        if (-not $sup.Ok) { $script:DecorVideoMsg = $sup.Message; Show-Toast (Tx 'Video not added: {0}' $sup.Message) 2; if (-not $script:Headless -and (Test-Path Function:\Show-ExtraToolPrompt)) { Show-ExtraToolPrompt 'ffmpeg' }; return $null }
        if (-not $script:Headless) { Show-Toast (Tx 'Converting the video...') 1; [Windows.Forms.Application]::DoEvents() }
    }
    $r = Import-DecorMedia $Path
    if (-not $r.Ok) { Show-Toast $(if ($isVideo) { Tx 'Video not added: {0}' $r.Message } else { Tx 'Picture not added: {0}' $r.Message }) 2; return $null }
    $scale = Get-DecorStartScale $r.W $r.H
    if ($Replace) {
        $it = Get-DecorSelected
        if (-not $it -or $it.kind -ne 'image') { return $null }
        $it.file = $r.File; $it.w = $r.W; $it.h = $r.H; $it.frames = $r.Frames; $it.scale = $scale; $it.fromVideo = [bool]$r.FromVideo
        Set-DecorList $list
        [void](Remove-DecorUnusedFiles $list)
        Show-Toast (Tx 'Picture replaced') 1
    } else {
        $new = Add-DecorItem $list 'image' @{ file = $r.File; w = $r.W; h = $r.H; frames = $r.Frames; scale = $scale; name = (Get-DecorNameFromPath $Path); fromVideo = [bool]$r.FromVideo }
        if (-not $new) { Show-Toast (Tx 'Picture not added') 2; return $null }
        Set-DecorList $new
        $it = $new[-1]; $script:DecorSel = $it.id; $script:DecorTab = 0
        Show-DecorTilePageOf $it.id
        Show-Toast $(if ($r.FromVideo) { Tx 'Video added. Use Move on screen to place it' } elseif ($r.Frames -gt 1) { Tx 'GIF added. Use Move on screen to place it' } else { Tx 'Picture added. Use Move on screen to place it' }) 1
    }
    Update-DecorWindows
    Sync-DecorUi
    return $it
}
function New-DecorText([string]$Text = (Tx 'Your text')) {
    $list = @(Get-DecorList)
    if ($list.Count -ge $script:DecorMax) { Show-Toast (Tx 'Up to {0} items. Delete one first' $script:DecorMax) 2; return $null }
    $new = Add-DecorItem $list 'text' @{ text = $Text }
    if (-not $new) { return $null }
    Set-DecorList $new
    $it = $new[-1]; $script:DecorSel = $it.id; $script:DecorTab = 1
    Show-DecorTilePageOf $it.id
    Update-DecorWindows
    Sync-DecorUi
    return $it
}
function Rename-DecorSelected($Name = $null) {
    $it = Get-DecorSelected
    if (-not $it) { return }
    if ($null -eq $Name) {
        if ($script:Headless) { return }
        $Name = [Dlg]::Prompt($script:Form, (Tx 'Rename'), 'Name', [string]$it.name)
        if ($null -eq $Name) { return }
    }
    $it.name = ConvertTo-DecorLine ([string]$Name) 24 ([string]$it.name)
    Save-Store
    Update-DecorWindows
    Sync-DecorUi
}
function Remove-DecorSelected([switch]$Force) {
    $it = Get-DecorSelected
    if (-not $it) { return }
    if (-not $Force -and -not $script:Headless) {
        if (-not [Dlg2]::Confirm($script:Form, (Tx 'Delete {0}?' (Get-DecorDisplayName $it)), (Tx 'It leaves your screen and this list.'), (Tx 'Delete'), $true)) { return }
    }
    $id = [string]$it.id
    if ($script:UI.DecorBig) { [Fx]::Delete($script:UI.DecorBig) }
    $all = @(Get-DecorList)
    $i = [Array]::IndexOf(@($all | ForEach-Object { [string]$_.id }), $id)
    $list = @($all | Where-Object { $_.id -ne $id })
    Set-DecorList $list
    [void](Remove-DecorUnusedFiles $list)
    $hk = Get-DecorHotkeyKey $id
    if ($hk -and (Get-HotkeyBinding $hk)) { Set-HotkeyBinding $hk ''; [void](Update-ModuleHotkeys) }
    $script:DecorToggled.Remove($id)
    $script:DecorSel = if ($list.Count) { $list[[Math]::Min([Math]::Max(0, $i), $list.Count - 1)].id } else { $null }
    Update-DecorWindows
    Sync-DecorUi
}
function Set-DecorOn([string]$Id, [bool]$On) {
    if ($script:Loading) { return }
    $it = Get-DecorItem (Get-DecorList) $Id
    if (-not $it -or [bool]$it.on -eq $On) { return }
    if ($On -and (Test-Path Function:\Deny-IfBlocked) -and (Deny-IfBlocked 'otherOverlays')) { Sync-DecorUi; return }
    $it.on = $On
    if (-not $On) { $script:DecorToggled.Remove($Id) }
    Save-DecorSoon
    $script:DecorSel = $Id
    Update-DecorWindows
    Sync-DecorUi
}
# The name as the page shows it: a timer is named after its words, and '{}' (where the time goes) is not part of a name.
function Get-DecorDisplayName($It) {
    $n = (([string]$It.name).Replace('{}', ' ') -replace '\s{2,}', ' ').Trim()
    if ($n) { return $n }
    return (Tx 'Timer')
}
# One field of the selected item from a control (values come from bounded controls; text is cleaned).
function Set-DecorField([string]$Name, $Value) {
    if ($script:Loading) { return }
    $it = Get-DecorSelected
    if (-not $it) { return }
    switch ($Name) {
        'text' {
            $Value = ConvertTo-DecorText ([string]$Value) (Tx 'Your text')
            $first = ($Value -split "`n")[0]
            $it.name = if ($first.Length -gt 24) { $first.Substring(0, 24).Trim() } else { $first }
        }
        'show' { $script:DecorToggled.Remove([string]$it.id) }
    }
    if ($null -eq $it.PSObject.Properties[$Name]) { $it | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force }
    $it.$Name = $Value
    Save-DecorSoon
    Update-DecorAfterEdit $Name
}
function Update-DecorAfterEdit([string]$Name = '') {
    $it = Get-DecorSelected
    if (-not $it) { return }
    [void](Sync-DecorRenderer $it)
    Update-DecorWindows
    $u = $script:UI
    if (-not $u.DecorTiles) { return }
    foreach ($t in $u.DecorTiles) { if ([string]$t.Tile.Tag -eq [string]$it.id) { $t.Preview.Invalidate(); $t.Name.Text = Get-DecorDisplayName $it } }
    $u.DecorBig.Invalidate(); $u.DecorBig.Sync()
    $u.DecorName.Text = Get-DecorDisplayName $it
    if ($Name -eq 'show') { Sync-DecorShowNote }
    if ($Name -eq 'outline') { $u.DecorOutCol.Enabled = ([int]$it.outline -gt 0); $u.DecorOutCol.Invalidate() }
    if ($Name -eq 'idle') { Sync-DecorLookUi }
    if ($Name -in 'gradient', 'pill', 'tintAmt', 'border', 'live', 'font', 'bold', 'italic', 'underline', 'align', 'flipH', 'flipV', 'locked') { Sync-DecorLookUi }
    if ($Name -in 'x', 'y', 'scale', 'rot', 'text', 'font', 'bold', 'italic', 'underline', 'spacing', 'lineSpacing', 'outline', 'shadow', 'pill', 'pillPad', 'mask', 'live') { Sync-DecorPlaceUi }
    if ($script:DecorPreviewId -eq [string]$it.id) { Restart-DecorPreviewTimer }
}
# Duplicate: a copy of the selected item right after it (a little lower right), selected.
function Copy-DecorSelected {
    $it = Get-DecorSelected
    if (-not $it) { return $null }
    $list = @(Get-DecorList)
    if ($list.Count -ge $script:DecorMax) { Show-Toast (Tx 'Up to {0} items. Delete one first' $script:DecorMax) 2; return $null }
    $new = Copy-DecorItem $list ([string]$it.id)
    if (-not $new) { return $null }
    Set-DecorList $new
    $c = $new[-1]; $script:DecorSel = $c.id
    Show-DecorTilePageOf $c.id
    Update-DecorWindows
    Sync-DecorUi
    Show-Toast (Tx '{0} duplicated' (Get-DecorDisplayName $it)) 1
    return $c
}
# Font picker (Look tab): every installed family, favourites and recent first.
function Show-DecorFontPicker([bool]$On = $true) {
    $u = $script:UI
    if (-not $u.DecorFontPop) { return }
    if ($On) {
        $it = Get-DecorSelected
        if (-not $it -or $it.kind -ne 'text') { return }
        $u.DecorFontSearch.Text = ''
        $u.DecorFontList.SetLists([string[]]@(Get-DecorFontFav), [string[]]@(Get-DecorFontRecent), [string]$it.font)
        $u.DecorFontList.Filter = ''
        $u.DecorFontPop.Visible = $true; $u.DecorFontPop.BringToFront()
        if (-not $script:Headless) { [void]$u.DecorFontSearch.Focus() }
    } else { $u.DecorFontPop.Visible = $false }
}
function Select-DecorFont([string]$Name) {
    $f = ConvertTo-DecorFont $Name
    [void](Add-DecorRecentFont $f)
    Set-DecorField 'font' $f
    Show-DecorFontPicker $false
}
function Switch-DecorFontStar([string]$Name) { Switch-FontPickerStar $script:UI.DecorFontList $Name }   # shared with Now playing (src\core\Decor.ps1)
# Toggle buttons (B / I / U, flips): a field flips and the button shows it.
function Switch-DecorFlag([string]$Name) {
    $it = Get-DecorSelected
    if (-not $it) { return }
    $cur = [bool]($it.PSObject.Properties[$Name] -and $it.$Name)
    Set-DecorField $Name (-not $cur)
}
function Reset-DecorPosition {
    $it = Get-DecorSelected
    if (-not $it -or ($it.PSObject.Properties['locked'] -and $it.locked)) { return }
    $sp = Get-DecorDefaultSpot $it.id
    $it.x = $sp.x; $it.y = $sp.y
    Save-DecorSoon
    Sync-DecorPlaceUi
    Update-DecorWindows
}

# ---------- Page ----------
function Add-DecorClick($Ctl) {
    $Ctl.Cursor = [Windows.Forms.Cursors]::Hand
    $Ctl.Add_Click({ if ($this.Tag) { Select-DecorItem ([string]$this.Tag) } })
    $Ctl.Add_DoubleClick({ if ($this.Tag) { Select-DecorItem ([string]$this.Tag); Edit-DecorSelected } })
    $Ctl.Add_MouseUp({ param($s, $e) if ($e.Button -eq [Windows.Forms.MouseButtons]::Right -and $this.Tag) { Select-DecorItem ([string]$this.Tag); Show-DecorItemMenu $this $e.Location } })
}
# Edit = the Look tab (the words of a text item, the picture of a picture item), cursor in the text box.
function Edit-DecorSelected {
    $it = Get-DecorSelected; if (-not $it) { return }
    $script:DecorTab = 1; Show-DecorTab
    if ($it.kind -eq 'text' -and $script:UI.DecorTextIn -and -not $script:Headless) { try { [void]$script:UI.DecorTextIn.Focus() } catch { } }
}
# Right-click on a tile: Edit, Duplicate, Delete (the same actions as the buttons).
function Show-DecorItemMenu($Ctl, $Pt) {
    if ($script:Headless) { return }
    $m = New-Object Windows.Forms.ContextMenuStrip
    foreach ($e in @(@((Tx 'Edit'), { Edit-DecorSelected }), @((Tx 'Duplicate'), { [void](Copy-DecorSelected) }), @((Tx 'Delete'), { Remove-DecorSelected }))) {
        $mi = $m.Items.Add($e[0]); $act = $e[1]; $mi.Add_Click(({ & $act }).GetNewClosure())
    }
    $m.Add_Closed({ $this.Dispose() })
    $m.Show($Ctl, $Pt)
}
function New-DecorPanel($Card) {
    $p = New-Object Windows.Forms.Panel
    $p.BackColor = [Th]::Card; $p.SetBounds(1, 70, $Card.Width - 2, $Card.Height - 76)
    $Card.Controls.Add($p)
    return $p
}

function Build-DecorPage($pg) {
    $u = $script:UI
    [void](Add-PageHeader $pg (Tx 'Decor') '')
    $pg.Add_VisibleChanged({ if (-not $this.Visible) { Stop-DecorPreview; if ($script:DecorEdit) { Set-DecorEdit $false } } else { Sync-DecorUi } })
    if ($script:Form) { $script:Form.Add_VisibleChanged({ if (-not $script:Form.Visible -and $script:DecorEdit) { Set-DecorEdit $false } }) }
    $u.DecorCount = Add-Text $pg '' 560 33 140 22 9 'Muted'; $u.DecorCount.TextAlign = 'MiddleRight'
    # the shared header's 'Only while playing': every item that would show all the time waits for a game (and back)
    $u.DecorOnly = Add-ModulePlayingSwitch $pg (Tx 'Only while playing')
    $u.DecorOnly.Add_CheckedChanged({ if (-not $script:Loading) { Set-DecorOnlyPlaying ([bool]$this.Checked) } })

    # one tile slot per item (slot i shows the i-th item) + "New": six per page, arrows for the rest
    $u.DecorTiles = @()
    for ($i = 0; $i -lt $script:DecorMax; $i++) {
        $t = New-Object OverTile; $t.SetBounds(40, 96, 118, 168); $t.Visible = $false; $pg.Controls.Add($t)
        Add-DecorClick $t
        $pv = New-Object DecorPreview; $pv.SetBounds(8, 8, 102, 92); $pv.Game = $false; $t.Controls.Add($pv)   # plain surface, no stand-in scenery
        Add-DecorClick $pv
        $nm = Add-Text $t '' 11 106 100 24 10.5 'Text' -Bold; $nm.Font = [Th]::H(10.5); $nm.AutoEllipsis = $true
        Add-DecorClick $nm
        $st = Add-Text $t '' 11 133 56 18 8.5 'Muted'
        Add-DecorClick $st
        $sw = Add-Switch $t '' 62 128 50
        $sw.Add_CheckedChanged({ if (-not $script:Loading -and $this.Tag) { Set-DecorOn ([string]$this.Tag) ([bool]$this.Checked) } })
        $u.DecorTiles += [pscustomobject]@{ Tile = $t; Preview = $pv; Name = $nm; State = $st; Switch = $sw }
    }
    $t = New-Object OverTile; $t.SetBounds(40, 96, 118, 168); $pg.Controls.Add($t)
    $plus = Add-Text $t '+' 0 8 118 44 26 'Muted'; $plus.TextAlign = 'MiddleCenter'; $plus.Font = [Th]::H(26)
    $nl = Add-Text $t (Tx 'New') 0 52 118 22 10.5 'Text'; $nl.TextAlign = 'MiddleCenter'; $nl.Font = [Th]::H(10.5)
    $b = Add-Btn $t (Tx 'Picture') 8 82 102 36; $b.Add_Click({ [void](New-DecorPicture) }); $u.DecorNewPic = $b
    $b = Add-Btn $t (Tx 'Text') 8 122 102 36; $b.Add_Click({ [void](New-DecorText) }); $u.DecorNewText = $b
    $u.DecorNewTile = $t
    # Share lives in one More menu (same header strip as On-screen keys, Now playing and Microphone)
    $u.DecorMore = Add-ModuleMoreButton $pg @(@((Tx 'Import items...'), { Import-DecorShare }), @((Tx 'Export items...'), { Export-DecorShare }))
    $u.DecorPrev = Add-Btn $pg '<' 576 29 32 30; $u.DecorPrev.Add_Click({ $script:DecorTilePage--; Sync-DecorTiles })
    $u.DecorNext = Add-Btn $pg '>' 672 29 32 30; $u.DecorNext.Add_Click({ $script:DecorTilePage++; Sync-DecorTiles })

    # card of the selected item
    $c = Add-Card $pg '' 40 280 760 360
    $u.DecorCard = $c
    $u.DecorName = Add-Text $c '' 21 18 150 32 13 'Text' -Bold; $u.DecorName.Font = [Th]::H(13); $u.DecorName.AutoEllipsis = $true
    $u.DecorHkLabel = Add-Text $c (Tx 'Shortcut') 164 18 68 32 9 'Muted'; $u.DecorHkLabel.TextAlign = 'MiddleRight'
    $u.DecorHk = New-Object HotkeyBox; $u.DecorHk.SetBounds(238, 19, 150, 30); $u.DecorHk.Tag = 'ovD1'
    $u.DecorHk.Add_Committed({ Set-HotkeyFromBox $this })   # Set-HotkeyFromBox refreshes the show note
    $u.DecorHk.Add_CaptureChanged({ if ($this.Capturing) { Suspend-AppHotkeys } else { Complete-HotkeyCapture } })
    $c.Controls.Add($u.DecorHk)
    $u.DecorTabs = New-Object Segmented; $u.DecorTabs.SetBounds(398, 16, 340, 36); $u.DecorTabs.Font = [Th]::H(9)
    foreach ($n in (Tx 'Basics'), (Tx 'Look'), (Tx 'Animation'), (Tx 'Advanced')) { [void]$u.DecorTabs.Items.Add($n) }
    $c.Controls.Add($u.DecorTabs)
    $u.DecorTabs.Add_SelectedChanged({ if ($script:UI.DecorTabs.SelectedIndex -ge 0) { $script:DecorTab = $script:UI.DecorTabs.SelectedIndex; Show-DecorTab } })
    $u.DecorDiv = Add-Divider $c 22 66 716
    $u.DecorPanels = @((New-DecorPanel $c), (New-DecorPanel $c), (New-DecorPanel $c), (New-DecorPanel $c))
    $pct = { param($v) "$v%" }
    $per = { param($v) "$([Math]::Round($v / 10))%" }   # i18n-ok

    # --- Basics: position | when, size, opacity, rotation
    $p = $u.DecorPanels[0]
    [void](Add-Caption $p (Tx 'Position on screen') 22 14 300)
    $u.DecorMoveBtn = Add-PrimaryBtn $p (Tx 'Move on screen') 22 40 168 38
    $u.DecorMoveBtn.Add_Click({ Switch-DecorEdit })
    $b = Add-Btn $p (Tx 'Reset position') 202 40 138 38
    $b.Add_Click({ Reset-DecorPosition })
    $u.DecorMoveHelp = Add-Text $p '' 23 84 336 36 9 'Muted'
    $u.DecorX = Add-SliderRow $p (Tx 'Left / right') 22 122 336 0 1000 $per 110 56
    $u.DecorX.Slider.Tag = 'x'; $u.DecorX.Slider.Add_ValueChanged({ Set-DecorField $this.Tag ([int]$this.Value) })
    foreach ($c0 in $u.DecorX.Label, $u.DecorX.Slider, $u.DecorX.Value) { $c0.Visible = $false }
    $u.DecorY = Add-SliderRow $p (Tx 'Up / down') 22 158 336 0 1000 $per 110 56
    $u.DecorY.Slider.Tag = 'y'; $u.DecorY.Slider.Add_ValueChanged({ Set-DecorField $this.Tag ([int]$this.Value) })
    foreach ($c0 in $u.DecorY.Label, $u.DecorY.Slider, $u.DecorY.Value) { $c0.Visible = $false }
    # exact spot in pixels (top-left of the item on the main screen)
    $l = Add-Text $p 'X' 23 120 18 32 9.5 'Text'; $l.TextAlign = 'MiddleLeft'
    $u.DecorPxX = New-Object TInput; $u.DecorPxX.SetBounds(44, 120, 84, 32); $u.DecorPxX.Tag = 'x'; $p.Controls.Add($u.DecorPxX)
    $l = Add-Text $p 'Y' 144 120 18 32 9.5 'Text'; $l.TextAlign = 'MiddleLeft'
    $u.DecorPxY = New-Object TInput; $u.DecorPxY.SetBounds(165, 120, 84, 32); $u.DecorPxY.Tag = 'y'; $p.Controls.Add($u.DecorPxY)
    foreach ($bx in $u.DecorPxX, $u.DecorPxY) { $bx.Add_TextChanged({ Set-DecorPixel ([string]$this.Tag) ([string]$this.Text) }) }
    $l = Add-Text $p 'px' 259 120 100 32 8.5 'Muted'; $l.TextAlign = 'MiddleLeft'
    [void](Add-Divider $p 380 14 1 228)
    [void](Add-Caption $p (Tx 'Show') 402 14 200)
    $u.DecorShow = New-Object Segmented; $u.DecorShow.SetBounds(402, 38, 336, 34); $u.DecorShow.Font = [Th]::H(8.5)
    foreach ($n in $script:DecorShowNames) { [void]$u.DecorShow.Items.Add((Tx $n)) }
    $p.Controls.Add($u.DecorShow)
    $u.DecorShow.Add_SelectedChanged({ if ($script:UI.DecorShow.SelectedIndex -ge 0) { Set-DecorField 'show' $script:DecorShowModes[$script:UI.DecorShow.SelectedIndex] } })
    $u.DecorShowNote = Add-Text $p '' 403 76 336 18 8.5 'Muted'
    $u.DecorScale = Add-SliderRow $p (Tx 'Size') 402 104 336 10 400 $pct 90 60
    $u.DecorScale.Slider.Tag = 'scale'; $u.DecorScale.Slider.Add_ValueChanged({ Set-DecorField $this.Tag ([int]$this.Value) })
    $u.DecorAlpha = Add-SliderRow $p (Tx 'Opacity') 402 140 336 10 100 $pct 90 60
    $u.DecorAlpha.Slider.Tag = 'alpha'; $u.DecorAlpha.Slider.Add_ValueChanged({ Set-DecorField $this.Tag ([int]$this.Value) })
    $u.DecorRot = Add-SliderRow $p (Tx 'Rotation') 402 176 336 -180 180 { param($v) "$v$([char]0x00B0)" } 90 60
    $u.DecorRot.Slider.Tag = 'rot'; $u.DecorRot.Slider.Add_ValueChanged({ Set-DecorField $this.Tag ([int]$this.Value) })
    # Lock belongs to the position (left); Duplicate is about the whole item (under its own line)
    $u.DecorLock = Add-Switch $p (Tx 'Lock position') 17 168 240
    $u.DecorLock.Add_CheckedChanged({ Set-DecorField 'locked' ([bool]$this.Checked) })
    [void](Add-Divider $p 22 212 336)
    $u.DecorDup = Add-Btn $p (Tx 'Duplicate') 22 228 168 34
    $u.DecorDup.Add_Click({ [void](Copy-DecorSelected) })

    # --- Look: big preview | the picture (info, replace, rename, flips, shape, border) or the text (words, font, style,
    #     alignment, colour or gradient, outline)
    $p = $u.DecorPanels[1]
    $u.DecorBig = New-Object DecorPreview; $u.DecorBig.SetBounds(22, 14, 300, 176); $u.DecorBig.MaxZoom = 1.5
    $u.DecorBig.Game = $false   # no fake game backdrop: 'Preview on screen' shows the real thing
    $p.Controls.Add($u.DecorBig)
    $u.DecorPrevBtn = Add-PrimaryBtn $p (Tx 'Preview on screen') 22 198 170 34
    $u.DecorPrevBtn.Add_Click({ if ($script:DecorPreviewId) { Stop-DecorPreview } else { Start-DecorPreview } })
    $u.DecorPrevNote = Add-Text $p (Tx 'Shows it at its real spot.') 200 198 124 34 8.5 'Muted'
    $u.DecorFontNote = Add-Text $p '' 22 234 300 18 8.5 'Muted'   # saved font not on this PC
    $u.DecorImgCtl = @()
    $u.DecorImgCap = Add-Caption $p (Tx 'Picture') 346 14 392; $u.DecorImgCtl += $u.DecorImgCap
    $u.DecorInfo = Add-Text $p '' 346 38 260 24 10 'Text' -Bold; $u.DecorImgCtl += $u.DecorInfo
    $b = Add-PrimaryBtn $p (Tx 'Replace picture') 346 68 150 34; $b.Add_Click({ [void](New-DecorPicture -Replace) }); $u.DecorImgCtl += $b
    $b = Add-Btn $p (Tx 'Rename') 504 68 110 34; $b.Add_Click({ Rename-DecorSelected }); $u.DecorImgCtl += $b
    $l = Add-Text $p (Tx 'PNG, JPG, GIF or WebP, up to 8 MB. Transparency is kept, GIFs play. FastConfig keeps its own copy.') 347 106 392 36 9.5 'Muted'; $u.DecorImgCtl += $l
    $u.DecorFlipH = Add-Btn $p (Tx 'Flip left / right') 346 144 140 32; $u.DecorFlipH.Tag = 'flipH'; $u.DecorImgCtl += $u.DecorFlipH
    $u.DecorFlipV = Add-Btn $p (Tx 'Flip up / down') 492 144 128 32; $u.DecorFlipV.Tag = 'flipV'; $u.DecorImgCtl += $u.DecorFlipV
    foreach ($bx in $u.DecorFlipH, $u.DecorFlipV) { $bx.Add_Click({ Switch-DecorFlag ([string]$this.Tag) }) }
    $u.DecorMask = New-Object Segmented; $u.DecorMask.SetBounds(346, 184, 270, 32); $u.DecorMask.Font = [Th]::H(8.5)
    foreach ($n in $script:DecorMaskNames) { [void]$u.DecorMask.Items.Add((Tx $n)) }
    $u.DecorMask.Add_SelectedChanged({ if ($script:UI.DecorMask.SelectedIndex -ge 0) { Set-DecorField 'mask' $script:DecorMasks[$script:UI.DecorMask.SelectedIndex] } })
    $p.Controls.Add($u.DecorMask); $u.DecorImgCtl += $u.DecorMask
    $u.DecorBorder = Add-SliderRow $p (Tx 'Border') 346 220 300 0 12 { param($v) if ($v -eq 0) { Tx 'None' -C decor } else { "$v px" } } 94 60   # i18n-ok
    $u.DecorBorder.Slider.Tag = 'border'; $u.DecorBorder.Slider.Add_ValueChanged({ Set-DecorField $this.Tag ([int]$this.Value) })
    $u.DecorImgCtl += @($u.DecorBorder.Label, $u.DecorBorder.Slider, $u.DecorBorder.Value)
    $u.DecorBorderCol = New-Object Swatches; $u.DecorBorderCol.SetBounds(668, 221, 68, 32)
    $u.DecorBorderCol.Colors = [Drawing.Color[]]@([Drawing.Color]::White, [Drawing.Color]::Black)
    $u.DecorBorderCol.Add_ValueChanged({ Set-DecorField 'borderColor' (ConvertFrom-Color $this.Value) })
    $p.Controls.Add($u.DecorBorderCol); $u.DecorImgCtl += $u.DecorBorderCol

    $u.DecorTxtCtl = @()
    $u.DecorTextIn = New-Object TInput; $u.DecorTextIn.SetBounds(346, 8, 392, 52); $u.DecorTextIn.Multiline = $true; $u.DecorTextIn.Placeholder = (Tx 'Your text (Enter = new line, up to 4)')
    $u.DecorTextIn.Add_TextChanged({ Set-DecorField 'text' ([string]$this.Text) })
    $p.Controls.Add($u.DecorTextIn); $u.DecorTxtCtl += $u.DecorTextIn
    $u.DecorFontBtn = Add-Btn $p 'Inter' 346 66 226 32 -NoSnap; $u.DecorFontBtn.KeepPad = $true
    $u.DecorFontBtn.Add_Click({ Show-DecorFontPicker $true })
    $u.DecorTxtCtl += $u.DecorFontBtn
    $u.DecorStyleBtns = @{}
    $x = 580
    foreach ($s in @(@('bold', 'B'), @('italic', 'I'), @('underline', 'U'))) {
        $b = Add-Btn $p $s[1] $x 66 36 32 -NoSnap; $b.Tag = $s[0]; $b.KeepPad = $true
        $b.Font = [Th]::F(10, $(switch ($s[0]) { 'bold' { [Drawing.FontStyle]::Bold } 'italic' { [Drawing.FontStyle]::Italic } default { [Drawing.FontStyle]::Underline } }))
        $b.Add_Click({ Switch-DecorFlag ([string]$this.Tag) })
        $u.DecorStyleBtns[$s[0]] = $b; $u.DecorTxtCtl += $b; $x += 40
    }
    $u.DecorAlign = New-Object Segmented; $u.DecorAlign.SetBounds(346, 104, 190, 32); $u.DecorAlign.Font = [Th]::H(8.5)
    foreach ($n in (Tx 'Left'), (Tx 'Centre'), (Tx 'Right')) { [void]$u.DecorAlign.Items.Add($n) }
    $u.DecorAlign.Add_SelectedChanged({ if ($script:UI.DecorAlign.SelectedIndex -ge 0) { Set-DecorField 'align' $script:DecorAligns[$script:UI.DecorAlign.SelectedIndex] } })
    $p.Controls.Add($u.DecorAlign); $u.DecorTxtCtl += $u.DecorAlign
    $u.DecorFillMode = New-Object Segmented; $u.DecorFillMode.SetBounds(544, 104, 194, 32); $u.DecorFillMode.Font = [Th]::H(8.5)
    foreach ($n in (Tx 'Colour'), (Tx 'Gradient')) { [void]$u.DecorFillMode.Items.Add($n) }
    $u.DecorFillMode.Add_SelectedChanged({ if ($script:UI.DecorFillMode.SelectedIndex -ge 0) { Set-DecorField 'gradient' ($script:UI.DecorFillMode.SelectedIndex -eq 1) } })
    $p.Controls.Add($u.DecorFillMode); $u.DecorTxtCtl += $u.DecorFillMode
    $u.DecorColor = New-Object Swatches; $u.DecorColor.SetBounds(346, 142, 190, 32)
    $u.DecorColor.Colors = [Drawing.Color[]]@($script:DecorColors | ForEach-Object { ConvertTo-Color $_ })
    $u.DecorColor.Add_ValueChanged({ Set-DecorField 'color' (ConvertFrom-Color $this.Value) })
    $p.Controls.Add($u.DecorColor); $u.DecorTxtCtl += $u.DecorColor
    $u.DecorColor2 = New-Object Swatches; $u.DecorColor2.SetBounds(544, 142, 194, 32)
    $u.DecorColor2.Colors = [Drawing.Color[]]@($script:DecorColors | ForEach-Object { ConvertTo-Color $_ })
    $u.DecorColor2.Add_ValueChanged({ Set-DecorField 'color2' (ConvertFrom-Color $this.Value) })
    $p.Controls.Add($u.DecorColor2); $u.DecorTxtCtl += $u.DecorColor2
    $u.DecorOutline = Add-SliderRow $p (Tx 'Outline') 346 180 300 0 8 { param($v) if ($v -eq 0) { Tx 'None' -C decor } else { "$v px" } } 94 60   # i18n-ok
    $u.DecorOutline.Slider.Tag = 'outline'; $u.DecorOutline.Slider.Add_ValueChanged({ Set-DecorField $this.Tag ([int]$this.Value) })
    $u.DecorTxtCtl += @($u.DecorOutline.Label, $u.DecorOutline.Slider, $u.DecorOutline.Value)
    $u.DecorOutCol = New-Object Swatches; $u.DecorOutCol.SetBounds(668, 181, 68, 32)
    $u.DecorOutCol.Colors = [Drawing.Color[]]@([Drawing.Color]::Black, [Drawing.Color]::White)
    $u.DecorOutCol.Add_ValueChanged({ Set-DecorField 'outlineColor' (ConvertFrom-Color $this.Value) })
    $p.Controls.Add($u.DecorOutCol); $u.DecorTxtCtl += $u.DecorOutCol
    # gradient direction: down, right, two diagonals
    $u.DecorGradDir = New-Object Segmented; $u.DecorGradDir.SetBounds(346, 218, 190, 32); $u.DecorGradDir.Font = [Th]::H(10)
    foreach ($n in @([char]0x2193, [char]0x2192, [char]0x2198, [char]0x2197)) { [void]$u.DecorGradDir.Items.Add([string]$n) }
    $u.DecorGradDir.Add_SelectedChanged({ if ($script:UI.DecorGradDir.SelectedIndex -ge 0) { Set-DecorField 'gradAngle' @(90, 0, 45, 315)[$script:UI.DecorGradDir.SelectedIndex] } })
    $p.Controls.Add($u.DecorGradDir); $u.DecorTxtCtl += $u.DecorGradDir
    # both kinds: delete
    $u.DecorDelete = Add-Btn $p (Tx 'Delete') 622 68 116 34 -Danger
    $u.DecorDelete.Add_Click({ Remove-DecorSelected })

    # font picker: over the Look tab, search + every installed family in its own typeface
    $fp = New-Object Windows.Forms.Panel; $fp.BackColor = [Th]::Card; $fp.SetBounds(0, 0, $p.Width, $p.Height); $fp.Visible = $false
    $p.Controls.Add($fp); $u.DecorFontPop = $fp
    $u.DecorFontSearch = New-Object TInput; $u.DecorFontSearch.SetBounds(22, 8, 330, 34); $u.DecorFontSearch.Placeholder = (Tx 'Search fonts')
    $u.DecorFontSearch.Add_TextChanged({ $script:UI.DecorFontList.Filter = [string]$this.Text })
    $fp.Controls.Add($u.DecorFontSearch)
    $l = Add-Text $fp (Tx 'Click a font to use it. The star keeps it on top.') 364 8 250 34 8.5 'Muted'; $l.TextAlign = 'MiddleLeft'
    $b = Add-Btn $fp (Tx 'Close') 628 8 110 34; $b.Add_Click({ Show-DecorFontPicker $false })
    $u.DecorFontList = New-Object FontPickerList; $u.DecorFontList.SetBounds(22, 50, 716, $p.Height - 56)
    $u.DecorFontList.Add_Picked({ param($s, $e) Select-DecorFont $e.Name })
    $u.DecorFontList.Add_FavToggled({ param($s, $e) Switch-DecorFontStar $e.Name })
    $fp.Controls.Add($u.DecorFontList)

    # --- Animation (simple): how it appears and how it goes away, a short pick list + a duration each
    $p = $u.DecorPanels[2]
    [void](Add-Caption $p (Tx 'When it appears') 22 10 336)
    $u.DecorEnter = New-Object Segmented; $u.DecorEnter.SetBounds(22, 32, 336, 32); $u.DecorEnter.Font = [Th]::H(8.5)
    foreach ($n in $script:DecorEnterNames) { [void]$u.DecorEnter.Items.Add((Tx $n)) }
    $u.DecorEnter.Add_SelectedChanged({ if ($script:UI.DecorEnter.SelectedIndex -ge 0) { Set-DecorField 'enter' $script:DecorEnterModes[$script:UI.DecorEnter.SelectedIndex] } })
    $p.Controls.Add($u.DecorEnter)
    $u.DecorEnterMs = Add-SliderRow $p (Tx 'Duration') 22 68 336 100 2000 { param($v) "$(Format-Num ([Math]::Round($v / 1000.0, 1)) '0.0') s" } 94 60   # i18n-ok
    $u.DecorEnterMs.Slider.Tag = 'enterMs'; $u.DecorEnterMs.Slider.Add_ValueChanged({ Set-DecorField $this.Tag ([int]([Math]::Round($this.Value / 50.0) * 50)) })
    [void](Add-Caption $p (Tx 'When it goes away') 22 120 336)
    $u.DecorExit = New-Object Segmented; $u.DecorExit.SetBounds(22, 142, 336, 32); $u.DecorExit.Font = [Th]::H(8.5)
    foreach ($n in $script:DecorExitNames) { [void]$u.DecorExit.Items.Add($n) }
    $u.DecorExit.Add_SelectedChanged({ if ($script:UI.DecorExit.SelectedIndex -ge 0) { Set-DecorField 'exit' $script:DecorExitModes[$script:UI.DecorExit.SelectedIndex] } })
    $p.Controls.Add($u.DecorExit)
    $u.DecorExitMs = Add-SliderRow $p (Tx 'Duration') 22 178 336 100 2000 { param($v) "$(Format-Num ([Math]::Round($v / 1000.0, 1)) '0.0') s" } 94 60   # i18n-ok
    $u.DecorExitMs.Slider.Tag = 'exitMs'; $u.DecorExitMs.Slider.Add_ValueChanged({ Set-DecorField $this.Tag ([int]([Math]::Round($this.Value / 50.0) * 50)) })
    [void](Add-Divider $p 380 14 1 228)
    [void](Add-Caption $p (Tx 'Slide') 402 10 336)
    $u.DecorSlide = New-Object Segmented; $u.DecorSlide.SetBounds(402, 32, 336, 32); $u.DecorSlide.Font = [Th]::H(8.5)
    foreach ($n in $script:DecorSlideNames) { [void]$u.DecorSlide.Items.Add((Tx $n)) }
    $u.DecorSlide.Add_SelectedChanged({ if ($script:UI.DecorSlide.SelectedIndex -ge 0) { Set-DecorField 'slideFrom' $script:DecorSlideModes[$script:UI.DecorSlide.SelectedIndex] } })
    $p.Controls.Add($u.DecorSlide)
    $u.DecorPlayFx = Add-Btn $p (Tx 'Play it') 402 76 120 34
    $u.DecorPlayFx.Add_Click({ Invoke-DecorPlayFx })
    [void](Add-Text $p (Tx 'Fade, slide and pop. Looping effects (pulse, float, rainbow) are under Advanced.') 402 120 336 40 8.5 'Muted')

    # --- Advanced: looping effect, live text / GIF speed and tint | background pill, spacing, soft shadow
    $p = $u.DecorPanels[3]
    [void](Add-Caption $p (Tx 'While on screen') 22 10 336)
    $u.DecorIdle = New-Object Segmented; $u.DecorIdle.SetBounds(22, 32, 336, 32); $u.DecorIdle.Font = [Th]::H(8.5)
    foreach ($n in $script:DecorIdleNames) { [void]$u.DecorIdle.Items.Add((Tx $n)) }
    $u.DecorIdle.Add_SelectedChanged({ if ($script:UI.DecorIdle.SelectedIndex -ge 0) { Set-DecorField 'idle' $script:DecorIdleModes[$script:UI.DecorIdle.SelectedIndex] } })
    $p.Controls.Add($u.DecorIdle)
    $u.DecorFxTxt = @(); $u.DecorFxImg = @()
    # rainbow (shown instead of Live text / GIF speed + tint while the effect is Rainbow)
    $u.DecorRbCtl = @()
    $cap = Add-Caption $p (Tx 'Rainbow') 22 74 336; $u.DecorRbCtl += $cap
    $u.DecorRbSpeed = Add-SliderRow $p (Tx 'Speed') 22 96 336 10 400 { param($v) "$v%" } 94 60
    $u.DecorRbSpeed.Slider.Tag = 'rainbowSpeed'; $u.DecorRbSpeed.Slider.Add_ValueChanged({ Set-DecorField $this.Tag ([int]$this.Value) })
    $u.DecorRbSat = Add-SliderRow $p (Tx 'Colours') 22 128 336 0 100 { param($v) "$v%" } 94 60
    $u.DecorRbSat.Slider.Tag = 'rainbowSat'; $u.DecorRbSat.Slider.Add_ValueChanged({ Set-DecorField $this.Tag ([int]$this.Value) })
    $u.DecorRbSpread = Add-SliderRow $p (Tx 'Per letter') 22 160 336 0 100 { param($v) if ($v -eq 0) { (Tx 'Same') } else { "$v%" } } 94 60
    $u.DecorRbSpread.Slider.Tag = 'rainbowSpread'; $u.DecorRbSpread.Slider.Add_ValueChanged({ Set-DecorField $this.Tag ([int]$this.Value) })
    $u.DecorRbSync = Add-Switch $p (Tx 'Same rainbow clock as other items') 17 194 346
    $u.DecorRbSync.Add_CheckedChanged({ Set-DecorField 'rainbowSync' ([bool]$this.Checked) })
    foreach ($row in $u.DecorRbSpeed, $u.DecorRbSat, $u.DecorRbSpread) { $u.DecorRbCtl += @($row.Label, $row.Slider, $row.Value) }
    $u.DecorRbCtl += $u.DecorRbSync
    foreach ($rbc in $u.DecorRbCtl) { $rbc.Visible = $false }   # not $c: it is the card below
    $cap = Add-Caption $p (Tx 'Live text') 22 74 336; $u.DecorFxTxt += $cap
    # seven choices do not fit a segmented strip: a list (Off, Clock, Session, FPS, Ping, Stopwatch, Countdown)
    # FPS / Ping read the Stats feature: not offered while it is hidden (V1)
    $script:DecorLiveUi = @(for ($k = 0; $k -lt $script:DecorLiveModes.Count; $k++) { if (-not ((@('fps', 'ping') -contains $script:DecorLiveModes[$k]) -and (Test-V2Hidden 'stats'))) { $k } })
    $u.DecorLive = Add-Combo $p @($script:DecorLiveUi | ForEach-Object { Tx $script:DecorLiveNames[$_] -C decor }) 22 94 336; $u.DecorLive.Height = 32
    $u.DecorLive.Add_SelectionChangeCommitted({ if ($script:UI.DecorLive.SelectedIndex -ge 0) { Set-DecorField 'live' $script:DecorLiveModes[$script:DecorLiveUi[$script:UI.DecorLive.SelectedIndex]] } })
    $u.DecorFxTxt += $u.DecorLive
    # countdown length, snapped to 5 s; only shown for 'Countdown'
    $u.DecorLiveSecs = Add-SliderRow $p (Tx 'Counts down from') 22 130 336 5 1800 { param($v) $v = [int]$v; if ($v -ge 3600) { '{0}:{1:00}:{2:00}' -f [Math]::Floor($v / 3600), ([Math]::Floor($v / 60) % 60), ($v % 60) } else { '{0}:{1:00}' -f [Math]::Floor($v / 60), ($v % 60) } } 130 64   # i18n-ok
    $u.DecorLiveSecs.Slider.Tag = 'liveSecs'; $u.DecorLiveSecs.Slider.Add_ValueChanged({ Set-DecorField $this.Tag ([int]([Math]::Max(5, [Math]::Round($this.Value / 5.0) * 5))) })
    $u.DecorFxTxt += @($u.DecorLiveSecs.Label, $u.DecorLiveSecs.Slider, $u.DecorLiveSecs.Value)
    $u.DecorLiveNote = Add-Text $p '' 23 132 336 36 8.5 'Muted'; $u.DecorFxTxt += $u.DecorLiveNote
    $u.DecorGif = Add-SliderRow $p (Tx 'GIF speed') 22 78 336 25 400 { param($v) "$v%" } 94 60
    $u.DecorGif.Slider.Tag = 'gifSpeed'; $u.DecorGif.Slider.Add_ValueChanged({ Set-DecorField $this.Tag ([int]$this.Value) })
    $u.DecorFxImg += @($u.DecorGif.Label, $u.DecorGif.Slider, $u.DecorGif.Value)
    $l = Add-Text $p (Tx 'Tint') 23 116 80 32 9.5 'Text'; $l.TextAlign = 'MiddleLeft'; $u.DecorFxImg += $l
    $u.DecorTint = New-Object Swatches; $u.DecorTint.SetBounds(116, 116, 242, 32)
    $u.DecorTint.Colors = [Drawing.Color[]]@($script:DecorColors | ForEach-Object { ConvertTo-Color $_ })
    $u.DecorTint.Add_ValueChanged({ Set-DecorField 'tint' (ConvertFrom-Color $this.Value) })
    $p.Controls.Add($u.DecorTint); $u.DecorFxImg += $u.DecorTint
    $u.DecorTintAmt = Add-SliderRow $p (Tx 'Tint strength') 22 152 336 0 100 { param($v) if ($v -eq 0) { Tx 'Off' -C fade } else { "$v%" } } 94 60
    $u.DecorTintAmt.Slider.Tag = 'tintAmt'; $u.DecorTintAmt.Slider.Add_ValueChanged({ Set-DecorField $this.Tag ([int]$this.Value) })
    $u.DecorFxImg += @($u.DecorTintAmt.Label, $u.DecorTintAmt.Slider, $u.DecorTintAmt.Value)
    [void](Add-Divider $p 380 14 1 228)
    $cap = Add-Caption $p (Tx 'Background') 402 10 336; $u.DecorFxTxt += $cap
    $u.DecorPill = Add-Switch $p (Tx 'Flat pill') 402 34 160
    $u.DecorPill.Add_CheckedChanged({ Set-DecorField 'pill' ([bool]$this.Checked) }); $u.DecorFxTxt += $u.DecorPill
    $u.DecorPillCol = New-Object Swatches; $u.DecorPillCol.SetBounds(570, 32, 168, 32)
    $u.DecorPillCol.Colors = [Drawing.Color[]]@('#0E0E11', '#FFFFFF', '#FF3B5C', '#FFD60A', '#00D9FF', '#A66BFF' | ForEach-Object { ConvertTo-Color $_ })
    $u.DecorPillCol.Add_ValueChanged({ Set-DecorField 'pillColor' (ConvertFrom-Color $this.Value) })
    $p.Controls.Add($u.DecorPillCol); $u.DecorFxTxt += $u.DecorPillCol
    $u.DecorPillAlpha = Add-SliderRow $p (Tx 'Opacity') 402 70 336 10 100 { param($v) "$v%" } 94 60
    $u.DecorPillAlpha.Slider.Tag = 'pillAlpha'; $u.DecorPillAlpha.Slider.Add_ValueChanged({ Set-DecorField $this.Tag ([int]$this.Value) })
    $u.DecorPillRad = Add-SliderRow $p (Tx 'Roundness') 402 104 336 0 40 { param($v) "$v px" } 94 60   # i18n-ok
    $u.DecorPillRad.Slider.Tag = 'pillRadius'; $u.DecorPillRad.Slider.Add_ValueChanged({ Set-DecorField $this.Tag ([int]$this.Value) })
    $u.DecorFxTxt += @($u.DecorPillAlpha.Label, $u.DecorPillAlpha.Slider, $u.DecorPillAlpha.Value, $u.DecorPillRad.Label, $u.DecorPillRad.Slider, $u.DecorPillRad.Value)
    $u.DecorSpacing = Add-SliderRow $p (Tx 'Letters') 402 142 336 -4 40 { param($v) "$v px" } 94 60   # i18n-ok
    $u.DecorSpacing.Slider.Tag = 'spacing'; $u.DecorSpacing.Slider.Add_ValueChanged({ Set-DecorField $this.Tag ([int]$this.Value) })
    $u.DecorLines = Add-SliderRow $p (Tx 'Lines') 402 176 336 60 250 { param($v) "$v%" } 94 60
    $u.DecorLines.Slider.Tag = 'lineSpacing'; $u.DecorLines.Slider.Add_ValueChanged({ Set-DecorField $this.Tag ([int]$this.Value) })
    $u.DecorFxTxt += @($u.DecorSpacing.Label, $u.DecorSpacing.Slider, $u.DecorSpacing.Value, $u.DecorLines.Label, $u.DecorLines.Slider, $u.DecorLines.Value)
    $u.DecorSoft = Add-Switch $p (Tx 'Soft shadow') 402 214 180
    $u.DecorSoft.Add_CheckedChanged({ Set-DecorField 'shadow' ([bool]$this.Checked) })

    # nothing yet: two big ways to start
    $e = New-Object Windows.Forms.Panel; $e.BackColor = [Th]::Card; $e.SetBounds(1, 1, $u.DecorCard.Width - 2, $u.DecorCard.Height - 2); $u.DecorCard.Controls.Add($e)
    # the shared empty state (docs\REVIEW-v1-beauty.md 26-27): while there is no item the "New" tile is hidden and this
    # card takes its place (Sync-DecorUi), so adding is offered once
    $art = New-Object EmptyArt; $art.Icon = 'decor'; $art.SetBounds(343, 140, 72, 72); $art.BackColor = [Th]::Card; $e.Controls.Add($art)
    $l = Add-Text $e (Tx 'No items yet') 0 224 758 30 13 'Text' -Bold; $l.TextAlign = 'MiddleCenter'; $l.Font = [Th]::H(13)
    $l = Add-Text $e (Tx 'Drop a logo, a GIF, a short video or a line of text over your game.') 0 256 758 22 9.5 'Muted'; $l.TextAlign = 'MiddleCenter'
    $b = Add-PrimaryBtn $e (Tx 'Add picture or video') 219 300 176 36; $b.Add_Click({ [void](New-DecorPicture) }); $u.DecorEmptyPic = $b
    $b = Add-Btn $e (Tx 'Add text') 405 300 136 36; $b.Add_Click({ [void](New-DecorText) }); $u.DecorEmptyText = $b
    $u.DecorEmpty = $e
    $e.BringToFront()

    Register-DecorTick
    if (-not $script:Headless -and ('FontCatalog' -as [type])) { [FontCatalog]::Warm() }   # installed fonts listed in the background
    Sync-DecorUi
}

function Show-DecorTab {
    $u = $script:UI
    if (-not $u.DecorPanels) { return }
    for ($i = 0; $i -lt $u.DecorPanels.Count; $i++) { $u.DecorPanels[$i].Visible = ($i -eq $script:DecorTab) }
    if ($u.DecorTabs.SelectedIndex -ne $script:DecorTab) { $u.DecorTabs.SetSelectedSilently($script:DecorTab) }
    if ($script:DecorTab -eq 1) { $u.DecorBig.Sync() }
}
function Select-DecorItem([string]$Id) {
    if ($script:DecorSel -eq $Id) { return }
    $script:DecorSel = $Id
    Sync-DecorUi
    if ($script:DecorEdit) { Update-DecorWindows }
}
function Get-DecorTileKeys {
    $k = @(Get-DecorList | ForEach-Object { [string]$_.id })
    if ($k.Count -lt $script:DecorMax) { $k += 'new' }
    return $k
}
function Show-DecorTilePageOf([string]$Id) {
    $i = [Array]::IndexOf(@(Get-DecorTileKeys), $Id)
    if ($i -ge 0) { $script:DecorTilePage = [int][Math]::Floor($i / 6) }
}

# ---------- Sync (settings -> page) ----------
function Sync-DecorTiles {
    $u = $script:UI
    if (-not $u.DecorTiles) { return }
    $list = @(Get-DecorList)
    $keys = @(Get-DecorTileKeys); $per = 6
    $pages = [Math]::Max(1, [int][Math]::Ceiling($keys.Count / $per))
    $script:DecorTilePage = [Math]::Max(0, [Math]::Min($pages - 1, $script:DecorTilePage))
    $was = $script:Loading; $script:Loading = $true
    try {
        for ($i = 0; $i -lt $u.DecorTiles.Count; $i++) {
            $t = $u.DecorTiles[$i]
            if ($i -ge $list.Count) { $t.Tile.Visible = $false; $t.Tile.Tag = $null; $t.Preview.R = $null; continue }
            $it = $list[$i]; $id = [string]$it.id
            foreach ($c in $t.Tile, $t.Preview, $t.Name, $t.State, $t.Switch) { $c.Tag = $id }
            $t.Name.Text = Get-DecorDisplayName $it
            if ($t.Switch.Checked -ne [bool]$it.on) { $t.Switch.Checked = [bool]$it.on }
            [void](Sync-DecorRenderer $it)
            $r = $script:DecorR[$id]
            if (-not [object]::ReferenceEquals($t.Preview.R, $r)) { $t.Preview.R = $r } else { $t.Preview.Invalidate() }
            $t.Tile.Selected = ($id -eq $script:DecorSel)
        }
    } finally { $script:Loading = $was }
    $show = @{}
    for ($i = $script:DecorTilePage * $per; $i -lt [Math]::Min($keys.Count, ($script:DecorTilePage + 1) * $per); $i++) {
        $tile = if ($keys[$i] -eq 'new') { $u.DecorNewTile } else { $u.DecorTiles[$i].Tile }
        $tile.SetBounds(40 + ($i % $per) * 128, 96, 118, 168); $show[$tile] = $true
    }
    foreach ($tile in @($u.DecorTiles | ForEach-Object { $_.Tile }) + $u.DecorNewTile) { $tile.Visible = $show.ContainsKey($tile) }
    $u.DecorPrev.Visible = ($pages -gt 1); $u.DecorNext.Visible = ($pages -gt 1)
    $u.DecorPrev.Enabled = ($script:DecorTilePage -gt 0); $u.DecorNext.Enabled = ($script:DecorTilePage -lt $pages - 1)
    $u.DecorPrev.Invalidate(); $u.DecorNext.Invalidate()
    $u.DecorCount.Text = if ($list.Count) { Tx '{0} of {1}' $list.Count $script:DecorMax } else { '' }
    # several pages: the arrows sit around the count
    if ($pages -gt 1) { $u.DecorCount.SetBounds(610, 33, 60, 22); $u.DecorCount.TextAlign = 'MiddleCenter' } else { $u.DecorCount.SetBounds(560, 33, 140, 22); $u.DecorCount.TextAlign = 'MiddleRight' }
    Sync-DecorTileStates
}
function Sync-DecorTileStates {
    $u = $script:UI
    if (-not $u -or -not $u.DecorTiles) { return }
    $list = @(Get-DecorList)
    Sync-DecorOnlyUi
    for ($i = 0; $i -lt [Math]::Min($list.Count, $u.DecorTiles.Count); $i++) {
        $t = $u.DecorTiles[$i]; $it = $list[$i]
        $s = Get-DecorStateOf $it
        $t.State.Text = switch ($s) { 'Waiting' { Tx 'Waiting' } 'Hotkey' { Tx 'Shortcut' } default { '' } }   # the switch says on / off
        $t.State.ForeColor = [Th]::Muted
        $dim = if ($s -eq 'Off') { 0.75 } elseif ($s -ne 'Shown') { 0.3 } else { 0 }
        if ($t.Preview.Dim -ne $dim) { $t.Preview.Dim = $dim; $t.Preview.Invalidate() }
    }
}
# Header 'Only while playing': on when no item shows all the time and at least one waits for a game. Hidden with no item.
function Test-DecorOnlyPlaying {
    $l = @(Get-DecorList)
    return (@($l | Where-Object { [string]$_.show -eq 'playing' }).Count -gt 0 -and @($l | Where-Object { [string]$_.show -eq 'always' }).Count -eq 0)
}
function Sync-DecorOnlyUi {
    $u = $script:UI
    if (-not $u.DecorOnly) { return }
    $u.DecorOnly.Visible = (@(Get-DecorList).Count -gt 0)
    $was = $script:Loading; $script:Loading = $true
    try { $u.DecorOnly.Checked = [bool](Test-DecorOnlyPlaying) } finally { $script:Loading = $was }
}
function Set-DecorOnlyPlaying([bool]$On) {
    $from = if ($On) { 'always' } else { 'playing' }; $to = if ($On) { 'playing' } else { 'always' }
    $list = @(Get-DecorList)
    foreach ($it in $list) { if ([string]$it.show -eq $from) { $it.show = $to } }
    Set-DecorList $list
    Update-DecorWindows
    Sync-DecorUi
}
function Sync-DecorMoveUi {
    $u = $script:UI
    if (-not $u -or -not $u.DecorMoveBtn) { return }
    $u.DecorMoveBtn.Text = if ($script:DecorEdit) { (Tx 'Done') } else { (Tx 'Move on screen') }
    $u.DecorMoveBtn.Invalidate()
    $u.DecorMoveHelp.Text = if ($script:DecorEdit) { (Tx 'Enter saves') + " $([char]0x00B7) " + (Tx 'Esc undoes') } else { Tx 'Drag it on your screen.' }   # i18n-ok
    Sync-DecorMoveKeys
}
function Sync-DecorPlaceUi {
    $u = $script:UI
    if (-not $u -or -not $u.DecorX) { return }
    $it = Get-DecorSelected
    if (-not $it) { return }
    $was = $script:Loading; $script:Loading = $true
    try {
        Set-SliderRow $u.DecorX ([int]$it.x); Set-SliderRow $u.DecorY ([int]$it.y)
        if ($u.DecorPxX) {   # exact pixels, unless the user is typing in that box
            $s = Get-DecorPixelSpot $it
            if (-not $u.DecorPxX.ContainsFocus -and $u.DecorPxX.Text -ne [string]$s.X) { $u.DecorPxX.Text = [string]$s.X }
            if (-not $u.DecorPxY.ContainsFocus -and $u.DecorPxY.Text -ne [string]$s.Y) { $u.DecorPxY.Text = [string]$s.Y }
        }
    } finally { $script:Loading = $was }
}
# Look / Effects controls that follow other choices: the toggle buttons, the font name (and a note when that font is not
# on this PC), what the gradient / pill / tint / border / live text need, and the lock on the position controls.
function Sync-DecorLookUi {
    $u = $script:UI
    if (-not $u -or -not $u.DecorFontBtn) { return }
    $it = Get-DecorSelected
    if (-not $it) { return }
    $v = { param($n, $d) $q = $it.PSObject.Properties[$n]; if ($q -and $null -ne $q.Value) { $q.Value } else { $d } }
    $isImg = ($it.kind -eq 'image')
    foreach ($k in @($u.DecorStyleBtns.Keys)) { $b = $u.DecorStyleBtns[$k]; $on = [bool](& $v $k $false); if ($b.Primary -ne $on) { $b.Primary = $on; $b.Invalidate() } }
    foreach ($b in $u.DecorFlipH, $u.DecorFlipV) { $on = [bool](& $v ([string]$b.Tag) $false); if ($b.Primary -ne $on) { $b.Primary = $on; $b.Invalidate() } }
    $font = [string]$it.font
    $u.DecorFontBtn.Text = (Tx 'Font: {0}' $font); $u.DecorFontBtn.Invalidate()
    $missing = (-not $isImg) -and ('FontCatalog' -as [type]) -and -not [FontCatalog]::Has($font)
    $u.DecorFontNote.Text = if ($missing) { Tx '{0} is not on this PC: shown in Inter.' $font } else { '' }
    $u.DecorFontNote.Visible = [bool]$missing
    if (-not $isImg) {
        $grad = [bool](& $v 'gradient' $false)
        $u.DecorColor2.Visible = $grad; $u.DecorGradDir.Visible = $grad
        $pill = [bool](& $v 'pill' $false)
        foreach ($c in $u.DecorPillCol, $u.DecorPillAlpha.Slider, $u.DecorPillRad.Slider) { $c.Enabled = $pill; $c.Invalidate() }
        $lv = [string](& $v 'live' 'none')
        $cd = ($lv -eq 'countdown')
        foreach ($c in $u.DecorLiveSecs.Label, $u.DecorLiveSecs.Slider, $u.DecorLiveSecs.Value) { $c.Visible = $cd }
        $u.DecorLiveNote.Top = if ($cd) { 172 } else { 132 }
        $u.DecorLiveNote.Text = switch ($lv) {
            'fps' { (Tx 'Needs Real FPS in Stats. Type {} in your text to place the value.') }
            'ping' { (Tx 'Pings the Stats server while it is on screen. Type {} to place the value.') }
            'none' { (Tx 'Your text stays as you typed it.') }
            'stopwatch' { (Tx 'Starts each time it appears. Type {} to place the time, e.g. "Run {}".') }
            'countdown' { (Tx 'Starts each time it appears. With Shortcut, the key starts it. Type {} to place the time.') }
            default { (Tx 'Type {} in your text to place the value, e.g. "Session {}".') }
        }
    } else {
        $u.DecorBorderCol.Enabled = ([int](& $v 'border' 0) -gt 0); $u.DecorBorderCol.Invalidate()
        $anim = [int]$it.frames -gt 1
        foreach ($c in $u.DecorGif.Label, $u.DecorGif.Slider, $u.DecorGif.Value) { $c.Enabled = $anim }
    }
    # Rainbow replaces the left column of Advanced (Live text / GIF speed and tint) while it is the looping effect
    $rb = ([string](& $v 'idle' 'none') -eq 'rainbow')
    $left = if ($isImg) { @($u.DecorFxImg) } else { @($u.DecorFxTxt | Where-Object { $_ -eq $u.DecorLive -or $_ -eq $u.DecorLiveNote -or $_ -eq $u.DecorLiveSecs.Label -or $_ -eq $u.DecorLiveSecs.Slider -or $_ -eq $u.DecorLiveSecs.Value -or ($_ -is [Windows.Forms.Label] -and $_.Text -eq 'Live text') }) }
    if ($rb) { foreach ($c in $left) { $c.Visible = $false } } else { foreach ($c in $left) { $c.Visible = $true } }
    foreach ($c in $u.DecorRbCtl) { $c.Visible = $rb }
    if (-not $isImg -and -not $rb) { $cdOn = ([string](& $v 'live' 'none') -eq 'countdown'); foreach ($c in $u.DecorLiveSecs.Label, $u.DecorLiveSecs.Slider, $u.DecorLiveSecs.Value) { $c.Visible = $cdOn } }   # the length only exists for Countdown
    if ($rb -and $isImg) { foreach ($c in $u.DecorRbSat.Label, $u.DecorRbSat.Slider, $u.DecorRbSat.Value, $u.DecorRbSpread.Label, $u.DecorRbSpread.Slider, $u.DecorRbSpread.Value) { $c.Visible = $false } }
    $was2 = $script:Loading; $script:Loading = $true
    try {
        Set-SliderRow $u.DecorRbSpeed ([int](& $v 'rainbowSpeed' 100)); Set-SliderRow $u.DecorRbSat ([int](& $v 'rainbowSat' 100)); Set-SliderRow $u.DecorRbSpread ([int](& $v 'rainbowSpread' 0))
        $u.DecorRbSync.Checked = [bool](& $v 'rainbowSync' $false); $u.DecorRbSync.Invalidate()
    } finally { $script:Loading = $was2 }
    $lock = [bool](& $v 'locked' $false)
    foreach ($c in $u.DecorX.Slider, $u.DecorY.Slider, $u.DecorPxX, $u.DecorPxY) { if ($c) { $c.Enabled = -not $lock } }
}
function Sync-DecorShowNote {
    $u = $script:UI
    if (-not $u -or -not $u.DecorShowNote) { return }
    $it = Get-DecorSelected
    if (-not $it) { return }
    $hk = Get-HotkeyBinding (Get-DecorHotkeyKey $it.id)
    $u.DecorShowNote.Text = switch ([string]$it.show) {
        'playing' { (Tx 'Only while playing') }
        'hotkey' { if ($hk) { Tx 'Hidden until you press {0}.' (Format-HotkeyLabel $hk) } else { Tx 'Set a shortcut above, then press it to show or hide.' } }
        default { if ($hk) { Tx 'Always there. {0} switches it on or off.' (Format-HotkeyLabel $hk) } else { Tx 'Always there while its switch is on.' } }
    }
}
function Sync-DecorUi {
    $u = $script:UI
    if (-not $u -or -not $u.DecorCard) { return }
    Sync-DecorTiles
    $it = Get-DecorSelected
    $has = [bool]$it
    $u.DecorEmpty.Visible = -not $has
    $none = @(Get-DecorList).Count -eq 0   # no item at all: the empty card fills the page, no "New" tile above it
    $u.DecorNewTile.Visible = $u.DecorNewTile.Visible -and -not $none
    $ct = if ($none) { 96 } else { 280 }; $chh = if ($none) { 544 } else { 360 }
    if ($u.DecorCard.Top -ne $ct -or $u.DecorCard.Height -ne $chh) { $u.DecorCard.SetBounds(40, $ct, 760, $chh); $u.DecorEmpty.Size = New-Object Drawing.Size(758, ($chh - 2)) }
    foreach ($c in $u.DecorName, $u.DecorHkLabel, $u.DecorHk, $u.DecorTabs, $u.DecorDiv) { $c.Visible = $has }
    if (-not $has) { foreach ($p in $u.DecorPanels) { $p.Visible = $false }; Sync-DecorMoveUi; return }
    foreach ($t in $u.DecorTiles) { $t.Tile.Selected = ([string]$t.Tile.Tag -eq [string]$it.id) }
    $isImg = ($it.kind -eq 'image')
    $was = $script:Loading; $script:Loading = $true
    try {
        $u.DecorName.Text = Get-DecorDisplayName $it
        $hk = Get-DecorHotkeyKey $it.id
        $script:HotkeyDefs[$hk] = "$(Get-DecorDisplayName $it) (Decor)"   # conflict / saved messages name the item   # i18n-ok
        $u.DecorHk.Tag = $hk; $u.DecorHk.Value = Get-HotkeyBinding $hk
        $u.DecorShow.SetSelectedSilently([Math]::Max(0, [Array]::IndexOf($script:DecorShowModes, [string]$it.show)))
        Set-SliderRow $u.DecorX ([int]$it.x); Set-SliderRow $u.DecorY ([int]$it.y)
        Set-SliderRow $u.DecorScale ([int]$it.scale); Set-SliderRow $u.DecorAlpha ([int]$it.alpha); Set-SliderRow $u.DecorRot ([int]$it.rot)
        foreach ($c in $u.DecorImgCtl) { $c.Visible = $isImg }
        foreach ($c in $u.DecorTxtCtl) { $c.Visible = -not $isImg }
        foreach ($c in $u.DecorFxImg) { $c.Visible = $isImg }
        foreach ($c in $u.DecorFxTxt) { $c.Visible = -not $isImg }
        $u.DecorFontPop.Visible = $false
        $u.DecorDelete.SetBounds($(if ($isImg) { 622 } else { 628 }), $(if ($isImg) { 68 } else { 218 }), $(if ($isImg) { 116 } else { 110 }), $(if ($isImg) { 34 } else { 32 }))
        $v = { param($n, $d) $q = $it.PSObject.Properties[$n]; if ($q -and $null -ne $q.Value) { $q.Value } else { $d } }
        $u.DecorEnter.SetSelectedSilently([Math]::Max(0, [Array]::IndexOf($script:DecorEnterModes, [string](& $v 'enter' 'none'))))
        $u.DecorExit.SetSelectedSilently([Math]::Max(0, [Array]::IndexOf($script:DecorExitModes, [string](& $v 'exit' 'none'))))
        $u.DecorSlide.SetSelectedSilently([Math]::Max(0, [Array]::IndexOf($script:DecorSlideModes, [string](& $v 'slideFrom' 'bottom'))))
        Set-SliderRow $u.DecorEnterMs ([int](& $v 'enterMs' 450)); Set-SliderRow $u.DecorExitMs ([int](& $v 'exitMs' 350))
        $u.DecorIdle.SetSelectedSilently([Math]::Max(0, [Array]::IndexOf($script:DecorIdleModes, [string](& $v 'idle' 'none'))))
        $u.DecorSoft.Checked = [bool](& $v 'shadow' $false); $u.DecorSoft.Invalidate()
        $u.DecorLock.Checked = [bool](& $v 'locked' $false); $u.DecorLock.Invalidate()
        if ($isImg) {
            $u.DecorInfo.Text = Get-DecorInfo $it
            $u.DecorMask.SetSelectedSilently([Math]::Max(0, [Array]::IndexOf($script:DecorMasks, [string](& $v 'mask' 'none'))))
            Set-SliderRow $u.DecorBorder ([int](& $v 'border' 0)); $u.DecorBorderCol.Value = ConvertTo-Color (& $v 'borderColor' '#FFFFFF')
            Set-SliderRow $u.DecorGif ([int](& $v 'gifSpeed' 100))
            $u.DecorTint.Value = ConvertTo-Color (& $v 'tint' '#FF3B5C'); Set-SliderRow $u.DecorTintAmt ([int](& $v 'tintAmt' 0))
        } else {
            if ($u.DecorTextIn.Text.Replace("`r`n", "`n") -ne [string]$it.text -and -not $u.DecorTextIn.ContainsFocus) { $u.DecorTextIn.Text = ([string]$it.text).Replace("`n", "`r`n") }
            $u.DecorAlign.SetSelectedSilently([Math]::Max(0, [Array]::IndexOf($script:DecorAligns, [string](& $v 'align' 'center'))))
            $u.DecorFillMode.SetSelectedSilently($(if ([bool](& $v 'gradient' $false)) { 1 } else { 0 }))
            $u.DecorColor.Value = ConvertTo-Color $it.color
            $u.DecorColor2.Value = ConvertTo-Color (& $v 'color2' '#00D9FF')
            $u.DecorGradDir.SetSelectedSilently([Math]::Max(0, [Array]::IndexOf(@(90, 0, 45, 315), [int](& $v 'gradAngle' 90))))
            Set-SliderRow $u.DecorOutline ([int]$it.outline)
            $u.DecorOutCol.Value = ConvertTo-Color $it.outlineColor
            $u.DecorOutCol.Enabled = ([int]$it.outline -gt 0)
            $u.DecorLive.SelectedIndex = [Math]::Max(0, [Array]::IndexOf([int[]]$script:DecorLiveUi, [int][Array]::IndexOf($script:DecorLiveModes, [string](& $v 'live' 'none'))))
            Set-SliderRow $u.DecorLiveSecs ([Math]::Min(1800, [int](& $v 'liveSecs' 300)))
            $u.DecorPill.Checked = [bool](& $v 'pill' $false); $u.DecorPill.Invalidate()
            $u.DecorPillCol.Value = ConvertTo-Color (& $v 'pillColor' '#0E0E11')
            Set-SliderRow $u.DecorPillAlpha ([int](& $v 'pillAlpha' 70)); Set-SliderRow $u.DecorPillRad ([int](& $v 'pillRadius' 12))
            Set-SliderRow $u.DecorSpacing ([int](& $v 'spacing' 0)); Set-SliderRow $u.DecorLines ([int](& $v 'lineSpacing' 100))
        }
        Sync-DecorLookUi
        [void](Sync-DecorRenderer $it)
        $r = $script:DecorR[[string]$it.id]
        if (-not [object]::ReferenceEquals($u.DecorBig.R, $r)) { $u.DecorBig.R = $r } else { $u.DecorBig.Invalidate() }
        $u.DecorBig.Dim = if ($it.on) { 0 } else { 0.5 }
    } finally { $script:Loading = $was }
    Sync-DecorPlaceUi
    Sync-DecorShowNote
    Sync-DecorMoveUi
    Sync-DecorPreviewUi
    Show-DecorTab
}

# ---------- -Shots: the page empty, with items (Basics, Look of a picture and of a text), and how they look on a game ----------
# Test pictures are drawn here (never downloaded); nothing is ever shown on the real screen.
# Animated GIF from bitmaps (System.Drawing writes one frame per file: the frames are joined here, each with its own
# colour table and a delay in 1/100 s, looping forever). Used by -Shots and tests\DecorTests.ps1.
function New-DecorTestGif([Drawing.Bitmap[]]$Frames, [int]$DelayCs, [string]$Path) {
    $out = New-Object IO.MemoryStream
    $w = $Frames[0].Width; $h = $Frames[0].Height
    $head = [byte[]](0x47, 0x49, 0x46, 0x38, 0x39, 0x61, ($w -band 255), ($w -shr 8), ($h -band 255), ($h -shr 8), 0x70, 0, 0)   # GIF89a, no global table
    $out.Write($head, 0, $head.Length)
    $loop = [byte[]](@(0x21, 0xFF, 0x0B) + [Text.Encoding]::ASCII.GetBytes('NETSCAPE2.0') + @(3, 1, 0, 0, 0))
    $out.Write($loop, 0, $loop.Length)
    foreach ($f in $Frames) {
        $ms = New-Object IO.MemoryStream; $f.Save($ms, [Drawing.Imaging.ImageFormat]::Gif); $b = $ms.ToArray(); $ms.Dispose()
        $flags = $b[10]; $p = 13; $gn = 0
        if ($flags -band 0x80) { $gn = 3 * [int][Math]::Pow(2, ($flags -band 7) + 1); $p += $gn }
        while ($b[$p] -eq 0x21) { $p += 2; while ($b[$p] -ne 0) { $p += $b[$p] + 1 }; $p++ }   # extensions of the single frame: dropped
        $gce = [byte[]](0x21, 0xF9, 4, 4, ($DelayCs -band 255), ($DelayCs -shr 8), 0, 0)
        $out.Write($gce, 0, $gce.Length)
        $desc = New-Object byte[] 10; [Array]::Copy($b, $p, $desc, 0, 10); $p += 10
        $useGlobal = (-not ($desc[9] -band 0x80)) -and $gn
        if ($useGlobal) { $desc[9] = [byte](($desc[9] -band 0x40) -bor 0x80 -bor ($flags -band 7)) }
        $out.Write($desc, 0, 10)
        if ($useGlobal) { $out.Write($b, 13, $gn) }   # the frame's global table becomes its local table
        elseif ($desc[9] -band 0x80) { $ln = 3 * [int][Math]::Pow(2, ($desc[9] -band 7) + 1); $out.Write($b, $p, $ln); $p += $ln }
        $q = $p + 1; while ($b[$q] -ne 0) { $q += $b[$q] + 1 }; $q++
        $out.Write($b, $p, $q - $p)
    }
    $out.WriteByte(0x3B)
    [IO.File]::WriteAllBytes($Path, $out.ToArray()); $out.Dispose()
}
function New-DecorTestPictures([string]$Dir) {
    New-Item -ItemType Directory -Force -Path $Dir | Out-Null
    # PNG with transparency: a rounded badge
    $b = New-Object Drawing.Bitmap 256, 256, ([Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [Drawing.Graphics]::FromImage($b); $g.SmoothingMode = 'AntiAlias'; $g.Clear([Drawing.Color]::Transparent)
    $br = New-Object Drawing.Drawing2D.LinearGradientBrush((New-Object Drawing.Rectangle 0, 0, 256, 256), [Drawing.Color]::FromArgb(255, 255, 59, 92), [Drawing.Color]::FromArgb(255, 166, 107, 255), 45)
    $g.FillEllipse($br, 16, 16, 224, 224); $br.Dispose()
    $f = New-Object Drawing.Font('Arial Black', 64, [Drawing.FontStyle]::Bold, [Drawing.GraphicsUnit]::Pixel)
    $sf = New-Object Drawing.StringFormat; $sf.Alignment = 'Center'; $sf.LineAlignment = 'Center'
    $g.DrawString('GG', $f, [Drawing.Brushes]::White, (New-Object Drawing.RectangleF 0, 0, 256, 256), $sf); $f.Dispose(); $g.Dispose()
    $png = Join-Path $Dir 'badge.png'; $b.Save($png, [Drawing.Imaging.ImageFormat]::Png); $b.Dispose()
    # animated GIF: a spinning arc, 12 frames
    $gif = Join-Path $Dir 'spinner.gif'
    try {
        $frames = @(for ($i = 0; $i -lt 12; $i++) {
            $fb = New-Object Drawing.Bitmap 160, 160
            $g = [Drawing.Graphics]::FromImage($fb); $g.SmoothingMode = 'AntiAlias'; $g.Clear([Drawing.Color]::FromArgb(255, 20, 20, 24))
            $pen = New-Object Drawing.Pen([Drawing.Color]::FromArgb(255, 0, 217, 255), 14); $pen.StartCap = 'Round'; $pen.EndCap = 'Round'   # i18n-ok
            $g.DrawArc($pen, 30, 30, 100, 100, $i * 30, 250); $pen.Dispose(); $g.Dispose()
            $fb
        })
        New-DecorTestGif $frames 8 $gif
        foreach ($fb in $frames) { $fb.Dispose() }
    } catch { $gif = $null }
    [pscustomobject]@{ Png = $png; Gif = $gif }
}
function Save-DecorShots([string]$Dir) {
    if (-not (Get-Command Save-FormShot -ErrorAction SilentlyContinue)) { return }
    $keep = @(Get-DecorList)
    try {
        $script:Store.settings.decorItems = @()
        Update-NavLayout; Show-Page 'Decor'; Sync-DecorUi
        Save-FormShot $Dir 'Decor-empty'   # i18n-ok
        $pics = New-DecorTestPictures (Join-Path $Dir 'decor-test')
        [void](New-DecorPicture $pics.Png)
        if ($pics.Gif) { [void](New-DecorPicture $pics.Gif) }
        $t = New-DecorText 'gg ez'   # i18n-ok
        if ($t) { $t.color = '#FFD60A'; $t.outline = 3; $t.rot = -8; $t.x = 80; $t.y = 880; Save-Store }
        [void](New-DecorText 'Road to Unreal')   # i18n-ok
        $l = @(Get-DecorList); if ($l.Count -gt 3) { $l[3].show = 'playing'; $l[3].on = $true }
        $script:DecorSel = $l[0].id; $script:DecorTab = 0; Sync-DecorUi
        Save-FormShot $Dir 'Decor-basics'   # i18n-ok
        # in-window notices (Toast), fully shown, on the page colour
        $tp = New-Object Windows.Forms.Panel; $tp.BackColor = [Th]::Bg; $tp.Size = New-Object Drawing.Size 680, 240
        $toast = New-Object Toast; $tp.Controls.Add($toast); [void]$tp.Handle
        $tb = New-Object Drawing.Bitmap 680, 240; $gt = [Drawing.Graphics]::FromImage($tb); $gt.Clear([Th]::Bg)
        $ty = 10
        foreach ($m in @(@('Picture added. Use Move on screen to place it', 1), @('Picture not added: Pictures up to 8 MB', 2), @('gg ez (Decor) : Ctrl + Alt + 8', 1), @('Saved', 0))) {   # i18n-ok
            $toast.Notify($m[0], $m[1]); $toast.Snap()
            $one = New-Object Drawing.Bitmap $toast.Width, $toast.Height
            $toast.DrawToBitmap($one, (New-Object Drawing.Rectangle 0, 0, $toast.Width, $toast.Height))
            $gt.DrawImage($one, [int]((680 - $toast.Width) / 2), $ty); $ty += $toast.Height + 8; $one.Dispose()
        }
        $gt.Dispose(); $tb.Save((Join-Path $Dir 'notice-toast.png'), [Drawing.Imaging.ImageFormat]::Png); $tb.Dispose(); $tp.Dispose()
        $script:DecorTab = 1; Sync-DecorUi
        Save-FormShot $Dir 'Decor-picture'   # i18n-ok
        if ($t) { $script:DecorSel = $t.id; $script:DecorTab = 1; Sync-DecorUi; Save-FormShot $Dir 'Decor-text' }   # i18n-ok
        # a countdown (live text): the Advanced tab with its length row, and a stopwatch on the screen sheet below   # i18n-ok
        $cd = New-DecorText 'Storm closes {}'   # i18n-ok
        if ($cd) { $cd.live = 'countdown'; $cd.liveSecs = 125; $cd.x = 500; $cd.y = 60; Save-Store; $script:DecorSel = $cd.id; $script:DecorTab = 3; Sync-DecorUi; Save-FormShot $Dir 'Decor-advanced-live' }   # i18n-ok
        $sw = New-DecorText 'Run {}'   # i18n-ok
        if ($sw) { $sw.live = 'stopwatch'; $sw.x = 900; $sw.y = 60; Save-Store; $script:DecorSel = $sw.id; $script:DecorTab = 3; Sync-DecorUi; Save-FormShot $Dir 'Decor-advanced-stopwatch' }   # i18n-ok
        # how it looks over a game: every item at its place on a 1920 x 1080 screen (drawn at half size)
        $W = 1920; $H = 1040
        $bg = New-OverBackdrop $W $H
        $g = [Drawing.Graphics]::FromImage($bg); $g.InterpolationMode = 'HighQualityBicubic'
        foreach ($it in @(Get-DecorList)) {
            [void](Sync-DecorRenderer $it); $r = $script:DecorR[[string]$it.id]
            $fr = $r.Frame(2)
            $pt = [ScreenFit]::At((New-Object Drawing.Rectangle 0, 0, $W, $H), $fr.Size, [int]$it.x, [int]$it.y)
            $ia = New-Object Drawing.Imaging.ImageAttributes; $cm = New-Object Drawing.Imaging.ColorMatrix; $cm.Matrix33 = [float]($it.alpha / 100.0); $ia.SetColorMatrix($cm)
            $g.DrawImage($fr, (New-Object Drawing.Rectangle $pt.X, $pt.Y, $fr.Width, $fr.Height), 0, 0, $fr.Width, $fr.Height, 'Pixel', $ia); $ia.Dispose()   # i18n-ok
        }
        $g.Dispose()
        $half = New-Object Drawing.Bitmap ($W / 2), ($H / 2)
        $g = [Drawing.Graphics]::FromImage($half); $g.InterpolationMode = 'HighQualityBicubic'; $g.DrawImage($bg, 0, 0, $W / 2, $H / 2); $g.Dispose(); $bg.Dispose()
        $half.Save((Join-Path $Dir 'Decor-screen.png'), [Drawing.Imaging.ImageFormat]::Png); $half.Dispose()
        # the in-game alert card and a notice of a Decor hotkey
        if ('AlertRenderer' -as [type]) { $a = New-Object AlertRenderer; $a.Add('Ping', '112', ' ms'); $a.Add('Loss', '10', '%'); $p = $a.Picture(); $p.Save((Join-Path $Dir 'notice-alert.png')); $p.Dispose() }   # i18n-ok
        $o = New-Object QuickOsd; $o.Prepare('decor', 'gg ez', 'On', 1); $o.SaveSnapshot((Join-Path $Dir 'notice-decor.png')); $o.Dispose()   # i18n-ok
    } finally {
        Close-DecorWindows
        $script:Store.settings.decorItems = @($keep)
        Save-Store
        if ($script:UI.DecorCard) { Sync-DecorUi }
    }
}
