# Live themes (docs\THEME-API.md): the REAL main window off-screen. Colours change with no restart, a window that is
# recoloured looks like one built in those colours, previews are not saved, own themes are saved / deleted / imported safely.
# Nothing touches the real screen, gamma, Fortnite file or %APPDATA%\TryhardSwitch.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -STA -File tests\ThemeTests.ps1 [-Shots <dir>]   (exit code 0 = all passed)
# -Dump <file> -Look <n>: (used by the test itself) builds the window in test look n from the start and writes its colours.
param([string]$Shots = '', [string]$Dump = '', [int]$Look = 0)
$ErrorActionPreference = 'Stop'
$env:TRYHARD_V2 = '0'
Remove-Item Env:TRYHARD_LANG, Env:TRYHARD_REAL_DISPLAY, Env:TRYHARD_THEME -ErrorAction SilentlyContinue
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { Write-Host 'Run with -STA'; exit 2 }

$data = Join-Path ([IO.Path]::GetTempPath()) ('fastconfig-theme-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$binCache = Join-Path ([IO.Path]::GetTempPath()) 'fastconfig-home-bin'   # compiled UI shared with HomeTests
New-Item -ItemType Directory -Force $data | Out-Null
if (Test-Path $binCache) { Copy-Item $binCache (Join-Path $data 'bin') -Recurse -Force }
$env:TRYHARD_DATA = $data
$env:APPDATA = Join-Path $data 'appdata'; $env:LOCALAPPDATA = Join-Path $data 'localappdata'
New-Item -ItemType Directory -Force $env:APPDATA, $env:LOCALAPPDATA | Out-Null
$script:Root = Split-Path $PSScriptRoot -Parent
foreach ($f in 'Paths', 'Logger', 'I18n', 'Profile', 'Overlays', 'Decor', 'NowPlaying', 'Storage', 'NetChoice', 'Games', 'Modules', 'IniFile', 'FortniteRestore', 'ScreenMode', 'TryhardService', 'CrossLib', 'Share', 'CrossExtras', 'Macros', 'Performance', 'Optimize', 'Boost', 'BoostModules', 'SplitModules', 'Session', 'GameProfiles', 'History', 'Recovery', 'PadDrift', 'DriftFix', 'Backup', 'Rainbow') {
    $p = Join-Path $script:Root "src\core\$f.ps1"; if (Test-Path -LiteralPath $p) { . $p }   # src\v2 never loaded here
}
foreach ($p in @(Get-V2Files 'core')) { . $p }
$script:App.IniPath = Join-Path $data 'fake-fortnite\GameUserSettings.ini'
$script:App.FortniteProc = 'fastconfig-fake-process-never-running'
. (Join-Path $script:Root 'src\native\Loader.ps1')
Import-Native
[Th]::LoadFonts((Join-Path $script:Root 'assets\fonts'))
Import-Store
foreach ($f in 'Product', 'NetPage', 'UiKit', 'Actions', 'MainWindow', 'Pages', 'SettingsPage', 'BackupPage', 'PresetEditorPage', 'SensitivityPage', 'CrosshairPage', 'OverlaysPage', 'OverlayEditorPage', 'SharePage', 'CrossExtrasPage', 'DecorPage', 'NowPlayingPage', 'MacrosPage', 'PerfPage', 'OptimizePage', 'BoostPage', 'BoostModulePage', 'SplitModulePage', 'QuickMenu', 'Hotkeys', 'SessionPage', 'GamesPage', 'HistoryPage', 'Streamer', 'FirstRun', 'ModulesPage', 'LaunchPage', 'KeyPresetsPage') {
    $p = Join-Path $script:Root "src\app\$f.ps1"; if (Test-Path $p) { . $p }
}
foreach ($p in @(Get-V2Files 'app')) { . $p }
$script:Headless = $true
$script:DisplayIO = @{
    Monitors = { @([pscustomobject]@{ Name = '\\.\DISPLAY1'; Primary = $true; Label = 'Fake monitor' }) }
    Modes    = { param($Dev) foreach ($m in @(@(1920, 1080, 144), @(1440, 1080, 144), @(1280, 960, 60))) { [pscustomobject]@{ W = $m[0]; H = $m[1]; Hz = $m[2] } } }
    Current  = { param($Dev) @(1920, 1080, 144) }
    Native   = { param($Dev) @(1920, 1080, 144) }
    Set      = { param($Dev, $W, $H, $Hz, $Fo) throw 'the display must not change in this test' }
    Restore  = { param($Dev) 0 }
    Gamma    = { param($Dev, $Bri, $Con, $Gam) throw 'the gamma must not change in this test' }
    GammaDistance = { param($Dev) 0 }
}
function Start-FortniteGame { $false }
function Start-RestoreWatcher { $true }
function Set-StartWithWindows { }
function Test-FortniteRunning { $false }

$script:Pass = 0; $script:Fail = 0
function T([string]$Name, $Cond) {
    if ($Cond) { $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor Green } else { $script:Fail++; Write-Host "  FAIL $Name" -ForegroundColor Red }
}
function Pump([int]$Ms = 0) { [Windows.Forms.Application]::DoEvents(); if ($Ms) { Start-Sleep -Milliseconds $Ms; [Windows.Forms.Application]::DoEvents() } }

# every control of the window: where it is in the tree -> its two colours
function Get-ColourMap {
    $map = [ordered]@{}
    function walk($c, [string]$path) {
        $map[$path] = '{0:X8} {1:X8}' -f $c.BackColor.ToArgb(), $c.ForeColor.ToArgb()
        for ($i = 0; $i -lt $c.Controls.Count; $i++) { walk $c.Controls[$i] "$path/$i.$($c.Controls[$i].GetType().Name)" }
    }
    foreach ($n in $script:PagesBuilt) { walk $script:Pages[$n] $n }
    walk $script:Side 'side'
    return $map
}
$script:PagesBuilt = @('Home', 'Settings', 'Modules', 'Presets', 'Crosshair', 'Overlays', 'Game')
function Start-Window {
    Initialize-ProductSettings
    Initialize-GameProfiles
    Initialize-ShippedPresets '1440x1080'
    $script:Cur = if ($script:Store.working) { ConvertTo-Profile $script:Store.working } else { ConvertTo-Profile (@(Get-Presets)[0]) }
    Set-AppAccent $script:Store.settings.accent
    Initialize-DeferredSave
    $script:Store.settings.launchAfter = $false
    Build-MainWindow
    Refresh-PresetList; Sync-UiFromProfile
    $script:Form.Show(); Pump 100
}
function Open-Pages { foreach ($n in $script:PagesBuilt) { Show-Page $n; Pump 30 }; Show-Page 'Home'; Pump 30 }
function Show-EditorShot([string]$Name) {
    if (-not $Shots) { return }
    $y = $u.SEditor.Parent.Top - $u.SPage.AutoScrollPosition.Y + $u.SEditor.Top - 60; $u.SPage.AutoScrollPosition = New-Object Drawing.Point(0, [Math]::Max(0, $y)); Pump 100
    Save-Shot $Name
}
function Save-Shot([string]$Name) {
    if (-not $Shots) { return }
    New-Item -ItemType Directory -Force $Shots | Out-Null
    Update-Ui; Pump 250
    Save-FormShot $Shots $Name; Pump 450; Save-FormShot $Shots $Name   # twice: a selector slides from its first paint
}

# looks used below: Lime, Cherry blossom (the built-ins), a dark own one, gradients on every area, light gradients
function Get-TestLooks {
    @(@(Get-BuiltInPalettes)) + @(
        @{ A = '#FF4438'; B = ''; C = ''; Bg = '#2B2D31'; Text = '#F4F4F2'; Theme = ''; X = '' },
        @{ A = '#FF9EC0'; B = '#6AE3FF'; C = ''; Bg = '#141028'; Text = '#F2F4F8'; Theme = ''; X = 'accent=@90;bg=#141028,#3A1040@45;side=#0A2A33,#101018@90;panel=#2A2450,#402040@0;title=#FFE08A,#FF7AB0@0' },
        @{ A = '#2B6BFF'; B = '#8A3CE0'; C = ''; Bg = '#FFF6E8'; Text = '#221A12'; Theme = ''; X = 'accent=@0;bg=#FFF6E8,#E4F0FF,#F6E6FF@135;side=#2A14B8,#8A1060@90;panel=#FFE3C2,#FFD6E4@45;title=#1B3FB0,#7A1E86@0' })
}

try {
    if ($Dump) {
        $p = @(Get-TestLooks)[$Look]
        $s = $script:Store.settings
        $s.accent = $p.A; $s.accent2 = $p.B; $s.accent3 = $p.C; $s.bgColor = $p.Bg; $s.textColor = $p.Text; $s.themeAreas = $p.X
        if ($p.Bg) { $s.theme = $(if (Test-LightColor (ConvertTo-ThemeColor $p.Bg)) { 'light' } else { 'dark' }) }
        Start-Window; Open-Pages
        $m = Get-ColourMap
        [IO.File]::WriteAllLines($Dump, [string[]]@($m.Keys | ForEach-Object { "$_`t$($m[$_])" }))
    } else {
        Start-Window; Open-Pages
        $u = $script:UI; $f = $script:Form
        $first = Get-ColourMap
        T 'palettes: Lime and Cherry blossom, nothing saved yet' ((@(Get-ThemePalettes | ForEach-Object { $_.Name }) -join ',') -eq 'Lime,Cherry blossom' -and @(Get-ThemePalettes | Where-Object { -not $_.BuiltIn }).Count -eq 0)
        $stateBefore = ($script:Store.state | ConvertTo-Json -Compress -Depth 5) + ($script:Cur | ConvertTo-Json -Compress -Depth 8)

        Write-Host 'preview, cancel' -ForegroundColor Cyan
        $saved = ($script:Store.settings | ConvertTo-Json -Compress -Depth 6)
        Set-AppTheme -Accent '#FF4438' -Background '#2B2D31' -Text '#F4F4F2'
        T 'a preview changes the window' ($f.Controls.Count -gt 0 -and [Th]::Bg.ToArgb() -eq (ConvertTo-ThemeColor '#2B2D31').ToArgb() -and $script:Content.BackColor.ToArgb() -eq [Th]::Bg.ToArgb())
        T 'a preview saves nothing' (($script:Store.settings | ConvertTo-Json -Compress -Depth 6) -ceq $saved)
        Restore-AppTheme
        $back = Get-ColourMap
        $diff = @($first.Keys | Where-Object { $first[$_] -ne $back[$_] })
        T "cancel: every control has its colours back ($($diff.Count) differ $(@($diff | Select-Object -First 4) -join ' '))" ($diff.Count -eq 0)

        Write-Host 'live change = built that way' -ForegroundColor Cyan
        Save-Shot 'Settings-0-lime'
        foreach ($n in 2, 3, 4) {   # a dark own look and two gradient looks, each reached through Cherry blossom
            Use-ThemePalette (@(Get-TestLooks)[1]) -Save
            Use-ThemePalette (@(Get-TestLooks)[$n]) -Save
            $live = Get-ColourMap
            $file = Join-Path $data "fresh-$n.txt"
            $pr = Start-Process powershell.exe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', ('"{0}"' -f $PSCommandPath), '-Dump', ('"{0}"' -f $file), '-Look', $n) -WindowStyle Hidden -Wait -PassThru
            $env:TRYHARD_DATA = $data
            $fresh = @{}; if (Test-Path $file) { foreach ($l in [IO.File]::ReadAllLines($file)) { $k, $v = $l -split "`t"; $fresh[$k] = $v } }
            $both = @($live.Keys | Where-Object { $fresh.ContainsKey($_) })
            $diff = @($both | Where-Object { $live[$_] -ne $fresh[$_] })
            foreach ($d in @($diff | Select-Object -First 12)) { Write-Host "       $d live $($live[$d]) fresh $($fresh[$d])" -ForegroundColor DarkYellow }
            T "palette $n : $($both.Count) controls compared, $($diff.Count) differ from a window built in these colours" ($both.Count -gt 200 -and $diff.Count -eq 0)
        }

        Write-Host 'dark / light and the Settings controls' -ForegroundColor Cyan
        Show-Page 'Settings'; Pump 50
        Set-SettingsDarkLight 'light'
        T 'light: the window is light at once, custom colours cleared' ([Th]::Light -and -not [Th]::Custom -and $script:Content.BackColor.ToArgb() -eq [Th]::Bg.ToArgb() -and $script:Store.settings.bgColor -eq '' -and $script:Store.settings.theme -eq 'light')
        Save-Shot 'Settings-1-light'
        Set-SettingsDarkLight 'dark'
        T 'dark again' (-not [Th]::Light -and $script:Content.BackColor.ToArgb() -eq [Drawing.Color]::FromArgb(16, 17, 16).ToArgb())
        T 'no restart row left' (-not $u.SLookRestart -and -not $u.SLookNote)
        Reset-SettingsColours
        Set-SettingsMore $true; Pump 20   # Custom colours is under More options
        $ed = $u.SEditor; $sw3 = $ed.Tag.Swatches
        T 'simple editor: Accent / Background only, no gradient choices, Advanced folded' ($ed.Tag.AreaSegS.Visible -and -not $ed.Tag.AreaSeg.Visible -and -not $ed.Tag.KindSeg.Visible -and -not $ed.Tag.DirSeg.Visible -and -not (Get-UiFold 'themeadv'))
        Show-EditorShot 'Settings-1a-simple'
        $h0 = $ed.Height; Set-UiFold 'themeadv' $true; & $ed.Tag.Fold.Tag.After $true
        T 'Advanced opens: all six parts, gradient choices, taller, remembered' ($ed.Tag.AreaSeg.Visible -and -not $ed.Tag.AreaSegS.Visible -and $ed.Height -gt $h0 -and (Get-UiFold 'themeadv'))
        Show-EditorShot 'Settings-1a2-advanced'
        Set-ThemeEditorKind $ed 2
        T 'accent, three colours: two stops saved, three swatches' ($script:Store.settings.accent2 -and $script:Store.settings.accent3 -and [Th]::Gradient -and $sw3[1].Visible -and $sw3[2].Visible -and $ed.Tag.DirSeg.Visible)
        Set-ThemeEditorKind $ed 1
        T 'two colours: one stop' ($script:Store.settings.accent2 -and -not $script:Store.settings.accent3 -and $sw3[1].Visible -and -not $sw3[2].Visible)
        Set-ThemeEditorColour $ed 1 ([Drawing.Color]::FromArgb(255, 80, 200))
        Set-ThemeEditorDirection $ed 1
        T 'accent colour and direction saved' ($script:Store.settings.accent2 -eq '#FF50C8' -and $script:Store.settings.themeAreas -eq 'accent=@90' -and [Areas]::AccentAngle -eq 90)
        $ed.Tag.Area = 'bg'; Set-ThemeEditorColour $ed 0 ([Drawing.Color]::FromArgb(20, 16, 40))
        T 'own background saved and shown' ($script:Store.settings.bgColor -eq '#141028' -and [Th]::Bg.ToArgb() -eq (ConvertTo-ThemeColor '#141028').ToArgb())
        $ed.Tag.Area = 'text'; Set-ThemeEditorColour $ed 0 ([Drawing.Color]::FromArgb(30, 20, 45))
        T 'unreadable text is corrected' ([Th]::Contrast([Th]::Bg, [Th]::Text) -ge 4.5 -and $script:Store.settings.textColor -ne '#1E142D' -and $script:ThemeAdjusted)
        T 'text area: one colour only' (-not $ed.Tag.KindSeg.Visible -and -not $ed.Tag.DirSeg.Visible)

        Write-Host 'a gradient on every area' -ForegroundColor Cyan
        foreach ($area in 'bg', 'side', 'panel', 'title') { $ed.Tag.Area = $area; Sync-ThemeEditor $ed; Set-ThemeEditorKind $ed 1 }
        $map = ConvertTo-ThemeAreaMap $script:Store.settings.themeAreas
        T "all saved ($($script:Store.settings.themeAreas))" ($map.accent -and $map.bg -and $map.side -and $map.panel -and $map.title)
        T 'and painted' ([Areas]::Bg -and [Areas]::Side -and [Areas]::Panel -and [Areas]::Title)
        $ed.Tag.Area = 'panel'; Set-ThemeEditorColour $ed 1 ([Drawing.Color]::White)
        $cols = [Drawing.Color[]]@((ConvertTo-ThemeAreaMap $script:Store.settings.themeAreas).panel.C | ForEach-Object { ConvertTo-ThemeColor $_ })
        T 'panel colours the text cannot be read on are pulled away from it' ($script:ThemeAdjusted -and [Th]::WorstContrast([Th]::Text, $cols) -ge 4.4)
        Show-EditorShot 'Settings-1b-areas'
        $ed.Tag.Area = 'side'; Sync-ThemeEditor $ed; Reset-ThemeEditorArea $ed
        T 'one area back to the theme colour' (-not (ConvertTo-ThemeAreaMap $script:Store.settings.themeAreas).side -and -not [Areas]::Side -and -not $ed.Tag.Reset.Visible)
        Set-SettingsDarkLight 'dark'
        $map = ConvertTo-ThemeAreaMap $script:Store.settings.themeAreas
        T 'Dark / Light drops surface colours, keeps accent and titles' (-not $map.bg -and -not $map.panel -and $map.title -and $map.accent -and $script:Store.settings.bgColor -eq '')
        Reset-SettingsColours
        T 'Reset clears every area' ($script:Store.settings.themeAreas -eq '' -and -not [Areas]::Bg -and -not [Areas]::Title)
        $ed.Tag.Area = 'bg'; Set-ThemeEditorColour $ed 0 ([Drawing.Color]::FromArgb(20, 16, 40))

        Write-Host 'the colour picker previews live' -ForegroundColor Cyan
        foreach ($answer in 'Cancel', 'OK') {
            $script:Seen = $null; $script:Answer = $answer
            $before = $script:Store.settings.bgColor
            $drive = New-Object Windows.Forms.Timer; $drive.Interval = 150; $script:Phase = 0
            $drive.Add_Tick({
                $d = @([Windows.Forms.Application]::OpenForms | Where-Object { $_ -is [ColorPick] })[0]; if (-not $d) { return }
                if ($script:Phase -eq 0) { $d.Value = [Drawing.Color]::FromArgb(40, 70, 50); $script:Phase = 1; return }
                if ($script:Phase -lt 5) { $script:Phase++; if ([Th]::Bg.ToArgb() -eq [Drawing.Color]::FromArgb(40, 70, 50).ToArgb()) { $script:Phase = 9 } else { return } }   # the app follows once the colour has stopped moving (350 ms)
                $script:Seen = @([Th]::Bg.ToArgb(), [string]$script:Store.settings.bgColor)
                $d.DialogResult = $script:Answer; $this.Stop()
            })
            $u.SEditor.Tag.Area = 'bg'; $drive.Start(); Select-ThemeEditorColour $u.SEditor 0; $drive.Dispose()
            $green = [Drawing.Color]::FromArgb(40, 70, 50).ToArgb()
            T "while picking: shown on the app, not saved ($answer)" ($script:Seen -and $script:Seen[0] -eq $green -and $script:Seen[1] -eq $before)
            if ($answer -eq 'Cancel') { T 'Cancel: the old colours are back' ([Th]::Bg.ToArgb() -ne $green -and $script:Store.settings.bgColor -eq $before) }
            else { T 'OK: saved' ([Th]::Bg.ToArgb() -eq $green -and $script:Store.settings.bgColor -eq '#284632') }
        }

        # The theme creator (Settings > Create a theme): the same picker, the same 350 ms wait, but only ever a preview until Save theme.
        Write-Host 'the theme creator previews live and saves nothing until Save theme' -ForegroundColor Cyan
        Open-SettingsCreator; Pump 50
        T 'creator: open, named for the player, shows the colours on screen' ($u.SCreatorOpen -and $u.SCreator.Tag.Name.Text -eq 'My theme 1' -and $u.SCreator.Tag.Swatches[1].Value.ToArgb() -eq [Th]::Bg.ToArgb() -and -not $u.SCreator.Tag.Swatches[2].Visible)
        Set-ThemeCreatorStyle $u.SCreator 'light'; Pump 20
        T 'creator: Light = a light window at once (preview), the segment follows, not saved' ([Th]::Light -and $u.SCreator.Tag.Style.SelectedIndex -eq 1 -and $script:Store.settings.theme -ne 'light')
        Set-ThemeCreatorStyle $u.SCreator 'dark'; Pump 20
        foreach ($answer in 'Cancel', 'OK') {
            $script:Seen = $null; $script:Answer = $answer
            $before = $script:Store.settings.bgColor; $bgBefore = [Th]::Bg.ToArgb()
            $drive = New-Object Windows.Forms.Timer; $drive.Interval = 150; $script:Phase = 0
            $drive.Add_Tick({
                $d = @([Windows.Forms.Application]::OpenForms | Where-Object { $_ -is [ColorPick] })[0]; if (-not $d) { return }
                if ($script:Phase -eq 0) { $d.Value = [Drawing.Color]::FromArgb(40, 70, 50); $script:Phase = 1; return }
                if ($script:Phase -lt 5) { $script:Phase++; if ([Th]::Bg.ToArgb() -eq [Drawing.Color]::FromArgb(40, 70, 50).ToArgb()) { $script:Phase = 9 } else { return } }   # the window follows once the colour has stopped moving (350 ms)
                $script:Seen = @([Th]::Bg.ToArgb(), [string]$script:Store.settings.bgColor)
                $d.DialogResult = $script:Answer; $this.Stop()
            })
            $drive.Start(); Select-ThemeCreatorColour $u.SCreator 1; $drive.Dispose()
            $green = [Drawing.Color]::FromArgb(40, 70, 50).ToArgb()
            T "creator: while picking the background the window follows, nothing is saved ($answer)" ($script:Seen -and $script:Seen[0] -eq $green -and $script:Seen[1] -eq $before)
            if ($answer -eq 'Cancel') { T 'creator: Cancel = the colours before the picker' ([Th]::Bg.ToArgb() -eq $bgBefore -and $u.SCreator.Tag.Swatches[1].Value.ToArgb() -ne $green) }
            else { T 'creator: OK = previewed on the window and the swatch, still not saved' ([Th]::Bg.ToArgb() -eq $green -and $u.SCreator.Tag.Swatches[1].Value.ToArgb() -eq $green -and $script:Store.settings.bgColor -eq $before -and $script:ThemePreview) }
        }
        Set-ThemeCreatorBlend $u.SCreator $true; Pump 20
        T 'creator: blend on = a second colour in the main colour (preview)' ($script:ThemePreview.B -and $u.SCreator.Tag.Swatches[2].Visible -and -not $script:Store.settings.accent2)
        Set-ThemeCreatorBlend $u.SCreator $false; Pump 20
        T 'creator: blend off = solid main colour again' (-not $script:ThemePreview.B -and -not $u.SCreator.Tag.Swatches[2].Visible)
        $u.SCreator.Tag.Name.Text = 'Picker theme'
        T 'creator: Save theme keeps the colours shown and uses them' ((Invoke-SettingsCreatorSave) -and @(Get-UserThemes).Count -eq 1 -and @(Get-UserThemes)[0].name -eq 'Picker theme' -and @(Get-UserThemes)[0].bg -eq '#284632' -and $script:Store.settings.bgColor -eq '#284632' -and -not $script:ThemePreview -and -not $u.SCreatorOpen)
        [void](Remove-UserTheme 'Picker theme')

        # The owner's report (2026-12-09): picking a colour with a gradient theme "crashed" the app and left it blocked. The window is
        # moved to an on-screen position (the compositor keeps it cloaked: nothing shows) so the dim layer and the opening sweep run
        # as for a player; a gradient theme on every area; the mouse dragged on the square and the hue strip.
        Write-Host 'the colour picker under a gradient theme, window on screen (regression)' -ForegroundColor Cyan
        Use-ThemePalette (@(Get-TestLooks)[3]) -Save
        $f.Location = New-Object Drawing.Point 200, 100; Pump 100
        $mt = @{}; foreach ($m in [Windows.Forms.Control].GetMethods('NonPublic,Instance')) { if ($m.Name -in 'OnMouseDown', 'OnMouseMove', 'OnMouseUp') { $mt[$m.Name] = $m } }
        function Send-Mouse($d, [string]$Name, [int]$X, [int]$Y) { [void]$mt[$Name].Invoke($d, [object[]]@([Windows.Forms.MouseEventArgs]::new([Windows.Forms.MouseButtons]::Left, 1, $X, $Y, 0))) }
        $script:Errs = New-Object Collections.Generic.List[string]
        [Windows.Forms.Application]::add_ThreadException({ param($s, $e) $script:Errs.Add($e.Exception.Message) })
        foreach ($area in 'accent', 'bg', 'side', 'panel', 'title', 'text') {
            foreach ($answer in 'Cancel', 'OK') {
                $u.SEditor.Tag.Area = $area; Sync-ThemeEditor $u.SEditor
                $keep = Get-CurrentTheme; $savedNow = ($script:Store.settings | ConvertTo-Json -Compress -Depth 6)
                $script:Facts = @{}; $script:Answer = $answer; $script:N = 0; $script:Applied = 0; $script:Clock = [Diagnostics.Stopwatch]::StartNew(); $script:Moves = 0
                $drive = New-Object Windows.Forms.Timer; $drive.Interval = 16
                $drive.Add_Tick({
                    try {
                        $d = @([Windows.Forms.Application]::OpenForms | Where-Object { $_ -is [ColorPick] })[0]; if (-not $d) { return }
                        $script:N++
                        if ($script:Clock.ElapsedMilliseconds -gt 12000) { $script:Facts.Stuck = $true; $d.DialogResult = 'Cancel'; $this.Stop(); return }   # never hang the run
                        if ($script:N -eq 3) {
                            $script:Facts.Dim = @([Windows.Forms.Application]::OpenForms | Where-Object { $_ -is [DimLayer] }).Count
                            $script:Facts.OnScreen = ($d.Left -gt -10000)
                        }
                        if ($script:Clock.ElapsedMilliseconds -lt 1300) { return }   # the opening sweep (300 ms) and its guard (900 ms) are over
                        if (-not $script:Facts.Region) { $g = $d.CreateGraphics(); $script:Facts.Region = $d.Region.GetBounds($g); $g.Dispose(); $script:Facts.Step = 0 }
                        $i = $script:Facts.Step++
                        if ($i -lt 40) { if ($i -eq 0) { Send-Mouse $d OnMouseDown 100 100 } else { Send-Mouse $d OnMouseMove (30 + $i * 5) (70 + $i * 3) }; $script:Moves++ }
                        elseif ($i -eq 40) { Send-Mouse $d OnMouseUp 230 190; Send-Mouse $d OnMouseDown 60 262 }
                        elseif ($i -lt 70) { Send-Mouse $d OnMouseMove (30 + ($i - 40) * 6) 262; $script:Moves++ }
                        elseif ($i -eq 70) { Send-Mouse $d OnMouseUp 200 262 }
                        elseif ($i -eq 72) { $d.GetType().GetField('hex', 'NonPublic,Instance').GetValue($d).Text = '#336699' }
                        elseif ($i -ge 74) { $script:Facts.Live = [bool]$script:ThemeLiveLight; $d.DialogResult = $script:Answer; $this.Stop() }
                    } catch { $script:Facts.Driver = $_.Exception.Message }
                })
                $drive.Start(); Select-ThemeEditorColour $u.SEditor 0; $drive.Dispose()
                $left = @([Windows.Forms.Application]::OpenForms | Where-Object { $_ -is [ColorPick] -or $_ -is [DimLayer] }).Count
                T "$area/$answer : opened on screen with the dim layer, closed with nothing left open ($left), not stuck" ($script:Facts.OnScreen -and $script:Facts.Dim -eq 1 -and $left -eq 0 -and -not $script:Facts.Stuck -and -not $script:Facts.Driver)
                T "$area/$answer : the card was whole after the opening sweep ($($script:Facts.Region)), $($script:Moves) mouse moves followed" ($script:Facts.Region.Width -ge 459 -and $script:Facts.Region.Height -ge 371 -and $script:Moves -ge 60)
                T "$area/$answer : the preview is light while open, full again after" ($script:Facts.Live -and -not $script:ThemeLiveLight)
                if ($answer -eq 'Cancel') { T "$area/Cancel : the look before the picker is back, nothing saved" ((Test-SameTheme (Get-CurrentTheme) $keep) -and ($script:Store.settings | ConvertTo-Json -Compress -Depth 6) -ceq $savedNow) }
                else { T "$area/OK : the colour was kept" (-not (Test-SameTheme (Get-CurrentTheme) $keep) -or $area -eq 'text') }
            }
        }
        T "no exception reached the message loop ($(@($script:Errs) -join '; '))" ($script:Errs.Count -eq 0)

        Write-Host 'the picker survives a failing preview, a main window that closes, and a throwing callback' -ForegroundColor Cyan
        $dlg = New-Object ColorPick ([Drawing.Color]::Red), $null, $false
        $dlg.Changed = [Action[Drawing.Color]] { param($c) throw 'boom' }
        $threw = $false; try { $dlg.Value = [Drawing.Color]::Blue } catch { $threw = $true }
        T 'a throwing preview callback does not escape the picker' (-not $threw)
        $dlg.Dispose()
        $d2 = New-Object Windows.Forms.Timer; $d2.Interval = 300
        $d2.Add_Tick({ $this.Stop(); $w = $script:Form; $x = @([Windows.Forms.Application]::OpenForms | Where-Object { $_ -is [ColorPick] })[0]; $script:Facts.Open = [bool]$x; $script:Facts.Owner = if ($x) { [string]$x.Owner } else { 'no dialog' }; if ($x) { try { $x.Owner.GetType().GetMethod('OnFormClosed', [Reflection.BindingFlags]'NonPublic,Instance').Invoke($x.Owner, [object[]]@([Windows.Forms.FormClosedEventArgs]::new([Windows.Forms.CloseReason]::UserClosing))) } catch { $script:Facts.Err = $_.Exception.Message } } })
        $script:Facts = @{}; $d2.Start()
        $wd = New-Object Windows.Forms.Timer; $wd.Interval = 8000; $wd.Add_Tick({ $this.Stop(); $x = @([Windows.Forms.Application]::OpenForms | Where-Object { $_ -is [ColorPick] })[0]; if ($x) { $script:Facts.Hung = $true; $x.DialogResult = 'Cancel' } }); $wd.Start()
        $ans = [ColorPick]::Pick($f, [Drawing.Color]::Red, $null, $false)
        $d2.Dispose(); $wd.Dispose()
        T "the main window closing while the picker is open closes the picker (nothing left blocked; open=$($script:Facts.Open) hung=$($script:Facts.Hung) ans=$ans owner=$($script:Facts.Owner) err=$($script:Facts.Err))" ($script:Facts.Open -and -not $script:Facts.Hung -and $null -eq $ans)
        $f.Location = New-Object Drawing.Point -32000, -32000; Pump 50

        $ed = $u.SEditor
        $ed.Tag.Area = 'accent'; Set-ThemeEditorKind $ed 1; Set-ThemeEditorColour $ed 1 ([Drawing.Color]::FromArgb(255, 80, 200))
        $ed.Tag.Area = 'bg'; Set-ThemeEditorColour $ed 0 ([Drawing.Color]::FromArgb(20, 16, 40)); Set-ThemeEditorKind $ed 1
        $ed.Tag.Area = 'side'; Sync-ThemeEditor $ed; Set-ThemeEditorKind $ed 1
        $areas = [string]$script:Store.settings.themeAreas

        Write-Host 'own themes' -ForegroundColor Cyan
        $n0 = @($u.SPalettes).Count
        Invoke-SettingsSaveTheme 'Night grape'
        T 'saved: listed after the built-ins, one more tile, selected' (@(Get-ThemePalettes).Count -eq 3 -and @(Get-ThemePalettes)[2].Name -eq 'Night grape' -and @($u.SPalettes).Count -eq $n0 + 1 -and @($u.SPalettes)[2].Selected -and @($u.SPalettes)[2].Removable -and -not @($u.SPalettes)[0].Removable)
        T 'same name overwrites' ((Save-UserTheme 'night GRAPE').Ok -and @(Get-UserThemes).Count -eq 1)
        T 'refused: empty name, built-in name' (-not (Save-UserTheme '   ').Ok -and -not (Save-UserTheme 'Lime').Ok -and @(Get-UserThemes).Count -eq 1)
        Save-Shot 'Settings-2-own'
        Reset-SettingsColours
        Select-SettingsPalette 2
        T 'picked again: its colours and gradients are back' ($script:Store.settings.bgColor -eq '#141028' -and $script:Store.settings.accent2 -eq '#FF50C8' -and $areas -and $script:Store.settings.themeAreas -eq $areas)
        Flush-StoreSave; Save-Store; Flush-StoreSave; Import-Store
        T 'persisted' (@(Get-UserThemes).Count -eq 1 -and @(Get-UserThemes)[0].bg -eq '#141028' -and @(Get-UserThemes)[0].areas -eq $areas -and $script:Store.settings.themeAreas -eq $areas)
        T 'a built-in cannot be removed' (-not (Remove-UserTheme 'Lime') -and @(Get-ThemePalettes).Count -eq 3)
        Invoke-SettingsDeleteTheme 'night grape'
        T 'deleted: tile gone, colours on screen stay' (@(Get-ThemePalettes).Count -eq 2 -and @($u.SPalettes).Count -eq 2 -and $script:Store.settings.bgColor -eq '#141028')
        $bad = @(
            [pscustomobject]@{ name = 'ok'; accent = '#112233'; accent2 = ''; accent3 = ''; bg = ''; text = '' },
            [pscustomobject]@{ name = 'OK'; accent = '#112233' },
            [pscustomobject]@{ name = ''; accent = '#112233' },
            [pscustomobject]@{ name = ('x' * 40); accent = '#112233' },
            [pscustomobject]@{ name = 'inj'; accent = '$(calc)' },
            [pscustomobject]@{ name = 'bg'; accent = 'Lime'; bg = 'red' },
            'junk', 5, $null)
        $got = ConvertTo-BackupSettingValue 'userThemes' $bad @()
        T "backup import keeps only valid themes ($(@($got | ForEach-Object { $_.name }) -join ','))" ($got.Count -eq 1 -and $got[0].name -eq 'ok')
        $many = ConvertTo-BackupSettingValue 'userThemes' @(1..40 | ForEach-Object { [pscustomobject]@{ name = "t$_"; accent = 'Lime' } }) @()
        T "backup import caps the list ($($many.Count))" ($many.Count -eq 24)
        T 'backup import: colour areas are rebuilt, junk dropped' ((ConvertTo-BackupSettingValue 'themeAreas' 'title=#112233,#445566@0;bg=#000000@45;x=$(calc);side=red@0;panel=#abcdef@7;accent=@90' @()) -ceq 'accent=@90;title=#112233,#445566@0')
        $old = New-DefaultSettings; $old.accent = '#6AE3FF'; $old.accent2 = '#2B6BFF'; $old.accent3 = '#2A14B8'; $old.bgColor = '#040714'; $old.textColor = '#F2F4F8'
        Save-RetiredTheme $old; Save-RetiredTheme $old
        T 'a removed built-in in use is kept as an own theme, once' (@($old.userThemes).Count -eq 1 -and @($old.userThemes)[0].name -eq 'Ultramarine' -and $old.bgColor -eq '#040714' -and $old.themesVersion -eq 1)
        $fresh = New-DefaultSettings; Save-RetiredTheme $fresh
        T 'a default profile gets no extra theme' (@($fresh.userThemes | Where-Object { $_ }).Count -eq 0)
        T 'default settings declare userThemes' ($null -ne (New-DefaultSettings).PSObject.Properties['userThemes'])

        Write-Host 'nothing else moved; speed; the fade' -ForegroundColor Cyan
        $stateAfter = ($script:Store.state | ConvertTo-Json -Compress -Depth 5) + ($script:Cur | ConvertTo-Json -Compress -Depth 8)
        T 'Active state and the working preset are untouched' ($stateAfter -ceq $stateBefore)
        $sw = [Diagnostics.Stopwatch]::StartNew()
        foreach ($i in 1..6) { Use-ThemePalette (@(Get-TestLooks)[$i % 5]); Pump }
        $ms = [int]($sw.ElapsedMilliseconds / 6)
        T "one theme change takes $ms ms with $((Get-ColourMap).Count) controls" ($ms -lt 600)
        Restore-AppTheme
        [ThemeFade]::Force = $true
        [Th]::LowFx = $true
        Set-AppTheme -Accent '#FF4438' -Animate
        T 'Performance mode: no fade' (-not [ThemeFade]::Running)
        [Th]::LowFx = $false
        if ([HeroPanel]::AnimationsOn) {
            [FrameClock]::Current.Measure()
            Set-AppTheme -Accent '#6AE3FF' -Background '#040714' -Animate
            $ran = [ThemeFade]::Running
            Set-AppTheme -Accent '#FF9EC0' -Background '#FFF4F7' -Text '#3A1426' -Animate   # picked again mid-fade
            $sw = [Diagnostics.Stopwatch]::StartNew(); while ([ThemeFade]::Running -and $sw.ElapsedMilliseconds -lt 3000) { Pump 5 }
            T "animated: a cover fades out and is gone after $($sw.ElapsedMilliseconds) ms ($([FrameClock]::Current.Report()))" ($ran -and -not [ThemeFade]::Running)
        } else { Write-Host '  skip animations are off in Windows' }
        [ThemeFade]::Force = $false
        Restore-AppTheme
        if ($Shots) {
            $names = 'lime', 'cherry', 'dark', 'gradients', 'lightgradients'
            foreach ($i in 0..4) {
                Use-ThemePalette (@(Get-TestLooks)[$i]) -Save
                Show-Page 'Home'; Save-Shot "Home-$($names[$i])"
                Show-Page 'Settings'; $u.SPage.AutoScrollPosition = New-Object Drawing.Point 0, 360; Save-Shot "Settings-$($names[$i])"
                Show-Page 'Modules'; Save-Shot "Modules-$($names[$i])"
            }
            Set-SettingsDarkLight 'light'; Use-ThemePalette (@(Get-TestLooks)[0]) -Save; Show-Page 'Home'; Save-Shot 'Home-light'
            Use-ThemePalette (@(Get-TestLooks)[3]) -Save; [void](Save-UserTheme 'Night grape')
            Use-ThemePalette (@(Get-TestLooks)[4]) -Save; [void](Save-UserTheme 'Soft paper')
            Show-Page 'Settings'; $u.SPage.AutoScrollPosition = New-Object Drawing.Point 0, 500; Save-Shot 'Settings-themes'
        }
    }
} catch {
    $script:Fail++; Write-Host "  FAIL exception: $($_.Exception.Message) $($_.InvocationInfo.PositionMessage) $($_.ScriptStackTrace)" -ForegroundColor Red
} finally {
    try { Flush-StoreSave } catch { }
    try { [void](Close-AllOverlayWindows) } catch { }
    try { $script:Quitting = $true; if ($script:UI.Tray) { $script:UI.Tray.Visible = $false; $script:UI.Tray.Dispose() }; if ($script:Form -and -not $script:Form.IsDisposed) { $script:Form.Close() } } catch { }
    Remove-Item $data -Recurse -Force -ErrorAction SilentlyContinue
}
if ($Dump) { exit $(if ($script:Fail) { 1 } else { 0 }) }
Write-Host "theme tests: $($script:Pass) passed, $($script:Fail) failed"
exit $(if ($script:Fail) { 1 } else { 0 })
