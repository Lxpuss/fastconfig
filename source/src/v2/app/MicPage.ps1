# Page "Microphone" (module 'mic', nav key Mic): is my mic open or muted, as a small overlay with a live level, plus its own
# global mute hotkey. Model and service: src\core\MicState.ps1; Core Audio reading and drawing: src\ui\MicOverlay.cs;
# experimental Discord mute state: src\ui\DiscordRpc.cs. Two levels, one preview:
#   Simple    icon, level meter, colours preset, size, when it shows (always / only muted / on change), only in a game.
#   Advanced  tabs Look (colours incl. rainbow, plate, corners, opacity) | Place (corner, margins, fade, seconds) |
#             Keys and Discord (mute hotkey, beep, EXPERIMENTAL Discord mute state).
# The master switch is the header pill / store card ('On' / 'Off'): Off = no thread, no timer, no window, no hotkey.
# Event handlers are not closures: they read $this.Tag and call script functions.

$script:MicBinds = New-Object Collections.Generic.List[object]
$script:MicAdvTab = 0
$script:MicAdvTabNames = @('Style', 'Look', 'Place', 'Keys and Discord')   # i18n: keys
$script:MicPreviewMuted = $false
# the colour sets, named by their live colour (the pair names 'Green / red' ... do not fit four equal segments)
$script:MicThemeKeys = @('Green', 'White', 'Cyan', 'Rainbow')   # i18n: keys
$script:MicThemeShort = @{ green = 'Green'; white = 'White'; blue = 'Cyan'; rainbow = 'Rainbow' }   # i18n-ok

function New-MicBind([string]$Field, $Ctl, [string]$Kind, $Values = $null) {
    $b = [pscustomobject]@{ Field = $Field; Ctl = $Ctl; Kind = $Kind; Values = $Values }
    $Ctl.Tag = $b; [void]$script:MicBinds.Add($b)
    return $b
}
function Add-MicSwitch($Parent, [string]$Text, [int]$X, [int]$Y, [int]$W, [string]$Field) {
    $sw = Add-Switch $Parent $Text $X $Y $W
    [void](New-MicBind $Field $sw 'switch')
    $sw.Add_CheckedChanged({ if (-not $script:Loading) { Set-MicField ([string]$this.Tag.Field) ([bool]$this.Checked) } })
    return $sw
}
function Add-MicSeg($Parent, [int]$X, [int]$Y, [int]$W, [string[]]$Items, [string]$Field, $Values) {
    $sg = New-Object Segmented; $sg.SetBounds($X, $Y, $W, 32); $sg.Font = [Th]::H(8.5)
    foreach ($n in $Items) { [void]$sg.Items.Add($n) }
    $Parent.Controls.Add($sg)
    [void](New-MicBind $Field $sg 'seg' @($Values))
    $sg.Add_SelectedChanged({ if (-not $script:Loading -and $this.SelectedIndex -ge 0) { Set-MicField ([string]$this.Tag.Field) $this.Tag.Values[$this.SelectedIndex] } })
    return $sg
}
function Add-MicSlider($Parent, [string]$Text, [int]$X, [int]$Y, [int]$W, [int]$Min, [int]$Max, [scriptblock]$Fmt, [string]$Field, [int]$LabelW = 100, [int]$ValW = 64) {
    $row = Add-SliderRow $Parent $Text $X $Y $W $Min $Max $Fmt $LabelW $ValW
    [void](New-MicBind $Field $row.Slider 'slider' $row)
    $row.Slider.Add_ValueChanged({ if (-not $script:Loading) { Set-MicField ([string]$this.Tag.Field) ([int]$this.Value) } })
    return $row
}
function Add-MicMode($Parent, [int]$X, [int]$Y, [int]$W, [string]$Field) {
    $sw = New-Object FcSwatches; $sw.AllowAuto = $false; $sw.SetBounds($X, $Y, $W, 32)
    $Parent.Controls.Add($sw)
    [void](New-MicBind $Field $sw 'mode')
    $sw.Add_ValueChanged({ if (-not $script:Loading) { Set-MicField ([string]$this.Tag.Field) ([string]$this.Value) } })
    return $sw
}
function Add-MicPanel($Parent, [int]$X, [int]$Y, [int]$W, [int]$H) {
    $p = New-Object Windows.Forms.Panel; $p.BackColor = [Th]::Card; $p.SetBounds($X, $Y, $W, $H)
    $Parent.Controls.Add($p)
    return $p
}

