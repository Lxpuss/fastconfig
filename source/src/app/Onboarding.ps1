# The first run (docs\ONBOARDING.md, docs\looks\premier-lancement.html): theme, games, graphics card, controls, Epic folder,
# "Let's build your first preset", screen, transition, game colours (live), crosshair, quick menu key, a first Activate,
# Game safety, then one preset per chosen game. Also its replay from Settings. Dot-sourced by src\app\FirstRun.ps1; the
# painted controls are in src\ui\Onboard.cs.
# Rule: nothing is stored before Finish. What is tried on the spot (theme, screen colours, quick menu key, Activate) is put
# back when the step is left, skipped or the window is closed (Stop-FirstRunLive).

$script:Dot = " $([char]0x00B7) "
$script:FrColourLooks = [ordered]@{ natural = @(0, 100, 0); vivid = @(0, 108, 65); very = @(2, 115, 80) }   # brightness, contrast, vibrance
$script:FrColourNames = @{ natural = 'Natural'; vivid = 'Vivid'; very = 'Very vivid'; own = 'Your own colours' }   # i18n-ok
$script:FrCrossNames = @('Classic', 'Dot', 'Plus dot', 'Open top')   # i18n-ok
$script:FrCrossColours = @('#C8FF3A', '#FFFFFF', '#FF4D4D', '#38D9FF', '#FF5FD2', '#FFD23F')
$script:FrCorners = @(0, 2, 6, 8)   # settings.quickMenuPosition of: top left, top right, bottom left, bottom right
$script:FrNoCrossGames = @('thefinals', 'tarkov')   # crosshair off there: our recommendation (docs\GAMES-RULES.md)
# The question of "turn Game safety off?" ($true = turn it off). Tests replace it.
$script:FrConfirm = {
    ([Dlg2]::Choice($script:Form, (Tx 'Are you sure?'), (Tx "Without Game safety, risky items stay on while your games run. That can matter in games with strict rules. You can turn it back on any time in Settings."), [string[]]@((Tx 'Keep it on'), (Tx 'Turn it off')), 0, -1) -eq 1)
}

# ---------- State ----------
function Initialize-FirstRunState {
    $s = $script:Store.settings; $replay = [bool]$script:FrReplay
    $x = @{
        Theme = $null; ThemeIndex = -1; Own = $null
        GpuName = $null; Vendor = ''; VendorPicked = $false
        Keyboard = $true; Pad = $false; Epic = ''; Render = 'es31'; Plugin = $true
        Screen = 'native'; Fade = [bool]$s.screenFade; FadeSpeed = [string]$s.screenFadeSpeed
        Look = 'natural'; Bri = 0; Con = 100; Vib = 0; ColoursSkipped = $false; Live = $false
        Cross = 0; CrossColour = $script:FrCrossColours[0]; CrossPicked = $false
        Key = [string]$s.quickMenuKey; Corner = 2; KeyTouched = $false; KeyArmed = $null
        TryOn = $false; Tried = $false; TryCross = $null
        Safety = $(if ($replay) { [bool]$s.gameSafety } else { $true })
        Name = ''; Startup = $false; StartupWas = $false
    }
    if ($replay -and (Get-Command Get-RendererChoice -ErrorAction SilentlyContinue)) { $x.Render = [string](Get-RendererChoice) }
    # the last step shows what is set now (a replay with "Start with Windows" on said No)
    if (Get-Command Get-StartupMode -ErrorAction SilentlyContinue) { $x.StartupWas = ((Get-StartupMode (Get-StartupSettings)) -ne 'off'); $x.Startup = $x.StartupWas }
    if (-not $x.Key) { $x.Key = 'F8' }
    $at = [Array]::IndexOf([int[]]$script:FrCorners, [int]$s.quickMenuPosition); if ($at -ge 0) { $x.Corner = $at }
    if ($replay) {
        $x.Keyboard = [string]$s.setupInput -ne 'controller'; $x.Pad = @('controller', 'both') -contains [string]$s.setupInput
        if ([string]$s.setupScreen -eq 'stretched') { $x.Screen = 'stretched' }
        if ([string]$s.gpuVendor) { $x.Vendor = [string]$s.gpuVendor; $x.VendorPicked = $true }
    }
    $script:Fr = $x
}
# The short first run (0.9.4): games, Fortnite's rendering mode, screen, colours, crosshair and keys, a try (Finish).
# The app colours, the graphics card, the Epic folder and Game safety keep their defaults (Settings has them).
function Get-FirstRunSteps {
    if ($script:FrEdit) { return @('games') }
    $l = @('games')
    if ($script:FrSel -and $script:FrSel.Contains('fortnite')) {
        # Fortnite picked: its rendering mode, or the offer to install its plugin first
        if (Test-FortnitePart) { $l += 'render' } elseif (Get-PluginEntry 'fortnite') { $l += 'plugin' }
    }
    return $l + @('screen', 'colours', 'cross', 'try')
}
function Get-FirstRunQuestionCount { return @(Get-FirstRunSteps | Where-Object { $_ -ne 'inter' }).Count }
function Get-FirstRunInputKind { $x = $script:Fr; if ($x.Keyboard -and $x.Pad) { return 'both' }; if ($x.Pad) { return 'controller' }; if ($x.Keyboard) { return 'keyboard' }; return '' }
function Get-FirstRunGameName([string]$Id) {
    if ($script:FrPending -and $script:FrPending.Contains($Id)) { return [string]$script:FrPending[$Id].Name }
    $g = Get-GameInfo $Id; if ($g) { return [string]$g.Name }
    return $Id
}
# The stretched resolution this screen really offers ('' = nothing to stretch).
function Get-FirstRunStretch {
    if ($null -eq $script:Fr.StretchRes) {
        $res = ''
        try {
            $f = Get-ScreenFacts
            if (-not ($f.W -gt 0 -and $f.H -gt 0 -and ($f.W / [double]$f.H) -le 1.4)) { $res = [string](Get-BestStretchResolution (Get-StretchCandidates)) }
        } catch { }
        $script:Fr.StretchRes = $res
    }
    return $script:Fr.StretchRes
}
function Format-FirstRunRes([string]$Res) { return ($Res -replace 'x', " $([char]0x00D7) ") }
function Test-FirstRunVibrance { return ($script:Fr.Vendor -eq 'nvidia') }

# ---------- Frame ----------
function Add-FirstRunFrame($Panel) {
    $u = $script:UI
    $band = New-Object OnbBand; $band.SetBounds(0, 0, 310, $Panel.Height)
    $band.Anchor = 'Top, Bottom, Left'   # i18n-ok
    $band.StepWord = Tx 'STEP'
    $band.Link = $(if ($script:FrEdit) { '' } elseif ($script:FrReplay) { Tx 'Close setup' } else { Tx 'Skip setup' })
    $band.Add_LinkClicked({ Invoke-FirstRunSkip })
    $Panel.Controls.Add($band); $u.FrBand = $band
    $u.FrBack = Add-Btn $Panel (Tx 'Back') 350 592 110 40
    $u.FrBack.Add_Click({ Invoke-FirstRunBack })
    $u.FrSkip = Add-Btn $Panel (Tx 'Skip this step') 468 592 150 40 -Flat
    $u.FrSkip.Add_Click({ Invoke-FirstRunSkipStep })
    $u.FrGo = Add-PrimaryBtn $Panel (Tx 'Next') 800 590 200 44
    $u.FrGo.Font = [Th]::H(11)
    $u.FrGo.Add_Click({ Invoke-FirstRunNext })
}
# Old step contents are removed at once but disposed one step later (a step may be left from one of its own controls).
function Clear-FirstRunQuestion {
    $u = $script:UI
    foreach ($c in @($script:FrTrash)) { if ($c -and -not $c.IsDisposed) { $c.Dispose() } }
    $script:FrTrash = @()
    foreach ($k in 'FrQ', 'FrInter') {
        $q = $u.$k
        if ($q) { $u.$k = $null; if ($q.Parent) { $q.Parent.Controls.Remove($q) }; $script:FrTrash += $q }
    }
    $u.FrPalettes = $null; $u.FrEditor = $null; $u.FrTiles = [ordered]@{}; $u.FrFort = $null; $u.FrSearch = $null; $u.FrSearchHint = $null; $u.FrMatchChips = @(); $u.FrNone = $null; $u.FrList = $null; $u.FrChoice = @{}; $u.FrPreview = $null; $u.FrActivate = $null; $u.FrKeyCap = $null; $u.FrInput = $null; $u.FrInputHint = $null; $u.FrCard = $null; $u.FrName = $null; $u.FrSliders = @{}
}
function Add-FirstRunTileControl($Parent, [string]$Title, [string]$Sub, [int]$X, [int]$Y, [int]$W, [int]$H, [string]$Tag) {
    $t = New-Object OnbTile; $t.Title = $Title; $t.AccessibleName = $Title; $t.AccessibleDescription = $Sub; $t.Sub = $Sub; $t.Tag = $Tag
    $t.SetBounds($X, $Y, $W, $H); $Parent.Controls.Add($t)
    return $t
}
function Add-FirstRunLine($Parent, [string]$Text, [int]$Y, [int]$H = 22, [string]$Tone = 'Muted', [double]$Size = 10) { return (Add-Text $Parent $Text 40 $Y 650 $H $Size $Tone) }

