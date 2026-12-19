# Page "Now playing" (module 'nowplaying', nav key NowPlaying): the music that plays on this PC as a card over the screen.
# Model, show rules and the service: src\core\NowPlaying.ps1; the media reader, the card drawing and its window:
# src\ui\NowPlayingOverlay.cs. Two levels, one preview:
#   Simple    layout + theme presets, size, accent and background colour, which info shows, on track change for N seconds
#             or always, hide when paused, only while playing a game. Position: Move on screen (drag the real card).
#   Advanced  tabs Look (any installed font, colours, background style, corners, opacity, text edge, thin rim) | Elements
#             (per element colour, size and offset, cover shape, progress style) | Place (corner, margins, width, padding) |
#             Motion (enter / exit animation, scrolling text) | Games & keys (per-game visibility, hotkeys).
# The master switch is the header pill / store card ('On' / 'Off'): Off = no timer, no reader, no window, no hotkey.
# Event handlers are not closures: they read $this.Tag and call script functions.

$script:NpBinds = New-Object Collections.Generic.List[object]
$script:NpElemSel = 0
$script:NpAdvTab = 0
$script:NpSample = $false      # nothing plays: the preview card stays hidden unless 'Show sample' was pressed
$script:NpAdvTabNames = @('Look', 'Colours', 'Elements', 'Place', 'Motion', 'Lyrics', 'Games, keys')   # i18n: keys
$script:NpBgColors = @('#121216', '#F4F4F6', '#1B2A41', '#2A1B3D', '#143D2B', '#5A1E2E')   # clearly different at swatch size

# ---------- control helpers (each registers a binding, read back by Sync-NowPlayingPage) ----------
function New-NpBind([string]$Field, $Ctl, [string]$Kind, $Values = $null) {
    $b = [pscustomobject]@{ Field = $Field; Ctl = $Ctl; Kind = $Kind; Values = $Values }
    $Ctl.Tag = $b; [void]$script:NpBinds.Add($b)
    return $b
}
function Add-NpSwitch($Parent, [string]$Text, [int]$X, [int]$Y, [int]$W, [string]$Field) {
    $sw = Add-Switch $Parent $Text $X $Y $W
    [void](New-NpBind $Field $sw 'switch')
    $sw.Add_CheckedChanged({ if (-not $script:Loading) { Set-NpField ([string]$this.Tag.Field) ([bool]$this.Checked) } })
    return $sw
}
function Add-NpSeg($Parent, [int]$X, [int]$Y, [int]$W, [string[]]$Items, [string]$Field, $Values) {
    $sg = New-Object Segmented; $sg.SetBounds($X, $Y, $W, 32); $sg.Font = [Th]::H(8.5)
    foreach ($n in $Items) { [void]$sg.Items.Add($n) }
    $Parent.Controls.Add($sg)
    [void](New-NpBind $Field $sg 'seg' @($Values))
    $sg.Add_SelectedChanged({ if (-not $script:Loading -and $this.SelectedIndex -ge 0) { Set-NpField ([string]$this.Tag.Field) $this.Tag.Values[$this.SelectedIndex] } })
    return $sg
}
function Add-NpSlider($Parent, [string]$Text, [int]$X, [int]$Y, [int]$W, [int]$Min, [int]$Max, [scriptblock]$Fmt, [string]$Field, [int]$LabelW = 100, [int]$ValW = 64) {
    $row = Add-SliderRow $Parent $Text $X $Y $W $Min $Max $Fmt $LabelW $ValW
    [void](New-NpBind $Field $row.Slider 'slider' $row)
    $row.Slider.Add_ValueChanged({ if (-not $script:Loading) { Set-NpField ([string]$this.Tag.Field) ([int]$this.Value) } })
    return $row
}
function Add-NpSwatches($Parent, [int]$X, [int]$Y, [int]$W, [string]$Field, [string[]]$Colors) {
    $sw = New-Object Swatches; $sw.SetBounds($X, $Y, $W, 32)
    $sw.Colors = [Drawing.Color[]]@($Colors | ForEach-Object { ConvertTo-Color $_ })
    $Parent.Controls.Add($sw)
    [void](New-NpBind $Field $sw 'swatch')
    $sw.Add_ValueChanged({ if (-not $script:Loading) { Set-NpField ([string]$this.Tag.Field) (ConvertFrom-Color $this.Value) } })
    return $sw
}
# A colour with effects: '#RRGGBB', or a rainbow / gradient / cycle (the shared effects editor of the other overlays). Auto = follows the theme.
function Add-NpMode($Parent, [int]$X, [int]$Y, [int]$W, [string]$Field, [bool]$Auto = $false) {
    $sw = New-Object FcSwatches; $sw.AllowAuto = $Auto; $sw.SetBounds($X, $Y, $W, 32)
    $Parent.Controls.Add($sw)
    [void](New-NpBind $Field $sw 'mode')
    $sw.Add_ValueChanged({ if (-not $script:Loading) { Set-NpField ([string]$this.Tag.Field) $(if ([string]$this.Value -eq 'auto') { '' } else { [string]$this.Value }) } })
    return $sw
}
function Add-NpPanel($Parent, [int]$X, [int]$Y, [int]$W, [int]$H) {
    $p = New-Object Windows.Forms.Panel; $p.BackColor = [Th]::Card; $p.SetBounds($X, $Y, $W, $H)
    $Parent.Controls.Add($p)
    return $p
}