# ---------- page ----------
function Build-MicPage($pg) {
    $u = $script:UI
    $script:MicBinds.Clear()
    Add-PageHeader $pg (Tx 'Microphone')
    $pg.Add_VisibleChanged({ if (-not $this.Visible) { Stop-MicMove; Sync-MicMoveUi } else { Sync-MicPage; Update-MicPreview } })
    # shared module header strip: title, On / Off pill (MainWindow), 'Only while playing', then Simple | Advanced on the right
    $ow = Add-ModulePlayingSwitch $pg (Tx 'Only while playing')
    [void](New-MicBind 'onlyPlaying' $ow 'switch')
    $ow.Add_CheckedChanged({ if (-not $script:Loading) { Set-MicField ([string]$this.Tag.Field) ([bool]$this.Checked) } })
    $u.MicLevel = Add-ModuleTabs $pg @((Tx 'Simple'), (Tx 'Advanced'))
    $u.MicLevel.Add_SelectedChanged({ if (-not $script:Loading -and $this.SelectedIndex -ge 0) { $c = Get-MicConfig; $c.advanced = ($this.SelectedIndex -eq 1); Save-MicSoon; Show-MicLevel } })
    $pct = { param($v) Format-Pct $v }; $px = { param($v) "$v px" }   # i18n-ok

    # --- preview card
    $c = Add-Card $pg '' 40 80 760 224
    $u.MicPreview = New-Object MicPreview; $u.MicPreview.SetBounds(16, 14, 728, 136); $c.Controls.Add($u.MicPreview)
    $u.MicStatus = Add-Text $c '' 22 156 716 20 9 'Muted'; $u.MicStatus.AutoEllipsis = $true
    $u.MicMove = Add-PrimaryBtn $c (Tx 'Move on screen') 22 178 150 34
    $u.MicMove.Add_Click({ Switch-MicMove })
    $b = Add-Btn $c (Tx 'Test on screen') 184 178 140 34; $b.Add_Click({ Invoke-MicTestButton })
    $b = Add-Btn $c (Tx 'Reset position') 336 178 140 34; $b.Add_Click({ Reset-MicPosition; Sync-MicPage })
    # a state of the preview, so a switch (not a button that looks like an action)
    $u.MicPrevMute = Add-Switch $c (Tx 'Preview muted') 488 181 160; $u.MicPrevMute.Checked = [bool]$script:MicPreviewMuted
    $u.MicPrevMute.Add_CheckedChanged({ $script:MicPreviewMuted = [bool]$this.Checked; Update-MicPreview })
    $u.MicMoveHelp = Add-Text $c '' 654 178 92 34 8 'Muted'

    # --- settings card
    $k = Add-Card $pg '' 40 316 760 324
    $u.MicCard = $k
    $u.MicSimple = Add-MicPanel $k 1 1 758 168
    $u.MicAdv = Add-MicPanel $k 1 1 758 320

    # Simple: column A = look (icon, level meter and text are under Advanced > Style)
    $p = $u.MicSimple
    [void](Add-Caption $p (Tx 'Colours') 22 14 336)
    $u.MicTheme = New-Object Segmented; $u.MicTheme.SetBounds(22, 34, 336, 32); $u.MicTheme.Font = [Th]::H(8.5)
    foreach ($tk in $script:MicThemes.Keys) { [void]$u.MicTheme.Items.Add((Tx ([string]$script:MicThemeShort[$tk]))) }
    $p.Controls.Add($u.MicTheme)
    $u.MicTheme.Add_SelectedChanged({ if (-not $script:Loading -and $this.SelectedIndex -ge 0) { Use-MicTheme @($script:MicThemes.Keys)[$this.SelectedIndex] } })
    [void](Add-MicSlider $p 'Size' 22 76 336 50 300 $pct 'scale' 90 60)
    $l = Add-Text $p (Tx 'Mute key') 22 118 90 30 9.5 'Text'; $l.TextAlign = 'MiddleLeft'
    $hb = New-Object HotkeyBox; $hb.SetBounds(150, 118, 208, 30); $hb.Tag = 'micToggle'
    $hb.Add_Committed({ Set-HotkeyFromBox $this })
    $hb.Add_CaptureChanged({ if ($this.Capturing) { Suspend-AppHotkeys } else { Complete-HotkeyCapture } })
    $p.Controls.Add($hb); $u.HkBox_micToggle = $hb
    [void](Add-Divider $p 380 14 1 138)
    # Simple: column B = when
    [void](Add-Caption $p (Tx 'When it shows') 402 14 336)
    [void](Add-MicSeg $p 402 34 336 @((Tx 'Always'), (Tx 'When muted'), (Tx 'On change')) 'mode' $script:MicModes)
    $u.MicSeconds = Add-MicSlider $p (Tx 'Show for') 402 76 336 1 30 { param($v) "$v s" } 'seconds' 90 60   # i18n-ok
    $u.MicHold = Add-MicSwitch $p (Tx 'Keep it while muted') 397 118 340 'holdMuted'

    # Advanced
    $p = $u.MicAdv
    $u.MicAdvTabs = New-Object Segmented; $u.MicAdvTabs.SetBounds(22, 10, 716, 32); $u.MicAdvTabs.Font = [Th]::H(8.5)
    foreach ($n in $script:MicAdvTabNames) { [void]$u.MicAdvTabs.Items.Add((Tx $n)) }
    $p.Controls.Add($u.MicAdvTabs)
    $u.MicAdvTabs.Add_SelectedChanged({ if ($this.SelectedIndex -ge 0) { $script:MicAdvTab = $this.SelectedIndex; Show-MicAdvTab } })
    $u.MicAdvPanels = @()
    foreach ($i in 0..3) { $q = Add-MicPanel $p 0 52 758 262; $q.Visible = ($i -eq 0); $u.MicAdvPanels += $q }

    # Style
    $q = $u.MicAdvPanels[0]
    [void](Add-Caption $q 'Icon' 22 2 336)
    [void](Add-MicSeg $q 22 22 336 @($script:MicIconNames | ForEach-Object { Tx $_ }) 'icon' $script:MicIcons)
    [void](Add-Caption $q (Tx 'Level meter') 22 66 336)
    [void](Add-MicSeg $q 22 86 336 @($script:MicMeterNames | ForEach-Object { Tx $_ }) 'meter' $script:MicMeters)
    [void](Add-Divider $q 380 6 1 112)
    [void](Add-Caption $q 'Text' 402 2 336)
    [void](Add-MicSeg $q 402 22 336 @($script:MicLabelNames | ForEach-Object { Tx $_ }) 'label' $script:MicLabels)

    # Look
    $q = $u.MicAdvPanels[1]
    [void](Add-Caption $q (Tx 'Live colour') 22 2 336); [void](Add-MicMode $q 18 20 340 'live')
    [void](Add-Caption $q (Tx 'Muted colour') 22 58 336); [void](Add-MicMode $q 18 76 340 'muted')
    [void](Add-Caption $q (Tx 'Silent / idle colour') 22 114 336); [void](Add-MicMode $q 18 132 340 'idle')
    [void](Add-MicSlider $q (Tx 'Plate opacity') 22 176 336 10 100 $pct 'plateAlpha' 110 60)
    [void](Add-MicSlider $q (Tx 'Corners') 22 210 336 0 40 $px 'radius' 110 60)
    [void](Add-Divider $q 380 6 1 232)
    [void](Add-Caption $q (Tx 'Text colour') 402 2 336); [void](Add-MicMode $q 398 20 340 'text')
    [void](Add-Caption $q (Tx 'Plate') 402 58 336); [void](Add-MicSeg $q 402 76 336 @((Tx 'Solid'), (Tx 'Outline'), (Tx 'None')) 'plateStyle' @('solid', 'outline', 'none'))
    [void](Add-MicSlider $q (Tx 'Opacity') 402 116 336 20 100 $pct 'opacity' 110 60)
    [void](Add-MicSlider $q (Tx 'Live opacity') 402 150 336 20 100 $pct 'liveOpacity' 110 60)
    [void](Add-MicSwitch $q (Tx 'Rim line') 397 188 150 'rim')
    [void](Add-MicSwitch $q (Tx 'Peak colours') 568 188 170 'hot')

    # Place
    $q = $u.MicAdvPanels[2]
    [void](Add-Caption $q (Tx 'Corner') 22 2 336)
    $u.MicAnchor = Add-Combo $q @($script:MicAnchorNames | ForEach-Object { Tx $_ }) 22 22 336
    $u.MicAnchor.Add_SelectionChangeCommitted({ if ($this.SelectedIndex -ge 0) { Set-MicField 'anchor' $script:MicAnchors[$this.SelectedIndex] } })
    [void](Add-MicSlider $q (Tx 'From the side') 22 66 336 0 400 $px 'offX' 110 64)
    [void](Add-MicSlider $q (Tx 'From top / bottom') 22 100 336 0 400 $px 'offY' 110 64)
    [void](Add-MicSlider $q (Tx 'Inner space') 22 144 336 2 24 $px 'pad' 110 64)
    [void](Add-Divider $q 380 6 1 232)
    [void](Add-MicSlider $q (Tx 'Fade') 402 6 336 0 1500 { param($v) if ($v -eq 0) { Tx 'Off' -C fade } else { "$v ms" } } 'fadeMs' 100 70)   # i18n-ok
    [void](Add-Text $q (Tx 'Move on screen sets a free position. Pick a corner here to go back.') 403 48 335 36 9 'Muted')
    $u.MicPlaceNote = Add-Text $q '' 403 90 335 40 9 'Text'

    # Keys and Discord
    $q = $u.MicAdvPanels[3]
    [void](Add-Caption $q (Tx 'Hotkey') 22 2 336)
    $l = Add-Text $q (Tx 'Mute / unmute') 22 22 120 30 9.5 'Text'; $l.TextAlign = 'MiddleLeft'
    $hb = New-Object HotkeyBox; $hb.SetBounds(150, 22, 208, 30); $hb.Tag = 'micToggle'
    $hb.Add_Committed({ Set-HotkeyFromBox $this })
    $hb.Add_CaptureChanged({ if ($this.Capturing) { Suspend-AppHotkeys } else { Complete-HotkeyCapture } })
    $q.Controls.Add($hb); $u.HkBox_micToggle2 = $hb
    [void](Add-MicSwitch $q (Tx 'Short sound when the key toggles') 17 62 346 'beep')
    [void](Add-Text $q (Tx 'Mutes the Windows default microphone for every program.') 23 100 340 40 9.5 'Muted')
    [void](Add-Divider $q 380 6 1 232)
    [void](Add-Caption $q (Tx 'Discord mute state (experimental)') 402 2 336)
    [void](Add-MicSwitch $q (Tx 'Show Discord''s own mute state') 397 22 340 'discord')
    $l = Add-Text $q (Tx 'Application ID') 402 56 100 26 8.5 'Muted'; $l.TextAlign = 'MiddleLeft'
    $u.MicDiscId = New-Object TInput; $u.MicDiscId.SetBounds(508, 54, 230, 30); $u.MicDiscId.Placeholder = (Tx 'from discord.com/developers'); $q.Controls.Add($u.MicDiscId)
    $l = Add-Text $q (Tx 'Client secret') 402 90 100 26 8.5 'Muted'; $l.TextAlign = 'MiddleLeft'
    $u.MicDiscSecret = New-Object TInput; $u.MicDiscSecret.SetBounds(508, 88, 230, 30); $u.MicDiscSecret.Placeholder = (Tx 'protected on this PC'); $q.Controls.Add($u.MicDiscSecret)
    $b = Add-Btn $q (Tx 'Save Discord details') 402 124 170 32; $b.Add_Click({ Save-MicDiscord })
    $u.MicDiscStatus = Add-Text $q '' 580 124 160 32 9.5 'Text'; $u.MicDiscStatus.TextAlign = 'MiddleLeft'
    [void](Add-Text $q (Tx 'Needs your own Discord developer app and a one-time approval in Discord. The secret is never backed up.') 403 164 335 54 9.5 'Muted')

    $was = $script:Loading; $script:Loading = $true
    try { Sync-MicPage } finally { $script:Loading = $was }
    Show-MicLevel
    Update-MicPreview
}

