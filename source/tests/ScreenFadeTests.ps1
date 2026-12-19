# The fade over a resolution change: when it is shown, and the order black -> mode change -> fade back. Fake display; the
# cover runs for real but off screen and cloaked (TestShade), so nothing is ever seen. It cannot prove what a monitor shows.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File tests\ScreenFadeTests.ps1   (exit code 0 = all passed)
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'
$script:Root = Split-Path $PSScriptRoot -Parent
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('tryhard-fade-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force (Join-Path $tmp 'data') | Out-Null
$env:TRYHARD_DATA = Join-Path $tmp 'data'
$env:APPDATA = Join-Path $tmp 'roaming'; $env:LOCALAPPDATA = Join-Path $tmp 'local'
$env:TRYHARD_REAL_DISPLAY = ''
foreach ($f in 'Paths', 'Logger', 'Profile', 'Overlays', 'Decor', 'NowPlaying', 'Macros', 'Storage', 'NetChoice', 'IniFile', 'FortniteRestore', 'ScreenMode') { $p = Join-Path $script:Root "src\core\$f.ps1"; if (-not (Test-Path -LiteralPath $p)) { $p = Join-Path $script:Root "src\v2\core\$f.ps1" }; . $p }
. (Join-Path $script:Root 'src\native\Loader.ps1')
$script:Pass = 0; $script:Fail = 0
function T([string]$Name, $Cond) { if ($Cond) { $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor Green } else { $script:Fail++; Write-Host "  FAIL $Name" -ForegroundColor Red } }
if (Get-Process 'FortniteClient-Win64-Shipping' -ErrorAction SilentlyContinue) { Write-Host 'screen fade tests: skipped (Fortnite is running: no window is opened), 0 ok, 0 failed'; exit 0 }
Import-Native

$script:FD = @{ Cur = @(1920, 1080, 144); Log = (New-Object Collections.Generic.List[string]) }
$script:DisplayIO = @{
    Current = { param($Dev) $script:FD.Cur }
    Native  = { param($Dev) @(1920, 1080, 144) }
}
$script:Store = New-DefaultStore
$script:Blocked = $false
function Test-SafetyBlocked([string]$Item) { return ($script:Blocked -and $Item -eq 'otherOverlays') }
function Why([int]$W = 0, [int]$H = 0) { return (Get-ScreenFadeDecision '' $W $H).Reason }

# ---- defaults, and an older data file that has neither key ----
$s = Merge-Settings $null
T 'new user: the fade is on, normal speed' ($s.screenFade -eq $true -and $s.screenFadeSpeed -eq 'normal')
$s = Merge-Settings ([pscustomobject]@{ accent = 'Lime'; lowFx = $true })
T 'older data file: the fade is on, normal speed' ($s.screenFade -eq $true -and $s.screenFadeSpeed -eq 'normal')

# ---- decision ----
[ScreenFade]::Enabled = $false
T 'not the real app: no fade' ((Why 1440 1080) -eq 'app')
[ScreenFade]::Enabled = $true; [ScreenFade]::OffScreen = $true
T 'Activate to a stretched size: fade' ((Why 1440 1080) -eq 'fade')
T 'already at that size: nothing to hide' ((Why 1920 1080) -eq 'same')
T 'Back to normal while at the normal mode: nothing to hide' ((Why) -eq 'same')
$script:FD.Cur = @(1440, 1080, 144)
$d = Get-ScreenFadeDecision ''
T 'Back to normal from stretched: fade, to the saved size' ($d.Reason -eq 'fade' -and $d.W -eq 1920 -and $d.H -eq 1080)
$script:FD.Cur = @(1920, 1080, 144)
$script:Store.settings.lowFx = $true; [Th]::LowFx = $true
T 'Performance mode does not remove the fade' ((Why 1440 1080) -eq 'fade')
$script:Store.settings.screenFade = $false
T 'switched off in Settings: no fade' ((Why 1440 1080) -eq 'off')
$script:FadeTrySpeed = 'slow'
$d = Get-ScreenFadeDecision '' 1440 1080
T '"Test it" shows the speed being tried' ($d.Reason -eq 'fade' -and [Math]::Abs($d.Speed - 1.8) -lt 0.001)
$script:FadeTrySpeed = ''; $script:Store.settings.screenFade = $true
$script:Blocked = $true
T 'a protected game runs: no window over it' ((Why 1440 1080) -eq 'game')
$script:Blocked = $false

# ---- the cover is big enough for the next mode, and small enough to be drawn ----
$one = New-Object Drawing.Rectangle 0, 0, 1920, 1080
foreach ($m in @(@(1440, 1080), @(3840, 2160))) {
    $c = [ScreenFade]::CoverBounds($one, $m[0], $m[1])
    T "cover for $($m[0])x$($m[1]): holds both modes" ($c.Contains($one) -and $c.Contains((New-Object Drawing.Rectangle 0, 0, $m[0], $m[1])))
}
$c = [ScreenFade]::CoverBounds($one, 1920, 1080)
T 'one 1080p screen: the cover stays within what the compositor draws' ($c.Width -le 16384 -and $c.Height -le 16384)
$c = [ScreenFade]::CoverBounds((New-Object Drawing.Rectangle -7680, 0, 23040, 4320), 7680, 4320)
T 'very wide desktop: still capped' ($c.Width -le 16000 -and $c.Height -le 16000)

# ---- two monitors: the cover and the decision follow the monitor that changes ----
$all = [Drawing.Rectangle[]]@((New-Object Drawing.Rectangle 0, 0, 1920, 1080), (New-Object Drawing.Rectangle 1920, 0, 2560, 1440))
$desk = New-Object Drawing.Rectangle 0, 0, 4480, 1440
$c = [ScreenFade]::CoverRect($all, $desk, $all[1], 1440, 1080)
T 'screen 2 changes: the cover is that screen only, the main screen keeps showing' ($c.X -eq 1920 -and $c.Y -eq 0 -and $c.Width -eq 2560 -and $c.Height -eq 1440 -and -not $c.IntersectsWith($all[0]))
$c = [ScreenFade]::CoverRect($all, $desk, $all[1], 3840, 2160)
T 'screen 2 going to a bigger mode: the cover holds the new mode' ($c.Width -eq 3840 -and $c.Height -eq 2160 -and $c.X -eq 1920)
$c = [ScreenFade]::CoverRect($all, $desk, $all[0], 1440, 1080)
T 'main screen changes: that screen only' ($c.X -eq 0 -and $c.Width -eq 1920 -and $c.Height -eq 1080 -and -not $c.IntersectsWith($all[1]))
$c1 = [ScreenFade]::CoverRect([Drawing.Rectangle[]]@($one), $one, $one, 1440, 1080)
T 'one monitor: the old whole-desktop cover, unchanged' ($c1 -eq [ScreenFade]::CoverBounds($one, 1440, 1080))
$c = [ScreenFade]::CoverRect($all, $desk, [Drawing.Rectangle]::Empty, 1440, 1080)
T 'monitor not found: the whole-desktop cover (never a missing fade)' ($c -eq [ScreenFade]::CoverBounds($desk, 1440, 1080))
$io0 = $script:DisplayIO
$script:DisplayIO = @{
    Current = { param($Dev) if ($Dev -eq '\\.\DISPLAY2') { @(1440, 1080, 165) } else { @(1920, 1080, 144) } }
    Native  = { param($Dev) if ($Dev -eq '\\.\DISPLAY2') { @(2560, 1440, 165) } else { @(1920, 1080, 144) } }
}
T 'screen 2 already at that size: nothing to hide, even if the main screen is not' ((Get-ScreenFadeDecision '\\.\DISPLAY2' 1440 1080).Reason -eq 'same' -and (Get-ScreenFadeDecision '' 1440 1080).Reason -eq 'fade')
$d = Get-ScreenFadeDecision '\\.\DISPLAY2'
T 'screen 2 back to normal: fades to its own native size' ($d.Reason -eq 'fade' -and $d.W -eq 2560 -and $d.H -eq 1440)
$script:DisplayIO = $io0

# ---- the sequence ----
T 'the screen stays black at least a second after the change (monitor coming back)' ([ScreenFade]::SettleMs -ge 1000)
T 'the watchdog is longer than the slowest fade' ([ScreenFade]::WatchdogMs -gt (([ScreenFade]::FadeInMs + [ScreenFade]::SettleMs + [ScreenFade]::FadeOutMs) * 1.8 + 2000))
function Change([int]$W, [int]$H) {
    [void](Invoke-FadedModeChange {
            $script:FD.Log.Add(([ScreenFade]::Trace).Trim()); $script:FD.Cur = @($W, $H, 144); 0
        } '' $W $H)
}
[ScreenFade]::Trace = ''
$sw = [Diagnostics.Stopwatch]::StartNew()
Change 1440 1080
$changedAt = $sw.ElapsedMilliseconds
T 'the mode changes only once the screen is black' ($script:FD.Log[0] -eq 'black')
T 'the fade in is waited for' ($changedAt -ge [ScreenFade]::FadeInMs - 40)
T 'the cover is still up after the change' ([ScreenFade]::Active)
[ScreenFade]::Wait()
$total = $sw.ElapsedMilliseconds
$trace = ([ScreenFade]::Trace).Trim()
T 'then: black, fade back, gone' ($trace -match '^black (displaychange )*fadeout gone$')
T 'black held after the change, then the fade back' (($total - $changedAt) -ge ([ScreenFade]::SettleMs + [ScreenFade]::FadeOutMs - 60))
T 'no watchdog' ($trace -notmatch 'watchdog')

# a second change right after (preset switch while Active): the same cover, still black
[ScreenFade]::Trace = ''; $script:FD.Log.Clear()
Change 1280 960; Change 1920 1080
[ScreenFade]::Wait()
T 'two changes in a row: one cover' (([regex]::Matches([ScreenFade]::Trace, 'gone')).Count -eq 1 -and $script:FD.Log[1] -notmatch 'fadeout')

# a second change while the cover is already fading back: black again first
[ScreenFade]::Trace = ''; $script:FD.Log.Clear()
Change 1440 1080
$sw.Restart(); while ([ScreenFade]::Trace -notmatch 'fadeout' -and $sw.ElapsedMilliseconds -lt 5000) { Start-Sleep -Milliseconds 10 }
Change 1920 1080
T 'a change during the fade back waits for black again' ($script:FD.Log[1] -match 'fadeout black$')
[ScreenFade]::Wait()

# screen 2 then the main screen right after (Back to normal restores each monitor): still one cover, no gap
function Change2([string]$Dev, [int]$W, [int]$H) { [void](Invoke-FadedModeChange { $script:FD.Log.Add(([ScreenFade]::Trace).Trim()); $script:FD.Cur = @($W, $H, 144); 0 } $Dev $W $H) }
[ScreenFade]::Trace = ''; $script:FD.Log.Clear()
Change2 '\\.\DISPLAY2' 1440 1080; Change2 '' 1920 1080
[ScreenFade]::Wait()
T 'two monitors in a row: one cover, black before each change' (([regex]::Matches([ScreenFade]::Trace, 'gone')).Count -eq 1 -and $script:FD.Log[0] -eq 'black' -and $script:FD.Log[1] -notmatch 'fadeout')

# the change throws: the cover still leaves
[ScreenFade]::Trace = ''
try { Invoke-FadedModeChange { throw 'driver' } '' 1440 1080 } catch { }
[ScreenFade]::Wait()
T 'a failing change never leaves the cover on screen' ((-not [ScreenFade]::Active) -and [ScreenFade]::Trace -match 'gone' -and [ScreenFade]::Trace -notmatch 'watchdog')

Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "screen fade tests: $($script:Pass) ok, $($script:Fail) failed"
exit $(if ($script:Fail) { 1 } else { 0 })