# ---------- page ----------
# 'Only while playing' (one rule for every module, glossary) sits in the header right after the pill.
function Add-NpPlayingHeader($pg) {
    $sw = Add-ModulePlayingSwitch $pg (Tx 'Only while playing')
    [void](New-NpBind 'onlyPlaying' $sw 'switch')
    $sw.Add_CheckedChanged({ if (-not $script:Loading) { Set-NpField ([string]$this.Tag.Field) ([bool]$this.Checked) } })
    return $sw
}
function Build-NowPlayingPage($pg) {
    $u = $script:UI
    $script:NpBinds.Clear()
    Add-PageHeader $pg (Tx 'Now playing')
    $pg.Add_VisibleChanged({ if (-not $this.Visible) { Stop-NowPlayingMove; Sync-NpMoveUi } else { Sync-NowPlayingPage; Update-NowPlayingPreview } })
    # shared module header strip: title, On / Off pill (MainWindow), 'Only while playing', then Simple | Advanced on the right
    [void](Add-NpPlayingHeader $pg)
    $u.NpLevel = Add-ModuleTabs $pg @((Tx 'Simple'), (Tx 'Advanced'))
    $u.NpLevel.Add_SelectedChanged({ if (-not $script:Loading -and $this.SelectedIndex -ge 0) { $c = Get-NowPlayingConfig; $c.advanced = ($this.SelectedIndex -eq 1); Save-NowPlayingSoon; Show-NpLevel } })
    $pct = { param($v) Format-Pct $v }; $px = { param($v) "$v px" }   # i18n-ok

    # --- preview card: the real drawing over a game-like picture; the real track when one plays, else a sample
    $c = Add-Card $pg '' 40 80 760 224
    $u.NpPreview = New-Object NpPreview; $u.NpPreview.SetBounds(16, 14, 728, 136); $c.Controls.Add($u.NpPreview)
    $u.NpStatus = Add-Text $c '' 22 156 716 20 9 'Muted'; $u.NpStatus.AutoEllipsis = $true
    $u.NpMove = Add-PrimaryBtn $c (Tx 'Move on screen') 22 178 150 34
    $u.NpMove.Add_Click({ Switch-NpMove })
    $b = Add-Btn $c (Tx 'Test on screen') 184 178 140 34; $b.Add_Click({ Invoke-NpTestButton })
    $b = Add-Btn $c (Tx 'Reset position') 336 178 140 34; $b.Add_Click({ Reset-NowPlayingPosition; Sync-NowPlayingPage })
    $u.NpMoveHelp = Add-Text $c '' 490 178 250 34 8.5 'Muted'
    # nothing plays: this idle panel stands in for the card (the real card is drawn only for a real track)
    $u.NpIdle = New-Object Windows.Forms.Panel; $u.NpIdle.BackColor = [Th]::Card2; $u.NpIdle.SetBounds(16, 14, 728, 136); $c.Controls.Add($u.NpIdle)
    $l = Add-Text $u.NpIdle (Tx 'Nothing is playing') 0 32 728 28 13 'Text' -Bold; $l.TextAlign = 'MiddleCenter'; $l.Font = [Th]::H(13); $l.BackColor = [Th]::Card2
    $l = Add-Text $u.NpIdle (Tx 'Start music in any player: the card shows up here and on screen.') 0 62 728 22 9.5 'Muted'; $l.TextAlign = 'MiddleCenter'; $l.BackColor = [Th]::Card2
    $b = Add-Btn $u.NpIdle (Tx 'Show sample') 304 92 120 32; $b.Add_Click({ $script:NpSample = $true; Update-NowPlayingPreview })
    $u.NpSampleOff = Add-Btn $c (Tx 'Hide sample') 628 22 100 28; $u.NpSampleOff.Add_Click({ $script:NpSample = $false; Update-NowPlayingPreview })
    $u.NpSampleOff.Visible = $false

    # --- settings card: Simple panel | Advanced panel
    $k = Add-Card $pg '' 40 316 760 324
    $u.NpCard = $k
    $u.NpSimple = Add-NpPanel $k 1 1 758 262
    $u.NpAdv = Add-NpPanel $k 1 1 758 320

    # Simple: column A = look
    $p = $u.NpSimple
    [void](Add-Caption $p (Tx 'Layout') 22 10 336)
    $u.NpLayout = New-Object TCombo; $u.NpLayout.SetBounds(22, 30, 336, 34)   # 6 choices: a dropdown, never a crammed segmented control (docs\REVIEW-v1-beauty.md 18)
    foreach ($n in $script:NpLayoutNames) { [void]$u.NpLayout.Items.Add((Tx $n)) }
    $p.Controls.Add($u.NpLayout)
    $u.NpLayout.Add_SelectionChangeCommitted({ if (-not $script:Loading -and $this.SelectedIndex -ge 0) { Use-NpLayout $script:NpLayouts[$this.SelectedIndex] } })
    [void](Add-Caption $p (Tx 'Theme') 22 70 336)
    $u.NpTheme = New-Object TCombo; $u.NpTheme.SetBounds(22, 90, 336, 34)
    foreach ($t in $script:NpThemes.Values) { [void]$u.NpTheme.Items.Add($t.name) }
    $p.Controls.Add($u.NpTheme)
    $u.NpTheme.Add_SelectionChangeCommitted({ if (-not $script:Loading -and $this.SelectedIndex -ge 0) { Use-NpTheme @($script:NpThemes.Keys)[$this.SelectedIndex] } })
    [void](Add-NpSlider $p 'Size' 22 146 336 50 200 $pct 'scale' 90 60)
    [void](Add-Divider $p 380 14 1 232)
    # Simple: column B = what shows, when
    [void](Add-Caption $p (Tx 'Show') 402 10 336)
    # source app and playing bars: Advanced > Elements; lyrics: Advanced > Lyrics
    $rows = @(@((Tx 'Cover'), 'showArt', 397, 30), @((Tx 'Title'), 'showTitle', 397, 58), @((Tx 'Artist'), 'showArtist', 397, 86),
        @((Tx 'Album'), 'showAlbum', 568, 30), @((Tx 'Progress'), 'showProgress', 568, 58), @((Tx 'Time'), 'showTime', 568, 86))   # i18n-ok
    foreach ($r in $rows) { [void](Add-NpSwitch $p $r[0] $r[2] $r[3] 170 $r[1]) }
    [void](Add-Caption $p (Tx 'When it shows') 402 124 336)
    [void](Add-NpSeg $p 402 144 336 @((Tx 'On track change'), (Tx 'Always')) 'mode' @('change', 'always'))
    $u.NpSeconds = Add-NpSlider $p (Tx 'Show for') 402 182 336 2 60 { param($v) "$v s" } 'seconds' 90 60   # change mode only   # i18n-ok
    [void](Add-NpSwitch $p (Tx 'Hide if paused') 397 220 340 'hidePaused')

    # Advanced
    $p = $u.NpAdv
    $u.NpAdvTabs = New-Object Segmented; $u.NpAdvTabs.SetBounds(22, 10, 716, 32); $u.NpAdvTabs.Font = [Th]::H(8.5)
    foreach ($n in $script:NpAdvTabNames) { [void]$u.NpAdvTabs.Items.Add((Tx $n)) }
    $p.Controls.Add($u.NpAdvTabs)
    $u.NpAdvTabs.Add_SelectedChanged({ if ($this.SelectedIndex -ge 0) { $script:NpAdvTab = $this.SelectedIndex; Show-NpAdvTab } })
    $u.NpAdvPanels = @()
    foreach ($i in 0..6) { $q = Add-NpPanel $p 0 52 758 262; $q.Visible = ($i -eq 0); $u.NpAdvPanels += $q }

    # Look
    $q = $u.NpAdvPanels[0]
    [void](Add-Caption $q 'Font' 22 2 336)
    $u.NpFontBtn = Add-Btn $q 'Inter' 22 22 336 34; $u.NpFontBtn.Add_Click({ Show-NpFontPicker $true })
    [void](Add-NpSwitch $q (Tx 'Bold title') 17 62 340 'bold')
    [void](Add-Caption $q (Tx 'Background') 22 98 336)
    [void](Add-NpSeg $q 22 118 336 @((Tx 'Solid'), (Tx 'Outline'), (Tx 'None')) 'bgStyle' @('solid', 'outline', 'none'))
    [void](Add-NpSlider $q (Tx 'Background opacity') 22 154 336 10 100 $pct 'bgAlpha' 140 60)
    [void](Add-NpSlider $q (Tx 'Corners') 22 188 336 0 40 $px 'radius' 140 60)
    [void](Add-Divider $q 380 6 1 232)
    [void](Add-NpSlider $q (Tx 'Card opacity') 402 22 336 20 100 $pct 'opacity' 120 60)
    [void](Add-NpSlider $q (Tx 'Text edge') 402 62 336 0 3 { param($v) if ($v -eq 0) { Tx 'Off' -C fade } else { "$v px" } } 'edge' 120 60)   # i18n-ok
    [void](Add-NpSwitch $q (Tx 'Rim line') 397 104 130 'rim')
    [void](Add-NpSeg $q 536 102 202 @((Tx 'Soft'), 'Accent') 'rimColor' @('soft', 'accent'))
    $u.NpLookReset = Add-Btn $q (Tx 'Reset look') 402 196 140 36
    $u.NpLookReset.Add_Click({ [void](Reset-NowPlayingLook); Sync-NowPlaying; Sync-NowPlayingPage; Show-Toast (Tx 'Look back to default') 1 })
    # font picker over the Look tab: search + every installed family in its own typeface
    $fp = Add-NpPanel $q 0 0 758 248; $fp.Visible = $false; $u.NpFontPop = $fp
    $u.NpFontSearch = New-Object TInput; $u.NpFontSearch.SetBounds(22, 4, 330, 34); $u.NpFontSearch.Placeholder = (Tx 'Search fonts')
    $u.NpFontSearch.Add_TextChanged({ $script:UI.NpFontList.Filter = [string]$this.Text })
    $fp.Controls.Add($u.NpFontSearch)
    $l = Add-Text $fp (Tx 'Click a font to use it.') 364 4 250 34 8.5 'Muted'; $l.TextAlign = 'MiddleLeft'
    $b = Add-Btn $fp (Tx 'Close') 628 4 110 34; $b.Add_Click({ Show-NpFontPicker $false })
    $u.NpFontList = New-Object FontPickerList; $u.NpFontList.SetBounds(22, 44, 716, 200)
    $u.NpFontList.Add_Picked({ param($s, $e) Select-NpFont $e.Name })
    $u.NpFontList.Add_FavToggled({ param($s, $e) Switch-NpFontStar $e.Name })
    $fp.Controls.Add($u.NpFontList)

    # Colours
    $q = $u.NpAdvPanels[1]
    [void](Add-Caption $q 'Accent' 22 2 336)
    [void](Add-NpMode $q 18 22 340 'accent')
    [void](Add-NpSwitch $q (Tx 'Take the accent from the cover') 17 62 340 'coverColors')
    [void](Add-Caption $q (Tx 'Background') 22 104 336)
    [void](Add-NpSwatches $q 18 124 340 'bg' $script:NpBgColors)
    [void](Add-Divider $q 380 6 1 232)
    [void](Add-Caption $q (Tx 'Text colour') 402 2 336)
    [void](Add-NpMode $q 398 22 340 'text')
    [void](Add-Caption $q (Tx 'Secondary text colour') 402 62 336)
    [void](Add-NpMode $q 398 82 340 'sub')

    # Elements: one element at a time
    $q = $u.NpAdvPanels[2]
    [void](Add-Caption $q (Tx 'Element') 22 2 336)
    $u.NpElemCombo = Add-Combo $q @($script:NpElemNames | ForEach-Object { Tx $_ }) 22 22 336
    $u.NpElemCombo.Add_SelectionChangeCommitted({ if ($this.SelectedIndex -ge 0) { $script:NpElemSel = $this.SelectedIndex; Sync-NpElemControls } })
    $u.NpElemColCap = Add-Caption $q (Tx 'Colour') 22 66 200
    $u.NpElemCol = New-Object FcSwatches; $u.NpElemCol.AllowAuto = $true; $u.NpElemCol.SetBounds(18, 86, 340, 32); $q.Controls.Add($u.NpElemCol)
    $u.NpElemCol.Add_ValueChanged({ if (-not $script:Loading) { Set-NpElField 'color' $(if ([string]$this.Value -eq 'auto') { '' } else { [string]$this.Value }) } })
    $u.NpElemSize = Add-SliderRow $q (Tx 'Size') 22 126 336 0 48 { param($v) if ($v -eq 0) { (Tx 'Auto') } else { "$v px" } } 100 64   # i18n-ok
    $u.NpElemSize.Slider.Add_ValueChanged({ if (-not $script:Loading) { Set-NpElSize ([int]$this.Value) } })
    $u.NpElemDx = Add-SliderRow $q (Tx 'Move right') 22 160 336 -80 80 { param($v) "$v px" } 100 64   # i18n-ok
    $u.NpElemDx.Slider.Add_ValueChanged({ if (-not $script:Loading) { Set-NpElField 'dx' ([int]$this.Value) } })
    $u.NpElemDy = Add-SliderRow $q (Tx 'Move down') 22 194 336 -80 80 { param($v) "$v px" } 100 64   # i18n-ok
    $u.NpElemDy.Slider.Add_ValueChanged({ if (-not $script:Loading) { Set-NpElField 'dy' ([int]$this.Value) } })
    [void](Add-Divider $q 380 6 1 232)
    $u.NpShapeCap = Add-Caption $q (Tx 'Cover shape') 402 2 336
    $u.NpShape = Add-NpSeg $q 402 22 336 @((Tx 'Square'), (Tx 'Rounded'), (Tx 'Circle')) 'artShape' @('square', 'rounded', 'circle')
    $u.NpProgCap = Add-Caption $q (Tx 'Progress style') 402 2 336
    $u.NpProg = Add-NpSeg $q 402 22 336 @((Tx 'Knob'), (Tx 'Bar'), (Tx 'Line'), (Tx 'Dots'), (Tx 'Blocks')) 'progStyle' $script:NpProgStyles
    $u.NpProgH = Add-NpSlider $q (Tx 'Thickness') 402 64 336 2 14 $px 'progH' 100 64
    $u.NpElemNote = Add-Text $q (Tx 'Offsets move the element inside the card. Colours set to Auto follow the theme.') 403 110 335 40 8.5 'Muted'
    [void](Add-NpSwitch $q (Tx 'Show source app') 397 160 340 'showApp')
    [void](Add-NpSwitch $q (Tx 'Show playing bars') 397 192 340 'showEq')

    # Place
    $q = $u.NpAdvPanels[3]
    [void](Add-Caption $q (Tx 'Corner') 22 2 336)
    $u.NpAnchor = Add-Combo $q @($script:NpAnchorNames | ForEach-Object { Tx $_ }) 22 22 336
    $u.NpAnchor.Add_SelectionChangeCommitted({ if ($this.SelectedIndex -ge 0) { Set-NpField 'anchor' $script:NpAnchors[$this.SelectedIndex] } })
    [void](Add-NpSlider $q (Tx 'From the side') 22 66 336 0 400 $px 'offX' 110 64)
    [void](Add-NpSlider $q (Tx 'From top / bottom') 22 100 336 0 400 $px 'offY' 110 64)
    [void](Add-NpSlider $q (Tx 'Card width') 22 144 336 0 700 { param($v) if ($v -eq 0) { (Tx 'Auto') } else { "$v px" } } 'width' 110 64)   # i18n-ok
    [void](Add-NpSlider $q (Tx 'Inner space') 22 178 336 4 32 $px 'pad' 110 64)
    [void](Add-NpSlider $q (Tx 'Cover size') 22 212 336 0 220 { param($v) if ($v -eq 0) { (Tx 'Auto') } else { "$v px" } } 'artSize' 110 64)   # i18n-ok
    [void](Add-Divider $q 380 6 1 232)
    [void](Add-Text $q (Tx 'Dragging the card makes the corner Free.') 403 6 335 24 9 'Muted')
    $u.NpPlaceNote = Add-Text $q '' 403 84 335 40 9 'Text'

    # Motion
    $q = $u.NpAdvPanels[4]
    [void](Add-Caption $q (Tx 'When it appears') 22 2 336)
    [void](Add-NpSeg $q 22 22 336 @($script:NpFxNames | ForEach-Object { Tx $_ }) 'enter' $script:NpFx)
    [void](Add-Caption $q (Tx 'When it leaves') 22 66 336)
    [void](Add-NpSeg $q 22 86 336 @($script:NpFxNames | ForEach-Object { Tx $_ }) 'exit' $script:NpFx)
    [void](Add-NpSlider $q (Tx 'Duration') 22 130 336 100 1500 { param($v) "$v ms" } 'animMs' 110 70)   # i18n-ok
    [void](Add-Divider $q 380 6 1 232)
    [void](Add-Caption $q (Tx 'Long text') 402 2 336)
    [void](Add-NpSeg $q 402 22 336 @((Tx 'Cut with ...'), (Tx 'Scroll if long'), (Tx 'Always scroll')) 'scroll' @('off', 'auto', 'always'))
    [void](Add-NpSlider $q (Tx 'Scroll speed') 402 66 336 10 120 { param($v) "$v px/s" } 'scrollSpeed' 110 70)   # i18n-ok
    [void](Add-Text $q (Tx 'Moves only while the card shows.') 403 104 335 22 9.5 'Muted')
    [void](Add-Caption $q (Tx 'Idle motion') 402 146 336)
    [void](Add-NpSeg $q 402 166 336 @($script:NpMotionNames | ForEach-Object { Tx $_ }) 'motion' $script:NpMotions)
    [void](Add-NpSlider $q (Tx 'Motion speed') 402 204 336 1 10 { param($v) "$v" } 'motionSpeed' 110 40)
    [void](Add-Caption $q (Tx 'Rainbow and colour effects') 22 170 336)
    [void](Add-NpSwitch $q (Tx 'Same clock as the other overlays') 17 190 346 'syncFx')
    [void](Add-Text $q (Tx 'On: rainbow runs in step with your other overlays. Off: starts over each time the card appears.') 23 220 340 40 8 'Muted')

    # Lyrics: column A = on, behaviour and what is sent; column B = how the lines look (position: Place, or drag the card)
    $q = $u.NpAdvPanels[5]
    [void](Add-Caption $q (Tx 'Synced lyrics') 22 2 336)
    $u.NpLyrOn = Add-NpSwitch $q (Tx 'Show lyrics (looks them up online)') 17 22 346 'lyrics'
    [void](Add-Caption $q (Tx 'When the line changes') 22 60 336)
    [void](Add-NpSeg $q 22 80 336 @($script:NpLyricAnimNames | ForEach-Object { Tx $_ }) 'lyricsAnim' $script:NpLyricAnims)
    [void](Add-NpSlider $q (Tx 'Lines shown') 22 122 336 1 5 { param($v) "$v" } 'lyricsLines' 110 40)
    [void](Add-NpSlider $q (Tx 'Timing') 22 156 336 -3000 3000 { param($v) if ($v -eq 0) { (Tx 'On time') } elseif ($v -gt 0) { Tx '{0} ms late' $v } else { Tx '{0} ms early' (-$v) } } 'lyricsOffset' 80 90)
    $u.NpLyricStatus = Add-Text $q '' 23 196 340 60 8.5 'Muted'
    [void](Add-Divider $q 380 6 1 232)
    [void](Add-Caption $q (Tx 'Font') 402 2 336)
    $u.NpLyrFontBtn = Add-Btn $q '' 402 22 222 34; $u.NpLyrFontBtn.Add_Click({ Show-NpFontPicker $true 'lyricsFont' })
    $b = Add-Btn $q (Tx 'Card font') 632 22 106 34; $b.Add_Click({ Set-NpField 'lyricsFont' ''; Sync-NowPlayingPage })
    $u.NpLyrSize = Add-SliderRow $q (Tx 'Size') 402 64 336 0 48 { param($v) if ($v -eq 0) { (Tx 'Auto') } else { "$v px" } } 100 64   # i18n-ok
    $u.NpLyrSize.Slider.Add_ValueChanged({ if (-not $script:Loading) { Set-NpLyricEl 'size' ([int]$this.Value) } })
    [void](Add-Caption $q (Tx 'Sung line') 402 100 160)
    $u.NpLyrCol = New-Object FcSwatches; $u.NpLyrCol.AllowAuto = $true; $u.NpLyrCol.SetBounds(398, 120, 340, 32); $q.Controls.Add($u.NpLyrCol)
    $u.NpLyrCol.Add_ValueChanged({ if (-not $script:Loading) { Set-NpLyricEl 'color' $(if ([string]$this.Value -eq 'auto') { '' } else { [string]$this.Value }) } })
    [void](Add-Caption $q (Tx 'Other lines') 402 156 120)
    [void](Add-NpSwitch $q (Tx 'Fainter') 600 152 138 'lyricsFade')
    [void](Add-NpMode $q 398 176 340 'lyricsDim' $true)
    [void](Add-NpSeg $q 402 220 336 @((Tx 'Auto'), (Tx 'Left'), (Tx 'Centre'), (Tx 'Right')) 'lyricsAlign' @('auto', 'left', 'center', 'right'))

    # Games and keys
    $q = $u.NpAdvPanels[6]
    [void](Add-Caption $q (Tx 'Show only while one of these runs') 22 2 336)
    $u.NpGamePanel = Add-NpPanel $q 22 24 336 150
    $u.NpGameNote = Add-Text $q '' 23 180 336 60 8.5 'Muted'
    [void](Add-Divider $q 380 6 1 232)
    [void](Add-Caption $q (Tx 'Shortcuts') 402 2 336)
    $y = 24; $labels = Get-NowPlayingHotkeyLabels
    foreach ($key in $script:NpHotkeyKeys) {
        $l = Add-Text $q $labels[$key] 402 $y 150 30 9.5 'Text'; $l.TextAlign = 'MiddleLeft'
        $hb = New-Object HotkeyBox; $hb.SetBounds(560, $y, 178, 30); $hb.Tag = $key
        $hb.Add_Committed({ Set-HotkeyFromBox $this })
        $hb.Add_CaptureChanged({ if ($this.Capturing) { Suspend-AppHotkeys } else { Complete-HotkeyCapture } })
        $q.Controls.Add($hb); $u["HkBox_$key"] = $hb
        $y += 40
    }
    [void](Add-Text $q (Tx 'Click a box, press the keys. Backspace clears.') 403 ($y + 4) 335 24 8.5 'Muted')

    $was = $script:Loading; $script:Loading = $true
    try { Sync-NowPlayingPage } finally { $script:Loading = $was }
    Show-NpLevel
    Update-NowPlayingPreview
}

