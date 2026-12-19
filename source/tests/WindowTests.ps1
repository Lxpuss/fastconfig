# Resizable / maximisable main window (0.9.1, docs\SIMPLIFY-091.md "Resizable window"): the real main window, built off-screen
# on a temporary data folder (HeadlessForm: -32000, never activated), resized to many sizes; maximise / full screen / the
# saved place are checked on the form class itself and on a real but CLOAKED window (DWM cloak: nothing ever appears).
# Nothing here touches the real screen, the real data folder, Fortnite or the registry.
#   powershell -NoProfile -ExecutionPolicy Bypass -STA -File tests\WindowTests.ps1 [-Shots <folder>]     (exit code 0 = all passed)
param([string]$Shots = '')
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { Write-Host 'Run with -STA'; exit 2 }

$data = Join-Path ([IO.Path]::GetTempPath()) ('fastconfig-win-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$binCache = Join-Path ([IO.Path]::GetTempPath()) 'fastconfig-win-bin'   # compiled UI kept between runs (rebuilt when sources change)
New-Item -ItemType Directory -Force $data | Out-Null
if (Test-Path $binCache) { Copy-Item $binCache (Join-Path $data 'bin') -Recurse -Force }
$env:TRYHARD_DATA = $data
# the real %APPDATA% / %LOCALAPPDATA% are never read or written (the tray, the start-up entry and the logs stay under TRYHARD_DATA / temp)
$env:APPDATA = Join-Path $data 'appdata'; $env:LOCALAPPDATA = Join-Path $data 'localappdata'
New-Item -ItemType Directory -Force $env:APPDATA, $env:LOCALAPPDATA | Out-Null
$script:Root = Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'Load-App.ps1')
foreach ($p in (Get-AppLoadList $script:Root 'core')) { . $p }
$script:App.IniPath = Join-Path $data 'no-fortnite\GameUserSettings.ini'   # never the real game file
. (Join-Path $script:Root 'src\native\Loader.ps1')
Import-Native
[Th]::LoadFonts((Join-Path $script:Root 'assets\fonts'))
Import-Store
foreach ($p in (Get-AppLoadList $script:Root 'app')) { . $p }
$script:Headless = $true
# Safety: nothing here may change the real system.
function Set-ScreenResolution { [pscustomobject]@{ Ok = $true; Stretched = $true; Message = 'stub' } }
function Set-ImageAdjust { $true }
function Reset-Screen { }
function Restore-ScreenResolution { }
function Start-RestoreWatcher { $true }
function Set-StartWithWindows { }
function Test-FortniteRunning { $false }
function Get-PerfSample { [pscustomobject]@{ Cpu = 10; Gpu = 20; Ram = 30 } }
function Set-StartupEntry { }
$script:Pass = 0; $script:Fail = 0
function T([string]$Name, $Cond) { if ($Cond) { $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor Green } else { $script:Fail++; Write-Host "  FAIL $Name" -ForegroundColor Red } }
function Pump([int]$Ms = 0) { [Windows.Forms.Application]::DoEvents(); if ($Ms) { Start-Sleep -Milliseconds $Ms; [Windows.Forms.Application]::DoEvents() } }
function Get-All($Root) { foreach ($c in $Root.Controls) { $c; Get-All $c } }
function Rc([int]$x, [int]$y, [int]$w, [int]$h) { New-Object Drawing.Rectangle $x, $y, $w, $h }
function Size2([int]$w, [int]$h) { New-Object Drawing.Size $w, $h }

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
    Write-Host 'Window tests (off-screen)' -ForegroundColor Cyan
    $script:WindowPlaceSaveInTests = $true   # Save-WindowPlace works from the off-screen window here (it never does in -Shots)
    function Set-TestSize([int]$W, [int]$H) { $script:Form.ForceBounds((Rc (-32000) (-32000) $W $H)); Pump 120 }
    $sizes = @(@(1040, 700, 'design'), @(1280, 800, 'mid'), @(1920, 1040, 'fhd'), @(2560, 1400, 'qhd'), @(1040, 1400, 'tall'), @(3840, 1900, '4k'), @(1040, 700, 'back'))

    # ---------- WinPlace: pure helpers ----------
    Write-Host 'WinPlace (pure)' -ForegroundColor Cyan
    $m = [WinPlace]::MinFor((Rc 0 0 1920 1040)); T 'minimum on a big screen = the design size 1040 x 700' ($m.Width -eq 1040 -and $m.Height -eq 700)
    $m = [WinPlace]::MinFor((Rc 0 0 1280 672)); T 'minimum on a 1280 x 672 work area (laptop at 150 %) = 1040 x 672' ($m.Width -eq 1040 -and $m.Height -eq 672)
    $m = [WinPlace]::MinFor((Rc 0 0 1024 728)); T 'minimum on a stretched 1024 x 728 work area = 1024 x 700' ($m.Width -eq 1024 -and $m.Height -eq 700)
    $r0 = [Drawing.Rectangle]::Empty; $mx0 = $false
    T 'place text: round trip with the maximised flag' ([WinPlace]::TryParse([WinPlace]::Format((Rc (-1800) 40 1300 820), $true), [ref]$r0, [ref]$mx0) -and $r0 -eq (Rc (-1800) 40 1300 820) -and $mx0)
    T 'place text: not maximised' ([WinPlace]::TryParse('10;20;1040;700;0', [ref]$r0, [ref]$mx0) -and $r0 -eq (Rc 10 20 1040 700) -and -not $mx0)
    T 'place text: 4 numbers (no flag) are accepted as normal' ([WinPlace]::TryParse('10;20;1040;700', [ref]$r0, [ref]$mx0) -and -not $mx0)
    foreach ($bad in '', 'abc', '1;2;3', '1;2;x;4;0', '0;0;50;50;0', '0;0;99999;700;0', '999999;0;1040;700;0', ';;;;') { T "place text: '$bad' is refused (old / broken data)" (-not [WinPlace]::TryParse($bad, [ref]$r0, [ref]$mx0)) }
    $one = [Drawing.Rectangle[]]@((Rc 0 0 1920 1040))
    T 'fit: a window inside the screen stays where it is' ([WinPlace]::Fit((Rc 100 80 1200 800), $one, 0) -eq (Rc 100 80 1200 800))
    T 'fit: bigger than the work area = the work area' ([WinPlace]::Fit((Rc 0 0 3000 2000), $one, 0) -eq (Rc 0 0 1920 1040))
    T 'fit: half off the right edge = moved back in, same size' ([WinPlace]::Fit((Rc 1500 100 1200 800), $one, 0) -eq (Rc 720 100 1200 800))
    T 'fit: monitor gone (saved on a second screen, one left) = centred on the main one' ([WinPlace]::Fit((Rc 2100 200 1200 800), $one, 0) -eq (Rc 360 120 1200 800))
    T 'fit: far off every screen = centred' ([WinPlace]::Fit((Rc (-20000) (-9000) 1100 760), $one, 0) -eq (Rc 410 140 1100 760))
    T 'fit: title strip hidden above the screen = brought back' (([WinPlace]::Fit((Rc 100 (-500) 1200 800), $one, 0)).Y -ge 0)
    T 'fit: smaller than the minimum = raised to 1040 x 700' (([WinPlace]::Fit((Rc 100 100 400 300), $one, 0)).Size -eq (Size2 1040 700))
    $two = [Drawing.Rectangle[]]@((Rc 0 0 1920 1040), (Rc 1920 0 2560 1400))
    T 'fit: two monitors, saved on the second one = stays on it' ([WinPlace]::Fit((Rc 2300 100 1400 900), $two, 0) -eq (Rc 2300 100 1400 900))
    T 'fit: two monitors, the second one is bigger: a big window on it is kept' ([WinPlace]::Fit((Rc 2000 50 2400 1300), $two, 0) -eq (Rc 2000 50 2400 1300))
    $left = [Drawing.Rectangle[]]@((Rc 0 0 1920 1040), (Rc (-1920) 0 1920 1040))
    T 'fit: a monitor left of the main one (negative x) is kept' ([WinPlace]::Fit((Rc (-1500) 100 1200 800), $left, 0) -eq (Rc (-1500) 100 1200 800))
    $small = [Drawing.Rectangle[]]@((Rc 0 0 1280 672))
    T 'fit: work area smaller than the design = as small as the work area, never under the taskbar' ([WinPlace]::Fit((Rc 0 0 1040 700), $small, 0) -eq (Rc 0 0 1040 672))
    T 'default: the design size centred on the work area' ([WinPlace]::Default((Rc 0 0 1920 1040)) -eq (Rc 440 170 1040 700))
    T 'default: a work area smaller than the design' ([WinPlace]::Default((Rc 0 0 1024 728)) -eq (Rc 0 14 1024 700))
    $b = Rc 1000 500 1200 800
    T 'edges: middle of the window = none' ([WinPlace]::Hit((New-Object Drawing.Point 1600, 900), $b, 5, 12) -eq 0)
    T 'edges: left / right / bottom' (([WinPlace]::Hit((New-Object Drawing.Point 1002, 900), $b, 5, 12) -eq 10) -and ([WinPlace]::Hit((New-Object Drawing.Point 2198, 900), $b, 5, 12) -eq 11) -and ([WinPlace]::Hit((New-Object Drawing.Point 1500, 1298), $b, 5, 12) -eq 15))
    T 'edges: top edge on the left of the title bar buttons, none above them' (([WinPlace]::Hit((New-Object Drawing.Point 1500, 501), $b, 5, 12) -eq 12) -and ([WinPlace]::Hit((New-Object Drawing.Point 2100, 501), $b, 5, 12) -eq 0))
    T 'edges: the four corners' (([WinPlace]::Hit((New-Object Drawing.Point 1003, 503), $b, 5, 12) -eq 13) -and ([WinPlace]::Hit((New-Object Drawing.Point 1003, 1297), $b, 5, 12) -eq 16) -and ([WinPlace]::Hit((New-Object Drawing.Point 2197, 1297), $b, 5, 12) -eq 17))
    T 'edges: top right corner is the right edge below the buttons' ([WinPlace]::Hit((New-Object Drawing.Point 2198, 520), $b, 5, 12) -eq 11)
    T 'edges: outside the window = none' ([WinPlace]::Hit((New-Object Drawing.Point 900, 900), $b, 5, 12) -eq 0)

    # ---------- settings: old files load unchanged ----------
    Write-Host 'Saved place' -ForegroundColor Cyan
    $old = [pscustomobject]@{ theme = 'light'; accent = 'Lime'; closeToTray = $false; hotkey = 'Ctrl + Alt + T' }
    $ms = Merge-Settings $old
    T 'old settings (no windowPlace) load as before, the place is empty' ($ms.windowPlace -eq '' -and $ms.theme -eq 'light' -and $ms.closeToTray -eq $false -and $ms.hotkey -eq 'Ctrl + Alt + T')
    $ms = Merge-Settings ([pscustomobject]@{ windowPlace = 12345 }); T 'a damaged windowPlace (not text) becomes empty' ($ms.windowPlace -eq '')
    $ms = Merge-Settings ([pscustomobject]@{ windowPlace = '10;20;1300;800;1' }); T 'a good windowPlace is kept' ($ms.windowPlace -eq '10;20;1300;800;1')
    T 'New-DefaultSettings declares windowPlace (Merge-Settings drops unknown keys)' ([bool](New-DefaultSettings).PSObject.Properties['windowPlace'])
    $w1 = [Drawing.Rectangle[]]@((Rc 0 0 1920 1040))
    $ps = Get-WindowPlaceStart '' $w1 0 (New-Object Drawing.Point 500, 500); T 'no saved place = the design size centred (first start)' ($ps.Rect -eq (Rc 440 170 1040 700) -and -not $ps.Max -and -not $ps.Saved)
    $ps = Get-WindowPlaceStart 'garbage' $w1 0 (New-Object Drawing.Point 500, 500); T 'a broken saved place = the first-start place' ($ps.Rect -eq (Rc 440 170 1040 700) -and -not $ps.Saved)
    $ps = Get-WindowPlaceStart '100;80;1300;820;1' $w1 0; T 'saved place, maximised: bounds kept, Max set' ($ps.Rect -eq (Rc 100 80 1300 820) -and $ps.Max -and $ps.Saved)
    $ps = Get-WindowPlaceStart '3000;50;1300;820;0' $w1 0; T 'saved place off every screen = centred on the main one' ($ps.Rect -eq (Rc 310 110 1300 820) -and -not $ps.Max)
    $ps = Get-WindowPlaceStart '1700;900;1300;820;0' $w1 0; T 'saved place half off the screen = moved fully in' ($ps.Rect -eq (Rc 620 220 1300 820))
    $ps = Get-WindowPlaceStart '0;0;1040;700;0' ([Drawing.Rectangle[]]@((Rc 0 0 1280 672))) 0; T 'saved design size on a small work area = fitted to it' ($ps.Rect -eq (Rc 0 0 1040 672))
    # the round trip through the real settings and the saved file
    $f = $script:Form
    Set-TestSize 1500 900; $f.ForceBounds((Rc 400 300 1500 900)); Pump 50
    $script:Store.settings.windowPlace = ''
    Save-WindowPlace
    T 'Save-WindowPlace writes the restored bounds + flag' ($script:Store.settings.windowPlace -eq '400;300;1500;900;0')
    $f.SetMaximised($true); Pump 50; Save-WindowPlace
    T 'maximised: the restored (not the maximised) bounds are saved with max = 1' ($script:Store.settings.windowPlace -eq '400;300;1500;900;1')
    Save-Store
    $disk = Get-Content -LiteralPath $script:App.DataFile -Raw | ConvertFrom-Json
    $re = Merge-Settings $disk.settings
    T 'the saved file brings the same place back' ($re.windowPlace -eq '400;300;1500;900;1')
    $f.SetMaximised($false); Pump 50
    T 'back to normal: the same bounds as before maximising' ($f.Bounds -eq (Rc 400 300 1500 900))
    Save-WindowPlace; T 'normal again: flag 0' ($script:Store.settings.windowPlace -eq '400;300;1500;900;0')
    $before = $script:Store.settings.windowPlace; $f.SetFullScreen($true); Pump 50; Save-WindowPlace
    T 'full screen is saved as maximised (the next start never opens in full screen)' ($script:Store.settings.windowPlace -eq '400;300;1500;900;1')
    $f.SetFullScreen($false); Pump 50; Save-WindowPlace

    # ---------- maximise / full screen (computed off-screen) ----------
    Write-Host 'Maximise and full screen (simulated bounds)' -ForegroundColor Cyan
    $f.SimWork = Rc 0 0 2560 1400; $f.SimScreen = Rc 0 0 2560 1440
    $f.ForceBounds((Rc (-32000) (-32000) 1040 700)); Pump 80
    T 'normal: not maximised, not full screen' (-not $f.Maximised -and -not $f.FullScreen)
    $f.ToggleMaximise(); Pump 120
    T 'maximise: the window takes the work area (2560 x 1400)' ($f.Maximised -and $f.Width -eq 2560 -and $f.Height -eq 1400)
    T 'maximise: the page column is centred and the sidebar follows the height' (($script:Content.Left -eq [int]((2560 - 62 - 844) / 2) -or $script:CurrentPage -eq 'Home') -and $script:Side.Height -eq 1400 - 44)
    $f.ToggleMaximise(); Pump 120
    T 'restore: back to 1040 x 700' (-not $f.Maximised -and $f.Width -eq 1040 -and $f.Height -eq 700)
    $f.ToggleFullScreen(); Pump 120
    T 'F11: the window covers the whole screen (2560 x 1440)' ($f.FullScreen -and $f.Width -eq 2560 -and $f.Height -eq 1440)
    T 'full screen: the edges do not resize' (-not $f.EdgesActive)
    $f.ToggleFullScreen(); Pump 120
    T 'F11 again: back to 1040 x 700' (-not $f.FullScreen -and -not $f.Maximised -and $f.Width -eq 1040 -and $f.Height -eq 700)
    $f.ToggleMaximise(); Pump 60; $f.ToggleFullScreen(); Pump 60
    T 'maximised then F11 = full screen' ($f.FullScreen -and $f.Height -eq 1440)
    $f.ToggleFullScreen(); Pump 60
    T 'F11 out of full screen returns to MAXIMISED when it was' ($f.Maximised -and -not $f.FullScreen -and $f.Height -eq 1400)
    $f.ToggleMaximise(); Pump 60
    T 'and one more restore gives the first size' ($f.Width -eq 1040 -and $f.Height -eq 700)
    T 'F11 is handled by the form itself (ProcessCmdKey)' ($f.GetType().GetMethod('ProcessCmdKey', [Reflection.BindingFlags]'NonPublic,Instance').DeclaringType.Name -eq 'SizableForm')
    $f.SetMaximised($true); Pump 40; $f.Hide(); Show-MainWindow; Pump 60
    T 'tray: Show-MainWindow brings a maximised window back maximised' ($f.Maximised)
    $f.SetMaximised($false); Pump 40

    # ---------- title bar ----------
    Write-Host 'Title bar' -ForegroundColor Cyan
    $tb = @($f.Controls | Where-Object { $_ -is [TitleBar] })[0]
    T 'title bar: minimise, maximise, close from left to right, 46 px each, inside the bar' ($tb.MinimizeRect.Width -eq 46 -and $tb.MaximizeRect.Width -eq 46 -and $tb.CloseRect.Width -eq 46 -and $tb.MinimizeRect.Right -eq $tb.MaximizeRect.Left -and $tb.MaximizeRect.Right -eq $tb.CloseRect.Left -and $tb.CloseRect.Right -eq $tb.Width)
    $BF = [Reflection.BindingFlags]'NonPublic,Public,Instance'
    function Send-TbMouse($Name, [int]$X, [int]$Y, [int]$Clicks = 1) {
        [Windows.Forms.MouseEventArgs]$e = [Windows.Forms.MouseEventArgs]::new([Windows.Forms.MouseButtons]::Left, $Clicks, $X, $Y, 0)
        [void]$tb.GetType().GetMethod($Name, $BF, $null, [Type[]]@([Windows.Forms.MouseEventArgs]), $null).Invoke($tb, @(,[object]$e.psobject.BaseObject))
    }
    $mx = $tb.MaximizeRect; Send-TbMouse 'OnMouseDown' ($mx.X + 20) 20; Send-TbMouse 'OnMouseUp' ($mx.X + 20) 20; Pump 60
    T 'click on the maximise button maximises' ($f.Maximised)
    $mx = $tb.MaximizeRect; T 'the maximise button follows the right edge (2560 wide)' ($mx.Right + 46 -eq 2560)
    Send-TbMouse 'OnMouseDown' ($mx.X + 20) 20; Send-TbMouse 'OnMouseUp' ($mx.X + 20) 20; Pump 60
    T 'click again restores' (-not $f.Maximised)
    Send-TbMouse 'OnMouseDown' 400 20 2; Pump 60
    T 'double-click on the bar maximises' ($f.Maximised)
    Send-TbMouse 'OnMouseDown' 400 20 2; Pump 60
    T 'double-click again restores' (-not $f.Maximised)
    $n0 = $script:Form.Width
    Send-TbMouse 'OnMouseDown' 400 20 1; Pump 30
    T 'one click on the bar only starts a drag (nothing changes off-screen)' ($script:Form.Width -eq $n0 -and -not $f.Maximised)
    T 'the minimise event still exists on the bar' ([bool]($tb.GetType().GetEvent('MinimizeClicked')))

    # ---------- layout at every size ----------
    Write-Host 'Layout at several sizes' -ForegroundColor Cyan
    $pageNames = @('Home', 'Settings', 'Modules', 'Presets', 'Game', 'Crosshair', 'Overlays', 'Controller', 'Optimization', 'QuickMenu') | Where-Object { $script:AllPages.Contains($_) -and (Test-PageAllowed $_) -and (Test-Path ('Function:\' + $script:AllPages[$_])) }
    function Get-OverlapCount($Page) {
        $n = 0; $st = New-Object Collections.Stack; $st.Push($Page)
        while ($st.Count) {
            $c = $st.Pop()
            $kids = @($c.Controls | Where-Object { $_.Visible -and $_.Dock -eq 'None' -and $_.Width -gt 2 -and $_.Height -gt 2 })
            if ($kids.Count -le 300) {
                for ($i = 0; $i -lt $kids.Count; $i++) { for ($j = $i + 1; $j -lt $kids.Count; $j++) {
                    $x = [Drawing.Rectangle]::Intersect($kids[$i].Bounds, $kids[$j].Bounds); if ($x.Width -gt 3 -and $x.Height -gt 3) { $n++ } } }
            }
            foreach ($k in $c.Controls) { if ($k.HasChildren -and $k.Visible) { $st.Push($k) } }
        }
        return $n
    }
    function Get-OutsideCount($Page) {   # visible descendants (not in a scrolling parent) whose right edge is beyond their parent's width
        $n = 0; $st = New-Object Collections.Stack; $st.Push($Page)
        while ($st.Count) {
            $c = $st.Pop()
            if (-not ($c -is [Windows.Forms.ScrollableControl] -and $c.AutoScroll)) { foreach ($k in $c.Controls) { if ($k.Visible -and $k.Dock -eq 'None' -and $k.Right -gt $c.ClientSize.Width + 1) { $n++ } } }
            foreach ($k in $c.Controls) { if ($k.HasChildren -and $k.Visible) { $st.Push($k) } }
        }
        return $n
    }
    $design = @{}
    Set-TestSize 1040 700
    foreach ($pn in $pageNames) { Show-Page $pn; Pump 80; $design[$pn] = @{ Over = Get-OverlapCount $script:Pages[$pn]; Out = Get-OutsideCount $script:Pages[$pn] } }
    foreach ($s in $sizes) {
        $W = $s[0]; $H = $s[1]; $tag = "$W x $H"
        Set-TestSize $W $H
        $cl = $f.ClientSize
        T "[$tag] client area = window size, title bar and side bar follow" ($cl.Width -eq $W -and $cl.Height -eq $H -and $tb.Width -eq $W -and $script:Side.Height -eq $H - 44 -and $script:ContentOuter.Width -eq $W - 62 -and $script:ContentOuter.Height -eq $H - 44)
        T "[$tag] title bar buttons stay at the right edge" ($tb.CloseRect.Right -eq $W -and $tb.MaximizeRect.Right -eq $tb.CloseRect.Left -and $tb.MinimizeRect.Left -gt 300)
        $nav = @($script:Nav.Values | Where-Object { $_.Visible } | Sort-Object Top)
        $okNav = $true; for ($i = 0; $i -lt $nav.Count - 1; $i++) { if ($nav[$i].Top + $nav[$i].Height -gt $nav[$i + 1].Top + 1 -and -not $nav[$i].Sliding -and -not $nav[$i + 1].Sliding) { $okNav = $false } }
        Pump 250
        $nav = @($script:Nav.Values | Where-Object { $_.Visible } | Sort-Object Top)
        $okNav = $true; for ($i = 0; $i -lt $nav.Count - 1; $i++) { if ($nav[$i].Top + $nav[$i].Height -gt $nav[$i + 1].Top + 1) { $okNav = $false } }
        T "[$tag] sidebar items do not overlap and all fit ($($nav.Count) items, last bottom $($nav[-1].Top + $nav[-1].Height) of $($script:Side.Height))" ($okNav -and $nav[-1].Top + $nav[-1].Height -le $script:Side.Height - 40)
        T "[$tag] game status dot and text sit at the bottom of the sidebar" ($u.NavDot.Bottom -le $script:Side.Height -and $u.NavDot.Top -gt $nav[-1].Top + $nav[-1].Height - 4 -and $u.NavGame.Bottom -le $script:Side.Height)
        foreach ($pn in $pageNames) {
            Show-Page $pn; Pump 60
            $pg = $script:Pages[$pn]
            if ($pn -eq 'Home') { T "[$tag] Home fills the page area" ($script:Content.Bounds -eq (Rc 0 0 ($W - 62) ($H - 44))) }
            else {
                $cw = [Math]::Min(844, $W - 62); $cx = [int](($W - 62 - $cw) / 2)
                T "[$tag] $pn : the page column is centred ($cw px) and uses the full height" ($script:Content.Bounds -eq (Rc $cx 0 $cw ($H - 44)) -and $pg.Bounds.Width -eq $cw -and $pg.Bounds.Height -eq $H - 44)
            }
            $o = Get-OverlapCount $pg; $ou = Get-OutsideCount $pg
            T "[$tag] $pn : no new overlapping controls ($o, at the design size $($design[$pn].Over))" ($o -le $design[$pn].Over)
            T "[$tag] $pn : nothing new beyond its parent's right edge ($ou, design $($design[$pn].Out))" ($ou -le $design[$pn].Out)
        }
        Show-Page 'Home'; Pump 60
        $hr = $u.HomeRight; $hp = $u.HomeParts
        T "[$tag] Home list: at most 960 px wide, inside its column, rows as wide as the list" ($hp.Width -le 960 -and $hp.Left -ge 30 -and $hp.Right -le $hr.ClientSize.Width -and @($hp.Controls | Where-Object { $_.Visible -and $_.Width -ne $hp.Width }).Count -eq 0)
        $hero = $u.HomeHero; T "[$tag] Home hero column keeps 340 px and its button sits above the bottom ($($u.MainBtn.Bottom) of $($hero.Height))" ($hero.Width -eq 340 -and $u.MainBtn.Bottom -le $hero.Height - 20 -and $u.MainBtn.Left -ge 0 -and $u.MainBtn.Right -le $hero.Width)
        $cols = @($script:ColRules | Where-Object { $_.Visible }).Count
        Show-Page 'Settings'; Pump 40
        $cols2 = @($script:ColRules | Where-Object { $_.Visible }).Count
        T "[$tag] column hairlines: none on Home, two beside a page column when the window is wider than the column" ($cols -eq 0 -and $cols2 -eq $(if ($W - 62 -ge 844 + 160) { 2 } else { 0 }))
        $before = $f.Controls.Count
        Show-Toast 'Window size test' 1; Pump 500
        $tt = $u.Toast
        T "[$tag] toast is inside the window, centred, above the bottom edge" ($tt.Left -ge 0 -and $tt.Right -le $W -and $tt.Bottom -le $H -and [Math]::Abs(($tt.Left + $tt.Width / 2) - $W / 2) -le 2)
        Show-Page 'Home'
    }
    # first-run screen at a big size
    Set-TestSize 2560 1400
    Show-FirstRun; Pump 100
    $fr = $u.FrPanel
    T 'first run at 2560 x 1400: the panel covers the page area under the title bar' ($fr -and $fr.Left -eq 0 -and $fr.Top -eq 44 -and $fr.Width -eq 2560 -and $fr.Height -eq 1400 - 44)
    Close-FirstRun; Pump 60
    # small screen: the scrolling behaviour is kept
    $f.MinimumSize = New-Object Drawing.Size 640, 420
    Set-WindowFit (Size2 1024 728); Pump 60
    T 'a small window (stretched 1024 x 768 desktop) still scrolls its page area' ($script:Content.AutoScroll)
    Set-TestSize 1920 1040; Pump 60
    T 'a big window does not scroll its page area (the resize handler turns it off)' (-not $script:Content.AutoScroll)
    $f.UpdateMinimum()
    T 'minimum size = the design size on this (simulated) screen' ($f.MinimumSize.Width -eq 1040 -and $f.MinimumSize.Height -eq 700)

    # ---------- resize cost and idle ----------
    Write-Host 'Resize cost' -ForegroundColor Cyan
    foreach ($pn in 'Home', 'Settings', 'Crosshair') {
        Show-Page $pn; Pump 100
        $sw = [Diagnostics.Stopwatch]::StartNew(); $steps = 60
        for ($i = 0; $i -lt $steps; $i++) { $w = 1040 + ($i % 30) * 24 + [int]($i / 30) * 100; $h = 700 + ($i % 30) * 10; $f.ForceBounds((Rc (-32000) (-32000) $w $h)); [Windows.Forms.Application]::DoEvents() }
        $per = [Math]::Round($sw.ElapsedMilliseconds / $steps, 1)
        Write-Host "       $pn : $per ms per resize step (layout + handlers; off-screen window paints nothing)" -ForegroundColor DarkGray
        T "$pn : a resize step costs under 25 ms of layout and handlers ($per ms)" ($per -lt 25)
    }
    Set-TestSize 1040 700; Pump 600
    T 'idle after resizing: the sidebar re-layout timer has stopped' (-not $u.NavResizeT.Enabled)
    $extra = @([Windows.Forms.Application]::OpenForms | ForEach-Object { $_ } | Where-Object { $_ -ne $f -and -not $_.IsDisposed -and $_.Visible })
    T "no extra window is open after the resizing ($($extra.Count))" ($extra.Count -eq 0)

    # ---------- pictures ----------
    if ($Shots) {
        New-Item -ItemType Directory -Force $Shots | Out-Null
        foreach ($s in @(@(1040, 700, 'design'), @(1920, 1040, 'fhd'), @(2560, 1400, 'qhd'), @(1040, 1400, 'tall'))) {
            Set-TestSize $s[0] $s[1]
            foreach ($pg in 'Home', 'Settings', 'Crosshair', 'Overlays', 'Modules') {
                Show-Page $pg; Pump 300
                Save-FormShot $Shots ("{0}-{1}" -f $pg, $s[2])
            }
        }
        # a dialog over a maximised-size window: dimmed window, the card in the middle (drawn to a picture, never shown)
        foreach ($s in @(@(2560, 1400, 'qhd'), @(1040, 1400, 'tall'))) {
            Set-TestSize $s[0] $s[1]; Show-Page 'Settings'; Pump 200
            $d = [Dlg2]::Build((Tx 'Delete this preset?'), (Tx '"{0}" is deleted. This can''t be undone.' 'My preset'), [string[]]@((Tx 'Cancel'), (Tx 'Delete')), -1, 1, $null)
            try {
                [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 400; [Windows.Forms.Application]::DoEvents()
                $bmp = New-Object Drawing.Bitmap $f.Width, $f.Height
                $f.DrawToBitmap($bmp, (Rc 0 0 $f.Width $f.Height))
                $sd = $script:Side; $sd.DrawToBitmap($bmp, (Rc $sd.Left $sd.Top $sd.Width $sd.Height))
                $db = New-Object Drawing.Bitmap $d.Width, $d.Height
                $d.DrawToBitmap($db, (Rc 0 0 $d.Width $d.Height)); foreach ($c in @($d.Controls)) { $c.DrawToBitmap($db, $c.Bounds) }
                $g = [Drawing.Graphics]::FromImage($bmp); [Th]::Hq($g)
                $dim = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(102, 0, 0, 0)); $g.FillRectangle($dim, 0, 0, $f.Width, $f.Height); $dim.Dispose()
                $x = [int](($f.Width - $d.Width) / 2); $y = [int](($f.Height - $d.Height) / 2)
                $rp = [Th]::Round((New-Object Drawing.RectangleF $x, $y, $d.Width, $d.Height), 12)
                $g.SetClip($rp); $g.DrawImageUnscaled($db, $x, $y); $g.ResetClip(); $rp.Dispose(); $g.Dispose(); $db.Dispose()
                $bmp.Save((Join-Path $Shots "Dialog-$($s[2]).png"), [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
            } finally { $d.Dispose() }
        }
        # gradient themes at a big size (the gradient fills the whole window)
        Set-TestSize 2560 1400
        Set-AppTheme -Accent '#FF9EC0' -Accent2 '#6AE3FF' -Background '#141028' -Text '#F2F4F8' -Areas 'accent=@90;bg=#141028,#3A1040@45;side=#0A2A33,#101018@90;panel=#2A2450,#402040@0;title=#FFE08A,#FF7AB0@0'
        foreach ($pg in 'Home', 'Settings') { Show-Page $pg; Pump 300; Save-FormShot $Shots ("{0}-qhd-gradient" -f $pg) }
        Set-AppTheme -Accent '#2B6BFF' -Accent2 '#8A3CE0' -Background '#FFF6E8' -Text '#221A12' -Areas 'accent=@0;bg=#FFF6E8,#E4F0FF,#F6E6FF@135;side=#2A14B8,#8A1060@90;panel=#FFE3C2,#FFD6E4@45;title=#1B3FB0,#7A1E86@0'
        foreach ($pg in 'Home', 'Settings') { Show-Page $pg; Pump 300; Save-FormShot $Shots ("{0}-qhd-light-gradient" -f $pg) }
    }
} catch {
    Write-Host "CRASH: $($_.Exception.ToString())" -ForegroundColor Red; $script:Fail++
} finally {
    try { $script:Quitting = $true; if ($script:UI.Tray) { $script:UI.Tray.Visible = $false }; if ($script:Form) { $script:Form.Close() } } catch { }
    try { [Windows.Forms.Application]::DoEvents() } catch { }
    try { $bin = Join-Path $data 'bin'; if (Test-Path $bin) { if (Test-Path $binCache) { Remove-Item $binCache -Recurse -Force }; Copy-Item $bin $binCache -Recurse -Force } } catch { }
    Write-Host ''
    Write-Host "Passed: $($script:Pass)   Failed: $($script:Fail)"
    try { Remove-Item $data -Recurse -Force -ErrorAction SilentlyContinue } catch { }
}
if ($script:Fail -gt 0) { exit 1 } else { exit 0 }
