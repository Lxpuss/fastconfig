# Click harness: builds the REAL main window (like -Shots) on a temporary data folder and clicks ONCE on each kind of
# control, then checks the state changed. Also: a fast second click (what Windows sends as WM_LBUTTONDBLCLK), clicks
# while an animation runs, the toast letting clicks through, and the overlays model (module on + type on = shown,
# topmost, on screen, kept when the window is hidden to the tray; no Tryhard mode needed).
#
# Non-intrusive (safe while a game runs): the window is off-screen (-32000), never activated, no taskbar button, no tray
# icon, no global hotkey; overlay windows are replaced by subclasses that record Show / Hide instead of showing;
# nothing is captured from the real desktop; screen, gamma, Fortnite file and Tryhard mode are stubbed.
# Clicks go through each control's own handlers, exactly as Control.WndProc turns mouse messages into events.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -STA -File tests\Click-Harness.ps1      (exit code 0 = all passed)
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'   # English UI text in this test process (docs\I18N-PLAN.md)
# The Controller / Stick / PC check pages are V2 features (src\core\Paths.ps1), hidden in the shipped V1 sidebar: this harness covers them, so V2 is on here, as in Run-Tests.ps1 (which sets it for its child processes).
$env:TRYHARD_V2 = '1'
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { Write-Host 'Run with -STA'; exit 2 }