# ---------- showing the level / tab ----------
function Show-NpLevel {
    $u = $script:UI
    if (-not $u.NpSimple) { return }
    $adv = [bool](Get-NowPlayingConfig).advanced
    $u.NpSimple.Visible = -not $adv; $u.NpAdv.Visible = $adv
    $u.NpCard.Height = if ($adv) { 322 } else { 264 }   # the card is as tall as what it holds
    if ($adv) { Show-NpAdvTab; Sync-NpGameList }
}
function Show-NpAdvTab {
    $u = $script:UI
    if (-not $u.NpAdvPanels) { return }
    for ($i = 0; $i -lt $u.NpAdvPanels.Count; $i++) { $u.NpAdvPanels[$i].Visible = ($i -eq $script:NpAdvTab) }
    $fp = $u.NpFontPop
    if ($fp -and $fp.Visible -and $fp.Parent -ne $u.NpAdvPanels[$script:NpAdvTab]) { Show-NpFontPicker $false }
    if ($script:NpAdvTab -eq 6) { Sync-NpGameList }
}

# ---------- model calls from the controls ----------
function Set-NpField([string]$Name, $Value) {
    if ($script:Loading) { return }
    $c = Get-NowPlayingConfig
    if (-not $c.PSObject.Properties[$Name]) { return }
    $c.$Name = $Value
    if ($Name -in 'bg', 'text', 'sub', 'accent', 'bgStyle', 'bgAlpha', 'edge') { if ($c.theme -ne 'custom') { $c.theme = 'custom'; Sync-NpPresetSel } }
    if ($Name -eq 'layout') { Sync-NpPresetSel }
    $clean = ConvertTo-NowPlayingConfig $c
    foreach ($p in $clean.PSObject.Properties) { if ($p.Name -ne 'el' -and $p.Name -ne 'games') { $c.($p.Name) = $p.Value } }   # clamped (a slider can never store a bad value)
    Save-NowPlayingSoon
    Sync-NowPlaying
    if ($Name -eq 'anchor') { Sync-NpPlaceNote }
    if ($Name -eq 'mode') { Sync-NpSecondsVis }
    if ($Name -eq 'lyrics' -and $Value -and (Get-Command Show-Toast -ErrorAction SilentlyContinue)) { Show-Toast (Tx 'Lyrics on: the artist and title are sent to lrclib.net to find them') 3 }
}
function Set-NpElField([string]$Field, $Value) {
    if ($script:Loading) { return }
    $c = Get-NowPlayingConfig; $e = $script:NpElems[$script:NpElemSel]
    if ($e -eq 'art' -and $Field -eq 'color') { return }
    $c.el.$e.$Field = $Value
    $c.el.$e = ConvertTo-NpEl $c.el.$e
    if ($Field -eq 'color') { if ($c.theme -ne 'custom') { $c.theme = 'custom'; Sync-NpPresetSel } }
    Save-NowPlayingSoon; Sync-NowPlaying
}
# Size slider: the cover's size lives in artSize (0..220), the others in their element (0..48).
# The sung line's own colour and size (the lyrics element: Elements > Lyrics shows the same values).
function Set-NpLyricEl([string]$Field, $Value) {
    if ($script:Loading) { return }
    $c = Get-NowPlayingConfig
    $c.el.lyrics.$Field = $Value
    $c.el.lyrics = ConvertTo-NpEl $c.el.lyrics
    Save-NowPlayingSoon; Sync-NowPlaying
}
function Set-NpElSize([int]$V) {
    if ($script:Loading) { return }
    if ($script:NpElems[$script:NpElemSel] -eq 'art') { Set-NpField 'artSize' $(if ($V -gt 0) { [Math]::Max(24, $V) } else { 0 }) } else { Set-NpElField 'size' $V }
}
function Use-NpLayout([string]$Layout) {
    $c = Get-NowPlayingConfig
    if (Set-NowPlayingLayout $c $Layout) { Save-NowPlayingSoon; Sync-NowPlaying; Sync-NowPlayingPage }
}
function Use-NpTheme([string]$Theme) {
    $c = Get-NowPlayingConfig
    if (Set-NowPlayingTheme $c $Theme) { Save-NowPlayingSoon; Sync-NowPlaying; Sync-NowPlayingPage }
}
function Switch-NpMove {
    if (Test-NowPlayingMoving) { Stop-NowPlayingMove }
    elseif (-not (Test-NowPlayingRunning)) { Show-Toast (Tx 'Switch Now playing on first') 2; return }
    else { [void](Start-NowPlayingMove) }
    Sync-NpMoveUi
}
function Sync-NpMoveUi {
    $u = $script:UI
    if (-not $u.NpMove) { return }
    $m = Test-NowPlayingMoving
    $u.NpMove.Text = if ($m) { (Tx 'Done') } else { (Tx 'Move on screen') }
    $u.NpMoveHelp.Text = if ($m) { (Tx 'Drag the card where you want it, then Done.') } else { '' }
    $u.NpMove.Invalidate()
}
function Invoke-NpTestButton {
    if (-not (Test-NowPlayingRunning)) { Show-Toast (Tx 'Switch Now playing on first') 2; return }
    [void](Show-NowPlayingTest)
}
$script:NpFontField = 'font'   # what the picker sets: font (the card) or lyricsFont
function Show-NpFontPicker([bool]$On = $true, [string]$Field = 'font') {
    $u = $script:UI
    if (-not $u.NpFontPop) { return }
    if ($On) {
        $script:NpFontField = $Field
        # one picker for both fonts: it lies over the tab of the button that opened it
        $host_ = $u.NpAdvPanels[$(if ($Field -eq 'lyricsFont') { 5 } else { 0 })]
        if ($u.NpFontPop.Parent -ne $host_) { $u.NpFontPop.Parent.Controls.Remove($u.NpFontPop); $host_.Controls.Add($u.NpFontPop) }
        $u.NpFontSearch.Text = ''
        $cur = [string](Get-NowPlayingConfig).$Field; if (-not $cur) { $cur = [string](Get-NowPlayingConfig).font }
        Set-FontPickerLists $u.NpFontList $cur
        $u.NpFontList.Filter = ''
        $u.NpFontPop.Visible = $true; $u.NpFontPop.BringToFront()
        if (-not $script:Headless) { [void]$u.NpFontSearch.Focus() }
    } else { $u.NpFontPop.Visible = $false }
}
# Favourite / recent fonts: the one shared store of the Decor font picker (Set-FontPickerLists / Switch-FontPickerStar, src\core\Decor.ps1).
function Switch-NpFontStar([string]$Name) { Switch-FontPickerStar $script:UI.NpFontList $Name }
function Select-NpFont([string]$Name) {
    if (Get-Command Add-DecorRecentFont -ErrorAction SilentlyContinue) { [void](Add-DecorRecentFont $Name) }
    Set-NpField $script:NpFontField (ConvertTo-NpFont $Name)
    if ($script:NpFontField -eq 'lyricsFont') { Sync-NowPlayingPage }
    Show-NpFontPicker $false
    Sync-NowPlayingPage
}
function Switch-NpGame([string]$Id, [bool]$On) {
    if ($script:Loading) { return }
    $c = Get-NowPlayingConfig
    $l = @(@($c.games) | Where-Object { $_ -ne $Id })
    if ($On) { $l += $Id }
    $c.games = ConvertTo-NpGameList $l
    Save-NowPlayingSoon; Sync-NowPlaying; Sync-NpGameList
}

