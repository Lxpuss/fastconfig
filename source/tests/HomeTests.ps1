# Home, quick menu "Active" and closing tests: builds the REAL main window (off-screen, like the click harness)
# with a fake display and a fake Fortnite settings file, then checks that:
#   - the Home list (docs\V1-PLAN.md "New Home") fits the window, its rows line up, each shows its one setting and changes it
#     in place (resolution, colours look, quality, motion blur, crosshair shape, on-screen keys);
#   - include switches, added modules, + Add a module, presets saving / loading the list, the preset tools;
#   - Activate / Back to normal round trip of the game's modules (memo);
#   - the quick menu's "Tryhard mode" really applies the selected preset (fake screen stretched, fake gamma, fake ini);
#   - turning a module off and quitting leave no window on screen (overlays, notices, extra forms), also after closing
#     to the tray and going back to normal from there.
# Nothing touches the real screen, gamma, Fortnite file, Epic launcher or %APPDATA%\TryhardSwitch.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -STA -File tests\HomeTests.ps1      (exit code 0 = all passed)
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'   # English UI text in this test process (docs\I18N-PLAN.md)
$env:TRYHARD_V2 = '1'     # the Stats module (V2) is used by the Activate memo checks below; V1 hiding: tests\V1Tests.ps1
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { Write-Host 'Run with -STA'; exit 2 }