$data = Join-Path ([IO.Path]::GetTempPath()) ('fastconfig-click-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$binCache = Join-Path ([IO.Path]::GetTempPath()) 'fastconfig-click-bin'   # compiled UI kept between runs (rebuilt when sources change)
New-Item -ItemType Directory -Force $data | Out-Null
if (Test-Path $binCache) { Copy-Item $binCache (Join-Path $data 'bin') -Recurse -Force }
$env:TRYHARD_DATA = $data
$script:Root = Split-Path $PSScriptRoot -Parent
foreach ($f in 'Paths', 'Logger', 'Profile', 'Overlays', 'Decor', 'NowPlaying', 'AppVolume', 'Startup', 'Storage', 'NetChoice', 'Games', 'Modules', 'IniFile', 'FortniteRestore', 'ScreenMode', 'TryhardService', 'CrossLib', 'Share', 'CrossExtras', 'Macros', 'Performance', 'Optimize', 'Boost', 'BoostModules', 'SplitModules', 'Session', 'GameProfiles', 'History', 'Recovery', 'PadDrift', 'DriftFix', 'ExtraTools', 'Backup', 'Rainbow') {
    $p = Join-Path $script:Root "src\core\$f.ps1"; if (-not (Test-Path -LiteralPath $p)) { $p = Join-Path $script:Root "src\v2\core\$f.ps1" }; . $p
}
$script:App.IniPath = Join-Path $data 'no-fortnite\GameUserSettings.ini'   # never the real game file
. (Join-Path $script:Root 'src\native\Loader.ps1')
Import-Native
[Th]::LoadFonts((Join-Path $script:Root 'assets\fonts'))
Import-Store
foreach ($f in 'Product', 'NetPage', 'UiKit', 'Actions', 'MainWindow', 'Pages', 'SettingsPage', 'BackupPage', 'PresetEditorPage', 'PcCheckPage', 'SensitivityPage', 'CrosshairPage', 'OverlaysPage', 'OverlayEditorPage', 'SharePage', 'CrossExtrasPage', 'DecorPage', 'NowPlayingPage', 'AppVolumePage', 'MacrosPage', 'PerfPage', 'StatsPage', 'OptimizePage', 'BoostPage', 'BoostModulePage', 'SplitModulePage', 'ControllerPage', 'SticksPage', 'ExtraToolsPage', 'QuickMenu', 'Hotkeys', 'SessionPage', 'GamesPage', 'HistoryPage', 'Streamer', 'FirstRun', 'ModulesPage', 'StartupSettings', 'LaunchPage', 'QuickMenuPage') {
    $p = Join-Path $script:Root "src\app\$f.ps1"; if (-not (Test-Path $p)) { $p = Join-Path $script:Root "src\v2\app\$f.ps1" }; if (Test-Path $p) { . $p }
}
$script:Headless = $true
# Safety: nothing here may change the real system.
$script:Calls = New-Object Collections.ArrayList
function Set-ScreenResolution { [void]$script:Calls.Add('res'); [pscustomobject]@{ Ok = $true; Stretched = $true; Message = 'stub' } }
function Set-ImageAdjust { [void]$script:Calls.Add('img'); $true }
function Reset-Screen { [void]$script:Calls.Add('reset') }
function Restore-ScreenResolution { [void]$script:Calls.Add('restore') }
function Invoke-Activate { [void]$script:Calls.Add('activate'); [pscustomobject]@{ Ok = $false; Messages = (New-Object Collections.Generic.List[string]) } }
function Invoke-Deactivate { [void]$script:Calls.Add('deactivate'); [pscustomobject]@{ Ok = $true; Messages = (New-Object Collections.Generic.List[string]) } }
function Invoke-GfxApply { [void]$script:Calls.Add('gfx'); [pscustomobject]@{ Ok = $true; Changed = 0; Message = 'stub' } }
function Start-RestoreWatcher { $true }
function Set-StartWithWindows { }
function Test-FortniteRunning { $false }
$script:GamesIO.Start = { param($Path) [void]$script:Calls.Add("launch $Path") }   # an other game is never started
function Get-PerfSample { [pscustomobject]@{ Cpu = 10; Gpu = 20; Ram = 30 } }

Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public static class HarnessWin { [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, int msg, IntPtr w, IntPtr l); }
'@
# Overlay windows never appear on the real screen: these subclasses record Show / Hide instead.
$refs = @([InputOverlayWindow].Assembly.Location, [PerfOverlay].Assembly.Location, [Windows.Forms.Form].Assembly.Location, [Drawing.Point].Assembly.Location, [ComponentModel.Component].Assembly.Location) | Select-Object -Unique
Add-Type -ReferencedAssemblies $refs -TypeDefinition @'
public class HarnessOverlayWindow : InputOverlayWindow { public bool Wanted; protected override void SetVisibleCore(bool v) { Wanted = v; } public new bool Visible { get { return Wanted; } set { SetVisibleCore(value); } } }
public class HarnessPerfOverlay : PerfOverlay { public bool Wanted; protected override void SetVisibleCore(bool v) { Wanted = v; } public new bool Visible { get { return Wanted; } set { SetVisibleCore(value); } } }
public class HarnessAlertOverlay : AlertOverlay { public bool Wanted; protected override void SetVisibleCore(bool v) { Wanted = v; } public new bool Visible { get { return Wanted; } set { SetVisibleCore(value); } } }
public class HarnessDecorWindow : DecorWindow { public bool Wanted; protected override void SetVisibleCore(bool v) { Wanted = v; } public new void HideAnimated() { Wanted = false; } public new bool Visible { get { return Wanted; } set { SetVisibleCore(value); } } }
'@
function New-Object {
    param([Parameter(Position = 0)][string]$TypeName, [Parameter(Position = 1)][object[]]$ArgumentList, [hashtable]$Property)
    $map = @{ InputOverlayWindow = 'HarnessOverlayWindow'; PerfOverlay = 'HarnessPerfOverlay'; AlertOverlay = 'HarnessAlertOverlay'; DecorWindow = 'HarnessDecorWindow' }
    if ($map.ContainsKey($TypeName)) { $TypeName = $map[$TypeName] }
    $p = @{ TypeName = $TypeName }; if ($ArgumentList) { $p.ArgumentList = $ArgumentList }; if ($Property) { $p.Property = $Property }
    Microsoft.PowerShell.Utility\New-Object @p
}

$script:Pass = 0; $script:Fail = 0
function T([string]$Name, $Cond) {
    if ($Cond) { $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor Green } else { $script:Fail++; Write-Host "  FAIL $Name" -ForegroundColor Red }
}
function Pump([int]$Ms = 0) { [Windows.Forms.Application]::DoEvents(); if ($Ms) { Start-Sleep -Milliseconds $Ms; [Windows.Forms.Application]::DoEvents() } }
$script:BF = [Reflection.BindingFlags]'NonPublic,Public,Instance'
function Invoke-Prot($C, [string]$Name, [Type]$ArgType, $Arg) { [void]$C.GetType().GetMethod($Name, $script:BF, $null, [Type[]]@($ArgType), $null).Invoke($C, [object[]]@($Arg.PSObject.BaseObject)) }
# Home list rows (and + Add a module) one under the other, 50 px apart, no gap where a row is hidden.
function Test-HomeRowsPacked { $r = @($script:UI.HomeParts.Controls | Where-Object { $_.Visible } | Sort-Object Top); for ($i = 0; $i -lt $r.Count; $i++) { if ($r[$i].Top -ne 6 + 50 * $i) { return $false } }; return ($r.Count -ge 5) }
function Get-Style($C, [Windows.Forms.ControlStyles]$S) { [bool]$C.GetType().GetMethod('GetStyle', $script:BF).Invoke($C, @($S)) }
# One click at (x, y), as Control.WndProc does it: MouseDown, MouseUp, then Click, except for the fast second click of
# a control with StandardDoubleClick, which becomes DoubleClick (the click is lost: the original "4 clicks" bug).
function Send-Click($C, [int]$X = -1, [int]$Y = -1, [switch]$Double, [switch]$NoPump) {
    if ($X -lt 0) { $X = [int]($C.Width / 2) }; if ($Y -lt 0) { $Y = [int]($C.Height / 2) }
    if (-not $C.Visible -or -not $C.Enabled) { Write-Host "       (not clickable: $($C.GetType().Name) '$($C.Text)')" -ForegroundColor DarkGray; return }
    $n = if ($Double) { 2 } else { 1 }
    $e = Microsoft.PowerShell.Utility\New-Object Windows.Forms.MouseEventArgs ([Windows.Forms.MouseButtons]::Left), $n, $X, $Y, 0
    Invoke-Prot $C 'OnMouseDown' ([Windows.Forms.MouseEventArgs]) $e
    Invoke-Prot $C 'OnMouseUp' ([Windows.Forms.MouseEventArgs]) $e
    if (Get-Style $C ([Windows.Forms.ControlStyles]::StandardClick)) {
        if ($Double -and (Get-Style $C ([Windows.Forms.ControlStyles]::StandardDoubleClick))) { Invoke-Prot $C 'OnDoubleClick' ([EventArgs]) $e }
        else { Invoke-Prot $C 'OnClick' ([EventArgs]) $e; Invoke-Prot $C 'OnMouseClick' ([Windows.Forms.MouseEventArgs]) $e }
    }
    if (-not $NoPump) { Pump }
}
# The control is the visible one under that point (nothing of the window above it; the toast is see-through for clicks)
function Test-OnTop($C, [int]$X = -1, [int]$Y = -1) {
    if ($X -lt 0) { $X = [int]($C.Width / 2) }; if ($Y -lt 0) { $Y = [int]($C.Height / 2) }
    $scr = $C.PointToScreen((Microsoft.PowerShell.Utility\New-Object Drawing.Point $X, $Y))
    $cur = $script:Form
    while ($true) {
        $ch = $cur.GetChildAtPoint($cur.PointToClient($scr), [Windows.Forms.GetChildAtPointSkip]'Invisible')
        if (-not $ch -or $ch -is [Toast]) { break }
        $cur = $ch
    }
    if ($cur -ne $C) { Write-Host "       (under the point: $($cur.GetType().Name) '$($cur.Text)')" -ForegroundColor DarkGray }
    $cur -eq $C
}
# a key into a TextBox the way the keyboard does it (its KeyDown handlers run)
function Send-BoxKey($Box, [string]$Key) { $e = New-Object Windows.Forms.KeyEventArgs ([Windows.Forms.Keys]$Key); [void][Windows.Forms.Control].GetMethod('OnKeyDown', [Reflection.BindingFlags]'NonPublic,Instance').Invoke($Box, [object[]]@(,[Windows.Forms.KeyEventArgs]$e)) }
function Get-All($Root) { foreach ($c in $Root.Controls) { $c; Get-All $c } }
function Get-SegX($Seg, [int]$I) { [int](4 + ($Seg.Width - 8) / $Seg.Items.Count * ($I + 0.5)) }

try {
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
    $f.Show(); Pump 200    # HeadlessForm: off-screen, never activated

    Write-Host 'Click harness (off-screen): one click = one change' -ForegroundColor Cyan
    T 'window off-screen, no taskbar button, no tray icon, not activated' ($f.Left -le -30000 -and -not $f.ShowInTaskbar -and -not $u.Tray.Visible -and [Windows.Forms.Form]::ActiveForm -ne $f)
    foreach ($t in 'TButton', 'TToggle', 'TSlider', 'Segmented', 'TCombo', 'TList') {
        $c = Microsoft.PowerShell.Utility\New-Object $t
        T "$t : a fast second click stays a click (StandardDoubleClick off)" (-not (Get-Style $c ([Windows.Forms.ControlStyles]::StandardDoubleClick)))
        $c.Dispose()
    }
    # --- nav (TButton) ---
    foreach ($n in 'PcBoost', 'Game', 'Settings', 'Home') {
        $b = $script:Nav[$n]
        Send-Click $b; T "nav '$n': on top, one click opens the page" ((Test-OnTop $b) -and $script:CurrentPage -eq $n -and $script:Pages[$n].Visible)
    }
    Send-Click $script:Nav['Presets'] -NoPump; Send-Click $script:Nav['Game'] -Double
    T 'nav: two fast clicks on two items -> second page' ($script:CurrentPage -eq 'Game')
    Send-Click $script:Nav['Home']

    # --- WP1 block: sidebar, Library (page key 'Modules', src\app\ModulesPage.ps1), Customise menu, header pill ---
    Write-Host 'Shell (WP1): sidebar, Library, Customise menu, header pill' -ForegroundColor Cyan
    foreach ($t in 'NavItem', 'HeartButton') { $c = Microsoft.PowerShell.Utility\New-Object $t; T "$t : a fast second click stays a click" (-not (Get-Style $c ([Windows.Forms.ControlStyles]::StandardDoubleClick))); $c.Dispose() }
    $order = @(Get-NavPages)
    T "sidebar: Home, game page, Screen and colours, On screen, PC boost, Library, Settings ($($order -join ', '))" (($order -join ',') -eq 'Home,Game,Presets,OnScreen,PcBoost,Modules,Settings')
    T 'sidebar: fixed order from top to bottom, no tool or module items of its own' ((@(0..($order.Count - 2) | Where-Object { $script:Nav[$order[$_]].TargetTop -ge $script:Nav[$order[$_ + 1]].TargetTop }).Count -eq 0) -and -not ($script:Nav.Contains('Crosshair') -and $script:Nav['Crosshair'].Visible))
    T 'sidebar: items are icon + label only (no heart)' (-not $script:Nav['Presets'].PSObject.Properties['ShowHeart'])
    T "sidebar labels and icons ($($script:Nav['Presets'].Text) / $($script:Nav['OnScreen'].Text) / $($script:Nav['PcBoost'].Text) / $($script:Nav['Game'].Text))" ($script:Nav['Presets'].Text -eq 'Screen and colours' -and $script:Nav['OnScreen'].Text -eq 'On screen' -and $script:Nav['PcBoost'].Text -eq 'PC boost' -and $script:Nav['Home'].Icon -eq 'home' -and $script:Nav['Game'].Text -eq 'Fortnite')
    T 'sidebar: the game page and Launch never share an icon, nor Controller test and Stick calibration' ((Get-Module 'game').Icon -ne (Get-Module 'launch').Icon -and (Get-Module 'controller').Icon -ne (Get-Module 'sticks').Icon)
    T 'icons: the six new tools are drawn (not the default glyph)' (@('pccheck', 'sensitivity', 'keypresets', 'accounts', 'sharing', 'backup', 'launch', 'sticks' | Where-Object { [ModuleIcons]::Kinds -notcontains $_ }).Count -eq 0)
    $tb = @($script:NavHeads['Tools'], $script:NavRules['Tools'])
T "sidebar: icon rail ($($script:Side.Width) px closed), opens over the page, every entry named" ($script:Side.Width -eq 62 -and $null -ne $script:SideRail -and [bool]$script:Nav['Home'].AccessibleName -and $null -ne $u.NavGame)
    T "'New': a dot on the Library item (Badge set, drawn as a dot)" ([bool]$script:Nav['Modules'].Badge)
    $cb = $script:Nav['OnScreen']
    Send-Click $cb ($cb.Width - 21) 20
    T 'sidebar: a click anywhere on an item (even its right end) opens the page' ($script:CurrentPage -eq 'OnScreen' -and $cb.Selected -and $cb.Visible)
    Send-Click $script:Nav['Modules']
    $pt = @($script:Pages['Modules'].Controls.Find('PageTitle', $false))[0]
    T "Library: titled Library, no subtitle, one card per released tool / module ($($pt.Text))" ($script:CurrentPage -eq 'Modules' -and $pt.Text -eq 'Library' -and $script:Nav['Modules'].Selected -and $u.ModCards.Count -eq @(Get-StoreModules | Where-Object { $_.Id -ne 'launch' }).Count -and @($script:Pages['Modules'].Controls | Where-Object { $_ -is [Windows.Forms.Label] -and $_.Top -ge 56 -and $_.Top -le 70 }).Count -eq 0)
    T "Library: one page, no tabs, groups $(@($u.ModCaps.Keys | Where-Object { $u.ModCaps[$_].Visible }) -join ', ')" (-not $u.ModTabs -and (@($u.ModCaps.Keys | Where-Object { $u.ModCaps[$_].Visible }) -join ',') -match '^(Your tools,)?Screen and image,Over the game,PC and sound,Tools$' -and $u.ModCards['crosshair'].Card.Visible -and $u.ModCards['controller'].Card.Visible -and $u.ModPartCards['stretch'].Visible)
    T 'Library: no Add / Remove switch on any card' (@($u.ModCards.Values | Where-Object { $_.PSObject.Properties['Switch'] -or @($_.Card.Controls | Where-Object { $_ -is [TToggle] -and $_ -isnot [ActiveSwitch] }).Count }).Count -eq 0)
    $soon = @($u.ModCards.Keys | Where-Object { Test-ModuleUnreleased $_ })
    T "Library: a tool not in this build has no card on screen ($($soon -join ','))" (@($soon | Where-Object { $u.ModCards[$_].Card.Visible }).Count -eq 0 -and @($u.ModCards.Values | Where-Object { $_.Card.Visible -and $_.Card.Badge -eq 'Soon' }).Count -eq 0)
    T 'Library: no Screen / Optimization card (retired), no Game card (pinned)' (-not $u.ModCards.Contains('screen') -and -not $u.ModCards.Contains('optimization') -and -not $u.ModCards.Contains('game'))
    $newC = @($u.ModCards.Keys | Where-Object { $u.ModCards[$_].Card.Badge -eq 'New' })
    T "'New' badge: two cards at most this visit, then gone from the Library item ($($newC -join ','))" ($newC.Count -ge 1 -and $newC.Count -le 2 -and -not $script:Nav['Modules'].Badge)
    T 'Library: no On / Off switch on any card (Added or + Add, and Open)' (@($u.ModCards.Values | Where-Object { @($_.Card.Controls | Where-Object { $_ -is [TToggle] }).Count }).Count -eq 0)
    T 'Library: the fixed lines (crosshair, keys, colours, graphics, PC boost) have no Add button' (@('crosshair', 'overlays', 'colours', 'gfx', 'cpuclocks' | Where-Object { $u.ModCards.Contains($_) -and $u.ModCards[$_].Heart }).Count -eq 0)
    $ox = $u.ModCards['decor']
    T 'Library: Decor not added by default: + Add, nothing running' ($ox.Heart -and -not $ox.Heart.On -and $ox.Card.CanOpen -and -not (Test-ModuleOn 'decor') -and -not (Get-ModuleActive 'decor'))
    Send-Click $ox.Card 60 60
    T "Open: the page opens without adding it; the Library stays highlighted ($(@(Get-NavPages) -join ','))" ($script:CurrentPage -eq 'Decor' -and $script:Nav['OnScreen'].Selected -and -not (Test-ModuleAdded 'decor'))
    T 'opened = in use (its page works), but nothing switched on by opening it' ((Test-ModuleOn 'decor') -and -not (Get-ModuleActive 'decor') -and -not (Get-PerfOptions).Monitor)
    $dp = $u.PageModes['Decor']; $dt = @($script:Pages['Decor'].Controls.Find('PageTitle', $false))[0]
    T "module page: header choice With Activate / Always / No, next to the title ($(if ($dp) { $dp.Bounds }))" ($dp -and $dp.Visible -and @($dp.Items).Count -eq 3 -and $dp.SelectedIndex -eq 2 -and $dp.Height -eq 32 -and $dp.Top -eq 27 -and (-not $dt -or $dp.Left -eq $dt.Right + 16))
    Send-Click $script:Nav['Modules']
    Send-Click $ox.Heart
    T "+ Add: Decor added, the card says Added, the sidebar keeps its shape ($(@(Get-NavPages) -join ','))" ($ox.Heart.On -and (Test-ModuleAdded 'decor') -and $script:CurrentPage -eq 'Modules' -and (@(Get-NavPages) -join ',') -eq 'Home,Game,Presets,OnScreen,PcBoost,Modules,Settings')
    Send-Click $script:Nav['OnScreen']
    $rows = @($u.ListPages['OnScreen'].Rows | Where-Object { $_.Visible } | ForEach-Object { $_.AccessibleName })
    T "On screen page: crosshair, keys and the added module ($($rows -join ','))" ($rows -contains 'crosshair' -and $rows -contains 'overlays' -and $rows -contains 'decor')
    Send-Click $script:Nav['Modules']
    Send-Click $ox.Heart
    T 'Added again: Decor removed from Home and On screen' (-not $ox.Heart.On -and -not (Test-ModuleAdded 'decor'))
    $cx = $u.ModCards['controller']
    Send-Click $cx.Heart
    $favWas = Test-ModuleFavorite 'controller'
    Send-Click $cx.Heart
    T "Added / + Add on a tool: it joins or leaves 'Your tools', no sidebar item" ($cx.Heart.On -ne $favWas -and (Test-ModuleFavorite 'controller') -ne $favWas -and -not ($script:Nav.Contains('Controller') -and $script:Nav['Controller'].Visible))
    Send-Click $cx.Heart
    T "clicked again: back as it was, under 'Your tools' when added" ((Test-ModuleFavorite 'controller') -eq $favWas -and $u.ModCaps['Your tools'].Visible -eq $favWas)
    Send-Click $cx.Card 60 40
    T 'Library card: a click on the card body opens its page; the Library is highlighted' ($script:CurrentPage -eq 'Controller' -and $script:Nav['Modules'].Selected -and -not ($u.ModPills['Controller'] -and $u.ModPills['Controller'].Visible))
    Send-Click $script:Nav['Game']
    $gt = @($script:Pages['Game'].Controls.Find('PageTitle', $false))[0]
    T "game page: titled with the game name, no pill ($(if ($gt) { $gt.Text }))" ((-not $gt -or $gt.Text -eq 'Fortnite') -and -not ($u.ModPills['Game'] -and $u.ModPills['Game'].Visible))
    Sync-TrayMenu
    T "tray menu: Open, Activate (follows the state), Quit ($($u.TrayMain.Text))" ($u.TrayMenu.Items.Count -eq 3 -and $u.TrayMain.Text -eq $(if ($script:Store.state.active) { 'Back to normal' } else { 'Activate' }))
    Send-Click $script:Nav['Settings']
    T 'Settings: the quick menu is set up from here' ($u.SQuickBtn -or @($script:Pages['Settings'].Controls.Find('SQuickCard', $true)).Count -or @($u.SCards).Count -ge 10)
    Send-Click $script:Nav['Home']
    # --- TToggle (Home switches) ---
    $sw = $u.HomeBoost; $was = [bool](Test-BoostIncluded); $sx0 = $sw.SwitchRect.X + 20; $sy0 = $sw.SwitchRect.Y + 14
    Send-Click $sw $sx0 $sy0; T 'Home row switch: on top, one click flips the switch and the preset field' ((Test-OnTop $sw $sx0 $sy0) -and $sw.Checked -ne $was -and [bool](Test-BoostIncluded) -ne $was)
    Send-Click $sw $sx0 $sy0 -Double; T 'Home row switch: fast second click flips it back' ($sw.Checked -eq $was -and [bool](Test-BoostIncluded) -eq $was)
    $a = $u.ModStretch; $wa = $a.Checked
    Send-Click $a $sx0 $sy0 -NoPump; Send-Click $sw $sx0 $sy0 -NoPump; Pump
    T 'Home row switch: click another switch while the first one animates -> both changed' ($a.Checked -ne $wa -and $sw.Checked -ne $was)
    Send-Click $a $sx0 $sy0; Send-Click $sw $sx0 $sy0
    T 'Home row switch: back to the start state' ($a.Checked -eq $wa -and $sw.Checked -eq $was)
    Send-Click $sw 120 25; T "Home row body: opens its page, nothing switched ($script:CurrentPage)" ($script:CurrentPage -eq 'PcBoost' -and $sw.Checked -eq $was)
    Send-Click $script:Nav['Home']

# --- preset selector in the Home left column (HeroPanel; its menu is not shown off-screen) ---
    $hpc = $u.HomePresetChip
T "preset selector: shows the selected preset ($($u.HomeHero.PresetName))" ((Test-OnTop $u.HomeHero) -and $u.HomeHero.PresetName -eq (Get-PresetLabel ([string]$script:Cur.name)))
    Open-Preset 'Performance' -Quiet; Pump 20
T 'preset loaded: the selector follows' ($script:Cur.name -eq 'Performance' -and $u.HomeHero.PresetName -eq 'Performance' -and $hpc.Text -eq 'Performance')
    T 'preset switch with Tryhard off: nothing applied to the system' (@($script:Calls).Count -eq 0)

    # --- Fortnite page: everything about the game on one page, no second editor ---
    Send-Click $script:Nav['Game']; Pump 80
    T 'Fortnite page: no tabs, no preset list, no Edit graphics button' (-not $u.FnTabs -and -not $u.PresetList -and -not $u.GmGfxBtn)
    T 'Fortnite page: every graphics value has its list, Leave as is first' ($u.FnValues -and @($u.FnValues.Keys).Count -ge 5 -and @($u.FnValues.Values | Where-Object { $_.Combo.Items[0] -ne 'Leave as is' }).Count -eq 0)
    T "Fortnite page: a quality choice (Segmented) is there" ([bool]$u.FnQuality)
    $fps = $u.FnValues['gfxfps']
    if ($fps) {
        $old = $fps.Combo.SelectedIndex; Set-FnValue 'gfxfps' 0; Pump 20
        T 'Fortnite page: Leave as is = the FPS cap is not part of Activate' (-not (Test-SplitPartOn 'gfxfps'))
        Set-FnValue 'gfxfps' 2; Pump 20
        T 'Fortnite page: a value picked = it is part of Activate' (Test-SplitPartOn 'gfxfps')
        Set-FnValue 'gfxfps' $old; Pump 20
    } else { T 'Fortnite page: FPS list shown' $false }

    # --- Screen page (now the preset editor, page key 'Presets'; 'Screen' is an alias): combo, slider, button ---
    Show-Page 'Screen'; Pump 50
    T "alias: Show-Page 'Screen' opens the preset editor ($($script:CurrentPage))" ($script:CurrentPage -eq 'Presets' -and $script:Pages['Presets'].Visible -and -not $script:Pages.Contains('Screen'))
    # (TCombo is not opened here: its drop-down list is placed on the visible screen. Its click style is checked above.)
    if (Get-Command Show-PresetTab -ErrorAction SilentlyContinue) { Show-PresetTab 'Colours'; Pump 50 }   # WP3: sliders live on the Colours tab (built on first show)
    $b0 = $script:Cur.bri; $bs = $(if ($u.PeBri) { $u.PeBri.Slider } else { $u.Bri.Slider })
    Send-Click $bs ($bs.Width - 12); T 'TSlider (brightness): one click changes it' ($script:Cur.bri -ne $b0)
    $rb = @(Get-All $script:Pages['Presets'] | Where-Object { $_ -is [TButton] -and $_.Text -eq 'Reset colours' })[0]
    if ($rb) { Send-Click $rb; T 'TButton (Reset colours): on top, one click resets' ((Test-OnTop $rb) -and $script:Cur.bri -eq 0) } else { T 'Reset colours button found' $false }

    # --- toast: shown over the page, but clicks go through it ---
    Show-Toast 'Harness toast' 0; Pump 300
    $nc = [int64][HarnessWin]::SendMessage($u.Toast.Handle, 0x84, [IntPtr]0, [IntPtr]0)
    T "toast: transparent to clicks (WM_NCHITTEST = $nc)" ($u.Toast.Visible -and $nc -eq -1)

    # --- On-screen keys module (Modules page) ---
    Write-Host 'Overlays model: module on + type on = shown (no Tryhard needed); windows recorded, never shown' -ForegroundColor Cyan
    Send-Click $script:Nav['Settings']
    T 'Tryhard mode is off' (-not $script:Store.state.active)
    T 'On-screen keys on by default, reached from On screen' ((Test-ModuleOn 'overlays') -and $script:Store.settings.extraOverlays -and @(Get-ListModuleIds 'OnScreen') -contains 'overlays')
    $w0 = $script:OverWins['wasd']
    T 'P2: no overlay on screen before the player turns one on' (-not (Get-ModuleActive 'overlays') -and -not ($w0 -and $w0.Wanted))
    $ra = Set-ModuleActive 'overlays' $true; Pump 50
    T 'overlays switched on: WASD is the one shown' ($ra.Ok -and (Get-ModuleActive 'overlays') -and $script:Cur.over.wasd.on)
    $w = $script:OverWins['wasd']
    $scr = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    $cp = if ($w) { $w.GetType().GetProperty('CreateParams', $script:BF).GetValue($w, $null) } else { $null }
    $ex = if ($cp) { $cp.ExStyle } else { 0 }
    T "WASD overlay: shown, topmost, click-through, valid size, on the screen ($(if ($w) { $w.Bounds }))" ($w -and $w.Wanted -and $w.TopMost -and ($ex -band 0x8) -and ($ex -band 0x20) -and ($ex -band 0x80000) -and $w.Width -gt 10 -and $w.Height -gt 10 -and $scr.IntersectsWith($w.Bounds))
    T 'WASD overlay shows W A S D only (or Z Q S D on AZERTY)' (@(($script:Cur.over.wasd.hide -split ',') | Where-Object { $_ -in 'W', 'A', 'S', 'D' }).Count -eq 0 -and ($script:Cur.over.wasd.hide -split ',') -contains 'Space')
    $f.Hide(); Pump 100; Update-OverlayWindows
    T 'overlay kept when the window is hidden to the tray' ($w.Wanted)
    $f.Show(); Pump 100
    $script:Store.settings.overOnlyTryhard = $true; Update-OverlayWindows
    T "option 'Show only while playing': hidden while no game and Tryhard off" (-not $w.Wanted)
    $script:FnWas = $true; Update-OverPlaying
    T "option 'Show only while playing': shown as soon as Fortnite runs (2 s tick)" ($w.Wanted)
    $script:FnWas = $false; Update-OverPlaying
    T "option 'Show only while playing': hidden again when Fortnite closes" (-not $w.Wanted)
    $script:Store.settings.overOnlyTryhard = $false; Update-OverlayWindows
    T 'option off again: shown' ($w.Wanted)
    # Overlays page: one click on a tile switch shows that overlay and selects it
    Show-Page 'Overlays'; Pump 100
    $ms = $u.OverTiles['mouse'].Switch
    Send-Click $ms; Pump 50
    $mw = $script:OverWins['mouse']
    T 'Overlays page: mouse tile switch on top, one click = mouse overlay shown and selected' ((Test-OnTop $ms) -and $script:Cur.over.mouse.on -and $mw -and $mw.Wanted -and (Get-OverKind) -eq 'mouse' -and $u.OverTiles['mouse'].Tile.Selected)
    Send-Click $ms; Pump 50
    T 'Overlays page: second click = mouse overlay hidden' (-not $script:Cur.over.mouse.on -and -not $mw.Wanted)
    Send-Click $u.OverTabs (Get-SegX $u.OverTabs 1)
    T 'Overlays page: Customise tab shows the key picker' ($script:OverTab -eq 1 -and $u.OverPicker.Visible -and $u.OverPicker.PickMode)
    Send-Click $u.OverTabs (Get-SegX $u.OverTabs 0)
    # Move on screen: the overlays take clicks only while the Overlays page is shown
    Send-Click $u.OverMoveBtn
    T 'Move on screen: one click = move mode, the overlay takes the mouse, button reads Done' ($script:OverEdit -and $w.EditMode -and $u.OverMoveBtn.Text -eq 'Done')
    Send-Click $script:Nav['Home']
    T 'Move on screen: leaving the page ends move mode (overlay click-through again)' (-not $script:OverEdit -and -not $w.EditMode -and $w.Wanted)
    Show-Page 'Overlays'; Send-Click $u.OverMoveBtn
    $f.Hide(); Pump 100
    T 'Move on screen: hiding the window ends move mode' (-not $script:OverEdit -and -not $w.EditMode)
    $f.Show(); Pump 100
    $script:OverEdit = $true; Show-Page 'Screen'; Update-OverlayWindows
    T 'Move on screen: never kept while another page is shown' (-not $script:OverEdit -and -not $w.EditMode)
    # --- Overlays page: fade when idle, per-overlay hotkey, stream capture (Set-OverStream) ---
    Show-Page 'Overlays'; Pump 100
    Send-Click $u.OverTiles['wasd'].Name; Pump 50
    Send-Click $u.OverTabs (Get-SegX $u.OverTabs 0); Pump 50
    Send-Click $u.OverFade (Get-SegX $u.OverFade 2); Pump 50
    $w = $script:OverWins['wasd']
    T 'Fade when idle: 5 s stored on the WASD overlay and given to its window' ($script:Cur.over.wasd.fade -eq 5 -and $w.R.FadeDelay -eq 5 -and $u.OverFadeTo.Enabled)
    Send-Click $u.OverFadeTo (Get-SegX $u.OverFadeTo 1); Pump 50
    T 'Fade when idle: Dim = fades to 30 %' ($script:Cur.over.wasd.fadeTo -eq 30)
    Send-Click $u.OverFade (Get-SegX $u.OverFade 0); Pump 50
    T 'Fade when idle: Off again' ($script:Cur.over.wasd.fade -eq 0 -and $w.R.FadeDelay -eq 0)
    T 'Hotkey box follows the selected overlay' ($u.OverHk.Tag -eq 'ovWasd')
    $qmWas = $script:Store.settings.quickMenu; $script:Store.settings.quickMenu = $false   # the tests never register a real global key
    $u.OverHk.Value = 'Ctrl + Alt + 9'; Set-HotkeyFromBox $u.OverHk; Pump 50
    T 'Hotkey: stored for the WASD overlay' ((Get-HotkeyBinding 'ovWasd') -eq 'Ctrl + Alt + 9')
    $was = [bool]$script:Cur.over.wasd.on
    Invoke-ModuleHotkey 'ovWasd'; Pump 50
    T 'Hotkey: toggles only that overlay' ([bool]$script:Cur.over.wasd.on -ne $was -and $u.OverTiles['wasd'].Switch.Checked -eq [bool]$script:Cur.over.wasd.on)
    Invoke-ModuleHotkey 'ovWasd'; Pump 50
    $script:OverSel = 2; Sync-OverlaysUi
    $u.OverHk.Value = 'Ctrl + Alt + 9'; Set-HotkeyFromBox $u.OverHk; Pump 50
    T 'Hotkey: the same combo on another overlay is refused (conflict)' ((Get-HotkeyBinding 'ovMouse') -eq '')
    $script:OverSel = 1; Sync-OverlaysUi
    $u.OverHk.Value = ''; Set-HotkeyFromBox $u.OverHk; Pump 50
    T 'Hotkey: cleared' ((Get-HotkeyBinding 'ovWasd') -eq '')
    $script:Store.settings.quickMenu = $qmWas
    T 'Overlays page: no streamer switches (they live in Settings > Streaming); Share is one More menu' (-not $u.OverStream -and -not $u.OverStreamOv -and $u.OverMore -and -not $u.OverShareImport -and @($u.OverMore.Tag).Count -ge 2)
    Set-OverStream $true $null; Pump 50
    T 'Hide from capture (Set-OverStream, as Settings calls it): streamer mode on, input overlays hidden from capture too' ($script:Store.settings.streamerMode -and -not $script:Store.settings.streamOverlays -and [CaptureGuard]::Enabled)
    Set-OverStream $null $true; Pump 50
    T 'Show overlays on stream: input overlays back for capture' ($script:Store.settings.streamOverlays -and [CaptureGuard]::Enabled -eq [bool]$script:Store.settings.streamerMode)
    Set-OverStream $false $null; Pump 50
    T 'Hide from capture off: streamer mode off' (-not $script:Store.settings.streamerMode -and -not [CaptureGuard]::Enabled)
    # --- custom key overlay: + tile, Add key (headless: the key poll never runs, presses are fed in), remove, arrange, rename, delete ---
    $script:OverTilePage = 0; Sync-OverlaysUi
    T 'Overlays page: "+ New overlay" tile on the first page, on top' ($u.OverNewTile.Visible -and (Test-OnTop $u.OverNewTile 20 20))
    Send-Click $u.OverNewTile 20 20; Pump 50
    $cid = $script:OverCustom; $ci = Get-OverItem $cid; $cw = $script:OverWins['c1']
    T "New overlay: one click creates c1, selects it, opens Customise, saves it in settings ($cid)" ($cid -eq 'c1' -and $ci -and $script:OverTab -eq 1 -and @($script:Store.settings.customOverlays).Count -eq 1 -and $u.OverTiles['c1'].Tile.Selected -and $u.OverTiles['c1'].Tile.Visible -and $u.OverAddKey.Visible)
    T 'New overlay: shown like the others (recorded window, custom kind, on the screen)' ($cw -and $cw.Wanted -and $cw.R.Kind -eq 4 -and $scr.IntersectsWith($cw.Bounds))
    Send-Click $u.OverAddKey; Pump 20
    T 'Add key: waits for a key, never polls when headless' ($script:OverCapture -eq 'key' -and -not $script:OverCapTimer.Enabled -and $u.OverAddKey.Text -eq 'Cancel')
    Step-OverCapture 1; Step-OverCapture 0; Step-OverCapture 2
    T 'Add key: the click on the button is not taken, the next button (RMB) is, and drawn' ($null -eq $script:OverCapture -and @($ci.keys) -contains 2 -and @($ci.keys) -notcontains 1 -and @($cw.R.Elems | Where-Object { $_.Label -eq 'RMB' }).Count -eq 1)
    Start-OverKeyCapture; Step-OverCapture 0; Step-OverCapture 0x1B
    T 'Add key: Esc cancels, nothing added' ($null -eq $script:OverCapture -and @($ci.keys).Count -eq 6)
    Switch-OverPicked 'K87'; Pump 20
    T 'Customise: a click on a key in the preview removes it' (@($ci.keys) -notcontains 87 -and @($cw.R.Elems | Where-Object { $_.Id -eq 'K87' }).Count -eq 0)
    Send-Click $u.OverOpt (Get-SegX $u.OverOpt 1); Pump 20
    T 'Arrange: one click = One row' ($ci.arr -eq 1 -and $cw.R.CustomArr -eq 1)
    Rename-OverCustom 'c1' 'Build keys'; Pump 20
    T 'Rename: tile and card show the new name, hotkey box follows (ovC1)' ($ci.name -eq 'Build keys' -and $u.OverTiles['c1'].Name.Text -eq 'Build keys' -and $u.OverName.Text -eq 'Build keys' -and $u.OverHk.Tag -eq 'ovC1')
    for ($n = 0; $n -lt 5; $n++) { [void](New-OverCustom) }
    T 'six custom overlays at most: the + tile goes, page arrows appear' (@(Get-OverCustomIds).Count -eq 6 -and @(Get-OverTileKeys) -notcontains 'new' -and $u.OverNext.Visible -and $null -eq (Add-CustomOverlay (Get-OverCustomList)))
    foreach ($id in 'c6', 'c5', 'c4', 'c3', 'c2', 'c1') { Remove-OverCustom $id -Force }
    Pump 20
    T 'Delete: overlays, windows and settings entries gone, a built-in overlay selected again' (@($script:Store.settings.customOverlays).Count -eq 0 -and -not $script:OverWins.ContainsKey('c1') -and -not $script:OverCustom -and $u.OverNewTile.Visible -and -not $u.OverNext.Visible)
    $script:OverTab = 0; Sync-OverlaysUi
    # --- press effect picker (Basics): one live key per effect, a click picks it ---
    Send-Click $u.OverAnim ([int]($u.OverAnim.Width * 0.7)) 30; Pump 20
    T 'Press effect: one click on the Glow key picks Glow for this overlay' ([int](Get-OverItem).anim -eq 3 -and $u.OverAnim.SelectedIndex -eq 3 -and $script:OverWins[(Get-OverKind)].R.Anim -eq 3)
    Send-Click $u.OverAnim ([int]($u.OverAnim.Width * 0.3)) 30; Pump 20
    Send-Click $script:Nav['Settings']; Pump 100

    # --- Crosshair: "Only while playing" (off by default; headless never draws the crosshair) ---
    Show-Page 'Crosshair'; Pump 100   # opens (and on first use builds) the page: $u.Studio / $u.CrossOnly exist only after that
    T 'Crosshair page built: studio and "Only while playing" switch' ($u.Studio -and $u.CrossOnly)
    if ($u.Studio -and $u.CrossOnly) {
        $mcWas = [bool]$script:Cur.mCross; $script:Cur.mCross = $true
        T 'Crosshair: "Only while playing" off by default = on screen all the time once switched on' (-not $u.CrossOnly.Checked -and -not $script:Store.settings.crossOnlyPlaying -and (Get-CrossWanted).Reason -eq 'always')
        Send-Click $u.CrossOnly; Pump 50
        T 'Crosshair: one click on "Only while playing" = waits for a game' ($script:Store.settings.crossOnlyPlaying -and $u.CrossOnly.Checked -and (Get-CrossWanted).Reason -eq 'waiting')
        Send-Click $u.CrossOnly; Pump 50
        T 'Crosshair: second click = all the time again' (-not $script:Store.settings.crossOnlyPlaying -and (Get-CrossWanted).Show)
        $script:Cur.mCross = $mcWas
        # --- Crosshair header: With Activate / Always / No takes the pill's place ---
        T 'Crosshair header: the choice at the shared place (y 27, 32 high), no On / Off pill' ($u.CrossMode.Visible -and $u.CrossMode.Top -eq 27 -and $u.CrossMode.Height -eq 32 -and -not $u.CrossOn.Visible)
        Set-ModuleMode 'crosshair' 'off'; Sync-ModeSwitch $u.CrossMode; Pump 20
        Send-Click $u.CrossMode (Get-SegX $u.CrossMode 1); Pump 50
        T 'Crosshair header: Always switches the crosshair on (the preset, Home and the choice agree)' ((Get-ModuleMode 'crosshair') -eq 'always' -and $script:Cur.mCross -eq $true -and (Get-ModuleActive 'crosshair'))
        Send-Click $u.CrossMode (Get-SegX $u.CrossMode 2); Pump 50
        T 'Crosshair header: No switches it off' ((Get-ModuleMode 'crosshair') -eq 'off' -and -not $script:Cur.mCross)
        # Only while playing: any picked game running (CS2 here) shows it, nothing running = waits
        $script:Cur.mCross = $true; $script:Store.settings.crossOnlyPlaying = $true
        $gwWas = $script:GameWas; $fnWas = $script:FnWas; $actWas = $script:Store.state.active
        $script:GameWas = $null; $script:FnWas = $false; $script:Store.state.active = $false
        T 'Crosshair: Only while playing, no game running = waits for the game' ((Get-CrossWanted).Reason -eq 'waiting' -and -not (Get-CrossWanted).Show)
        $script:GameWas = 'cs2.exe'
        T 'Crosshair: Only while playing, CS2 running = on screen (one rule for every picked game)' ((Get-CrossWanted).Show -and (Test-Playing))
        $script:GameWas = $gwWas; $script:FnWas = $fnWas; $script:Store.state.active = $actWas
        $script:Store.settings.crossOnlyPlaying = $false; $script:Cur.mCross = $mcWas
        # first open: Fortnite's key bindings (about 0.7 s) are read when the Keys tab is first shown, not while the page builds
        $u.Studio.ShowTab(4); Pump 50
        T 'Crosshair: the Keys tab reads Fortnite keys on its first visit (the page opened without it)' ($script:CrossKeys -or -not (Test-CrossFortnitePicked))
        $u.Studio.ShowTab(0)
    }

    # --- WP4: Optimization is split. PC boost panel (hosted by the Presets "PC boost" tab, here in a panel of its own),
    #     PC check page, Stats tabs Overlay / Alerts / History / Live, monitor overlay ---
    $al = Resolve-PageAlias 'Optimization'
    T 'PC boost: the old keys open the one PC boost page' ($al.Page -eq 'PcBoost' -and -not (Get-Command Build-PerfPage -ErrorAction SilentlyContinue) -and (Get-Command Build-PcCheckPage -ErrorAction SilentlyContinue))
    $script:BoostIO.IsAdmin = { $false }
    Set-BoostIncluded $false
    Send-Click $script:Nav['PcBoost']; Pump 100
    $pgb = $script:Pages['PcBoost']
    $sws = @($pgb.Tag.Boost | ForEach-Object { $h = $_; $h.Switches.Keys | ForEach-Object { $h.Switches[$_] } })
    T "PC boost: one page, three sections, 13 tweaks, everything off ($($sws.Count))" ($script:CurrentPage -eq 'PcBoost' -and @($pgb.Tag.Boost).Count -eq 3 -and $sws.Count -eq 13 -and @($sws | Where-Object { $_.Checked }).Count -eq 0)
    T 'PC boost: without admin rights, Restart as admin is offered' ($pgb.Tag.Admin -and $pgb.Tag.Admin.Visible)
    $rec = @(Get-All $pgb | Where-Object { $_ -is [TButton] -and $_.Text -eq 'Recommended' })[0]
    Send-Click $rec; Pump 100
    T 'PC boost: Recommended turns on the safe set, nothing applied while not playing' ((Test-SplitPartOn 'cpuclocks') -and (Test-SplitPartOn 'gamemode') -and -not (Test-SplitPartOn 'usbpower') -and -not (Test-BoostSnapshot))
    $undo = @(Get-All $pgb | Where-Object { $_ -is [TButton] -and $_.Text -eq 'Undo all' })[0]
    Send-Click $undo; Pump 100
    T 'PC boost: Undo all turns every tweak off' (@($sws | Where-Object { $_.Checked }).Count -eq 0 -and -not (Test-BoostIncluded))

    # --- PC check page: fake readers (read only anyway) ---
    $script:BoostIO.ProcSample = { @([pscustomobject]@{ Name = 'HarnessHeavy'; Cpu = 30.0; Ram = 900MB; Title = 'Heavy' }, [pscustomobject]@{ Name = 'svchost'; Cpu = 1.0; Ram = 100MB; Title = '' }) }
    $script:BoostIO.RegRead = { param($k, $n) if ($n -eq 'AutoGameModeEnabled') { 0 } else { $null } }
    $script:BoostIO.RegNames = { @() }; $script:BoostIO.Startup = { , @('a', 'b') }; $script:BoostIO.MouseGet = { , @(0, 0, 0) }
    $script:BoostIO.Disk = { [pscustomobject]@{ Name = 'C:'; Free = 200GB; Total = 500GB } }; $script:BoostIO.Memory = { [pscustomobject]@{ FreeKb = 8GB / 1KB; TotalKb = 16GB / 1KB } }
    $script:BoostIO.CleanRoots = { @() }
    Show-Page 'PcCheck'; Pump 150
    T 'PC check page: opens by name, scans on first open (headless = at once), no scan timer left' ($script:CurrentPage -eq 'PcCheck' -and $u.BoostHeavy -and $u.BoostHeavy.Items.Count -eq 2 -and -not $script:PcScanJob -and -not ($script:PcScanTimer -and $script:PcScanTimer.Enabled))
    $gmRow = @($u.BoostRows | Where-Object { $_.Label.Text -eq 'Game Mode' })[0]
    T "PC check: heaviest app first, Game Mode row with a Fix ($($u.BoostHeavy.Items.Count) apps)" ($u.BoostHeavy.Items[0].Title -eq 'HarnessHeavy' -and $gmRow -and $gmRow.Fix.Visible -and -not $u.BoostCloseApp.Enabled)
    T 'PC check: Clean up and the Fortnite shader cache are on this page' ($u.BoostClean.Visible -and $u.PfShaders.Visible -and $u.PfShaders.Enabled -and $u.PcShaderNote.Text -ne '')
    Send-Click $gmRow.Fix; Pump 50
    T 'PC check: Fix turns the PC boost switch on, the row turns green' ($script:Store.settings.boostGameMode -and -not $gmRow.Fix.Visible)
    Send-Click $u.BoostHeavy 40 20; Pump 50
    T 'PC check: a heavy app can be picked' ($u.BoostCloseApp.Enabled)
    Send-Click $u.BoostCloseApp; Pump 50
    T 'PC check: Close while playing adds it to the PC boost list' ((Get-OptKillList) -contains 'HarnessHeavy' -and $script:Store.settings.optKill -and -not $u.BoostCloseApp.Enabled)
    $r = Add-BoostCloseApp 'HarnessHeavy2'
    T 'PC check: the toast names where the app went' ($r.Message -match 'PC boost' -and $r.Message -match 'HarnessHeavy2')
    [void](Remove-OptKillApp 'HarnessFakeApp'); [void](Remove-OptKillApp 'HarnessHeavy'); [void](Remove-OptKillApp 'HarnessHeavy2'); $script:Store.settings.optKill = $false; $script:Store.settings.boostGameMode = $false
    Send-Click $u.BoostClean; Pump 50
    T "PC check: Clean up measures first, says when there is nothing ($($u.BoostCleanNote.Text))" ($u.BoostCleanNote.Text -eq 'Nothing to delete.')

    # --- Stats: page tabs Overlay / Alerts / History / Live ---
    Show-Page 'Stats'; Pump 100
    T "Stats page: own page with tabs, switch and hotkey ($($script:CurrentPage))" ($script:CurrentPage -eq 'Stats' -and $u.StTabs.Items[0] -eq 'Numbers' -and $u.StPanels[0].Visible -and $u.StHk.Tag -eq 'perf' -and $u.PageModes['Stats'].Visible -and $u.StOnly.Visible)
    T 'Stats page: tabs Overlay / Alerts / History / Live, Overlay first, no target selector' ((@($u.StTop.Items) -join ',') -eq 'Overlay,Alerts,History,Live' -and $u.StTop.SelectedIndex -eq 0 -and $u.StCards[0].Visible -and -not $u.StHosts[1])
    Send-Click $u.StTop (Get-SegX $u.StTop 1); Pump 100
    T 'Stats > Alerts: built on first open, off by default, sliders disabled, one switch per number' ($u.StHosts[1].Visible -and -not $u.StCards[0].Visible -and -not $u.OptAlertOn.Checked -and -not $u.OptAlertSliders['ping'].Slider.Enabled -and $u.OptAlertChips['ping'] -is [TToggle])
    Send-Click $u.OptAlertOn; Pump 50
    T 'Stats > Alerts: on, sliders enabled' ((Get-OptAlertConfig).on -and $u.OptAlertSliders['ping'].Slider.Enabled)
    Send-Click $u.OptAlertChips['cpu']; Pump 50
    T 'Stats > Alerts: a switch turns one number off' (-not (Get-OptAlertConfig).cpu.on -and -not $u.OptAlertSliders['cpu'].Slider.Enabled)
    $sl = $u.OptAlertSliders['ping'].Slider; Send-Click $sl 12; Pump 50
    T "Stats > Alerts: slider sets the ping threshold ($((Get-OptAlertConfig).ping.max))" ((Get-OptAlertConfig).ping.max -lt 100 -and (Get-OptAlertConfig).ping.max -eq $sl.Value)
    Show-OptAlertWindow @([pscustomobject]@{ L = 'Ping'; V = '120'; U = ' ms' }); Pump 50
    T 'alert window: headless = never shown' ($null -eq $script:OptAlertWin)
    Send-Click $u.OptAlertOn; Pump 50
    Send-Click $u.StTop (Get-SegX $u.StTop 2); Pump 100
    T 'Stats > History: empty list, compare waits for two sessions, recording on from the start' ($u.StHosts[2].Visible -and $u.OptHist.Items.Count -eq 0 -and -not $u.OptHistClear.Enabled -and $u.OptHistOn.Checked -and $script:Store.settings.optHistory)
    Send-Click $u.StTop (Get-SegX $u.StTop 3); Pump 100
    T 'Stats > Live: real FPS off, the followed game named, live numbers shown' ($u.StHosts[3].Visible -and -not $u.PfFps.Checked -and $u.StLiveTarget.Text -match '^Following Fortnite' -and $u.PfNow.Visible -and -not $u.StLiveFollow.Visible)
    [void](Set-PerfTarget 'custom' 'harnessgame'); Pump 50
    T 'Stats > Live: an app picked by hand in an older version is shown with a way back to the active game' ($u.StLiveTarget.Text -match '^Following harnessgame' -and $u.StLiveFollow.Visible)
    Send-Click $u.StLiveFollow; Pump 50
    T 'Stats > Live: back on the active game' ($u.StLiveTarget.Text -match '^Following Fortnite' -and -not $u.StLiveFollow.Visible)
    Send-Click $u.StTop (Get-SegX $u.StTop 0); Pump 100
    T 'Stats > Overlay: back, the other tabs hidden' ($u.StCards[0].Visible -and -not $u.StHosts[1].Visible -and -not $u.StHosts[3].Visible -and -not $u.PfNow.Visible)
    T 'Stats page: Numbers rows in step with the model' ($u.StRows['fps'].Sw.Checked -eq [bool](Get-StatsConfig).metrics.fps)
    Send-Click $u.StRows['ram'].Sw; Pump 50
    T 'Stats page: a row switch changes the stats config' ([bool](Get-StatsConfig).metrics.ram -eq $u.StRows['ram'].Sw.Checked)
    Send-Click $u.StTabs (Get-SegX $u.StTabs 1); Pump 50
    T 'Stats page: Look tab' ($u.StPanels[1].Visible -and -not $u.StPanels[0].Visible)
    Send-Click $u.StTabs (Get-SegX $u.StTabs 0); Pump 50
    Send-Click $u.PageModes['Stats'] (Get-SegX $u.PageModes['Stats'] 1); Pump 100
    $po = $script:PerfOverlay
    T "monitor overlay: shown, topmost, on the screen ($(if ($po) { $po.Bounds }))" ($po -and $po.Wanted -and $po.TopMost -and $po.Width -gt 10 -and $scr.IntersectsWith($po.Bounds))
    $f.Hide(); Pump 100; Update-PerfUi
    T 'monitor overlay kept when the window is hidden to the tray' ($po.Wanted)
    $f.Show(); Pump 100
    Send-Click $u.PageModes['Stats'] (Get-SegX $u.PageModes['Stats'] 2); Pump 100
    T 'monitor switch off: overlay hidden (its own switch decides, not the heart)' (-not $po.Wanted -and -not (Get-PerfOptions).Monitor)
    Send-Click $script:Nav['Modules']; Pump 100
    T 'Stats page left: monitor still off' ($script:CurrentPage -eq 'Modules' -and -not $po.Wanted)

    # --- Controller page: Response tab, preset, slider, crosshair switch, vibration (headless: the pad is never read or vibrated) ---
    Show-Page 'Controller'; Pump 100
    Send-Click $u.PcTabs (Get-SegX $u.PcTabs 1); Pump 100
    T 'Controller: one click opens the Response tab' ($u.PcPanels[1].Visible -and -not $u.PcPanels[0].Visible)
    Update-PadLive
    T "Response live view: demo values, shaped below raw ($($u.PcRaw.Text) -> $($u.PcShaped.Text))" ($u.PcRaw.Text -ne '0%' -and [int]($u.PcShaped.Text.TrimEnd('%')) -lt [int]($u.PcRaw.Text.TrimEnd('%')))
    Send-Click $u.PcPresets (Get-SegX $u.PcPresets 1); Pump 50
    T 'Response: preset Precise aim sets the right stick curve' ((Get-PadTune).preset -eq 'Precise aim' -and (Get-PadTune).rCurve -eq 40 -and $u.PcCurve.Slider.Value -eq 40 -and [PadCurve]::Right.Curve -eq 40)
    $cs = $u.PcCurve.Slider; Send-Click $cs 12; Pump 50
    T "Response: a slider click changes the curve ($($cs.Value)), preset becomes custom" ($cs.Value -lt 40 -and (Get-PadTune).rCurve -eq $cs.Value -and (Get-PadTune).preset -eq 'Custom' -and $u.PcPresets.SelectedIndex -eq -1)
    Send-Click $u.PcStickSel (Get-SegX $u.PcStickSel 0); Pump 50
    T 'Response: left stick selected, its values shown' ($script:PadEditStick -eq 'l' -and $u.PcCurve.Slider.Value -eq (Get-PadTune).lCurve)
    $cw = [bool](Get-PadTune).cross; Send-Click $u.PcCross; Pump 50
    T 'Response: Shape FastConfig crosshair follow flips the setting and the crosshair maths' ($u.PcCross.Text -eq 'Crosshair follows shaped stick' -and [bool](Get-PadTune).cross -ne $cw -and [PadCurve]::CrossUsesCurve -eq [bool](Get-PadTune).cross)
    Send-Click $u.PcCross; Pump 50
    T 'Response: says preview and crosshair only, with a tooltip' ($u.PcPill.Text -eq 'Preview only' -and $u.PcPill.Visible -and $u.PcTips.GetToolTip($u.PcPill) -match 'only READS' -and $u.PcTips.GetToolTip($u.PcCross) -match 'follows the shaped stick')
    T 'Response: For the game tiles shown' ($u.PcTiles[1].Label.Text -eq 'Right stick dead zone' -and $u.PcTiles[1].Value.Text -match '^\d+%$' -and $u.PcTiles[2].Label.Text -eq 'Aim curve')
    $script:PadCopied = $null; Send-Click $u.PcCopy; Pump 50
    T 'Response: Copy values copies the game values' ($script:PadCopied -match 'Right stick dead zone' -and $script:PadCopied -match 'Aim curve')
    Send-Click $u.PcTabs (Get-SegX $u.PcTabs 0); Pump 50
    # every tab strip / selector fits inside its parent and is never under the opaque page title (Optimization tabs were clipped)
    $segBad = foreach ($pk in @($script:Pages.Keys)) {
        $pgc = $script:Pages[$pk]; $ttl = @($pgc.Controls | Where-Object { $_.Name -eq 'PageTitle' })[0]
        foreach ($sg in @(Get-All $pgc | Where-Object { $_ -is [Segmented] })) {
            $r = $sg.Bounds; $pa = $sg.Parent; while ($pa -and $pa -ne $pgc) { $r.Offset($pa.Left, $pa.Top); $pa = $pa.Parent }
            if ($sg.Left -lt 0 -or $sg.Right -gt $sg.Parent.Width -or ($ttl -and $ttl.Bounds.IntersectsWith($r))) { "$pk/$(@($sg.Items) -join '|')" }
        }
    }
    T "Segmented: every one inside its parent, none under a page title ($(@($segBad) -join ', '))" (@($segBad).Count -eq 0 -and @($script:Pages.Keys) -contains 'PcCheck' -and @($script:Pages.Keys) -contains 'Controller')
    # drift result: a resting test with the right stick pulled up-left (samples injected, the pad is never read)
    $L = New-Object Collections.Generic.List[double]; $Z = New-Object Collections.Generic.List[double]; $RX = New-Object Collections.Generic.List[double]; $RY = New-Object Collections.Generic.List[double]
    for ($k = 0; $k -lt 120; $k++) { $L.Add(0.0); $Z.Add(0.0); $RX.Add(-0.07); $RY.Add(0.07) }
    $script:Meas = @{ Start = Get-Date; Lx = $L; Ly = $Z; Rx = $RX; Ry = $RY }
    Complete-DriftTest; Pump 50
    T "Drift result: plain verdict, stick, direction, one dead zone ($($u.DriftVerdict.Text) / $($u.DriftZone.Text))" ($u.DriftVerdict.Text -eq 'Drift: strong' -and $u.DriftLine.Text -match '^Right stick pulls up-left' -and $u.DriftZone.Text -match '^\d+%$' -and $u.DriftCopy.Enabled -and $u.DriftMain.Visible)
    $script:PadCopied = $null; Send-Click $u.DriftCopy; Pump 50
    T "Drift result: Copy gives the dead zone ($script:PadCopied)" ($script:PadCopied -eq "Right stick dead zone: $($u.DriftZone.Text)")
    Send-Click $u.DriftMore; Pump 50
    T 'Drift result: Details opens the per-stick numbers and history' ($u.DriftDetail.Visible -and -not $u.DriftMain.Visible -and $u.DriftR.Text -match 'Right stick drifts' -and $u.DriftMore.Text -eq 'Back to result')
    Send-Click $u.DriftMore; Pump 50
    T 'Drift result: Back to result' ($u.DriftMain.Visible -and -not $u.DriftDetail.Visible)
    T 'Response: For the game uses the drift test dead zone' ($u.PcTiles[1].Sub.Text -eq 'from drift test' -or [int]($u.PcTiles[1].Value.Text.TrimEnd('%')) -ge [int]($u.DriftZone.Text.TrimEnd('%')))
    $rc = $script:PadRumbleCalls; Send-Click $u.PcVibBtn; Pump 50
    T 'Vibration test: one click = one request, nothing sent to a real pad' ($script:PadRumbleCalls -eq $rc + 1 -and -not [PadProbe]::Rumbling)

    # --- first-run screen (off-screen like the window): tiles, Continue / Skip, Home "Game" selector, per-game switches, My games ---
    Write-Host 'First-run screen, per-game profiles (the "game" is an empty file, never started)' -ForegroundColor Cyan
    $fakeExe = Join-Path $data 'games\cs2.exe'; New-Item -ItemType Directory -Force (Split-Path $fakeExe) | Out-Null; [IO.File]::WriteAllBytes($fakeExe, [byte[]]@())
    Send-Click $script:Nav['Home']
    T 'harness data: Fortnite active, only Fortnite picked, no Game selector on Home' ((Get-ActiveGameId) -eq 'fortnite' -and -not $u.HomeGame.Visible)
    $script:Store.settings.firstRunDone = $false
    Show-FirstRunIfNeeded; Pump 50
    T 'first run: games first = Fortnite chip (on), Add a game (.exe), no catalog list, no search box' ((Test-FirstRunShown) -and $script:FrStep -eq 'games' -and $u.FrFort.Selected -and $u.FrFort.Visible -and $u.FrAddExe.Text -eq 'Add a game (.exe)' -and -not $u.FrSearch -and $u.FrTiles.Count -eq 1 -and $u.FrGo.Enabled)
    $frTiles = $u.FrTiles
    Send-Click $u.FrFort
    T 'first run: no game picked = still allowed to go on (Next enabled)' (-not $u.FrFort.Selected -and $u.FrGo.Enabled -and $script:FrSel.Count -eq 0)
    Send-Click $u.FrFort
    Select-FirstRunTile 'add' $fakeExe; Pump 50
    T 'first run: the .exe of a known game becomes a removable chip' ($frTiles['cs2'].Tile.Selected -and $frTiles['cs2'].Tile.Removable -and $frTiles['cs2'].Tile.Title -eq 'Counter-Strike 2' -and -not $frTiles.Contains('exe:cs2'))
    Send-Click $u.FrTiles['cs2'].Tile; Pump 50
    T 'first run: clicking a chip removes it' (-not $script:FrSel.Contains('cs2') -and -not $u.FrTiles.Contains('cs2'))
    Select-FirstRunTile 'add' $fakeExe; Pump 50
    T "first run: six steps ($(@(Get-FirstRunSteps) -join ','))" ((@(Get-FirstRunSteps) -join ',') -eq 'games,render,screen,colours,cross,try')
    Send-Click $u.FrGo; Pump 50
    T 'first run: rendering mode step, Performance by default' ($script:FrStep -eq 'render' -and $script:Fr.Render -eq 'es31' -and $u.FrChoice['res31'].Selected)
    Send-Click $u.FrGo; Pump 50
    T 'first run: screen step, native by default' ($script:FrStep -eq 'screen' -and $script:Fr.Screen -eq 'native')
    $env:TRYHARD_GPU_WAS = $env:TRYHARD_GPU; $env:TRYHARD_GPU = 'AMD Radeon RX 7800'
    Send-Click $u.FrGo; Pump 50
    $env:TRYHARD_GPU = $env:TRYHARD_GPU_WAS
    $resWas = (@(Get-CurrentResolution) -join 'x')
    $callsWas = $script:Calls.Count
    T 'first run: the screen step is followed by colours, the graphics card detected there, the screen as it was' ($script:FrStep -eq 'colours' -and $script:Fr.Vendor -eq 'amd' -and -not (Test-ScreenRecoveryNeeded))
    Select-FirstRunLook 'vivid'; Pump 50
    $liveWas = $script:Fr.Live
    Send-Click $u.FrGo; Pump 50
    T 'first run: colours are live on their step and put back when it is left' ($liveWas -and -not $script:Fr.Live -and $script:FrStep -eq 'cross')
    if ($script:Fr.Pad) { Switch-FirstRunInput 'pad' }; if ($script:Fr.Keyboard) { Switch-FirstRunInput 'keyboard' }
    T 'first run: the last picked control cannot be switched off' (($script:Fr.Keyboard -or $script:Fr.Pad) -and $u.FrGo.Enabled)
    $keyWas = [string]$script:Store.settings.quickMenuKey
    Send-Click $u.FrGo; Pump 50
    T 'first run: last step = Try it, with Finish and the quick menu key' ($script:FrStep -eq 'try' -and $u.FrGo.Text -eq 'Finish' -and -not $u.FrSkip.Visible)
    Switch-FirstRunTry; $onWas = [bool]$script:Fr.TryOn; Switch-FirstRunTry; Pump 50
    T 'first run: Activate then Back to normal leaves nothing active' ($onWas -and -not $script:Fr.TryOn -and -not $script:Store.state.active)
    if ($script:Calls.Count -gt $callsWas) { $script:Calls.RemoveRange($callsWas, $script:Calls.Count - $callsWas) }   # the fake display saw the tries: wanted
    $startWas = [string]$script:Store.settings.startMode
    Send-Click $u.FrGo; Pump 100
    $made = @(Get-Presets | ForEach-Object { [string]$_.name })
    T "first run: one preset per game, settings stored ($($made -join ' / '))" (-not (Test-FirstRunShown) -and $script:Store.settings.firstRunDone -and (@(Get-SelectedGameIds) -join ',') -eq 'fortnite,cs2' -and @($made | Where-Object { $_ -like 'My preset*' }).Count -eq 2 -and [string]$script:Store.settings.quickMenuKey -eq $keyWas -and [string]$script:Store.settings.startMode -eq $startWas)
    T 'Home: Game selector with both games' ($u.HomeGame.Visible -and $u.HomeGame.Items.Count -eq 2)
    Send-Click $script:Nav['Settings']; Pump 50
    Send-Click $u.MyGamesBtn; Pump 50
    T 'My games > Change: both picked, Save / Cancel' ((Test-FirstRunShown) -and $u.FrTiles['fortnite'].Tile.Selected -and $u.FrTiles['cs2'].Tile.Selected -and $u.FrGo.Text -eq 'Save' -and $u.FrBack.Text -eq 'Cancel' -and $u.FrSearch)
    # the same picker in Settings: a small search, Enter adds the first match, Backspace in the empty box removes the last chip
    $u.FrSearch.Text = 'valo'; Pump 50
    T 'picker (Settings): search valo = one chip Valorant with its mark' ($u.FrMatchChips.Count -eq 1 -and $u.FrMatchChips[0].Title -eq 'Valorant' -and $u.FrMatchChips[0].Sub -in 'Checked', 'Not checked')
    Send-Click $u.FrMatchChips[0]; Pump 50
    T 'picker (Settings): clicking a match picks it as a removable chip and empties the search' ($script:FrSel.Contains('valorant') -and $u.FrTiles.Contains('valorant') -and $u.FrSearch.Text -eq '' -and $u.FrMatchChips.Count -eq 0)
    $u.FrSearch.Text = 'apex'; Pump 50
    Send-BoxKey $u.FrSearch.Box 'Return'; Pump 50
    T 'picker (Settings): Enter adds the first match' ($script:FrSel.Contains('apex') -and $u.FrSearch.Text -eq '')
    $n0 = $script:FrSel.Count; $last = $script:FrSel[$n0 - 1]
    Send-BoxKey $u.FrSearch.Box 'Back'; Pump 50
    T 'picker (Settings): Backspace in an empty box removes the last chip' ($script:FrSel.Count -eq $n0 - 1 -and -not $script:FrSel.Contains($last))
    $u.FrSearch.Text = 'zzzz'; Pump 50
    T 'picker (Settings): no match says so and points at Add a game (.exe)' ($u.FrMatchChips.Count -eq 0 -and $u.FrSearchHint.Text -like '*Add a game (.exe)*')
    $u.FrSearch.Text = ''
    foreach ($i in @($script:FrSel)) { if ($i -notin 'fortnite', 'cs2') { Select-FirstRunTile $i } }; Pump 50
    foreach ($i in 'fortnite', 'cs2') { if (-not $script:FrSel.Contains($i)) { Select-FirstRunTile $i } }
    # Save is greyed with no game in Settings (the first run may go on without one)
    $keep = @($script:FrSel); foreach ($i in $keep) { Select-FirstRunTile $i }; Pump 50
    T 'picker (Settings): no game = Save disabled' (-not $u.FrGo.Enabled)
    foreach ($i in $keep) { Select-FirstRunTile $i }; Pump 50
    Send-Click $u.FrBack; Pump 50
    $before = @(Get-SelectedGameIds) -join ','
    Show-FirstRun -Replay; Pump 50; Invoke-FirstRunSkip; Pump 50
    T 'replay, Close setup: nothing changed' (-not (Test-FirstRunShown) -and (@(Get-SelectedGameIds) -join ',') -eq $before)
    Show-FirstRun; Pump 50; Invoke-FirstRunSkip; Pump 50
    T 'Skip setup: Fortnite with every option again' (-not (Test-FirstRunShown) -and (@(Get-SelectedGameIds) -join ',') -eq 'fortnite' -and (Get-ActiveGameId) -eq 'fortnite' -and $script:Nav['Game'].Visible)

    # --- WP6 block: Settings (start mode, closing, streaming checklist, shortcuts, danger fold), Backup page. Fake registry / Startup folder. ---
    $stIoWas = $script:StartupIO; $stMem = @{ run = @{}; lnk = @{} }
    $script:StartupIO = @{
        GetRun = { param($Name) if ($stMem.run.ContainsKey($Name)) { [string]$stMem.run[$Name] } else { '' } }
        SetRun = { param($Name, $Value) $stMem.run[$Name] = $Value }
        RemoveRun = { param($Name) $stMem.run.Remove($Name) }
        FolderDir = { Join-Path $data 'fake-startup' }
        WriteLnk = { param($Path, $Target, $Arguments, $WorkDir) $stMem.lnk[$Path] = @{ Target = $Target; Arguments = $Arguments } }
        ReadLnk = { param($Path) if ($stMem.lnk.ContainsKey($Path)) { [pscustomobject]$stMem.lnk[$Path] } else { $null } }
        Procs = { @() }
    }
    Send-Click $script:Nav['Settings']; Pump 50
    T 'Settings: Shortcuts, Quick menu, Startup, Games, Game safety, Internet, Appearance, creator (closed), What''s new, Data and backup, Advanced header, then 4 folded cards' ($u.SCards.Count -eq 15 -and $u.SNet -and $u.SCreateBtn -and $u.SCreator -and $u.SWhatsNewCard -and $u.SSafety.Checked -and $u.SThemesCard -and $u.SFade -and $u.SFadeSpeed.Items.Count -eq 3 -and $u.SStartMode.Items.Count -eq 3 -and $u.SClose.Items.Count -eq 2 -and $u.SQuickBtn -and $u.SEditor -and $u.MyGamesBtn -and $u.SStream -and $u.SDangerReset -and $u.SDangerRemove -and $u.SMoreBtn -and $u.SMore.Count -eq 4 -and -not $u.SLang -and -not $u.SLaunch)
    $stacked = { @($u.SCards | Where-Object { ($u.SMoreOpen -or $u.SMore -notcontains $_) -and ($_ -ne $u.SCreatorCard -or $u.SCreatorOpen) }) }
    T 'Settings: shown cards stacked with no overlap' ((@(0..(@(& $stacked).Count - 2) | Where-Object { (@(& $stacked))[$_].Bottom -gt (@(& $stacked))[$_ + 1].Top }).Count) -eq 0)
    T 'Settings: order = Shortcuts, Quick menu, Startup and closing, Games, Game safety, ... Appearance, What''s new, Data and backup, then Advanced' ($u.SCards[1] -eq $u.SQuickBtn.Parent -and $u.SCards[2] -eq $u.SClose.Parent -and $u.SCards[3] -eq $u.MyGamesBtn.Parent -and $u.SCards[4] -eq $u.SSafetyCard -and $u.STheme.Parent -eq $u.SThemesCard -and $u.SLowFx.Parent -eq $u.SThemesCard -and $u.SThemesCard.Top -lt $u.SWhatsNewCard.Top -and $u.SWhatsNewCard.Top -lt $u.SDataCard.Top -and $u.SDataCard.Top -lt $u.SMoreHead.Top -and $u.SEditor.Parent -eq $u.SMore[0])
    T 'Settings: wording: Add a game (not Change), Switch everything off in Data and backup' ($u.MyGamesBtn.Text -eq 'Add a game' -and $u.SDangerReset.Text -eq 'Switch everything off' -and $u.SDangerReset.Parent -eq $u.SDataCard)
    # --- Themes: plain words, a clear Create a theme button, the creator (preview only until Save theme) ---
    $tcTexts = @(Get-All $u.SThemesCard | Where-Object { $_ -is [Windows.Forms.Label] } | ForEach-Object { $_.Text })
    T 'Themes: "Ready-made" and "Yours" (no "Built-in"), a Create a theme button on the themes card' ($tcTexts -contains 'Ready-made' -and $tcTexts -contains 'Yours' -and $tcTexts -notcontains 'Built-in' -and $u.SCreateBtn.Text -eq 'Create a theme' -and $u.SCreateBtn.Parent -eq $u.SThemesCard -and $u.SCreateBtn.Primary -and $u.SCreateBtn.Visible)
    T 'Create a theme: closed at first, out of the layout, nothing saved' (-not $u.SCreatorOpen -and -not $u.SCreatorCard.Visible -and @(Get-UserThemes).Count -eq 0)
    Send-Click $u.SCreateBtn; Pump 50
    T 'Create a theme: one click opens the creator under the themes, named for the player, nothing saved yet' ($u.SCreatorOpen -and $u.SCreatorCard.Visible -and $u.SCreatorCard.Top -gt $u.SThemesCard.Top -and $u.SCreator.Tag.Name.Text -eq 'My theme 1' -and @(Get-UserThemes).Count -eq 0 -and $u.SCreatorSave.Text -eq 'Save theme')
    T 'Create a theme: shown cards stacked with no overlap' ((@(0..(@(& $stacked).Count - 2) | Where-Object { (@(& $stacked))[$_].Bottom -gt (@(& $stacked))[$_ + 1].Top }).Count) -eq 0)
    Set-ThemeCreatorBlend $u.SCreator $true; Pump 50
    T 'Create a theme: a second colour is a preview only (nothing saved), its swatch shows' ($script:ThemePreview -and $script:ThemePreview.B -and -not $script:Store.settings.accent2 -and $u.SCreator.Tag.Swatches[2].Visible -and $u.SCreator.Tag.Blend.Checked)
    Send-Click $u.SCreatorCancel; Pump 50
    T 'Create a theme: Cancel drops the preview, the creator closes' (-not $u.SCreatorOpen -and -not $u.SCreatorCard.Visible -and -not $script:ThemePreview -and -not $script:Store.settings.accent2 -and @(Get-UserThemes).Count -eq 0)
    Send-Click $u.SCreateBtn; Pump 20; Set-ThemeCreatorBlend $u.SCreator $true; Pump 20; Show-Page 'Home'; Pump 30
    T 'Create a theme: leaving Settings drops an unsaved theme (creator closed, saved colours back)' (-not $u.SCreatorOpen -and -not $script:ThemePreview -and -not $script:Store.settings.accent2)
    Show-Page 'Settings'; Pump 50
    Send-Click $u.SCreateBtn; Pump 20; Set-ThemeCreatorBlend $u.SCreator $true; Pump 20; $u.SCreator.Tag.Name.Text = '   '
    Send-Click $u.SCreatorSave; Pump 20
    T 'Create a theme: Save theme without a name = refused, creator stays open, nothing saved' ($u.SCreatorOpen -and @(Get-UserThemes).Count -eq 0)
    $u.SCreator.Tag.Name.Text = 'Night grape'
    Send-Click $u.SCreatorSave; Pump 50
    T 'Create a theme: Save theme keeps it and uses it (userThemes, accent2), creator closed, one more tile' (-not $u.SCreatorOpen -and @(Get-UserThemes).Count -eq 1 -and @(Get-UserThemes)[0].name -eq 'Night grape' -and $script:Store.settings.accent2 -and -not $script:ThemePreview -and @($u.SPalettes).Count -eq 3)
    T 'Create a theme: the new theme is under "Yours"' (@(@(Get-ThemePalettes) | Where-Object { -not $_.BuiltIn }).Count -eq 1 -and -not $u.SMineNone.Visible)
    [void](Remove-UserTheme 'Night grape'); Set-AppTheme -Accent 'Lime' -Theme 'dark' -Save; Pump 20   # i18n-ok
    # --- What's new: the card, 5 to 8 short entries from src\data\whatsnew.json, English ---
    $wn = @(Get-All $u.SWhatsNewCard | Where-Object { $_ -is [Windows.Forms.Label] } | ForEach-Object { $_.Text }) -join ' | '
    $wnj = Get-WhatsNew
    T "What's new: a card with 5 to 8 entries from the data file ($($wnj.Items.Count))" ($u.SWhatsNewCard -and $wnj.Items.Count -ge 5 -and $wnj.Items.Count -le 8 -and $wnj.Version -eq '0.9.4' -and $u.SWhatsNewCard.Height -gt 150)
    T "What's new: says the simpler sidebar, the one Fortnite page, With Activate, the short setup" ($wn -match 'simpler sidebar' -and $wn -match 'One Fortnite page' -and $wn -match 'With Activate' -and $wn -match 'Shorter first setup')
    $oldPath = $script:WhatsNewPath; $script:WhatsNewPath = Join-Path $data 'nope.json'
    T "What's new: a missing or broken file = no entries, no error" (@((Get-WhatsNew).Items).Count -eq 0)
    $script:WhatsNewPath = $oldPath
    T 'Advanced: header says Advanced, closed by default (nothing remembered), the 5 cards out of the layout' ($u.SMoreBtn.Text.EndsWith('Advanced') -and -not $u.SMoreOpen -and -not (Get-UiFold 'settings') -and -not $u.SMore[0].Visible)
    $top0 = $u.SSpacer.Top
    Send-Click $u.SMoreBtn; Pump 20
    T 'Advanced: one click opens it, the state is saved (settings.uiOpen), layout grows' ($u.SMoreOpen -and (Get-UiFold 'settings') -and (@($script:Store.settings.uiOpen.Split(',')) -contains 'settings') -and $u.SSpacer.Top -gt $top0 + 400 -and $u.SMoreBtn.Text.StartsWith([string][char]0x25BE))
    T 'Advanced: opened cards stacked with no overlap, Remove my data last' ((@(0..(@(& $stacked).Count - 2) | Where-Object { (@(& $stacked))[$_].Bottom -gt (@(& $stacked))[$_ + 1].Top }).Count) -eq 0 -and $u.SCards[$u.SCards.Count - 1] -eq $u.SDangerCard)
    Send-Click $u.SMoreBtn; Pump 20
    T 'Advanced: a second click closes it and forgets it' (-not $u.SMoreOpen -and -not (Get-UiFold 'settings') -and (@($script:Store.settings.uiOpen.Split(',')) -notcontains 'settings') -and $u.SSpacer.Top -eq $top0)
    Set-UiFold 'settings' $true; Set-UiFold 'boost' $true; Set-UiFold 'settings' $true
    T 'Folds: names are kept once each, one fold does not touch another' ((Get-UiFold 'settings') -and (Get-UiFold 'boost') -and -not (Get-UiFold 'other') -and (@($script:Store.settings.uiOpen.Split(',') | Sort-Object) -join ',') -eq 'boost,settings')
    Set-UiFold 'boost' $false
    T 'Folds: closing one keeps the other; a bad name is ignored' (-not (Get-UiFold 'boost') -and (Get-UiFold 'settings') -and ((Set-UiFold 'Bad Name!' $true) -eq $null) -and $script:Store.settings.uiOpen -eq 'settings')
    Reset-UiFolds
    T 'Folds: Reset-UiFolds closes all' (-not (Get-UiFold 'settings') -and $script:Store.settings.uiOpen -eq '')
    $old = [pscustomobject]@{ theme = 'dark' }; $mg = Merge-Settings $old
    T 'Folds: an old settings file (no uiOpen) loads with every fold closed; a damaged value too' ($mg.uiOpen -eq '' -and (Merge-Settings ([pscustomobject]@{ uiOpen = 5 })).uiOpen -eq '' -and (Merge-Settings ([pscustomobject]@{ uiOpen = 'settings' })).uiOpen -eq 'settings' -and @((New-DefaultSettings).PSObject.Properties.Name) -contains 'uiOpen')
    # remembered across a rebuild: a fold left open comes back open
    Set-UiFold 'settings' $true; Set-SettingsMore (Get-UiFold 'settings')
    T 'Advanced: set from the saved state it opens (as at the next start)' ($u.SMoreOpen -and $u.SMore[0].Visible)
    Set-UiFold 'settings' $false; Set-SettingsMore $false
    Send-Click $u.SStartMode (Get-SegX $u.SStartMode 2) 17; Pump 50
    T 'Start with Windows: "When a game starts" = startMode game, watcher entry (fake registry), old switches follow' ($script:Store.settings.startMode -eq 'game' -and $script:Store.settings.startOnGame -and -not $script:Store.settings.startWithWindows -and (Get-StartupEntry).Mode -eq 'game' -and $u.SStartMode.SelectedIndex -eq 2)
    Send-Click $u.SStartMode (Get-SegX $u.SStartMode 1) 17; Pump 50
    T 'Start with Windows: "At sign-in" = Run entry, no game mode' ($script:Store.settings.startMode -eq 'login' -and $script:Store.settings.startWithWindows -and -not $script:Store.settings.startOnGame -and (Get-StartupEntry).Mode -eq 'login' -and $stMem.run.Count -eq 1)
    Send-Click $u.SStartMode (Get-SegX $u.SStartMode 0) 17; Pump 50
    T 'Start with Windows: Off removes the entry' ($script:Store.settings.startMode -eq 'off' -and (Get-StartupEntry).Mode -eq 'off' -and $stMem.run.Count -eq 0)
    Send-Click $u.SClose (Get-SegX $u.SClose 1) 17; Pump 50
    T 'Closing the window: Quit = closeAction quit, closeToTray false (the window code still reads it)' ($script:Store.settings.closeAction -eq 'quit' -and -not $script:Store.settings.closeToTray)
    Send-Click $u.SClose (Get-SegX $u.SClose 0) 17; Pump 50
    T 'Closing the window: Keep in tray = closeAction tray, closeToTray true' ($script:Store.settings.closeAction -eq 'tray' -and $script:Store.settings.closeToTray)
    Set-SettingsMore $true; Pump 20   # Streaming is under Advanced
    $script:Store.settings.streamerMode = $false; Sync-SettingsStream
    T 'Streaming: checklist greyed while "Hide FastConfig from captures" is off, every module ticked by default' (-not $u.SStreamKinds['crosshair'].Enabled -and $u.SStreamKinds['crosshair'].Checked -and $u.SStreamKinds['mic'].Checked)
    Send-Click $u.SStream; Pump 50
    T 'Streaming: switch on = streamer mode, capture guard on, checklist usable' ($script:Store.settings.streamerMode -and [CaptureGuard]::Enabled -and $u.SStreamKinds['crosshair'].Enabled)
    Send-Click $u.SStreamKinds['stats']; Pump 50
    T 'Streaming: unticking Stats hides it from capture only (streamShow, crosshair / overlays / Decor keep streamOverlays on)' (@($script:Store.settings.streamShow) -notcontains 'stats' -and @($script:Store.settings.streamShow) -contains 'crosshair' -and $script:Store.settings.streamOverlays -and [CaptureGuard]::StreamOverlaysVisible)
    foreach ($k in 'crosshair', 'overlays', 'decor') { Send-Click $u.SStreamKinds[$k]; Pump 20 }
    T 'Streaming: crosshair, input overlays and Decor all hidden = streamOverlays false (older readers)' (-not $script:Store.settings.streamOverlays -and -not [CaptureGuard]::StreamOverlaysVisible -and (@($script:Store.settings.streamShow) -join ',') -eq 'nowplaying,mic')
    foreach ($k in 'crosshair', 'overlays', 'decor', 'stats') { Send-Click $u.SStreamKinds[$k]; Pump 20 }
    T 'Streaming: ticked again = everything visible' (@($script:Store.settings.streamShow).Count -eq 6 -and $script:Store.settings.streamOverlays)
    Send-Click $u.SStream; Pump 50
    T 'Streaming: switch off = capture guard off' (-not $script:Store.settings.streamerMode -and -not [CaptureGuard]::Enabled)
    Set-SettingsMore $false
    [CaptureGuard]::SetShown($null)
    # shortcuts: an edited box stores, a clash is marked
    $u.HkBox_tryhard.Value = 'Ctrl + Alt + 4'; Set-HotkeyFromBox $u.HkBox_tryhard; Pump 20
    T 'Shortcuts: Activate box stores its combo' ((Get-HotkeyBinding 'tryhard') -eq 'Ctrl + Alt + 4')
    $script:Store.settings.quickMenuKey = 'Ctrl + Alt + 4'; $script:Store.settings.quickMenu = $true; Sync-ShortcutsList   # a clash can only come from old data now
    T 'Shortcuts: two modules in use with the same combo = both rows marked Conflict' ($u.HkConf_tryhard.Visible -and $u.HkConf_quick.Visible)
    Set-HotkeyBinding 'quick' ''; Set-HotkeyBinding 'tryhard' ''; Sync-ShortcutsList
    T 'Shortcuts: marks gone once the clash is gone' (-not $u.HkConf_tryhard.Visible -and -not $u.HkConf_quick.Visible)
    # --- findability: key conflicts, clearing keys, the invisible first-version key, Reset everything ---
    & {
        . (Join-Path $script:Root 'src\app\QuickMenuPage.ps1')
        function Update-QuickMenuHotkey { $true }   # never a global key from a test
        $s = $script:Store.settings
        $was = @{ q = $s.quickMenu; qk = $s.quickMenuKey; hk = $s.hotkey; hke = $s.hotkeyEnabled; sm = $s.startMode }
        $callsWas = $script:Calls.Count
        $s.quickMenuKey = 'F8'; $s.quickMenu = $true
        T 'Keys: conflict names the action as it is shown ("Activate / Back to normal")' ((Find-HotkeyConflict 'quick' 'Ctrl + Alt + 4') -eq $null -and (Get-HotkeyName 'tryhard') -eq 'Activate / Back to normal')
        Set-HotkeyBinding 'tryhard' 'Ctrl + Alt + 4'
        $u.HkBox_crosshair.Value = 'Ctrl + Alt + 4'; Set-HotkeyFromBox $u.HkBox_crosshair; Pump 20
        T 'Keys: a taken combo is refused and the box keeps its old value' ((Get-HotkeyBinding 'crosshair') -ne 'Ctrl + Alt + 4' -and $u.HkBox_crosshair.Value -eq (Get-HotkeyBinding 'crosshair') -and (Find-HotkeyConflict 'crosshair' 'Ctrl + Alt + 4') -eq 'Activate / Back to normal')
        Set-HotkeyBinding 'quick' ''; Set-HotkeyBinding 'tryhard' 'F8'
        T 'Keys: quick menu not switched on while its key belongs to Activate' ((Set-QuickMenuEnabled $true) -eq $false -and -not $s.quickMenu)
        $script:FrWasKeys = $script:Fr; $script:Fr = @{ Key = 'F9'; KeyTouched = $false }
        Set-FirstRunKey 'F8'
        T 'Keys: first setup refuses a key another action holds' ($script:Fr.Key -eq 'F9' -and -not $script:Fr.KeyTouched)
        $script:Fr = $script:FrWasKeys
        Set-HotkeyBinding 'tryhard' ''
        T 'Keys: once the key is free the quick menu switches on' ((Set-QuickMenuEnabled $true) -eq $true -and $s.quickMenu)
        T "Keys: overlay shortcuts are named like their tile ($(Get-HotkeyName 'ovWasd'))" ((Get-HotkeyName 'ovWasd') -eq (Get-OverlayOsdTitle 'wasd'))
        # clearing
        foreach ($k in 'tryhard', 'crosshair', 'overlays', 'ovWasd') { Set-HotkeyBinding $k "Ctrl + Alt + $(@{ tryhard = 5; crosshair = 6; overlays = 7; ovWasd = 8 }[$k])" }
        Sync-HotkeysCard
        T 'Keys: On-screen keys on / off has its own box in Settings' ($null -ne $u.HkBox_overlays -and $u.HkBox_overlays.Value -eq 'Ctrl + Alt + 7')
        foreach ($k in 'tryhard', 'crosshair', 'overlays') { $b = $u["HkBox_$k"]; $b.Value = ''; Set-HotkeyFromBox $b }
        Set-HotkeyBinding 'ovWasd' ''
        $q = $u.HkBox_quick; $q.Value = ''; Set-HotkeyFromBox $q; Pump 20
        T 'Keys: clearing a box removes the shortcut' (-not (Get-HotkeyBinding 'tryhard') -and -not (Get-HotkeyBinding 'crosshair') -and -not (Get-HotkeyBinding 'overlays') -and -not (Get-HotkeyBinding 'ovWasd'))
        T 'Keys: clearing the menu key switches the quick menu off (the key is remembered)' (-not $s.quickMenu -and $s.quickMenuKey -eq 'F8')
        # the first version's Activate key has no box in V1
        $full = Test-FullProduct
        function Test-FullProduct { $false }
        $s.hotkey = 'Ctrl + Alt + T'; $s.hotkeyEnabled = $true; Update-HotkeyRegistration | Out-Null
        T 'Old key: moved to the visible Activate shortcut and switched off' (-not $s.hotkeyEnabled -and (Get-HotkeyBinding 'tryhard') -eq 'Ctrl + Alt + T')
        $s.hotkey = 'Ctrl + Alt + Y'; $s.hotkeyEnabled = $true; Update-HotkeyRegistration | Out-Null
        T 'Old key: an Activate shortcut already set is kept, the old one goes off' (-not $s.hotkeyEnabled -and (Get-HotkeyBinding 'tryhard') -eq 'Ctrl + Alt + T')
        Set-HotkeyBinding 'tryhard' ''; Set-HotkeyBinding 'crosshair' 'Ctrl + Alt + Y'
        $s.hotkeyEnabled = $true; Update-HotkeyRegistration | Out-Null
        T 'Old key: not moved onto a combo in use, switched off' (-not $s.hotkeyEnabled -and -not (Get-HotkeyBinding 'tryhard'))
        Set-HotkeyBinding 'crosshair' ''
        # the Activate shortcut says why nothing happened
        & { function Switch-TryhardMode { $script:TryhardNothing = $true; $false }; Invoke-ModuleHotkey 'tryhard' }
        T "Keys: Activate with nothing to apply says so ($($script:OsdLast))" ($script:OsdLast -eq 'FastConfig|Nothing to apply. Turn on a part first.')
        $script:TryhardNothing = $false
        # Reset everything ends "On all the time" too
        Set-ModuleSettingList 'alwaysOn' @('crosshair', 'overlays'); Sync-AlwaysOn; Pump 50
        $wasOn = (Get-ModuleActive 'crosshair') -and (Get-ModuleActive 'overlays')
        Invoke-UiResetAll -Force; Pump 50
        Sync-AlwaysOn; Pump 50
        T 'Reset everything: "On all the time" cleared, nothing comes back' ($wasOn -and @(Get-AlwaysOnIds).Count -eq 0 -and -not (Get-ModuleActive 'crosshair') -and -not (Get-ModuleActive 'overlays'))
        if ($script:Calls.Count -gt $callsWas) { $script:Calls.RemoveRange($callsWas, $script:Calls.Count - $callsWas) }   # the fake display saw Back to normal: wanted
        # the first setup's last step shows the startup choice in force
        $s.startMode = 'game'; $frWas = $script:Fr; Initialize-FirstRunState
        T 'First setup replay: start-with-Windows shows Yes when it is on' ($script:Fr.Startup -and $script:Fr.StartupWas)
        $script:Fr = $frWas; $s.startMode = $was.sm
        # the Settings list leads to where the other keys are set
        Open-ShortcutPlace 'ovPad'; Pump 50
        T 'Shortcuts list: the controller overlay row opens Overlays on that tile' ($script:CurrentPage -eq 'Overlays' -and (Get-OverKind) -eq 'pad')
        Open-ShortcutPlace 'npNext'; Pump 50
        T 'Shortcuts list: a music row opens Now playing on its keys tab' ($script:CurrentPage -eq 'NowPlaying' -and $u.NpAdvPanels[6].Visible)
        Show-Page 'Crosshair'; Pump 50
        T 'Crosshair page: its on / off shortcut box is in the header' ($null -ne $u.CrossHk -and $u.CrossHk.Visible -and $u.CrossHk.Left -gt 0 -and $u.CrossHk.Width -ge 80)
        T 'Crosshair page: With Activate / Always / No in the header, then the shortcut' ($u.CrossMode.Visible -and -not $u.Studio.ModuleSwitch.Visible -and $u.CrossHk.Left -ge $u.CrossMode.Right -and $u.CrossHk.Right -le $u.Studio.ViewSwitch.Left)
        $s.quickMenu = $was.q; $s.quickMenuKey = $was.qk; $s.hotkey = $was.hk; $s.hotkeyEnabled = $was.hke
        Save-Store; Show-Page 'Settings'; Sync-ShortcutsList; Pump 50
    }
    # danger zone fold
    T 'Remove my data: backing out of the "Export first?" question changes nothing' ((Invoke-UiRemoveData '' 0) -eq $false -and (Test-Path $script:App.DataDir))
    # Backup page
    Show-Page 'Backup'; Pump 100   # a Library tool now (Settings > Help has no Backup button)
    T 'Backup page opens (a tool: no pill), it counts your data' ($script:CurrentPage -eq 'Backup' -and $u.BkInfo.Text -match 'preset' -and $u.BkExport -and $u.BkImport)
    $bk2 = Join-Path $data 'page.fcbackup'; Invoke-UiExportBackup $bk2
    T 'Backup page: export writes the file and shows the result line' ((Test-Path $bk2) -and $u.BkResult.Text -match '^Saved:')
    $script:StartupIO = $stIoWas
    Send-Click $script:Nav['Home']
    T 'Skip: Graphics row back on Home, no Game selector' ($u.ModGfx.Visible -and -not $u.HomeGame.Visible -and (Test-HomeRowsPacked))
    T 'first run: no game started, nothing applied' (@($script:Calls).Count -eq 0)
    Send-Click $script:Nav['Home']

    # --- Decor page: empty state, text and picture items, tile switch, show modes, item hotkey, Move, delete ---
    Write-Host 'Decor: items, show modes, hotkey (windows recorded, never shown)' -ForegroundColor Cyan
    $script:Store.settings.decorItems = @()
    Show-Page 'Decor'; Pump 100
    T 'Decor page: opens, module now in use, empty state with Add picture / Add text' ($script:CurrentPage -eq 'Decor' -and (Test-ModuleOn 'decor') -and $u.DecorEmpty.Visible -and $u.DecorEmptyPic.Visible -and -not $u.DecorTabs.Visible -and (Test-OnTop $u.DecorEmptyText))
    Send-Click $u.DecorEmptyText; Pump 50
    $d1 = Get-DecorItem (Get-DecorList) 'd1'; $dw1 = $script:DecorWins['d1']
    T 'Add text: one click = one text item, Look tab, its window wanted, tile shown' (@(Get-DecorList).Count -eq 1 -and $d1.kind -eq 'text' -and $script:DecorTab -eq 1 -and $u.DecorTextIn.Visible -and $dw1 -and $dw1.Wanted -and $u.DecorTiles[0].Tile.Visible -and -not $u.DecorEmpty.Visible)
    $u.DecorTextIn.Text = 'gg ez'; Pump 20
    $d1 = Get-DecorItem (Get-DecorList) 'd1'
    T 'typing: text and name follow, tile renamed, renderer updated' ($d1.text -eq 'gg ez' -and $d1.name -eq 'gg ez' -and $u.DecorTiles[0].Name.Text -eq 'gg ez' -and $script:DecorR['d1'].Text -eq 'gg ez' -and [object]::ReferenceEquals($dw1.R, $script:DecorR['d1']))
    Send-Click $u.DecorTabs (Get-SegX $u.DecorTabs 0); Pump 20
    $u.DecorScale.Slider.Value = 150; Pump 20
    T 'Basics: Size slider = item scale and window picture' ($script:DecorTab -eq 0 -and (Get-DecorItem (Get-DecorList) 'd1').scale -eq 150 -and $dw1.R.Scale -eq 150)
    $pic = Join-Path $data 'decor-test.png'
    $bm = Microsoft.PowerShell.Utility\New-Object Drawing.Bitmap 40, 30; $gg = [Drawing.Graphics]::FromImage($bm); $gg.Clear([Drawing.Color]::Orange); $gg.Dispose(); $bm.Save($pic, [Drawing.Imaging.ImageFormat]::Png); $bm.Dispose()
    $d2 = New-DecorPicture $pic; Pump 20
    T 'Add picture (path given, no dialog): copied into the data folder, selected, its window wanted' ($d2 -and $d2.kind -eq 'image' -and (Test-Path (Join-Path (Get-DecorDir) $d2.file)) -and $script:DecorSel -eq $d2.id -and $script:DecorWins[$d2.id].Wanted -and $script:DecorTab -eq 0 -and $u.DecorShow.Visible -and $d2.scale -eq 100)
    Send-Click $u.DecorTiles[1].Switch; Pump 20
    T 'tile switch: one click = picture off, window hidden, switch off' (-not (Get-DecorItem (Get-DecorList) $d2.id).on -and -not $script:DecorWins[$d2.id].Wanted -and $u.DecorTiles[1].State.Text -eq '' -and -not $u.DecorTiles[1].Switch.Checked)
    Send-Click $u.DecorTiles[0].Name; Pump 20
    T 'tile click selects the text item' ($script:DecorSel -eq 'd1' -and $u.DecorTiles[0].Tile.Selected -and $u.DecorName.Text -eq 'gg ez')
    Send-Click $u.DecorTabs (Get-SegX $u.DecorTabs 0); Pump 20
    Send-Click $u.DecorShow (Get-SegX $u.DecorShow 1); Pump 20
    T 'While playing: hidden outside a game, tile says Waiting' ((Get-DecorItem (Get-DecorList) 'd1').show -eq 'playing' -and -not $dw1.Wanted -and $u.DecorTiles[0].State.Text -eq 'Waiting')
    $script:FnWas = $true; Update-DecorPlaying
    T 'While playing: Fortnite starts = shown (2 s tick)' ($dw1.Wanted)
    $script:FnWas = $false; Update-DecorPlaying
    T 'While playing: game closed = hidden again' (-not $dw1.Wanted)
    Send-Click $u.DecorShow (Get-SegX $u.DecorShow 2); Pump 20
    T 'Shortcut mode: hidden until its shortcut, note asks for one' (-not $dw1.Wanted -and $u.DecorTiles[0].State.Text -eq 'Shortcut' -and $u.DecorShowNote.Text -match 'Set a shortcut')
    T 'Hotkey box follows the selected item' ($u.DecorHk.Tag -eq 'ovD1')
    $qmWas = $script:Store.settings.quickMenu; $script:Store.settings.quickMenu = $false
    $u.DecorHk.Value = 'Ctrl + Alt + 8'; Set-HotkeyFromBox $u.DecorHk; Pump 20
    T 'Hotkey: stored for this item, note names it' ((Get-HotkeyBinding 'ovD1') -eq 'Ctrl + Alt + 8' -and $u.DecorShowNote.Text -match 'Ctrl \+ Alt \+ 8')
    Invoke-ModuleHotkey 'ovD1'; Pump 20
    T "Hotkey: shows it, notice prepared but never on the real screen ($($script:OsdLast))" ($dw1.Wanted -and $script:OsdLast -eq 'gg ez|On' -and -not ($script:Osd -and $script:Osd.Visible))
    Invoke-ModuleHotkey 'ovD1'; Pump 20
    T 'Hotkey: second press hides it' (-not $dw1.Wanted -and $script:OsdLast -eq 'gg ez|Off')
    Send-Click $u.DecorShow (Get-SegX $u.DecorShow 0); Pump 20
    Send-Click $u.DecorMoveBtn; Pump 20
    T 'Move on screen: items framed and grabbable (the picture that is off too when selected), button reads Done' ($script:DecorEdit -and $dw1.EditMode -and $dw1.Wanted -and $u.DecorMoveBtn.Text -eq 'Done')
    Send-Click $script:Nav['Home']; Pump 20
    T 'Move on screen: leaving the page ends it, window click-through again' (-not $script:DecorEdit -and -not $dw1.EditMode -and $dw1.Wanted)
    Show-Page 'Decor'; Pump 50
    $script:DecorSel = 'd1'; Sync-DecorUi
    Send-Click $u.DecorTabs (Get-SegX $u.DecorTabs 1); Pump 20
    Send-Click $u.DecorDelete; Pump 20
    T 'Delete: item gone, its window closed, its hotkey cleared, the picture selected' (@(Get-DecorList).Count -eq 1 -and -not $script:DecorWins.ContainsKey('d1') -and (Get-HotkeyBinding 'ovD1') -eq '' -and $script:DecorSel -eq $d2.id)
    $script:Store.settings.quickMenu = $qmWas
    Send-Click $u.DecorDelete; Pump 20
    T 'Delete the last one: empty state back, picture copy removed' (@(Get-DecorList).Count -eq 0 -and $u.DecorEmpty.Visible -and @(Get-ChildItem (Get-DecorDir) -ErrorAction SilentlyContinue).Count -eq 0)
    if ($u.Toast.Visible) { $tt = $u.Toast.GetType(); $tt.GetField('phase', $script:BF).SetValue($u.Toast, 3); $tt.GetField('t0', $script:BF).SetValue($u.Toast, [single](-100000)) }
    Send-Click $script:Nav['Home']

    # --- Settings > Export everything / Import (paths given: no file dialog) ---
    $bk = Join-Path $data 'harness.fcbackup'
    Invoke-UiExportBackup $bk
    T 'Export everything: backup file written' (Test-Path $bk)
    $np = @($script:Store.presets).Count
    Invoke-UiImportBackup $bk 'merge'; Pump 50
    T 'Import (merge) of the same file: nothing duplicated, preset list intact' (@($script:Store.presets).Count -eq $np -and @(Get-Presets).Count -eq $np)
    # this block's toasts are fast-forwarded to their end (a WinForms timer only ticks while messages are pumped)
    if ($u.Toast.Visible) { $tt = $u.Toast.GetType(); $tt.GetField('phase', $script:BF).SetValue($u.Toast, 3); $tt.GetField('t0', $script:BF).SetValue($u.Toast, [single](-100000)) }
    for ($k = 0; $k -lt 20 -and $u.Toast.Visible; $k++) { Pump 30 }

    # --- only what is needed runs: the controller is read only while its page is on screen ---
    Show-Page 'Controller'; Pump 50
    T 'Controller page shown: live pad timer running' ($u.PadTick -and $u.PadTick.Enabled)
    $f.Hide(); Pump 50
    T 'window hidden to the tray: pad timer stopped' (-not $u.PadTick.Enabled)
    $f.Show(); Pump 50
    T 'window back: pad timer running again' ($u.PadTick.Enabled)

    # --- simplify (0.9.1): Home shortcut link, Add a game, Reset colours / Reset look, one word per thing ---
    Write-Host 'Simplify: Home link, Add a game, Reset buttons, wording' -ForegroundColor Cyan
    Send-Click $script:Nav['Home']; Pump 50
    $u.HomeHero.ClickHint(); Pump 50
    T 'Home: the "opens the quick menu" line is a link to the Quick menu page' ($script:CurrentPage -eq 'QuickMenu')
    Show-Page 'Game'; Pump 50
    T 'Game page: "Add a game" button beside Key presets / Repair (same picker as Settings)' ($u.GmAddGame -and $u.GmAddGame.Text -eq 'Add a game' -and $u.GmAddGame.Right -le 800 -and $u.GmAddGame.Left -gt $u.GmRepair.Right)
    Show-Page 'Overlays'; Pump 50
    Select-OverKind 'wasd'; Pump 20
    $oit = Get-OverItem; Set-OverField 'border' '#FF0000'; Set-OverField 'fillA' 55
    T 'Overlays > Colours: own colours set' ((Get-OverItem).border -eq '#FF0000' -and (Get-OverItem).fillA -eq 55)
    $opos = @((Get-OverItem).x, (Get-OverItem).y, (Get-OverItem).scale)
    Reset-OverColours; Pump 20
    $oit = Get-OverItem
    T "Overlays > Reset colours: back to the first look (White), position and size untouched ($($oit.border) $(Get-OverLookIndex $oit) $($oit.x) $($oit.y) $($oit.scale) / $($opos -join ','))" ((Get-OverLookIndex $oit) -eq 0 -and $oit.border -ne '#FF0000' -and $oit.x -eq $opos[0] -and $oit.y -eq $opos[1] -and $oit.scale -eq $opos[2] -and $u.OverColReset -and $u.OverColReset.Text -eq 'Reset colours')
    Select-OverKind 'pad'; Pump 20; Set-OverField 'border' '#FF0000'; Reset-OverColours; Pump 20
    T 'Overlays > Reset colours on the controller: back to its Neon look' ((Get-OverArtPresetIndex (Get-OverItem 'pad')) -eq 0 -and (Get-OverItem 'pad').border -ne '#FF0000')
    Select-OverKind 'wasd'; Pump 20
    T 'Overlays: the shortcut box is called Shortcut' (@($u.OverHk.Parent.Controls | Where-Object { $_ -is [TLabel] -and $_.Text -eq 'Shortcut' }).Count -eq 1)
    $npc = Get-NowPlayingConfig
    $npc.radius = 33; $npc.bgStyle = 'outline'; $npc.theme = 'custom'; $npc.x = 321; $npc.onlyPlaying = $true; $npc.lyricsLines = 5; $npc.el.title.size = 9
    [void](Reset-NowPlayingLook)
    $npc = Get-NowPlayingConfig
    T 'Now playing > Reset look: appearance back to the default card, show rules, position and lyrics kept' ($npc.radius -eq 18 -and $npc.bgStyle -eq 'solid' -and $npc.theme -eq 'night' -and $npc.el.title.size -eq 0 -and $npc.x -eq 321 -and $npc.onlyPlaying -and $npc.lyricsLines -eq 5)
    $npc.x = 500; $npc.onlyPlaying = $false; $npc.lyricsLines = 3
    Show-Page 'NowPlaying'; Pump 50
    T 'Now playing: Reset look button on the Advanced Look tab, shortcuts caption says Shortcuts' ($u.NpLookReset -and $u.NpLookReset.Text -eq 'Reset look' -and (@($u.NpAdvPanels[6].Controls | Where-Object { $_ -is [TLabel] -and $_.Text -eq 'Shortcuts' }).Count -eq 1))
    Show-Page 'QuickMenu'; Pump 50
    T 'Quick menu page: the key box is labelled Shortcut' (@(Get-All $script:Pages['QuickMenu'] | Where-Object { $_ -is [TLabel] -and $_.Text -eq 'Shortcut' }).Count -ge 1)
    Show-Page 'Crosshair'; Pump 50
    Send-Click $script:Nav['Home']
    # --- idle: once the toast is gone, no control animation timer runs ---
    Send-Click $script:Nav['Home']
    T 'Controller page left: pad timer stopped' (-not $u.PadTick.Enabled)
    $named = [ordered]@{ PadTick = $u.PadTick; CrossFollow = $u.PadTimer; CrossPreview = $script:CrossPreviewTimer; FpsCounter = $script:PerfFpsTimer; KeyCapture = $script:OverCapTimer; QuickMenu = $script:QM.Timer }
    $on = @($named.Keys | Where-Object { $named[$_] -and $named[$_].Enabled })
    T "idle: no feature timer running (only the main 2 s tick may run) ($($on -join ', '))" ($on.Count -eq 0)
    T 'idle: no crosshair or stats window on screen (nothing switched on)' (-not (Test-CrosshairShown) -and -not ($script:PerfOverlay -and -not $script:PerfOverlay.IsDisposed -and $script:PerfOverlay.Visible))
    for ($k = 0; $k -lt 30 -and $u.Toast.Visible; $k++) { Pump 200 }
    for ($k = 0; $k -lt 60; $k++) { Pump 25 }   # the frame clock needs a live message loop, not one long sleep
    $busy = @(Get-All $f | Where-Object { $tf = $_.GetType().GetField('tm', $script:BF); $tf -and ($t = $tf.GetValue($_)) -and $t.Enabled } | ForEach-Object { $_.GetType().Name })
    T "idle: no control animation timer running ($($busy -join ', '))" ($busy.Count -eq 0)
    T 'nothing applied to the real system during the whole run' (@($script:Calls).Count -eq 0)
} catch {
    $script:Fail++; Write-Host "  FAIL exception: $($_.Exception.Message) $($_.InvocationInfo.PositionMessage)" -ForegroundColor Red
} finally {
    try { Flush-StoreSave } catch { }
    try { Close-InputOverlays; Close-PerfOverlay; Close-DecorWindows } catch { }
    try { $script:Quitting = $true; if ($script:UI.Tray) { $script:UI.Tray.Visible = $false; $script:UI.Tray.Dispose() }; $script:Form.Close() } catch { }
    try { if (Test-Path (Join-Path $data 'bin')) { Remove-Item $binCache -Recurse -Force -ErrorAction SilentlyContinue; Copy-Item (Join-Path $data 'bin') $binCache -Recurse -Force } } catch { }
    Remove-Item $data -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host "click harness: $($script:Pass) passed, $($script:Fail) failed"
exit $(if ($script:Fail) { 1 } else { 0 })