# ---------- page in step with the settings ----------
function Sync-NpPresetSel {
    $u = $script:UI; $c = Get-NowPlayingConfig
    if (-not $u.NpLayout) { return }
    $was = $script:Loading; $script:Loading = $true
    try {
        $u.NpLayout.SelectedIndex = [Array]::IndexOf($script:NpLayouts, $c.layout)
        $ti = [Array]::IndexOf(@($script:NpThemes.Keys), $c.theme); $u.NpTheme.SelectedIndex = $ti; if ($ti -lt 0) { $u.NpTheme.Text = (Tx 'Custom') }   # custom = none selected
    } finally { $script:Loading = $was }
}
# 'Show for N seconds' only exists in the "On track change" mode.
function Sync-NpSecondsVis {
    $u = $script:UI; $r = $u.NpSeconds; if (-not $r) { return }
    $on = ((Get-NowPlayingConfig).mode -eq 'change')
    $r.Label.Visible = $r.Slider.Visible = $r.Value.Visible = $on
}
function Sync-NpPlaceNote {
    $u = $script:UI; if (-not $u.NpPlaceNote) { return }
    $c = Get-NowPlayingConfig
    $u.NpPlaceNote.Text = if ($c.anchor -eq 'free') { Tx 'Free position: {0} % across, {1} % down' ([Math]::Round($c.x / 10)) ([Math]::Round($c.y / 10)) } else { Tx 'Corner: {0}' (Tx $script:NpAnchorNames[[Array]::IndexOf($script:NpAnchors, $c.anchor)]) }
}
function Sync-NpElemControls {
    $u = $script:UI; if (-not $u.NpElemCombo) { return }
    $c = Get-NowPlayingConfig; $e = $script:NpElems[$script:NpElemSel]; $el = $c.el.$e
    $was = $script:Loading; $script:Loading = $true
    try {
        $u.NpElemCombo.SelectedIndex = $script:NpElemSel
        $isArt = ($e -eq 'art'); $isProg = ($e -eq 'progress')
        foreach ($x in $u.NpElemColCap, $u.NpElemCol) { $x.Visible = -not $isArt }
        $u.NpElemSize.Label.Visible = $u.NpElemSize.Slider.Visible = $u.NpElemSize.Value.Visible = -not $isProg
        $u.NpElemSize.Label.Text = if ($isArt) { (Tx 'Cover size') } else { 'Size' }
        $u.NpElemSize.Slider.Maximum = if ($isArt) { 220 } else { 48 }
        Set-SliderRow $u.NpElemSize $(if ($isArt) { $c.artSize } else { $el.size })
        Set-SliderRow $u.NpElemDx $el.dx; Set-SliderRow $u.NpElemDy $el.dy
        $u.NpElemCol.Value = if ($el.color) { [string]$el.color } else { 'auto' }; $u.NpElemCol.Invalidate()
        $u.NpShapeCap.Visible = $u.NpShape.Visible = $isArt
        $u.NpProgCap.Visible = $u.NpProg.Visible = $isProg
        $u.NpProgH.Label.Visible = $u.NpProgH.Slider.Visible = $u.NpProgH.Value.Visible = $isProg
    } finally { $script:Loading = $was }
}
function Sync-NpGameList {
    $u = $script:UI; if (-not $u.NpGamePanel) { return }
    $c = Get-NowPlayingConfig
    $was = $script:Loading; $script:Loading = $true
    try {
        foreach ($x in @($u.NpGamePanel.Controls | ForEach-Object { $_ })) { $u.NpGamePanel.Controls.Remove($x); $x.Dispose() }
        $ids = if (Get-Command Get-SelectedGameIds -ErrorAction SilentlyContinue) { @(Get-SelectedGameIds) } else { @('fortnite') }
        foreach ($g in @($c.games)) { if ($ids -notcontains $g) { $ids += $g } }   # a game ticked earlier stays listed
        $y = 0
        foreach ($id in ($ids | Select-Object -First 5)) {
            $info = if (Get-Command Get-GameInfo -ErrorAction SilentlyContinue) { Get-GameInfo $id } else { $null }
            $name = if ($info) { [string]$info.Name } else { [string]$id }
            $sw = Add-Switch $u.NpGamePanel $name -5 $y 340; $sw.Tag = $id; $sw.Checked = (@($c.games) -contains $id)
            $sw.Add_CheckedChanged({ if (-not $script:Loading) { Switch-NpGame ([string]$this.Tag) ([bool]$this.Checked) } })
            $y += 30
        }
    } finally { $script:Loading = $was }
    $u.NpGameNote.Text = if (@($c.games).Count) { (Tx 'The card shows only while one of the ticked games runs.') } else { (Tx 'Nothing ticked: any game, any time.') }
}

