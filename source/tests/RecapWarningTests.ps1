# Session recap (src\core\Recap.ps1, src\app\RecapPage.ps1, src\ui\RecapCard.cs) and the warning at launch
# (src\app\RulesWarning.ps1). Times are passed in (no waiting for real minutes), games are process names in a list: no game
# or program is looked at, started or touched. Data, captures and settings are in a temporary folder. The card and the
# warning are shown once each for a few seconds, cloaked (TRYHARD_DATA: not visible on the screen).
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -STA -File tests\RecapWarningTests.ps1      (exit code 0 = all passed)
#   $env:RECAP_SHOTS = folder : keeps the pictures (card, warning, page) there.
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File $PSCommandPath; exit $LASTEXITCODE
}
$data = Join-Path ([IO.Path]::GetTempPath()) ('fastconfig-recap-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $data | Out-Null
$env:TRYHARD_DATA = $data
$script:Root = Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'Load-App.ps1')
foreach ($p in (Get-AppLoadList $script:Root 'core')) { . $p }
$script:App.IniPath = Join-Path $data 'no-fortnite\GameUserSettings.ini'
$script:App.FortniteProc = 'fastconfig-fake-process-never-running'
. (Join-Path $script:Root 'src\native\Loader.ps1')
Import-Native
[Th]::LoadFonts((Join-Path $script:Root 'assets\fonts'))
Import-Store
foreach ($p in (Get-AppLoadList $script:Root 'app')) { . $p }
$script:Headless = $true
function Test-FortniteRunning { $false }
function Start-RestoreWatcher { $true }
function Set-StartWithWindows { }
Add-Type -AssemblyName System.Drawing

$script:Pass = 0; $script:Fail = 0
function T([string]$Name, $Cond) {
    if ($Cond) { $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor Green } else { $script:Fail++; Write-Host "  FAIL $Name" -ForegroundColor Red }
}
function Pump([double]$Seconds, [scriptblock]$Until = $null) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt $Seconds) {
        [Windows.Forms.Application]::DoEvents()
        if ($Until -and (& $Until)) { return $true }
        Start-Sleep -Milliseconds 10
    }
    return $false
}
# ticks every 2 s of game time from $script:Now; returns what ended
function Run([double]$Seconds, [string[]]$Names) {
    $done = @()
    for ($t = 0; $t -lt $Seconds; $t += 2) { $script:Now = $script:Now.AddSeconds(2); $done += @(Step-Recap @(Get-RecapRunning $Names) $script:Now) }
    return , $done
}
function Restart-App { Save-RecapData; $script:Recap.Data = $null }
function Reset-Recap { $script:Recap.Data = $null; $script:Recap.Pending = $null; Remove-Item (Get-RecapPath) -ErrorAction SilentlyContinue }

