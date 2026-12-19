# Presets editor (WP3): tabs, requested tab, editing a preset that is not selected never applies it, stretchMode per preset,
# part switches, contrast above 150 %, formats, Read from Fortnite into a preset, no overlap inside the tab cards.
# Real window off-screen, never activated; fake display (the real screen is never read or changed), temp data, temp ini.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -STA -File tests\PresetEditorTests.ps1   (exit code 0 = all passed)
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'   # English UI text in this test process (docs\I18N-PLAN.md)
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { Write-Host 'Run with -STA'; exit 2 }

$data = Join-Path ([IO.Path]::GetTempPath()) ('fastconfig-preseted-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$binCache = Join-Path ([IO.Path]::GetTempPath()) 'fastconfig-click-bin'
New-Item -ItemType Directory -Force $data | Out-Null
if (Test-Path $binCache) { Copy-Item $binCache (Join-Path $data 'bin') -Recurse -Force }
$env:TRYHARD_DATA = $data
$script:Root = Split-Path $PSScriptRoot -Parent
foreach ($f in 'Paths', 'Logger', 'Profile', 'Overlays', 'Decor', 'NowPlaying', 'Storage', 'NetChoice', 'Games', 'Modules', 'IniFile', 'FortniteRestore', 'ScreenMode', 'TryhardService', 'CrossLib', 'Share', 'CrossExtras', 'Macros', 'Performance', 'Optimize', 'Boost', 'BoostModules', 'SplitModules', 'Session', 'GameProfiles', 'History', 'Recovery', 'PadDrift', 'DriftFix', 'ExtraTools', 'Backup', 'Rainbow') {
    $p = Join-Path $script:Root "src\core\$f.ps1"; if (-not (Test-Path -LiteralPath $p)) { $p = Join-Path $script:Root "src\v2\core\$f.ps1" }; . $p
}
$iniDir = Join-Path $data 'fn\Config\WindowsClient'; New-Item -ItemType Directory -Force $iniDir | Out-Null
$script:App.IniPath = Join-Path $iniDir 'GameUserSettings.ini'   # a temp file, never the real game file
. (Join-Path $script:Root 'src\native\Loader.ps1')
Import-Native
[Th]::LoadFonts((Join-Path $script:Root 'assets\fonts'))
Import-Store
foreach ($f in 'Product', 'NetPage', 'UiKit', 'Actions', 'MainWindow', 'Pages', 'SettingsPage', 'BackupPage', 'PresetEditorPage', 'PcCheckPage', 'SensitivityPage', 'CrosshairPage', 'OverlaysPage', 'OverlayEditorPage', 'SharePage', 'CrossExtrasPage', 'DecorPage', 'NowPlayingPage', 'MacrosPage', 'PerfPage', 'StatsPage', 'OptimizePage', 'BoostPage', 'BoostModulePage', 'SplitModulePage', 'ControllerPage', 'SticksPage', 'ExtraToolsPage', 'QuickMenu', 'Hotkeys', 'SessionPage', 'GamesPage', 'HistoryPage', 'Streamer', 'FirstRun', 'ModulesPage', 'LaunchPage') {
    $p = Join-Path $script:Root "src\app\$f.ps1"; if (-not (Test-Path $p)) { $p = Join-Path $script:Root "src\v2\app\$f.ps1" }; if (Test-Path $p) { . $p }
}
$script:Headless = $true
# Safety: a fake display (modes, native, set, gamma); nothing reaches the real screen.
$script:Calls = New-Object Collections.ArrayList
$script:FD = @{ Cur = @(1920, 1080, 144); Modes = @(@(1920, 1080, 144), @(1920, 1080, 60), @(1680, 1050, 60), @(1600, 900, 60), @(1440, 1080, 60), @(1280, 1024, 60), @(1280, 960, 60), @(1024, 768, 60)) }
$script:DisplayIO = @{
    Monitors = { @([pscustomobject]@{ Name = '\\.\DISPLAY1'; Primary = $true; Label = 'Fake' }) }
    Modes    = { param($Dev) foreach ($m in $script:FD.Modes) { [pscustomobject]@{ W = $m[0]; H = $m[1]; Hz = $m[2] } } }
    Current  = { param($Dev) $script:FD.Cur }
    Native   = { param($Dev) @(1920, 1080, 144) }
    Set      = { param($Dev, $W, $H, $Hz, $Fo) [void]$script:Calls.Add("set ${W}x${H} fo$Fo"); $script:FD.Cur = @($W, $H, 60); 0 }
    Restore  = { param($Dev) [void]$script:Calls.Add('restore'); $script:FD.Cur = @(1920, 1080, 144); 0 }
    Gamma    = { param($Dev, $Bri, $Con, $Gam) [void]$script:Calls.Add('gamma'); $true }
    GammaDistance = { param($Dev) 0 }
}
function Invoke-GfxApply { [void]$script:Calls.Add('gfx'); [pscustomobject]@{ Ok = $true; Changed = 0; Message = 'stub' } }
function Start-RestoreWatcher { $true }
function Test-FortniteRunning { $false }
function Get-PerfSample { [pscustomobject]@{ Cpu = 10; Gpu = 20; Ram = 30 } }

$script:Pass = 0; $script:Fail = 0
function T([string]$Name, $Cond) { if ($Cond) { $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor Green } else { $script:Fail++; Write-Host "  FAIL $Name" -ForegroundColor Red } }
function Pump([int]$Ms = 0) { [Windows.Forms.Application]::DoEvents(); if ($Ms) { Start-Sleep -Milliseconds $Ms; [Windows.Forms.Application]::DoEvents() } }
function Get-PresetByName([string]$N) { @(Get-Presets | Where-Object { [string]$_.name -eq $N }) | Select-Object -First 1 }
# Visible children of a card whose rectangles overlap (labels excepted when empty).
function Get-Overlaps($Card) {
    $c = @($Card.Controls | Where-Object { $_.Visible -and -not ($_ -is [Windows.Forms.Label] -and -not $_.Text) -and -not ($_ -is [Windows.Forms.Label] -and $_.Height -le 1) })
    $out = @()
    for ($i = 0; $i -lt $c.Count; $i++) { for ($j = $i + 1; $j -lt $c.Count; $j++) { if ($c[$i].Bounds.IntersectsWith($c[$j].Bounds)) {
        # Add-SliderRow lets the slider start 10 px inside the label box: fine when the label's text ends before the slider
        $lab = $null; $sl = $null; if ($c[$i] -is [Windows.Forms.Label] -and $c[$j] -is [TSlider]) { $lab = $c[$i]; $sl = $c[$j] } elseif ($c[$j] -is [Windows.Forms.Label] -and $c[$i] -is [TSlider]) { $lab = $c[$j]; $sl = $c[$i] }
        if ($lab -and ($lab.Left + [Windows.Forms.TextRenderer]::MeasureText($lab.Text, $lab.Font).Width) -le $sl.Left) { continue }
        $out +="$($c[$i].GetType().Name) '$($c[$i].Text)' x $($c[$j].GetType().Name) '$($c[$j].Text)'" } } }
    return $out
}
function Test-PanelClean($Panel, [string]$Name) {
    $cards = @($Panel.Controls | Where-Object { $_ -is [TCard] -and $_.Visible })
    $bad = @(); foreach ($cd in $cards) { $bad += @(Get-Overlaps $cd); if ($cd.Bottom -gt $Panel.Height) { $bad += "card runs past the panel ($($cd.Bottom) > $($Panel.Height))" } }
    if ($bad.Count) { $bad | ForEach-Object { Write-Output "       DETAIL $_" } }
    T "$Name : no overlap inside the cards, nothing past the bottom" ($bad.Count -eq 0)
}

try {
    Write-Host 'Presets editor (WP3)' -ForegroundColor Cyan
    # core: formats, contrast, part switches, stretch per preset
    T 'formats: 4:3, 5:4, 16:10, 16:9, 21:9, other reduced' ((Get-ResolutionFormat 1440 1080) -eq '4:3' -and (Get-ResolutionFormat 1280 1024) -eq '5:4' -and (Get-ResolutionFormat 1680 1050) -eq '16:10' -and (Get-ResolutionFormat 1920 1080) -eq '16:9' -and (Get-ResolutionFormat 2560 1080) -eq '21:9' -and (Get-ResolutionFormat 1000 700) -eq '10:7')
    $f43 = @(Get-FormatResolutions '4:3' ''); $fall = @(Get-FormatResolutions 'All' '')
    T "formats: the driver's 4:3 modes, biggest first ($($f43 -join ', '))" (($f43 -join ',') -eq '1440x1080,1280x960,1024x768' -and $fall.Count -eq 7 -and $fall[0] -eq '1920x1080')
    T 'custom resolution: listed or not' ((Test-ResolutionListed '1440x1080' '') -and -not (Test-ResolutionListed '1600x1200' ''))
    T 'contrast: up to 200 %, clamped above' ((New-Profile -Con 180).con -eq 180 -and (ConvertTo-Profile ([pscustomobject]@{ name = 'x'; con = 250 })).con -eq 200 -and (New-Profile -Con 20).con -eq 50)
    $pp = New-Profile -Name 'pp' -MStretch $true -MColors $true
    [void](Set-PresetPart $pp 'screen' $false)
    T 'part switch screen off: mStretch off, mScreen still on (colours)' (-not $pp.mStretch -and $pp.mScreen -and (Get-PresetPart $pp 'colours'))
    [void](Set-PresetPart $pp 'colours' $false); [void](Set-PresetPart $pp 'boost' $true)
    T 'part switches: colours off = mScreen off; boost on' (-not $pp.mScreen -and $pp.mBoost -and (Get-PresetPart $pp 'boost'))
    T 'stretch per preset: fill / bars / none = default' ((Get-PresetStretch (New-Profile -StretchMode 'fill') $false) -and -not (Get-PresetStretch (New-Profile -StretchMode 'bars') $true) -and -not (Get-PresetStretch ([pscustomobject]@{ name = 'old' }) $false))

    # service: the preset's stretchMode decides, not the global flag
    $script:Store.state.active = $false
    $real = ${function:Set-ScreenResolution}
    function Set-ScreenResolution([string]$Res, [bool]$Stretch = $true, [int]$Hz = 0, [string]$Device = '') { $script:LastStretch = $Stretch; [pscustomobject]@{ Ok = $true; Stretched = $Stretch; Message = 'stub' } }
    [void](Invoke-ScreenActivate (New-Profile -Name 'b' -Res '1440x1080' -StretchMode 'bars') $true)
    $s1 = $script:LastStretch
    [void](Invoke-ScreenActivate (New-Profile -Name 'f' -Res '1440x1080' -StretchMode 'fill') $false)
    T 'Activate: black-bars preset -> no stretch flag, fill preset -> stretch, whatever the caller passes' (-not $s1 -and $script:LastStretch)
    [void](Invoke-ScreenDeactivate)
    $script:Calls.Clear()

    # window
    Initialize-ProductSettings
    Initialize-GameProfiles
    Initialize-ShippedPresets '1440x1080'
    $script:Cur = if ($script:Store.working) { ConvertTo-Profile $script:Store.working } else { ConvertTo-Profile (@(Get-Presets)[0]) }
    $script:StartShot = $null
    Set-AppAccent $script:Store.settings.accent
    Initialize-DeferredSave
    Build-MainWindow
    $u = $script:UI
    Refresh-PresetList
    $script:FnWas = $false
    Sync-UiFromProfile
    $f = $script:Form
    $f.Show(); Pump 100

    Show-Page 'Presets'; Pump 50
    $tabs = @($script:PeShown)
    T "page: Screen and colours, one page, parts $($tabs -join ' / '), both shown" ($script:CurrentPage -eq 'Presets' -and ($tabs -join ',') -eq 'Screen,Colours' -and -not $u.PeTabs.Visible -and $u.PePanels['Screen'].Visible -and $u.PePanels['Colours'].Visible -and $u.PePanels['Colours'].Top -ge $u.PePanels['Screen'].Bottom)
    T 'page: no module pill (Presets is not a module)' (-not $u.ModPill -or -not $u.ModPill.Visible)
    T 'opens on the selected preset, Screen tab' ($script:PeTab -eq 'Screen' -and (Test-PeCurrent) -and $u.PePick.Text -eq [string]$script:Cur.name)
    # which screen: nothing to choose with one monitor; with two, a row with names + sizes, stored by number + model name
    T 'one monitor: no screen row (nothing to choose)' (-not $u.PeMon.Visible -and -not $u.PeMonCap.Visible)
    $monOne = $script:DisplayIO.Monitors
    $script:DisplayIO.Monitors = { @([pscustomobject]@{ Name = '\\.\DISPLAY1'; Primary = $true; Label = 'Fake' }, [pscustomobject]@{ Name = '\\.\DISPLAY2'; Primary = $false; Label = 'DELL U2720Q' }) }
    Sync-PresetEditor; Pump
    T 'a second monitor plugged in: the Monitor row appears, main screen first, name + size' ($u.PeMon.Visible -and $u.PeMonCap.Visible -and $u.PeMonCap.Text -eq 'Monitor' -and $u.PeMon.Items.Count -eq 2 -and $u.PeMon.Items[0] -eq 'Main screen (Fake, 1920x1080)' -and $u.PeMon.Items[1] -eq 'Screen 2 (DELL U2720Q, 1920x1080)' -and $u.PeMon.SelectedIndex -eq 0)
    Test-PanelClean $u.PePanels['Screen'] 'Screen tab with two monitors'
    $u.PeMon.SelectedIndex = 1; Select-Monitor; Pump
    $pk = Get-PeTarget
    T 'choosing Screen 2: its number and model name are saved with the preset' ($pk.mon -eq '\\.\DISPLAY2' -and $pk.monName -eq 'DELL U2720Q' -and $u.PeMon.SelectedIndex -eq 1)
    $u.PeMon.SelectedIndex = 0; Select-Monitor; Pump
    T 'choosing the main screen again: default (empty), as old presets' ($pk.mon -eq '' -and $pk.monName -eq '' -and $u.PeMon.SelectedIndex -eq 0)
    $script:DisplayIO.Monitors = $monOne
    Sync-PresetEditor; Pump
    T 'monitor unplugged: the row goes away again' (-not $u.PeMon.Visible)
    Show-PresetEditor -Tab 'Colours'; Pump
    T 'Show-PresetEditor -Tab Colours (page already open)' ($script:PeTab -eq 'Colours' -and $u.PePanels['Colours'].Visible -and $u.PePanels['Screen'].Visible)
    Show-Page 'Home'; Show-Page 'Screen'; Pump
    T "alias Screen -> Presets on the Screen tab" ($script:CurrentPage -eq 'Presets' -and $script:PeTab -eq 'Screen')
    Show-Page 'Home'; Show-PresetEditor -Tab 'Boost'; Pump 50
    T "asked for the boost part: the PC boost page ($script:CurrentPage)" ($script:CurrentPage -eq 'PcBoost')
    Show-PresetEditor -Tab 'Graphics'; Pump 50
    T "asked for the graphics part: the Fortnite page ($script:CurrentPage)" ($script:CurrentPage -eq 'Game')
    Show-Page 'Presets'; Pump 50

    # edit a preset that is NOT selected while Active: saved, never applied
    $other = @(Get-Presets | Where-Object { [string]$_.name -ne [string]$script:Cur.name })[0]
    $on = [string]$other.name; $curBri = [int]$script:Cur.bri; $curCon = [int]$script:Cur.con
    $script:Store.state.active = $true; $script:Cur.mColors = $true
    Show-PresetEditor -Name $on -Tab 'Colours'; Pump
    $script:Calls.Clear()
    $u.PeBri.Slider.Value = 12; $u.PeCon.Slider.Value = 180; Pump 700
    $o2 = Get-PresetByName $on
    T "other preset '$on': brightness / contrast saved in it (contrast 180)" ([int]$o2.bri -eq 12 -and [int]$o2.con -eq 180)
    T 'other preset: the selected one and the screen are untouched (no gamma call)' ([int]$script:Cur.bri -eq $curBri -and [int]$script:Cur.con -eq $curCon -and @($script:Calls | Where-Object { $_ -match 'gamma|set|restore' }).Count -eq 0)
    T 'other preset: picker shows it, note says it is only saved' ($u.PePick.Text -eq $on -and $u.PeNote.Text -match 'only saved' -and $u.PeColNote.Text -match '150')
    $u.PePartCol.Checked = $false; Pump
    $o2 = Get-PresetByName $on
    T 'other preset: Colours part switch off saved in it, selected preset unchanged' (-not $o2.mColors -and $script:Cur.mColors)
    $u.PePartCol.Checked = $true; Pump
    Show-PresetTab 'Screen'; Pump
    $u.PeStretch.SelectedIndex = 1; Pump 700
    T 'other preset: Black bars saved as its stretchMode, selected preset keeps its own' ((Get-PresetByName $on).stretchMode -eq 'bars' -and $script:Cur.stretchMode -ne 'bars')
    $i43 = [Array]::IndexOf([string[]]$script:PeResItems, '1280x960')
    $u.Res.Choose($i43); Pump 700
    T 'other preset: resolution 1280x960 saved, nothing applied' ((Get-PresetByName $on).res -eq '1280x960' -and @($script:Calls | Where-Object { $_ -match 'set|gamma' }).Count -eq 0)
    T 'preview line names the format' ($u.PeShapeText.Text -match '4:3' -and $u.PeShapeText.Text -match 'black bars' -and $u.PeShape.Image)
    $u.PeFmt.SelectedIndex = 2; Pump
    T "format 16:10 lists the driver's 16:10 mode ($((@($u.Res.Items) -join ', ')))" (@($u.Res.Items) -contains "1680$([char]0x00D7)1050" -and @($u.Res.Items) -contains "1280$([char]0x00D7)960")
    $script:Store.state.active = $false

    # back to the selected preset
    Select-PresetToEdit ([string]$script:Cur.name); Show-PresetTab 'Screen'; Pump
    $u.PeStretch.SelectedIndex = 1; Pump
    T 'selected preset: Black bars in its stretchMode, the old global flag follows' ($script:Cur.stretchMode -eq 'bars' -and -not $script:Store.settings.stretch)
    $u.PeStretch.SelectedIndex = 0; Pump
    T 'selected preset: Stretch to fill back' ($script:Cur.stretchMode -eq 'fill' -and $script:Store.settings.stretch)
    Show-PresetTab 'Colours'; Pump
    $u.PeCon.Slider.Value = 160; Pump
    T 'selected preset: contrast 160 in the working preset' ([int]$script:Cur.con -eq 160)

    # Read from Fortnite into a preset (temp ini)
    $ini = "[ScalabilityGroups]`r`nsg.ResolutionQuality=75.000000`r`nsg.ViewDistanceQuality=1`r`nsg.ShadingQuality=1`r`nsg.ShadowQuality=0`r`n[/Script/FortniteGame.FortGameUserSettings]`r`nFrameRateLimit=144.000000`r`nbUseVSync=False`r`nFullscreenMode=1`r`n"
    [IO.File]::WriteAllText($script:App.IniPath, $ini)
    $tp = New-Profile -Name 'Read'
    $ok = Invoke-ReadGfxFromGame $tp
    T 'Read from Fortnite into a preset: quality, 3D resolution, FPS, window mode, shadows' ($ok -and $tp.gq -eq 1 -and $tp.g3d -eq 75 -and $tp.gfps -eq 144 -and $tp.wmode -eq 'wfull' -and $tp.gShadow -eq 0)

    # layout: every tab, details and advanced folds open too
    foreach ($k in @($script:PeShown)) { Show-PresetTab $k; Pump; Test-PanelClean $u.PePanels[$k] "tab $k" }
    Show-Page 'Game'; Pump 80
    T 'Fortnite page: every graphics value has its list, with Leave as is first' ($u.FnValues.Count -ge 5 -and @($u.FnValues.Values | Where-Object { $_.Combo.Items[0] -ne 'Leave as is' }).Count -eq 0)
    T 'the screen was never changed by the editor' (@($script:Calls | Where-Object { $_ -match '^set ' }).Count -eq 0)
    Show-Page 'Presets'; Select-PresetToEdit $on; Pump
    T "picking a preset in the list selects it ($($script:Cur.name))" ([string]$script:Cur.name -eq $on -and (Test-PeCurrent))
} catch {
    $script:Fail++; Write-Host "  FAIL exception: $($_.Exception.Message) $($_.InvocationInfo.PositionMessage)" -ForegroundColor Red
} finally {
    try { $script:Quitting = $true; if ($script:UI.Tray) { $script:UI.Tray.Visible = $false }; if ($script:Form) { $script:Form.Close(); $script:Form.Dispose() } } catch { }
    Remove-Item $data -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host "preset editor tests: $($script:Pass) passed, $($script:Fail) failed"
exit $(if ($script:Fail) { 1 } else { 0 })
