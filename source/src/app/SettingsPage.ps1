# Settings page (v1 grouped cards + the full build's page) and its helpers. Owner: WP6 (docs\REORG-PLAN.md).
# v1 sections: Look and themes (+ Create a theme), Games, Startup and behaviour (with the Language row, src\core\I18n.ps1: saved, applied
# after a restart), Shortcuts (src\app\Hotkeys.ps1), What's new (src\data\whatsnew.json), Updates, Support, Advanced (fold).
# Backup export / import: src\app\BackupPage.ps1 (the Backup tool). Invoke-RestoreFortniteFile (below) stays in the base app:
# a file Fortnite's plugin changed can be put back without the plugin.
# Keys: startMode (src\core\Startup.ps1), closeAction (below), streamShow (src\app\Streamer.ps1). The older closeToTray /
# streamOverlays / startWithWindows / startOnGame are kept equal to them (other pages still read those).


# ---------------- close button: closeAction = tray | quit (closeToTray follows) ----------------
function Get-CloseAction {
    $s = $script:Store.settings
    $p = $s.PSObject.Properties['closeAction']
    if ($p -and $p.Value -is [string] -and @('tray', 'quit') -ccontains $p.Value) { return [string]$p.Value }
    $c = $s.PSObject.Properties['closeToTray']
    if ($c -and $c.Value -is [bool] -and -not $c.Value) { return 'quit' }
    return 'tray'
}
function Set-CloseAction([string]$Value) {
    if (@('tray', 'quit') -cnotcontains $Value) { $Value = 'tray' }
    $s = $script:Store.settings
    $s | Add-Member -NotePropertyName closeAction -NotePropertyValue $Value -Force
    $s | Add-Member -NotePropertyName closeToTray -NotePropertyValue ($Value -ceq 'tray') -Force
    Save-Store
}

# ---------------- Colours (src\app\Theme.ps1, docs\THEME-API.md): every choice applies at once, with a cross-fade ----------------
# The accent combo of the full product's page: the setting stores the English name ($script:Accents), shown translated.
function Get-AccentLabels { return ,([string[]]@($script:Accents.Keys | ForEach-Object { Tx $_ })) }
function Save-SettingsAccent {
    $names = @($script:Accents.Keys); $i = $script:UI.SAccent.SelectedIndex
    if ($i -lt 0 -or $i -ge $names.Count) { return }
    $t = Get-SavedTheme
    Set-AppTheme -Accent ([string]$names[$i]) -Background $t.Bg -Text $t.Text -Theme $t.Theme -Areas $t.X -Save -Animate
}
# The controls show the colours in use.
function Sync-SettingsAccent {
    $u = $script:UI
    $t = Get-CurrentTheme
    if ($u.SAccent) {   # the full product's combo
        if ($t.A -match '^#') { $u.SAccent.SelectedIndex = -1; $u.SAccent.Text = (Tx 'Custom') }
        else { $u.SAccent.SelectedIndex = [Math]::Max(0, [Array]::IndexOf([string[]]@($script:Accents.Keys), $t.A)) }
        return
    }
    if (-not $u.SEditor) { return }
    $was = $script:Loading; $script:Loading = $true
    try { if ($u.STheme) { $u.STheme.SetSelectedSilently($(if ($t.Theme -eq 'light') { 1 } else { 0 })) } } finally { $script:Loading = $was }
    Sync-ThemeEditor $u.SEditor
    if ($u.SPalettes) {
        $all = @(Get-ThemePalettes)
        foreach ($tile in @($u.SPalettes)) { $i = [int]$tile.Tag; $tile.Selected = ($i -lt $all.Count -and (Test-SameTheme $all[$i] $t)) }
    }
    if ($u.SPreviewRow) { foreach ($c in @($u.SPreviewRow)) { $c.Invalidate() } }
    if ($u.SCreator -and $u.SCreatorOpen) { Sync-ThemeCreator $u.SCreator }
}
function Select-SettingsPalette([int]$Index) {
    $all = @(Get-ThemePalettes); if ($Index -lt 0 -or $Index -ge $all.Count) { return }
    Use-ThemePalette $all[$Index] -Animate -Save
    Sync-SettingsAccent
}
# Back to the current theme's own colours, with the lime accent.
function Reset-SettingsColours {
    Set-AppTheme -Accent 'Lime' -Theme (Get-SavedTheme).Theme -Save -Animate   # i18n-ok
    Sync-SettingsAccent
}
function Set-SettingsDarkLight([string]$Theme) {
    $t = Get-SavedTheme
    # the surfaces go back to the theme's; the accent (its direction too) and the titles stay
    $map = ConvertTo-ThemeAreaMap $t.X; foreach ($k in 'bg', 'side', 'panel') { $map.Remove($k) }
    Set-AppTheme -Accent $t.A -Accent2 $t.B -Accent3 $t.C -Theme $Theme -Areas (ConvertFrom-ThemeAreaMap $map) -Save -Animate
    Sync-SettingsAccent
}

# ---------------- Saved themes ----------------
function Invoke-SettingsSaveTheme([string]$Name = '') {
    if (-not $Name) {
        if ($script:Headless) { return }
        $n = @(Get-UserThemes).Count + 1
        $Name = [Dlg]::Prompt($script:Form, (Tx 'Save theme'), (Tx 'Name of your theme'), (Tx 'My theme {0}' $n))
        if ($null -eq $Name) { return }
    }
    $r = Save-UserTheme $Name
    Show-Toast $r.Message $(if ($r.Ok) { 1 } else { 2 })
}
function Invoke-SettingsDeleteTheme([string]$Name) {
    if (-not $script:Headless -and -not [Dlg2]::Confirm($script:Form, (Tx 'Delete this theme?'), (Tx '"{0}" is removed from your themes. The colours on screen stay.' $Name), (Tx 'Delete'), $true)) { return }
    [void](Remove-UserTheme $Name)
}
# The theme tiles: the built-ins, then yours (each with a cross to delete it). Built again when the saved list changes.
function Sync-SettingsThemes {
    $u = $script:UI; if (-not $u.SThemesCard) { return }
    $card = $u.SThemesCard
    foreach ($old in @($u.SPalettes)) { if ($old) { $card.Controls.Remove($old); $old.Dispose() } }
    $u.SPalettes = @()
    $all = @(Get-ThemePalettes); $built = @($all | Where-Object { $_.BuiltIn }).Count; $mine = $all.Count - $built
    $top0 = if ($u.SThemesTop) { [int]$u.SThemesTop } else { 40 }   # where the first row of tiles starts
    $mineTop = $top0 + [int][Math]::Ceiling($built / 3) * 110 + 8
    $u.SMineLabel.Top = $mineTop
    if ($u.SMineHint) { $u.SMineHint.Top = $mineTop + 30; $u.SMineHint.Visible = ($mine -gt 0) }
    for ($i = 0; $i -lt $all.Count; $i++) {
        $pal = $all[$i]; $k = if ($pal.BuiltIn) { $i } else { $i - $built }; $top = if ($pal.BuiltIn) { $top0 } else { $mineTop }
        $tile = New-Object PaletteTile; $tile.SetBounds(276 + ($k % 3) * 156, $top + [int][Math]::Floor($k / 3) * 110, 150, 104)
        $tile.Text = $pal.Name; $tile.AccessibleName = $pal.Name; $tile.Tag = $i; Set-ThemeTile $tile $pal
        $tile.Add_Click({ Select-SettingsPalette ([int]$this.Tag) })
        if (-not $pal.BuiltIn) {
            $tile.Removable = $true
            # after the click has returned: the tile that raised it is disposed by the removal
            $tile.Add_RemoveClicked({ $script:SDelete = [string]$this.Text; if ($script:Form.IsHandleCreated) { [void]$script:Form.BeginInvoke([Action] { Invoke-SettingsDeleteTheme $script:SDelete }) } })
        }
        $card.Controls.Add($tile); $u.SPalettes += $tile
    }
    $u.SMineNone.Top = $mineTop; $u.SMineNone.Visible = ($mine -eq 0)
    $card.Height = $mineTop + $(if ($mine) { [int][Math]::Ceiling($mine / 3) * 110 } else { 40 }) + 8
    $card.Invalidate()
    Sync-SettingsAccent
    Update-SettingsLayout
}

