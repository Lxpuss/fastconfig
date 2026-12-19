# Fenetre principale : barre de titre, menu lateral, pages.
# Les controles sont gardes dans $script:UI ; le profil en cours d'edition est $script:Cur.
# Les gestionnaires d'evenements ne sont pas des "closures" : ils lisent le chemin du champ dans .Tag.

$script:UI = @{}
$script:SideW = 62   # the icon rail's width (it opens to 200 px over the page on hover); the pages keep their 844 px column, centred
$script:Pages = [ordered]@{}
$script:Afters = @{}
$script:Loading = $false
$script:Quitting = $false

$script:QualityNames = @('Low', 'Medium', 'High', 'Epic')   # i18n: keys
$script:HotkeyChoices = @('Ctrl + Alt + T', 'Ctrl + Alt + F9', 'Ctrl + Alt + F10', 'Ctrl + Shift + T', 'Alt + F8')   # i18n-ok
$script:QuickKeyChoices = @('F8', 'F7', 'Ctrl + F1', 'Alt + Insert', 'Ctrl + Alt + Q')   # no bare F1-F5: Fortnite build keys   # i18n-ok

# ---------- Liaison controles <-> profil ----------
function Set-ProfileField([string]$Path, $Value) {
    if ($script:Loading) { return }
    $o = $script:Cur; $parts = $Path -split '\.'
    for ($i = 0; $i -lt $parts.Count - 1; $i++) { $o = $o.($parts[$i]) }
    $o.($parts[$parts.Count - 1]) = $Value
    if ($Path -eq 'mStretch' -or $Path -eq 'mColors') { $script:Cur.mScreen = [bool]($script:Cur.mStretch -or $script:Cur.mColors) }   # umbrella flag kept in step
    Save-Working
    $after = $script:Afters[$Path]
    if ($after) { & $after }
    if ($Path -eq 'mCross') { Sync-ModuleActiveSoon }   # page switch = the module's master switch follows
}
function Set-SettingField([string]$Name, $Value) {
    if ($script:Loading) { return }
    $script:Store.settings.$Name = $Value
    if ($Name -eq 'autoDetectGame' -and $Value) { Repair-AutoDetectChoice }
    Save-Store
    $after = $script:Afters["settings.$Name"]
    if ($after) { & $after }
    if ($Name -match '\A(perf(Monitor|Dnd|Power|Priority)|opt\w+|boost\w+)\z') { Sync-ModuleActiveSoon }
}
# Master switches on screen follow a page switch at once (store cards, header pill). Other changes (overlay / decor
# tiles) are picked up by the 2 s tick.
function Sync-ModuleActiveSoon { if (Test-Path Function:\Sync-ModuleActiveUi) { try { Sync-ModuleActiveUi } catch { } } }
function Bind-Slider($Row, [string]$Path, [scriptblock]$After = $null) {
    $Row.Slider.Tag = $Path
    if ($After) { $script:Afters[$Path] = $After }
    $Row.Slider.Add_ValueChanged({ Set-ProfileField $this.Tag $this.Value })
}
function Bind-Switch($Sw, [string]$Path, [scriptblock]$After = $null) {
    $Sw.Tag = $Path
    if ($After) { $script:Afters[$Path] = $After }
    $Sw.Add_CheckedChanged({ Set-ProfileField $this.Tag ([bool]$this.Checked) })
}
function Bind-Setting($Sw, [string]$Name, [scriptblock]$After = $null) {
    $Sw.Tag = $Name
    if ($After) { $script:Afters["settings.$Name"] = $After }
    $Sw.Add_CheckedChanged({ Set-SettingField $this.Tag ([bool]$this.Checked) })
}

# ---------- Synchronisation ----------
# Pages are built the first time they are opened: every control below may not exist yet (checked before use).
function Sync-UiFromProfile {
    $script:Loading = $true
    try {
        $p = $script:Cur; $u = $script:UI
        foreach ($m in @(@('ModStretch', 'mStretch'), @('ModColors', 'mColors'), @('ScrOn', 'mScreen'), @('GfxOn', 'mGfx'), @('ModCross', 'mCross'), @('CrossOn', 'mCross'))) {
            if ($u[$m[0]]) { $u[$m[0]].Checked = [bool]$p.($m[1]) }
        }
        if ($u.Res) { Sync-ScreenPage }   # Screen page (src\app\Pages.ps1)
        if ($u.Gq) {    # Fortnite page
            $u.Gq.SetSelectedSilently([int]$p.gq); Set-SliderRow $u.G3d $p.g3d; Set-SliderRow $u.Gfps $p.gfps
            $u.Gvs.Checked = [bool]$p.gvs
            if ($u.GQuick) { $u.GQuick.SetSelectedSilently((Get-QuickMatch)) }
            if ($u.Mblur) { $u.Mblur.SetSelectedSilently([Math]::Max(0, [Array]::IndexOf(@('keep', 'on', 'off'), [string]$p.mblur))) }
            if (Test-Path Function:\Sync-GfxDetails) { Sync-GfxDetails }
        }
        if ($u.Studio -and (Test-Path Function:\Sync-CrossStudio)) { Sync-CrossStudio }
        if ($u.PresetName) { $u.PresetName.Text = $p.name }
    } finally { $script:Loading = $false }
    if ((Test-Feature 'crosshair') -and (Test-Path Function:\Sync-CrossStyle)) { Sync-CrossStyle }
    if ($script:UI.OverType -and (Test-Path Function:\Sync-OverlaysUi)) { Sync-OverlaysUi }
    elseif (Test-Path Function:\Update-OverlayWindows) { Update-OverlayWindows }
    Sync-PresetChoice
    Update-Ui
}

