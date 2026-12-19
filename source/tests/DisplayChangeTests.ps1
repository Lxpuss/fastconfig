# Desktop size changes (the stretched screen): overlays stay on screen without rewriting their saved spot, the main window
# keeps its place in proportion and returns exactly, exclusive fullscreen is warned about. Headless: fake screen sizes, no
# window is shown. Usage: powershell -NoProfile -ExecutionPolicy Bypass -File tests\DisplayChangeTests.ps1
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'
$script:Root = Split-Path $PSScriptRoot -Parent
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('tryhard-disp-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force (Join-Path $tmp 'data') | Out-Null
$env:TRYHARD_DATA = Join-Path $tmp 'data'
. (Join-Path $PSScriptRoot 'Load-App.ps1')
foreach ($p in (Get-AppLoadList $script:Root 'core')) { . $p }
$loader = [IO.File]::ReadAllText((Join-Path $script:Root 'src\native\Loader.ps1'))
Add-Type -Path @([regex]::Matches($loader, "'(src\\[\w\\]+\.cs)'") | ForEach-Object { Join-Path $script:Root $_.Groups[1].Value }) -ReferencedAssemblies 'System.Windows.Forms', 'System.Drawing'
[Th]::LoadFonts((Join-Path $script:Root 'assets\fonts'))
# the window-place helpers of the app, taken from the file without building the window
$ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $script:Root 'src\app\MainWindow.ps1'), [ref]$null, [ref]$null)
foreach ($fn in $ast.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and @('Get-DisplayPlace', 'Set-WindowHome', 'Set-SteadyRepaint') -contains $n.Name }, $true)) { . ([scriptblock]::Create($fn.Extent.Text)) }
$script:Pass = 0; $script:Fail = 0
function T([string]$Name, $Cond) { if ($Cond) { $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor Green } else { $script:Fail++; Write-Host "  FAIL $Name" -ForegroundColor Red } }
function New-Rect($x, $y, $w, $h) { New-Object Drawing.Rectangle $x, $y, $w, $h }

Write-Host '-- main window place'
$s1 = New-Rect 0 0 1920 1080; $w1 = New-Rect 0 0 1920 1040; $s2 = New-Rect 0 0 1440 1080; $w2 = New-Rect 0 0 1440 1040
$script:WinHome = $null; $script:WinAuto = $null
$top = New-Rect 440 0 1040 700   # top centre
T 'the player''s spot is remembered' ((Set-WindowHome $top $s1 $w1) -and $script:WinHome.Bounds -eq $top)
$b = Get-DisplayPlace $script:WinHome $s2 $w2
T "stretched: still top centre, fully on screen ($b)" ($b.X -eq 200 -and $b.Y -eq 0 -and $b.Width -eq 1040 -and $b.Right -le 1440)
$script:WinAuto = $b
T 'the moved spot is not saved over the player''s own' (-not (Set-WindowHome $b $s2 $w2) -and $script:WinHome.Bounds -eq $top)
T 'back to 1920 x 1080: exactly where it was' ((Get-DisplayPlace $script:WinHome $s1 $w1) -eq $top)
$corner = New-Rect 880 340 1040 700
[void](Set-WindowHome $corner $s1 $w1); $c = Get-DisplayPlace $script:WinHome $s2 $w2
T "bottom right corner stays the bottom right corner ($c)" ($c.Right -eq 1440 -and $c.Bottom -eq 1040)
$tiny = Get-DisplayPlace @{ Bounds = (New-Rect 1500 300 1600 900); Screen = $s1; Work = $w1 } (New-Rect 0 0 1024 768) (New-Rect 0 0 1024 728)
T "a smaller screen: shrunk and inside ($tiny)" ($tiny.Left -ge 0 -and $tiny.Top -ge 0 -and $tiny.Right -le 1024 -and $tiny.Bottom -le 728)
T 'active and stretched: a move by Windows does not replace the native spot' (-not (Set-WindowHome (New-Rect 0 0 1040 700) $s2 $w2 $true))
$script:WinAuto = $b; T 'moved by hand while stretched: the new spot counts' ((Set-WindowHome (New-Rect 10 10 1040 700) $s2 $w2) -and $script:WinHome.Bounds.X -eq 10 -and -not $script:WinAuto)

