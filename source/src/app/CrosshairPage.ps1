# Crosshair page: the studio (CrossStudio, src\ui\CrossStudio.cs) bound to $script:Cur.cross.
# Two parts: Presets (ready-made + quick edits + a reactive behaviour from a list) and Editor (layers, every setting).
# Older crosshairs (Classic / Image mode) are still read and drawn the same; the Editor turns them into layers.
# The C# control owns editing, undo and rendering; this file converts between the profile model (New-CrossConfig)
# and CrossDoc, and handles files, clipboard codes, the Fortnite value and the in-game overlay.

$script:CrossModeIndex = @{ draw = 0; classic = 1; image = 2 }
$script:Times = [string][char]0x00D7   # the multiplication sign for sizes; the file stays ASCII

function ConvertTo-CrossDoc($Cross) {
    $c = New-CrossConfig $Cross
    $d = New-Object CrossDoc
    $d.Mode = $script:CrossModeIndex[$c.mode]
    $d.Pad = [bool]$c.pad; $d.PadRange = [int]$c.padRange; $d.PadTweakZone = [int]$c.padTweakZone; $d.PadTweakSens = [int]$c.padTweakSens; $d.PadSmooth = [int]$c.padSmooth; $d.PadFluid = [bool]$c.padFluid
    $d.PadMax = [int]$c.padMax; $d.PadZone = [int]$c.padZone; $d.PadInner = [int]$c.padInner; $d.PadPast = [int]$c.padPast; $d.PadAim = [int]$c.padAim; $d.PadSource = [int]$c.padSource; $d.PadMaxPct = [int]$c.padMaxPct; $d.PadCalScale = [int]$c.padCalScale
    $r = $c.react
    $d.RKind = $r.kind; $d.RMove = [bool]$r.move; $d.RShoot = [bool]$r.shoot; $d.RAim = [bool]$r.aim; $d.RHold = [bool]$r.hold; $d.RShrink = [bool]$r.shrink
    $d.RWhat = $r.what; $d.RStrength = $r.strength; $d.RSpeed = $r.speed; $d.REase = $r.ease
    $k = $c.classic
    $d.CShape = $k.shape; $d.CArm = $k.arm; $d.CThick = $k.thick; $d.CGap = $k.gap; $d.CDot = $k.dot; $d.CRing = $k.ring
    $d.COpacity = $k.opacity; $d.COutline = [bool]$k.outline; $d.CColor = ConvertTo-Color $k.color
    $d.IPath = [string]$c.image.path; $d.IScale = $c.image.scale; $d.IOpacity = $c.image.opacity
    foreach ($o in @($c.layers)) {
        $l = New-Object CrossLayer
        $l.Type = $o.type; $l.Name = $o.name; $l.Visible = [bool]$o.visible
        $l.X = $o.x; $l.Y = $o.y; $l.Rotation = $o.rotation; $l.Scale = $o.scale
        $l.Color = ConvertTo-Color $o.color; $l.Opacity = $o.opacity
        $l.OutlineOn = [bool]$o.outline.enabled; $l.OutlineWidth = $o.outline.width; $l.OutlineColor = ConvertTo-Color $o.outline.color; $l.ShadowOn = [bool]$o.shadow
        $l.Copies = $o.copies
        switch ($o.type) {
            'line' { $l.Style = $o.style; $l.Length = $o.length; $l.Thickness = $o.thickness }
            'arc' { $l.Style = $o.style; $l.Width = $o.width; $l.Height = $o.height; $l.Thickness = $o.thickness; $l.Start = $o.start; $l.Sweep = $o.sweep }
            'chevron' { $l.Style = $o.style; $l.Width = $o.width; $l.Height = $o.height; $l.Thickness = $o.thickness }
            'text' { $l.Text = [string]$o.text; $l.Size = $o.size; $l.Bold = [bool]$o.bold }
            'lines' {
                $l.Style = $o.style; $l.Length = $o.length; $l.Thickness = $o.thickness; $l.Gap = $o.gap
                $l.ArmTop = [bool]$o.arms.top; $l.ArmRight = [bool]$o.arms.right; $l.ArmBottom = [bool]$o.arms.bottom; $l.ArmLeft = [bool]$o.arms.left
                $l.DotOn = [bool]$o.dot.enabled; $l.DotSize = $o.dot.size
            }
            'dot' { $l.Style = $o.style; $l.Size = $o.size }
            'image' { $l.Path = [string]$o.path }
            default { $l.Width = $o.width; $l.Height = $o.height; $l.Thickness = $o.thickness; $l.Filled = [bool]$o.filled }
        }
        $d.Layers.Add($l)
    }
    $d.Clamp()
    return $d
}

function ConvertFrom-CrossDoc($Doc) {
    $layers = @(foreach ($l in $Doc.Layers) {
        $o = [ordered]@{
            type = $l.Type; name = $l.Name; visible = $l.Visible; x = $l.X; y = $l.Y; rotation = $l.Rotation; scale = $l.Scale
            color = ConvertFrom-Color $l.Color; opacity = $l.Opacity
            outline = @{ enabled = $l.OutlineOn; width = $l.OutlineWidth; color = (ConvertFrom-Color $l.OutlineColor) }
            copies = $l.Copies; shadow = $l.ShadowOn
        }
        switch ($l.Type) {
            'line' { $o.style = $l.Style; $o.length = $l.Length; $o.thickness = $l.Thickness }
            'arc' { $o.style = $l.Style; $o.width = $l.Width; $o.height = $l.Height; $o.thickness = $l.Thickness; $o.start = $l.Start; $o.sweep = $l.Sweep }
            'chevron' { $o.style = $l.Style; $o.width = $l.Width; $o.height = $l.Height; $o.thickness = $l.Thickness }
            'text' { $o.text = $l.Text; $o.size = $l.Size; $o.bold = $l.Bold }
            'lines' {
                $o.style = $l.Style; $o.length = $l.Length; $o.thickness = $l.Thickness; $o.gap = $l.Gap
                $o.arms = @{ top = $l.ArmTop; right = $l.ArmRight; bottom = $l.ArmBottom; left = $l.ArmLeft }
                $o.dot = @{ enabled = $l.DotOn; size = $l.DotSize }
            }
            'dot' { $o.style = $l.Style; $o.size = $l.Size }
            'image' { $o.path = $l.Path }
            default { $o.width = $l.Width; $o.height = $l.Height; $o.thickness = $l.Thickness; $o.filled = $l.Filled }
        }
        [pscustomobject]$o
    })
    New-CrossConfig ([pscustomobject]@{
        mode = @('draw', 'classic', 'image')[[Math]::Max(0, [Math]::Min(2, $Doc.Mode))]
        layers = $layers
        classic = @{ shape = $Doc.CShape; arm = $Doc.CArm; thick = $Doc.CThick; gap = $Doc.CGap; dot = $Doc.CDot; ring = $Doc.CRing; opacity = $Doc.COpacity; outline = $Doc.COutline; color = (ConvertFrom-Color $Doc.CColor) }
        image = @{ path = $Doc.IPath; scale = $Doc.IScale; opacity = $Doc.IOpacity }
        react = @{ kind = $Doc.RKind; move = $Doc.RMove; shoot = $Doc.RShoot; aim = $Doc.RAim; hold = $Doc.RHold; shrink = $Doc.RShrink; what = $Doc.RWhat; strength = $Doc.RStrength; speed = $Doc.RSpeed; ease = $Doc.REase }
        pad = $Doc.Pad; padRange = $Doc.PadRange; padSmooth = $Doc.PadSmooth; padFluid = $Doc.PadFluid; padTweakZone = $Doc.PadTweakZone; padTweakSens = $Doc.PadTweakSens
        padMax = $Doc.PadMax; padZone = $Doc.PadZone; padInner = $Doc.PadInner; padPast = $Doc.PadPast; padAim = $Doc.PadAim; padSource = $Doc.PadSource; padMaxPct = $Doc.PadMaxPct; padCalScale = $Doc.PadCalScale
    })
}