function Set-FirstRunStep([string]$Step) {
    $u = $script:UI; if (-not (Test-FirstRunShown)) { return }
    $steps = @(Get-FirstRunSteps)
    if ($steps -notcontains $Step) { return }
    if ($script:FrStep -ne $Step) { Exit-FirstRunStep }
    $pn = $u.FrPanel
    $snap = $null
    if ($u.FrQ -and $script:FrStep -ne $Step -and $Step -ne 'inter') { try { $snap = [OnbWipe]::Snap($u.FrQ) } catch { } }
    $script:FrStep = $Step
    Clear-FirstRunQuestion
    $inter = ($Step -eq 'inter')
    foreach ($c in @($u.FrBand, $u.FrBack, $u.FrSkip, $u.FrGo)) { if ($c) { $c.Visible = -not $inter } }
    if ($inter) { Add-FirstRunInter; return }
    $numbered = @($steps | Where-Object { $_ -ne 'inter' }); $no = [Array]::IndexOf([string[]]$numbered, $Step)
    $q = New-Object Windows.Forms.Panel; $q.BackColor = [Th]::Bg; $q.SetBounds(310, 0, $pn.Width - 310, 576); $pn.Controls.Add($q); $u.FrQ = $q
    $q.SendToBack()
    if (-not $script:FrEdit) {
        $pg = New-Object OnbProgress; $pg.SetBounds(40, 26, 650, 7); $q.Controls.Add($pg); $pg.Set($no, $numbered.Count); $u.FrProgress = $pg
    }
    $u.FrGo.Enabled = $true
    $last = ($Step -eq $steps[$steps.Count - 1] -or $Step -eq 'final')
    $u.FrGo.Text = $(if ($script:FrEdit) { Tx 'Save' } elseif ($last) { Tx 'Finish' } else { Tx 'Next' })
    $u.FrBack.Text = $(if ($script:FrEdit) { Tx 'Cancel' } else { Tx 'Back' })
    $u.FrBack.Visible = ($script:FrEdit -or $no -gt 0)
    $u.FrSkip.Text = $(if ($Step -eq 'epic') { Tx 'Skip' } else { Tx 'Skip this step' })
    $u.FrSkip.Visible = (-not $script:FrEdit -and -not $last)
    $info = Get-FirstRunStepInfo $Step
    $u.FrBand.Total = [string]$numbered.Count
    $u.FrBand.Set($(if ($script:FrEdit) { '' } else { [string]($no + 1) }), $info[0], $info[1])
    switch ($Step) {
        'theme' { Add-FirstRunColours $q }
        'render' { Add-FirstRunRender $q }
        'plugin' { Add-FirstRunPlugin $q }
        'games' { Add-FirstRunGames $q }
        'gpu' { Add-FirstRunGpu $q }
        'input' { Add-FirstRunInput $q }
        'epic' { Add-FirstRunEpic $q }
        'screen' { Add-FirstRunScreen $q }
        'transition' { Add-FirstRunTransition $q }
        'colours' { Add-FirstRunGameColours $q }
        'cross' { Add-FirstRunCross $q }
        'key' { Add-FirstRunKey $q }
        'try' { Add-FirstRunTry $q }
        'safety' { Add-FirstRunSafety $q }
        'final' { Add-FirstRunFinal $q }
    }
    $u.FrGo.Invalidate()
    if ($snap) { [OnbWipe]::Run($pn, $q.Bounds, $snap) }
}
function Get-FirstRunStepInfo([string]$Step) {
    switch ($Step) {
        'theme' { return @((Tx 'App colours'), (Tx 'The colours of FastConfig itself. Game colours come later.')) }
        'games' { if ($script:FrEdit) { return @((Tx 'My games'), (Tx 'Search a known game, or add any game with its .exe.')) }; return @((Tx 'Your games'), $(if (Test-FortnitePart) { Tx 'Fortnite is on. Add any other game with its .exe, or none.' } else { Tx 'Pick the games you play, add one with its .exe, or none.' })) }
        'plugin' { return @((Tx 'Fortnite plugin'), (Tx 'Fortnite''s own features are a separate part of FastConfig.')) }
        'render' { return @((Tx 'Rendering mode'), (Tx 'How Fortnite draws the game. You can change it any time on Home.')) }
        'gpu' { return @((Tx 'Your graphics card'), (Tx 'Some settings are not the same from one card to another.')) }
        'input' { return @((Tx 'How you play'), (Tx 'Pick one or both. Your on-screen keys will match what you hold.')) }
        'epic' { return @((Tx 'Epic Games Launcher'), (Tx 'Optional. Asked only because you picked Fortnite.')) }
        'screen' { return @((Tx 'Your screen'), (Tx 'Native stays sharp. Stretched makes everything look wider.')) }
        'transition' { return @((Tx 'Changing resolution'), (Tx 'The screen goes black for a moment. Pick how that looks.')) }
        'colours' { return @((Tx 'Your colours'), (Tx 'Your real screen changes while you choose. It comes back when you leave this step.')) }
        'cross' { return @((Tx 'Crosshair and keys'), (Tx 'You can build your own later, layer by layer.')) }
        'key' { return @((Tx 'Your quick menu'), (Tx 'Change things without leaving your game.')) }
        'try' { return @((Tx 'Try it'), (Tx 'Press it before a match. Press it again to go back.')) }
        'safety' { return @((Tx 'Game safety'), (Tx 'Recommended. Lowers the risk in games with strict rules.')) }
        'final' { return @((Tx 'Preset saved'), (Tx 'Your first preset is ready.')) }
    }
}

# ---------- Navigation ----------
function Move-FirstRunStep([int]$By) {
    $steps = @(Get-FirstRunSteps)
    $i = [Array]::IndexOf([string[]]$steps, [string]$script:FrStep)
    if ($i -lt 0) { return }
    $j = [Math]::Max(0, [Math]::Min($steps.Count - 1, $i + $By))
    if ($j -ne $i) { Set-FirstRunStep $steps[$j] }
}
function Invoke-FirstRunNext {
    if (-not (Test-FirstRunShown)) { return }
    if ($script:FrEdit) { Invoke-FirstRunDone; return }
    switch ([string]$script:FrStep) {
        'language' { [void](Complete-FirstRunLanguage) }
        'net' { Complete-FirstRunNet }
        'games' { Move-FirstRunStep 1 }   # no game picked is fine: the first run goes on without one
        'final' { Invoke-FirstRunDone }
        default { $steps = @(Get-FirstRunSteps); if ($script:FrStep -eq $steps[$steps.Count - 1]) { Invoke-FirstRunDone } else { Move-FirstRunStep 1 } }
    }
}
function Invoke-FirstRunBack {
    if (-not (Test-FirstRunShown)) { return }
    if ($script:FrEdit) { Close-FirstRun; return }
    Move-FirstRunStep -1
}
# "Skip this step": what the step would have changed stays as it was.
function Invoke-FirstRunSkipStep {
    if (-not (Test-FirstRunShown) -or $script:FrEdit) { return }
    $x = $script:Fr; $s = $script:Store.settings
    switch ([string]$script:FrStep) {
        'safety' { $x.Safety = $(if ($script:FrReplay) { [bool]$s.gameSafety } else { $true }) }
        'theme' { $x.Theme = $null; $x.ThemeIndex = -1; $x.Own = $null; Restore-AppTheme -Animate }
        'games' {
            $script:FrSel.Clear(); $script:FrPending.Clear()
            foreach ($i in @(if ($script:FrReplay) { Get-SelectedGameIds } else { 'fortnite' })) { $script:FrSel.Add($i) }
        }
        'gpu' { $x.VendorPicked = $false }
        'input' { $x.Keyboard = $true; $x.Pad = $false }
        'render' { $x.Render = $null }
        'plugin' { $x.Plugin = $false }
        'epic' { $x.Epic = '' }
        'screen' { $x.Screen = 'native' }
        'transition' { $x.Fade = [bool]$s.screenFade; $x.FadeSpeed = [string]$s.screenFadeSpeed }
        'colours' { $x.Look = 'natural'; $x.Bri = 0; $x.Con = 100; $x.Vib = 0 }
        'cross' { $x.Cross = -1; $x.CrossPicked = $true; $x.Keyboard = $true; $x.Pad = $false }
        'key' { $x.KeyTouched = $false; $x.Key = $(if ([string]$s.quickMenuKey) { [string]$s.quickMenuKey } else { 'F8' }) }
    }
    Move-FirstRunStep 1
}
# Everything tried on the spot is put back (leaving a step, skipping, closing the window).
function Stop-FirstRunLive {
    if (-not $script:Fr) { return }
    try { Stop-FirstRunTry } catch { Write-Log WARN "First run, back to normal: $($_.Exception.Message)" }
    try { Restore-FirstRunScreenColours } catch { Write-Log WARN "First run, colours back: $($_.Exception.Message)" }
    try { Restore-FirstRunKey } catch { Write-Log WARN "First run, quick menu key: $($_.Exception.Message)" }
}
function Exit-FirstRunStep { Stop-FirstRunLive }