$pn = New-Object Windows.Forms.Panel; Set-SteadyRepaint $pn
$gs = [Windows.Forms.Control].GetMethod('GetStyle', [Reflection.BindingFlags]'Instance,NonPublic')
T 'resize: the window panels repaint whole, double buffered, still plain panels' ($pn.GetType() -eq [Windows.Forms.Panel] -and $gs.Invoke($pn, [object[]]@([Windows.Forms.ControlStyles]::ResizeRedraw)) -and $gs.Invoke($pn, [object[]]@([Windows.Forms.ControlStyles]::OptimizedDoubleBuffer)))
$pn.Dispose()
Write-Host '-- overlays'
$wide = New-Rect 0 0 1920 1040; $narrow = New-Rect 0 0 1440 1040
foreach ($kind in 0..3) {
    [ScreenFit]::TestArea = $wide
    $iw = New-Object InputOverlayWindow
    $iw.R.ConfigureAll($kind, 0, 0, '', $false, 100, 100, 6, 4, 3, 12, 2, 100, '#000000', '#FFFFFF', '#FFFFFF', '#FFFFFF', '#000000', 0, 100, 100, 100, 100)
    $iw.PermX = 900; $iw.PermY = 1000; $iw.Place(); $p1 = $iw.Spot; $sz = $iw.R.PixelSize
    [ScreenFit]::TestArea = $narrow; $iw.ApplyScreenChange(); $p2 = $iw.Spot
    T "overlay $kind stretched: back on screen ($p1 -> $p2), saved spot untouched" ($p2.X + $sz.Width -le 1440 + 2 -and $p2.X -ge -2 -and $iw.PermX -eq 900 -and $iw.PermY -eq 1000)
    [ScreenFit]::TestArea = $wide; $iw.ApplyScreenChange()
    T "overlay $kind back to native: exactly where it was" ($iw.Spot -eq $p1)
    $iw.Dispose()
}
Write-Host '-- controller overlay (lost off screen after the stretch)'
[ScreenFit]::TestArea = $null
$sb = [Drawing.Rectangle]::Empty; $sw = [Drawing.Rectangle]::Empty
T 'the screen is asked from Windows each time, not from .NET''s cached Screen' ([ScreenFit]::Live([Drawing.Rectangle]::Empty, [ref]$sb, [ref]$sw) -and [ScreenFit]::Primary -eq [Windows.Forms.SystemInformation]::WorkingArea -and ([IO.File]::ReadAllText((Join-Path $script:Root 'src\ui\Monitor.cs')) -notmatch 'return [^\r\n]*Screen\.PrimaryScreen\.WorkingArea'))
$pad = $script:OverDefaults.pad
foreach ($area in @((New-Rect 0 0 1440 1040), (New-Rect 0 0 1280 920))) {
    [ScreenFit]::TestArea = $area
    $iw = New-Object InputOverlayWindow
    $iw.R.ConfigureAll(3, 0, 0, 'P1,P2,P3,P4', $false, 88, 65, 6, 4, 3, 10, 2, 100, '#000000', '#FFFFFF', '#FFFFFF', '#FFFFFF', '#FFFFFF', 0, 100, 100, 100, 100)
    $iw.R.Art = $true; $iw.R.ArtFill = 0
    $iw.PermX = $pad.x; $iw.PermY = $pad.y; $iw.Place(); $at = New-Object Drawing.Rectangle $iw.Spot, $iw.R.PixelSize
    T "controller at its reset spot on a $($area.Width) wide screen: whole on screen ($at)" ($at.Width -gt 40 -and $at.Left -ge 0 -and $at.Top -ge 0 -and $at.Right -le $area.Right + 2 -and $at.Bottom -le $area.Bottom + 2)
    $iw.Dispose()
}
[ScreenFit]::TestArea = $null
$without = @('DecorWindow', 'InputOverlayWindow', 'NpWindow', 'PerfOverlay', 'SessionOverlay' | Where-Object { -not (([type]$_).GetMethod('ScreenChanged', [Reflection.BindingFlags]'Instance,NonPublic,DeclaredOnly')) })
T "every saved-spot overlay window follows a screen change ($($without -join ','))" ($without.Count -eq 0)

Write-Host '-- exclusive fullscreen notice'
$script:Store = New-DefaultStore
$ini = Join-Path $tmp 'GameUserSettings.ini'; $script:App.IniPath = $ini
$prof = New-Profile -Name 'S' -Res '1440x1080'; $prof.mStretch = $true
function Write-Ini([string]$Mode, [int]$Age) { [IO.File]::WriteAllText($ini, "[$($script:SecFort)]`r`nFullscreenMode=$Mode`r`n"); [IO.File]::SetLastWriteTimeUtc($ini, [datetime]::UtcNow.AddSeconds(-$Age)) }
Write-Ini '0' 60
# the running game's window (fake): minimized, title bar / frame, covers its monitor, Windows reports exclusive Direct3D
$script:GameWindowFacts = { $null }
T 'file says exclusive but no game window: nothing claimed' ((Get-ExclusiveNotice $prof) -eq '')
$script:GameWindowFacts = { @($false, $true, $false, $false) }
T 'file says exclusive but the game is in a framed window: nothing claimed' ((Get-ExclusiveNotice $prof) -eq '')
$script:GameWindowFacts = { @($false, $false, $true, $false) }
T 'file says exclusive, borderless-looking window, Windows does not confirm: nothing claimed' ((Get-ExclusiveNotice $prof) -eq '')
$script:GameWindowFacts = { @($true, $false, $false, $false) }   # alt-tabbed out of exclusive fullscreen: minimized
T 'exclusive + stretched preset: warned, with the exact fix' ((Get-ExclusiveNotice $prof) -like '*Video > Window mode > Windowed Fullscreen*')
Write-Ini '1' 30
$script:GameWindowFacts = { @($false, $false, $true, $false) }
T 'windowed fullscreen: no notice (the changed file is read again)' ((Get-ExclusiveNotice $prof) -eq '')
Write-Ini '0' 10; $prof.mStretch = $false
T 'preset without stretch: no notice' ((Get-ExclusiveNotice $prof) -eq '')

Write-Host ''
Write-Host "display change tests: $script:Pass passed, $script:Fail failed"
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
exit $(if ($script:Fail) { 1 } else { 0 })