function Sync-NowPlayingPage {
    $u = $script:UI
    if (-not $u.NpSimple) { return }
    $c = Get-NowPlayingConfig
    $was = $script:Loading; $script:Loading = $true
    try {
        foreach ($b in $script:NpBinds) {
            $v = $c.($b.Field)
            switch ($b.Kind) {
                'switch' { $b.Ctl.Checked = [bool]$v }
                'seg' { $b.Ctl.SetSelectedSilently([Array]::IndexOf($b.Values, [string]$v)) }
                'slider' { Set-SliderRow $b.Values ([int]$v) }
                'swatch' { $b.Ctl.Value = ConvertTo-Color ([string]$v); $b.Ctl.Invalidate() }
                'mode' { $b.Ctl.Value = $(if ($v) { [string]$v } else { 'auto' }) }
            }
        }
        $u.NpLevel.SetSelectedSilently($(if ($c.advanced) { 1 } else { 0 }))
        $u.NpAdvTabs.SetSelectedSilently($script:NpAdvTab)
        $u.NpFontBtn.Text = [string]$c.font
        if ($u.NpLyrFontBtn) {
            $u.NpLyrFontBtn.Text = if ($c.lyricsFont) { [string]$c.lyricsFont } else { Tx 'Same as the card ({0})' ([string]$c.font) }
            Set-SliderRow $u.NpLyrSize ([int]$c.el.lyrics.size)
            $u.NpLyrCol.Value = $(if ($c.el.lyrics.color) { [string]$c.el.lyrics.color } else { 'auto' })
        }
        $u.NpAnchor.SelectedIndex = [Math]::Max(0, [Array]::IndexOf($script:NpAnchors, $c.anchor))
    } finally { $script:Loading = $was }
    Sync-NpPresetSel; Sync-NpElemControls; Sync-NpPlaceNote; Sync-NpMoveUi; Sync-NpSecondsVis
    if ($c.advanced) { Sync-NpGameList }
    foreach ($k in $script:NpHotkeyKeys) { $hb = $u["HkBox_$k"]; if ($hb) { $hb.Value = Get-HotkeyBinding $k } }
    Update-NowPlayingPreview
}

