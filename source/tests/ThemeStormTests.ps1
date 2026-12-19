# Theme / background flicker and rainbow checks (owner report 2026-12-09: "a kind of rainbow that changes weirdly, flickering, all over the app").
# The REAL main window off-screen (temp TRYHARD_DATA / APPDATA / LOCALAPPDATA, cloaked, nothing on the real screen).
# Measures: idle repaints and running timers of a default look, no animated colour in the default settings, a storm of live
# previews leaves the window identical to one built in the final look, the picker leaves no timer / flag behind.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -STA -File tests\ThemeStormTests.ps1   (exit code 0 = all passed)
param([int]$IdleSeconds = 6)
$ErrorActionPreference = 'Stop'
$env:TRYHARD_V2 = '0'
Remove-Item Env:TRYHARD_LANG, Env:TRYHARD_REAL_DISPLAY, Env:TRYHARD_THEME -ErrorAction SilentlyContinue
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { Write-Host 'Run with -STA'; exit 2 }

$data = Join-Path ([IO.Path]::GetTempPath()) ('fastconfig-storm-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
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

Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition @'
using System; using System.Drawing; using System.Drawing.Imaging; using System.Collections.Generic; using System.Windows.Forms;
public class StormCount : IMessageFilter {
    public int Paint, Timer; public Dictionary<string,int> ByTarget = new Dictionary<string,int>();
    public bool PreFilterMessage(ref Message m) {
        if (m.Msg == 0x000F) { Paint++; Control c = Control.FromHandle(m.HWnd); string k = c == null ? "?" : c.GetType().Name + ":" + c.Name; int n; ByTarget.TryGetValue(k, out n); ByTarget[k] = n + 1; }
        else if (m.Msg == 0x0113) { Timer++; string k = "T" + m.WParam.ToInt64(); int n; ByTarget.TryGetValue(k, out n); ByTarget[k] = n + 1; }
        return false;
    }
    public void Reset() { Paint = 0; Timer = 0; ByTarget.Clear(); }
    public string Top() { var l = new List<KeyValuePair<string,int>>(ByTarget); l.Sort((a, b) => b.Value.CompareTo(a.Value)); var s = new List<string>(); for (int i = 0; i < Math.Min(12, l.Count); i++) s.Add(l[i].Key + "=" + l[i].Value); return string.Join(" ", s.ToArray()); }
}
public static class StormDiff {
    // largest per-channel difference and the number of pixels that differ by more than 'tol'
    public static int[] Compare(Bitmap a, Bitmap b, int tol) {
        int w = Math.Min(a.Width, b.Width), h = Math.Min(a.Height, b.Height), max = 0, cnt = 0;
        var da = a.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        var db = b.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        try {
            unsafeless(da, db, w, h, tol, ref max, ref cnt);
        } finally { a.UnlockBits(da); b.UnlockBits(db); }
        return new int[] { max, cnt };
    }
    static void unsafeless(BitmapData da, BitmapData db, int w, int h, int tol, ref int max, ref int cnt) {
        byte[] ra = new byte[w * 4], rb = new byte[w * 4];
        for (int y = 0; y < h; y++) {
            System.Runtime.InteropServices.Marshal.Copy(new IntPtr(da.Scan0.ToInt64() + (long)y * da.Stride), ra, 0, w * 4);
            System.Runtime.InteropServices.Marshal.Copy(new IntPtr(db.Scan0.ToInt64() + (long)y * db.Stride), rb, 0, w * 4);
            for (int x = 0; x < w; x++) {
                int d = 0;
                for (int c = 0; c < 3; c++) d = Math.Max(d, Math.Abs(ra[x * 4 + c] - rb[x * 4 + c]));
                if (d > max) max = d;
                if (d > tol) cnt++;
            }
        }
    }
}
'@

function Get-FormBitmap {
    $f = $script:Form; $bmp = New-Object Drawing.Bitmap $f.Width, $f.Height, ([Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $f.DrawToBitmap($bmp, (New-Object Drawing.Rectangle 0, 0, $f.Width, $f.Height)); return $bmp
}
function Get-HsvHex([double]$H, [double]$S = 0.8, [double]$V = 0.9) {
    $c = [Drawing.Color]::Empty; $h6 = ($H % 360) / 60.0; $i = [int][Math]::Floor($h6); $f = $h6 - $i
    $p = $V * (1 - $S); $q = $V * (1 - $S * $f); $t = $V * (1 - $S * (1 - $f))
    $rgb = switch ($i) { 0 { $V, $t, $p } 1 { $q, $V, $p } 2 { $p, $V, $t } 3 { $p, $q, $V } 4 { $t, $p, $V } default { $V, $p, $q } }
    '#{0:X2}{1:X2}{2:X2}' -f [int]($rgb[0] * 255), [int]($rgb[1] * 255), [int]($rgb[2] * 255)
}
function Test-NoMotionColour([string]$Name, $Obj) {
    $json = [string]($Obj | ConvertTo-Json -Compress -Depth 12)
    $hits = @([regex]::Matches($json, '"(rainbow|fx:[^"]*|cycle|gradient-flow)"', 'IgnoreCase') | ForEach-Object { $_.Value })
    T "default $Name has no rainbow / colour effect $($hits -join ' ')" ($hits.Count -eq 0)
}

try {
    Write-Host 'defaults: calm (no rainbow, no animated colour)' -ForegroundColor Cyan
    $def = New-DefaultSettings
    Test-NoMotionColour 'settings' $def
    T 'default: efficiency / glass flags are plain booleans' ($def.glass -is [bool] -and $def.lowFx -eq $false)
    T 'default: no custom colours, solid Lime accent' ($def.accent -eq 'Lime' -and -not $def.accent2 -and -not $def.accent3 -and -not $def.bgColor -and -not $def.themeAreas)
    Test-NoMotionColour 'overlay config' (New-OverlayConfig)
    foreach ($k in @($script:OverKinds)) { Test-NoMotionColour "overlay item $k" (New-OverlayItem $k) }
    Test-NoMotionColour 'Decor item' (New-DecorItem @{ kind = 'text' })
    Test-NoMotionColour 'session overlay' (New-SessionConfig)
    Test-NoMotionColour 'stats overlay' (New-StatsConfig)
    Test-NoMotionColour 'Now playing' (ConvertTo-NowPlayingConfig $null)
    T 'default Decor item: no idle animation' ((New-DecorItem @{ kind = 'text' }).idle -eq 'none')
    Test-NoMotionColour 'crosshair config' (New-CrossConfig)

    Write-Host 'a default window at rest: no repaint, no timer' -ForegroundColor Cyan
    Start-Window; Open-Pages
    $u = $script:UI; $f = $script:Form
    Pump 800
    $cnt = New-Object StormCount; [Windows.Forms.Application]::AddMessageFilter($cnt)
    $f0 = Get-FormBitmap
    $cnt.Reset(); $sw = [Diagnostics.Stopwatch]::StartNew(); $frames = New-Object Collections.Generic.List[object]
    while ($sw.ElapsedMilliseconds -lt $IdleSeconds * 1000) {
        Pump 50
        if ($frames.Count -lt 10 -and $sw.ElapsedMilliseconds -gt $frames.Count * 400) { $frames.Add((Get-FormBitmap)) }
    }
    $secs = $sw.Elapsed.TotalSeconds
    $paintRate = $cnt.Paint / $secs; $timerRate = $cnt.Timer / $secs
    Write-Host ("       idle {0:N1} s: {1} WM_PAINT ({2:N2}/s) {3}; {4} WM_TIMER ({5:N1}/s); frame clock timers {6}, overlay ticker subscribers {7}" -f $secs, $cnt.Paint, $paintRate, $cnt.Top(), $cnt.Timer, $timerRate, [FrameClock]::Current.Running, [OverlayTicker]::Count)
    T "idle default window: at most 1 repaint a second (got $([Math]::Round($paintRate, 2))/s: $($cnt.Top()))" ($paintRate -le 1.0)
    T "idle default window: no frame-clock timer left running ($([FrameClock]::Current.Running))" ([FrameClock]::Current.Running -eq 0)
    T "idle default window: no overlay animation subscriber ($([OverlayTicker]::Count))" ([OverlayTicker]::Count -eq 0)
    $worst = 0; $worstN = 0
    foreach ($b in $frames) { $r = [StormDiff]::Compare($f0, $b, 0); $worst = [Math]::Max($worst, $r[0]); $worstN = [Math]::Max($worstN, $r[1]); $b.Dispose() }
    T "idle default window: $($frames.Count) consecutive frames identical to the first (max channel diff $worst, differing pixels $worstN)" ($frames.Count -ge 5 -and $worst -le 2)
    $f0.Dispose(); [Windows.Forms.Application]::RemoveMessageFilter($cnt)

    Write-Host 'a storm of live previews (the picker dragged round the hue strip) then the final colour' -ForegroundColor Cyan
    $final = @{ A = '#2B6BFF'; B = '#8A3CE0'; C = ''; Bg = '#141028'; Text = '' }
    $lime = @(Get-BuiltInPalettes)[0]
    function Set-FinalLook { Set-AppTheme -Accent $final.A -Accent2 $final.B -Background $final.Bg -Save; Pump 100 }
    Use-ThemePalette $lime -Save; Pump 100
    Set-FinalLook
    $refMap = Get-ColourMap; $refBmp = Get-FormBitmap
    foreach ($case in 'accent', 'background', 'gradient') {
        Use-ThemePalette $lime -Save; Pump 100
        $hue = 0.0
        foreach ($i in 1..90) {
            $hue += 13.7 + ($i % 7)
            switch ($case) {
                'accent'     { Set-AppTheme -Accent (Get-HsvHex $hue) -Background '' }
                'background' { Set-AppTheme -Accent $final.A -Background (Get-HsvHex $hue 0.5 0.25) }
                default      { Set-AppTheme -Accent (Get-HsvHex $hue) -Accent2 (Get-HsvHex ($hue + 120)) -Background (Get-HsvHex ($hue + 60) 0.6 0.2) }
            }
            if ($i % 10 -eq 0) { Pump 20 }
        }
        T "$case storm: nothing saved by previews" ((Test-SameTheme (Get-SavedTheme) @{ A = 'Lime'; B = ''; C = ''; Bg = ''; Text = ''; X = '' }))
        Set-FinalLook
        $map = Get-ColourMap
        $diff = @($refMap.Keys | Where-Object { $refMap[$_] -ne $map[$_] })
        foreach ($d in @($diff | Select-Object -First 6)) { Write-Host "       $d ref $($refMap[$d]) storm $($map[$d])" -ForegroundColor DarkYellow }
        T "$case storm: every control has the colours of the final look ($($diff.Count) of $($refMap.Count) differ)" ($diff.Count -eq 0)
        $bmp = Get-FormBitmap; $r = [StormDiff]::Compare($refBmp, $bmp, 2); $bmp.Dispose()
        T "$case storm: the picture of the window equals the one reached directly (max diff $($r[0]), $($r[1]) pixels over 2)" ($r[1] -eq 0)
        T "$case storm: no cover left over the window, preview flag clear" (-not [ThemeFade]::Running -and -not $script:ThemeLiveLight -and -not $script:ThemePreview)
    }
    $refBmp.Dispose()

    Write-Host 'the picker dragged round the hue strip: the app does not flash through the hues' -ForegroundColor Cyan
    Use-ThemePalette $lime -Save; Pump 100
    Show-Page 'Settings'; Pump 50; Set-SettingsMore $true; Pump 50
    $ed = $u.SEditor; $ed.Tag.Area = 'bg'; Sync-ThemeEditor $ed
    $script:Seen = New-Object Collections.Generic.List[int]; $script:Clk = [Diagnostics.Stopwatch]::StartNew(); $script:Drag = 0; $script:After = $null
    $savedBg = [string]$script:Store.settings.bgColor; $bg0 = [Th]::Bg.ToArgb()
    $drive = New-Object Windows.Forms.Timer; $drive.Interval = 16
    $drive.Add_Tick({
        $d = @([Windows.Forms.Application]::OpenForms | Where-Object { $_ -is [ColorPick] })[0]; if (-not $d) { return }
        $ms = $script:Clk.ElapsedMilliseconds
        if ($ms -lt 1000) { return }                    # opening sweep
        if ($ms -lt 2600) { $script:Drag++; $d.Value = [Drawing.Color]::FromArgb(40 + ($script:Drag * 3) % 200, 30 + ($script:Drag * 7) % 200, 60 + ($script:Drag * 11) % 190); [void]$script:Seen.Add([Th]::Bg.ToArgb()); return }
        if ($ms -lt 3300) { return }                    # still: the app may follow now
        $script:After = [Th]::Bg.ToArgb(); $d.DialogResult = 'Cancel'; $this.Stop()
    })
    $drive.Start(); Select-ThemeEditorColour $ed 0; $drive.Dispose()
    $distinct = @($script:Seen | Select-Object -Unique).Count
    T "drag: $($script:Drag) colour steps in 1.6 s, the app background changed at most once while the colour moved ($distinct distinct)" ($script:Drag -gt 40 -and $distinct -le 2)
    T 'drag: once the colour stopped the app followed it' ($null -ne $script:After -and $script:After -ne $bg0)
    T 'drag, Cancel: the old look is back, flag clear, nothing saved, no cover' ([Th]::Bg.ToArgb() -eq $bg0 -and -not $script:ThemeLiveLight -and [string]$script:Store.settings.bgColor -eq $savedBg -and -not [ThemeFade]::Running)

    Write-Host 'the window after the storm is still at rest' -ForegroundColor Cyan
    Pump 500; [Windows.Forms.Application]::AddMessageFilter($cnt); $cnt.Reset(); $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt 4000) { Pump 50 }
    [Windows.Forms.Application]::RemoveMessageFilter($cnt)
    $pr = $cnt.Paint / $sw.Elapsed.TotalSeconds
    T "after the storm: at most 1 repaint a second ($([Math]::Round($pr, 2))/s: $($cnt.Top())), no frame timer ($([FrameClock]::Current.Running))" ($pr -le 1.0 -and [FrameClock]::Current.Running -eq 0)
} catch {
    $script:Fail++; Write-Host "  FAIL exception: $($_.Exception.Message) $($_.InvocationInfo.PositionMessage) $($_.ScriptStackTrace)" -ForegroundColor Red
} finally {
    try { Flush-StoreSave } catch { }
    try { [void](Close-AllOverlayWindows) } catch { }
    try { $script:Quitting = $true; if ($script:UI.Tray) { $script:UI.Tray.Visible = $false; $script:UI.Tray.Dispose() }; if ($script:Form -and -not $script:Form.IsDisposed) { $script:Form.Close() } } catch { }
    Remove-Item $data -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host "theme storm tests: $($script:Pass) passed, $($script:Fail) failed"
exit $(if ($script:Fail) { 1 } else { 0 })