# ---------- Theme (docs\THEME-API.md) ----------
function Get-FirstRunPalettes { return @(Get-ThemePalettes | Where-Object { $_.BuiltIn }) }
function Add-FirstRunColours($q) {
    $u = $script:UI; $x = $script:Fr
    $all = @(Get-FirstRunPalettes)
    if (-not $x.Own) { $x.Own = Get-CurrentTheme }   # "your own" starts from the colours on screen
    $u.FrPalettes = @()
    for ($i = 0; $i -le $all.Count; $i++) {
        $own = ($i -eq $all.Count)
        $tile = New-Object PaletteTile; $tile.SetBounds(40 + $i * 220, 52, 210, 128)
        $tile.Text = if ($own) { Tx 'Create your own theme' } else { $all[$i].Name }
        $tile.AccessibleName = $tile.Text; $tile.Tag = $i
        Set-ThemeTile $tile $(if ($own) { $x.Own } else { $all[$i] })
        $tile.Add_Click({ Select-FirstRunPalette ([int]$this.Tag) })
        $q.Controls.Add($tile); $u.FrPalettes += $tile
    }
    # the editor is open from the start: any change in it makes the theme "your own"
    [void](Add-FirstRunLine $q (Tx 'Create your own theme: pick an accent colour and a background colour.') 202 22 'Text')
    $u.FrEditor = Add-ThemeEditor $q 40 232 650 'first'   # src\app\Theme.ps1
    [void](Add-FirstRunLine $q (Tx 'You can change this any time in Settings.') 440)
    Update-FirstRunColours
}
function Update-FirstRunColours {
    $u = $script:UI; $x = $script:Fr; if (-not $u.FrPalettes) { return }
    $all = @(Get-FirstRunPalettes); $ownAt = $all.Count
    $sel = $x.ThemeIndex
    if ($sel -lt 0) { $sel = $ownAt; $now = Get-CurrentTheme; for ($i = 0; $i -lt $all.Count; $i++) { if (Test-SameTheme $all[$i] $now) { $sel = $i } } }
    for ($i = 0; $i -lt $u.FrPalettes.Count; $i++) { $u.FrPalettes[$i].Selected = ($i -eq $sel) }
    Set-ThemeTile $u.FrPalettes[$ownAt] $x.Own
    Sync-ThemeEditor $u.FrEditor
}
# Shown at once on the whole window; stored on Finish only.
function Select-FirstRunPalette([int]$Index) {
    $x = $script:Fr; $all = @(Get-FirstRunPalettes)
    $x.ThemeIndex = [Math]::Max(0, [Math]::Min($all.Count, $Index))
    $x.Theme = if ($x.ThemeIndex -ge $all.Count) { $x.Own } else { $all[$x.ThemeIndex] }
    Use-ThemePalette $x.Theme -Animate
    Update-FirstRunColours
}
# The editor changed something (the look on screen is it).
function Set-FirstRunOwnTheme {
    $x = $script:Fr
    $x.Own = Get-CurrentTheme; $x.Theme = $x.Own; $x.ThemeIndex = @(Get-FirstRunPalettes).Count
    Update-FirstRunColours
}

# ---------- Games ----------
# ONE picker for every place that adds games (docs\SIMPLIFY-091.md): a Fortnite toggle, "Add a game (.exe)", the other picked
# games as removable chips. In Settings > My games / Game page (edit mode) a small search finds the other known games
# (src\core\Games.ps1): Enter adds the first match, Backspace in an empty box removes the last chip. The logic is in
# src\app\FirstRun.ps1 (Update-FirstRunTiles, Select-FirstRunTile, Get-GamePickerMatches).
# Fortnite picked and its plugin not there: install it, or not now.
function Add-FirstRunPlugin($q) {
    $u = $script:UI; $e = Get-PluginEntry 'fortnite'
    [void](Add-FirstRunLine $q (Get-PluginText $e) 76 66 'Text')
    $u.FrChoice = @{}; $y = 156
    foreach ($o in @(@('yes', (Tx 'Install it (recommended)'), (Tx 'Downloaded after this setup, then FastConfig restarts.')),
                     @('no', (Tx 'Not now'), (Tx 'You can install it later in the Library.')))) {
        $t = Add-FirstRunTileControl $q ([string]$o[1]) ([string]$o[2]) 40 $y 650 68 ([string]$o[0])
        $t.Add_Click({ $script:Fr.Plugin = ([string]$this.Tag -eq 'yes'); Update-FirstRunPlugin })
        $u.FrChoice[[string]$o[0]] = $t; $y += 80
    }
    $net = if ((Get-NetChoice) -eq 'off') { Tx 'Internet is off for FastConfig: install it from a file in the Library.' } else { Tx 'It comes from FastConfig''s plugin page on GitHub and is checked before it is installed.' }
    [void](Add-FirstRunLine $q $net 328 44)
    Update-FirstRunPlugin
}
function Update-FirstRunPlugin { $u = $script:UI; foreach ($k in @($u.FrChoice.Keys)) { $u.FrChoice[$k].Selected = (($k -eq 'yes') -eq [bool]$script:Fr.Plugin) } }
function Add-FirstRunGames($q) {
    $u = $script:UI
    $edit = [bool]$script:FrEdit
    $u.FrFort = New-Object OnbChip; $u.FrFort.Tag = 'fortnite'; $u.FrFort.Title = Get-FirstRunGameName 'fortnite'; $u.FrFort.Toggle = $true
    $u.FrFort.Sub = $(if (Test-SafetyConfirmed 'fortnite') { Tx 'Checked' } else { Tx 'Not checked' })
    $u.FrFort.AccessibleName = $u.FrFort.Title
    $u.FrFort.Add_Click({ Select-FirstRunTile 'fortnite' })
    $u.FrFort.SetBounds(40, 44, [Math]::Max(150, $u.FrFort.FitWidth() + 10), 40); $q.Controls.Add($u.FrFort)
    $u.FrAddExe = Add-Btn $q (Tx 'Add a game (.exe)') 480 44 210 40 -Primary
    $u.FrAddExe.Add_Click({ Select-FirstRunTile 'add' })
    $y = 100
    if ($edit) {
        $u.FrSearch = New-Object TInput; $u.FrSearch.SetBounds(40, 98, 400, 36); $u.FrSearch.Placeholder = Tx 'Search a game'
        $u.FrSearch.AccessibleName = Tx 'Search a game'; $q.Controls.Add($u.FrSearch)
        $u.FrSearchHint = Add-Text $q '' 450 98 240 36 9 'Muted'; $u.FrSearchHint.TextAlign = 'MiddleLeft'
        $u.FrSearch.Add_TextChanged({ Update-GamePickerMatches })
        $u.FrSearch.Box.Add_KeyDown({
            param($s, $e)
            $in = $script:UI.FrSearch
            if ($e.KeyCode -eq 'Return') {
                $m = @(Get-GamePickerMatches ([string]$in.Text) 1)
                if ($m.Count) { Select-FirstRunTile ([string]$m[0].Id); Reset-GamePickerSearch }
                $e.Handled = $true; $e.SuppressKeyPress = $true
            } elseif ($e.KeyCode -eq 'Back' -and -not [string]$in.Text) {
                if ($script:FrSel.Count) { Select-FirstRunTile ([string]$script:FrSel[$script:FrSel.Count - 1]) }
                $e.Handled = $true; $e.SuppressKeyPress = $true
            } elseif ($e.KeyCode -eq 'Escape' -and [string]$in.Text) { Reset-GamePickerSearch; $e.Handled = $true; $e.SuppressKeyPress = $true }
        })
        $y = 262   # under up to three rows of matches
    }
    [void](Add-Text $q (Tx 'Other games') 40 $y 400 20 9 'Muted')
    $u.FrNone = Add-Text $q (Tx 'None yet. You can go on without one.') 40 ($y + 26) 650 26 9.5 'Muted'
    $u.FrPickTop = $y + 24
    # the games' rules, one row per picked game
    $u.FrList = New-Object OnbList; $u.FrList.SetBounds(40, 368, 650, 112); $q.Controls.Add($u.FrList)
    # the honest notice (only games marked Checked are watched) and its "Why?" link: src\app\GameSafety.ps1
    [void](Add-Text $q (Tx 'Use at your own risk: some games'' anti-cheat can refuse overlays or a stretched screen. Only games marked Checked are watched while they run.') 40 484 566 40 9 'Text')
    $u.FrWhy = Add-Btn $q (Tx 'Why?') 616 488 74 30 -Flat
    $u.FrWhy.Add_Click({ Open-SafetyWhy })
    $note = Tx 'FastConfig is not affiliated with these games or their publishers.'
    [void](Add-FirstRunLine $q $note 550 20 'Muted' 9)
    Update-FirstRunTiles
}
function Update-FirstRunWarnings {
    $u = $script:UI; if (-not $u.FrList) { return }
    $ids = @($script:FrSel)
    $rows = @($ids | ForEach-Object { $s = Get-GameSafety $_; [pscustomobject]@{ Id = $_; Name = (Get-FirstRunGameName $_); Text = ((Get-SafetyStatusText $_) + ' ' + (Tx $s.Warning)); Order = $(if ($s.Restricted) { 0 } else { 1 }) } })
    $rows = @($rows | Sort-Object Order)
    $head = if ($ids.Count -eq 1) { Tx 'Before you play{0}1 game' $script:Dot } elseif ($ids.Count) { Tx 'Before you play{0}{1} games' $script:Dot $ids.Count } else { Tx 'Before you play' }
    $u.FrList.SetItems($head, (Tx 'No game picked: what a game''s rules say shows up here.'),
        [string[]]@($rows | ForEach-Object { $_.Name }), [string[]]@($rows | ForEach-Object { $_.Text }))
}