# The preview and the status line: the real track when one plays, else a sample track.
function Update-NowPlayingPreview {
    $u = $script:UI
    if (-not $u -or -not $u.NpPreview) { return }
    $c = Get-NowPlayingConfig
    $info = $script:Np.Info
    $real = [bool]($info -and $info.Available -and $info.HasTrack)
    try { $u.NpPreview.Set((New-NpStyle $c), $(if ($real) { $info } else { [NpInfo]::Sample() })) } catch { }
    # the card is drawn only for a real track; with nothing playing the idle panel shows (or a sample, on request)
    $sample = (-not $real) -and [bool]$script:NpSample
    if ($u.NpIdle) { $u.NpIdle.Visible = (-not $real) -and (-not $sample) }
    $u.NpPreview.Visible = $real -or $sample
    if ($u.NpSampleOff) { $u.NpSampleOff.Visible = $sample; if ($sample) { $u.NpSampleOff.BringToFront() } }
    $u.NpStatus.Text = if (-not $c.on) { (Tx 'Off. Switch it on to read the music playing on this PC.') }
        elseif (-not (Test-NowPlayingRunning)) { (Tx 'Starting...') }
        elseif ($real) { Get-NpStatusText $info }
        elseif ($sample) { (Tx 'Sample track. Nothing is playing.') }
        else { Get-NpStatusText $info }
    $net = Test-NetAllowed
    if ($c.lyrics) { $u.NpStatus.Text += '  |  ' + $(if ($net) { Tx 'Lyrics on: the track names are sent to lrclib.net.' } else { Tx 'Offline: lyrics need the internet.' }) }
    if ($u.NpLyrOn) { $u.NpLyrOn.Enabled = $net }
    if ($u.NpLyricStatus -and -not $net) { $u.NpLyricStatus.Text = (Tx 'Offline: lyrics need the internet.') + "`n" + (Tx 'Turn it on in Settings.') }
    if ($u.NpLyricStatus -and $net) {
        $m = $script:Np.Media
        $u.NpLyricStatus.Text = (Tx 'Sends artist, title, album and length to lrclib.net.') + "`n" + $(if (-not $c.lyrics) { (Tx 'Lyrics are off.') } elseif (-not $m) { (Tx 'Starts with the module.') } elseif ($info -and $info.HasTrack -and $info.DurationSec -le 0) { (Tx 'This player gives no timeline, so no synced lyrics.') } else { switch ($m.Lyrics.State) { 'loading' { (Tx 'Looking for lyrics...') } 'found' { (Tx 'Lyrics found for this track.') } 'none' { (Tx 'No lyrics found for this track: nothing is shown.') } 'error' { (Tx 'Could not reach lrclib.net.') } default { (Tx 'Waiting for a track.') } } })
    }
}