function Update-Ui {
    $u = $script:UI; if (-not $u.StateTitle) { return }
    $active = [bool]$script:Store.state.active
    $u.Dot.Active = $active
    if ($script:HeroWasActive -ne $active) {   # the mode changed: the time it turned on, then the Home sequence (src\app\Pages.ps1)
        $script:ActiveSince = if ($active -and $null -ne $script:HeroWasActive) { Get-Date } elseif ($active) { $script:ActiveSince } else { $null }
        $script:HeroWasActive = $active
        if (Test-Path Function:\Invoke-HeroSequence) { Invoke-HeroSequence $active }
        # just activated with Fortnite in exclusive fullscreen: said at once, with the exact fix (also under the Home button)
        $ex = if ($active) { Get-ExclusiveNotice $script:Cur } else { '' }
        if ($ex -and (Get-Command Show-Toast -ErrorAction SilentlyContinue)) { Show-Toast $ex }
    }
    $u.StateTitle.Text = if ($active) { Tx 'Active' } else { Tx 'Normal' -C state }   # glossary: the mode is Active / Normal (On / Off is a module's word)
    $u.StateSub.Text = Get-HomeStateLine $active
    $u.MainBtn.Text = if ($active) { Tx 'Back to normal' } else { Tx 'Activate' }
    if ($script:TkUi) { Step-Tick 'ui:blocker' }
    $block = if ($active -or $script:Busy) { '' } else { Get-ActivateBlocker }
    $u.MainBtn.Enabled = -not $block
    if (-not $block -and -not $active -and $script:Cur.mGfx -and $script:FnWas) { $block2 = Tx 'Fortnite is open: its graphics change when you restart the game (you will be asked).' } else { $block2 = $block }
    if (-not $block2 -and -not $active -and (Test-Path Function:\Get-WModeNote)) {
        # Windowed kept on purpose with a stretched screen: one warning line (src\app\Pages.ps1, src\core\FortniteGfx.ps1)
        if ((Get-WModeNote $script:Cur)[1] -eq 'Bad' -and (Get-WModeWarning $script:Cur -Applied)) { $block2 = Get-WModeWarning $script:Cur -Applied }
    }
    if (-not $block2 -and $active -and (Test-Path Function:\Get-StretchGuardNote)) { $block2 = Get-StretchGuardNote }   # the game keeps switching the screen back: the guard stopped (ScreenMode.ps1)
    if (-not $block2 -and $active -and $script:FnWas -and (Test-Path Function:\Get-PendingStretchText)) { $block2 = Get-PendingStretchText }   # Fortnite still has the old size
    if (-not $block2 -and (Test-Path Function:\Get-SafetySummary)) { $block2 = Get-SafetySummary }
    $u.Reason.Text = $block2
    if ($script:TkUi) { Step-Tick 'ui:wmode' }
    if (Test-Path Function:\Update-WModeNotes) { Update-WModeNotes }
    if ($script:TkUi) { Step-Tick 'ui:buttons' }
    $u.MainBtn.Primary = $true; $u.MainBtn.Dark = $active
    $u.MainBtn.Invalidate()
    $run = [bool]$script:FnWas   # refreshed by the 2 s tick (no process scan on every slider move)
    $gn = 'Fortnite'
    if (Test-Path Function:\Get-ActiveGame) { $ag = Get-ActiveGame; if ($ag -and $ag.Custom) { $gn = $ag.Name; $run = [bool]$script:ActiveGameRunning } }   # src\core\Games.ps1
    $noGame = -not $script:FortnitePart -and -not ($ag -and @($script:Store.settings.games) -contains $ag.Id)   # without the plugin, no Fortnite line unless the player picked that game
    if ($u.NavGame) { $u.NavGame.Text = if ($noGame) { '' } elseif ($run) { Tx '{0} is running' $gn } else { Tx '{0} is closed' $gn } }
    if ($u.NavDot) { $u.NavDot.Visible = -not $noGame }
    if ($u.NavDot -and $u.NavDot.Active -ne $run) { $u.NavDot.Active = $run }   # the footer dot sits beside "Fortnite closed / running": green = the game is live
    if ($u.Tray) {   # tray tooltip (63 characters at most)
        $tip = if ($active) { Tx 'FastConfig {0} Active ({1})' ([char]0x00B7) (Get-ShellPresetLabel $script:Cur.name) } else { Tx 'FastConfig {0} Normal' ([char]0x00B7) }
        $u.Tray.Text = $tip.Substring(0, [Math]::Min(63, $tip.Length))
    }
    if ($script:TkUi) { Step-Tick 'ui:home-layout' }
    if ($script:Nav -and $script:Nav.Contains('Game')) { $gm = Get-ModuleByNav 'Game'; $nt = Get-NavTitle 'Game' $gm; if ($script:Nav['Game'].Text -ne $nt) { $script:Nav['Game'].Text = $nt } }   # i18n-ok
    Sync-GamePageTitle
    if ($u.HomeParts -and (Test-Path Function:\Sync-HomeIfChanged)) { Sync-HomeIfChanged }   # Home rows: laid out again only when the signature changes (src\app\Pages.ps1)
    if ($script:TkUi) { Step-Tick 'ui:quit-check' }
    if ($script:ClosedToTray) { [void](Test-QuitAfterTray) }
}
# Get-HomeStateLine (the line under the Home status) lives with Home: src\app\Pages.ps1 (WP2).
# ---------- Presets ----------
# Shown name of a preset: the shipped names are translated (the stored name never changes); the player's names stay.
function Get-ShellPresetLabel([string]$Name) {
    if (@('Performance', 'Balanced') -ccontains $Name) { return (Tx $Name) }   # i18n: keys
    return $Name
}
function Refresh-PresetList {
    $u = $script:UI
    $names = @(Get-Presets | ForEach-Object { [string]$_.name })
    if ($u.PresetList) {   # Fortnite page
        $u.PresetList.Items.Clear(); foreach ($n in $names) { [void]$u.PresetList.Items.Add($n) }
        $u.PresetList.Invalidate()
    }
    if ($u.HomePresets) {  # Home: one card per preset, with what it does in plain words (src\ui\HomeViews.cs)
        $u.HomePresets.SetItems([string[]]$names, [string[]]@(Get-Presets | ForEach-Object { Get-PresetPlain $(if ([string]$_.name -eq [string]$script:Cur.name) { $script:Cur } else { $_ }) }))
    }
    Sync-PresetChoice
}
# Marks the current preset in the Home buttons / list and the Fortnite page list (no event).
function Sync-PresetChoice {
    $u = $script:UI
    $names = @(Get-Presets | ForEach-Object { [string]$_.name })
    $i = [Array]::IndexOf($names, [string]$script:Cur.name)
    $was = $script:Loading; $script:Loading = $true
    try {
        if ($u.HomePresets) { $u.HomePresets.SetSelectedSilently($i); if ($i -ge 0 -and (Test-Path Function:\Get-PresetPlain)) { $u.HomePresets.SetDetails($i, (Get-PresetPlain $script:Cur)) }; $u.HomePresets.Invalidate() }
        if ($u.HomePreset) { if ($i -ge 0) { $u.HomePreset.SelectedIndex = $i } else { $u.HomePreset.Text = '' } }
        if ($u.PresetList) { $u.PresetList.SelectedIndex = $i }
    } finally { $script:Loading = $was }
}