function Build-CrosshairPage($pg) {
    $u = $script:UI
    [CrossStudio]::GameUi = [bool]$script:FortnitePart   # its Fortnite rows belong to the plugin
    $st = New-Object CrossStudio

    $st.Dock = 'Fill'
    $pg.Controls.Add($st)
    $u.Studio = $st
    $u.CrossOn = $st.ModuleSwitch
    Bind-Switch $u.CrossOn 'mCross' { Update-CrossModule }
    $u.CrossMode = New-ModeSwitch 'crosshair'; $u.CrossMode.Width = 228
    $st.SetHeaderHeart($u.CrossMode)
    # the on / off shortcut, where players look for it (the same binding as Settings > Shortcuts)
    if (Test-Path Function:\Set-HotkeyFromBox) {
        $u.CrossHk = New-Object HotkeyBox; $u.CrossHk.Tag = 'crosshair'; $u.CrossHk.Placeholder = Tx 'Shortcut'
        $u.CrossHk.AccessibleName = Tx 'Crosshair on / off'; $u.CrossHk.Value = Get-HotkeyBinding 'crosshair'
        $u.CrossHk.Add_Committed({ Set-HotkeyFromBox $this })
        $u.CrossHk.Add_CaptureChanged({ if ($this.Capturing) { Suspend-AppHotkeys } else { Complete-HotkeyCapture } })
        $st.SetHeaderKey($u.CrossHk)
        $pg.Add_VisibleChanged({ if ($this.Visible -and $script:UI.CrossHk) { $script:UI.CrossHk.Value = Get-HotkeyBinding 'crosshair'; Sync-ModeSwitch $script:UI.CrossMode } })
    }
    # "Only while playing" (off by default): with it off, a switched-on crosshair stays on screen all the time
    $u.CrossOnly = $st.OnlyPlayingSwitch
    $was = $script:Loading; $script:Loading = $true
    try { $u.CrossOnly.Checked = [bool]$script:Store.settings.crossOnlyPlaying } finally { $script:Loading = $was }
    Bind-Setting $u.CrossOnly 'crossOnlyPlaying' { Update-CrossModule }
    # Every handler goes through Invoke-CrossSafe: a bad file, a bad saved value or a click during a change is logged
    # and shown as a short toast, it never takes the window down.
    $st.Add_DocChanged({ Invoke-CrossSafe 'save' { Save-CrossFromStudio } })
    $st.Add_ImageRequested({ Invoke-CrossSafe 'picture' { Request-CrossImage } })
    $st.Add_ImportRequested({ Invoke-CrossSafe 'import' { Import-CrossShare } })
    $st.Add_ExportRequested({ Invoke-CrossSafe 'export' { Export-CrossShare } })
    $st.Add_ImageGenRequested({ Invoke-CrossSafe 'from picture' { Invoke-CrossFromPicture } })   # i18n: keys
    $st.Add_ReactionRequested({ Invoke-CrossSafe 'reaction test' { Show-ReactionTest } })   # i18n: keys
    $st.Add_CodeCopyRequested({ Invoke-CrossSafe 'copy code' { Copy-CrossCode } })   # i18n: keys
    $st.Add_CodePasteRequested({ Invoke-CrossSafe 'paste code' { Paste-CrossCode } })   # i18n: keys
    $st.Add_ShowNowRequested({ Invoke-CrossSafe 'preview' { Switch-CrossPreview } })
    $st.Add_SaveRequested({ Invoke-CrossSafe 'save to My crosshairs' { Save-CrossToLibrary } })   # i18n: keys
    $st.Add_SavedRenameRequested({ Invoke-CrossSafe 'rename' { Rename-CrossInLibrary $script:UI.Studio.SavedTarget } })
    $st.Add_SavedDeleteRequested({ Invoke-CrossSafe 'delete' { Remove-CrossFromLibrary $script:UI.Studio.SavedTarget } })
    $st.Add_FortniteRequested({ Invoke-CrossSafe 'Copy from Fortnite' { Copy-CrossFromFortnite } })   # i18n: keys
    $st.Add_CurveChanged({ Invoke-CrossSafe 'curve' { Set-CrossCurve $script:UI.Studio.CurveOn } })
    $st.Add_MatchRequested({ Invoke-CrossSafe 'match' { Switch-CrossMatch } })
    $st.Place.Add_PlaceChanged({ Invoke-CrossSafe 'place' { Save-CrossPlace } })
    $st.Place.Add_CheckRequested({ Invoke-CrossSafe 'centre check' { Start-CrossCentreCheck } })   # i18n: keys
    $st.Stick.Add_FortniteModeChanged({ Invoke-CrossSafe 'follow Fortnite' { Save-CrossFortniteMode } })   # i18n: keys
    $st.Stick.Add_CalibrateRequested({ Invoke-CrossSafe 'calibrate' { Switch-CrossCalibration } })
    $st.Stick.Add_CalAccepted({ Invoke-CrossSafe 'calibrate' { Approve-CrossCalibration } })
    $st.Stick.Add_CalDiscarded({ Invoke-CrossSafe 'calibrate' { Deny-CrossCalibration } })
    $st.KeysTab.Add_SlotsChanged({ Invoke-CrossSafe 'weapon keys' { Save-CrossKeys } })   # i18n: keys
    $st.KeysTab.Add_ReadRequested({ Invoke-CrossSafe 'Fortnite keys' { Invoke-CrossKeysRead } })   # i18n: keys
    $st.KeysTab.Add_FillRequested({ Invoke-CrossSafe 'Fortnite keys' { Invoke-CrossKeysFill } })   # i18n: keys
    $st.KeysTab.Add_PadRequested({ Invoke-CrossSafe 'Fortnite buttons' { Invoke-CrossPadCopy } })   # i18n: keys
    $st.KeysTab.Add_PadLayoutChanged({ Invoke-CrossSafe 'Fortnite buttons' { Invoke-CrossPadLayout } })   # i18n: keys
    # Reading Fortnite's key bindings takes about 0.7 s: it waits for the first visit to the Keys tab, not the page opening.
    $st.Add_KeysShown({ Invoke-CrossSafe 'Fortnite keys' { if (-not $script:CrossKeys) { Initialize-CrossKeys; Sync-CrossKeys } } })   # i18n: keys
    Invoke-CrossSafe 'page' {
        Sync-CrossPlace
        if (-not $script:CrossFn.ReadAt) { [void](Update-CrossFortnite -Force) }
        Sync-CrossFortniteUi
        Sync-CrossKeys
        Sync-CrossCurve
        Sync-CrossLibrary
        Update-CrossStatus
    }
}