# ---------- Graphics card ----------
$script:FrVendorNames = [ordered]@{ nvidia = @('NVIDIA', '#76B900'); amd = @('AMD', '#ED1C24'); intel = @('Intel', '#2F8FE0') }   # i18n-ok
function Add-FirstRunGpu($q) {
    $u = $script:UI; $x = $script:Fr
    if ($null -eq $x.GpuName) { $x.GpuName = Get-GpuName }
    $seen = Get-GpuVendorOf $x.GpuName
    if (-not $x.VendorPicked) { $x.Vendor = $seen }
    [void](Add-FirstRunLine $q $(if ($x.GpuName) { Tx 'Detected' } else { Tx 'Not detected: pick your card' }) 70)
    $u.FrGpuName = Add-Text $q $(if ($x.GpuName) { $x.GpuName } else { Tx 'Unknown card' }) 38 94 652 40 19 'Text' -Bold; $u.FrGpuName.AutoEllipsis = $true
    $i = 0
    foreach ($k in $script:FrVendorNames.Keys) {
        $t = Add-FirstRunTileControl $q $script:FrVendorNames[$k][0] '' (40 + $i * 220) 160 210 52 $k
        $t.Tint = [Drawing.ColorTranslator]::FromHtml($script:FrVendorNames[$k][1]); $t.Centre = $true
        $t.Add_Click({ Select-FirstRunVendor ([string]$this.Tag) })
        $u.FrChoice[$k] = $t; $i++
    }
    $u.FrGpuInfo = Add-FirstRunLine $q '' 236 70 'Text'
    Update-FirstRunGpu
}
function Get-FirstRunVendorText([string]$Vendor) {
    switch ($Vendor) {
        'nvidia' { return (Tx 'Digital vibrance available. Custom resolutions are made in the NVIDIA Control Panel.') }
        'amd' { return (Tx 'No digital vibrance in FastConfig for AMD. Custom resolutions and GPU scaling are in AMD Software.') }
        'intel' { return (Tx 'No digital vibrance in FastConfig for Intel. Display settings are in Intel Graphics Command Center.') }
    }
    return (Tx 'Pick the maker of your card, or skip this step.')
}
function Update-FirstRunGpu {
    $u = $script:UI; if (-not $u.FrGpuInfo) { return }
    foreach ($k in @($u.FrChoice.Keys)) { $u.FrChoice[$k].Selected = ($k -eq $script:Fr.Vendor) }
    $u.FrGpuInfo.Text = Get-FirstRunVendorText $script:Fr.Vendor
}
function Select-FirstRunVendor([string]$Vendor) { $script:Fr.Vendor = $Vendor; $script:Fr.VendorPicked = $true; Update-FirstRunGpu }

# ---------- Controls ----------
function Add-FirstRunInput($q) {
    $u = $script:UI
    $k = Add-FirstRunTileControl $q (Tx 'Keyboard + mouse') (Tx 'On-screen keys show WASD or ZQSD') 40 76 320 172 'keyboard'; $k.Art = 1
    $p = Add-FirstRunTileControl $q (Tx 'Controller') (Tx 'Xbox or PlayStation pad on screen') 370 76 320 172 'pad'; $p.Art = 2
    foreach ($t in $k, $p) { $t.Add_Click({ Switch-FirstRunInput ([string]$this.Tag) }) }
    $u.FrChoice = @{ keyboard = $k; pad = $p }
    $u.FrInputHint = Add-FirstRunLine $q '' 268
    [void](Add-FirstRunLine $q (Tx 'You can turn on the other one any time.') 294)
    Update-FirstRunInput
}
function Update-FirstRunInput {
    $u = $script:UI
    $x = $script:Fr
    if ($u.FrInput) { $u.FrInput.keyboard.Selected = $x.Keyboard; $u.FrInput.pad.Selected = $x.Pad }
    if (-not $u.FrInputHint -or $u.FrInputHint.IsDisposed) { return }
    $u.FrChoice.keyboard.Selected = $x.Keyboard; $u.FrChoice.pad.Selected = $x.Pad
    $u.FrInputHint.Text = $(if ($x.Keyboard -and $x.Pad) { Tx 'Both on: FastConfig shows the one you are using.' } elseif (-not $x.Keyboard -and -not $x.Pad) { Tx 'Pick at least one, or skip this step.' } else { '' })
    $u.FrGo.Enabled = ($x.Keyboard -or $x.Pad); $u.FrGo.Invalidate()
}
function Switch-FirstRunInput([string]$Kind) {
    if ($Kind -eq 'pad') { $script:Fr.Pad = -not $script:Fr.Pad } else { $script:Fr.Keyboard = -not $script:Fr.Keyboard }
    if (-not $script:Fr.Pad -and -not $script:Fr.Keyboard) { if ($Kind -eq 'pad') { $script:Fr.Pad = $true } else { $script:Fr.Keyboard = $true } }   # one stays picked
    Update-FirstRunInput
}

# ---------- "Let's build your first preset" ----------
function Add-FirstRunInter {
    $u = $script:UI; $pn = $u.FrPanel
    $c = New-Object OnbInter; $c.SetBounds(0, 0, $pn.Width, $pn.Height); $c.Anchor = 'Top, Bottom, Left, Right'   # i18n-ok
    $c.Title = Tx "Let's build your first preset"
    $c.Body = Tx 'Screen, colours, crosshair and quick menu, made from what you just told us. You can change all of it later.'
    $c.BackText = Tx 'Back'; $c.GoText = Tx "Let's go"
    $c.Add_Back({ Invoke-FirstRunBack }); $c.Add_Go({ Invoke-FirstRunNext })
    $pn.Controls.Add($c); $c.BringToFront(); $u.FrInter = $c
    if ($u.Toast) { $u.Toast.BringToFront() }
    $c.SlideIn(); [void]$c.Focus()
}

# ---------- Screen ----------
function Add-FirstRunScreen($q) {
    $u = $script:UI; $x = $script:Fr
    $facts = Get-ScreenFacts; $res = Get-FirstRunStretch
    if (-not $res) { $x.Screen = 'native' }
    $a = New-Object OnbPreview; $a.SetBounds(40, 60, 320, 180); $a.Figure = $true; $a.Chip = Tx 'Before: native'; $q.Controls.Add($a)
    $b = New-Object OnbPreview; $b.SetBounds(370, 60, 320, 180); $b.Figure = $true; $b.Stretched = $true; $b.Chip = Tx 'After: stretched'; $q.Controls.Add($b)
    $n = Add-FirstRunTileControl $q (Tx 'Native (default)') (Tx 'Sharp, nothing changes shape') 40 256 320 68 'native'
    $s = Add-FirstRunTileControl $q (Tx 'Stretched') $(if ($res) { Tx 'Players look wider, image a bit softer' } else { Tx 'This screen offers no 4:3 resolution' }) 370 256 320 68 'stretched'
    if (-not $res) { $s.Enabled = $false }
    foreach ($t in $n, $s) { $t.Add_Click({ Select-FirstRunScreen ([string]$this.Tag) }) }
    $u.FrChoice = @{ native = $n; stretched = $s }
    $line = $facts.Text
    if ($res) { $line = if ($line) { $line + $script:Dot + (Tx 'stretched uses {0}' (Format-FirstRunRes $res)) } else { Tx 'Stretched uses {0}' (Format-FirstRunRes $res) } }
    [void](Add-FirstRunLine $q $line 336 22 'Text')
    $notes = @{ valorant = (Tx 'Riot removed a stretched-view trick'); fortnite = (Tx 'ranked and tournaments force 16:9') }
    $may = @($script:FrSel | Where-Object { $notes.ContainsKey($_) } | ForEach-Object { '{0} ({1})' -f (Get-FirstRunGameName $_), $notes[$_] })
    if ($may.Count) { [void](Add-FirstRunLine $q (Tx 'Stretched may not apply everywhere: {0}' ($may -join ', ')) 366 60) }
    Update-FirstRunScreen
}
function Update-FirstRunScreen { $u = $script:UI; foreach ($k in @($u.FrChoice.Keys)) { $u.FrChoice[$k].Selected = ($k -eq $script:Fr.Screen) } }
function Select-FirstRunScreen([string]$Id) {
    if ($Id -eq 'stretched' -and -not (Get-FirstRunStretch)) { return }
    $script:Fr.Screen = $Id; Update-FirstRunScreen
}