$data = Join-Path ([IO.Path]::GetTempPath()) ('fastconfig-home-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$binCache = Join-Path ([IO.Path]::GetTempPath()) 'fastconfig-home-bin'   # compiled UI kept between runs
New-Item -ItemType Directory -Force $data | Out-Null
if (Test-Path $binCache) { Copy-Item $binCache (Join-Path $data 'bin') -Recurse -Force }
$env:TRYHARD_DATA = $data
$script:Root = Split-Path $PSScriptRoot -Parent
foreach ($f in 'Paths', 'Logger', 'Profile', 'Overlays', 'Decor', 'Storage', 'NetChoice', 'Games', 'Modules', 'IniFile', 'FortniteRestore', 'ScreenMode', 'TryhardService', 'CrossLib', 'Share', 'CrossExtras', 'Macros', 'Performance', 'Optimize', 'Boost', 'BoostModules', 'SplitModules', 'Session', 'GameProfiles', 'History', 'Recovery', 'PadDrift', 'DriftFix', 'ExtraTools', 'Backup', 'Rainbow') {
    $p = Join-Path $script:Root "src\core\$f.ps1"; if (-not (Test-Path -LiteralPath $p)) { $p = Join-Path $script:Root "src\v2\core\$f.ps1" }; . $p
}
# fake Fortnite settings file (never the real one) and a process name that never runs
$script:App.IniPath = Join-Path $data 'fake-fortnite\GameUserSettings.ini'
$script:App.FortniteProc = 'fastconfig-fake-process-never-running'
New-Item -ItemType Directory -Force (Split-Path $script:App.IniPath) | Out-Null
@'
[/Script/FortniteGame.FortGameUserSettings]
bUseVSync=False
FrameRateLimit=0.000000
ResolutionSizeX=1920
ResolutionSizeY=1080
LastUserConfirmedResolutionSizeX=1920
LastUserConfirmedResolutionSizeY=1080
FullscreenMode=0

[ScalabilityGroups]
sg.ViewDistanceQuality=3
sg.ShadowQuality=3
sg.AntiAliasingQuality=3
sg.TextureQuality=3
sg.EffectsQuality=3
sg.PostProcessQuality=3
sg.FoliageQuality=3
sg.ShadingQuality=3
sg.GlobalIlluminationQuality=3
sg.ReflectionQuality=3
sg.LandscapeQuality=3
sg.ResolutionQuality=100.000000
'@ | Set-Content -Path $script:App.IniPath -Encoding ASCII
. (Join-Path $script:Root 'src\native\Loader.ps1')
Import-Native
[Th]::LoadFonts((Join-Path $script:Root 'assets\fonts'))
Import-Store
foreach ($f in 'Product', 'NetPage', 'UiKit', 'Actions', 'MainWindow', 'Pages', 'SettingsPage', 'BackupPage', 'PresetEditorPage', 'PcCheckPage', 'SensitivityPage', 'CrosshairPage', 'OverlaysPage', 'OverlayEditorPage', 'SharePage', 'CrossExtrasPage', 'DecorPage', 'MacrosPage', 'PerfPage', 'StatsPage', 'OptimizePage', 'BoostPage', 'BoostModulePage', 'SplitModulePage', 'ControllerPage', 'SticksPage', 'ExtraToolsPage', 'QuickMenu', 'Hotkeys', 'SessionPage', 'GamesPage', 'HistoryPage', 'Streamer', 'FirstRun', 'ModulesPage') {
    $p = Join-Path $script:Root "src\app\$f.ps1"; if (-not (Test-Path $p)) { $p = Join-Path $script:Root "src\v2\app\$f.ps1" }; if (Test-Path $p) { . $p }
}
$script:Headless = $true

# ---------- fake display (one monitor) ----------
$script:FD = @{ Cur = @(1920, 1080, 144); Gamma = 0; Log = New-Object Collections.Generic.List[string] }
$script:DisplayIO = @{
    Monitors = { @([pscustomobject]@{ Name = '\\.\DISPLAY1'; Primary = $true; Label = 'Fake monitor' }) }
    Modes    = { param($Dev) foreach ($m in @(@(1920, 1080, 144), @(1920, 1080, 60), @(1440, 1080, 144), @(1440, 1080, 60), @(1280, 960, 60))) { [pscustomobject]@{ W = $m[0]; H = $m[1]; Hz = $m[2] } } }
    Current  = { param($Dev) $script:FD.Cur }
    Native   = { param($Dev) @(1920, 1080, 144) }
    Set      = { param($Dev, $W, $H, $Hz, $Fo) $script:FD.Log.Add("set ${W}x${H}"); $script:FD.Cur = @($W, $H, $(if ($Hz) { $Hz } else { 144 })); 0 }
    Restore  = { param($Dev) $script:FD.Log.Add('restore'); $script:FD.Cur = @(1920, 1080, 144); 0 }
    Gamma    = { param($Dev, $Bri, $Con, $Gam) $script:FD.Gamma = $(if ($Bri -eq 0 -and $Con -eq 1 -and $Gam -eq 1) { 0 } else { 9000 }); $script:FD.Log.Add("gamma $Bri/$Con/$Gam"); $true }
    GammaDistance = { param($Dev) $script:FD.Gamma }
}
$script:SysIO.Current = { $script:FD.Cur }
$script:SysIO.Native = { @(1920, 1080, 144) }
$script:SysIO.RestoreRes = { [void](& $script:DisplayIO.Restore '') }
# the game, the launcher and Windows are never touched
$script:Calls = New-Object Collections.ArrayList
function Start-FortniteGame { [void]$script:Calls.Add('start-fortnite'); $false }
function Stop-FortniteGame { [void]$script:Calls.Add('stop-fortnite') }
function Switch-EpicAccount { [void]$script:Calls.Add('epic'); [pscustomobject]@{ Ok = $true; Message = 'stub' } }
function Start-RestoreWatcher { $true }
function Set-StartWithWindows { }
function Test-FortniteRunning { $false }
$script:GamesIO.Start = { param($Path) [void]$script:Calls.Add("launch $Path") }
function Get-PerfSample { [pscustomobject]@{ Cpu = 10; Gpu = 20; Ram = 30 } }
$script:GameSettleMs = 0; $script:AutoRevertSettleMs = 0

# overlay windows record Show / Hide instead of showing (same as the click harness)
$refs = @([InputOverlayWindow].Assembly.Location, [Windows.Forms.Form].Assembly.Location, [Drawing.Point].Assembly.Location, [ComponentModel.Component].Assembly.Location) | Select-Object -Unique
Add-Type -ReferencedAssemblies $refs -TypeDefinition @'
public class HomeTestOverlayWindow : InputOverlayWindow { public bool Wanted; protected override void SetVisibleCore(bool v) { Wanted = v; } public new bool Visible { get { return Wanted; } set { SetVisibleCore(value); } } }
'@
function New-Object {
    param([Parameter(Position = 0)][string]$TypeName, [Parameter(Position = 1)][object[]]$ArgumentList, [hashtable]$Property)
    if ($TypeName -eq 'InputOverlayWindow') { $TypeName = 'HomeTestOverlayWindow' }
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
function Send-Click($C, [int]$X = -1, [int]$Y = -1) {
    if ($X -lt 0) { $X = [int]($C.Width / 2) }; if ($Y -lt 0) { $Y = [int]($C.Height / 2) }
    $e = Microsoft.PowerShell.Utility\New-Object Windows.Forms.MouseEventArgs ([Windows.Forms.MouseButtons]::Left), 1, $X, $Y, 0
    Invoke-Prot $C 'OnMouseDown' ([Windows.Forms.MouseEventArgs]) $e
    Invoke-Prot $C 'OnMouseUp' ([Windows.Forms.MouseEventArgs]) $e
    Invoke-Prot $C 'OnClick' ([EventArgs]) $e
    Pump
}
function Get-TestIni([string]$Key) { $l = @(Get-Content $script:App.IniPath | Where-Object { $_ -match "^$([regex]::Escape($Key))=" }); if ($l.Count) { ($l[0] -split '=', 2)[1] } else { '' } }
function Get-QuickItem([string]$Key) { foreach ($i in (Get-QuickItems)) { if ($i.Key -eq $Key) { return $i } } }
# every form of this process still shown, besides the main window
function Get-ExtraForms { @([Windows.Forms.Application]::OpenForms | ForEach-Object { $_ } | Where-Object { $_ -ne $script:Form -and -not $_.IsDisposed -and ($_.Visible -or ($_ -is [HomeTestOverlayWindow] -and $_.Wanted)) }) }

try {
    Initialize-ProductSettings
    Initialize-GameProfiles
    Initialize-ShippedPresets '1440x1080'
    $script:Cur = if ($script:Store.working) { ConvertTo-Profile $script:Store.working } else { ConvertTo-Profile (@(Get-Presets)[0]) }
    $script:StartShot = $null
    Set-AppAccent $script:Store.settings.accent
    Initialize-DeferredSave
    $script:Store.settings.launchAfter = $false   # never start a game here
    foreach ($gp0 in @($script:Store.settings.gameProfiles)) { if ($gp0 -and $gp0.PSObject.Properties['launchAfter']) { $gp0.launchAfter = $false } }   # per game too (Get-GameSetting)
    $script:GameWindowFacts = { $null }   # never look at a real game window
    Build-MainWindow
    $u = $script:UI
    Refresh-PresetList
    # ---- docs\REVIEW-usability-final.md fixes (pure helpers) ----
    $tp = New-Profile -Name 'TT' -Res '1440x1080' -MGfx $true; $tp.mStretch = $true
    $okR = [pscustomobject]@{ Ok = $true; RestartNeeded = $false; Messages = @('x', 'y') }
    $tA = Get-ActivateToast $tp $okR 'Fortnite' $true $false
    T "P2 toast: Activate says what changed in one short line ($tA)" ($tA -match '^Active\. 1440.1080' -and $tA -match 'Fortnite is starting\.$' -and $tA -notmatch ' x ')
    $tR = Get-ActivateToast $tp ([pscustomobject]@{ Ok = $true; RestartNeeded = $true; Messages = @() }) 'Fortnite' $false $false
    T "P2 toast: graphics applied while the game runs = 'next launch' ($tR)" ($tR -match 'Graphics apply next launch\.')
    T 'P2 toast: graphics skipped without a settings file is said' ((Get-ActivateToast $tp $okR 'Fortnite' $false $true) -match 'Graphics skipped')
    $tB = Get-ActivateToast $tp ([pscustomobject]@{ Ok = $true; RestartNeeded = $false; StretchRefused = $true; Messages = @() }) 'Fortnite' $false $false
    T "use-review P0-2 toast: driver kept black bars = said, with the three panels ($tB)" ($tB -match 'black bars' -and $tB -notmatch 'stretched' -and $tB -match 'Intel Graphics Command Center')
    T 'P2 toast: warnings stay visible' ((Get-ActivateToast $tp ([pscustomobject]@{ Ok = $false; Messages = @('boom') }) 'Fortnite' $false $false) -eq 'Active, with warnings: boom')
    T 'P2 toast: Back to normal in plain words' ((Get-BackToNormalToast ([pscustomobject]@{ Ok = $true; Messages = @('Fortnite is open: later') })) -match 'when it closes' -and (Get-BackToNormalToast ([pscustomobject]@{ Ok = $true; Messages = @() })) -eq 'Back to normal. Screen and colours restored.')
    T 'P1-1 Game page note: activate + revert / no revert' ((Get-GameAutoNote $true $true) -match 'back to normal when it closes' -and (Get-GameAutoNote $true $false) -match 'Stays active' -and (Get-GameAutoNote $false $false) -match 'Nothing happens')
    # quick menu session colours never reach the preset
    $keepQM = $script:QM; $keepCur = $script:Cur
    $script:Cur = ConvertTo-Profile $tp; $script:Cur.bri = 40; $script:QM = @{ ColorBase = [pscustomobject]@{ bri = 5; con = 0; gam = 0 } }
    $sv = Get-CurForSave
    T 'P2 quick menu: session colours are not saved into the preset' ($sv.bri -eq 5 -and $script:Cur.bri -eq 40)
    $script:QM = @{}; T 'P2 quick menu: no session = the preset as it is' ((Get-CurForSave).bri -eq 40)
    $script:QM = $keepQM; $script:Cur = $keepCur
    # backup merge: same preset body with and without crosshair fields = same body (no duplicate)
    $b1 = ConvertTo-Profile $tp; $b2 = ConvertTo-Profile $tp; $b2.name = 'Other'; $b2.mCross = -not $b1.mCross
    T 'P2 backup merge: a preset that only differs by its name / crosshair is the same body' ((Get-PresetBody $b1) -eq (Get-PresetBody $b2))
    # PC boost: the preset switch is the master
    $keepPS = $script:PerfSessionOn; $keepAct = $script:Store.state.active; $keepCur = $script:Cur
    $script:PerfSessionOn = $false; $script:Store.state.active = $true; $script:Cur = ConvertTo-Profile $tp
    [void](Set-BoostModuleOn 'cpuclocks' $false); $pb0 = Test-PcBoostSession
    [void](Set-BoostModuleOn 'cpuclocks' $true); $pb1 = Test-PcBoostSession
    $script:Store.state.active = $false; $pb2 = Test-PcBoostSession
    [void](Set-BoostModuleOn 'cpuclocks' $false)
    T '0.9.2: the PC boost session runs only Active with a PC boost module armed' (-not $pb0 -and $pb1 -and -not $pb2)
    $script:PerfSessionOn = $keepPS; $script:Store.state.active = $keepAct; $script:Cur = $keepCur
    # Activate without a Fortnite settings file: screen + colours still work, graphics skipped
    $iniKeep = $script:App.IniPath; $script:App.IniPath = Join-Path $data 'no-such\GameUserSettings.ini'
    $keepCur = $script:Cur
    $script:Cur = ConvertTo-Profile $tp; $script:Cur.mScreen = $true
    $gs = Test-GfxSkipped $script:Cur; $blk = Get-ActivateBlocker
    $script:Cur.mScreen = $false; $script:Cur.mStretch = $false; $script:Cur.mColors = $false; [void](Set-PresetPart $script:Cur 'boost' $false); $blk2 = Get-ActivateBlocker
    $script:Cur = $keepCur; $script:App.IniPath = $iniKeep
    T "P2: no Fortnite settings file does not block screen + colours ($blk)" ($gs -and -not $blk -and $blk2 -match 'Launch Fortnite once')
    $script:FnWas = $false
    Sync-UiFromProfile
    $f = $script:Form
    $f.Show(); Pump 200
    T 'window off-screen, never activated' ($f.Left -le -30000 -and [Windows.Forms.Form]::ActiveForm -ne $f)

    Write-Host 'Home: one list of what Activate turns on (docs\V1-PLAN.md "New Home")' -ForegroundColor Cyan
    $rows = @(@($u.HomeRows + $u.HomeExtra) | Where-Object { $_.Visible } | Sort-Object Top)   # 0.9.2.1: one row per module
    $titles = @($rows | ForEach-Object { $_.Title }) -join ', '
    T "rows in order: $titles" ($titles -eq 'Fortnite graphics, Stretched screen, Colours, PC boost, Crosshair, On-screen keys')
    $tops = @($rows | ForEach-Object { $_.Top }); $sorted = @($tops | Sort-Object)
    T 'rows one under the other, same width, same chip column (aligned)' ((($tops -join ',') -eq ($sorted -join ',')) -and @($rows | Where-Object { $_.Left -ne 0 -or $_.Width -ne $u.HomeParts.Width -or $_.ChipX -ne $rows[0].ChipX }).Count -eq 0)
    T "each row shows its setting ($(@($rows | ForEach-Object { if ($_.Chips.Length) { $_.Chips -join '+' } else { $_.Note } }) -join ' | '))" ($u.ModStretch.Chips[0] -match '1440.1080' -and $u.HomeCross.Chips[0] -and $u.HomeCross.Chips.Length -eq 2 -and $u.ModColors.Chips[0] -and $u.ModGfx.Chips.Length -eq 1 -and $u.HomeOver.Chips[0])
    $alltext = (@(@($u.ModStretch, $u.HomeCross) | ForEach-Object { ($_.Chips -join ' ') + ' ' + $_.Note })) -join ' | '
    T "no numeric noise on Home ($alltext)" ($alltext -notmatch '%' -and $alltext -notmatch 'Brightness [+-]?\d' -and $alltext -notmatch 'Gamma \d')
    T 'Get-ColourWord: neutral = nothing, brighter / darker / punchier' ((Get-ColourWord 0 100 100) -eq '' -and (Get-ColourWord 10 100 100) -eq 'Brighter' -and (Get-ColourWord -10 100 100) -eq 'Darker' -and (Get-ColourWord 0 120 100) -eq 'Punchier')
    T "big status says Normal, one primary button ($($u.StateTitle.Text) / $($u.StateSub.Text))" ($u.HomeHero.Parent -eq $u.HomePage -and $u.MainBtn.Visible -and $u.StateTitle.Text -eq 'Normal' -and $u.MainBtn.Text -eq 'Activate' -and $u.MainBtn.Primary -and $u.StateSub.Text -match 'things? ready to turn on$|^Nothing switched on$')
    $hb = New-Object Drawing.Bitmap ([Math]::Max(1, $u.HomeHero.Width)), ([Math]::Max(1, $u.HomeHero.Height)); $u.HomeHero.DrawToBitmap($hb, (New-Object Drawing.Rectangle 0, 0, $hb.Width, $hb.Height)); $hb.Dispose()
    T "preset: the selector in the left column ($($u.HomeHero.PresetName))" ($u.HomeHero.PresetName -eq (Get-PresetLabel ([string]$script:Cur.name)) -and $u.HomePresetChip.Text -eq $u.HomeHero.PresetName -and -not $u.HomeHero.PresetRect.IsEmpty)
    T 'no preset cards, setup tiles, tools strip or footer text any more' (-not $u.HomePresets -and -not $u.HomeTiles -and -not $u.HomeToolsCard -and -not $u.HomeBackText)

    Write-Host 'Home: the one setting of each row, changed in place' -ForegroundColor Cyan
    $rc = @(Get-HomeChoices 'res' | Where-Object { $_.Value -is [string] -and -not $_.Value.StartsWith('>') })
    T "resolution menu: the monitor's stretched modes, the preset's checked ($(@($rc | ForEach-Object { $_.Value }) -join ','))" (@($rc | ForEach-Object { $_.Value }) -contains '1280x960' -and @($rc | Where-Object { $_.Checked }).Value -eq [string]$script:Cur.res)
    $res0 = [string]$script:Cur.res
    Set-HomeChoice 'res' '1280x960'; Pump 20; Flush-StoreSave
    T "resolution picked: saved in the preset, chip follows ($($u.ModStretch.Chips[0]))" ($script:Cur.res -eq '1280x960' -and $u.ModStretch.Chips[0] -match '1280.960' -and (Get-PresetByName $script:Cur.name).res -eq '1280x960')
    Set-HomeChoice 'res' $res0; Pump 20
    $c0 = @([int]$script:Cur.bri, [int]$script:Cur.con, [int]$script:Cur.gam)
    Set-HomeChoice 'look' 'Strong'; Pump 20
    T "colours look 'Strong': contrast 125, chip says Strong ($($u.ModColors.Chips[0]))" ([int]$script:Cur.con -eq 125 -and $u.ModColors.Chips[0] -eq 'Strong')
    $script:Cur.bri = $c0[0]; $script:Cur.con = $c0[1]; $script:Cur.gam = $c0[2]; Save-Working
    $q0 = [int]$script:Cur.gq
    Set-HomeChoice 'quality' 2; Pump 20
    T "graphics quality High from Home ($($u.ModGfx.Chips[0]))" ([int]$script:Cur.gq -eq 2 -and $u.ModGfx.Chips[0] -match '^High( \S Performance mode)?$')
    Set-HomeChoice 'quality' $q0; Pump 20
    $cross0 = $script:Cur.cross | ConvertTo-Json -Depth 8 -Compress
    Set-HomeChoice 'cross' 4; Pump 20
    T "crosshair shape from Home: Dot ($($u.HomeCross.Chips[0]))" ($script:Cur.cross.mode -eq 'classic' -and $u.HomeCross.Chips[0] -eq 'Dot')
    $script:Cur.cross = New-CrossConfig ($cross0 | ConvertFrom-Json); Save-Working; Sync-CrossStyle
    $k0 = @(Get-HomeKeysShown)
    Set-HomeChoice 'keys' 'mouse'; Pump 20
    $k1 = @(Get-HomeKeysShown)
    T "on-screen keys: Mouse added while the module is off (kept for when it shows: $($k1 -join ','))" ((($k0 -contains 'mouse') -xor ($k1 -contains 'mouse')) -and -not (Get-ModuleActive 'overlays'))
    Set-HomeChoice 'keys' 'mouse'; Pump 20
    T 'on-screen keys: the last one cannot be removed (the switch hides them all)' (@(Get-HomeKeysShown).Count -ge 1)

    Write-Host 'Home: include switches, added modules, + Add a module' -ForegroundColor Cyan
    $sr = $u.HomeCross.SwitchRect
    $u.HomeCross.Press((New-Object Drawing.Point ($sr.X + 20), ($sr.Y + 14))); Pump 20
    T 'Crosshair switch: included in Activate (game list), nothing shown yet' ((Test-HomeModuleIncluded 'crosshair') -and $u.HomeCross.Checked -and -not $script:Store.state.active)
    $u.HomeCross.Press((New-Object Drawing.Point ($sr.X + 20), ($sr.Y + 14))); Pump 20
    T 'Crosshair switch again: left out' (-not (Test-HomeModuleIncluded 'crosshair') -and -not $u.HomeCross.Checked)
    $ch = @(Get-HomeModuleChoices)
    T "+ Add a module offers the other modules, never a single setting ($($ch -join ','))" ($ch -contains 'decor' -and $ch -notcontains 'boostcpu' -and @($ch | Where-Object { @('crosshair', 'overlays', 'colours', 'gfx', 'cpuclocks', 'gfxshadows', 'colbright', 'decortext') -contains $_ }).Count -eq 0 -and $u.HomeAdd.Visible -and $u.HomeAdd.Last)
    $nExtra0 = @($u.HomeExtra | Where-Object { $_.Visible }).Count
    Set-ModuleAdded 'decor' $true; Pump 20
    $dr = @($u.HomeExtra | Where-Object { $_.Visible -and $_.AccessibleName -eq 'decor' })
    T "Decor added: its own row, included, before + Add a module ($($dr[0].Note))" ($dr.Count -eq 1 -and $dr[0].Checked -and (Test-HomeModuleIncluded 'decor') -and $dr[0].Top -lt $u.HomeAdd.Top -and $dr[0].Note -eq 'Add an item first')
    Set-ModuleAdded 'decor' $false; Pump 20
    T 'Decor removed: no row, not included' (@($u.HomeExtra | Where-Object { $_.Visible }).Count -eq $nExtra0 -and -not (@($u.HomeExtra | Where-Object { $_.Visible -and $_.AccessibleName -eq 'decor' }).Count) -and -not (Test-HomeModuleIncluded 'decor'))

    Write-Host 'Home: With Activate, Always, No (one state per module)' -ForegroundColor Cyan
    Set-ModuleMode 'overlays' 'activate'; Pump 20
    T "mode With Activate: in Activate, chip says it ($($u.HomeOver.Chips[1]))" ((Get-ModuleMode 'overlays') -eq 'activate' -and $u.HomeOver.Checked -and $u.HomeOver.Chips[1] -eq 'With Activate')
    Set-ModuleMode 'overlays' 'always'; Pump 20
    [void](Stop-ActivateModules)
    $bt = Get-BackToNormalToast ([pscustomobject]@{ Ok = $true; Messages = @() })
    T "Always: stays through Back to normal and says so ($bt)" ((Get-ModuleActive 'overlays') -and $bt -match 'Still on: ' -and $u.HomeOver.Chips[1] -eq 'Always')
    Set-ModuleMode 'overlays' 'off'; Set-HomeAlways 'stretch' $true; Pump 20
    T 'No: off and not in Activate; the screen can never be Always' ((Get-ModuleMode 'overlays') -eq 'off' -and -not (Get-ModuleActive 'overlays') -and -not $u.HomeOver.Checked -and @(Get-AlwaysOnIds).Count -eq 0)
    $pi0 = @($script:Store.settings.homeHidden).Count
    T 'no module is hidden from Activate any more (homeHidden empty)' ($pi0 -eq 0)
    Send-Click $u.ModStretch 120 25; Pump 20
    T "row body: opens its page ($script:CurrentPage)" ($script:CurrentPage -eq 'Presets')
    Show-Page 'Home'; Pump 20
    Send-Click $u.HomeCross 120 25; Pump 20
    T "Crosshair row body: opens the Crosshair page ($script:CurrentPage)" ($script:CurrentPage -eq 'Crosshair')
    Show-Page 'Home'; Pump 20

    Write-Host 'Home: without the Fortnite part, its rows are gone and the list closes up' -ForegroundColor Cyan
    $script:FortnitePart = $false; Update-HomeLayout; Update-Ui; Pump 20
    $vis = @(@($u.HomeRows + $u.HomeExtra) | Where-Object { $_.Visible } | Sort-Object Top)
    T "no graphics row, no rendering mode, no Launch Fortnite, plain Activate ($($u.MainBtn.Text))" (-not $u.ModGfx.Visible -and -not $u.HomeRend.Box.Visible -and -not $u.LaunchBtn.Visible -and $u.MainBtn.Text -notmatch 'Fortnite' -and @(0..($vis.Count - 1) | Where-Object { $vis[$_].Top -ne 6 + 50 * $_ }).Count -eq 0)
    $script:FortnitePart = $true; Update-HomeLayout; Update-Ui; Pump 20
    T 'with it again: the row is back' ($u.ModGfx.Visible -and $u.HomeRend.Box.Visible)

    Write-Host 'Home: automatic switches, progress and waiting state' -ForegroundColor Cyan
    $u.HomeAutoOn.Checked = $true; $u.HomeAutoOff.Checked = $true; Pump 20
    $ao = Get-GameAutoOptions (Get-HomeGameId)
    T "the two automatic switches are on Home and save the game's own options ($($u.HomeAutoCap.Text))" ($u.HomeAuto.Visible -and $ao.Activate -and $ao.Revert -and (Test-AutoDetectGame))
    $u.HomeAutoOn.Checked = $false; Pump 20
    T 'switched off again: saved' (-not (Get-GameAutoOptions (Get-HomeGameId)).Activate)
    Show-ModeProgress $true
    T 'pressing Activate says so at once on the button and the block' ($u.MainBtn.Text -eq 'Turning on...' -and $u.HomeHero.Title -eq 'Turning on...' -and -not $u.MainBtn.Enabled)
    Update-Ui; Pump 20
    T 'and the usual state comes back afterwards' ($u.MainBtn.Enabled -and $u.HomeHero.Title -eq 'Normal')
    $script:Store.state | Add-Member -NotePropertyName pendingRestore -NotePropertyValue $true -Force; Update-Ui; Pump 20
    T "Normal with Fortnite's settings still waiting: said on Home ($($u.HomeHero.Sub))" ($u.HomeHero.Sub -eq 'Waiting for Fortnite to close' -and $u.HomeHero.Reason -like '*own settings*')
    $script:Store.state.pendingRestore = $false; $u.HomeAutoOff.Checked = $false; Update-Ui; Pump 20

    Write-Host 'Home: layout fits, refresh gate' -ForegroundColor Cyan
    $hp = $u.HomePage
    $low = @($hp.Controls | Where-Object { $_.Visible -and ($_.Bottom -gt $hp.ClientSize.Height -or $_.Right -gt $hp.ClientSize.Width -or $_.Left -lt 0 -or $_.Top -lt 0) } | ForEach-Object { "$($_.GetType().Name)@$($_.Bounds)" })
    T "every part fits inside the page ($($low -join ', '))" ($low.Count -eq 0)
    $inner = @(); foreach ($card in @($u.HomeHero, $u.HomeParts)) { foreach ($k in $card.Controls) { if ($k.Visible -and ($k.Bottom -gt $card.Height -or $k.Right -gt $card.Width)) { $inner += "$($k.GetType().Name)@$($k.Bounds) in $($card.Bounds)" } } }
    T "every control inside its block ($($inner -join ', '))" ($inner.Count -eq 0)
    if ($env:FASTCONFIG_HOME_SHOTS) { $bm = New-Object Drawing.Bitmap $f.Width, $f.Height; $f.DrawToBitmap($bm, (New-Object Drawing.Rectangle 0, 0, $f.Width, $f.Height)); $bm.Save((Join-Path $env:FASTCONFIG_HOME_SHOTS 'Home.png')); $bm.Dispose() }
    $sw0 = [Diagnostics.Stopwatch]::StartNew(); for ($k = 0; $k -lt 5; $k++) { Update-Ui }; $ms = $sw0.Elapsed.TotalMilliseconds / 5
    T ("Update-Ui with Home on screen: {0:N0} ms per call (< 120)" -f $ms) ($ms -lt 120)
    Show-Page 'Settings'; Pump 20; $script:HomeDirty = $false; Update-Ui
    T 'Home hidden: rows not refreshed, marked dirty' ([bool]$script:HomeDirty)
    Show-Page 'Home'; Pump 20
    T 'Home shown again: refreshed (dirty cleared)' (-not $script:HomeDirty)

    Write-Host 'PC boost: one Home row, one page with three sections' -ForegroundColor Cyan
    $keepInc = @(Get-ActivateModuleIds (Get-HomeGameId))
    Set-BoostIncluded $false; Pump 20
    T 'Home: PC boost off = no tweak in Activate' (-not (Test-BoostIncluded) -and -not $u.HomeBoost.Checked)
    Set-BoostIncluded $true; Pump 20
    T "Home: PC boost on = one row with a count ($($u.HomeBoost.Note))" ($u.HomeBoost.Checked -and $u.HomeBoost.Note -match '^\d+ settings?$')
    Show-Page 'PcBoost'; Pump 80
    $pgb = $script:Pages['PcBoost']
    T "PC boost page: the three sections with every tweak ($script:CurrentPage)" ($script:CurrentPage -eq 'PcBoost' -and @($pgb.Tag.Boost).Count -eq 3 -and @($pgb.Tag.Boost | ForEach-Object { $_.Switches.Keys }).Count -eq 13)
    Set-BoostRecommended; Pump 20
    T 'Recommended: the recommended tweaks are on' (@('cpuclocks', 'cpucores', 'gamemode', 'bgrecording', 'closeapps' | Where-Object { -not (Test-SplitPartOn $_) }).Count -eq 0)
    Set-BoostIncluded $false; Pump 20
    T 'Undo all: nothing left in Activate' (-not (Test-BoostIncluded) -and -not @($pgb.Tag.Boost | ForEach-Object { $_.Switches.Values } | Where-Object { $_.Checked }).Count)
    Show-Page 'Home'; Pump 30
    Set-ActivateModuleIds $keepInc (Get-HomeGameId); Pump 20

    Write-Host 'Home: presets save and load the list' -ForegroundColor Cyan
    Open-Preset 'Performance' -Quiet; Pump 20
    T "Performance: no resolution = Screen off, the chip asks for one ('$($u.ModStretch.Chips[0])'), graphics on" (-not $script:Cur.mStretch -and $u.ModStretch.Chips[0] -eq 'Pick a resolution' -and $script:Cur.mGfx -and $u.ModGfx.Checked -and $u.HomePresetChip.Text -eq 'Performance')
    Set-HomeModuleIncluded 'crosshair' $true
    Open-Preset 'Tryhard' -Quiet; Pump 20
    T 'Tryhard: stretch, colours and graphics on, its own module list (crosshair left out)' ($script:Cur.name -eq 'Tryhard' -and $script:Cur.mStretch -and $script:Cur.mColors -and $script:Cur.mGfx -and $u.ModStretch.Checked -and $u.ModColors.Checked -and -not (Test-HomeModuleIncluded 'crosshair'))
    Open-Preset 'Performance' -Quiet; Pump 20
    T 'back to Performance: its list comes back (crosshair included)' ((Test-HomeModuleIncluded 'crosshair') -and $u.HomeCross.Checked)
    Set-HomeModuleIncluded 'crosshair' $false
    Open-Preset 'Tryhard' -Quiet; Pump 20
    $sr2 = $u.ModColors.SwitchRect; $u.ModColors.Press((New-Object Drawing.Point ($sr2.X + 20), ($sr2.Y + 14))); Pump 20
    T 'one click on the Colours switch: off, kept in the preset' (-not $script:Cur.mColors -and -not $u.ModColors.Checked -and $script:Cur.mScreen)
    $u.ModColors.Press((New-Object Drawing.Point ($sr2.X + 20), ($sr2.Y + 14))); Pump 20
    T 'second click: on again' ($script:Cur.mColors -and $u.ModColors.Checked)
    Show-Page 'Home'; Pump 20
    T 'no launch / Epic account rows on Home any more (they live on the game page)' (-not $u.HomeLaunch -and -not $u.HomeDelayCombo -and -not $u.HomeAccRow)
    $iniWas = [IO.File]::ReadAllText($script:App.IniPath)
    [IO.File]::WriteAllText($script:App.IniPath, $iniWas.Replace('FullscreenMode=0', 'FullscreenMode=1'))   # windowed fullscreen: no exclusive notice over the launch line
    $gp = Get-GameProfile 'fortnite'; $gp.launchAfter = $true; $gp.launchDelay = 5; Update-Ui
    T "status line 2 from the game profile: '$($u.HomeHero.Reason)'" ($u.HomeHero.Reason -eq 'Then starts Fortnite after 5 s')
    $gp.launchAfter = $false; Update-Ui
    T 'game launch off: no reason line in the left column' (-not $u.HomeHero.Reason)
    [IO.File]::WriteAllText($script:App.IniPath, $iniWas)

    Write-Host 'Preset tools: duplicate, rename, delete, reset shipped' -ForegroundColor Cyan
    $mi = @(Get-PresetMenuItems 'Tryhard' | ForEach-Object { $_[0] })
    T "preset menu for a shipped preset ($($mi -join ', '))" ($mi -contains 'Edit' -and $mi -contains 'Rename' -and $mi -contains 'Duplicate' -and $mi -contains 'Reset' -and $mi -contains 'Delete' -and @($mi | Where-Object { $_ -like 'Share*' }).Count -eq 1)
    if (-not (Get-PresetByName 'Balanced')) { $script:Store.presets = @(@($script:Store.presets) + (New-ShippedPreset 'Balanced' '1440x1080')); Save-Store; Update-Ui }   # a new install no longer gets it
    $n0 = @(Get-Presets).Count; $sel0 = [string]$script:Cur.name
    $cp = Copy-PresetByName 'Balanced'; Pump 20
    T "Duplicate: '$cp' added at the end, selection unchanged" (@(Get-Presets).Count -eq $n0 + 1 -and $cp -eq 'Balanced copy' -and $script:Cur.name -eq $sel0 -and [string]@(Get-Presets)[-1].name -eq $cp)
    T 'no Reset for a preset of the player' (@(Get-PresetMenuItems $cp | ForEach-Object { $_[0] }) -notcontains 'Reset')
    Set-GameActivePreset 'fortnite' $cp | Out-Null
    Rename-CurrentPreset $cp 'Mine'; Pump 20
    T 'Rename (not the selected one): renamed in place, the game profile follows' ((@(Get-Presets | ForEach-Object { $_.name }) -contains 'Mine') -and (Get-GameProfile 'fortnite').preset -eq 'Mine' -and $script:Cur.name -eq $sel0)
    Remove-CurrentPreset 'Mine' -NoConfirm; Pump 20
    T 'Delete: gone, the game profile forgets it' (@(Get-Presets).Count -eq $n0 -and [string](Get-GameProfile 'fortnite').preset -eq '')
    $bp = Get-PresetByName 'Balanced'; $bp.gq = 0; Save-Store
    T 'Reset shipped: Balanced back to High graphics' ((Reset-ShippedPreset 'Balanced' -NoConfirm) -and [int](Get-PresetByName 'Balanced').gq -eq 2 -and @(Get-Presets).Count -eq $n0)
    T 'nothing applied while choosing (screen untouched)' ($script:FD.Log.Count -eq 0 -and -not $script:Store.state.active)

    Write-Host 'Quick menu "Active": the selected preset is really applied (fake display, fake ini)' -ForegroundColor Cyan
    # the old bug: all three switches off after picking a preset -> "Tryhard mode on" with nothing applied
    $script:Cur.mStretch = $false; $script:Cur.mColors = $false; $script:Cur.mGfx = $false; $script:Cur.mScreen = $false; Save-Working; Sync-UiFromProfile
    $qi = Get-QuickItem 'tryhard'
    & $qi.Enter
    T "quick Tryhard: state on ($([string]::Join(', ', $script:FD.Log)))" ([bool]$script:Store.state.active)
    T 'quick Tryhard: screen stretched to 1440x1080 (fake display)' ($script:FD.Cur[0] -eq 1440 -and $script:FD.Cur[1] -eq 1080)
    T 'quick Tryhard: colours applied (fake gamma)' ($script:FD.Gamma -gt 0)
    T "quick Tryhard: Fortnite graphics: one module, its whole list written (fake ini ResolutionSizeX=$(Get-TestIni 'ResolutionSizeX'), shading $(Get-TestIni 'sg.ShadingQuality'), shadows $(Get-TestIni 'sg.ShadowQuality'))" ((Get-TestIni 'sg.ShadowQuality') -eq '0' -and (Get-TestIni 'sg.ShadingQuality') -eq '0' -and (Get-TestIni 'ResolutionSizeX') -eq '1440')   # 0.9.2.1: Fortnite graphics is one module again, so the whole quality list of the preset is written
    T 'quick Tryhard: the switches it used are on (Home shows them)' ($script:Cur.mStretch -and $script:Cur.mColors -and $script:Cur.mGfx -and $u.ModStretch.Checked)
    T "Home status: Active, Back to normal ($($u.StateSub.Text))" ($u.StateTitle.Text -eq 'Active' -and $u.MainBtn.Text -eq 'Back to normal' -and $u.StateSub.Text -match '(is applied| since \d\d:\d\d)$' -and $u.HomeHero.Sub -eq 'On until you press Back to normal')
    T 'no game started, Fortnite never stopped' (@($script:Calls).Count -eq 0)
    # live: a part switched off while on is undone at once
    $sr3 = $u.ModColors.SwitchRect; $u.ModColors.Press((New-Object Drawing.Point ($sr3.X + 20), ($sr3.Y + 14))); Pump 50
    T 'Tryhard on + Colours row off: colours undone right away' ($script:FD.Gamma -eq 0 -and $script:Store.state.active -and $script:FD.Cur[0] -eq 1440)
    $sr3 = $u.ModColors.SwitchRect; $u.ModColors.Press((New-Object Drawing.Point ($sr3.X + 20), ($sr3.Y + 14))); Pump 50
    T 'Colours row on again: colours back' ($script:FD.Gamma -gt 0)
    & $qi.Enter
    T 'quick Tryhard again: back to normal (screen and colours restored)' (-not $script:Store.state.active -and $script:FD.Cur[0] -eq 1920 -and $script:FD.Gamma -eq 0)
    # a preset that changes nothing: refused with a word, not "on"
    $script:Cur.res = ''; $script:Cur.bri = 0; $script:Cur.con = 100; $script:Cur.gam = 100
    $script:Cur.mStretch = $false; $script:Cur.mColors = $false; $script:Cur.mGfx = $false; $script:Cur.mScreen = $false
    $gfxWas = Get-Command Test-GameFeature; function Test-GameFeature([string]$Feature, [string]$Id = '') { $Feature -ne 'graphics' }
    $r = Switch-TryhardMode
    T 'preset that changes nothing: quick Tryhard stays off and says so' (-not $r -and -not $script:Store.state.active -and $script:TryhardNothing)
    Remove-Item function:Test-GameFeature; . (Join-Path $script:Root 'src\core\Games.ps1')
    Open-Preset 'Tryhard' -Quiet

    Write-Host 'Activate / Back to normal: the game modules Activate turned on go off again (memo)' -ForegroundColor Cyan
    [void](Set-ModuleActive 'stats' $false); [void](Set-ModuleActive 'overlays' $true)
    Set-ActivateModuleIds @('stats', 'overlays') 'fortnite'
    T "withModules read with Get-GameSetting ($((@(Get-GameSetting 'fortnite' 'withModules')) -join ','))" ((@(Get-GameSetting 'fortnite' 'withModules') -join ',') -eq 'stats,overlays')
    Update-HomeRows
    T "Back to normal text (Normal) names what it will switch off: '$(Get-BackToNormalText -Preview)'" ((Get-BackToNormalText -Preview) -match 'switches off' -and (Get-BackToNormalText -Preview) -match 'Stats')
    Invoke-UiActivate -Quiet; Pump 20
    T "Activate: Stats switched on and remembered, On-screen keys (already on) not ($((Get-ModuleMemoList 'activated') -join ','))" ((Get-ModuleActive 'stats') -and @(Get-ModuleMemoList 'activated') -contains 'stats' -and @(Get-ModuleMemoList 'activated') -notcontains 'overlays')
    Set-HomeModuleIncluded 'decor' $false; Set-HomeModuleIncluded 'stats' $false; Pump 20
    T 'Active + a Home switch off: Stats hidden at once, forgotten by the memo' (-not (Get-ModuleActive 'stats') -and @(Get-ModuleMemoList 'activated') -notcontains 'stats')
    Set-HomeModuleIncluded 'stats' $true; Pump 20
    T 'Active + the switch on again: Stats shown at once, Back to normal will hide it' ((Get-ModuleActive 'stats') -and @(Get-ModuleMemoList 'activated') -contains 'stats')
    Invoke-UiDeactivate -Quiet; Pump 20
    T 'Back to normal: Stats and the hand-switched On-screen keys off, memo empty' (-not (Get-ModuleActive 'stats') -and -not (Get-ModuleActive 'overlays') -and @(Get-ModuleMemoList 'activated').Count -eq 0 -and -not $script:Store.state.active)
    [void](Set-ModuleActive 'overlays' $false); Set-ActivateModuleIds @() 'fortnite'

    Write-Host 'Closing: module off and quit leave no window on screen' -ForegroundColor Cyan
    # input overlays on: their window is wanted; module off: every one of them goes
    [void](Set-ModuleActive 'overlays' $true); $script:OverForced = $true; Update-OverlayWindows; Pump 50
    $ow = @($script:OverWins.Values | Where-Object { $_ -and -not $_.IsDisposed -and $_.Wanted })
    T "input overlays on: window(s) wanted ($($ow.Count))" ($ow.Count -ge 1)
    $script:OverEdit = $true   # even in Move mode (the old leftover: the selected overlay stayed for editing)
    $r = Set-ModuleActive 'overlays' $false; Pump 50
    $left = @($script:OverWins.Values | Where-Object { $_ -and -not $_.IsDisposed -and $_.Wanted })
    T "input overlays off: no overlay window left ($($left.Count)), Move mode ended" ($r.Ok -and $left.Count -eq 0 -and -not $script:OverEdit -and -not $script:OverForced)
    # stats off: the stats window is hidden
    $script:PerfOverlay = Microsoft.PowerShell.Utility\New-Object Windows.Forms.Form; $script:PerfOverlay.ShowInTaskbar = $false; $script:PerfOverlay.StartPosition = 'Manual'; $script:PerfOverlay.Location = New-Object Drawing.Point -32000, -32000; $script:PerfOverlay.Size = New-Object Drawing.Size 80, 40; $script:PerfOverlay.Show(); Pump
    [void](Set-ModuleActive 'stats' $true); [void](Set-ModuleActive 'stats' $false); Pump 50
    T 'stats off: its window is hidden' (-not $script:PerfOverlay.Visible)
    # quit: every other window of the process is closed (off-screen stand-ins for a notice and an alert)
    $extra = foreach ($k in 1..2) { $x = Microsoft.PowerShell.Utility\New-Object Windows.Forms.Form; $x.ShowInTaskbar = $false; $x.StartPosition = 'Manual'; $x.Location = New-Object Drawing.Point -32000, -32000; $x.Size = New-Object Drawing.Size 60, 30; $x.Show(); $x }
    $script:Osd = New-Object QuickOsd; $script:Osd.Prepare('crosshair', 'Crosshair', 'On', 1)
    Pump 50
    T "before quitting: extra windows open ($(@(Get-ExtraForms).Count))" (@(Get-ExtraForms).Count -ge 2)
    $n = Close-AllOverlayWindows; Pump 50
    T "Close-AllOverlayWindows: every extra window closed ($n), main window kept" (@(Get-ExtraForms).Count -eq 0 -and -not $f.IsDisposed -and @($extra | Where-Object { -not $_.IsDisposed }).Count -eq 0)
    # "only while playing" works for any picked game, not Fortnite only
    $gw0 = $script:GameWas; $fw0 = $script:FnWas; $act0 = $script:Store.state.active
    $script:FnWas = $false; $script:Store.state.active = $false; $script:GameWas = ''
    T 'Test-Playing: nothing running, Tryhard off = not playing' (-not (Test-Playing))
    $script:GameWas = 'valorant.exe'
    T 'Test-Playing: another picked game running counts (not only Fortnite)' ((Test-Playing) -and (Get-PlayingGameName) -eq 'valorant')
    $script:GameWas = $gw0; $script:FnWas = $fw0; $script:Store.state.active = $act0
    # a preset click keeps the player's switches and the crosshair
    $pn = @(Get-Presets | ForEach-Object { [string]$_.name }); $cur1 = [string]$script:Cur.name
    $other = @($pn | Where-Object { $_ -ne $cur1 })[0]
    if ($other) {
        $script:Cur.mCross = $true
        Open-Preset $other -Quiet; Pump 50
        T "preset click keeps the crosshair switch ($cur1 -> $other)" ($script:Cur.mCross)
        Open-Preset $cur1 -Quiet; Pump 50
    }
    # closed to the tray while Tryhard is on, then "Back to normal" from the tray / hotkey: FastConfig quits for real
    & $qi.Enter; Pump
    T 'Tryhard on again (quick menu)' ([bool]$script:Store.state.active)
    $script:Store.settings.closeToTray = $true
    # the window only goes to the tray when something still needs the app (Tryhard mode counts): clear every other reason
    $script:Store.settings.autoDetect = $false; $script:Store.settings.autoRevert = $false; $script:Store.settings.autoDetectGame = $false; $script:Store.settings.hotkeyEnabled = $false
    foreach ($hk in @($script:ModuleHotkeyKeys)) { try { Set-HotkeyBinding $hk '' } catch { } }
    foreach ($mid in 'crosshair', 'overlays', 'stats', 'decor') { try { [void](Set-ModuleActive $mid $false) } catch { } }
    $stray = Microsoft.PowerShell.Utility\New-Object Windows.Forms.Form; $stray.ShowInTaskbar = $false; $stray.StartPosition = 'Manual'; $stray.Location = New-Object Drawing.Point -32000, -32000; $stray.Size = New-Object Drawing.Size 60, 30; $stray.Show(); Pump
    Request-Close; Pump
    T "window closed while Tryhard is on: hidden to the tray, app still running ($((Get-BackgroundWork) -join ', '))" ($script:ClosedToTray -and -not $f.Visible -and -not $script:Quitting)
    $bg = @(Get-BackgroundWork); T "Get-BackgroundWork lists Active mode while it is on ($($bg -join ', '))" ($bg -contains 'Active mode')
    Invoke-UiDeactivate; Pump 50
    T 'back to normal from the tray: screen restored and FastConfig quits (no window left)' (-not $script:Store.state.active -and $script:FD.Cur[0] -eq 1920 -and $script:Quitting -and $stray.IsDisposed -and @(Get-ExtraForms).Count -eq 0)
    T 'never started or stopped the game' (@($script:Calls).Count -eq 0)
} catch {
    $script:Fail++; Write-Host "  FAIL exception: $($_.Exception.Message) $($_.InvocationInfo.PositionMessage)" -ForegroundColor Red
    $ie = $_.Exception; while ($ie.InnerException) { $ie = $ie.InnerException }; if ($ie.PSObject.Properties['ErrorRecord'] -and $ie.ErrorRecord) { Write-Host "  at $($ie.ErrorRecord.ScriptStackTrace)" -ForegroundColor Red }
} finally {
    try { Flush-StoreSave } catch { }
    try { [void](Close-AllOverlayWindows) } catch { }
    try { $script:Quitting = $true; if ($script:UI.Tray) { $script:UI.Tray.Visible = $false; $script:UI.Tray.Dispose() }; if (-not $script:Form.IsDisposed) { $script:Form.Close() } } catch { }
    try { if (Test-Path (Join-Path $data 'bin')) { Remove-Item $binCache -Recurse -Force -ErrorAction SilentlyContinue; Copy-Item (Join-Path $data 'bin') $binCache -Recurse -Force } } catch { }
    Remove-Item $data -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host "home tests: $($script:Pass) passed, $($script:Fail) failed"
exit $(if ($script:Fail) { 1 } else { 0 })
