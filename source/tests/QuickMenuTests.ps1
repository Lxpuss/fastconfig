# Quick menu (src\app\QuickMenu.ps1): Activate / Back to normal row, modules = the Home tiles' state, preset switcher, session colours
# that revert on Back to normal. Same fake display / ini harness as HomeTests.ps1; nothing real is touched.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -STA -File tests\QuickMenuTests.ps1      (exit code 0 = all passed)
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'   # English UI text in this test process (docs\I18N-PLAN.md)
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { Write-Host 'Run with -STA'; exit 2 }

$data = Join-Path ([IO.Path]::GetTempPath()) ('fastconfig-qm-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$binCache = Join-Path ([IO.Path]::GetTempPath()) 'fastconfig-qm-bin'   # compiled UI kept between runs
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
    $script:GameWindowFacts = { $null }   # never look at a real game window
    Build-MainWindow
    $u = $script:UI
    Refresh-PresetList
    $script:FnWas = $false
    Sync-UiFromProfile
    $f = $script:Form
    $f.Show(); Pump 200
    T 'window off-screen, never activated' ($f.Left -le -30000 -and [Windows.Forms.Form]::ActiveForm -ne $f)

    Write-Host 'Quick menu: items' -ForegroundColor Cyan
    $items = Get-QuickItems   # (an array, returned whole)
    $names = @($items | ForEach-Object { [string]$_.Name })
    T "page 1 starts with the Activate row ($($names[0]))" ($items[0].Key -eq 'tryhard' -and $names[0] -eq 'Activate')
    T 'no "Screen + colours" / graphics / FPS rows any more (only the Stretched screen switch)' (@($names | Where-Object { $_ -match 'Screen|graphics|FPS' -and $_ -ne 'Stretched screen' -and $_ -ne 'On-screen keys' }).Count -eq 0)
    T 'sections are sentence case' (@($items | Where-Object { $_.Kind -eq [QuickMenu]::Section } | Where-Object { $_.Name -cmatch '^[A-Z]{2,}' }).Count -eq 0)
    $homeIds = @(Get-HomeModuleIds)
    $modKeys = @($items | Where-Object { $_.Key -like 'mod:*' } | ForEach-Object { $_.Key -replace '^mod:', '' })
    T "modules rows = the menu's modules, same order ($($modKeys -join ',') / $($homeIds -join ','))" (($modKeys -join ',') -eq ($homeIds -join ','))
    T 'pages: Activate on page 1, colours on page 2' ($items[0].Page -eq 0 -and (@($items | Where-Object { $_.Key -eq 'img:con' })[0].Page -eq 1))
    T 'preset row follows the preset list' ((Get-QuickItem 'preset') -ne $null)

    Write-Host 'Quick menu: Activate / Back to normal' -ForegroundColor Cyan
    $qm = $script:QM
    $qm.Menu = Microsoft.PowerShell.Utility\New-Object QuickMenu
    $qm.Open = $true
    $qm.Items = Get-QuickItems
    $qa = $qm.Items[0]
    T 'row reads Activate while Normal' ((& $qa.NameOf $qa) -eq 'Activate')
    & $qa.Enter; Pump 50
    T 'Activate applies the preset' ([bool]$script:Store.state.active -and $script:FD.Cur[0] -eq 1440)
    T 'row reads Back to normal while Active' ((& $qa.NameOf $qa) -eq 'Back to normal')

    Write-Host 'Quick menu: modules = Home tiles' -ForegroundColor Cyan
    foreach ($id in $homeIds) {
        $it = Get-QuickItem "mod:$id"
        if ($id -eq 'decor') { continue }   # needs an item first
        $before = [bool](Get-ModuleActive $id)
        & $it.Enter $it; Pump 30
        $after = [bool](Get-ModuleActive $id)
        T "toggle $id flips the state the Home tile reads ($before -> $after, row Get = $([bool](& $it.Get $it)))" ($after -ne $before -and [bool](& $it.Get $it) -eq $after)
        & $it.Enter $it; Pump 30
        T "toggle $id back" ([bool](Get-ModuleActive $id) -eq $before)
    }

    Write-Host 'Quick menu: preset switcher' -ForegroundColor Cyan
    $pi = Get-QuickItem 'preset'
    $n0 = [string]$script:Cur.name
    & $pi.Adjust $pi 1; Pump 50
    T "preset steps to the next one ($n0 -> $($script:Cur.name))" ([string]$script:Cur.name -ne $n0)
    & $pi.Adjust $pi -1; Pump 50
    T 'and back' ([string]$script:Cur.name -eq $n0)

    Write-Host 'Quick menu: colours last until Back to normal' -ForegroundColor Cyan
    $script:Cur.mColors = $true; $script:Cur.bri = 0; $script:Cur.con = 100; $script:Cur.gam = 100; Save-Working
    $ci = Get-QuickItem 'img:con'
    & $ci.Adjust $ci 1; Pump 20
    T "contrast raised for this session ($($script:Cur.con))" ([int]$script:Cur.con -eq 105 -and $qm.ColorBase)
    T 'the stored preset keeps its own contrast' ([int](@(Get-Presets | Where-Object { $_.name -eq $script:Cur.name })[0].con) -ne 105)
    Invoke-UiDeactivate -Quiet; Pump 50
    T "Back to normal puts the contrast back ($($script:Cur.con))" (-not $script:Store.state.active -and [int]$script:Cur.con -eq 100 -and -not $qm.ColorBase)
    $r0 = [int]$script:Cur.con
    & $ci.Adjust $ci 1; Pump 20
    T 'while Normal the sliders change nothing' ([int]$script:Cur.con -eq $r0 -and -not $qm.ColorBase)

    Write-Host 'Quick menu: Stretched screen switch' -ForegroundColor Cyan
    $x = [string][char]0x00D7
    $script:Cur.res = '1440x1080'; $script:Cur.mStretch = $true; $script:Cur.mColors = $true; $script:Cur.mGfx = $false; $script:Cur.mScreen = $true; Save-Working
    $si = Get-QuickItem 'stretch'
    T 'a Stretched screen row sits on page 1 with the modules' ($si -and $si.Kind -eq [QuickMenu]::Toggle -and $si.Page -eq 0 -and (@(Get-QuickItems | ForEach-Object { $_.Key }).IndexOf('stretch') -lt @(Get-QuickItems | ForEach-Object { $_.Key }).IndexOf('more')))
    T "the row shows the size ($(& $si.NameOf $si))" ((& $si.NameOf $si) -eq "Stretched screen (this session) $([char]0x00B7) 1440${x}1080")
    T 'its state is the Home switch (mStretch)' ((& $si.Get $si) -eq $true)
    # Normal: only the switch changes, the screen is not touched
    & $si.Enter $si; Pump 30
    T 'Normal: Enter turns the stretch off for this session only (the preset keeps it), nothing applied' (-not (Test-QuickStretch) -and [bool]$script:Cur.mStretch -and -not $script:Store.state.active -and $script:FD.Cur[0] -eq 1920 -and (& $si.Get $si) -eq $false)
    T 'the Home switch (the preset) is not touched' ((-not $u.ModStretch) -or $u.ModStretch.Checked -eq $true)
    & $si.Enter $si; Pump 30
    T 'Enter again turns it on' ((Test-QuickStretch) -and $script:FD.Cur[0] -eq 1920)
    # Active: same live apply as the Home row
    Invoke-UiActivate -Quiet; Pump 50
    T 'Active: screen stretched' ($script:Store.state.active -and $script:FD.Cur[0] -eq 1440)
    T 'Active: Fortnite file stretched too (resolution + window mode)' ((Get-TestIni 'ResolutionSizeX') -eq '1440' -and (Get-TestIni 'ResolutionSizeY') -eq '1080' -and (Get-TestIni 'FullscreenMode') -eq '1')
    T 'Active: the row shows the size the screen has now' ((& $si.NameOf $si) -like "*1440${x}1080")
    & $si.Enter $si; Pump 80
    T 'Active: switch off puts the screen back, the rest stays Active' (-not (Test-QuickStretch) -and [bool]$script:Cur.mStretch -and $script:Store.state.active -and $script:FD.Cur[0] -eq 1920)
    T 'Active: switch off puts the Fortnite file back too (resolution + window mode)' ((Get-TestIni 'ResolutionSizeX') -eq '1920' -and (Get-TestIni 'FullscreenMode') -eq '0')
    & $si.Enter $si; Pump 80
    T 'Active: switch on stretches again' ((Test-QuickStretch) -and $script:FD.Cur[0] -eq 1440)
    T 'Active: switch on writes the Fortnite file again' ((Get-TestIni 'ResolutionSizeX') -eq '1440' -and (Get-TestIni 'FullscreenMode') -eq '1')
    $stored = @(Get-Presets | Where-Object { $_.name -eq $script:Cur.name })[0]
    T 'the screen guard holds the size again' ($script:StretchGuard.Expect -and $script:StretchGuard.Expect.W -eq 1440)
    $script:Cur.res = ''; $r0 = [bool]$script:Cur.mStretch
    & $si.Enter $si; Pump 20
    T 'a preset without a stretched size: nothing changes' ([bool]$script:Cur.mStretch -eq $r0)
    $script:Cur.res = '1440x1080'
    Invoke-UiDeactivate -Quiet; Pump 50
    T 'Back to normal ends it all' (-not $script:Store.state.active -and $script:FD.Cur[0] -eq 1920 -and $null -eq $script:StretchGuard.Expect)

    Write-Host 'Quick menu: speed' -ForegroundColor Cyan
    $sw = [Diagnostics.Stopwatch]::StartNew(); 1..5 | ForEach-Object { [void](Get-QuickItems) }; $ms = $sw.ElapsedMilliseconds / 5
    T "building the items takes under 150 ms ($([int]$ms) ms)" ($ms -lt 150)
    T 'never started or stopped the game' (@($script:Calls).Count -eq 0)
} catch {
    $script:Fail++; Write-Host "  FAIL exception: $($_.Exception.Message) $($_.InvocationInfo.PositionMessage)" -ForegroundColor Red
} finally {
    try { Flush-StoreSave } catch { }
    try { [void](Close-AllOverlayWindows) } catch { }
    try { $script:Quitting = $true; if ($script:UI.Tray) { $script:UI.Tray.Visible = $false; $script:UI.Tray.Dispose() }; if (-not $script:Form.IsDisposed) { $script:Form.Close() } } catch { }
    try { if ($script:QM.Menu -and -not $script:QM.Menu.IsDisposed) { $script:QM.Menu.Dispose() } } catch { }
    try { if (Test-Path (Join-Path $data 'bin')) { Remove-Item $binCache -Recurse -Force -ErrorAction SilentlyContinue; Copy-Item (Join-Path $data 'bin') $binCache -Recurse -Force } } catch { }
    Remove-Item $data -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host "quick menu tests: $($script:Pass) passed, $($script:Fail) failed"
exit $(if ($script:Fail) { 1 } else { 0 })