# ---------- Screen transition (the same setting as Settings > Transition) ----------
function Add-FirstRunTransition($q) {
    $u = $script:UI; $x = $script:Fr
    $speeds = [string[]]@('fast', 'normal', 'slow')
    $factor = @(0.7, 1.0, 1.8)[[Math]::Max(0, [Array]::IndexOf($speeds, [string]$x.FadeSpeed))]
    $u.FrPreviews = @(); $u.FrChoice = @{}; $i = 0
    foreach ($o in @(@('instant', (Tx 'Instant')), @('smooth', (Tx 'Smooth fade')))) {
        $tile = New-Object OverTile; $tile.SetBounds(40 + $i * 330, 60, 320, 224); $q.Controls.Add($tile)
        $nm = Add-Text $tile $o[1] 18 12 280 28 12.5 'Text' -Bold
        $pv = New-Object TransitionPreview; $pv.Smooth = ($o[0] -eq 'smooth'); $pv.Speed = $factor; $pv.SetBounds(18, 48, 284, 158); $tile.Controls.Add($pv); $u.FrPreviews += $pv
        foreach ($c in @($tile, $nm, $pv)) { $c.Tag = [string]$o[0]; $c.Cursor = [Windows.Forms.Cursors]::Hand; $c.Add_Click({ Select-FirstRunFade ([string]$this.Tag) }) }
        $u.FrChoice[$o[0]] = $tile; $i++
    }
    $u.FrSpeedLabel = Add-Text $q (Tx 'Speed') 40 306 70 34 10 'Muted'; $u.FrSpeedLabel.TextAlign = 'MiddleLeft'
    $seg = New-Object Segmented; $seg.SetBounds(116, 306, 270, 34); $seg.Font = [Th]::H(9)
    foreach ($n in 'Fast', 'Normal', 'Slow') { [void]$seg.Items.Add((Tx $n)) }   # i18n: keys
    $seg.SetSelectedSilently([Math]::Max(0, [Array]::IndexOf($speeds, [string]$x.FadeSpeed))); $q.Controls.Add($seg)
    $seg.Add_SelectedChanged({ if ($this.SelectedIndex -ge 0) { $script:Fr.FadeSpeed = @('fast', 'normal', 'slow')[$this.SelectedIndex]; foreach ($p in $script:UI.FrPreviews) { $p.Speed = @(0.7, 1.0, 1.8)[$this.SelectedIndex] } } })
    $u.FrSpeed = $seg
    $u.FrTry = Add-Btn $q (Tx 'Test it') 406 306 130 34
    $u.FrTry.Add_Click({ Invoke-FirstRunTransitionTest })
    Update-FirstRunFade
}
function Update-FirstRunFade {
    $u = $script:UI; $on = [bool]$script:Fr.Fade
    foreach ($k in @($u.FrChoice.Keys)) { $u.FrChoice[$k].Selected = (($k -eq 'smooth') -eq $on) }
    foreach ($c in @($u.FrSpeedLabel, $u.FrSpeed, $u.FrTry)) { if ($c) { $c.Visible = $on } }
}
function Select-FirstRunFade([string]$Id) { $script:Fr.Fade = ($Id -eq 'smooth'); Update-FirstRunFade }
function Invoke-FirstRunTransitionTest { Invoke-TransitionTest ([string]$script:Fr.FadeSpeed) }
# "Test it" (first run, Settings > Transition). The real transition: to the stretched resolution and back. Same safety net as Activate (screen-recovery.json) and the
# screen comes back in 'finally', whatever happens to the window meanwhile. No other resolution (or Active): the fade only.
function Invoke-TransitionTest([string]$Speed) {
    if ($script:FrTrying) { return }
    # a protected game runs: no window over it, and no resolution change just to try
    if ((Test-Path Function:\Test-SafetyBlocked) -and (Test-SafetyBlocked 'otherOverlays')) { Show-Toast (Get-SafetyReason 'otherOverlays') 2; return }
    $script:FrTrying = $true; $script:FadeTrySpeed = $Speed
    try {
        $res = ''
        if (-not $script:Store.state.active) {
            $cur = @(Get-CurrentResolution); $now = '{0}x{1}' -f $cur[0], $cur[1]
            $res = [string](Get-BestStretchResolution @(Get-StretchCandidates | Where-Object { $_ -ne $now }))
        }
        if (-not $res) {
            if (Start-ScreenFade '' 1 1) { Stop-ScreenFade $true }   # nothing to switch to: the fade alone
            return
        }
        Save-ScreenRecovery @('')
        try {
            $r = Set-ScreenResolution $res $true
            if ($r.Ok) {
                Set-ScreenRecoveryApplied ''
                $sw = [Diagnostics.Stopwatch]::StartNew()
                while (-not $script:Headless -and -not $script:Quitting -and $sw.ElapsedMilliseconds -lt 2200) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 15 }
            }
        } finally { Restore-ScreenResolution; Complete-ScreenRecovery }
    } catch { Write-Log WARN "Transition test: $($_.Exception.Message)" }
    finally { $script:FadeTrySpeed = ''; $script:FrTrying = $false }
}

# ---------- Game colours, live on the real screen ----------
function Add-FirstRunGameColours($q) {
    $u = $script:UI; $x = $script:Fr
    if (-not $x.Vendor -and $null -eq $x.GpuName) { $x.GpuName = Get-GpuName; $x.Vendor = Get-GpuVendorOf $x.GpuName }
    $pv = New-Object OnbPreview; $pv.SetBounds(40, 58, 650, 210); $q.Controls.Add($pv); $u.FrPreview = $pv
    $i = 0
    foreach ($id in $script:FrColourLooks.Keys) {
        $t = Add-FirstRunTileControl $q (Tx $script:FrColourNames[$id]) '' (40 + $i * 220) 282 210 42 $id; $t.Centre = $true
        $t.Add_Click({ Select-FirstRunLook ([string]$this.Tag) })
        $u.FrChoice[$id] = $t; $i++
    }
    $u.FrSliders = @{}
    $u.FrSliders.Bri = Add-SliderRow $q (Tx 'Brightness') 40 338 650 -30 30 { param($v) if ($v -gt 0) { "+$v" } else { "$v" } }
    $u.FrSliders.Con = Add-SliderRow $q (Tx 'Contrast') 40 376 650 70 150 { param($v) "$v %" }
    if (Test-FirstRunVibrance) { $u.FrSliders.Vib = Add-SliderRow $q (Tx 'Digital vibrance') 40 414 650 50 100 { param($v) "$v %" } }
    else {
        $maker = if ($x.Vendor) { $script:FrVendorNames[$x.Vendor][0] } else { Tx 'these' }
        [void](Add-FirstRunLine $q (Tx 'Digital vibrance is not available for {0} cards. Brightness and contrast still apply.' $maker) 418)
    }
    Set-FirstRunSliders
    foreach ($k in @($u.FrSliders.Keys)) { $u.FrSliders[$k].Slider.Tag = $k; $u.FrSliders[$k].Slider.Add_ValueChanged({ Update-FirstRunSlider ([string]$this.Tag) ([int]$this.Value) }) }
    $y = 458
    if ($script:Store.state.active) { [void](Add-FirstRunLine $q (Tx 'FastConfig is active right now: your screen is left as it is while you choose.') $y 36); $y += 40 }
    if ($script:FrSel.Contains('tarkov')) { [void](Add-FirstRunLine $q (Tx 'Escape from Tarkov: colour changes are not approved there, so its preset leaves colours alone.') $y 36) }
    Update-FirstRunLook
}
function Set-FirstRunSliders {
    $u = $script:UI; $x = $script:Fr
    $script:FrSyncing = $true
    try {
        if ($u.FrSliders.Bri) { Set-SliderRow $u.FrSliders.Bri $x.Bri; Set-SliderRow $u.FrSliders.Con $x.Con }
        if ($u.FrSliders.Vib) { Set-SliderRow $u.FrSliders.Vib $(if ($x.Vib -ge 50) { $x.Vib } else { 50 }) }
    } finally { $script:FrSyncing = $false }
}
function Update-FirstRunLook {
    $u = $script:UI; $x = $script:Fr
    foreach ($k in @($u.FrChoice.Keys)) { $u.FrChoice[$k].Selected = ($k -eq $x.Look) }
    if ($u.FrPreview) { $u.FrPreview.Bri = $x.Bri; $u.FrPreview.Con = $x.Con; $u.FrPreview.Vib = $(if (Test-FirstRunVibrance) { $x.Vib } else { 0 }); $u.FrPreview.Invalidate() }
}
function Select-FirstRunLook([string]$Id) {
    $x = $script:Fr; $v = $script:FrColourLooks[$Id]; if (-not $v) { return }
    $x.Look = $Id; $x.Bri = $v[0]; $x.Con = $v[1]; $x.Vib = $(if (Test-FirstRunVibrance) { $v[2] } else { 0 })
    Set-FirstRunSliders; Update-FirstRunLook; Set-FirstRunScreenColours
}
function Update-FirstRunSlider([string]$Key, [int]$Value) {
    if ($script:FrSyncing) { return }
    $x = $script:Fr
    switch ($Key) { 'Bri' { $x.Bri = $Value } 'Con' { $x.Con = $Value } 'Vib' { $x.Vib = $(if ($Value -gt 50) { $Value } else { 0 }) } }
    $x.Look = 'own'
    Update-FirstRunLook; Set-FirstRunScreenColours
}
# The real screen, through the same save-the-original path as Activate. Never while Active (the preset's colours are on).
function Set-FirstRunScreenColours {
    if ($script:Store.state.active) { return }
    $x = $script:Fr; $x.Live = $true
    [void](Set-ImageAdjust $x.Bri $x.Con 100 '')
    if (Test-FirstRunVibrance) { [void](Set-Vibrance $x.Vib '') }
}
function Restore-FirstRunScreenColours {
    $x = $script:Fr
    if (-not $x -or -not $x.Live) { return }
    $x.Live = $false
    [void](Restore-OriginalRamp '')
    [void](Restore-Vibrance '')
}