# Runs a crosshair action; any error is written to the log and shown as one short line (the window stays up).
$script:CrossBusy = $false
function Invoke-CrossSafe([string]$What, [scriptblock]$Do) {
    if ($script:CrossBusy -and $What -ne 'save') { return }   # a second click while a dialog / read is running
    $was = $script:CrossBusy; if ($What -ne 'save') { $script:CrossBusy = $true }
    try { & $Do }
    catch {
        Write-Log ERROR "Crosshair ($What): $($_.Exception.ToString())"
        try { Show-Toast (Tx "Couldn't finish: {0}. Details in the log." (Tx $What)) 2 } catch { }
    } finally { $script:CrossBusy = $was }
}

# ---------- Centre on (game window / screen), nudge, centre check: app settings ----------
function Get-CrossPlace {
    $s = $script:Store.settings
    $m = if ($s.PSObject.Properties['crossCentreOn'] -and [string]$s.crossCentreOn -eq 'screen') { 1 } else { 0 }
    $x = if ($s.PSObject.Properties['crossNudgeX']) { Limit-Int $s.crossNudgeX -50 50 0 } else { 0 }
    $y = if ($s.PSObject.Properties['crossNudgeY']) { Limit-Int $s.crossNudgeY -50 50 0 } else { 0 }
    [pscustomobject]@{ Mode = $m; X = $x; Y = $y }
}
function Set-CrossSetting([string]$Name, $Value) {
    $s = $script:Store.settings
    if ($s.PSObject.Properties[$Name]) { $s.$Name = $Value } else { $s | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force }
}
function Sync-CrossPlace {
    $st = $script:UI.Studio; if (-not $st -or $st.IsDisposed) { return }
    $p = Get-CrossPlace
    $st.Place.SetValues($p.Mode, $p.X, $p.Y)
    try { $c = [Display]::Current(); if ($c[1] -gt 0) { $st.SetScreenHeight([int]$c[1]) } } catch { }
    Update-CrossPlaceNote
}
function Save-CrossPlace {
    $pl = $script:UI.Studio.Place
    Set-CrossSetting 'crossCentreOn' $(if ($pl.CentreMode -eq 1) { 'screen' } else { 'game' })
    Set-CrossSetting 'crossNudgeX' ([int]$pl.NudgeX)
    Set-CrossSetting 'crossNudgeY' ([int]$pl.NudgeY)
    Save-Store
    Set-CrossOverlayPlace
    Update-CrossPlaceNote
}
# Which centre the overlay uses right now, in one short line.
function Update-CrossPlaceNote {
    $st = $script:UI.Studio; if (-not $st -or $st.IsDisposed) { return }
    $p = Get-CrossPlace
    $o = $script:Overlay
    $txt = if ($o -and -not $o.IsDisposed -and $o.Visible -and $o.Target.Width -gt 0) {
        $t = $o.Target
        if ($o.Source -eq 'game') { Tx 'Game window {0} at {1}, {2}.' "$($t.Width)$($script:Times)$($t.Height)" $t.X $t.Y } else { (Tx 'Screen {0}.' "$($t.Width)$($script:Times)$($t.Height)") + $(if ($p.Mode -eq 0) { ' ' + (Tx 'No game window found.') } else { '' }) }
    } elseif ($p.Mode -eq 0) { Tx 'Game window when the game runs, else the screen.' } else { Tx 'Centre of the whole screen.' }
    if ($p.X -or $p.Y) { $txt += ' ' + (Tx 'Nudge {0}, {1} px.' $p.X $p.Y) }
    $st.Place.SetNow($txt)
}
function Start-CrossCentreCheck {
    if ($script:Headless) { return }
    # shown even with the switch off: a short preview carries the check
    if (-not (Test-CrosshairShown)) { Start-CrossPreview }
    if (Test-CrosshairShown) { $script:Overlay.StartCheck(3000); Update-CrossPlaceNote }
}

# ---------- Match on screen: the live crosshair + a ring at the max offset, for 20 s ----------
$script:CrossMatchUntil = 0
function Switch-CrossMatch {
    if ($script:CrossMatchUntil) { Stop-CrossMatch; return }
    if ($script:Headless) { return }
    $st = $script:UI.Studio
    if (-not $st.Doc.Pad) { $st.EditDoc($null, [Action[CrossDoc]] { param($d) $d.Pad = $true }); $st.Flush() }
    $script:CrossMatchUntil = [Environment]::TickCount + 20000
    if (-not (Test-CrosshairShown)) { $script:CrossPreviewUntil = $script:CrossMatchUntil; Update-CrossAuto -Force } else { Sync-CrossStyle }
    if ($script:Overlay -and -not $script:Overlay.IsDisposed) { $script:Overlay.MatchRing = $true; $script:Overlay.Render() }
    $st.SetMatching($true)
    Start-CrossPreviewTimer
}
function Stop-CrossMatch {
    $script:CrossMatchUntil = 0
    if ($script:Overlay -and -not $script:Overlay.IsDisposed) { $script:Overlay.MatchRing = $false; if ($script:Overlay.Visible) { $script:Overlay.Render() } }
    if ($script:UI.Studio -and -not $script:UI.Studio.IsDisposed) {
        $st = $script:UI.Studio; $st.SetMatching($false)
        # kept as a share of the game height (and with Fortnite's tweak scale while following it): scales with the resolution
        if ($st.Doc.Pad) { $st.Stick.SetMax([int]$st.Stick.MaxSlider.Value, $null); $st.EditDoc($null, [Action[CrossDoc]] { param($d) $d.PadSource = 2 }); $st.Flush() }
    }
}

# Same behaviour from the Home switch and the studio switch (both bound to 'mCross'): on screen all the time, or only
# while Fortnite runs / Tryhard mode is on when "Only while playing" is on.
function Update-CrossModule {
    Update-CrossAuto -Force
    Sync-ModuleSwitches
}

function Sync-CrossStudio {
    if ($script:UI.Studio) { $script:UI.Studio.LoadDoc((ConvertTo-CrossDoc $script:Cur.cross)) }
}

function Save-CrossFromStudio {
    $script:Cur.cross = ConvertFrom-CrossDoc $script:UI.Studio.Doc
    Save-Working
    Sync-CrossStyle
}

