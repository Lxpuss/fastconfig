# The pages of the three capture modules (service: src\core\Captures.ps1): Clips, Screen recording, Screenshot. Each page
# holds all of its module's settings: what it does now, its shortcut, what is filmed, the sound, the folder. The module's
# On / Off pill and Home heart are in the header (Sync-ModuleHeaderPill).
# Event handlers are not closures: they read $this.Tag ('module|field') and call script functions.

$script:CaptureUi = @{}   # module id -> its controls

# A text in the width of a card; returns the label.
function Add-CaptureNote($Card, [string]$Text, [int]$Y, [int]$H = 18) { return (Add-Text $Card $Text 22 $Y ($Card.Width - 44) $H 8.5 'Muted') }

# "label  [choices v]": $Values are the stored values, $Labels what is shown.
function Add-CaptureChoice($Card, [string]$Id, [string]$Field, [string]$Label, [object[]]$Values, [string[]]$Labels, [int]$X, [int]$Y, [int]$W = 200) {
    $l = Add-Text $Card $Label $X $Y 120 36 9.5 'Text'; $l.TextAlign = 'MiddleLeft'
    $c = Add-Combo $Card $Labels ($X + 124) $Y $W
    $c.Tag = "$Id|$Field"
    $script:CaptureUi[$Id].Choices[$Field] = @{ Combo = $c; Values = $Values }
    $c.Add_SelectionChangeCommitted({ if (-not $script:Loading) { $k = ([string]$this.Tag).Split('|'); $x = $script:CaptureUi[$k[0]].Choices[$k[1]]; if ($this.SelectedIndex -ge 0) { Set-CaptureField $k[0] $k[1] $x.Values[$this.SelectedIndex] } } })
    return $c
}
function Add-CaptureToggle($Card, [string]$Id, [string]$Field, [string]$Label, [int]$X, [int]$Y, [int]$W = 340) {
    $t = Add-Switch $Card $Label $X $Y $W
    $t.Tag = "$Id|$Field"
    $script:CaptureUi[$Id].Toggles[$Field] = $t
    $t.Add_CheckedChanged({ if (-not $script:Loading) { $k = ([string]$this.Tag).Split('|'); Set-CaptureField $k[0] $k[1] ([bool]$this.Checked) } })
    return $t
}
# A setting changed on a page: saved, and what runs follows.
function Set-CaptureField([string]$Id, [string]$Field, $Value) {
    $c = Get-CaptureConfig $Id
    $c.$Field = $Value
    Save-Store
    $script:Cap.RetryAt = [DateTime]::MinValue
    if ($c.on) { Update-Capture }
    Sync-CapturePage $Id
}

# The shortcut row of a page.
function Add-CaptureHotkey($Card, [string]$Key, [string]$Label, [int]$Y) {
    $u = $script:UI
    $l = Add-Text $Card $Label 22 $Y 200 30 9.5 'Text'; $l.TextAlign = 'MiddleLeft'
    $b = New-Object HotkeyBox; $b.SetBounds(226, $Y, 190, 30); $b.Tag = $Key
    $b.Add_Committed({ Set-HotkeyFromBox $this })
    $b.Add_CaptureChanged({ if ($this.Capturing) { Suspend-AppHotkeys } else { Complete-HotkeyCapture } })
    $Card.Controls.Add($b)
    $u["HkBox_$Key"] = $b
    return $b
}