function Open-Preset([string]$Name, [switch]$Quiet) {
    $p = @(Get-Presets) | Where-Object { $_.name -eq $Name } | Select-Object -First 1
    if (-not $p) { return }
    Flush-StoreSave   # edits still waiting to be saved belong to the preset we are leaving
    $before = Get-SystemState -WithProfile
    $old = $script:Cur
    $script:Cur = ConvertTo-Profile $p
    if ($old) {
        # Crosshair and input overlays are "On screen" modules, not part of what a preset changes: a click on a preset never
        # moves them (each preset keeps a stale copy of them, the one in use travels along).
        foreach ($f in 'mCross', 'cross', 'mOver', 'over') { if ($old.PSObject.Properties[$f]) { $script:Cur.$f = $old.$f } }
    }
    # the player's own Stretch / Colours / Graphics switches stay as they are: a preset click flips nothing by itself, it only
    # switches on a part the previous preset could not change (and switches off one the new preset cannot change)
    if ($old -and (Test-ProfilePartsOn $old)) { [void](Set-CurPartsKeeping $old) } else { [void](Set-CurPartsFromPreset) }
    Sync-UiFromProfile; Save-Working
    if (Test-Path Function:\Use-PresetModules) { Use-PresetModules $Name }   # the Home list saved with this preset (src\app\Pages.ps1)
    Sync-AlwaysOn
    # Tryhard mode on: the new preset is fully re-applied (screen, colours, in-game settings); it shows its own toast
    $applied = [bool](Invoke-UiSwitchPreset -Quiet:$Quiet)
    [void](Add-HistoryChange 'preset' "Preset `"$Name`" loaded" $before)   # i18n-ok (stored history text)
    if (-not $applied) { Show-Toast (Tx 'Preset "{0}" loaded' (Get-ShellPresetLabel $Name)) }
}

function Save-CurrentAsPreset([string]$Name) {
    $n = $Name.Trim(); if (-not $n) { Show-Toast (Tx 'Give the preset a name') 2; return }
    $p = ConvertTo-Profile $script:Cur; $p.name = $n
    Save-Preset $p
    $script:Cur.name = $n; Save-Working
    Refresh-PresetList; if ($script:UI.PresetName) { $script:UI.PresetName.Text = $n }
    Show-Toast (Tx 'Preset "{0}" saved' $n) 1
}

# ---------- Construction (the pages themselves are built in Pages.ps1 and src\app\*Page.ps1) ----------
function Sync-ModuleSwitches {
    # the Home switches and the (full build) page switches stay identical
    $script:Loading = $true
    try {
        $u = $script:UI; $p = $script:Cur
        foreach ($m in @(@('ModStretch', 'mStretch'), @('ModColors', 'mColors'), @('ScrOn', 'mScreen'), @('GfxOn', 'mGfx'), @('ModCross', 'mCross'), @('CrossOn', 'mCross'))) {
            if ($u[$m[0]]) { $u[$m[0]].Checked = [bool]$p.($m[1]) }
        }
    } finally { $script:Loading = $false }
}

# ---------- Couleur de l'appli (srcpp\Theme.ps1) et demarrage avec Windows ----------
. (Get-PreParsedScript (Join-Path $PSScriptRoot 'Theme.ps1'))
function Invoke-RedrawAll($Ctl) { $Ctl.Invalidate(); foreach ($k in $Ctl.Controls) { Invoke-RedrawAll $k } }

$script:RunKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
function Test-StartupEntry { [bool](Get-ItemProperty -Path $script:RunKey -Name 'TryhardSwitch' -ErrorAction SilentlyContinue) }
function Set-StartupEntry([bool]$On) {
    try {
        if ($On) {
            $cmd = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "{0}" -Minimized' -f (Join-Path $script:Root 'TryhardSwitch.ps1')   # i18n-ok
            if ($env:FASTCONFIG_EXE -and (Test-Path -LiteralPath $env:FASTCONFIG_EXE)) { $cmd = '"{0}" -Minimized' -f $env:FASTCONFIG_EXE }   # started by FastConfig.exe (src\host\Host.cs)   # i18n-ok
            Set-ItemProperty -Path $script:RunKey -Name 'TryhardSwitch' -Value $cmd
        } else { Remove-ItemProperty -Path $script:RunKey -Name 'TryhardSwitch' -ErrorAction SilentlyContinue }
    } catch { Show-Toast (Tx 'Could not change the Windows startup entry: {0}' $_.Exception.Message) 2 }
}
function Apply-HotkeySetting {
    if (-not (Update-HotkeyRegistration)) { Show-Toast (Tx 'That hotkey could not be registered (already used?)') 2 }
    Update-Ui
}

function Build-MainWindow {
    # -Shots / tests ($script:Headless): off-screen, no taskbar button, never activated, no tray icon
    $f = if ($script:Headless) { New-Object HeadlessForm } else { New-Object SizableForm }   # src\ui\WindowChrome.cs: resizable, maximisable, F11, snap
    $f.FormBorderStyle = 'None'; $f.ClientSize = New-Object Drawing.Size 1040, 700
    # every page is laid out for 1040 x 700, which is also the smallest window; a smaller screen (laptop at 125 / 150 %,
    # stretched 1024x768 desktop) gets a window as small as its work area whose page area scrolls (Fit-WindowToScreen). Bigger
    # windows keep the page column centred (Set-ContentHost). UpdateMinimum sets the real minimum once the screen is known.
    $f.MinimumSize = New-Object Drawing.Size 640, 420
    if (-not $script:Headless) {   # the place of the last session, fitted to the screens that exist now (windowPlace in settings)
        $pl = Get-WindowPlaceStart; $f.StartPosition = 'Manual'; $f.Bounds = $pl.Rect   # i18n-ok
        if ($pl.Max) { $f.WindowState = 'Maximized' }
    }
    $f.BackColor = [Th]::Bg; $f.Font = [Th]::F(9.5, [Drawing.FontStyle]::Regular); $f.Text = $script:App.Name
    $f.Icon = New-AppIcon
    $script:Form = $f

    $tb = New-Object TitleBar; $tb.Dock = 'Top'; $f.Controls.Add($tb)
    $tb.Add_MinimizeClicked({ $script:Form.WindowState = 'Minimized' })
    $tb.Add_MaximizeClicked({ $script:Form.ToggleMaximise() })   # maximise / restore (also a double-click on the bar); F11 = full screen
    $tb.Add_CloseClicked({ $script:Form.Close() })
    $f.Add_Settled({ Save-WindowPlace; try { $script:Form.UpdateMinimum() } catch { } })   # 600 ms after the last move / resize: remembered, minimum follows the screen
    $f.Add_Resize({ if ($script:Side) { Sync-NavForHeight; Sync-WindowScroll } })

    # A permanent labelled sidebar (196 px, docs\REVIEW-v1-beauty.md F): icon + name, never moves, no flyout. The page area
    # beside it is 844 px (the pages' 760 px column with 42 px margins), the same column as before.
    # Icon rail (docs\looks\v2.html): 62 px of icons, opening to 200 px OVER the page while the pointer is on it (SideRail).
    # A 62 px spacer keeps the page area beside it; the rail itself floats above (not docked), so opening it moves nothing.
    $spacer = New-Object Windows.Forms.Panel; $spacer.Dock = 'Left'; $spacer.Width = $script:SideW; $spacer.BackColor = [Th]::Side; $spacer.Name = 'SideSpacer'   # src\ui\ThemeLive.cs
    $side = New-Object Windows.Forms.Panel; $side.BackColor = [Th]::Side; $side.Width = $script:SideW; $side.Name = 'SideBar'   # its own colour area (src/ui/ThemeLive.cs)
    $rim = New-Object Windows.Forms.Panel; $rim.Dock = 'Right'; $rim.Width = 1; $rim.BackColor = [Th]::Line; $side.Controls.Add($rim)
    # the page area: the pages keep their 844 px column, centred in it; Home uses the whole width (Set-ContentHost)
    $outer = New-Object Windows.Forms.Panel; $outer.Dock = 'Fill'; $outer.BackColor = [Th]::Bg
    $content = New-Object Windows.Forms.Panel; $content.BackColor = [Th]::Bg; $content.SetBounds(0, 0, 844, 656); $outer.Controls.Add($content)
    $f.Controls.Add($outer); $f.Controls.Add($spacer); $f.Controls.Add($side)
    $tb.BringToFront(); $spacer.BringToFront(); $outer.BringToFront()   # Dock order: title bar, spacer, then the page area
    $side.SetBounds(0, $tb.Height, $script:SideW, [Math]::Max(200, $f.ClientSize.Height - $tb.Height)); $side.Anchor = 'Top, Bottom, Left'; $side.BringToFront()   # i18n-ok
    # a window wider than the page column: two hairlines mark the column (no more "small card in a big black window"); see Set-ContentHost
    $script:ColRules = @(1..2 | ForEach-Object { $rl = New-Object Windows.Forms.Panel; $rl.Width = 1; $rl.BackColor = [Th]::Line; $rl.Visible = $false; $rl.Name = 'ColRule'; $outer.Controls.Add($rl); $rl })
    $script:Content = $content; $script:Side = $side; $script:ContentOuter = $outer
    $outer.Add_Resize({ Set-ContentHost })
    # resize / maximise / restore: the plain panels repaint whole (they left white, never painted strips in the sidebar)
    foreach ($p in @($side, $spacer, $outer, $content)) { Set-SteadyRepaint $p }
    $f.Add_SizeChanged({ try { Set-ContentHost; $script:Form.Invalidate($true) } catch { } })
    $side.Add_SizeChanged({ $script:Side.Invalidate($true) })
    if ('DarkScroll' -as [type]) { [DarkScroll]::Apply($content) }   # small screens: the page area scrolls with dark bars
    $script:SideRail = New-Object SideRail($side, $script:SideW, 200)
    $script:SideRail.add_Moved({ Sync-SideRail })

    # Sidebar: NavItem (icon, label; grey selection), see Update-NavLayout. Pages are built the first time they are opened.
    $script:Nav = [ordered]@{}
    $u = $script:UI
    $u.NavDot = New-Object StatusDot; $u.NavDot.SetBounds(20, 618, 22, 22); $u.NavDot.Anchor = 'Bottom, Left'; $side.Controls.Add($u.NavDot)   # i18n-ok
    $u.NavGame = Add-Text $side '' 46 620 150 20 9 'Muted'; $u.NavGame.Anchor = 'Bottom, Left'   # i18n-ok
    $u.NavGame.BackColor = [Th]::Side
    $u.NavDot.BackColor = [Th]::Side
    Update-NavLayout

    $u.Toast = New-Object Toast; $f.Controls.Add($u.Toast)
    [Areas]::Hook($f)   # background gradients on the plain panels, pages built later included
    Show-Page 'Home'
    if (-not $script:Headless) {
        $f.Add_Shown({ try { $script:Form.UpdateMinimum() } catch { }; Fit-WindowToScreen; try { Save-WindowPlace } catch { } })
        # display change (Activate stretches the desktop, a monitor is unplugged): the window is fitted again
        # (asked twice: the work area, hence the final spot, can settle a moment after the mode)
        $script:DisplayFitHandler = [EventHandler]{ try { if ($script:Form -and -not $script:Form.IsDisposed) { [void]$script:Form.BeginInvoke([Action]{ Fit-WindowToScreen; if (-not $script:FitAgain) { $script:FitAgain = New-Object Windows.Forms.Timer; $script:FitAgain.Interval = 900; $script:FitAgain.Add_Tick({ $this.Stop(); Fit-WindowToScreen }) }; $script:FitAgain.Stop(); $script:FitAgain.Start() }) } } catch { } }
        [Microsoft.Win32.SystemEvents]::add_DisplaySettingsChanged($script:DisplayFitHandler)
        $f.Add_FormClosed({ try { [Microsoft.Win32.SystemEvents]::remove_DisplaySettingsChanged($script:DisplayFitHandler) } catch { } })
    }

    # Tray icon. Its menu uses the app's dark renderer (DarkMenuRenderer, set for every ToolStrip): Open, Activate / Back to
    # normal (the label follows the state when the menu opens), Quit. Window hidden = in game: no progress card.
    $tray = New-Object Windows.Forms.NotifyIcon; $tray.Icon = $f.Icon; $tray.Text = $script:App.Name
    $menu = New-Object Windows.Forms.ContextMenuStrip
    [void]$menu.Items.Add((Tx 'Open'), $null, { Show-MainWindow })
    $u.TrayMain = $menu.Items.Add((Tx 'Activate'), $null, { Invoke-TrayMain })
    [void]$menu.Items.Add((Tx 'Quit'), $null, { Invoke-UiQuit })
    $menu.Add_Opening({ Sync-TrayMenu })
    $tray.ContextMenuStrip = $menu; $tray.Add_DoubleClick({ Show-MainWindow }); $tray.Visible = -not $script:Headless
    $u.Tray = $tray; $u.TrayMenu = $menu
    Sync-TrayMenu

    $f.Add_FormClosing({
        param($s, $e)
        try { Save-WindowPlace } catch { }   # the place of the last move / resize, even when it was under 600 ms ago
        if ($script:Quitting) { return }
        # only the user closing the window may go to the tray: refusing anything else blocks shutdown / sign-out
        if ($e.CloseReason -ne [Windows.Forms.CloseReason]::UserClosing) { $e.Cancel = $false; Invoke-ForcedClose $e.CloseReason; return }
        $e.Cancel = $true
        $script:Form.BeginInvoke([Action]{ Request-Close }) | Out-Null
    })
    $u.PadTimer = New-Object Windows.Forms.Timer; $u.PadTimer.Interval = 16; $u.PadTimer.Add_Tick({ Update-PadFollow })
    # The app tick is cut in 5 phases run 400 ms apart by $u.Slice (Invoke-TickSliced, src\app\Actions.ps1): each phase once per 2 s.
    # $u.Tick (2 s) keeps the light handlers below and the ones the pages add.
    $u.Slice = New-Object Windows.Forms.Timer; $u.Slice.Interval = 400; $u.Slice.Add_Tick({ Invoke-TickSliced })
    $u.Tick = New-Object Windows.Forms.Timer; $u.Tick.Interval = 2000
    # master switches in step with changes made elsewhere (overlay / decor tiles, quick menu, hotkeys); window shown only
    $u.Tick.Add_Tick({ if ($script:Form.Visible -and $script:Form.WindowState -ne 'Minimized' -and ($script:CurrentPage -eq 'Modules' -or $script:UI.ModPill)) { Sync-ModuleActiveSoon; if ($script:CurrentPage -eq 'Home' -and (Test-Path Function:\Sync-HomeIfChanged)) { try { Sync-HomeIfChanged } catch { } } } })
    # Built ahead while the window is idle (Step-PagePrebuild): only the cheap Library; a built page stays in memory until quit.
    $u.Prebuild = New-Object Windows.Forms.Timer; $u.Prebuild.Interval = 1500; $u.Prebuild.Add_Tick({ Step-PagePrebuild })
    if (-not $script:Headless) { $u.Prebuild.Start() }
    $u.Tick.Add_Tick({ Invoke-TimerWatchdog })   # a stopped timer of an active module starts again
    if ((Test-Feature 'streamer') -and (Test-Path Function:\Update-CaptureGuard)) { Update-CaptureGuard }   # streamer mode
}

# Sidebar (docs\REORG-PLAN.md 2.1): Home, the game page ("Fortnite", pinned), the menu's tools, the menu's modules, then the
# Library (page key 'Modules') and Settings at the bottom (src\core\Modules.ps1 Get-ModuleNavKeys). Items are NavItem
# (src\ui\ModuleViews.cs): icon + label; they slide to a new order and fade in when added. Each group (Tools, Modules)
# starts with a 28 px band: a sentence-case caption when the rail is open, a 1 px divider when it shows icons only, so
# nothing moves while it opens. A page that is open but not in the menu gets a temporary item (60 %) at the end of its
# group while it is open. Right-click on an item: Remove from menu, Customise menu...
function Sync-SideRail {
    if (-not $script:Side) { return }
    $w = $script:Side.Width; $open = $w -ge 150
    foreach ($b in @($script:Nav.Values)) { $b.Width = $w - 1 }
    if ($script:NavHeads) { foreach ($h in @($script:NavHeads.Values)) { if ($h.Tag -eq 'on') { $h.Visible = $open; $h.Width = [Math]::Max(10, $w - 30) } } }
    if ($script:NavRules) { foreach ($r in @($script:NavRules.Values)) { if ($r.Tag -eq 'on') { $r.Visible = -not $open } } }
    $u = $script:UI
    if ($u.NavDot) { $u.NavDot.Left = $(if ($open) { 20 } else { [int](($script:SideW - 22) / 2) }) }
    if ($u.NavGame) { $u.NavGame.Visible = $open; $u.NavGame.Width = [Math]::Max(10, $w - 50) }
}
# Sidebar label of a module: the game page carries the active game's name ("Fortnite").
function Get-NavTitle([string]$Nav, $M) {
    if ($M -and $M.Id -eq 'game' -and (Test-Path Function:\Get-ActiveGame)) { $g = Get-ActiveGame; if ($g -and $g.Name) { return [string]$g.Name } }
    if ($M) { return (Tx ([string]$M.Title) -C nav) }
    return $Nav
}
# The game page's title is the game's name, like its sidebar item (the page itself is built in src\app\GamesPage.ps1).
function Sync-GamePageTitle {
    if (-not $script:Pages -or -not $script:Pages.Contains('Game')) { return }
    $t = @($script:Pages['Game'].Controls.Find('PageTitle', $false)) | Select-Object -First 1
    if (-not $t) { return }
    $m = if (Test-Path Function:\Get-ModuleByNav) { Get-ModuleByNav 'Game' } else { $null }   # i18n-ok
    $nt = Get-NavTitle 'Game' $m   # i18n-ok
    if ($nt -and $t.Text -ne $nt) { $t.Text = $nt; if ($script:CurrentPage -eq 'Game') { Sync-ModuleHeaderPill } }
}
# Temporary sidebar items are retired: the sidebar never changes shape from page to page (docs\REVIEW-v1-beauty.md A3).
# A tool or module page that is not in the menu highlights its parent instead (Get-NavParentKey).
function Get-NavTempKey { return '' }
# The sidebar item to highlight for a page with no item of its own: On screen (or Capture) for a module page, PC boost
# for its parts, Settings for the quick menu, the Library for tools.
function Get-NavParentKey([string]$Page) {
    if ($Page -eq 'QuickMenu') { return 'Settings' }   # i18n-ok
    if (-not (Test-Path Function:\Get-ModuleByNav)) { return '' }
    $k = if ($script:CurrentNav) { [string]$script:CurrentNav } else { $Page }
    $m = Get-ModuleByNav $k
    if (-not $m -or $m.Core -or $m.Kind -eq 'Game') { return '' }
    if ($m.Kind -eq 'Tool') { return 'Modules' }   # i18n-ok
    if ($script:CaptureModuleIds -contains $m.Id) { return 'CaptureList' }   # i18n-ok
    return 'OnScreen'   # i18n-ok
}
function New-NavItem([string]$Key) {
    $m = if (Test-Path Function:\Get-ModuleByNav) { Get-ModuleByNav $Key } else { $null }
    $b = New-Object NavItem; $b.Tag = $Key; $b.Visible = $false
    $b.Text = Get-NavTitle $Key $m
    $b.Icon = if ($m) { [string]$m.Icon } else { '' }
    $b.Add_Click({ Open-NavKey ([string]$this.Tag) })
    $b.SetBounds(0, 20, $script:Side.Width - 1, 44); $b.AccessibleName = $b.Text
    $script:Side.Controls.Add($b); $script:Nav[$Key] = $b
    return $b
}
function Update-NavLayout {
    if (-not $script:Side) { return }
    $want = @(Get-NavPages)
    $hasMods = [bool](Test-Path Function:\Get-ModuleByNav)
    $temp = Get-NavTempKey
    $script:NavTemp = $temp
    $show = @($want); if ($temp) { $show += $temp }
    foreach ($n in $show) { if (-not $script:Nav.Contains($n)) { [void](New-NavItem $n) } }
    foreach ($n in $show) {
        $m = if ($hasMods) { Get-ModuleByNav $n } else { $null }; $b = $script:Nav[$n]
        $t = Get-NavTitle $n $m; if ($b.Text -ne $t) { $b.Text = $t }
        $ic = if ($m) { [string]$m.Icon } else { '' }; if ($b.Icon -ne $ic) { $b.Icon = $ic; $b.Invalidate() }
        $tp = ($n -eq $temp); if ($b.Temp -ne $tp) { $b.Temp = $tp; $b.Invalidate() }
    }
    $bottom = @('Modules', 'Settings')   # i18n-ok
    $top = @($show | Where-Object { $bottom -notcontains $_ })
    $h = $script:Side.Height; if ($h -lt 400) { $h = 656 }
    $y0 = $h - 50 - 48 * @($want | Where-Object { $bottom -contains $_ }).Count   # above the game status line
    # Home and the game page first (no band), then Tools, then Modules. The temporary item sits at the end of its group.
    $secs = [ordered]@{ '' = @(); 'Tools' = @(); 'Modules' = @() }
    foreach ($n in $top) { $sec = if ($hasMods) { [string](Get-NavSection $n) } else { '' }; $secs[$sec] = @($secs[$sec]) + $n }   # i18n-ok
    if ($temp) { foreach ($sn in @($secs.Keys)) { if (@($secs[$sn]) -contains $temp) { $secs[$sn] = @(@($secs[$sn] | Where-Object { $_ -ne $temp }) + $temp) } } }
    $nHead = @('Tools', 'Modules' | Where-Object { @($secs[$_]).Count }).Count   # i18n-ok
    $step = if (16 + 48 * $top.Count + 28 * $nHead -gt $y0) { 44 } else { 48 }   # many items: a bit tighter
    $y = 16
    foreach ($n in $script:Nav.Keys) { if ($show -notcontains $n) { $script:Nav[$n].Visible = $false } }
    if (-not $script:NavHeads) { $script:NavHeads = @{} }
    if (-not $script:NavRules) { $script:NavRules = @{} }
    $open = $script:Side.Width -ge 150
    foreach ($hn in 'Tools', 'Modules') {   # i18n-ok
        if (-not $script:NavHeads[$hn]) {
            $hl = Add-Text $script:Side (Tx $hn) 22 0 170 18 9.5 'Muted'; $hl.Font = [Th]::Semi(9.5); $hl.BackColor = [Th]::Side
            $script:NavHeads[$hn] = $hl
            $rl = New-Object Windows.Forms.Panel; $rl.BackColor = [Th]::Line; $rl.SetBounds(24, 0, 24, 1); $script:Side.Controls.Add($rl)
            $script:NavRules[$hn] = $rl
        }
        foreach ($c in @($script:NavHeads[$hn], $script:NavRules[$hn])) { $c.Visible = $false; $c.Tag = 'off' }
    }
    foreach ($sn in $secs.Keys) {
        if (-not @($secs[$sn]).Count) { continue }
        if ($sn) {
            $y += 4
            $hl = $script:NavHeads[$sn]; $hl.Top = $y + 4; $hl.Tag = 'on'; $hl.Visible = $open; $hl.BringToFront()
            $rl = $script:NavRules[$sn]; $rl.Top = $y + 11; $rl.Tag = 'on'; $rl.Visible = -not $open; $rl.BringToFront()
            $y += 24
        }
        foreach ($n in @($secs[$sn])) {
            $b = $script:Nav[$n]; $new = -not $b.Visible
            if ($new) { $b.Top = $y; $b.Visible = $true; $b.SlideTo($y); if ($script:NavReady) { $b.Appear() } } else { $b.SlideTo($y) }
            $y += $step
        }
    }
    $y = $y0
    foreach ($n in $bottom) { if ($script:Nav.Contains($n) -and $want -contains $n) { $b = $script:Nav[$n]; $b.Visible = $true; $b.SlideTo($y); $y += 48 } }   # i18n-ok
    if ($script:Nav.Contains('Modules') -and $hasMods) {   # i18n-ok
        # something new in the Library: a dot on its icon (NavItem draws any badge as a dot)
        $nn = @(Get-ModuleNewIds).Count
        $script:Nav['Modules'].Badge = if ($nn) { 'New' } else { $null }; $script:Nav['Modules'].Invalidate()   # i18n-ok
    }
    Sync-SideRail
    $script:NavReady = $true   # items added from now on fade in (not the first layout)
    if ($script:CurrentPage -and (Test-Path Function:\Test-PageAllowed) -and -not (Test-PageAllowed $script:CurrentPage)) { Show-Page 'Home' }
    elseif ($script:CurrentPage) { Update-NavSelection }
}

# A sidebar item: its module's page (a module whose Nav key differs from its Page opens that page under its own key).
function Open-NavKey([string]$Key) {
    $m = if (Test-Path Function:\Get-ModuleByNav) { Get-ModuleByNav $Key } else { $null }
    if ($m) { Open-Module $m.Id } else { Show-Page $Key }
}
# Any module that can be opened opens (in the menu or not); opening it puts it in use, nothing starts by itself
# (Invoke-ModuleWake, src\app\ModulesPage.ps1). Not in the menu = a temporary sidebar item while the page is open.
function Open-Module([string]$Id) {
    $m = Get-Module $Id; if (-not $m -or -not $m.Page) { return }
    if ((Test-Path Function:\Test-ModuleAvailable) -and -not (Test-ModuleAvailable $Id)) { return }
    if (Test-Path Function:\Invoke-ModuleWake) { Invoke-ModuleWake $Id }
    if ($m.Nav -ne $m.Page -and -not $script:AllPages.Contains($m.Nav)) {
        Show-Page $m.Page
        $script:CurrentNav = $m.Nav
        if ((Get-NavTempKey) -ne [string]$script:NavTemp) { Update-NavLayout } else { Update-NavSelection }
        Sync-ModuleHeaderPill
        return
    }
    Show-Page $m.Page
}
# Highlighted item: the page's own item (in the menu); else its parent (Library for a tool / module, Home for Presets).
function Update-NavSelection {
    $par = Get-NavParentKey ([string]$script:CurrentPage)
    $sel = if ($script:CurrentNav -and $script:Nav.Contains($script:CurrentNav) -and $script:Nav[$script:CurrentNav].Visible) { $script:CurrentNav }
           elseif ($script:Nav.Contains($script:CurrentPage) -and $script:Nav[$script:CurrentPage].Visible) { $script:CurrentPage }
           elseif ($par -and $script:Nav.Contains($par) -and $script:Nav[$par].Visible) { $par }
           else { '' }
    foreach ($k in $script:Nav.Keys) { $script:Nav[$k].Selected = ($k -eq $sel); $script:Nav[$k].Invalidate() }
}

# Page header, right of the title at y 27. A module drawn on screen: 'With Activate / Always / No' (0.9.4, the same three
# choices as its row on the On screen page). Any other module with a master switch (capture, sound, recap): 'On' / 'Off'.
# Tools, the game page, Screen and colours and core pages get none. The Overlays page shows On-screen keys, or Stats when
# it was opened from there. One control of each kind per page panel, created once the page has been built.
function Get-PageModule([string]$Page, [string]$Nav = '') {
    if (-not (Test-Path Function:\Get-ModuleCatalog)) { return $null }
    if ($Nav) { $m = Get-ModuleByNav $Nav; if ($m -and -not $m.Core -and $m.Page -eq $Page) { return $m } }
    $m = Get-ModuleByNav $Page
    if ($m -and -not $m.Core -and $m.Page -eq $Page) { return $m }
    return $null
}
$script:ModeValues = @('activate', 'always', 'off')
function New-ModeSwitch([string]$Id) {
    $seg = New-Object Segmented; $seg.Tag = $Id; $seg.Size = New-Object Drawing.Size 300, 32; $seg.Font = [Th]::H(9)
    foreach ($t in (Tx 'With Activate'), (Tx 'Always'), (Tx 'No' -C mode)) { [void]$seg.Items.Add($t) }
    $seg.AccessibleName = Tx 'When it shows'
    $seg.Add_SelectedChanged({ if (-not $script:Loading -and $this.SelectedIndex -ge 0) { Set-ModuleMode ([string]$this.Tag) ([string]$script:ModeValues[$this.SelectedIndex]); Sync-ModeSwitch $this; Sync-ModuleHeaderPill } })
    Sync-ModeSwitch $seg
    return $seg
}
function Sync-ModeSwitch($Seg) {
    if (-not $Seg -or -not $Seg.Tag) { return }
    $Seg.SetSelectedSilently([Array]::IndexOf([string[]]$script:ModeValues, (Get-ModuleMode ([string]$Seg.Tag))))
}
function Sync-ModuleHeaderPill {
    $u = $script:UI; if (-not $script:Pages -or -not $script:CurrentPage -or -not $script:Pages.Contains($script:CurrentPage)) { return }
    if (-not $u.ModPills) { $u.ModPills = @{} }
    if (-not $u.PageModes) { $u.PageModes = @{} }
    $pg = $script:Pages[$script:CurrentPage]
    if ($pg.Tag -is [hashtable] -and $pg.Tag.Cap -and (Test-Path Function:\Sync-CapturePage)) { Sync-CapturePage $pg.Tag.Cap }
    if ($script:CurrentPage -eq 'Crosshair') { Sync-ModeSwitch $u.CrossMode }   # its own header strip
    $m = Get-PageModule $script:CurrentPage ([string]$script:CurrentNav)
    if ($m -and -not $m.Master) { $m = $null }
    $pill = $u.ModPills[$script:CurrentPage]
    $seg = $u.PageModes[$script:CurrentPage]
    # a page with its own header strip and no PageTitle label (the Crosshair studio) gets none here
    $t = if ($m) { @($pg.Controls.Find('PageTitle', $false)) | Select-Object -First 1 } else { $null }
    if (-not $m -or -not $t -or -not ('ActiveSwitch' -as [type])) { if ($pill) { $pill.Visible = $false }; if ($seg) { $seg.Visible = $false }; $u.ModPill = $null; return }
    if ($script:ScreenModuleIds -contains $m.Id) {
        if ($pill) { $pill.Visible = $false }; $u.ModPill = $null
        if (-not $seg) { $seg = New-ModeSwitch $m.Id; $pg.Controls.Add($seg); $u.PageModes[$script:CurrentPage] = $seg }
        $seg.Tag = $m.Id; Sync-ModeSwitch $seg
        $seg.Location = New-Object Drawing.Point ($t.Right + 16), 27
        $seg.Visible = $true; $seg.BringToFront()
        return
    }
    if ($seg) { $seg.Visible = $false }
    if (-not $pill) {
        $pill = New-Object ActiveSwitch
        $pill.Add_Click({ if ($this.Visible -and $this.Tag) { [void](Invoke-ModuleActiveSwitch ([string]$this.Tag)) } })
        $pg.Controls.Add($pill)
        $u.ModPills[$script:CurrentPage] = $pill
    }
    # a pill that is new or shows another module takes its state at once: no Off -> On slide on a page just opened
    $fresh = $pill.Tag -ne $m.Id
    if ($fresh) { $pill.Tag = $m.Id; $pill.Neutral = '' }
    $pill.SetBounds($t.Right + 16, 27, 96, 32)
    $pill.On = Get-ModuleActive $m.Id
    if ($fresh) { $pill.Snap() }
    $pill.Visible = $true; $pill.BringToFront()
    $u.ModPill = $pill
}

# Every other page is built when first opened: building them all ahead held about 60 MB (private bytes) for pages that may
# never be opened. Only the Library (about 2 MB) is made while idle.
function Step-PagePrebuild {
    $f = $script:Form; $u = $script:UI
    if (-not $f -or -not $f.Visible -or $f.WindowState -eq 'Minimized' -or $script:Busy -or $script:Quitting) { return }
    if ([Windows.Forms.Control]::MouseButtons -ne 'None' -or (Test-FirstRunShown)) { return }
    # never while a game runs or Active mode is on (the window may sit behind the game: a build is CPU taken from it), and
    # only once the player has left mouse and keyboard alone for a moment (a build holds the window thread)
    if ($script:FnWas -or $script:ActiveGameRunning -or $script:Store.state.active) { return }
    if (('UiWatch' -as [type]) -and [UiWatch]::InputIdleMs() -lt 1500) { return }
    $next = $null
    foreach ($n in @('Modules')) {   # i18n-ok
        if ($script:AllPages.Contains($n) -and -not $script:Pages.Contains($n) -and (Test-PageAllowed $n)) { $next = $n; break }
    }
    if (-not $next) { $u.Prebuild.Stop(); return }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    if ($script:TkWatch) { [UiWatch]::Where = "prebuild:$next" }   # a stall during the build names it in app.log
    try { [void](Get-Page $next) } finally { if ($script:TkWatch) { [UiWatch]::Where = '' } }
    Write-Log INFO "Page $next built while idle in $($sw.ElapsedMilliseconds) ms"
}
# The page panel, built on first use (only Home is built at startup).
function Get-Page([string]$Name) {
    if (Test-Path Function:\Resolve-PageAlias) { $Name = (Resolve-PageAlias $Name).Page }
    if (-not $script:Pages.Contains($Name)) {
        $pg = New-Page $script:Content
        $script:Pages[$Name] = $pg
        $fn = $script:AllPages[$Name]
        if ($fn -and (Test-Path ('Function:\' + $fn))) {
            $pg.SuspendLayout()
            # a page other than Home is being built: Home is about to be hidden, so the Update-Ui of the sync below leaves its
            # rows alone (Sync-HomeIfChanged marks it dirty, it is laid out when it is shown again): 0.1 s per first open
            $was = $script:PageBuilding; if ($Name -ne 'Home') { $script:PageBuilding = $Name }
            try {
                try { & $fn $pg } catch { Write-Log ERROR "Page $Name : $($_.Exception.ToString())"; $mo = if (Test-Path Function:\Get-ModuleByNav) { Get-ModuleByNav $Name } else { $null }; Show-Toast (Tx 'Could not open {0} (see the log)' $(if ($mo) { Tx $mo.Title } else { $Name })) 2 }
                finally { $pg.ResumeLayout() }
                if ($Name -ne 'Home') { Refresh-PresetList; Sync-UiFromProfile }
            } finally { $script:PageBuilding = $was }
        }
    }
    return $script:Pages[$Name]
}
# What still needs FastConfig to be running once the window is closed (short phrases, '' when nothing does).
# Hotkeys, auto-activate, Tryhard mode and every module that draws on screen die with the app, so the window then hides to
# the tray instead of quitting. The quick menu key alone does not count (it is on by default and only matters in game).
function Get-BackgroundWork {
    $w = New-Object Collections.Generic.List[string]
    $s = $script:Store.settings
    if ($script:Store.state.active) { $w.Add('Active mode') }   # i18n-ok
    # auto-activate: the app-wide switch the tick reads (Test-AutoDetectGame, src\app\Actions.ps1), or a picked game's own
    # Automatic options (Get-GameAutoOptions, src\core\Games.ps1)
    $auto = (Test-Path Function:\Test-AutoDetectGame) -and (Test-AutoDetectGame)
    if (-not $auto -and (Test-Path Function:\Get-GameAutoOptions) -and (Test-Path Function:\Get-SelectedGameIds)) {
        foreach ($gid in @(Get-SelectedGameIds)) { $ao = Get-GameAutoOptions $gid; if ($ao.Activate -or $ao.Revert) { $auto = $true; break } }
    }
    if ($auto) { $w.Add('auto-activate') }   # i18n-ok
    $hk = $false
    try {
        if ($s.hotkeyEnabled) { $hk = $true }
        elseif (Test-Path Function:\Get-HotkeyBinding) { foreach ($k in $script:ModuleHotkeyKeys) { if ((Test-HotkeyInProduct $k) -and (Get-HotkeyBinding $k)) { $hk = $true; break } } }
    } catch { }
    if ($hk) { $w.Add('your hotkeys') }   # i18n-ok
    if ((Test-Path Function:\Get-RecapConfig) -and (Get-RecapConfig).on) { $w.Add('session recap') }   # i18n-ok
    if (Test-Path Function:\Get-ModuleActive) {
        foreach ($id in 'crosshair', 'overlays', 'stats', 'decor') { try { if ((Test-ModuleEnabled $id) -and (Get-ModuleActive $id)) { $w.Add('overlays on screen'); break } } catch { } }   # i18n-ok
    }
    return $w.ToArray()   # callers wrap in @(): an empty list must emit nothing
}
# A close that must not be refused: restore and save, no dialog. Never throws.
# Windows shutdown: nothing is torn down here (Windows closes the window itself; if another program cancels the shutdown,
# FastConfig is still whole and writes its run marker again). Task Manager and others: the full quit.
function Invoke-ForcedClose([Windows.Forms.CloseReason]$Reason) {
    try {
        Write-Log INFO "Window closing: $Reason"
        [ScreenFade]::Enabled = $false   # shutdown / sign-out: no animation, restore at once
        $clean = Invoke-ExitRestore
        if ($Reason -eq [Windows.Forms.CloseReason]::WindowsShutDown) {
            if ($script:SessionRun -and $script:SessionRun.Play) { try { Save-Playtime } catch { } }
            if ($clean) {
                Clear-RunMarker
                if (-not $script:Headless) { try { [void]$script:Form.BeginInvoke([Action] { Set-RunMarker; Update-Ui }) } catch { } }   # runs only if we live on
            }
        } else {
            Invoke-UiQuit $true -NoClose
            if (-not $clean) { Set-RunMarker }
        }
    } catch { try { Write-Log ERROR "Forced close: $($_.Exception.ToString())" } catch { } }
}
function Request-Close {
    # closeToTray (Settings: "Closing the window keeps it in the tray"): hide instead of quit while something needs the app
    $work = @(Get-BackgroundWork)
    if ($script:Store.settings.closeToTray -and $work.Count) {
        $script:ClosedToTray = $true
        [Intro]::Close($script:Form, $false)   # a picture of the window leaves; the window itself is hidden at once
        $script:Form.Hide()
        # one notice card (the app's own, top of the screen) instead of a Windows balloon
        # auto-activate on: said here, so a stretched screen when the game starts later is no surprise
        $auto = $false; $gn = 'Fortnite'
        try { $gid = Get-ActiveGameId; $auto = [bool](Get-GameAutoOptions $gid).Activate; $gi = Get-GameInfo $gid; if ($gi -and $gi.Name) { $gn = [string]$gi.Name } } catch { }
        $body = if ($auto) { Tx 'When {0} starts, it turns on by itself (change this on Home). Right-click its icon to quit.' $gn } else { Tx 'Right-click its icon to quit.' }
        if (Test-Path Function:\Show-ModuleOsd) { Show-ModuleOsd (Tx 'FastConfig is in the tray') $false $body 'info' }
    } else { Invoke-UiQuit }
}
# Called by Update-Ui: window closed to the tray and nothing left that needs the app (Back to normal from the tray menu, a
# hotkey, the quick menu...) = quit for real, so no crosshair, overlay or notice stays with no window to turn it off.
function Test-QuitAfterTray {
    if (-not $script:ClosedToTray -or $script:Quitting -or $script:Busy -or @(Get-BackgroundWork).Count) { return $false }
    $script:ClosedToTray = $false
    if ($script:Form -and $script:Form.Visible -and -not $script:Headless) { return $false }
    if ($script:Headless) { Invoke-UiQuit $true } else { try { [void]$script:Form.BeginInvoke([Action] { Invoke-UiQuit $true }) } catch { Invoke-UiQuit $true } }
    return $true
}

# The window's place (docs\SIMPLIFY-091.md "Resizable window"). Every page is laid out for 1040 x 700, which is also the
# smallest window (a smaller screen = a window as small as its work area, the page area scrolls). A saved place is fitted to
# the screens that exist now (src\ui\WindowChrome.cs WinPlace.Fit); the first start is the design size centred.
function Get-ScreenWorkAreas {
    if (@([Windows.Forms.Screen]::AllScreens).Count -le 1) {   # one monitor: asked from Windows (.NET's cache lags a resolution change)
        $sb = [Drawing.Rectangle]::Empty; $sw = [Drawing.Rectangle]::Empty
        if ([ScreenFit]::Live([Drawing.Rectangle]::Empty, [ref]$sb, [ref]$sw)) { return @{ Works = [Drawing.Rectangle[]]@($sw); Primary = 0 } }
    }
    @{ Works = [Drawing.Rectangle[]]@([Windows.Forms.Screen]::AllScreens | ForEach-Object { $_.WorkingArea }); Primary = [Math]::Max(0, [Array]::IndexOf(@([Windows.Forms.Screen]::AllScreens | ForEach-Object { $_.Primary }), $true)) } }
# Where the window opens: @{ Rect; Max }. Params make it testable (fake screens, any saved text).
function Get-WindowPlaceStart([string]$Saved = $null, $Works = $null, [int]$Primary = 0, $Pointer = $null) {
    if ($null -eq $Saved) { $Saved = [string]$script:Store.settings.windowPlace }
    if ($null -eq $Works) { $a = Get-ScreenWorkAreas; $Works = $a.Works; $Primary = $a.Primary }
    $r = [Drawing.Rectangle]::Empty; $mx = $false
    if ([WinPlace]::TryParse($Saved, [ref]$r, [ref]$mx)) { return @{ Rect = [WinPlace]::Fit($r, [Drawing.Rectangle[]]@($Works), $Primary); Max = $mx; Saved = $true } }
    $wa = if ($Pointer) { $Works | Where-Object { $_.Contains($Pointer) } | Select-Object -First 1 } else { [Windows.Forms.Screen]::FromPoint([Windows.Forms.Control]::MousePosition).WorkingArea }
    if (-not $wa) { $wa = @($Works)[$Primary] }
    return @{ Rect = [WinPlace]::Default($wa); Max = $false; Saved = $false }
}
# Remembered at the end of a move / resize, on a state change and at close. Never from the off-screen -Shots window; a window
# that is minimised keeps what was saved.
$script:WindowPlaceSaveInTests = $false
# Where the player put the window ("home": its bounds, with the screen and work area they were on). A display change (the
# stretched resolution) moves it to the same spot of the new screen; back on the home screen size it returns exactly there.
$script:WinHome = $null; $script:WinAuto = $null
function Get-DisplayPlace($HomePlace, [Drawing.Rectangle]$ScreenNow, [Drawing.Rectangle]$WorkNow) {
    if ($HomePlace.Screen.Size -eq $ScreenNow.Size -and $HomePlace.Screen.Location -eq $ScreenNow.Location) { return $HomePlace.Bounds }
    return [WinPlace]::Remap($HomePlace.Bounds, $HomePlace.Work, $WorkNow)
}
# The place after a move / resize. $false = the window only sits where a display change put it: the player's spot is kept.
function Set-WindowHome([Drawing.Rectangle]$Bounds, [Drawing.Rectangle]$Screen, [Drawing.Rectangle]$Work, [bool]$Stretched = $false) {
    if ($script:WinAuto -and $Bounds -eq $script:WinAuto) { return $false }
    # Tryhard active on another screen size than home: whatever moved the window (Windows included), the native spot stays
    if ($Stretched -and $script:WinHome -and $script:WinHome.Screen.Size -ne $Screen.Size) { return $false }
    $script:WinAuto = $null
    $script:WinHome = @{ Bounds = $Bounds; Screen = $Screen; Work = $Work }
    return $true
}
function Save-WindowPlace {
    $f = $script:Form; if (-not $f -or $f.IsDisposed) { return }
    if ($script:Headless -and -not $script:WindowPlaceSaveInTests) { return }
    if ($f.WindowState -eq 'Minimized') { return }
    $nb = $f.NormalBounds; if ($nb.Width -lt 200 -or $nb.Height -lt 150) { return }
    if (-not $f.Maximised) {
        $on = [bool]$script:Store.state.active
        if ($on -and -not $script:WinHome -and $script:Store.settings.windowPlace) { return }   # opened while stretched: the saved native spot stays
        $sb = [Drawing.Rectangle]::Empty; $sw = [Drawing.Rectangle]::Empty
        if ([ScreenFit]::Live($nb, [ref]$sb, [ref]$sw) -and -not (Set-WindowHome $nb $sb $sw $on)) { return }
    }
    $txt = [WinPlace]::Format($nb, [bool]$f.Maximised)
    if ([string]$script:Store.settings.windowPlace -ne $txt) { $script:Store.settings.windowPlace = $txt; Save-Store }
}
function Get-FitBounds($Work, $Cur, [int]$W = 1040, [int]$H = 700) {
    $w = [Math]::Min($W, $Work.Width); $h = [Math]::Min($H, $Work.Height)
    $x = [Math]::Max($Work.Left, [Math]::Min($Cur.X, $Work.Right - $w)); $y = [Math]::Max($Work.Top, [Math]::Min($Cur.Y, $Work.Bottom - $h))
    return (New-Object Drawing.Rectangle $x, $y, $w, $h)
}
# The window fits the screens again (opened, display change, monitor unplugged): normal = its size kept (at least the minimum,
# at most the work area) and moved fully on a screen; maximised = Windows follows the new work area itself; full screen = asked again.
function Fit-WindowToScreen {
    $f = $script:Form; if (-not $f -or $f.IsDisposed -or $f.WindowState -eq 'Minimized' -or $script:Headless) { return }   # -Shots / tests: stays off-screen
    try {
        $f.UpdateMinimum()
        if ($f.FullScreen) { $f.SetFullScreen($false); $f.SetFullScreen($true); return }
        if ($f.WindowState -eq 'Maximized') { return }
        $a = Get-ScreenWorkAreas
        if ($script:WinHome) {
            $sb = [Drawing.Rectangle]::Empty; $sw = [Drawing.Rectangle]::Empty; [void][ScreenFit]::Live($script:WinHome.Bounds, [ref]$sb, [ref]$sw)
            $b = [WinPlace]::Fit((Get-DisplayPlace $script:WinHome $sb $sw), $a.Works, $a.Primary)
            $script:WinAuto = if ($b -eq $script:WinHome.Bounds) { $null } else { $b }
        } else {
            $from = $f.Bounds; $r = [Drawing.Rectangle]::Empty; $mx = $false
            # opened while stretched, now back to normal: the saved native spot
            if (-not $script:Store.state.active -and [WinPlace]::TryParse([string]$script:Store.settings.windowPlace, [ref]$r, [ref]$mx) -and -not $mx) { $from = $r }
            $b = [WinPlace]::Fit($from, $a.Works, $a.Primary)
        }
        if ($f.Bounds -ne $b) { $f.Bounds = $b }
        Set-WindowFit $b.Size
    } catch { Write-Log WARN "Fit window: $($_.Exception.Message)" }
}
# The window at a given size (null = as it is): below 1040 x 700 (a small screen) the page area and the first-run screen scroll.
function Set-WindowFit($Size = $null) {
    $f = $script:Form; if (-not $f) { return }
    if ($Size -and $f.Size -ne $Size) { $f.Size = $Size }
    $sz = $f.Size
    $small = $sz.Width -lt 1040 -or $sz.Height -lt 700; $script:WinSmall = $small
    $fr = $script:UI.FrPanel   # first run: its Next / Finish buttons scroll into reach instead of hiding under the taskbar
    if ($fr -and -not $fr.IsDisposed) { $fr.AutoScroll = $small; $fr.AutoScrollMinSize = if ($small) { New-Object Drawing.Size 1040, (700 - 44) } else { [Drawing.Size]::Empty } }
    if ($script:Content) {
        # 816: the pages' content ends at x 812, so a vertical bar alone never adds a horizontal one
        $script:Content.AutoScrollMinSize = if ($small) { New-Object Drawing.Size 816, (700 - 44) } else { [Drawing.Size]::Empty }
        $script:Content.AutoScroll = $small
    }
}
# The icon rail's bottom items (Library, Settings) follow the window's height at once while it is dragged; the whole sidebar
# is laid out again (items slide to the new spacing) a moment after the last change.
# Below the design size (a small screen) the page area scrolls; bigger it does not (checked only when it changes).
function Sync-WindowScroll {
    $sz = $script:Form.Size; $small = ($sz.Width -lt 1040 -or $sz.Height -lt 700)
    if ($script:WinSmall -ne $small) { $script:WinSmall = $small; Set-WindowFit }
}
function Sync-NavForHeight {
    $s = $script:Side; if (-not $s -or -not $script:Nav) { return }
    $h = $s.Height; if ($h -lt 300) { return }
    if ($script:NavHeightDone -eq $h) { return }
    $script:NavHeightDone = $h
    $bottom = @('Modules', 'Settings' | Where-Object { $script:Nav.Contains($_) -and $script:Nav[$_].Visible })   # i18n-ok
    $y0 = $h - 50 - 48 * $bottom.Count
    foreach ($n in $bottom) { $b = $script:Nav[$n]; $b.SlideTo($y0); $b.FinishSlide(); $y0 += 48 }
    $t = $script:UI.NavResizeT
    if (-not $t) { $t = New-Object Windows.Forms.Timer; $t.Interval = 160; $t.Add_Tick({ $this.Stop(); try { Update-NavLayout } catch { } }); $script:UI.NavResizeT = $t }
    $t.Stop(); $t.Start()
}
# -Shots: the window as a 15" laptop at 150 % (work area 1280 x 672) and a stretched 1024 x 768 desktop would get it.
function Save-FitShots([string]$Dir) {
    $script:Form.MinimumSize = New-Object Drawing.Size 640, 420   # these sizes are below the minimum of this PC's screen
    foreach ($c in @(@(1040, 672, 'Fit-1280x672-150pct'), @(1024, 728, 'Fit-1024x768-stretched'))) {
        Set-WindowFit (New-Object Drawing.Size $c[0], $c[1]); Show-Page 'Home'; Save-FormShot $Dir ([string]$c[2])
        Show-FirstRun; Save-FormShot $Dir ("$($c[2])-firstrun"); Close-FirstRun
    }
    $script:Form.UpdateMinimum(); Set-WindowFit (New-Object Drawing.Size 1040, 700)
    # a dialog as the player sees it: the window dimmed, the dialog card in the middle (never shown: drawn to a picture)
    Show-Page 'Settings'
    $d = [Dlg2]::Build((Tx 'Delete this preset?'), (Tx '"{0}" is deleted. This can''t be undone.' 'My preset'), [string[]]@((Tx 'Cancel'), (Tx 'Delete')), -1, 1, $null)
    try {
        $f = $script:Form; [Windows.Forms.Application]::DoEvents()
        $bmp = New-Object Drawing.Bitmap $f.Width, $f.Height
        $f.DrawToBitmap($bmp, (New-Object Drawing.Rectangle 0, 0, $f.Width, $f.Height))
        $s = $script:Side; $s.DrawToBitmap($bmp, (New-Object Drawing.Rectangle $s.Left, $s.Top, $s.Width, $s.Height))
        $db = New-Object Drawing.Bitmap $d.Width, $d.Height
        $d.DrawToBitmap($db, (New-Object Drawing.Rectangle 0, 0, $d.Width, $d.Height))
        foreach ($c in @($d.Controls)) { $c.DrawToBitmap($db, $c.Bounds) }   # a form never shown draws no children by itself
        $g = [Drawing.Graphics]::FromImage($bmp); [Th]::Hq($g)
        $dim = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(102, 0, 0, 0)); $g.FillRectangle($dim, 0, 0, $f.Width, $f.Height); $dim.Dispose()
        $x = [int](($f.Width - $d.Width) / 2); $y = [int](($f.Height - $d.Height) / 2)
        $rp = [Th]::Round((New-Object Drawing.RectangleF $x, $y, $d.Width, $d.Height), 12)
        $g.SetClip($rp); $g.DrawImageUnscaled($db, $x, $y); $g.ResetClip(); $rp.Dispose(); $g.Dispose(); $db.Dispose()
        $bmp.Save((Join-Path $Dir 'Dialog-confirm.png'), [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
    } finally { $d.Dispose() }
}

function Show-MainWindow { $script:ClosedToTray = $false; $script:Form.Show(); Restore-MainWindowState; $script:Form.Activate() }   # i18n-ok
# Back from minimised (taskbar, tray, a screen capture) to what it was: a maximised window comes back maximised, a normal one at its size.
function Restore-MainWindowState { $f = $script:Form; if ($f -and -not $f.IsDisposed -and $f.WindowState -eq 'Minimized') { $f.RestoreWindow() } }
# Tray menu: the middle item says what a click does now (Activate / Back to normal).
function Sync-TrayMenu {
    $it = $script:UI.TrayMain; if (-not $it) { return }
    $it.Text = if ($script:Store -and $script:Store.state.active) { Tx 'Back to normal' } else { Tx 'Activate' }
    $it.Enabled = -not $script:Busy
}
function Invoke-TrayMain {
    if (Test-ToggleTooSoon) { return }
    $quiet = -not ($script:Form -and $script:Form.Visible -and $script:Form.WindowState -ne 'Minimized')   # window hidden = in game: no progress card
    if ($script:Store.state.active) { Invoke-UiDeactivate -Quiet:$quiet } else { Invoke-UiActivate -Quiet:$quiet }
}

function Show-Page([string]$Name) {
    if (Test-Path Function:\Resolve-PageAlias) { $Name = (Resolve-PageAlias $Name -Remember).Page }   # 'Screen' -> Presets (src\app\Product.ps1)
    if (-not $script:AllPages.Contains($Name)) { return }
    # to / from the Modules page: the old page fades out over the new one (on screen only, src\ui\ModuleViews.cs)
    if (-not $script:Headless -and $script:CurrentPage -and $script:CurrentPage -ne $Name -and ('PageFade' -as [type])) { [PageFade]::Play($script:Content, $script:Form) }
    if (Test-Path Function:\Invoke-ModulePageOpened) { Invoke-ModulePageOpened $Name }   # its module comes into use
    $pg = Get-Page $Name
    if (Test-Path Function:\Close-MenuEditor) { Close-MenuEditor }   # never left open over another page
    foreach ($k in @($script:Pages.Keys)) { if ($k -ne $Name) { $script:Pages[$k].Visible = $false } }
    $pg.Visible = $true; $pg.BringToFront()
    $script:CurrentPage = $Name; $script:CurrentNav = $null
    Set-ContentHost
    if (-not $script:Headless) { $ptl = @($pg.Controls.Find('PageTitle', $false)) | Select-Object -First 1; if ($ptl -is [PageTitle]) { $ptl.Play() }; [Fx]::Cascade($pg); if ($Name -eq 'Home') { Show-HomeAdded } }   # page open: the title slides in, the Home rows follow (off with animations off)
    if ((Get-NavTempKey) -ne [string]$script:NavTemp) { Update-NavLayout } else { Update-NavSelection }   # temporary item of a page not in the menu
    if ($Name -eq 'Game') { Sync-GamePageTitle }
    Sync-ModuleHeaderPill
    if ($Name -eq 'Games' -and (Test-Path Function:\Update-GamesUi)) { Update-GamesUi }
    if ($Name -eq 'History' -and (Test-Path Function:\Update-HistoryUi)) { Update-HistoryUi }
    if ($Name -eq 'Session' -and (Test-Path Function:\Update-SessionOverlay)) { try { Update-SessionOverlay } catch { } }
    if ($Name -eq 'Recap' -and (Test-Path Function:\Sync-RecapPage)) { try { Sync-RecapPage } catch { Write-Log WARN "Recap page: $($_.Exception.Message)" } }
    if ($Name -eq 'Home' -and (Test-Path Function:\Update-LaunchAccountCombo)) { Update-LaunchAccountCombo }
    if ($Name -eq 'Optimization' -and (Test-Path Function:\Update-PerfUi)) { Update-PerfUi }
    if ($Name -eq 'Modules' -and (Test-Path Function:\Sync-ModulesPage)) {   # 'New' badges: shown on this visit, then seen
        $nw = @(Get-ModuleNewIds); if ($nw.Count) { $script:ModNewShown = @($script:ModNewShown + $nw | Select-Object -Unique); Set-ModulesSeen; Update-NavLayout }
        Sync-ModulesPage -IfChanged
    }
}

# Double buffered and repainted whole on every size change. Set on the plain Panel itself: ThemeLive paints exactly that type.
function Set-SteadyRepaint($Control) {
    $m = [Windows.Forms.Control].GetMethod('SetStyle', [Reflection.BindingFlags]'Instance,NonPublic')   # i18n-ok
    [void]$m.Invoke($Control, [object[]]@([Windows.Forms.ControlStyles]'ResizeRedraw, OptimizedDoubleBuffer, AllPaintingInWmPaint', $true))   # i18n-ok
}
# The page area: Home spans the whole width beside the rail (its Active block touches the rail); every other page keeps its
# 844 px column, centred. Smaller than that: the column fills the area and scrolls (Set-WindowFit).
function Set-ContentHost {
    $o = $script:ContentOuter; $c = $script:Content; if (-not $o -or -not $c) { return }
    $aw = $o.ClientSize.Width; $ah = $o.ClientSize.Height; if ($aw -lt 100 -or $ah -lt 100) { return }   # (PowerShell names are not case sensitive: $W and $w were one variable, so the column was never centred)
    if ($script:CurrentPage -eq 'Home') { $c.SetBounds(0, 0, $aw, $ah); Sync-ColumnRules 0 $aw $ah; return }
    $cw = [Math]::Min(844, $aw); $cx = [int](($aw - $cw) / 2)
    if ($c.Left -ne $cx -or $c.Width -ne $cw -or $c.Height -ne $ah -or $c.Top -ne 0) { $c.SetBounds($cx, 0, $cw, $ah) }
    Sync-ColumnRules $cx $cw $ah
}
# Hairlines left and right of the page column when the window is wider than the column plus margins (not on Home, which uses the whole width).
function Sync-ColumnRules([int]$ColX, [int]$ColW, [int]$ColH) {
    $rules = $script:ColRules; if (-not $rules) { return }
    $on = ($script:CurrentPage -ne 'Home') -and ($script:ContentOuter.ClientSize.Width -ge 844 + 2 * 80)
    if ($on) {
        $rules[0].SetBounds($ColX - 1, 0, 1, $ColH); $rules[1].SetBounds($ColX + $ColW, 0, 1, $ColH)
        foreach ($rule in $rules) { if ($rule.BackColor -ne [Th]::Line) { $rule.BackColor = [Th]::Line }; if (-not $rule.Visible) { $rule.Visible = $true }; $rule.SendToBack() }
    } else { foreach ($rule in $rules) { if ($rule.Visible) { $rule.Visible = $false } } }
}