# ---------- level / tab ----------
function Show-MicLevel {
    $u = $script:UI
    if (-not $u.MicSimple) { return }
    $adv = [bool](Get-MicConfig).advanced
    $u.MicSimple.Visible = -not $adv; $u.MicAdv.Visible = $adv
    $u.MicCard.Height = if ($adv) { 322 } else { 170 }   # the card is as tall as what it holds
    if ($adv) { Show-MicAdvTab }
}
function Show-MicAdvTab {
    $u = $script:UI
    if (-not $u.MicAdvPanels) { return }
    for ($i = 0; $i -lt $u.MicAdvPanels.Count; $i++) { $u.MicAdvPanels[$i].Visible = ($i -eq $script:MicAdvTab) }
}

# ---------- model calls from the controls ----------
function Set-MicField([string]$Name, $Value) {
    if ($script:Loading) { return }
    $c = Get-MicConfig
    if (-not $c.PSObject.Properties[$Name]) { return }
    $c.$Name = $Value
    $clean = ConvertTo-MicConfig $c
    foreach ($p in $clean.PSObject.Properties) { $c.($p.Name) = $p.Value }   # clamped: a slider can never store a bad value
    Save-MicSoon
    Sync-MicOverlay
    if ($Name -eq 'anchor') { Sync-MicPlaceNote }
    if ($Name -eq 'mode') { Sync-MicSecondsVis }
    if ($Name -eq 'discord') { Sync-MicDiscordUi }
}
function Use-MicTheme([string]$Theme) {
    $c = Get-MicConfig
    if (Set-MicTheme $c $Theme) { Save-MicSoon; Sync-MicOverlay; Sync-MicPage }
}
function Save-MicDiscord {
    $u = $script:UI; $c = Get-MicConfig
    $id = ([string]$u.MicDiscId.Text).Trim()
    if ($id -and $id -notmatch '\A[0-9]{15,25}\z') { Show-Toast (Tx 'The Application ID is only digits (15 to 25)') 3; return }
    $c.discordId = $id
    $sec = ([string]$u.MicDiscSecret.Text).Trim()
    if ($sec) { $c.discordSecret = ConvertTo-MicBlob (Protect-MicText $sec); $u.MicDiscSecret.Text = '' }
    $c.discordToken = ''; $c.discordRefresh = ''   # new details: approve again
    Save-Store; Sync-MicOverlay; Sync-MicDiscordUi
}
function Switch-MicMove {
    if (Test-MicMoving) { Stop-MicMove }
    elseif (-not (Test-MicRunning)) { Show-Toast (Tx 'Switch Microphone on first') 2; return }
    else { [void](Start-MicMove) }
    Sync-MicMoveUi
}
function Sync-MicMoveUi {
    $u = $script:UI
    if (-not $u.MicMove) { return }
    $m = Test-MicMoving
    $u.MicMove.Text = if ($m) { (Tx 'Done') } else { (Tx 'Move on screen') }
    $u.MicMoveHelp.Text = if ($m) { (Tx 'Drag it where you want it, then Done.') } else { '' }
    $u.MicMove.Invalidate()
}
function Invoke-MicTestButton {
    if (-not (Test-MicRunning)) { Show-Toast (Tx 'Switch Microphone on first') 2; return }
    [void](Show-MicTest)
}