# ---------------- SETTINGS (full build) ----------------
function Build-SettingsPageFull($pg) {
    $u = $script:UI
    Add-PageHeader $pg (Tx 'Settings')
    $a = Add-Card $pg '' 28 72 386 360
    [void](Add-Caption $a (Tx 'General') 20 16 200)
    $u.SLaunch = Add-Switch $a $(if ($script:FortnitePart) { Tx 'Launch Fortnite after activating' } else { Tx 'Launch the game after activating' }) 15 38 350
    $u.SLaunch.Add_CheckedChanged({ if (-not $script:Loading) { [void](Set-GameSetting (Get-ActiveGameId) 'launchAfter' ([bool]$this.Checked)) } })   # the active game's own value (Game page owns the rest)
    $u.STray = Add-Switch $a (Tx 'Closing the window keeps it in the tray') 15 70 350
    $u.STray.Add_CheckedChanged({ if (-not $script:Loading) { Set-CloseAction $(if ($this.Checked) { 'tray' } else { 'quit' }) } })
    $u.SAuto = Add-Switch $a (Tx 'Auto-activate when a game starts') 15 102 350
    Bind-Setting $u.SAuto 'autoDetectGame'
    $u.SRevert = Add-Switch $a (Tx 'Revert when the game closes') 15 134 350
    $u.SRevert.Add_CheckedChanged({ if (-not $script:Loading) { [void](Set-GameSetting (Get-ActiveGameId) 'autoRevert' ([bool]$this.Checked)) } })
    $u.SStart = Add-Switch $a (Tx 'Start with Windows, minimized') 15 166 350
    $u.SStart.Add_CheckedChanged({ if (-not $script:Loading) { Set-StartupEntry ([bool]$this.Checked) } })
    [void](Add-Divider $a 20 206 346)
    [void](Add-Caption $a (Tx 'Appearance') 20 222 200)
    # liquid glass effects (src\ui\Glass.cs); off = flat drawing. Efficiency mode turns every visual effect off.
    $glassOn = ($null -eq $script:Store.settings.glass) -or [bool]$script:Store.settings.glass
    $lowFx = [bool]$script:Store.settings.lowFx
    [Th]::GlassOn = $glassOn; [Th]::LowFx = $lowFx
    $u.SGlass = Add-Switch $a (Tx 'Liquid glass effects') 15 244 350
    $u.SGlass.Checked = $glassOn; $u.SGlass.Enabled = -not $lowFx
    Bind-Setting $u.SGlass 'glass' { [Th]::GlassOn = [bool]$script:Store.settings.glass; Invoke-RedrawAll $script:Form }
    $u.SLowFx = Add-Switch $a (Tx 'Efficiency mode (no visual effects)') 15 276 350
    $u.SLowFx.Checked = $lowFx
    Bind-Setting $u.SLowFx 'lowFx' {
        [Th]::LowFx = [bool]$script:Store.settings.lowFx
        $script:UI.SGlass.Enabled = -not [Th]::LowFx
        Invoke-RedrawAll $script:Form
        foreach ($fm in @([Windows.Forms.Application]::OpenForms)) { if ($fm -ne $script:Form) { try { if ($fm.PSObject.Methods['SyncTick']) { $fm.SyncTick() }; $fm.Invalidate($true) } catch { } } }   # overlays over the game (rainbow clock on/off)
    }
    $al = Add-Text $a (Tx 'Accent colour') 20 312 160 32 9.5 'Text'; $al.TextAlign = 'MiddleLeft'
    $u.SAccent = Add-Combo $a (Get-AccentLabels) 216 312 150
    $u.SAccent.Height = 32
    $u.SAccent.Add_SelectionChangeCommitted({ Save-SettingsAccent })

    # one global key combo per module (src\app\Hotkeys.ps1)
    $h = Add-Card $pg '' 426 72 386 360
    if (Test-Path Function:\Build-HotkeysCard) { Build-HotkeysCard $h }

    $m = Add-Card $pg '' 28 444 386 132
    [void](Add-Caption $m (Tx 'Macros') 20 16 300)
    $u.SMacros = Add-Switch $m (Tx 'Enable macros') 15 38 250
    $u.SMacros.Add_CheckedChanged({ if (-not $script:Loading) { Set-MacrosEnabled ([bool]$this.Checked) } })
    $warn = Add-Text $m (Tx 'Risk of ban: many games and anti-cheats forbid automated key presses. Only use macros where they are allowed.') 20 74 346 40 8.5 'Bad'
    $warn.ForeColor = [Th]::Bad

    $st = Add-Card $pg '' 426 444 386 132
    [void](Add-Caption $st (Tx 'Streaming') 20 16 300)
    $u.SStream = Add-Switch $st (Tx 'Streamer mode') 15 38 350
    $u.SStream.Checked = [bool]$script:Store.settings.streamerMode
    Bind-Setting $u.SStream 'streamerMode' { Update-CaptureGuard }
    $u.SStreamOv = Add-Switch $st (Tx 'Show input overlays on stream') 15 70 350
    $u.SStreamOv.Checked = [bool]$script:Store.settings.streamOverlays
    $u.SStreamOv.Enabled = [bool]$script:Store.settings.streamerMode
    $u.SStreamOv.Add_CheckedChanged({ if (-not $script:Loading) { Set-StreamShow $(if ($this.Checked) { @('crosshair', 'overlays', 'stats', 'decor', 'nowplaying', 'mic') } else { @('stats', 'nowplaying', 'mic') }); Update-CaptureGuard } })
    [void](Add-Text $st (Tx 'Off by default. Hides FastConfig overlays from OBS, Discord and Game Bar. Some screen recorders refuse to record while it is on.') 20 98 346 32 8.5 'Muted')

    # troubleshooting: a quiet row of tools, no extra box
    $r1 = Add-Btn $pg (Tx 'Reset everything') 28 592 148 36 -Danger
    $r1.Add_Click({ Invoke-UiResetAll })
    $r2 = Add-Btn $pg (Tx 'Restore original Fortnite file') 184 592 222 36
    $r2.Add_Click({ Invoke-RestoreFortniteFile })
    # without the Fortnite plugin: only when FastConfig did change Fortnite's file on this PC
    if (-not $script:FortnitePart -and -not (Test-Path -LiteralPath (Get-FortniteBackupPath))) { $r2.Visible = $false }
    $r3 = Add-Btn $pg (Tx 'Open data folder') 414 592 140 36
    $r3.Add_Click({ Start-Process explorer.exe "`"$($script:App.DataDir)`"" })
    $r4 = Add-Btn $pg (Tx 'View log') 562 592 96 36
    $r4.Add_Click({ if (Test-Path -LiteralPath $script:App.LogFile) { Start-Process notepad.exe "`"$($script:App.LogFile)`"" } else { Show-Toast (Tx 'Log is empty') } })
    $ver = Add-Text $pg (Tx 'Version {0}' $script:App.VersionLabel) 672 592 140 36 8.5 'Muted'; $ver.TextAlign = 'MiddleRight'
}

# ---------------- SETTINGS (v1) ----------------
# One scrolling column of sections (x 40..800), in this order (0.9.4):
#   Shortcuts, Quick menu, Startup and closing, Games (My games, Game safety), Internet, Updates, Appearance (dark or light,
#   light mode, themes, "Create a theme"), What's new, Support, Data and backup;
#   then the fold "Advanced" (remembered, settings.uiOpen 'settings'): Fine-tune colours, Screen fade, Streaming,
#   Remove my data. Every setting key is unchanged.
# Update-SettingsLayout stacks the visible cards in the order of $u.SCards (a card changes height: the shortcut list, the
# fold, the theme creator).
function Add-SettingsLabel($Card, [string]$Text, [int]$Y, [int]$W = 230) {
    $l = Add-Text $Card $Text 22 $Y $W 34 10 'Text'; $l.TextAlign = 'MiddleLeft'; $l.AutoEllipsis = $true
    return $l
}

# ---------------- What's new (src\data\whatsnew.json, built from docs\DEVLOG.md; English only) ----------------
$script:WhatsNewPath = $null   # tests: another file
function Get-WhatsNew {
    $none = [pscustomobject]@{ Version = ''; Items = @() }
    try {
        $f = $script:WhatsNewPath
        if (-not $f) { $root = if ($script:Root) { $script:Root } else { [string]$script:App.Root }; $f = Join-Path $root 'src\data\whatsnew.json' }
        if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { return $none }
        $j = ConvertFrom-Json ([IO.File]::ReadAllText($f))
        $items = @(@($j.items) | Where-Object { $_ -and $_.title } | Select-Object -First 8 | ForEach-Object { [pscustomobject]@{ Title = [string]$_.title; Text = [string]$_.text } })
        return [pscustomobject]@{ Version = [string]$j.version; Items = $items }
    } catch { if (Get-Command Write-Log -ErrorAction SilentlyContinue) { Write-Log WARN "whatsnew.json: $($_.Exception.Message)" }; return $none }
}
function Add-WhatsNewCard($Pg) {
    $u = $script:UI; $w = Get-WhatsNew
    if (-not $w.Items.Count) { return }
    $c = Add-Card $Pg '' 40 0 760 100; [void]$u.SCards.Add($c); $u.SWhatsNewCard = $c
    [void](Add-Caption $c (Tx 'What''s new') 22 14 300)
    if ($w.Version) { $v = Add-Text $c (Tx 'Version {0}' $w.Version) 538 14 200 20 9 'Muted'; $v.TextAlign = 'MiddleRight' }
    $y = 44; $bold = [Th]::F(9.5, [Drawing.FontStyle]::Bold)
    foreach ($it in $w.Items) {
        [void](Add-Text $c ([string][char]0x2022) 22 $y 14 22 9.5 'Muted')
        $tw = [Windows.Forms.TextRenderer]::MeasureText($it.Title, $bold).Width + 12   # GDI+ draws a bit wider than GDI measures
        [void](Add-Text $c $it.Title 38 $y $tw 22 9.5 'Text' -Bold)
        $tx = Add-Text $c $it.Text (38 + $tw) $y (738 - 38 - $tw) 22 9.5 'Muted'; $tx.AutoEllipsis = $true
        $y += 26
    }
    $c.Height = $y + 8
}
# The small "What's new" link (next to the version): the card, scrolled into view.
function Show-SettingsWhatsNew {
    $u = $script:UI; if (-not $u.SWhatsNewCard -or -not $u.SPage) { return }
    Move-SettingsTo $u.SWhatsNewCard
}
function Move-SettingsTo($Card) {
    $u = $script:UI
    $y = $Card.Top - $u.SPage.AutoScrollPosition.Y - 76
    $u.SPage.AutoScrollPosition = New-Object Drawing.Point 0, ([Math]::Max(0, $y))
}

# ---------------- The theme creator card (src\app\Theme.ps1 Add-ThemeCreator) ----------------
# "Create a theme" opens it under the themes; every change is a preview on the whole window until Save theme.
function Open-SettingsCreator {
    $u = $script:UI; if (-not $u.SCreatorCard) { return }
    if (-not $u.SCreatorOpen) {
        $u.SCreatorOpen = $true; $u.SCreatorCard.Visible = $true
        $u.SCreator.Tag.Name.Text = (Tx 'My theme {0}' (@(Get-UserThemes).Count + 1))
        Sync-ThemeCreator $u.SCreator
        Update-SettingsLayout
    }
    Move-SettingsTo $u.SCreatorCard
    if ($u.SCreator.Tag.Name.Box.IsHandleCreated -and -not $script:Headless) { [void]$u.SCreator.Tag.Name.Box.Focus() }
}
# Closed without saving: the saved colours come back (the preview is dropped).
function Close-SettingsCreator([switch]$Keep) {
    $u = $script:UI; if (-not $u.SCreatorOpen) { return }
    $u.SCreatorOpen = $false; $u.SCreatorCard.Visible = $false
    if (-not $Keep -and $script:ThemePreview) { Restore-AppTheme -Animate }
    Update-SettingsLayout
    Sync-SettingsAccent
}
# Save theme: the name and the colours shown are stored (Save-UserTheme), then used for good.
function Invoke-SettingsCreatorSave {
    $u = $script:UI; if (-not $u.SCreatorOpen) { return $false }
    $r = Save-UserTheme ([string]$u.SCreator.Tag.Name.Text)
    if (-not $r.Ok) { Show-Toast $r.Message 2; return $false }
    $t = Get-CurrentTheme
    Set-AppTheme -Accent $t.A -Accent2 $t.B -Accent3 $t.C -Background $t.Bg -Text $t.Text -Theme $t.Theme -Areas $t.X -Save
    Close-SettingsCreator -Keep
    Show-Toast $r.Message 1
    return $true
}
# "Fine-tune every part": leaves the creator and opens Advanced > Fine-tune colours.
function Open-SettingsFineTune {
    $u = $script:UI
    Close-SettingsCreator
    Set-UiFold 'settings' $true; Set-SettingsMore $true
    if ($u.SColoursCard) { Move-SettingsTo $u.SColoursCard }
}

function Build-SettingsPage($pg) {
    if (Test-FullProduct) { Build-SettingsPageFull $pg; Initialize-SettingsValues; return }
    $u = $script:UI
    [void](Add-PageHeader $pg (Tx 'Settings'))
    $pg.AutoScroll = $true; [DarkScroll]::Apply($pg)
    $u.SPage = $pg
    $u.SCards = New-Object Collections.ArrayList
    $u.SMore = New-Object Collections.ArrayList   # the cards under "Advanced"

    # ---- Look and themes: dark or light, fewer animations, then the themes (ready-made, yours) and "Create a theme" ----
    $tc = Add-Card $pg '' 40 0 760 320; [void]$u.SCards.Add($tc); $u.SThemesCard = $tc
    [void](Add-Caption $tc (Tx 'Appearance') 22 14 300)
    $y = 40
    # dark (default) or light paper (frosted glass is not offered: the owner-drawn controls paint opaque, so no real backdrop can show)
    [void](Add-SettingsLabel $tc (Tx 'Dark or light') $y)
    $u.STheme = New-Object Segmented; $u.STheme.SetBounds(458, $y, 280, 34); $u.STheme.Font = [Th]::H(9)
    foreach ($n in 'Dark', 'Light') { [void]$u.STheme.Items.Add((Tx $n)) }   # i18n: keys
    $tc.Controls.Add($u.STheme)
    $u.STheme.Add_SelectedChanged({ if (-not $script:Loading -and $this.SelectedIndex -ge 0) { Set-SettingsDarkLight (@('dark', 'light')[$this.SelectedIndex]) } })
    $y += 44
    $u.SLowFx = Add-Switch $tc (Tx 'Light mode: fewer animations') 17 $y 340   # settings.lowFx (Performance mode)
    $u.SLowFx.Checked = [bool]$script:Store.settings.lowFx
    $u.SLowFx.Add_CheckedChanged({ if (-not $script:Loading) { $script:Store.settings.lowFx = [bool]$this.Checked; Save-Store; [Th]::LowFx = [bool]$this.Checked; $script:Form.Invalidate($true) } })
    [void](Add-Text $tc (Tx 'No menu animations and fewer repaints. For slower PCs or while streaming.') 75 ($y + 28) 663 18 9 'Muted')
    $y += 66
    [void](Add-Divider $tc 22 $y 716)
    $y += 14
    [void](Add-Caption $tc (Tx 'Themes') 22 ($y + 8) 200)
    $u.SCreateBtn = Add-Btn $tc (Tx 'Create a theme') 548 $y 190 34 -Primary
    $u.SCreateBtn.Add_Click({ Open-SettingsCreator })
    $y += 48
    $u.SThemesTop = $y
    [void](Add-SettingsLabel $tc (Tx 'Ready-made') $y)
    [void](Add-Text $tc (Tx 'Click one to use it.') 22 ($y + 30) 240 20 9 'Muted')
    $u.SMineLabel = Add-SettingsLabel $tc (Tx 'Yours') ($y + 150)
    $u.SMineHint = Add-Text $tc (Tx 'Click to use it. The cross deletes it.') 22 ($y + 180) 240 36 9 'Muted'
    $u.SMineNone = Add-Text $tc (Tx 'Nothing yet. Press "Create a theme" to make one.') 276 ($y + 150) 462 34 9.5 'Muted'; $u.SMineNone.TextAlign = 'MiddleLeft'
    $u.SPalettes = @()
    Sync-SettingsThemes

    # ---- Create a theme: hidden until the button is pressed ----
    $cr = Add-Card $pg '' 40 0 760 304; [void]$u.SCards.Add($cr); $u.SCreatorCard = $cr; $u.SCreatorOpen = $false
    [void](Add-Caption $cr (Tx 'Create a theme') 22 14 300)
    $u.SCreator = Add-ThemeCreator $cr 22 44 716
    $by = $u.SCreator.Bottom + 12
    $u.SCreatorSave = Add-Btn $cr (Tx 'Save theme') 22 $by 150 36 -Primary
    $u.SCreatorSave.Add_Click({ [void](Invoke-SettingsCreatorSave) })
    $u.SCreatorCancel = Add-Btn $cr (Tx 'Cancel') 180 $by 110 36
    $u.SCreatorCancel.Add_Click({ Close-SettingsCreator })
    $u.SCreatorMore = Add-Btn $cr (Tx 'Fine-tune every part') 498 $by 240 36 -Flat
    $u.SCreatorMore.Add_Click({ Open-SettingsFineTune })
    $cr.Height = $by + 36 + 18
    $cr.Visible = $false

    # ---- Games: My games, then Game safety (src\app\GameSafety.ps1) ----
    $g = Add-Card $pg '' 40 0 760 90; [void]$u.SCards.Add($g)
    [void](Add-Caption $g (Tx 'Games') 22 14 200)
    if (Test-Path Function:\Add-MyGamesRow) { Add-MyGamesRow $g 40 }   # src\app\FirstRun.ps1: My games, the list and "Add a game"
    $g.Height = 86
    if (Test-Path Function:\Add-SafetyCard) { Add-SafetyCard $pg }

    # ---- Startup and behaviour ----
    $a = Add-Card $pg '' 40 0 760 200; [void]$u.SCards.Add($a)
    [void](Add-Caption $a (Tx 'Startup and closing') 22 14 300)
    $y = 40
    [void](Add-SettingsLabel $a (Tx 'Start FastConfig with Windows') $y)
    if (Test-Path Function:\Add-StartupModeRow) { Add-StartupModeRow $a 318 $y 420 }   # src\app\StartupSettings.ps1
    $y += 44
    [void](Add-SettingsLabel $a (Tx 'When I close the window') $y)
    $u.SClose = New-Object Segmented; $u.SClose.SetBounds(458, $y, 280, 34); $u.SClose.Font = [Th]::H(9)
    foreach ($n in 'Keep in tray', 'Quit') { [void]$u.SClose.Items.Add((Tx $n)) }   # i18n: keys
    $a.Controls.Add($u.SClose)
    $u.SClose.Add_SelectedChanged({ if (-not $script:Loading -and $script:UI.SClose.SelectedIndex -ge 0) { Set-CloseAction $(if ($script:UI.SClose.SelectedIndex -eq 0) { 'tray' } else { 'quit' }) } })
    $y += 44
    if ($script:UiLanguagePicker) { Add-SettingsLanguageRow $a $y; $y += 44 }   # V1: English only (src\core\I18n.ps1)
    $a.Height = $y + 6

    # ---- Shortcuts ----
    $h = Add-Card $pg '' 40 88 760 200; [void]$u.SCards.Add($h)
    if (Test-Path Function:\Build-ShortcutsCard) { Build-ShortcutsCard $h }   # src\app\Hotkeys.ps1

    # ---- Quick menu: the in-game menu, set up on its own page ----
    $qm = Add-Card $pg '' 40 0 760 92; [void]$u.SCards.Add($qm)
    [void](Add-Caption $qm (Tx 'Quick menu') 22 14 300)
    $nt = Add-Text $qm (Tx 'The menu you open over the game: its key, its place and what it shows.') 22 42 500 34 9.5 'Muted'; $nt.TextAlign = 'MiddleLeft'
    $u.SQuickBtn = Add-Btn $qm (Tx 'Set up the quick menu') 538 40 200 36
    $u.SQuickBtn.Add_Click({ Show-Page 'QuickMenu' })

    # ---- What's new, Updates (src\app\Updater.ps1: hidden while no real update URL is set), Support (src\app\Support.ps1) ----
    $netFrom = $u.SCards.Count
    if (Test-Path Function:\Add-NetCard) { Add-NetCard $pg }   # the internet choice (src\app\NetPage.ps1)
    if (Test-Path Function:\Add-UpdateCard) { Add-UpdateCard $pg }
    $netCards = @(for ($i = $netFrom; $i -lt $u.SCards.Count; $i++) { $u.SCards[$i] })
    Add-WhatsNewCard $pg
    if (Test-Path Function:\Add-SupportCard) { Add-SupportCard $pg }   # "Support FastConfig" (hidden while SUPPORT_URL is the placeholder)

    # ---- Advanced (fold, remembered): the rest of the settings ----
    $mh = Add-Card $pg '' 40 0 760 52; [void]$u.SCards.Add($mh); $u.SMoreHead = $mh
    $u.SMoreBtn = Add-FoldHeader $mh 'settings' (Tx 'Advanced') 14 8 140 { param($Open) Set-SettingsMore $Open }
    $nt = Add-Text $mh (Tx 'Fine-tune colours, screen fade, streaming, remove my data') 164 8 574 36 9 'Muted'; $nt.TextAlign = 'MiddleLeft'

    # Fine-tune colours: the 6-area editor (src\app\Theme.ps1, docs\THEME-API.md); every choice applies at once, with a cross-fade
    $cc = Add-Card $pg '' 40 0 760 290; [void]$u.SCards.Add($cc); [void]$u.SMore.Add($cc); $u.SColoursCard = $cc
    [void](Add-Caption $cc (Tx 'Fine-tune colours') 22 14 300)
    $u.SEditor = Add-ThemeEditor $cc 22 40 716 'settings' { param($ed, $dy) Move-SettingsColourRows $dy }   # simple first, "All parts" folded (src\app\Theme.ps1)
    $eb = $u.SEditor.Bottom
    # live preview: the app's own button and switches, in the colours in use (they change nothing)
    $go = Add-PrimaryBtn $cc (Tx 'Activate') 22 ($eb + 4) 130 36
    $t1 = Add-Switch $cc '' 176 ($eb + 8) 52; $t1.Checked = $true
    $t2 = Add-Switch $cc '' 236 ($eb + 8) 52
    $hint = Add-Text $cc (Tx 'Live preview') 298 ($eb + 12) 200 20 9 'Muted'
    $u.SPreviewRow = @($go, $t1, $t2, $hint)
    $u.SSaveTheme = Add-Btn $cc (Tx 'Save as theme') 12 ($eb + 50) 130 30 -Flat
    $u.SSaveTheme.Add_Click({ Invoke-SettingsSaveTheme })
    $u.SColourReset = Add-Btn $cc (Tx 'Reset colours') 150 ($eb + 50) 120 30 -Flat
    $u.SColourReset.Add_Click({ Reset-SettingsColours })
    $cc.Height = $eb + 94

    # Screen fade: the fade over a resolution change (src\core\ScreenMode.ps1)
    $tr = Add-Card $pg '' 40 0 760 156; [void]$u.SCards.Add($tr); [void]$u.SMore.Add($tr)
    [void](Add-Caption $tr (Tx 'Screen fade') 22 14 200)
    $u.SFade = Add-Switch $tr (Tx 'Fade when the resolution changes') 17 40 340
    $u.SFade.Checked = [bool]$script:Store.settings.screenFade
    $u.SFade.Add_CheckedChanged({ $script:UI.SFadeTry.Enabled = $this.Checked; if (-not $script:Loading) { Set-SettingField 'screenFade' ([bool]$this.Checked) } })
    $u.SFadeTry = Add-Btn $tr (Tx 'Test it') 608 38 130 34; $u.SFadeTry.Enabled = $u.SFade.Checked
    $u.SFadeTry.Add_Click({ Invoke-TransitionTest ([string]$script:Store.settings.screenFadeSpeed) })
    [void](Add-Text $tr (Tx 'Not shown over a protected game or a game in exclusive full screen.') 22 126 716 20 9 'Muted')
    [void](Add-SettingsLabel $tr (Tx 'Speed') 84)
    $u.SFadeSpeed = New-Object Segmented; $u.SFadeSpeed.SetBounds(458, 84, 280, 34); $u.SFadeSpeed.Font = [Th]::H(9)
    foreach ($n in 'Fast', 'Normal', 'Slow') { [void]$u.SFadeSpeed.Items.Add((Tx $n)) }   # i18n: keys
    $u.SFadeSpeed.SetSelectedSilently([Math]::Max(0, [Array]::IndexOf([string[]]@('fast', 'normal', 'slow'), [string]$script:Store.settings.screenFadeSpeed))); $tr.Controls.Add($u.SFadeSpeed)
    $u.SFadeSpeed.Add_SelectedChanged({ if (-not $script:Loading -and $this.SelectedIndex -ge 0) { Set-SettingField 'screenFadeSpeed' (@('fast', 'normal', 'slow')[$this.SelectedIndex]) } })

    # Streaming
    $st = Add-Card $pg '' 40 588 760 238; [void]$u.SCards.Add($st); [void]$u.SMore.Add($st)
    [void](Add-Caption $st (Tx 'Streaming') 22 14 200)
    $u.SStream = Add-Switch $st (Tx 'Hide FastConfig from captures') 17 38 340
    $u.SStream.Add_CheckedChanged({ if (-not $script:Loading) { $script:Store.settings.streamerMode = [bool]$this.Checked; Save-Store; Update-CaptureGuard } })
    [void](Add-Text $st (Tx 'Some recorders refuse to record while it is on.') 75 66 600 18 9 'Muted')
    $u.SStreamCard = $st
    $u.SStreamHead = @((Add-Divider $st 22 96 716), (Add-Caption $st (Tx 'Stays visible on stream') 22 108 300))
    $u.SStreamKinds = [ordered]@{}
    $i = 0
    foreach ($id in @($script:StreamShowLabels.Keys | Where-Object { -not (Test-V2Hidden $_) })) {   # V2 features hidden (src\core\Paths.ps1)
        $x = 17 + ($i % 2) * 360; $yy = 132 + [int][Math]::Floor($i / 2) * 32
        $sw = Add-Switch $st (Tx ([string]$script:StreamShowLabels[$id])) $x $yy 340; $sw.Tag = $id
        $sw.Add_CheckedChanged({ if (-not $script:Loading) { Set-StreamKindShown ([string]$this.Tag) ([bool]$this.Checked) } })
        $u.SStreamKinds[$id] = $sw; $i++
    }
    $st.Height = 132 + 32 * [int][Math]::Ceiling($i / 2) + 10

    # Data and backup: files, log, diagnostics, the welcome questions again, the way out when something looks wrong
    $hp = Add-Card $pg '' 40 0 760 226; [void]$u.SCards.Add($hp); $u.SDataCard = $hp
    [void](Add-Caption $hp (Tx 'Data and backup') 22 14 300)
    $bx = 22
    foreach ($b in @(@((Tx 'Backup and restore'), 190, { if (Test-PageAllowed 'Backup') { Show-Page 'Backup' } }),   # i18n-ok
                     @((Tx 'Open data folder'), 160, { Start-Process explorer.exe "`"$($script:App.DataDir)`"" }),
                     @((Tx 'View log'), 120, { if (Test-Path -LiteralPath $script:App.LogFile) { Start-Process notepad.exe "`"$($script:App.LogFile)`"" } else { Show-Toast (Tx 'Log is empty') } }),
                     @((Tx 'Export diagnostics'), 170, { Invoke-ExportDiagnostics }))) {
        $btn = Add-Btn $hp ([string]$b[0]) $bx 40 ([int]$b[1]) 36
        $btn.Add_Click($b[2]); $bx += [int]$b[1] + 8
    }
    $u.SFirstSetup = Add-Btn $hp (Tx 'Run first setup') 22 88 200 36
    $u.SFirstSetup.Add_Click({ Show-Page 'Home'; Show-FirstRun -Replay })
    $nt = Add-Text $hp (Tx 'Go through the welcome questions again.') 232 88 506 36 9 'Muted'; $nt.TextAlign = 'MiddleLeft'
    # the way out when something looks wrong: Back to normal and every overlay off (deletes nothing)
    $u.SDangerReset = Add-Btn $hp (Tx 'Switch everything off') 22 136 200 36 -Danger
    $u.SDangerReset.Add_Click({ Invoke-UiResetAll })
    $nt = Add-Text $hp (Tx 'Back to normal and every overlay off. Your presets and settings stay.') 232 136 506 36 9 'Muted'; $nt.TextAlign = 'MiddleLeft'
    $vt = "$($script:App.Name)  $([char]0x00B7)  $(Tx 'Version {0}' $script:App.VersionLabel)"
    $vw = [Windows.Forms.TextRenderer]::MeasureText($vt, [Th]::Reg(8.5)).Width + 14
    $vl = Add-Text $hp $vt 22 188 $vw 30 8.5 'Muted'; $vl.TextAlign = 'MiddleLeft'
    $u.SWhatsNewLink = Add-Btn $hp (Tx 'What''s new') (22 + $vw + 4) 188 110 30 -Flat   # next to the version: the What's new card, scrolled into view
    $u.SWhatsNewLink.Add_Click({ Show-SettingsWhatsNew })

    # Remove my data (the only thing here that deletes anything: last, red)
    $dz = Add-Card $pg '' 40 0 760 112; [void]$u.SCards.Add($dz); [void]$u.SMore.Add($dz); $u.SDangerCard = $dz
    [void](Add-Caption $dz (Tx 'Remove my data') 22 14 300)
    $u.SDangerRemove = Add-Btn $dz (Tx 'Remove my data and quit') 22 46 230 36 -Danger
    $u.SDangerRemove.Add_Click({ Invoke-UiRemoveData })
    $nt = Add-Text $dz (Tx 'Puts the screen back, then deletes your presets, settings and log.') 262 46 476 36 9 'Muted'; $nt.TextAlign = 'MiddleLeft'

    # the order on screen: what a player changes first at the top, the fold and its cards last
    $first = @(@($h, $qm, $a, $g, $u.SSafetyCard) + $netCards + @($tc, $cr, $u.SWhatsNewCard, $u.SupCard, $hp) | Where-Object { $_ })
    $rest = @(@($u.SCards) | Where-Object { $first -notcontains $_ })
    $u.SCards.Clear(); foreach ($c in @($first + $rest)) { [void]$u.SCards.Add($c) }
    foreach ($c in @($u.SCards)) { $c.Plain = $true }   # sections with an underlined heading, no box
    $mh.RuleY = 0
    $sp = New-Object Windows.Forms.Panel; $sp.SetBounds(0, 1100, 10, 24); $sp.BackColor = [Th]::Bg; $pg.Controls.Add($sp); $u.SSpacer = $sp   # bottom margin of the scroll area
    # the shortcut list and the sync of the switches follow the saved settings each time the page is shown
    # (leaving the page drops an unsaved theme being created: the saved colours come back)
    $pg.Add_VisibleChanged({ if ($this.Visible) { Sync-SettingsOnShow } else { Close-SettingsCreator } })
    # vertical scrolling only: no horizontal bar and no grey corner box beside the vertical one
    $pg.AutoScroll = $false; $pg.HorizontalScroll.Maximum = 0; $pg.HorizontalScroll.Enabled = $false; $pg.HorizontalScroll.Visible = $false; $pg.AutoScroll = $true
    Set-SettingsMore (Get-UiFold 'settings')
    Initialize-SettingsValues -Building
    $script:SettingsBuilt = [Diagnostics.Stopwatch]::StartNew()
}
# The editor got taller / shorter (its "Advanced" fold): what sits under it follows, the card and the page layout too.
function Move-SettingsColourRows([int]$Dy) {
    $u = $script:UI; if (-not $u.SSaveTheme) { return }
    foreach ($c in @($u.SPreviewRow) + @($u.SSaveTheme, $u.SColourReset)) { $c.Top += $Dy }
    $card = $u.SEditor.Parent; $card.Height += $Dy; $card.Invalidate()
    Update-SettingsLayout
}
# ---------------- Language (settings.language, src\core\I18n.ps1) ----------------
# "Language   [Restart to apply.] [Restart now]   [English v]". Pages are built once: a new language is saved and applies
# after a restart. Restart now is refused while Active (same rule as Restart as admin): the note says why.
function Add-SettingsLanguageRow($Card, [int]$Y) {
    $u = $script:UI
    [void](Add-SettingsLabel $Card (Tx 'Language') $Y 120)
    $u.SLangNote = Add-Text $Card (Tx 'Restart to apply.') 150 $Y 278 34 9.5 'Muted'; $u.SLangNote.TextAlign = 'MiddleRight'; $u.SLangNote.AutoEllipsis = $true
    $u.SLangRestart = Add-Btn $Card (Tx 'Restart now') 436 $Y 134 34
    $u.SLangRestart.Add_Click({ [void](Invoke-UiLanguageRestart) })
    $u.SLang = Add-Combo $Card ([string[]]@(Get-UiLanguageChoices | ForEach-Object { $_.Name })) 578 $Y 160   # autonyms, never translated
    $u.SLang.Height = 34
    $u.SLang.Add_SelectionChangeCommitted({
        if ($script:Loading) { return }
        $ids = @(Get-UiLanguageChoices | ForEach-Object { $_.Id }); $i = $script:UI.SLang.SelectedIndex
        if ($i -ge 0 -and $i -lt $ids.Count) { [void](Set-UiLanguage $ids[$i]) }
        Sync-SettingsLanguage
    })
    Sync-SettingsLanguage
}
function Sync-SettingsLanguage {
    $u = $script:UI; if (-not $u.SLang) { return }
    $ids = [string[]]@(Get-UiLanguageChoices | ForEach-Object { $_.Id })
    $want = Get-UiLanguageSetting; if (-not $want) { $want = Get-UiLanguage }
    $was = $script:Loading; $script:Loading = $true
    try { $u.SLang.SelectedIndex = [Array]::IndexOf($ids, $want) } finally { $script:Loading = $was }
    $pending = ($want -cne (Get-UiLanguage))
    $active = [bool]$script:Store.state.active
    $u.SLangNote.Text = if ($active) { Tx 'Back to normal first' } else { Tx 'Restart to apply.' }
    $u.SLangNote.Visible = $pending; $u.SLangRestart.Visible = $pending
    $u.SLangRestart.Enabled = -not $active
    $u.SLangRestart.Invalidate()
}
# Restart now: a hidden helper starts FastConfig again once this one has quit (Restart-FastConfig). Returns $true when quitting.
function Invoke-UiLanguageRestart {
    $r = Restart-FastConfig
    if (-not $r.Ok) { Show-Toast $r.Message 2; Sync-SettingsLanguage; return $false }
    Invoke-UiQuit $true
    return $true
}

# Light refresh each time the page is shown (another page may have changed a hotkey, the menu, a switch): no layout work elsewhere.
function Sync-SettingsOnShow {
    $u = $script:UI; if (-not $u.SCards) { return }
    $was = $script:Loading; $script:Loading = $true
    try {
        if ($u.SClose) { $u.SClose.SetSelectedSilently($(if ((Get-CloseAction) -eq 'tray') { 0 } else { 1 })) }
    } finally { $script:Loading = $was }
    if (Test-Path Function:\Sync-StartupRows) { Sync-StartupRows }
    if (Test-Path Function:\Sync-SafetyCard) { Sync-SafetyCard }
    Sync-SettingsStream
    Sync-SettingsLanguage   # Active may have changed: Restart now and its note follow
    Sync-SettingsAccent
    # the shortcut list is slow to build: not twice in a row on the first show
    if ($script:SettingsBuilt -and $script:SettingsBuilt.ElapsedMilliseconds -lt 1500) { $script:SettingsBuilt = $null; return }
    if (Test-Path Function:\Sync-HotkeysCard) { Sync-HotkeysCard }
}

# "Advanced" fold: closed = one header row; open = Fine-tune colours, Screen fade, Streaming, Remove my data (remembered: Get-UiFold 'settings').
function Set-SettingsMore([bool]$Open) {
    $u = $script:UI
    $u.SMoreOpen = $Open
    foreach ($c in @($u.SMore)) { $c.Visible = $Open }
    if ($u.SMoreBtn) { Set-FoldHeader $u.SMoreBtn $Open }
    Update-SettingsLayout
}

# Cards stacked from y 88, 16 px apart (scroll offset kept).
function Update-SettingsLayout {
    $u = $script:UI; if (-not $u.SCards -or -not $u.SPage) { return }
    $off = $u.SPage.AutoScrollPosition.Y; $y = 88
    foreach ($c in @($u.SCards)) { $c.Top = $y + $off; if (-not $u.SMoreOpen -and $u.SMore -contains $c) { continue }; if ($c -eq $u.SCreatorCard -and -not $u.SCreatorOpen) { continue }; $y += $c.Height + 16 }   # a folded card (or the theme creator, until opened) is hidden and takes no room
    if ($u.SSpacer) { $u.SSpacer.Top = $y + $off }
}

# The Streaming checklist: one module shown / hidden on stream.
function Set-StreamKindShown([string]$Id, [bool]$Show) {
    $cur = @(Get-StreamShow | Where-Object { $_ -ne $Id })
    if ($Show) { $cur += $Id }
    Set-StreamShow ([string[]]@($script:StreamShowLabels.Keys | Where-Object { $cur -contains $_ }))
    Update-CaptureGuard
}

function Sync-SettingsStream {
    $u = $script:UI
    $s = $script:Store.settings; $was = $script:Loading; $script:Loading = $true
    try {
        if ($u.SStream) { $u.SStream.Checked = [bool]$s.streamerMode }
        if ($u.SStreamKinds) {
            $show = @(Get-StreamShow)
            foreach ($id in @($u.SStreamKinds.Keys)) { $sw = $u.SStreamKinds[$id]; $sw.Checked = ($show -contains $id); $sw.Enabled = [bool]$s.streamerMode; $sw.Visible = (Test-ModuleAvailable $id) }
        }
        # the "stays visible" list only makes sense while FastConfig is hidden: not shown (rather than greyed) otherwise
        if ($u.SStreamCard) {
            foreach ($c in @($u.SStreamHead) + @($u.SStreamKinds.Values)) { if (-not [bool]$s.streamerMode) { $c.Visible = $false } }
            if ([bool]$s.streamerMode) { foreach ($c in @($u.SStreamHead)) { $c.Visible = $true } }
            $h = if ([bool]$s.streamerMode) { 238 } else { 96 }
            if ($u.SStreamCard.Height -ne $h) { $u.SStreamCard.Height = $h; $u.SStreamCard.Invalidate(); Update-SettingsLayout }
        }
        if ($u.SStreamOv) { $u.SStreamOv.Checked = [bool]$s.streamerMode -and [bool]$s.streamOverlays; $u.SStreamOv.Enabled = [bool]$s.streamerMode }   # full build
    } finally { $script:Loading = $was }
}

# Switch states from the saved settings (without running their handlers).
function Initialize-SettingsValues([switch]$Building) {
    $u = $script:UI; $s = $script:Store.settings
    $was = $script:Loading; $script:Loading = $true
    try {
        if ($u.SLaunch) { $u.SLaunch.Checked = [bool](Get-GameSetting (Get-ActiveGameId) 'launchAfter') }
        if ($u.STray) { $u.STray.Checked = ((Get-CloseAction) -eq 'tray') }
        if ($u.SClose) { $u.SClose.SetSelectedSilently($(if ((Get-CloseAction) -eq 'tray') { 0 } else { 1 })) }
        if ($u.SAuto) { $u.SAuto.Checked = (Test-AutoDetectGame) }
        if ($u.SRevert) { $u.SRevert.Checked = [bool](Get-GameSetting (Get-ActiveGameId) 'autoRevert') }
        if ($u.SStart) { $u.SStart.Checked = Test-StartupEntry }
        if ($u.SMacros) { $u.SMacros.Checked = [bool]$s.macrosEnabled }
        if ($u.SFade) { $u.SFade.Checked = [bool]$s.screenFade; $u.SFadeSpeed.SetSelectedSilently([Math]::Max(0, [Array]::IndexOf([string[]]@('fast', 'normal', 'slow'), [string]$s.screenFadeSpeed))) }
        Sync-SettingsAccent
        if ($u.SExOver) { $u.SExOver.Checked = [bool]$s.extraOverlays }
        if ($u.SExPerf) { $u.SExPerf.Checked = [bool]$s.extraPerf }
        if ($u.SExCross) { $u.SExCross.Checked = [bool]$s.extraCrosshair }
    } finally { $script:Loading = $was }
    if (Test-Path Function:\Sync-StartupRows) { Sync-StartupRows }
    if (-not $Building -and (Test-Path Function:\Sync-SafetyCard)) { Sync-SafetyCard }
    Sync-SettingsStream
    if (Test-Path Function:\Sync-HotkeysCard) { Sync-HotkeysCard }
    # My games row, the Fortnite file button; a full re-gating only after a change (import), not on the first build
    if ($Building) { Sync-SettingsGames } elseif (Test-Path Function:\Sync-GameGating) { Sync-GameGating }
}

# An extra feature was switched on / off in Settings: its tab appears / disappears and it starts / stops at once.
function Update-ExtraFeatures([string]$Which) {
    Update-NavLayout
    if ($Which -eq 'crosshair' -and -not (Test-Feature 'crosshair')) { Hide-Crosshair }
    if ($Which -eq 'overlays') { if (Test-Path Function:\Update-OverlayWindows) { Update-OverlayWindows } }
    if ($Which -eq 'perf') {
        if (-not (Test-Feature 'perf') -and (Test-Path Function:\Stop-PerfFps)) { if ((Get-PerfOptions).ShowFps) { Set-PerfFpsSwitch $false }; Stop-PerfFps }
        if (Test-Path Function:\Update-PerfUi) { Update-PerfUi }
    }
    if (Test-Path Function:\Update-ModuleHotkeys) { [void](Update-ModuleHotkeys) }
}

# Danger zone > Remove my data and quit: offers a backup first, then the usual confirmation (Invoke-UiUninstall, src\app\Actions.ps1).
# $ExportPath / $Choice: tests only (no dialog). Returns $false when the player backed out.
function Invoke-UiRemoveData([string]$ExportPath = '', [int]$Choice = -2) {
    if ($Choice -eq -2) {
        if ($script:Headless) { return $false }
        $Choice = [Dlg2]::Choice($script:Form, (Tx 'Export your data first?'), (Tx "Removing your data deletes your presets, crosshairs, Decor pictures and settings.`nA backup file lets you bring them back."), [string[]]@((Tx 'Cancel'), (Tx 'Remove without backup'), (Tx 'Export first')), 2, -1)
    }
    if ($Choice -lt 1) { return $false }
    if ($Choice -eq 2) {
        if (-not $ExportPath) {
            # pick where to save, then go straight on to the removal confirmation (cancel the file box = nothing removed)
            if ($script:Headless) { return $false }
            $d = New-Object Windows.Forms.SaveFileDialog; $d.Filter = (Tx 'FastConfig backup (*.fcbackup)') + '|*.fcbackup'
            $d.FileName = "FastConfig-backup-$((Get-Date).ToString('yyyy-MM-dd')).fcbackup"   # i18n-ok
            try { if ($d.ShowDialog($script:Form) -ne 'OK') { return $false }; $ExportPath = $d.FileName } finally { $d.Dispose() }
        }
        $r = Export-AppBackup $ExportPath
        Show-Toast $r.Message $(if ($r.Ok) { 1 } else { 2 })
        if (-not $r.Ok) { return $false }
    }
    Invoke-UiUninstall
    return $true
}

function Apply-QuickMenuSetting {
    if (-not (Update-QuickMenuHotkey)) { Show-Toast (Tx 'That quick menu key could not be registered (already used?)') 2 }
}

function Set-MacrosEnabled([bool]$On) {
    if ($On) {
        $ok = [Dlg2]::Confirm($script:Form, (Tx 'Enable macros?'), (Tx "Macros that send key presses can get your account BANNED in games that forbid them (Fortnite, Valorant and others).`n`nOnly enable this if you know what you are doing."), (Tx 'I understand the risk'), $true)
        if (-not $ok) { $script:Loading = $true; $script:UI.SMacros.Checked = $false; $script:Loading = $false; return }
    }
    $script:Store.settings.macrosEnabled = $On; Save-Store
    Update-NavLayout
    if ($On) { if (Test-Path Function:\Start-Macros) { Start-Macros } } else { if (Test-Path Function:\Stop-Macros) { Stop-Macros }; if ($script:CurrentPage -eq 'Macros') { Show-Page 'Home' } }
}

# -Shots: the Settings page at the smallest comfortable window (1040 x 700) and a big one: the top (themes), the theme creator
# open, What's new, Advanced open (colours, data). The page is put back as it was.
function Save-SettingsShots([string]$Dir) {
    if (-not (Test-Path Function:\Save-FormShot)) { return }
    $u = $script:UI; $f = $script:Form; if (-not $u.SPage -or -not $u.SThemesCard) { return }
    $size0 = $f.Size; $more0 = [bool]$u.SMoreOpen
    foreach ($sz in @(@(1040, 700, 'small'), @(1600, 1000, 'big'))) {
        $f.MinimumSize = New-Object Drawing.Size 640, 420
        Set-WindowFit (New-Object Drawing.Size $sz[0], $sz[1]); Show-Page 'Settings'; Set-SettingsMore $false
        $tag = [string]$sz[2]
        $u.SPage.AutoScrollPosition = New-Object Drawing.Point 0, 0; Save-FormShot $Dir "Settings-$tag-1-top"
        Open-SettingsCreator; Save-FormShot $Dir "Settings-$tag-2-creator"; Set-ThemeCreatorBlend $u.SCreator $true; Move-SettingsTo $u.SCreatorCard; Save-FormShot $Dir "Settings-$tag-2b-creator-blend"; Close-SettingsCreator   # i18n-ok
        if ($u.SWhatsNewCard) { Move-SettingsTo $u.SWhatsNewCard; Save-FormShot $Dir "Settings-$tag-3-whatsnew" }
        $u.SPage.AutoScrollPosition = New-Object Drawing.Point 0, 5000; Save-FormShot $Dir "Settings-$tag-4-bottom"
        Set-SettingsMore $true
        Move-SettingsTo $u.SColoursCard; Save-FormShot $Dir "Settings-$tag-5-advanced"
        Move-SettingsTo $u.SDataCard; Save-FormShot $Dir "Settings-$tag-6-data"
        Set-SettingsMore $false
    }
    $f.UpdateMinimum(); Set-WindowFit $size0; Set-SettingsMore $more0
    $u.SPage.AutoScrollPosition = New-Object Drawing.Point 0, 0
}

# "Restore original Fortnite file" (Settings > Backup and repair today; the Game page Repair fold later).
function Invoke-RestoreFortniteFile {
    if ([Dlg2]::Confirm($script:Form, (Tx 'Restore the original file?'), (Tx 'Fortnite settings go back to what they were before this app first changed them.'), (Tx 'Restore'), $false)) {
        $r = Restore-FortniteBackup { $true }; Show-Toast $r.Message $(if ($r.Ok) { 1 } else { 2 })
        if ($r.Ok -and (Get-Command Add-HistoryChange -ErrorAction SilentlyContinue)) { [void](Add-HistoryChange 'graphics' (Tx 'Original Fortnite file restored')) }
        Update-Ui
    }
}