# ---------- Crosshair ----------
# The chosen crosshair as a preset stores it ($null = none).
function Get-FirstRunCross {
    $x = $script:Fr
    if ($x.Cross -lt 0) { return $null }
    $l = @{ type = 'lines'; name = 'Crosshair 1'; length = 7; thickness = 2; gap = 4; color = $x.CrossColour; outline = @{ enabled = $true } }   # i18n-ok
    switch ($x.Cross) {
        1 { $l = @{ type = 'dot'; name = 'Dot 1'; size = 5; color = $x.CrossColour; outline = @{ enabled = $true } } }   # i18n-ok
        2 { $l.length = 5; $l.dot = @{ enabled = $true; size = 2 } }
        3 { $l.arms = @{ top = $false; right = $true; bottom = $true; left = $true } }
    }
    return (New-CrossConfig @{ mode = 'draw'; layers = @($l) })
}
function Test-FirstRunCrossAllowed { return (-not $script:FrSel.Count -or @($script:FrSel | Where-Object { $script:FrNoCrossGames -notcontains $_ }).Count -gt 0) }
function Add-FirstRunCross($q) {
    $u = $script:UI; $x = $script:Fr
    if (-not $x.CrossPicked) { $x.Cross = $(if (Test-FirstRunCrossAllowed) { 0 } else { -1 }) }
    $pv = New-Object OnbPreview; $pv.SetBounds(40, 58, 650, 230); $q.Controls.Add($pv); $u.FrPreview = $pv
    for ($i = 0; $i -lt 4; $i++) {
        $t = Add-FirstRunTileControl $q (Tx $script:FrCrossNames[$i]) '' (40 + $i * 132) 302 124 84 ([string]$i); $t.Art = 10 + $i
        $t.Add_Click({ Select-FirstRunCross ([int]$this.Tag) })
        $u.FrChoice[[string]$i] = $t
    }
    $none = Add-FirstRunTileControl $q (Tx 'None') '' 568 302 122 84 '-1'; $none.Centre = $true
    $none.Add_Click({ Select-FirstRunCross -1 })
    $u.FrChoice['-1'] = $none
    $sw = New-Object Swatches; $sw.Colors = [Drawing.Color[]]@($script:FrCrossColours | ForEach-Object { [Drawing.ColorTranslator]::FromHtml($_) })
    $sw.SetBounds(40, 402, 204, 36); $sw.Value = [Drawing.ColorTranslator]::FromHtml($x.CrossColour); $q.Controls.Add($sw); $u.FrCrossSwatches = $sw
    $sw.Add_ValueChanged({ Set-FirstRunCrossColour ([ColorPick]::Hex($this.Value)) })
    $off = @($script:FrSel | Where-Object { $script:FrNoCrossGames -contains $_ } | ForEach-Object { Get-FirstRunGameName $_ })
    [void](Add-FirstRunLine $q (Tx 'On-screen keys: how do you play?') 448 22 'Text')
    $k = Add-FirstRunTileControl $q (Tx 'Keyboard + mouse') '' 40 474 320 44 'keyboard'; $k.Centre = $true
    $p = Add-FirstRunTileControl $q (Tx 'Controller') '' 370 474 320 44 'pad'; $p.Centre = $true
    foreach ($t in $k, $p) { $t.Add_Click({ Switch-FirstRunInput ([string]$this.Tag) }) }
    $u.FrInput = @{ keyboard = $k; pad = $p }
    if ($off.Count) { [void](Add-FirstRunLine $q (Tx 'The crosshair stays off in {0}: our recommendation.' ($off -join ', ')) 528 40) }
    Update-FirstRunInput
    Update-FirstRunCross
}
function Update-FirstRunCross {
    $u = $script:UI; $x = $script:Fr
    $col = [Drawing.ColorTranslator]::FromHtml($x.CrossColour)
    foreach ($k in @($u.FrChoice.Keys)) { $t = $u.FrChoice[$k]; $t.Ink2 = $col; $t.Selected = ($k -eq [string]$x.Cross); $t.Invalidate() }
    if ($u.FrPreview) { $u.FrPreview.Cross = $x.Cross; $u.FrPreview.CrossColor = $col; $u.FrPreview.Invalidate() }
}
function Select-FirstRunCross([int]$Style) { $script:Fr.Cross = $Style; $script:Fr.CrossPicked = $true; Update-FirstRunCross }
function Set-FirstRunCrossColour([string]$Hex) { $script:Fr.CrossColour = $Hex; Update-FirstRunCross }

# ---------- Quick menu key ----------
function Add-FirstRunKey($q) {
    $u = $script:UI; $x = $script:Fr
    [void](Add-FirstRunLine $q (Tx 'Press the key you want, then press it again to open the menu.') 58 22 'Text')
    $cap = New-Object OnbKey; $cap.SetBounds(40, 96, 270, 150); $cap.Listening = $true; $q.Controls.Add($cap); $u.FrKeyCap = $cap
    $cap.Add_Captured({ Set-FirstRunKey $this.Candidate })
    $open = Add-Btn $q (Tx 'Open it now') 40 262 150 36
    $open.Add_Click({ Open-FirstRunMenu })
    $pv = New-Object OnbPreview; $pv.SetBounds(330, 96, 360, 216); $pv.MenuTitle = 'FastConfig'   # i18n-ok
    $pv.MenuRows = [string[]]@((Tx 'Activate'), (Tx 'Preset'), (Tx 'Crosshair'), (Tx 'On-screen keys'))   # the real menu's first rows
    $q.Controls.Add($pv); $u.FrPreview = $pv
    [void](Add-FirstRunLine $q (Tx 'Menu corner') 330 20)
    $seg = New-Object Segmented; $seg.SetBounds(40, 354, 650, 36); $seg.Font = [Th]::H(9)
    foreach ($n in 'Top left', 'Top right', 'Bottom left', 'Bottom right') { [void]$seg.Items.Add((Tx $n)) }   # i18n: keys
    $seg.SetSelectedSilently($x.Corner); $q.Controls.Add($seg); $u.FrCornerSeg = $seg
    $seg.Add_SelectedChanged({ if ($this.SelectedIndex -ge 0) { Set-FirstRunCorner $this.SelectedIndex } })
    [void](Add-FirstRunLine $q (Tx 'In the menu: {0} {1} to move, Esc to close.' ([string][char]0x2191) ([string][char]0x2193)) 406)
    Update-FirstRunKey
    Enable-FirstRunKey
    [void]$cap.Focus()
}
function Update-FirstRunKey {
    $u = $script:UI; $x = $script:Fr
    if ($u.FrKeyCap) { if ($u.FrKeyCap.Value -cne $x.Key) { $u.FrKeyCap.Value = $x.Key }; $u.FrKeyCap.Prompt = Tx 'Press {0} again to open your menu' $x.Key; $u.FrKeyCap.Invalidate() }
    if ($u.FrPreview) { $u.FrPreview.Corner = $x.Corner; $u.FrPreview.Pop() }
}
# A new key is taken; the same key again opens the menu.
function Set-FirstRunKey([string]$Key) {
    $u = $script:UI; $x = $script:Fr
    $spec = ConvertTo-HotkeySpec $Key
    if (-not $spec) { if ($u.FrKeyCap) { $u.FrKeyCap.ShowError((Tx 'That key can''t be used. Try F8 or Ctrl + a letter.')) }; return }
    $other = if (Test-Path Function:\Find-HotkeyConflict) { Find-HotkeyConflict 'quick' $Key }
    if ($other) { if ($u.FrKeyCap) { $u.FrKeyCap.ShowError((Tx 'Used by {0}. Pick another key.' $other)) }; return }
    if (($Key -replace '\s', '') -ieq ($x.Key -replace '\s', '')) { Open-FirstRunMenu; return }
    $x.Key = $Key; $x.KeyTouched = $true
    Update-FirstRunKey
    Enable-FirstRunKey
}
function Set-FirstRunCorner([int]$Index) {
    $x = $script:Fr; $x.Corner = [Math]::Max(0, [Math]::Min(3, $Index)); $x.KeyTouched = $true
    Update-FirstRunKey
    if ($x.KeyArmed) { $script:Store.settings.quickMenuPosition = $script:FrCorners[$x.Corner] }
}
# The chosen key and corner are in memory (not saved) while the step is on screen, so the menu really opens.
function Enable-FirstRunKey {
    $x = $script:Fr; $s = $script:Store.settings
    if (-not $x.KeyArmed) { $x.KeyArmed = @{ Key = [string]$s.quickMenuKey; Position = [int]$s.quickMenuPosition; On = $s.quickMenu } }
    $s.quickMenuKey = $x.Key; $s.quickMenuPosition = $script:FrCorners[$x.Corner]; $s.quickMenu = $true
    if (-not $script:Headless -and (Test-Path Function:\Update-QuickMenuHotkey)) {
        if (-not (Update-QuickMenuHotkey) -and $script:UI.FrKeyCap) { $script:UI.FrKeyCap.ShowError((Tx 'Another app uses this key. Pick another one.')) }
    }
}
function Open-FirstRunMenu {
    if ($script:Headless -or -not (Test-Path Function:\Open-QuickMenu)) { return }
    if ($script:QM.Open) { Close-QuickMenu } else { Open-QuickMenu }
}
function Restore-FirstRunKey {
    $x = $script:Fr
    if (-not $x -or -not $x.KeyArmed) { return }
    $was = $x.KeyArmed; $x.KeyArmed = $null
    $s = $script:Store.settings
    if (-not $script:Headless -and (Test-Path Function:\Close-QuickMenu)) { Close-QuickMenu }
    $s.quickMenuKey = $was.Key; $s.quickMenuPosition = $was.Position; $s.quickMenu = $was.On
    if (-not $script:Headless -and (Test-Path Function:\Update-QuickMenuHotkey)) { [void](Update-QuickMenuHotkey) }
}