# ---------- page in step with the settings ----------
function Sync-MicSecondsVis {
    $u = $script:UI; $r = $u.MicSeconds; if (-not $r) { return }
    $on = ((Get-MicConfig).mode -eq 'change')
    $r.Label.Visible = $r.Slider.Visible = $r.Value.Visible = $on
    if ($u.MicHold) { $u.MicHold.Visible = ((Get-MicConfig).mode -ne 'always') }   # nothing to keep when it always shows
}
function Sync-MicPlaceNote {
    $u = $script:UI; if (-not $u.MicPlaceNote) { return }
    $c = Get-MicConfig
    $u.MicPlaceNote.Text = if ($c.anchor -eq 'free') { Tx 'Free position: {0} % across, {1} % down' ([Math]::Round($c.x / 10)) ([Math]::Round($c.y / 10)) } else { Tx 'Corner: {0}' (Tx $script:MicAnchorNames[[Array]::IndexOf($script:MicAnchors, $c.anchor)]) }
}
function Sync-MicDiscordUi {
    $u = $script:UI; if (-not $u.MicDiscStatus) { return }
    $c = Get-MicConfig
    $u.MicDiscStatus.Text = if (-not $c.discord) { Tx 'Off.' } elseif (-not $c.discordId) { Tx 'Not connected: enter your Application ID and secret, then Save.' } elseif (-not $script:Mic.Rpc) { Tx 'Starts with the module.' } else { Get-MicDiscordText $script:Mic.Rpc $c }
}
function Sync-MicPage {
    $u = $script:UI
    if (-not $u.MicSimple) { return }
    $c = Get-MicConfig
    $was = $script:Loading; $script:Loading = $true
    try {
        foreach ($b in $script:MicBinds) {
            $v = $c.($b.Field)
            switch ($b.Kind) {
                'switch' { $b.Ctl.Checked = [bool]$v }
                'seg' { $b.Ctl.SetSelectedSilently([Array]::IndexOf($b.Values, [string]$v)) }
                'slider' { Set-SliderRow $b.Values ([int]$v) }
                'mode' { $b.Ctl.Value = [string]$v }
            }
        }
        $u.MicLevel.SetSelectedSilently($(if ($c.advanced) { 1 } else { 0 }))
        $u.MicAdvTabs.SetSelectedSilently($script:MicAdvTab)
        $ti = -1; $i = 0; foreach ($t in $script:MicThemes.Values) { if ($t.live -eq $c.live -and $t.muted -eq $c.muted) { $ti = $i }; $i++ }
        $u.MicTheme.SetSelectedSilently($ti)
        $u.MicAnchor.SelectedIndex = [Math]::Max(0, [Array]::IndexOf($script:MicAnchors, $c.anchor))
        if ($u.MicDiscId.Text -ne $c.discordId -and -not $u.MicDiscId.Focused) { $u.MicDiscId.Text = $c.discordId }
    } finally { $script:Loading = $was }
    Sync-MicPlaceNote; Sync-MicMoveUi; Sync-MicSecondsVis; Sync-MicDiscordUi
    foreach ($n in 'HkBox_micToggle', 'HkBox_micToggle2') { $hb = $u[$n]; if ($hb) { $hb.Value = Get-HotkeyBinding 'micToggle' } }   # i18n-ok
    Update-MicPreview
}