# "What happens now" card: state line, main button, shortcut, last file.
function Add-CaptureNowCard($Pg, [string]$Id, [string]$ButtonText, [string]$KeyLabel) {
    $cu = $script:CaptureUi[$Id]
    $card = Add-Card $Pg '' 40 84 760 150
    $cu.State = Add-Text $card '' 22 16 500 26 11 'Text' -Bold
    $cu.Detail = Add-Text $card '' 22 44 500 20 9 'Muted'
    $cu.Button = Add-PrimaryBtn $card $ButtonText 538 20 200 36
    $cu.Button.Tag = $Id
    [void](Add-CaptureHotkey $card $script:CaptureHotkeys[$Id] $KeyLabel 72)
    $cu.Last = Add-Text $card '' 22 114 740 20 9 'Muted'
    $cu.Last.Width = 716; $cu.Last.AutoEllipsis = $true
    return $card
}
# The folder card.
function Add-CaptureFolderCard($Pg, [string]$Id, [int]$Y, [int]$H = 140) {
    $cu = $script:CaptureUi[$Id]
    $card = Add-Card $Pg '' 40 $Y 760 $H
    [void](Add-Caption $card (Tx 'Folder') 22 14 200)
    $cu.Folder = Add-Text $card '' 22 38 716 20 9 'Muted'; $cu.Folder.AutoEllipsis = $true
    $open = Add-Btn $card (Tx 'Open folder') 22 64 150 30; $open.Tag = $Id
    $pick = Add-Btn $card (Tx 'Change folder') 182 64 150 30; $pick.Tag = $Id
    $def = Add-Btn $card (Tx 'Default folder') 342 64 150 30 -Flat; $def.Tag = $Id
    $open.Add_Click({ Open-CaptureFolder ([string]$this.Tag) })
    $pick.Add_Click({ Select-CaptureFolder ([string]$this.Tag) })
    $def.Add_Click({ Set-CaptureField ([string]$this.Tag) 'folder' '' })
    $cu.Buttons = @{ Open = $open; Pick = $pick; Default = $def }
    [void](Add-CaptureToggle $card $Id 'cue' (Tx 'Play a sound when a file is saved') 17 102 500)
    return $card
}
function Open-CaptureFolder([string]$Id) {
    if ($script:Headless) { return }
    $dir = Get-CaptureFolder $Id
    try { [void][IO.Directory]::CreateDirectory($dir); Start-Process explorer.exe "`"$dir`"" } catch { Show-Toast (Tx 'That folder can''t be used') 2 }
}
function Select-CaptureFolder([string]$Id) {
    if ($script:Headless) { return }
    $d = New-Object Windows.Forms.FolderBrowserDialog; $d.Description = Tx 'Where the files are saved'
    $now = Get-CaptureFolder $Id; if ([IO.Directory]::Exists($now)) { $d.SelectedPath = $now }
    if ($d.ShowDialog($script:Form) -ne 'OK') { return }
    if (-not (Get-CaptureFolderValue ([pscustomobject]@{ folder = $d.SelectedPath }))) { Show-Toast (Tx 'That folder can''t be used') 2; return }
    Set-CaptureField $Id 'folder' $d.SelectedPath
}

# "As on screen (stretched)" and, under it, what was found on the screen with FastConfig's window.
function Add-CaptureStretch($Card, [string]$Id, [int]$X, [int]$Y, [int]$NoteX, [int]$NoteY, [int]$NoteW) {
    [void](Add-CaptureToggle $Card $Id 'stretch' (Tx 'As on screen (stretched)') $X $Y 340)
    $n = Add-Text $Card '' $NoteX $NoteY $NoteW 28 9 'Muted'; $n.TextAlign = 'MiddleLeft'
    $script:CaptureUi[$Id].StretchNote = $n
}
function Get-CaptureStretchNote {
    $on = [pscustomobject]@{ stretch = $true }
    $t = $null; try { $t = & $script:CapIO.Screen } catch { }
    if ([Math]::Abs((Get-CaptureStretch $on $t) - 1) -gt 0.01) { return (Tx 'Stretched screen: saved wide, as you see it.') }
    return (Tx 'For stretched screens. With black bars, nothing changes.')
}

# What is filmed: source, resolution, quality, frames per second (Clips also the length).
function Add-CaptureVideoCard($Pg, [string]$Id, [int]$Y) {
    $card = Add-Card $Pg '' 40 $Y 760 $(if ($Id -eq 'clips') { 222 } else { 188 })
    [void](Add-Caption $card (Tx 'Video') 22 14 200)
    [void](Add-CaptureChoice $card $Id 'source' (Tx 'What is filmed') @('game', 'screen') @((Tx 'The game window'), (Tx 'The whole screen')) 22 40)
    [void](Add-CaptureChoice $card $Id 'res' (Tx 'Resolution') @('source', '1440', '1080', '720') @((Tx 'Full size'), '1440p', '1080p', '720p') 390 40)
    [void](Add-CaptureChoice $card $Id 'quality' (Tx 'Quality') @('low', 'medium', 'high') @((Tx 'Low'), (Tx 'Medium'), (Tx 'High')) 22 82)
    [void](Add-CaptureChoice $card $Id 'fps' (Tx 'Frames per second') @(30, 60) @('30', '60') 390 82)
    if ($Id -eq 'clips') {
        [void](Add-CaptureChoice $card $Id 'seconds' (Tx 'Length kept') @($script:ClipLengths) @((Tx '15 seconds'), (Tx '30 seconds'), (Tx '1 minute'), (Tx '2 minutes'), (Tx '3 minutes'), (Tx '5 minutes')) 22 124)
        $script:CaptureUi[$Id].Memory = Add-Text $card '' 390 124 348 36 9 'Muted'; $script:CaptureUi[$Id].Memory.TextAlign = 'MiddleLeft'
        [void](Add-CaptureToggle $card $Id 'cursor' (Tx 'Show the mouse pointer') 17 162 340)
        Add-CaptureStretch $card $Id 385 162 390 190 348
    } else {
        [void](Add-CaptureToggle $card $Id 'cursor' (Tx 'Show the mouse pointer') 17 128 340)
        Add-CaptureStretch $card $Id 385 128 390 156 348
    }
    return $card
}
function Add-CaptureSoundCard($Pg, [string]$Id, [int]$Y) {
    $card = Add-Card $Pg '' 40 $Y 760 150
    [void](Add-Caption $card (Tx 'Sound') 22 14 200)
    [void](Add-CaptureToggle $card $Id 'sound' (Tx 'Record the sound') 17 40 340)
    [void](Add-CaptureToggle $card $Id 'mic' (Tx 'Add my microphone') 385 40 340)
    [void](Add-CaptureChoice $card $Id 'soundFrom' (Tx 'Sound from') @('game', 'all') @((Tx 'The game only'), (Tx 'Everything the PC plays')) 22 76 260)
    $script:CaptureUi[$Id].SoundNote = Add-CaptureNote $card '' 120
    return $card
}

function New-CaptureUi($pg, [string]$Id) {
    $pg.Tag = @{ Cap = $Id }
    $script:CaptureUi[$Id] = @{ Page = $pg; Choices = @{}; Toggles = @{} }
    [DarkScroll]::Apply($pg); $pg.AutoScroll = $true
}

function Build-ClipsPage($pg) {
    [void](Add-PageHeader $pg (Tx 'Clips') (Tx 'Keeps the last seconds; a shortcut saves them as a video.'))
    New-CaptureUi $pg 'clips'
    [void](Add-CaptureNowCard $pg 'clips' (Tx 'Save the clip now') (Tx 'Save a clip'))
    $script:CaptureUi.clips.Button.Add_Click({ [void](Save-Clip); Sync-CapturePage 'clips' })
    [void](Add-CaptureVideoCard $pg 'clips' 246)
    [void](Add-CaptureSoundCard $pg 'clips' 480)
    [void](Add-CaptureFolderCard $pg 'clips' 642)
    Sync-CapturePage 'clips'
}
function Build-RecordingPage($pg) {
    [void](Add-PageHeader $pg (Tx 'Screen recording') (Tx 'A shortcut starts and stops a video of your screen or game.'))
    New-CaptureUi $pg 'screenrec'
    [void](Add-CaptureNowCard $pg 'screenrec' (Tx 'Start recording') (Tx 'Start / stop'))
    $script:CaptureUi.screenrec.Button.Add_Click({ [void](Switch-Recording); Sync-CapturePage 'screenrec' })
    [void](Add-CaptureVideoCard $pg 'screenrec' 246)
    [void](Add-CaptureSoundCard $pg 'screenrec' 446)
    [void](Add-CaptureFolderCard $pg 'screenrec' 608)
    Sync-CapturePage 'screenrec'
}
function Build-ScreenshotPage($pg) {
    [void](Add-PageHeader $pg (Tx 'Screenshot') (Tx 'A shortcut saves your screen as a picture.'))
    New-CaptureUi $pg 'screenshot'
    [void](Add-CaptureNowCard $pg 'screenshot' (Tx 'Take one now') (Tx 'Take a screenshot'))
    $script:CaptureUi.screenshot.Button.Add_Click({ [void](Save-Screenshot); Sync-CapturePage 'screenshot' })
    $card = Add-Card $pg '' 40 246 760 122
    [void](Add-Caption $card (Tx 'Picture') 22 14 200)
    [void](Add-CaptureToggle $card 'screenshot' 'cursor' (Tx 'Show the mouse pointer') 17 40 340)
    $n = Add-Text $card (Tx 'A picture (PNG) of the whole screen you are on.') 390 40 348 28 9 'Muted'; $n.TextAlign = 'MiddleLeft'
    Add-CaptureStretch $card 'screenshot' 17 74 390 72 348
    [void](Add-CaptureFolderCard $pg 'screenshot' 380)
    Sync-CapturePage 'screenshot'
}

function Set-CaptureText($Label, [string]$Text) { if ($Label -and $Label.Text -cne $Text) { $Label.Text = $Text } }
function Format-CaptureDuration([double]$Seconds) { $s = [int][Math]::Round($Seconds); return ('{0}:{1:00}' -f [int][Math]::Floor($s / 60), ($s % 60)) }

# A sound source Windows refused: the video goes on without it, and the page says so.
function Get-CaptureSoundProblem($Engine) {
    if (-not $Engine) { return '' }
    if ([string]$Engine.SystemSoundState -like 'failed*') { return (Tx 'No sound: Windows refused this source.') }
    if ([string]$Engine.MicState -like 'failed*') { return (Tx 'The microphone is not recorded: none found or not allowed.') }
    return ''
}
# What the module is doing now -> (state line, detail line, button on?).
function Get-CaptureStatus([string]$Id) {
    $c = Get-CaptureConfig $Id
    if (-not $c.on) { return @((Tx 'Off'), (Tx 'Switch it on at the top of this page.'), $false) }
    if ($Id -eq 'screenshot') { return @((Tx 'Ready'), (Tx 'The shortcut works while FastConfig runs.'), $true) }
    if ($Id -eq 'screenrec') {
        if (Test-Recording) {
            $bad = Get-CaptureSoundProblem $script:Cap.Rec
            return @((Tx 'Recording {0}' (Format-CaptureDuration (Get-RecordingSeconds))), $(if ($bad) { $bad } else { Tx 'Press the shortcut again to stop.' }), $true)
        }
        if (@($script:Cap.Closing | Where-Object { $_.Id -eq 'screenrec' }).Count) { return @((Tx 'Saving the recording...'), '', $false) }
        return @((Tx 'Ready'), (Tx 'Press the shortcut to start, press it again to stop.'), $true)
    }
    $s = Get-ClipState
    switch ($s.State) {
        'on' {
            $what = if ($s.Message) { $s.Message } else { Tx 'The whole screen' }
            $bad = Get-CaptureSoundProblem $script:Cap.Replay
            return @((Tx 'On: {0}' $what), $(if ($bad) { $bad } else { Tx '{0} in memory ({1} MB)' (Format-CaptureDuration $s.Seconds) ([int][Math]::Ceiling($s.MB)) }), $true)
        }
        'starting' { return @((Tx 'Starting...'), '', $false) }
        'error' { return @((Tx 'Capture failed'), $s.Message, $false) }
        default { return @((Tx 'Waiting for a game'), (Tx 'It starts by itself when one of your games runs.'), $false) }
    }
}

# The page in step with the settings and with what runs (no handler runs).
function Sync-CapturePage([string]$Id) {
    $cu = $script:CaptureUi[$Id]
    if (-not $cu -or -not $cu.Page -or $cu.Page.IsDisposed -or -not $cu.State) { return }
    $c = Get-CaptureConfig $Id
    $was = $script:Loading; $script:Loading = $true
    try {
        foreach ($f in @($cu.Choices.Keys)) {
            $x = $cu.Choices[$f]; $i = [Array]::IndexOf([object[]]$x.Values, $c.$f)
            if ($i -ge 0 -and $x.Combo.SelectedIndex -ne $i) { $x.Combo.SelectedIndex = $i }
        }
        foreach ($f in @($cu.Toggles.Keys)) { if ($cu.Toggles[$f].Checked -ne [bool]$c.$f) { $cu.Toggles[$f].Checked = [bool]$c.$f } }
    } finally { $script:Loading = $was }
    if ($cu.Choices.soundFrom) {
        $game = $c.source -eq 'game'
        $cu.Choices.soundFrom.Combo.Enabled = ($game -and $c.sound)
        if (-not $game -and $cu.Choices.soundFrom.Combo.SelectedIndex -ne 1) { $script:Loading = $true; $cu.Choices.soundFrom.Combo.SelectedIndex = 1; $script:Loading = $was }
        $note = if (-not $c.sound) { '' } elseif ($game -and $c.soundFrom -eq 'game') { Tx 'Only what the game plays: no Discord, no music.' } else { Tx 'Includes voice chat and music playing on this PC.' }
        Set-CaptureText $cu.SoundNote $note
    }
    if ($cu.Memory) { Set-CaptureText $cu.Memory (Tx 'Up to about {0} MB of memory' (Get-ClipMemoryMB $c)) }
    if ($cu.StretchNote) { Set-CaptureText $cu.StretchNote (Get-CaptureStretchNote) }
    $st = Get-CaptureStatus $Id
    Set-CaptureText $cu.State ([string]$st[0]); Set-CaptureText $cu.Detail ([string]$st[1])
    if ($cu.Button.Enabled -ne [bool]$st[2]) { $cu.Button.Enabled = [bool]$st[2] }
    if ($Id -eq 'screenrec') {
        $bt = if (Test-Recording) { Tx 'Stop recording' } else { Tx 'Start recording' }
        if ($cu.Button.Text -cne $bt) { $cu.Button.Text = $bt; $cu.Button.Invalidate() }
    }
    $last = $script:Cap.Last[$Id]
    $lt = if (-not $last) { '' } elseif ($last.Ok) { Tx 'Last file: {0}' ([IO.Path]::GetFileName($last.Path)) } else { Tx 'Last try failed: {0}' $last.Message }
    Set-CaptureText $cu.Last $lt
    Set-CaptureText $cu.Folder (Get-CaptureFolder $Id)
    $box = $script:UI["HkBox_$($script:CaptureHotkeys[$Id])"]
    if ($box -and -not $box.Capturing) { $b = Get-HotkeyBinding $script:CaptureHotkeys[$Id]; if ([string]$box.Value -cne $b) { $box.Value = $b } }
}
# Called by the capture timer: only the page on screen is redrawn.
function Sync-CapturePages {
    foreach ($id in $script:CaptureModuleIds) {
        $cu = $script:CaptureUi[$id]
        if ($cu -and $cu.Page -and -not $cu.Page.IsDisposed -and $cu.Page.Visible) { Sync-CapturePage $id }
    }
}