# ---------- Presets made from the answers ----------
# One coherent preset for one game. $Name = its preset name.
function New-FirstRunPreset([string]$GameId, [string]$Name) {
    $x = $script:Fr
    $info = Get-GameInfo $GameId
    $supports = if ($info) { @($info.Supports) } else { @($script:GameOther.supports) }
    $res = ''
    if ($x.Screen -eq 'stretched' -and $supports -contains 'stretch' -and $GameId -ne 'valorant') { $res = Get-FirstRunStretch }   # Valorant: not supported
    $bri = 0; $con = 100; $vib = 0
    if ($GameId -ne 'tarkov') { $bri = $x.Bri; $con = $x.Con; if (Test-FirstRunVibrance) { $vib = $x.Vib } }
    $colours = ($bri -ne 0 -or $con -ne 100 -or $vib -gt 0)
    # Fortnite: a stretched screen also needs the resolution inside the game, with the low graphics players use for it
    $gfx = (($supports -contains 'graphics' -or ($GameId -eq 'fortnite' -and $x.Plugin)) -and [bool]$res)   # the plugin about to be installed counts
    $cross = Get-FirstRunCross
    $a = @{ Name = $Name; Res = $res; Bri = $bri; Con = $con; Gam = 100; Vib = $vib; MStretch = [bool]$res; MColors = $colours; MGfx = $gfx; GameId = $GameId; Cross = $cross }
    if ($gfx) { $a.Gq = 0; $a.Rend = 'es31'; $a.WMode = 'wfull' }
    $p = New-Profile @a
    if ($script:Cur) { $p.over = $script:Cur.over; $p.mOver = $script:Cur.mOver }
    if (-not $cross -and $script:Cur) { $p.cross = $script:Cur.cross }
    return $p
}
# The one plain line of a preset: what it changes.
function Get-FirstRunPresetLine($P, [string]$GameId) {
    $l = @()
    $l += if ($P.res) { Tx 'Stretched {0}' (Format-FirstRunRes $P.res) } else { Tx 'Native screen' }
    $l += if ($P.mColors) { $n = $script:FrColourNames[$script:Fr.Look]; if ($script:Fr.Look -eq 'own') { Tx 'your own colours' } else { Tx '{0} colours' (Tx $n) } } else { Tx 'colours unchanged' }
    if ($P.mGfx) { $l += Tx 'low Fortnite graphics' }
    if ($script:Fr.Cross -ge 0) { $l += $(if ($script:FrNoCrossGames -contains $GameId) { Tx 'no crosshair' } else { Tx 'crosshair' }) }
    return ($l -join $script:Dot)
}
function Get-FirstRunBaseName { $n = ([string]$script:Fr.Name -replace '[\x00-\x1F\x7F]', ' ').Trim(); if (-not $n) { $n = Tx 'My preset' }; return $n }
function Get-FirstRunPresetName([string]$GameId, [int]$Games) {
    $base = Get-FirstRunBaseName
    if ($Games -le 1) { if ($base.Length -gt 40) { $base = $base.Substring(0, 40).Trim() }; return $base }
    $g = Get-FirstRunGameName $GameId
    if ($g.Length -gt 22) { $g = $g.Substring(0, 22).Trim() }
    $max = 34 - $g.Length
    if ($base.Length -gt $max) { $base = $base.Substring(0, [Math]::Max(1, $max)).Trim() }
    return $base + $script:Dot + $g
}

# ---------- A first Activate, then back ----------
function Add-FirstRunTry($q) {
    $u = $script:UI; $x = $script:Fr
    $b = New-Object OnbActivate; $b.SetBounds(165, 70, 400, 272); $q.Controls.Add($b); $u.FrActivate = $b
    $res = if ($x.Screen -eq 'stretched') { Get-FirstRunStretch } else { '' }
    $b.Lines = [string[]]@(
        $(if ($res) { Tx 'Screen: stretched {0}' (Format-FirstRunRes $res) } else { Tx 'Screen: native, unchanged' }),
        (Tx 'Colours: {0}' (Tx $script:FrColourNames[$x.Look])),
        $(if ($x.Cross -ge 0) { Tx 'Crosshair: {0}' (Tx $script:FrCrossNames[$x.Cross]) } else { Tx 'Crosshair: none' }),
        (Tx 'Quick menu: {0}' $x.Key))
    $b.Add_Click({ Switch-FirstRunTry })
    $u.FrTryHint = Add-Text $q '' 40 366 650 44 10 'Muted'; $u.FrTryHint.TextAlign = 'TopCenter'
    $k = Add-Text $q (Tx 'In game, press {0} for the quick menu.' $x.Key) 40 430 650 26 11 'Text'; $k.TextAlign = 'TopCenter'
    Update-FirstRunTry
}
function Update-FirstRunTry {
    $u = $script:UI; $x = $script:Fr; if (-not $u.FrActivate) { return }
    $u.FrActivate.SetOn($x.TryOn, $(if ($x.TryOn) { Tx 'Back to normal' } else { Tx 'Activate' }))
    $u.FrTryHint.Text = $(if ($script:Store.state.active -and -not $x.TryOn) { Tx 'FastConfig is already active, so there is nothing to try here.' } elseif ($x.TryOn) { Tx 'Now press Back to normal: everything comes back as before.' } elseif ($x.Tried) { Tx 'Everything is back as before.' } else { Tx 'Back to normal undoes all of it.' })
}
function Switch-FirstRunTry {
    if ($script:Fr.TryOn) { Stop-FirstRunTry } else { Start-FirstRunTry }
    Update-FirstRunTry
}
function Start-FirstRunTry {
    $x = $script:Fr
    if ($x.TryOn -or $script:Store.state.active -or $script:Busy) { return }
    $id = if ($script:FrSel.Count) { [string]$script:FrSel[0] } else { 'fortnite' }
    $p = New-FirstRunPreset $id 'try'   # i18n-ok
    $p.mGfx = $false   # game files are not touched for a try
    $script:Busy = $true
    try {
        $x.TryOn = $true; $x.Tried = $true
        if ($p.mStretch -or $p.mColors) { [void](Invoke-Activate $p $true $false @{ ConfirmRestart = { $false } }) }
        $cross = Get-FirstRunCross
        if ($cross -and $script:Cur -and (Test-FirstRunCrossAllowed) -and (Test-Path Function:\Update-CrossAuto)) {
            $x.TryCross = @{ Cross = $script:Cur.cross; On = $script:Cur.mCross }
            $script:Cur.cross = $cross; $script:CrossPreviewUntil = [Environment]::TickCount + 600000
            Sync-CrossStyle; Update-CrossAuto -Force
        }
    } catch { Write-Log ERROR "First run, Activate: $($_.Exception.ToString())"; Show-Toast (Tx 'Activate didn''t fully apply. Details in the log.') 2 }
    finally { $script:Busy = $false }
}
function Stop-FirstRunTry {
    $x = $script:Fr
    if (-not $x -or -not $x.TryOn) { return }
    $x.TryOn = $false
    if ($x.TryCross) {
        $script:CrossPreviewUntil = 0
        $script:Cur.cross = $x.TryCross.Cross; $x.TryCross = $null
        Sync-CrossStyle; Update-CrossAuto -Force
    }
    if ($script:Store.state.active) { [void](Invoke-Deactivate @{}) }
    if (Test-Path Function:\Update-Ui) { try { Update-Ui } catch { } }
}