# The preview and the status line.
function Update-MicPreview {
    $u = $script:UI
    if (-not $u -or -not $u.MicPreview) { return }
    $c = Get-MicConfig
    try { $u.MicPreview.Set((New-MicStyle $c), [bool]$script:MicPreviewMuted) } catch { }
    $u.MicStatus.Text = if (-not $c.on) { Tx 'Off. Switch it on to read the microphone.' } else { Get-MicStatusText $script:Mic.Mon $c }
    if ($c.discord) { $u.MicStatus.Text += '  |  ' + (Tx 'Discord (experimental): {0}' $(if (-not $script:Mic.Rpc) { Tx 'Starts with the module.' } else { Get-MicDiscordText $script:Mic.Rpc $c })) }
    if ($u.MicDiscStatus) { Sync-MicDiscordUi }
}

# -Shots: Simple and every Advanced tab (never reads the microphone: the preview draws a demo level).
function Save-MicShots([string]$Dir) {
    if (-not (Get-Command Save-FormShot -ErrorAction SilentlyContinue)) { return }
    $c = Get-MicConfig; $keep = $c.PSObject.Copy(); $keepTab = $script:MicAdvTab
    try {
        $c.advanced = $false; Show-Page 'Mic'; Sync-MicPage; Show-MicLevel
        Save-FormShot $Dir 'Mic-simple'   # i18n-ok
        $c.advanced = $true; Show-MicLevel; Sync-MicPage
        foreach ($i in 0..3) { $script:MicAdvTab = $i; Sync-MicPage; Show-MicAdvTab; Save-FormShot $Dir ("Mic-advanced-" + @('style', 'look', 'place', 'keys')[$i]) }
    } finally {
        foreach ($p in $keep.PSObject.Properties) { $c.($p.Name) = $p.Value }
        $script:MicAdvTab = $keepTab
        Sync-MicPage; Show-MicLevel
    }
}