# -Shots: Simple, every Advanced tab, the five layouts over a game-like picture, the six themes.
function Save-NowPlayingShots([string]$Dir) {
    if (-not (Get-Command Save-FormShot -ErrorAction SilentlyContinue)) { return }
    $c = Get-NowPlayingConfig; $keep = $c.PSObject.Copy(); $keepTab = $script:NpAdvTab; $keepSample = $script:NpSample
    try {
        $script:NpSample = $false; $c.advanced = $false; Show-Page 'NowPlaying'; Sync-NowPlayingPage; Show-NpLevel
        Save-FormShot $Dir 'NowPlaying-idle'   # nothing plays: the card is not drawn   # i18n-ok
        $script:NpSample = $true   # shots show the card even when no player runs
        $c.advanced = $false; Show-Page 'NowPlaying'; Sync-NowPlayingPage; Show-NpLevel
        Save-FormShot $Dir 'NowPlaying-simple'   # i18n-ok
        $c.advanced = $true; Show-NpLevel; Sync-NowPlayingPage
        foreach ($i in 0..6) { $script:NpAdvTab = $i; Sync-NowPlayingPage; Show-NpAdvTab; Save-FormShot $Dir ("NowPlaying-advanced-" + @('look', 'colours', 'elements', 'place', 'motion', 'lyrics', 'games')[$i]) }
        $script:NpElemSel = 6; Sync-NpElemControls; $script:NpAdvTab = 2; Sync-NowPlayingPage; Show-NpAdvTab; Save-FormShot $Dir 'NowPlaying-advanced-elements-time'   # i18n-ok
        if ('NpRenderer' -as [type]) {
            $info = [NpInfo]::Sample(); $bits = @()
            foreach ($l in $script:NpLayouts) {
                $s = New-Object NpStyle; $cc = ConvertTo-NowPlayingConfig $null; [void](Set-NowPlayingLayout $cc $l)
                $cc.showApp = $true; $cc.showTime = $true
                $bits += [NpRenderer]::Render((New-NpStyle $cc), $info, $null, 0)
            }
            foreach ($t in $script:NpThemes.Keys) {
                $cc = ConvertTo-NowPlayingConfig $null; [void](Set-NowPlayingTheme $cc $t)
                $bits += [NpRenderer]::Render((New-NpStyle $cc), $info, $null, 0)
            }
            $w = 0; $h = 0; foreach ($b in $bits) { $w = [Math]::Max($w, $b.Width); $h += $b.Height + 14 }
            $sheet = New-Object Drawing.Bitmap ($w + 40), ($h + 20)
            $g = [Drawing.Graphics]::FromImage($sheet)
            $g.Clear([Drawing.Color]::FromArgb(40, 52, 76)); $y = 14
            foreach ($b in $bits) { $g.DrawImage($b, 20, $y); $y += $b.Height + 14; $b.Dispose() }
            $g.Dispose(); $sheet.Save((Join-Path $Dir 'NowPlaying-looks.png'), [Drawing.Imaging.ImageFormat]::Png); $sheet.Dispose()
        }
    } finally {
        foreach ($p in $keep.PSObject.Properties) { $c.($p.Name) = $p.Value }
        $script:NpAdvTab = $keepTab; $script:NpElemSel = 0; $script:NpSample = $keepSample
        Sync-NowPlayingPage; Show-NpLevel
    }
}