# ---------- Game safety ----------
function Add-FirstRunSafety($q) {
    $u = $script:UI
    $on = Add-FirstRunTileControl $q (Tx 'On (recommended)') (Tx 'Turns off what a game''s rules speak against while it runs, puts it back after') 40 58 320 88 'on'
    $off = Add-FirstRunTileControl $q (Tx 'Off') (Tx 'Everything stays as you set it, in every game') 370 58 320 88 'off'
    foreach ($t in $on, $off) { $t.Add_Click({ Select-FirstRunSafety ($this.Tag -eq 'on') }) }
    $u.FrChoice = @{ on = $on; off = $off }
    [void](Add-FirstRunLine $q (Tx 'FastConfig only checks which game is running. Safer, but not a guarantee against a ban: publishers can change their rules.') 160 40)
    $u.FrList = New-Object OnbList; $u.FrList.SetBounds(40, 210, 650, 330); $q.Controls.Add($u.FrList)
    Update-FirstRunSafety
}
function Update-FirstRunSafety {
    $u = $script:UI; $on = [bool]$script:Fr.Safety
    $u.FrChoice.on.Selected = $on; $u.FrChoice.off.Selected = -not $on
    $names = @(); $texts = @()
    foreach ($id in $script:FrSel) {
        $names += Get-FirstRunGameName $id
        $items = Get-SafetyItemsText (Get-GameSafety $id).Block
        $texts += $(if (-not $on -and $items) { Tx 'Would turn off: {0}' $items } else { Get-SafetyGameLine $id })
    }
    $u.FrList.SetItems((Tx 'Your games'), (Tx 'No game picked.'), [string[]]$names, [string[]]$texts)
}
# Turning it off is asked a second time.
function Select-FirstRunSafety([bool]$On) {
    if (-not $On -and $script:Fr.Safety -and -not (& $script:FrConfirm)) { $On = $true }
    $script:Fr.Safety = $On
    Update-FirstRunSafety
}

# ---------- The end ----------
function Add-FirstRunFinal($q) {
    $u = $script:UI; $x = $script:Fr
    [void](Add-FirstRunLine $q (Tx 'Preset name') 54 20)
    $in = New-Object TInput; $in.SetBounds(40, 78, 420, 36); $in.MaxLength = 40; $in.Placeholder = Tx 'Name your preset'; $q.Controls.Add($in)
    $in.Text = [string]$x.Name; $u.FrName = $in
    $in.Add_TextChanged({ $script:Fr.Name = $this.Text; Update-FirstRunFinal })
    $card = New-Object OnbCard; $card.SetBounds(40, 128, 650, 80); $q.Controls.Add($card); $u.FrCard = $card
    $u.FrList = New-Object OnbList; $u.FrList.SetBounds(40, 220, 650, 220); $q.Controls.Add($u.FrList)
    [void](Add-FirstRunLine $q (Tx 'Start FastConfig with Windows?') 456 22 'Text')
    $no = Add-FirstRunTileControl $q (Tx 'No') '' 40 486 150 42 'no'; $no.Centre = $true
    $yes = Add-FirstRunTileControl $q (Tx 'Yes') '' 202 486 150 42 'yes'; $yes.Centre = $true
    foreach ($t in $no, $yes) { $t.Add_Click({ Select-FirstRunStartup ($this.Tag -eq 'yes') }) }
    $u.FrChoice = @{ yes = $yes; no = $no }
    Select-FirstRunStartup $x.Startup
    Update-FirstRunFinal
}
function Update-FirstRunFinal {
    $u = $script:UI; $x = $script:Fr; if (-not $u.FrCard) { return }
    $ids = @(Get-FirstRunEffectiveGames)
    $u.FrCard.Title = Get-FirstRunBaseName
    $u.FrCard.Sub = (@($ids | ForEach-Object { Get-FirstRunGameName $_ }) -join ', ') + $script:Dot + $(if ($x.Screen -eq 'stretched') { Tx 'Stretched' } else { Tx 'Native' }) + $script:Dot + (Tx $script:FrColourNames[$x.Look])
    $names = @(); $texts = @()
    foreach ($id in $ids) {
        $n = Get-FirstRunPresetName $id $ids.Count
        $names += $n; $texts += Get-FirstRunPresetLine (New-FirstRunPreset $id $n) $id
    }
    $head = if ($ids.Count -gt 1) { Tx 'One preset per game' } else { Tx 'Your preset' }
    $u.FrList.SetItems($head, '', [string[]]$names, [string[]]$texts)
}
function Select-FirstRunStartup([bool]$Yes) {
    $u = $script:UI; $script:Fr.Startup = $Yes
    if ($u.FrChoice.yes) { $u.FrChoice.yes.Selected = $Yes; $u.FrChoice.no.Selected = -not $Yes }
}

# Finish: everything is stored. $Ids = the games, already saved as the selection.
function Save-FirstRunAnswers([string[]]$Ids, [string]$OldGame) {
    $x = $script:Fr; $s = $script:Store.settings
    $first = -not $script:FrReplay
    Stop-FirstRunLive
    if ($x.Theme) { Use-ThemePalette $x.Theme -Save } else { Restore-AppTheme }
    $kind = Get-FirstRunInputKind; if (-not $kind) { $kind = 'keyboard' }
    $s.setupInput = $kind; $s.setupScreen = [string]$x.Screen
    $s.gameSafety = [bool]$x.Safety
    $s.screenFade = [bool]$x.Fade; $s.screenFadeSpeed = [string]$x.FadeSpeed
    if (-not $x.Vendor -and $null -eq $x.GpuName) { $x.Vendor = Get-GpuVendorOf (Get-GpuName) }
    if ($x.Vendor) { $s.gpuVendor = $x.Vendor }
    if ($x.Epic) { $s.epicPath = $x.Epic }
    if ($x.KeyTouched) {
        $s.quickMenuPosition = $script:FrCorners[$x.Corner]
        # never on a key something else holds (only the corner was changed, and the menu's old key was given away since)
        if (-not ((Test-Path Function:\Find-HotkeyConflict) -and (Find-HotkeyConflict 'quick' $x.Key))) { $s.quickMenuKey = $x.Key; $s.quickMenu = $true }
    }
    if (Get-Command Set-ModulesForGames -ErrorAction SilentlyContinue) { Set-ModulesForGames $Ids }   # sensible modules for these games
    $picks = Get-SetupPicks $Ids $kind ([string]$x.Screen)
    Set-ModuleSettingList 'modulesFav' @($picks.Modules); Set-ModuleSettingList 'menuOrder' @($picks.Modules)
    Save-Store
    Update-ActiveGameAfterSelection $OldGame
    # one preset per game; the same name for the same game (a replay) is replaced, another preset is never overwritten
    $made = [ordered]@{}
    foreach ($id in $Ids) {
        $name = Get-FirstRunPresetName $id $Ids.Count
        $old = @(Get-Presets | Where-Object { $_.name -eq $name })[0]
        if ($old -and [string]$old.game -ne $id) { $name = Get-UniquePresetName $name }
        $p = New-FirstRunPreset $id $name
        Save-Preset $p
        $gp = Get-GameProfile $id
        if (-not $gp) { $gp = Find-GameProfile $id }
        if ($gp) { $gp.preset = $name; $gp.mStretch = $p.mStretch; $gp.mColors = $p.mColors; $gp.mGfx = $p.mGfx }
        $made[$id] = $p
    }
    if ($Ids -contains 'fortnite' -and -not (Test-FortnitePart)) {
        if ($x.Plugin) { Add-PluginWanted 'fortnite' } else { Remove-PluginWanted 'fortnite' }   # installed right after the first run (src\app\PluginsUi.ps1)
    }
    # the rendering mode picked in its step (skipped: left as it was)
    if ($Ids -contains 'fortnite' -and $null -ne $x.Render -and (Get-Command Set-RendererChoice -ErrorAction SilentlyContinue)) {
        try { [void](Set-RendererChoice ([string]$x.Render)) } catch { Write-Log WARN "First run, rendering mode: $($_.Exception.Message)" }
    }
    # crosshair: Activate turns it on, except where it is not recommended
    if ($x.Cross -ge 0) {
        $global = @(@(Get-ActivateModuleIds) | Where-Object { $_ -ne 'crosshair' }) + 'crosshair'
        Set-ActivateModuleIds $global -Global
        foreach ($id in $Ids) {
            if ($script:FrNoCrossGames -contains $id) { Set-ActivateModuleIds @($global | Where-Object { $_ -ne 'crosshair' }) $id }
            else { Clear-GameActivateModules $id }
        }
    }
    # first time only: the generic presets nobody touched are filler next to the player's own
    if ($first -and -not $script:Store.state.active) {
        foreach ($n in 'Tryhard', 'Performance', 'Balanced') {   # i18n-ok (stored names)
            if ($made.Values | Where-Object { $_.name -eq $n }) { continue }
            $p = Get-PresetByName $n
            if ($p -and -not (Test-ShippedPresetEdited $p)) { [void](Remove-Preset $n) }
        }
    }
    $active = Get-ActiveGameId
    if (-not $script:Store.state.active -and $made[$active]) {
        $script:Cur = ConvertTo-Profile $made[$active]
        if (Test-Path Function:\Sync-CrossStyle) { try { Sync-CrossStyle } catch { } }
        Save-Working
    }
    Save-Store
    if (-not $script:Headless -and (Test-Path Function:\Invoke-SafetyTick)) { Invoke-SafetyTick (Get-RunningProcessNames) }   # the choice counts at once
    Refresh-PresetList; Sync-UiFromProfile; Sync-GameGating
    if ($x.Startup -ne $x.StartupWas) {   # only a changed answer: 'When a game starts' is kept by an untouched Yes
        if (Test-Path Function:\Set-StartupEntry) { Set-StartupEntry ([bool]$x.Startup) } else { [void](Set-StartupOptions @{ startMode = $(if ($x.Startup) { 'login' } else { 'off' }) }) }
    }
    if (Get-Command Update-HomeLayout -ErrorAction SilentlyContinue) { Update-HomeLayout }
    Update-NavLayout
}