function Request-CrossImage {
    $d = New-Object Windows.Forms.OpenFileDialog
    $d.Filter = (Tx 'Pictures (PNG, JPG, GIF, BMP)') + '|*.png;*.jpg;*.jpeg;*.gif;*.bmp'
    if ($d.ShowDialog($script:Form) -ne 'OK') { return }
    $p = Copy-CrossImage $d.FileName
    if (-not $p) { Show-Toast (Tx 'Picture not added. PNG, JPG, GIF or BMP, up to 4 MB.') 2; return }
    $script:UI.Studio.SetImage($p)
}

function Export-CrossToZip {
    $d = New-Object Windows.Forms.SaveFileDialog
    $d.Filter = (Tx 'Tryhard crosshair (.zip)') + '|*.zip'; $d.FileName = "crosshair-$($script:Cur.name).zip"
    if ($d.ShowDialog($script:Form) -ne 'OK') { return }
    $err = Export-CrossZip $script:Cur.cross $d.FileName $script:Cur.name
    if ($err) { Show-Toast $err 2 } else { Show-Toast (Tx 'Exported. Send the .zip to a friend.') 1 }
}

function Import-CrossFromZip {
    $d = New-Object Windows.Forms.OpenFileDialog; $d.Filter = (Tx 'Tryhard crosshair (.zip)') + '|*.zip'
    if ($d.ShowDialog($script:Form) -ne 'OK') { return }
    $r = Import-CrossZip $d.FileName
    if (-not $r.Ok) { Show-Toast $r.Message 2; return }
    $script:UI.Studio.ApplyShared((ConvertTo-CrossDoc $r.Cross))
    Show-Toast $r.Message 1
}

function Copy-CrossCode {
    $code = New-ShareCrossCode $script:Cur.cross
    [Windows.Forms.Clipboard]::SetText($code)
    $extra = if ($script:Cur.cross.mode -eq 'draw' -and @($script:Cur.cross.layers | Where-Object { $_.type -eq 'image' }).Count) { ' ' + (Tx 'Image layers are not included.') } else { '' }
    Show-Toast ((Tx 'Code copied.') + $extra) 1; [Fx]::Copied((Tx 'Copied'))
}

function Paste-CrossCode {
    $t = ''
    try { $t = [Windows.Forms.Clipboard]::GetText() } catch { }
    if ($t -notmatch '^\s*(XHAIR1:|FCS1X\.)') { $t = [Dlg]::Prompt($script:Form, (Tx 'Paste a crosshair code'), (Tx 'Code'), '') }
    if (-not $t) { return }
    $sc = Read-ShareCode $t
    if ($sc.Ok -and $sc.Kind -eq 'crosshair') { $c = ConvertFrom-ShareCross $sc.Data }
    elseif ($sc.Ok) { Show-Toast $(if ($sc.Kind -eq 'preset') { Tx 'That code is for a preset, not a crosshair.' } else { Tx 'That code is for an overlay, not a crosshair.' }) 2; return }
    elseif ($t -match '^\s*FCS1') { Show-Toast $sc.Message 2; return }
    else { $c = Import-CrossCode $t }   # older XHAIR1: codes still work
    if (-not $c) { Show-Toast (Tx "That isn't a crosshair code.") 2; return }
    $script:UI.Studio.ApplyShared((ConvertTo-CrossDoc $c))
    Show-Toast (Tx 'Code loaded.') 1
}

# ---------- My crosshairs (settings.crossLibrary, see src\core\CrossLib.ps1) ----------
function Get-CrossLibraryItems { @(ConvertTo-CrossLibrary $script:Store.settings.crossLibrary) }

function Sync-CrossLibrary {
    $st = $script:UI.Studio
    if (-not $st) { return }
    $items = @(Get-CrossLibraryItems)
    $names = [string[]]@($items | ForEach-Object { $_.name })
    $docs = [CrossDoc[]]@($items | ForEach-Object { ConvertTo-CrossDoc (ConvertFrom-Json $_.json) })
    $st.SetSaved($names, $docs)
    if (Get-Command Sync-CrossKeys -ErrorAction SilentlyContinue) { Sync-CrossKeys }   # the weapon-key lists name My crosshairs
}

function Set-CrossLibrary($Items) {
    $script:Store.settings.crossLibrary = @($Items)
    Save-Store
    Sync-CrossLibrary
}

function Save-CrossToLibrary {
    $items = @(Get-CrossLibraryItems)
    if ($items.Count -ge $script:CrossLibraryMax) { Show-Toast (Tx 'My crosshairs is full. Delete one first.') 2; return }
    $n = [Dlg]::Prompt($script:Form, (Tx 'Save this crosshair'), (Tx 'Name'), (Get-CrossLibraryName $items))
    if (-not $n) { return }
    $new = @(Add-CrossLibraryItem $items $n (ConvertFrom-CrossDoc $script:UI.Studio.Doc))
    if ($new.Count -eq 0) { return }
    Set-CrossLibrary $new
    Show-Toast (Tx 'Saved. Find it in My crosshairs.') 1; [Fx]::Saved((Tx 'Saved' -C done))
}

function Rename-CrossInLibrary([int]$Index) {
    $items = @(Get-CrossLibraryItems)
    if ($Index -lt 0 -or $Index -ge $items.Count) { return }
    $n = [Dlg]::Prompt($script:Form, (Tx 'Rename'), (Tx 'Name'), $items[$Index].name)
    if (-not $n) { return }
    $items[$Index].name = ConvertTo-CrossLibraryName $n
    Set-CrossLibrary $items
}