$fort = 'FortniteClient-Win64-Shipping'
try {
    Write-Host '-- settings'
    $s = $script:Store.settings
    $c = Get-RecapConfig
    T 'off by default, card 10 s, shortest session 3 min' (-not $c.on -and $c.cardSeconds -eq 10 -and $c.minMinutes -eq 3)
    $b = ConvertTo-RecapConfig ([pscustomobject]@{ on = 'yes'; cardSeconds = 7; minMinutes = -1 })
    T 'odd values in a file take their default' (-not $b.on -and $b.cardSeconds -eq 10 -and $b.minMinutes -eq 3)
    $k = ConvertTo-RecapConfig ([pscustomobject]@{ on = $true; cardSeconds = 0; minMinutes = 20 })
    T 'good values are kept (0 = until clicked)' ($k.on -and $k.cardSeconds -eq 0 -and $k.minMinutes -eq 20)
    T 'the warning setting: false by default, only a real boolean is kept' ((New-DefaultSettings).rulesWarningHide -eq $false -and (Merge-Settings ([pscustomobject]@{ rulesWarningHide = 'no' })).rulesWarningHide -eq $false -and (Merge-Settings ([pscustomobject]@{ rulesWarningHide = $true })).rulesWarningHide -eq $true)
    T 'the recap settings survive Merge-Settings' ((Merge-Settings ([pscustomobject]@{ recap = [pscustomobject]@{ on = $true } })).recap.on -eq $true)
    $bk = Get-BackupSettings
    T 'neither travels in a backup (this PC only)' (-not $bk.PSObject.Properties['recap'] -and -not $bk.PSObject.Properties['rulesWarningHide'])

    Write-Host '-- registry'
    $m = Get-Module recap
    T 'module: page Recap, master switch, not on by itself' ($m -and $m.Page -eq 'Recap' -and $m.Master -and -not $m.On -and -not (Test-ModuleRunsRaw 'recap'))
    T 'not a module Back to normal switches off' ($script:ScreenModuleIds -notcontains 'recap')

    Write-Host '-- known games'
    $names = @(Get-RecapGameIndex | ForEach-Object { $_.Name })
    T "the games the app knows are all watched ($($names.Count))" ($names -contains 'Fortnite' -and $names -contains 'VALORANT' -and $names -contains 'Counter-Strike 2' -and $names.Count -ge 15)
    T 'a Java program is not a game unless added' (-not @(Get-RecapRunning @('javaw')).Count)
    T 'two process names of one game = one game' (@(Get-RecapRunning @('r5apex', 'r5apex_dx12')).Count -eq 1)
    T 'nothing for unknown processes' (-not @(Get-RecapRunning @('explorer', 'powershell', 'Discord')).Count)

    Write-Host '-- time'
    Reset-Recap
    $script:Now = [datetime]'2026-03-10 14:00:00'
    $null = Run 600 @($fort)
    $mid = Run 4 @()
    T 'gone for 2 s: not over yet (launcher relaunch)' (-not $mid.Count)
    $done = Run 6 @()
    T "10 minutes played: one session of $($done[0].Sec) s" ($done.Count -eq 1 -and $done[0].Name -eq 'Fortnite' -and $done[0].Sec -ge 596 -and $done[0].Sec -le 600)
    T 'today holds the same time' ([Math]::Abs((Get-RecapToday $done[0].Id $script:Now) - $done[0].Sec) -le 1)
    T 'history holds it' (@((Get-RecapData).Sessions).Count -eq 1)
    $null = Run 100 @($fort); $short = Run 10 @()
    T 'shorter than 3 minutes: no card, not listed' (-not $short.Count -and @((Get-RecapData).Sessions).Count -eq 1)
    T 'but it counts in today' ((Get-RecapToday 'fortnite' $script:Now) -ge 690)
    $null = Run 200 @($fort); $script:Now = $script:Now.AddHours(2); $null = Run 100 @($fort); $slept = Run 10 @()
    T "two hours asleep in the middle are not counted ($($slept[0].Sec) s)" ($slept.Count -eq 1 -and $slept[0].Sec -ge 290 -and $slept[0].Sec -le 300)

    Write-Host '-- restart during a session'
    Reset-Recap
    $script:Now = [datetime]'2026-03-10 18:00:00'
    $null = Run 300 @($fort)
    Restart-App
    $script:Now = $script:Now.AddSeconds(120)
    $null = Run 300 @($fort); $r = Run 10 @()
    T "back within 5 minutes: one session, the closed time not added ($($r[0].Sec) s)" ($r.Count -eq 1 -and $r[0].Sec -ge 590 -and $r[0].Sec -le 600)
    Reset-Recap
    $null = Run 300 @($fort)
    Restart-App
    $script:Now = $script:Now.AddHours(3)
    $null = Run 200 @($fort)
    $old = @((Get-RecapData).Sessions)
    T 'back hours later, game running: the old session ends with the time seen' ($old.Count -eq 1 -and $old[0].Sec -ge 296 -and $old[0].Sec -le 300)
    $r = Run 10 @()
    T "and the new one starts from zero ($($r[0].Sec) s)" ($r.Count -eq 1 -and $r[0].Sec -le 200)
    Reset-Recap
    $null = Run 300 @($fort)
    Restart-App
    $script:Now = $script:Now.AddSeconds(30)
    $r = Run 20 @()
    T 'game closed while FastConfig was closed: in the history, no card' (-not $r.Count -and @((Get-RecapData).Sessions).Count -eq 1)
    [IO.File]::WriteAllText((Get-RecapPath), '{ not json'); $script:Recap.Data = $null
    T 'a damaged file: starts empty, no error' (@((Get-RecapData).Sessions).Count -eq 0)

    Write-Host '-- FPS and captures'
    Reset-Recap
    function Test-FpsHelperOn { $true }
    $script:FakeFps = [pscustomobject]@{ State = 'ok'; Fps = 200.0; Low1 = 150.0; Name = "$fort.exe" }
    function Get-FpsReading { $script:FakeFps }
    $null = Run 300 @($fort); $r = Run 10 @()
    T "average FPS from real readings ($($r[0].Fps))" ($r[0].Fps -eq 200)
    $script:Store.settings.recap.minMinutes = 1
    $null = Run 62 @($fort); $script:FakeFps.State = 'waiting'; $null = Run 60 @($fort); $r = Run 10 @()
    T 'enough samples: kept' ($r[0].Fps -eq 200)
    $script:FakeFps.State = 'ok'; $null = Run 30 @($fort); $script:FakeFps.State = 'waiting'; $null = Run 60 @($fort); $r = Run 10 @()
    T 'too few samples: no FPS at all' ($r[0].Fps -eq 0)
    $script:FakeFps.State = 'ok'; $script:FakeFps.Name = 'chrome.exe'; $null = Run 120 @($fort); $r = Run 10 @()
    T 'FPS of another program is not taken' ($r[0].Fps -eq 0)
    function Test-FpsHelperOn { $false }
    $script:Store.settings.recap.minMinutes = 3

    Reset-Recap
    $script:Now = [datetime]'2026-03-10 20:00:00'
    foreach ($id in 'clips', 'screenrec', 'screenshot') { New-Item -ItemType Directory -Force (Get-CaptureFolder $id) | Out-Null }
    T 'the capture folders are inside the test folder' ((Get-CaptureFolder 'clips').StartsWith($data) -and (Get-CaptureFolder 'screenshot').StartsWith($data))
    foreach ($n in 'Clip 2026-03-10 20-01-00.mp4', 'Clip 2026-03-10 20-02-00 (2).mp4', 'Clip 2026-03-10 19-00-00.mp4', 'holiday.mp4') { Set-Content (Join-Path (Get-CaptureFolder 'clips') $n) 'x' }
    Set-Content (Join-Path (Get-CaptureFolder 'screenshot') 'Screenshot 2026-03-10 20-03-00.png') 'x'
    $null = Run 600 @($fort); $r = Run 10 @()
    T "clips and screenshots of this session only ($($r[0].Clips) / $($r[0].Shots) / $($r[0].Videos))" ($r[0].Clips -eq 2 -and $r[0].Shots -eq 1 -and $r[0].Videos -eq 0)

    Write-Host '-- the tick and the card'
    Reset-Recap
    Invoke-RecapTick @($fort) $script:Now
    T 'module off: nothing is watched or written' (-not (Test-Path (Get-RecapPath)) -and $null -eq $script:Recap.Data)
    $res = Set-ModuleActive 'recap' $true
    T 'the module switch turns it on' ($res.Ok -and (Get-RecapConfig).on -and (Test-ModuleRunsRaw 'recap') -and (Test-Feature 'recap'))
    T 'on: FastConfig stays in the tray for it' (@(Get-BackgroundWork) -contains 'session recap')
    function Tick([double]$Seconds, [string[]]$Names) { for ($t = 0; $t -lt $Seconds; $t += 2) { $script:Now = $script:Now.AddSeconds(2); Invoke-RecapTick $Names $script:Now } }
    $script:RecapShownInfo = $null
    Tick 300 @($fort, 'cs2'); Tick 12 @('cs2')
    T 'another game still running: no card over it' ($null -eq $script:RecapShownInfo -and $script:Recap.Pending)
    Tick 12 @()
    $i = $script:RecapShownInfo
    T "then the card (the longest of the two): $($i.Game), $($i.Seconds) s" ($i -and $i.Seconds -ge 296 -and $i.TileLabels[0] -eq 'today')
    T 'no FPS, no captures: only the tile that is real' ($i.TileValues.Count -eq 1)
    $full = New-RecapInfo ([pscustomobject]@{ Name = 'Fortnite'; Sec = 8040; Fps = 212; Clips = 4; Shots = 1; Videos = 2 }) 11820
    T "at most four tiles ($($full.TileLabels -join ', '))" ($full.TileValues.Count -eq 4 -and $full.TileLabels[1] -eq 'average FPS' -and $full.TileLabels[3] -eq 'screenshot')
    T 'durations' ((Format-RecapDuration 45) -eq '45 s' -and (Format-RecapDuration 754) -eq '12 min' -and (Format-RecapDuration 8040) -eq '2 h 14 min')
    $script:RecapShownInfo = $null
    Show-RecapPreview
    T "'Show the card' shows the last real session" ($script:RecapShownInfo.Kicker -eq 'Your last session')

    Write-Host '-- the card window'
    $ok = $true
    foreach ($ms in 0, 100, 400, 900, 2500) { $bm = [RecapArt]::Render($full, $ms, [single]0.5); if (-not $bm -or $bm.Width -ne [RecapArt]::SizeOf($full).Width) { $ok = $false }; $bm.Dispose() }
    T 'every moment of the animation draws' $ok
    Add-Type -Namespace RecapTest -Name W -MemberDefinition '[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow(); [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int i);'
    $fg = [RecapTest.W]::GetForegroundWindow()
    $w = New-Object RecapCard
    $w.ShowCard($full, 3, [Windows.Forms.Screen]::PrimaryScreen.WorkingArea)
    [void](Pump 1.0)
    $ex = [RecapTest.W]::GetWindowLong($w.Handle, -20)
    T 'shown: topmost, never activates, no taskbar entry' ($w.Visible -and ($ex -band 0x08000000) -and ($ex -band 0x8) -and ($ex -band 0x80))
    T 'the window in front did not change' ([RecapTest.W]::GetForegroundWindow() -eq $fg)
    $gone = Pump 6 { -not $w.Visible }
    T 'goes away by itself after its time' $gone
    $w.ShowCard($full, 0, [Windows.Forms.Screen]::PrimaryScreen.WorkingArea)
    [void](Pump 2.5)
    T 'until clicked: stays' $w.Visible
    $w.Dismiss(); T 'and leaves when dismissed' (Pump 3 { -not $w.Visible })
    $w.Dispose()

    Write-Host '-- the page'
    Initialize-ProductSettings
    Initialize-GameProfiles
    Initialize-ShippedPresets '1440x1080'
    $script:Cur = if ($script:Store.working) { ConvertTo-Profile $script:Store.working } else { ConvertTo-Profile (@(Get-Presets)[0]) }
    Set-AppAccent $script:Store.settings.accent
    Initialize-DeferredSave
    Build-MainWindow
    Show-Page 'Recap'
    $u = $script:RecapUi
    T 'the page opens with the stored choices' ($u -and $u.Stay.SelectedIndex -eq 1 -and $u.Min.SelectedIndex -eq 1)
    T 'the history lists the sessions' (@($u.History.Controls | Where-Object { $_.Text -eq 'Counter-Strike 2' }).Count -eq 1 -and $u.Clear.Enabled)
    if ($env:RECAP_SHOTS) {
        New-Item -ItemType Directory -Force $env:RECAP_SHOTS | Out-Null
        $script:Form.Show(); [void](Pump 0.5)
        Save-FormShot $env:RECAP_SHOTS 'Recap'
    }
    Clear-RecapHistory; Sync-RecapPage
    T 'Clear history empties it' (@((Get-RecapData).Sessions).Count -eq 0 -and -not $script:RecapUi.Clear.Enabled)
    Tick 100 @($fort)
    [void](Set-ModuleActive 'recap' $false)
    T 'switched off mid-game: nothing is kept of it' (-not (Get-RecapConfig).on -and (Get-RecapData).Live.Count -eq 0 -and @((Get-RecapData).Sessions).Count -eq 0)

    Write-Host '-- warning at launch'
    T 'countdown: 3, 3, 2, 1, 0' ((Get-RulesSecondsLeft 0) -eq 3 -and (Get-RulesSecondsLeft 999) -eq 3 -and (Get-RulesSecondsLeft 1001) -eq 2 -and (Get-RulesSecondsLeft 2999) -eq 1 -and (Get-RulesSecondsLeft 3000) -eq 0)
    $script:Store.settings.rulesWarningHide = $false
    T 'never in tests or -Shots' (-not (Test-RulesWarningWanted))
    $script:Headless = $false
    T 'wanted in the real app' (Test-RulesWarningWanted)
    $script:Store.settings.rulesWarningHide = $true
    T "not after 'Do not show again'" (-not (Test-RulesWarningWanted))
    $script:Store.settings.rulesWarningHide = $false
    $script:Form.Hide()
    Request-RulesWarning
    T 'window hidden (tray start): waits' ($null -eq $script:Rules.Timer -and -not $script:Rules.Shown)
    $script:Headless = $true

    # the real dialog, off the screen: what closes it and when
    function Open-Warning {
        $d = New-RulesWarningDialog
        $d.Form.StartPosition = 'Manual'; $d.Form.Location = New-Object Drawing.Point(-32000, -32000)
        $d.Form.Show(); [void](Pump 0.3)
        return $d
    }
    $d = Open-Warning
    T "at first: '$($d.Button.Text)', button off" ($d.Button.Text -eq 'Close (3)' -and -not $d.Button.Enabled -and -not $d.Never.Checked)
    $d.Never.Checked = $true
    $d.Form.Close(); [void](Pump 0.2)
    T 'closing before 3 s is refused (Alt+F4, Escape)' ($d.Form.Visible)
    $script:Quitting = $true; $allow = Test-RulesCloseAllowed ([Windows.Forms.CloseReason]::UserClosing); $script:Quitting = $false
    T 'quitting FastConfig or Windows is never held up' ($allow -and (Test-RulesCloseAllowed ([Windows.Forms.CloseReason]::WindowsShutDown)))
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $ready = Pump 6 { $d.Button.Enabled }
    T "the button works after 3 s ($([Math]::Round($sw.Elapsed.TotalSeconds + 0.3, 1)) s): '$($d.Button.Text)'" ($ready -and $d.Button.Text -eq 'Close' -and $sw.Elapsed.TotalSeconds -gt 2.2)
    $d.Form.Close(); [void](Pump 0.2)
    T 'closed, and ticked: saved' (-not $d.Form.Visible -and $script:Store.settings.rulesWarningHide -eq $true)
    $d.Clock.Dispose(); $d.Form.Dispose()
    $script:Store.settings.rulesWarningHide = $false
    $d = Open-Warning
    [void](Pump 6 { $d.Button.Enabled })
    $d.Form.Close(); [void](Pump 0.2)
    T 'closed without ticking: comes back next launch' ($script:Store.settings.rulesWarningHide -eq $false)
    $d.Clock.Dispose(); $d.Form.Dispose(); $script:Rules.Dlg = $null

    # the whole way: window shown (off the screen) -> the warning by itself -> closed -> not twice in one run
    $script:Headless = $false
    $script:Form.Opacity = 0; $script:Form.Show()
    $script:Seen = @{ Early = $false; Open = $false; Opaque = [Diagnostics.Stopwatch]::StartNew() }
    Request-RulesWarning
    T 'see-through window (opening animation): the warning waits' ((Pump 1.0) -eq $false -and -not $script:Rules.Shown -and $script:Rules.Timer)
    $drive = New-Object Windows.Forms.Timer; $drive.Interval = 200
    $drive.Add_Tick({
            $d = $script:Rules.Dlg; if (-not $d) { return }
            $script:Seen.Open = $true
            if (-not $d.Button.Enabled) { $script:Seen.Early = $true; } else { $d.Form.DialogResult = 'OK'; $d.Form.Close() }
        })
    $drive.Start()
    $script:Form.Opacity = 1
    $done = Pump 10 { $script:Seen.Open -and -not $script:Rules.Dlg }
    $drive.Stop(); $drive.Dispose()
    T 'the window shown: the warning opens by itself and closes after its countdown' ($done -and $script:Seen.Early)
    Request-RulesWarning
    T 'only once per run' ($script:Rules.Shown -and $null -eq $script:Rules.Timer)
    $script:Form.Hide(); $script:Headless = $true

    if ($env:RECAP_SHOTS) { Save-RecapShots $env:RECAP_SHOTS; Save-RulesShots $env:RECAP_SHOTS }
} catch {
    $script:Fail++; Write-Host "  FAIL exception: $($_.Exception.Message) @ $($_.InvocationInfo.PositionMessage)" -ForegroundColor Red
} finally {
    if ($script:Form -and -not $script:Form.IsDisposed) { $script:Quitting = $true; try { $script:Form.Dispose() } catch { } }
    Remove-Item $data -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host "recap and warning tests: $($script:Pass) passed, $($script:Fail) failed"
exit $(if ($script:Fail) { 1 } else { 0 })