function Remove-CrossFromLibrary([int]$Index) {
    $items = @(Get-CrossLibraryItems)
    if ($Index -lt 0 -or $Index -ge $items.Count) { return }
    if (-not [Dlg2]::Confirm($script:Form, (Tx 'Delete this crosshair?'), (Tx "`"{0}`" is deleted. This can't be undone." $items[$Index].name), (Tx 'Delete'), $true)) { return }
    [Fx]::DeleteMarked()
    Set-CrossLibrary @(for ($i = 0; $i -lt $items.Count; $i++) { if ($i -ne $Index) { $items[$i] } })
}

# ---------- Stick follow: Fortnite's value and the Controller page curve ----------
# Read-only: the file is read into memory (src\core\CrossLib.ps1 Read-FortnitePadValues), never written.
# Copies the tweak zone (look dead zone + tweak zone overlap) and the "while aiming" mode; the max offset in pixels is not
# in Fortnite's file: the player sets it with "Match on screen". Every value found goes to the log (diagnostics).
function Copy-CrossFromFortnite {
    $st = $script:UI.Studio
    if (-not $st -or $st.IsDisposed) { return }
    if (Test-CrossFollowFortnite) {   # following Fortnite: just read it again now
        [void](Update-CrossFortnite -Force)
        $e = Get-CrossPadNow
        Show-Toast $(if ($e.Available) { (Tx 'Fortnite settings read again.') } else { (Tx 'Fortnite settings not found. Your own values are used.') }) $(if ($e.Available) { 1 } else { 2 })
        return
    }
    $r = Read-FortnitePadValues
    if ($r.Values -and $r.Values.Count) { Write-Log INFO ("Fortnite gamepad values: " + (($r.Values.GetEnumerator() | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join '; ')) }
    $m = Get-CrossPadFromFortnite $r
    $msg = $r.Message
    if ($m) {
        $st.EditDoc($null, [Action[CrossDoc]] {
            param($d) $d.PadZone = $m.Zone; $d.PadAim = $m.Aim; $d.PadTweakZone = $m.LegacyZone; if ($null -ne $m.LegacySens) { $d.PadTweakSens = $m.LegacySens }; $d.PadSource = 1
        }.GetNewClosure())
        $st.Flush()
        if ($m.Off) { $msg += ' ' + (Tx 'Tweak Zone is off in Fortnite: its reticle does not move.') }
    }
    $st.SetFortniteNote($msg)
    Show-Toast $msg $(if ($m) { 1 } else { 2 })
}

# ---------- Follow Fortnite settings (automatic, read-only) ----------
# ClientSettings.Sav + GameUserSettings.ini are read into memory with full sharing (never locked, never written) when the
# app starts, when Fortnite starts and when the .sav changes (its last-write time is looked at every 3 s, only while the
# crosshair is on screen). A file caught mid-write (time changed during the read) is read again at the next look.
$script:CrossFn = [pscustomobject]@{ R = $null; Size = $null; Stamp = [long]0; ReadAt = ''; Next = 0; Fortnite = $false }
function Get-CrossFollowSetting { $s = $script:Store.settings; -not ($s.PSObject.Properties['crossFollowFortnite'] -and -not [bool]$s.crossFollowFortnite) }
function Test-CrossFortnitePicked { if (-not $script:FortnitePart) { return $false }; $ids = if (Get-Command Get-SelectedGameIds -ErrorAction SilentlyContinue) { @(Get-SelectedGameIds) } else { @('fortnite') }; return ($ids -contains 'fortnite') }
function Test-CrossFollowFortnite {
    if (-not $script:FortnitePart -or -not (Get-CrossFollowSetting)) { return $false }
    $ids = if (Get-Command Get-SelectedGameIds -ErrorAction SilentlyContinue) { @(Get-SelectedGameIds) } else { @('fortnite') }
    return ($ids -contains 'fortnite')   # other games have no such file: their own values are used
}
function Test-CrossPadOverride { $s = $script:Store.settings; [bool]($s.PSObject.Properties['crossPadOverride'] -and $s.crossPadOverride) }
function Get-CrossSavStamp([string]$Path) { try { if ($Path -and (Test-Path -LiteralPath $Path -PathType Leaf)) { return [IO.File]::GetLastWriteTimeUtc($Path).Ticks } } catch { }; return [long]0 }
# The stick values in use now (Get-CrossPadEffective in src\core\CrossLib.ps1).
function Get-CrossPadNow {
    $f = Test-CrossFollowFortnite
    $cal = if ($f -and (Get-Command Get-CrossCalNow -ErrorAction SilentlyContinue)) { Get-CrossCalNow } else { $null }
    Get-CrossPadEffective $script:Cur.cross $(if ($f) { $script:CrossFn.R } else { $null }) $f (Test-CrossPadOverride) $script:CrossFn.ReadAt $script:CrossFn.Size $cal
}
# Puts the values in use into the overlay's doc (the saved crosshair keeps the player's own values).
function Set-CrossPadOnDoc([CrossDoc]$Doc) {
    if (-not $Doc) { return }
    $e = Get-CrossPadNow
    if (-not $e.Auto) { return }
    $Doc.Pad = [bool]$e.Pad; $Doc.PadZone = [int]$e.Zone; $Doc.PadAim = [int]$e.Aim; $Doc.PadInner = [int]$e.Inner; $Doc.PadMaxPct = [int]$e.MaxPct
    if ($e.Exp100 -gt 0) { $Doc.PadExp100 = [int]$e.Exp100 }; if ($e.Smooth -ge 0) { $Doc.PadSmooth = [int]$e.Smooth }
}
# Reads Fortnite's files again when needed. -Force = read even if the .sav did not change. Returns $true when re-read.
function Update-CrossFortnite([switch]$Force) {
    $fn = $script:CrossFn
    if (-not (Test-CrossFollowFortnite)) {
        if ($fn.R) { $fn.R = $null; $fn.Size = $null; $fn.Stamp = 0; $fn.ReadAt = ''; Sync-CrossStyle; Sync-CrossFortniteUi }
        return $false
    }
    $path = Get-FortniteSettingsPath
    $stamp = Get-CrossSavStamp $path
    if (-not $Force -and $stamp -eq $fn.Stamp -and ($fn.R -or $stamp -eq 0)) { return $false }
    $r = if ($stamp) { Read-FortnitePadValues $path } else { $null }
    if ($stamp -and (Get-CrossSavStamp $path) -ne $stamp) { return $false }   # being written right now: next look
    $fn.R = $r; $fn.Stamp = $stamp; $fn.Size = Read-FortniteGameSize; $fn.ReadAt = (Get-Date).ToString('HH:mm')
    if ($r -and $r.Values -and $r.Values.Count) { Write-Log INFO ("Follow Fortnite: " + (($r.Values.GetEnumerator() | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join '; ')) }
    elseif (-not $stamp) { Write-Log INFO 'Follow Fortnite: ClientSettings.Sav not found, own values used.' }
    Sync-CrossStyle
    Sync-CrossFortniteUi
    return $true
}
# Called by Update-CrossAuto: Fortnite just started -> read now; on screen -> look at the file time every 3 s.
function Step-CrossFortnite($Wanted) {
    $fn = $script:CrossFn
    if (-not $fn.ReadAt) { $fn.Next = [Environment]::TickCount + 3000; [void](Update-CrossFortnite -Force); if ($fn.ReadAt) { return } }   # first look since the app started
    $fnRuns = $Wanted -and $Wanted.Reason -eq 'fortnite'
    if ($fnRuns -and -not $fn.Fortnite) { $fn.Fortnite = $true; $fn.Next = [Environment]::TickCount + 3000; [void](Update-CrossFortnite -Force); return }
    if (-not $fnRuns) { $fn.Fortnite = $false }
    if (-not ($Wanted -and $Wanted.Show)) { return }
    if ([Environment]::TickCount - $fn.Next -lt 0) { return }
    $fn.Next = [Environment]::TickCount + 3000
    [void](Update-CrossFortnite)
}
# The height the max offset is a share of: the game window while it is on screen, else Fortnite's own resolution, else the screen.
function Get-CrossGameHeight {
    $o = $script:Overlay
    if ($o -and -not $o.IsDisposed -and $o.Visible -and $o.Target.Height -gt 0) { return [int]$o.Target.Height }
    if ((Test-CrossFollowFortnite) -and $script:CrossFn.Size) { return [int]$script:CrossFn.Size.H }
    try { $c = [Display]::Current(); if ($c[1] -gt 0) { return [int]$c[1] } } catch { }
    return 1080
}
function Sync-CrossFortniteUi {
    $st = $script:UI.Studio; if (-not $st -or $st.IsDisposed) { return }
    $e = Get-CrossPadNow
    $st.SetScreenHeight((Get-CrossGameHeight))
    $tweakOn = -not ($script:CrossFn.R -and $script:CrossFn.R.TweakOff)
    $sum = [string]$e.Summary
    if ((Get-CrossFollowSetting) -and -not (Test-CrossFortnitePicked)) { $sum = (Tx 'Fortnite is not one of your games: your own values are used.') }
    $st.Stick.SetFortnite([bool](Get-CrossFollowSetting), [bool](Test-CrossPadOverride), [bool]$e.Available, $sum, $tweakOn, [int]$e.Zone, [int]$e.Aim, [int]$e.MaxPct, [int]$e.Scale100, $(if ($e.Calibrated) { [int]$e.Inner } else { -1 }), [int]$e.Exp100, [int]$e.Smooth)
}
function Save-CrossFortniteMode {
    $sp = $script:UI.Studio.Stick
    Set-CrossSetting 'crossFollowFortnite' ([bool]$sp.FollowFortnite)
    Set-CrossSetting 'crossPadOverride' ([bool]$sp.OverrideOn)
    Save-Store
    if (-not (Update-CrossFortnite -Force)) { Sync-CrossStyle; Sync-CrossFortniteUi }
}

# ---------- Calibrate from Fortnite (experimental): ReticleWizard in src\ui\ReticleCal.cs ----------
# Captures only while it runs, only the centre of the Fortnite window, only while Fortnite is in front; frames stay in
# memory and are dropped after the analysis. The result waits for Use / Discard; accepted ones go to settings.crossCal.
$script:CrossCal = [pscustomobject]@{ Wizard = $null; Pending = $null; OwnPreview = $false }
function Get-CrossCalList { $s = $script:Store.settings; if ($s.PSObject.Properties['crossCal']) { @($s.crossCal | Where-Object { $_ }) } else { @() } }
function Get-CrossCalNow {
    $h = Get-CrossGameHeight; $w = 0
    $o = $script:Overlay; if ($o -and -not $o.IsDisposed -and $o.Visible -and $o.Target.Width -gt 0) { $w = [int]$o.Target.Width }
    elseif ($script:CrossFn.Size) { $w = [int]$script:CrossFn.Size.W }
    Get-CrossCalFor (Get-CrossCalList) $w $h
}
# One place for the calibration status: the Crosshair studio (Stick panel) and the Sticks utility page both show it.
function Set-CrossCalStatus([string]$Text, [bool]$Pending) {
    $st = $script:UI.Studio
    if ($st -and -not $st.IsDisposed) { $st.Stick.SetCalResult($Text, $Pending) }
    if (Test-Path Function:\Sync-SticksCal) { Sync-SticksCal $Text $Pending }
}
function Set-CrossCalRunning([bool]$On) {
    $st = $script:UI.Studio
    if ($st -and -not $st.IsDisposed) { $st.Stick.SetCalibrating($On) }
    if (Test-Path Function:\Sync-SticksRunning) { Sync-SticksRunning $On }
}
# Forgets the calibration of the current game size (the Sticks page 'Forget calibration').
function Remove-CrossCal {
    $c = Get-CrossCalNow
    if (-not $c) { return $false }
    Set-CrossSetting 'crossCal' @(Get-CrossCalList | Where-Object { -not ($_.w -eq $c.w -and $_.h -eq $c.h) })
    Save-Store
    if ($script:UI.Studio -and -not $script:UI.Studio.IsDisposed) { Sync-CrossStyle; Sync-CrossFortniteUi }
    return $true
}
function Switch-CrossCalibration {
    $cw = $script:CrossCal
    if ($cw.Wizard -and $cw.Wizard.Running) { $cw.Wizard.Cancel(); return }
    if ($script:Headless) { return }
    $st = $script:UI.Studio
    $running = @(Get-RunningProcessNames) -contains [string]$script:App.FortniteProc
    if (-not $running) { Set-CrossCalStatus (Tx 'Start Fortnite first (a match or Creative, reticle visible), then click again.') $false; return }
    if (-not (Test-CrosshairShown)) { $cw.OwnPreview = $true; $script:CrossPreviewUntil = [Environment]::TickCount + 180000; Update-CrossAuto -Force }
    if (-not (Test-CrosshairShown)) { Set-CrossCalStatus ((Tx 'The crosshair window could not be shown: calibration needs it for the steps.')) $false; return }
    if ($cw.Wizard) { $cw.Wizard.Dispose() }
    $wz = New-Object ReticleWizard($script:Overlay)
    $wz.GameProcs = [string[]]@([string]$script:App.FortniteProc)   # Fortnite only
    $wz.Add_Changed({ Invoke-CrossSafe 'save' { $w = $script:CrossCal.Wizard; Set-CrossCalStatus (Tx '{0}. Follow it in Fortnite (shown under the centre).' "$($w.Banner)$(if ($w.CountSec -gt 0) { " ($($w.CountSec) s)" })") $false } })   # i18n: keys
    $wz.Add_Finished({ Invoke-CrossSafe 'save' { Complete-CrossCalibration } })
    $cw.Wizard = $wz; $cw.Pending = $null
    Set-CrossCalRunning $true
    Write-Log INFO 'Calibrate from Fortnite: started'
    $wz.Start()
}
function Format-CrossPadNumbers([int]$MaxPct, [int]$H, [int]$Zone, [int]$Exp100, [int]$Smooth) {
    $ci = [Globalization.CultureInfo]::InvariantCulture
    $px = [Math]::Round($MaxPct * $H / 10000.0, 1)
    Tx 'max {0}% ({1} px), zone {2}%, curve {3}, smoothing {4}%' (Format-Num ($MaxPct / 100.0) '0.00') (Format-Num $px '0.0') $Zone (Format-Num (([Math]::Max(1, $Exp100)) / 100.0) '0.00') $Smooth
}
function Complete-CrossCalibration {
    $cw = $script:CrossCal; $st = $script:UI.Studio; $wz = $cw.Wizard
    if ($cw.OwnPreview) { $cw.OwnPreview = $false; $script:CrossPreviewUntil = [Environment]::TickCount; Update-CrossAuto -Force }
    Set-CrossCalRunning $false
    $r = if ($wz) { $wz.Result } else { $null }
    if (-not $r -or -not $r.Ok) {
        $m = if ($r) { $r.Message } else { (Tx 'Calibration stopped.') }
        Write-Log INFO "Calibrate from Fortnite: $m"
        Set-CrossCalStatus (Tx '{0} Match on screen still works.' $m) $false
        return
    }
    $e = Get-CrossPadNow; $h = [int]$r.AreaH
    $smoothNow = if ($e.Smooth -ge 0) { $e.Smooth } else { [int]$script:Cur.cross.padSmooth }
    $expNow = if ($e.Exp100 -gt 0) { $e.Exp100 } else { [int][Math]::Round([CrossFollow]::CurveExp() * 100) }
    $maxNow = if ($e.MaxPct -gt 0) { $e.MaxPct } else { [int][Math]::Round([int]$script:Cur.cross.padMax * 10000.0 / [Math]::Max(1, $h)) }
    $cal = [pscustomobject]@{ w = [int]$r.AreaW; h = $h; maxPct = [int]$r.MaxPct; zone = [int]$r.Zone; inner = [int]$r.Inner; exp100 = [int]$r.Exp100; smooth = [int]$r.Smooth; at = (Get-Date).ToString('s') }
    $cw.Pending = $cal
    $zoneAfter = if ($cal.zone -gt 0) { $cal.zone } else { $e.Zone }
    $after = Format-CrossPadNumbers $cal.maxPct $h $zoneAfter $(if ($cal.exp100 -gt 0) { $cal.exp100 } else { $expNow }) $(if ($cal.smooth -ge 0) { $cal.smooth } else { $smoothNow })
    $before = Format-CrossPadNumbers $maxNow $h $e.Zone $expNow $smoothNow
    Write-Log INFO "Calibrate from Fortnite: $($r.Message) frames=$($r.Frames) lost=$($r.Lost)"
    Set-CrossCalStatus (Tx "Before: {0}.`nAfter: {1}.`n{2}" $before $after $r.Message) $true
}
function Approve-CrossCalibration {
    $cw = $script:CrossCal; if (-not $cw.Pending) { return }
    Set-CrossSetting 'crossCal' (Add-CrossCal (Get-CrossCalList) $cw.Pending)
    $c = $cw.Pending; $cw.Pending = $null
    Save-Store
    Sync-CrossStyle; Sync-CrossFortniteUi
    $msg = Tx 'Calibration in use (measured at {0}, scales with the game height).' "$($c.w)$($script:Times)$($c.h)"
    if (-not (Get-CrossFollowSetting) -or (Test-CrossPadOverride)) { $msg += ' ' + (Tx 'Turn on Follow Fortnite settings (Override off) to use it.') }
    Set-CrossCalStatus ($msg) $false
}
function Deny-CrossCalibration { $script:CrossCal.Pending = $null; Set-CrossCalStatus ((Tx 'Discarded: nothing changed.')) $false }

# ---------- Fortnite keys (src\core\FortniteKeys.ps1) and the weapon-key crosshair switch ----------
$script:CrossKeys = $null
function Read-CrossKeys {
    $script:CrossKeys = Read-FortniteKeyBindings
    Write-Log INFO "Fortnite keys: $($script:CrossKeys.Message) $((Get-FortniteKeyLines $script:CrossKeys) -join '; ')"
    return $script:CrossKeys
}
function Get-CrossSlotList {
    $s = $script:Store.settings; $raw = @(if ($s.PSObject.Properties['crossSlots']) { $s.crossSlots })
    $out = @()
    for ($i = 0; $i -lt 5; $i++) {
        $x = if ($i -lt $raw.Count) { $raw[$i] } else { $null }
        $out += [pscustomobject]@{ vk = $(if ($x) { Limit-Int (Get-CrossProp $x 'vk' 0) 0 255 0 } else { 0 }); text = $(if ($x) { [string](Get-CrossProp $x 'text' '') } else { '' }); item = $(if ($x) { [string](Get-CrossProp $x 'item' '') } else { '' }) }
    }
    return , $out
}
function Get-CrossSlotsOn { $s = $script:Store.settings; [bool]($s.PSObject.Properties['crossSlotsOn'] -and $s.crossSlotsOn) }
# Fills the slot keys from Fortnite's weapon slots 1-5 (the chosen crosshairs stay).
function Get-CrossSlotsFilled($Slots, $R) {
    $keys = Get-FortniteSlotKeys $R
    for ($i = 0; $i -lt 5; $i++) { if ($keys[$i] -and $keys[$i].Vk -gt 0) { $Slots[$i].vk = [int]$keys[$i].Vk; $Slots[$i].text = [string]$keys[$i].Label } }
    return , $Slots
}
function Sync-CrossKeys {
    $st = $script:UI.Studio; if (-not $st -or $st.IsDisposed) { return }
    $names = @(Get-CrossLibraryItems | ForEach-Object { [string]$_.name })
    $slots = Get-CrossSlotList
    $pick = @($slots | ForEach-Object { $n = $_.item; if ($n) { [Math]::Max(0, [array]::IndexOf($names, $n) + 1) } else { 0 } })
    $st.KeysTab.SetSlots((Get-CrossSlotsOn), [int[]]@($slots | ForEach-Object { $_.vk }), [string[]]@($slots | ForEach-Object { $_.text }), [string[]]$names, [int[]]$pick)
    $k = $script:CrossKeys
    $txt = if (-not $k) { (Tx 'Not read yet.') } elseif ($k.Ok) { "$($k.Message)`n" + ((Get-FortniteKeyLines $k) -join ' | ') } else { $k.Message }
    $st.KeysTab.SetList($txt)
    Sync-CrossPad
}
$script:PadLayoutOrder = @('xbox', 'playstation', 'switch')
function Sync-CrossPad {
    $st = $script:UI.Studio; if (-not $st -or $st.IsDisposed -or -not $script:FortnitePart) { return }
    $m = Get-PadButtonMap
    if (-not $m) { $st.KeysTab.SetPad((Tx 'Not copied yet. The buttons become the button mapping of the controller overlay.'), 0); return }
    $st.KeysTab.SetPad((Get-PadButtonMapLines $m) -join "`n", [Math]::Max(0, [array]::IndexOf($script:PadLayoutOrder, $m.layout)))
}
function Invoke-CrossPadCopy {
    $r = Copy-FortnitePadButtons
    Sync-CrossPad
    Show-Toast $(if ($r.Ok) { Tx 'Buttons copied ({0}). Pick your pad type next to the button.' @($r.Lines).Count } else { $r.Message }) $(if ($r.Ok) { 1 } else { 2 })
}
function Invoke-CrossPadLayout {
    $i = [int]$script:UI.Studio.KeysTab.PadLayout.SelectedIndex
    [void](Set-PadButtonLayout $script:PadLayoutOrder[[Math]::Max(0, [Math]::Min(2, $i))])
    Sync-CrossPad
}
function Save-CrossKeys {
    $kp = $script:UI.Studio.KeysTab
    $names = @(Get-CrossLibraryItems | ForEach-Object { [string]$_.name })
    $slots = @(for ($i = 0; $i -lt 5; $i++) { $p = $kp.SlotPick($i); [pscustomobject]@{ vk = [int]$kp.SlotVk($i); text = [string]$kp.SlotKeyText($i); item = $(if ($p -gt 0 -and $p -le $names.Count) { $names[$p - 1] } else { '' }) } })
    Set-CrossSetting 'crossSlots' $slots
    Set-CrossSetting 'crossSlotsOn' ([bool]$kp.SwitchOn)
    Save-Store
    Update-CrossSlots
}
function Invoke-CrossKeysRead { [void](Read-CrossKeys); Sync-CrossKeys; Show-Toast $script:CrossKeys.Message $(if ($script:CrossKeys.Ok) { 1 } else { 2 }) }
function Invoke-CrossKeysFill {
    if (-not $script:CrossKeys) { [void](Read-CrossKeys) }
    if (-not $script:CrossKeys.Ok) { Sync-CrossKeys; Show-Toast $script:CrossKeys.Message 2; return }
    Set-CrossSetting 'crossSlots' (Get-CrossSlotsFilled (Get-CrossSlotList) $script:CrossKeys)
    Save-Store; Sync-CrossKeys; Update-CrossSlots
    $miss = @(1..5 | Where-Object { -not $script:CrossKeys.Keys.ContainsKey("slot$_") })
    Show-Toast $(if ($miss.Count) { Tx 'Slots filled. Not in Fortnite: slot {0}.' ($miss -join ', ') } else { Tx 'Slots 1 to 5 filled from Fortnite.' }) 1
}
# First visit: reads Fortnite's keys once (about 0.4 s) and, when no slot key was set yet, fills slots 1-5 from them.
function Initialize-CrossKeys {
    if ($script:CrossKeys -or -not (Test-CrossFortnitePicked)) { return }
    $k = Read-CrossKeys
    if (-not $k.Ok) { return }
    $slots = Get-CrossSlotList
    if (@($slots | Where-Object { $_.vk -gt 0 }).Count -eq 0) { Set-CrossSetting 'crossSlots' (Get-CrossSlotsFilled $slots $k); Save-Store }
}
# The watcher (CrossSlots in src\ui\CrossLive.cs): runs only while the crosshair is on screen and the switch is on.
$script:CrossSlotCross = $null
function Update-CrossSlots {
    $o = $script:Overlay
    if (-not $o -or $o.IsDisposed) { if ($script:CrossSlotsW) { $script:CrossSlotsW.On = $false; $script:CrossSlotsW.Update() }; return }
    if (-not $script:CrossSlotsW -or $script:CrossSlotsW.Overlay -ne $o) {
        if ($script:CrossSlotsW) { $script:CrossSlotsW.Dispose() }
        $script:CrossSlotsW = New-Object CrossSlots($o)
        $script:CrossSlotsW.Add_Pressed({ Invoke-CrossSafe 'save' { Use-CrossSlot $script:CrossSlotsW.Slot } })
    }
    $slots = Get-CrossSlotList
    $script:CrossSlotsW.Vk = [int[]]@($slots | ForEach-Object { $_.vk })
    $script:CrossSlotsW.On = Get-CrossSlotsOn
    if (-not $script:CrossSlotsW.On -and $script:CrossSlotCross) { $script:CrossSlotCross = $null; Sync-CrossStyle }
    $script:CrossSlotsW.Update()
}
# Slot pressed: its crosshair from My crosshairs (or back to the normal one); the saved crosshair is not changed.
function Use-CrossSlot([int]$Slot) {
    $slots = Get-CrossSlotList; if ($Slot -lt 0 -or $Slot -ge 5) { return }
    $name = $slots[$Slot].item
    $it = if ($name) { @(Get-CrossLibraryItems | Where-Object { $_.name -eq $name })[0] } else { $null }
    $new = if ($it) { try { New-CrossConfig (ConvertFrom-Json ([string]$it.json)) } catch { $null } } else { $null }
    $script:CrossSlotCross = $new
    Sync-CrossStyle
}
function Sync-CrossCurve {
    if (-not $script:UI.Studio) { return }
    $t = Get-PadTune
    $script:UI.Studio.SetCurveInfo([bool]$t.cross, (Get-PadCurveName ([int]$t.rCurve)))
}

function Set-CrossCurve([bool]$On) {
    $t = Get-PadTune; $t.cross = $On
    Set-PadTune $t
    Sync-CrossCurve
}

# -Shots: the two parts and the tabs, with a generated test picture (never a file of the player).
function Save-CrossShots([string]$Dir) {
    $u = $script:UI
    Show-Page 'Crosshair'; $st = $u.Studio; if (-not $st) { return }
    $snap = {
        param($Name)
        [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 200; [Windows.Forms.Application]::DoEvents()
        $bmp = New-Object Drawing.Bitmap $script:Form.Width, $script:Form.Height
        $script:Form.DrawToBitmap($bmp, (New-Object Drawing.Rectangle 0, 0, $script:Form.Width, $script:Form.Height))
        $bmp.Save((Join-Path $Dir $Name), [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
    }
    $keep = $st.Doc.Clone()
    try {
        $st.SetView(0); $st.ShowTab(0); $st.ApplyReadyMade(5); & $snap 'Crosshair-Presets.png'
        $st.SetReactKind('both'); $st.ShowTab(1); & $snap 'Crosshair-Presets-Reacts.png'
        $st.ShowTab(2); & $snap 'Crosshair-Stick.png'
        $st.Stick.ScrollToEnd(); & $snap 'Crosshair-Stick-bottom.png'
        $st.ShowTab(3); & $snap 'Crosshair-Place.png'
        $st.ShowTab(4); & $snap 'Crosshair-Keys.png'
        $st.ShowTab(0)
        # header with the module on and "Only while playing" (the preset's switch is put back afterwards)
        $mc = [bool]$script:Cur.mCross; $op = [bool]$st.OnlyPlayingSwitch.Checked
        try { $st.ModuleSwitch.Checked = $true; $st.OnlyPlayingSwitch.Checked = $true; $st.ModuleSwitch.Snap(); & $snap 'Crosshair-On.png' }
        finally { $st.ModuleSwitch.Checked = $mc; $st.OnlyPlayingSwitch.Checked = $op; $st.ModuleSwitch.Snap() }
        $st.SetView(1); $st.ShowTab(0); & $snap 'Crosshair-Editor.png'
        $st.ShowTab(1); & $snap 'Crosshair-Editor-Reacts.png'
        # a generated picture (a small orange ring with a transparent centre) and a text layer
        $png = Join-Path ([IO.Path]::GetTempPath()) ("fc-shot-" + [guid]::NewGuid().ToString('N').Substring(0, 8) + '.png')
        $b = New-Object Drawing.Bitmap 48, 48; $g = [Drawing.Graphics]::FromImage($b); $g.SmoothingMode = 'AntiAlias'
        $pen = New-Object Drawing.Pen ([Drawing.Color]::FromArgb(255, 255, 140, 0)), 5; $g.DrawEllipse($pen, 6, 6, 36, 36); $pen.Dispose(); $g.Dispose()
        $b.Save($png, [Drawing.Imaging.ImageFormat]::Png); $b.Dispose()
        $ip = Copy-CrossImage $png; Remove-Item -LiteralPath $png -Force -ErrorAction SilentlyContinue
        $st.ShowTab(0)
        if ($ip) { $st.ImageTarget = -1; $st.SetImage($ip) }
        $st.AddLayer('text'); & $snap 'Crosshair-Editor-Layers.png'
    } finally {
        $st.SetView(0); $st.ApplyShared($keep); $st.Flush()
    }
}