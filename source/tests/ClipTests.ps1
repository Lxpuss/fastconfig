# Clips, Screen recording and Screenshot (src\core\Captures.ps1, src\app\CapturePages.ps1, src\native\Capture.cs):
#   - settings, registry, shortcuts, pages;
#   - real captures through the same functions the shortcuts call, of ONE window this test creates itself (behind every
#     other window, never activated), each file decoded again (tests\ClipReader.cs): size, length, frame rate, colours, sound.
# The desktop is never captured: TRYHARD_DATA locks the engine to this process's windows and sound (checked below), and no
# microphone is opened. Files go to a temporary folder that is deleted. No key or mouse input is sent to anything.
# A very quiet 440 Hz tone plays while the sound is checked.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -STA -File tests\ClipTests.ps1      (exit code 0 = all passed)
#   $env:CLIP_SHOTS = folder : also saves pictures of the three pages there (to look at them).
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File $PSCommandPath; exit $LASTEXITCODE
}
$data = Join-Path ([IO.Path]::GetTempPath()) ('fastconfig-clips-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $data | Out-Null
$env:TRYHARD_DATA = $data
$script:Root = Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'Load-App.ps1')
foreach ($p in (Get-AppLoadList $script:Root 'core')) { . $p }
$script:App.IniPath = Join-Path $data 'no-fortnite\GameUserSettings.ini'
$script:App.FortniteProc = 'fastconfig-fake-process-never-running'
$script:App.BinDir = Join-Path ([IO.Path]::GetTempPath()) 'fastconfig-clips-bin'   # compiled code kept between runs: the data folder can be deleted whole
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
Add-Type -LiteralPath (Join-Path $PSScriptRoot 'ClipReader.cs') -ReferencedAssemblies ([CaptureEngine].Assembly.Location), 'System.Windows.Forms', 'System.Drawing'

$script:Pass = 0; $script:Fail = 0
function T([string]$Name, $Cond) {
    if ($Cond) { $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor Green } else { $script:Fail++; Write-Host "  FAIL $Name" -ForegroundColor Red }
}

# ---------- the only thing ever captured ----------
$script:Win = $null; $script:Block = $null; $script:Step = 0
function New-TestWindow {
    $f = New-Object ClipQuietForm
    $f.FormBorderStyle = 'None'; $f.StartPosition = 'Manual'; $f.ShowInTaskbar = $false
    $f.Location = New-Object Drawing.Point(40, 40); $f.ClientSize = New-Object Drawing.Size(640, 360)
    $f.BackColor = [Drawing.Color]::FromArgb(200, 40, 40)
    $b = New-Object Windows.Forms.Panel; $b.SetBounds(0, 140, 80, 80); $b.BackColor = [Drawing.Color]::Lime; $f.Controls.Add($b)
    $f.Show(); $script:Win = $f; $script:Block = $b
    [Windows.Forms.Application]::DoEvents()
}
# messages pumped, the block moved (so the window sends frames) until $Until or the time is up
function Pump([double]$Seconds, [scriptblock]$Until = $null) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt $Seconds) {
        if ($script:Win -and -not $script:Win.IsDisposed) { $script:Step++; $script:Block.Left = ($script:Step * 7) % 560 }
        [Windows.Forms.Application]::DoEvents()
        if ($Until -and (& $Until)) { return $true }
        Start-Sleep -Milliseconds 6
    }
    return $false
}
function New-ToneFile([string]$Path) {
    $rate = 48000; $ms = New-Object IO.MemoryStream; $w = New-Object IO.BinaryWriter($ms)
    $w.Write([Text.Encoding]::ASCII.GetBytes('RIFF')); $w.Write([int](36 + $rate * 2)); $w.Write([Text.Encoding]::ASCII.GetBytes('WAVEfmt '))
    $w.Write([int]16); $w.Write([int16]1); $w.Write([int16]1); $w.Write([int]$rate); $w.Write([int]($rate * 2)); $w.Write([int16]2); $w.Write([int16]16)
    $w.Write([Text.Encoding]::ASCII.GetBytes('data')); $w.Write([int]($rate * 2))
    for ($k = 0; $k -lt $rate; $k++) { $w.Write([int16](600 * [Math]::Sin(2 * [Math]::PI * 440 * $k / $rate))) }
    [IO.File]::WriteAllBytes($Path, $ms.ToArray())
}
function Get-MediaFiles([string]$Id) { @(Get-ChildItem -LiteralPath (Get-CaptureFolder $Id) -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime) }
# waits for the result of a module's next file; returns @{Ok; Path; Message; Seconds; Bytes} or $null
function Wait-Result([string]$Id, [double]$Seconds = 15) {
    [void](Pump $Seconds { [bool]$script:Cap.Last[$Id] })
    return $script:Cap.Last[$Id]
}
function Read-Clip([string]$Path) { return [ClipReader]::ReadFile($Path) }
function Get-Fps($I) { if ($I.Seconds -le 0) { return 0 }; return [Math]::Round(($I.VideoFrames - 1) / $I.Seconds, 2) }
function Format-Clip($I, $R) { return ('{0}x{1}, {2:0.00} s, {3} frames = {4} fps, {5} KB, sound {6} rms {7:0} {8:0} Hz' -f $I.Width, $I.Height, ($I.VideoFrames / [Math]::Max(1, (Get-Fps $I))), $I.VideoFrames, (Get-Fps $I), [int]($R.Bytes / 1KB), $I.HasSound, $I.Rms, $I.Hertz) }

$tone = $null
try {
    Initialize-ProductSettings
    Initialize-GameProfiles
    Initialize-ShippedPresets '1440x1080'
    $script:Cur = if ($script:Store.working) { ConvertTo-Profile $script:Store.working } else { ConvertTo-Profile (@(Get-Presets)[0]) }
    $script:StartShot = $null
    Set-AppAccent $script:Store.settings.accent
    Initialize-DeferredSave
    $script:Store.settings.launchAfter = $false

    Write-Host 'Capture modules: settings, registry, shortcuts' -ForegroundColor Cyan
    $c = Get-CaptureConfig 'clips'; $r = Get-CaptureConfig 'screenrec'; $s = Get-CaptureConfig 'screenshot'
    T 'all three are off by default' (-not $c.on -and -not $r.on -and -not $s.on)
    T 'clips defaults: the game window, 30 s, 1080p, medium, 60 fps, game sound only, no microphone' ($c.source -eq 'game' -and $c.seconds -eq 30 -and $c.res -eq '1080' -and $c.quality -eq 'medium' -and $c.fps -eq 60 -and $c.sound -and $c.soundFrom -eq 'game' -and -not $c.mic)
    T 'recording defaults: the whole screen, all the PC sound, mouse shown; screenshot: no mouse' ($r.source -eq 'screen' -and $r.soundFrom -eq 'all' -and $r.cursor -and -not $s.cursor)
    $bad = ConvertTo-CaptureConfig 'clips' ([pscustomobject]@{ on = 'yes'; source = 'desktop'; seconds = 9999; res = '8k'; quality = 'ultra'; fps = 240; mic = 1; folder = '\\server\share' })
    T 'odd stored values fall back to the defaults (never on, never a network folder)' (-not $bad.on -and $bad.source -eq 'game' -and $bad.seconds -eq 30 -and $bad.res -eq '1080' -and $bad.fps -eq 60 -and -not $bad.mic -and $bad.folder -eq '')
    T 'a local folder is kept' ((ConvertTo-CaptureConfig 'screenshot' ([pscustomobject]@{ folder = 'D:\Videos\Mine' })).folder -eq 'D:\Videos\Mine')
    T 'default folders: FastConfig\Clips, FastConfig\Recordings, FastConfig (under the test data folder here)' (
        (Get-CaptureFolder 'clips') -eq (Join-Path $data 'media\FastConfig\Clips') -and (Get-CaptureFolder 'screenrec') -eq (Join-Path $data 'media\FastConfig\Recordings') -and (Get-CaptureFolder 'screenshot') -eq (Join-Path $data 'media\FastConfig'))
    $p1 = New-CapturePath 'clips'; $p2 = New-CapturePath 'clips'
    T 'two files in the same second get two names' ($p1 -ne $p2 -and $p1 -like '*.mp4' -and (New-CapturePath 'screenshot') -like '*.png')
    $w = 0; $h = 0
    [CaptureEngine]::OutputSize(2560, 1440, 1080, [ref]$w, [ref]$h); $a = "$w x $h"
    [CaptureEngine]::OutputSize(1444, 1080, 0, [ref]$w, [ref]$h); $b = "$w x $h"
    [CaptureEngine]::OutputSize(5120, 1441, 0, [ref]$w, [ref]$h)
    T "output size: scaled down, even, 4096 wide at most ($a, $b, $w x $h)" ($a -eq '1920 x 1080' -and $b -eq '1444 x 1080' -and $w -eq 4096 -and $h % 2 -eq 0)
    T 'memory estimate grows with the length kept' ((Get-ClipMemoryMB (ConvertTo-CaptureConfig 'clips' ([pscustomobject]@{ seconds = 300 }))) -gt 5 * (Get-ClipMemoryMB (ConvertTo-CaptureConfig 'clips' ([pscustomobject]@{ seconds = 30 }))))
    $head = [CaptureEngine]::SequenceHeader([byte[]](0, 0, 0, 1, 0x67, 1, 2, 0, 0, 0, 1, 0x68, 3, 0, 0, 1, 0x65, 9, 9))
    T 'SPS and PPS are taken out of a key frame' (($head -join ',') -eq '0,0,0,1,103,1,2,0,0,0,1,104,3')
    $mods = @('clips', 'screenrec', 'screenshot' | ForEach-Object { Get-Module $_ })
    T 'three separate modules, each with its own page, in the Capture group, off until switched on' (
        @($mods | Where-Object { $_ -and $_.Master -and $_.Group -eq 'Capture' -and -not $_.On }).Count -eq 3 -and @($mods | ForEach-Object { $_.Page } | Sort-Object -Unique).Count -eq 3)
    T 'each page has its builder' (@($mods | Where-Object { $script:AllPages.Contains($_.Page) -and (Test-Path ('function:' + $script:AllPages[$_.Page])) }).Count -eq 3)
    T 'no shortcut is taken before a module is switched on' (-not (Get-HotkeyBinding 'clipSave') -and -not (Get-HotkeyBinding 'recToggle') -and -not (Get-HotkeyBinding 'shot'))
    $defaults = @($script:CaptureDefaultKeys.Values | ForEach-Object { ConvertTo-BindingSpec $_ })
    T 'default shortcuts: valid, three different ones, no Alt + F key (NVIDIA), not the quick menu key' (
        $defaults.Count -eq 3 -and @($defaults | ForEach-Object { $_.Text } | Sort-Object -Unique).Count -eq 3 -and @($defaults | Where-Object { $_.Mods -band 1 }).Count -eq 0 -and @($defaults | ForEach-Object { $_.Text }) -notcontains 'F8')
    T 'Activate (the Home list) accepts the three modules, like the other modules with a switch' ((@(ConvertTo-ActivateModuleList @('clips', 'screenrec', 'screenshot')) -join ',') -eq 'clips,screenrec,screenshot')
    T 'capture settings never travel in a backup' (@('clips', 'screenRec', 'screenshot' | Where-Object { $script:BackupSettingsSkip -contains $_ }).Count -eq 3)
    T 'nothing runs while they are off (no timer, no engine)' (-not $script:Cap.Timer -and -not $script:Cap.Replay -and -not $script:Cap.Rec)

    Write-Host 'Stretched screen: what is decided' -ForegroundColor Cyan
    function Shape($W, $H, $PW, $PH, $Sc, $Fo) { [pscustomobject]@{ W = $W; H = $H; PanelW = $PW; PanelH = $PH; Scaling = $Sc; Fixed = $Fo } }
    function Same($A, $B) { return [Math]::Abs($A - $B) -lt 0.001 }
    T 'on by default in the three modules' ($c.stretch -and $r.stretch -and $s.stretch)
    T 'the screen''s own shape: unchanged (1920x1080, 1280x720, 1366x768 on a 16:9 screen)' ((Same (Resolve-CaptureStretch (Shape 1920 1080 1920 1080 1 0)) 1) -and (Same (Resolve-CaptureStretch (Shape 1280 720 1920 1080 3 1)) 1) -and (Same (Resolve-CaptureStretch (Shape 1366 768 1920 1080 3 0)) 1))
    T '1440x1080 stretched (Windows says so, either way): 4/3 wider' ((Same (Resolve-CaptureStretch (Shape 1440 1080 1920 1080 3 0)) (4 / 3)) -and (Same (Resolve-CaptureStretch (Shape 1440 1080 1920 1080 1 1)) (4 / 3)))
    T 'black bars (centred, ratio kept, or the driver''s centred mode): unchanged' ((Same (Resolve-CaptureStretch (Shape 1440 1080 1920 1080 4 0)) 1) -and (Same (Resolve-CaptureStretch (Shape 1440 1080 1920 1080 2 0)) 1) -and (Same (Resolve-CaptureStretch (Shape 1440 1080 1920 1080 0 2)) 1))
    T 'Windows says nothing: wide, unless the preset asks for black bars' ((Same (Resolve-CaptureStretch (Shape 1280 1024 2560 1440 1 0)) (16.0 / 9 / 1.25)) -and (Same (Resolve-CaptureStretch (Shape 1440 1080 1920 1080 1 0) $true) 1))
    T 'Windows says nothing on an ultrawide screen, or no answer: unchanged' ((Same (Resolve-CaptureStretch (Shape 2560 1440 3440 1440 1 0)) 1) -and (Same (Resolve-CaptureStretch $null) 1) -and (Same (Resolve-CaptureStretch (Shape 1440 1080 0 0 3 1)) 1))
    T 'shown width: even, untouched at 1' ([CaptureEngine]::ShownWidth(1440, 4 / 3) -eq 1920 -and [CaptureEngine]::ShownWidth(640, 4 / 3) -eq 854 -and [CaptureEngine]::ShownWidth(1443, 1) -eq 1443)
    $real = & $script:CapIO.Shape ([pscustomobject]@{ Window = [IntPtr]::Zero; Monitor = [Cap]::MonitorFromWindow([IntPtr]::Zero, 1) })
    T "Windows answers for the real screen, read only (desktop $($real.W)x$($real.H), panel $($real.PanelW)x$($real.PanelH), scaling $($real.Scaling), fixed $($real.Fixed))" ($real -and $real.W -gt 0 -and $real.PanelW -gt 0)
    # from here on the screen is simulated: native unless a test says otherwise (the display mode is never changed)
    $script:Sim = Shape 1920 1080 1920 1080 1 0
    $script:CapIO.Shape = { $script:Sim }

    Write-Host 'Test lock: the engine refuses the screen, the PC sound and the microphone in tests' -ForegroundColor Cyan
    $mon = [Cap]::MonitorFromWindow([IntPtr]::Zero, 1)
    $deny = Join-Path $data 'never.png'
    [ScreenGrab]::SaveAsync([IntPtr]::Zero, $mon, $deny, $false)
    $ev = $null; $n = 0; while (-not $ev -and $n -lt 300) { Start-Sleep -Milliseconds 20; $ev = [ScreenGrab]::NextEvent(); $n++ }
    T "a screen capture is refused ($($ev.Message))" ($ev.Kind -eq 'error' -and $ev.Message -like 'Test lock*' -and -not (Test-Path -LiteralPath $deny))
    $refused = 0
    foreach ($kind in 'pc', 'mic') { try { $x = New-Object SoundSource($kind, 0, $null, 0); $x.Dispose() } catch { if ("$($_.Exception.Message)" -match 'Test lock') { $refused++ } } }
    T 'the PC sound and the microphone are refused' ($refused -eq 2)

    # ---------- the app's pieces pointed at the test window ----------
    Build-MainWindow
    $u = $script:UI
    Refresh-PresetList
    $script:FnWas = $false
    Sync-UiFromProfile
    $script:Form.Show(); [Windows.Forms.Application]::DoEvents()   # off-screen, never activated (HeadlessForm)
    New-TestWindow
    $script:Cues = 0
    $script:CapIO.Live = { $true }
    $script:CapIO.Cue = { $script:Cues++ }
    $script:CapIO.GameWindow = { if ($script:Win -and -not $script:Win.IsDisposed) { [pscustomobject]@{ Window = $script:Win.Handle; Monitor = [IntPtr]::Zero; ProcessId = $PID; Name = 'Test game' } } else { $null } }
    $script:CapIO.Screen = { [pscustomobject]@{ Window = $script:Win.Handle; Monitor = [IntPtr]::Zero; ProcessId = 0; Name = '' } }   # "the screen" = the test window too
    [void](Pump 0.3)

    Write-Host 'Screenshot' -ForegroundColor Cyan
    [void](Invoke-ModuleActiveSwitch 'screenshot')
    T 'the switch turns the module on and gives it its shortcut' ((Get-ModuleActive 'screenshot') -and (Get-HotkeyBinding 'shot') -eq 'Ctrl + F6')
    Invoke-ModuleHotkey 'shot'
    $res = Wait-Result 'screenshot'
    T "the shortcut writes a PNG in the folder ($($res.Message))" ($res -and $res.Ok -and (Test-Path -LiteralPath $res.Path) -and $res.Path -like "$(Get-CaptureFolder 'screenshot')\*.png")
    if ($res -and $res.Ok) {
        $img = New-Object Drawing.Bitmap $res.Path
        $px = $img.GetPixel(5, 5)
        T "PNG: $($img.Width)x$($img.Height), $($res.Bytes) bytes, the window's red (got $($px.R),$($px.G),$($px.B))" ($img.Width -eq $script:Win.ClientSize.Width -and $img.Height -eq $script:Win.ClientSize.Height -and $px.R -eq 200 -and $px.G -eq 40 -and $px.B -eq 40)
        $img.Dispose()
    }
    T 'the notice says it was saved and the cue plays' ($script:Cap.Notice -eq 'screenshot|Screenshot saved' -and $script:Cues -eq 1)
    $script:Cap.Last.Remove('screenshot')

    # a very quiet tone played by this process: what "the game only" records here
    $wav = Join-Path $data 'tone.wav'; New-ToneFile $wav
    $tone = New-Object Media.SoundPlayer $wav; $tone.PlayLooping()

    Write-Host 'Clips (replay buffer)' -ForegroundColor Cyan
    $cc = Get-CaptureConfig 'clips'; $cc.seconds = 15; $cc.res = 'source'; Save-Store
    [void](Invoke-ModuleActiveSwitch 'clips')
    T 'on, with its shortcut' ((Get-ModuleActive 'clips') -and (Get-HotkeyBinding 'clipSave') -eq 'Ctrl + F8' -and $script:Cap.Timer.Enabled)
    $up = Pump 12 { $e = $script:Cap.Replay; $e -and $e.State -ne 'starting' }
    $eng = $script:Cap.Replay
    if (-not $up -or $eng.State -ne 'running') {
        Write-Host "  SKIP real video: this PC cannot capture or encode ($($eng.Error))" -ForegroundColor Yellow
    } else {
        Write-Host "  encoder: $($eng.EncoderName); border hidden: $($eng.BorderHidden)"
        $started = [Diagnostics.Stopwatch]::StartNew()
        [void](Pump 6)
        $st = Get-ClipState
        T "the buffer fills (state $($st.State), $([Math]::Round($st.Seconds,1)) s, $([Math]::Round($st.MB,2)) MB, $($eng.FramesDropped) frames dropped)" ($st.State -eq 'on' -and $st.Seconds -gt 5 -and $st.MB -gt 0)
        T "the sound is heard (state $($eng.SystemSoundState))" ($eng.SystemSoundState -eq 'on' -and $eng.SystemSoundFrames -gt 48000 * 4)
        $script:Cap.Last.Remove('clips')
        Invoke-ModuleHotkey 'clipSave'
        $res = Wait-Result 'clips'
        T "the shortcut writes an MP4 ($($res.Message))" ($res -and $res.Ok -and (Test-Path -LiteralPath $res.Path))
        if ($res -and $res.Ok) {
            $i = Read-Clip $res.Path
            Write-Host "  clip: $(Format-Clip $i $res)"
            T "clip: $($i.Width)x$($i.Height), $([Math]::Round($i.Seconds,2)) s of $([Math]::Round($started.Elapsed.TotalSeconds,1)) s filmed, $(Get-Fps $i) fps" ($i.Width -eq 640 -and $i.Height -eq 360 -and $i.Seconds -gt 5 -and $i.Seconds -lt 9 -and [Math]::Abs((Get-Fps $i) - 60) -lt 2)
            T "clip picture: the window (red $([Math]::Round($i.Red,2)), green block $([Math]::Round($i.Green,3)))" ($i.Red -gt 0.9 -and $i.Green -gt 0.01)
            T "clip sound: the 440 Hz tone (level $([int]$i.Rms), $([int]$i.Hertz) Hz, $([Math]::Round($i.SoundSeconds,2)) s)" ($i.HasSound -and $i.Rms -gt 20 -and [Math]::Abs($i.Hertz - 440) -lt 25 -and [Math]::Abs($i.SoundSeconds - $i.Seconds) -lt 0.3)
        }
        [void](Invoke-ModuleActiveSwitch 'clips')
        [void](Pump 8 { $script:Cap.Closing.Count -eq 0 })
        T 'switched off: the engine is gone and the shortcut saves nothing' (-not $script:Cap.Replay -and $script:Cap.Closing.Count -eq 0 -and -not (Save-Clip))

        # the length kept is respected (3 s asked directly from the engine, 8 s filmed)
        $o = New-Object CaptureOptions; $o.Window = $script:Win.Handle; $o.Fps = 30; $o.ReplaySeconds = 3; $o.Cursor = $false
        $e3 = New-Object CaptureEngine $o
        [void](Pump 8)
        $short = Join-Path $data 'short.mp4'
        [void]$e3.SaveReplay($short)
        [void](Pump 6 { -not $e3.Saving })
        $e3.Dispose()
        if (Test-Path -LiteralPath $short) {
            $i = Read-Clip $short
            T "only the last seconds are kept: asked 3 s, got $([Math]::Round($i.VideoFrames / 30.0, 2)) s of 8 s (whole seconds: a clip starts on a key frame)" ($i.VideoFrames -ge 90 -and $i.VideoFrames -le 125)
        } else { T 'only the last seconds are kept (no file)' $false }

        Write-Host 'Screen recording (start / stop)' -ForegroundColor Cyan
        $rc = Get-CaptureConfig 'screenrec'; $rc.source = 'game'; $rc.soundFrom = 'game'; $rc.res = 'source'; Save-Store
        [void](Invoke-ModuleActiveSwitch 'screenrec')
        T 'on, with its shortcut, nothing filmed yet' ((Get-ModuleActive 'screenrec') -and (Get-HotkeyBinding 'recToggle') -eq 'Ctrl + F7' -and -not $script:Cap.Rec)
        foreach ($fps in 60, 30) {
            $rc.fps = $fps; Save-Store
            $script:Cap.Last.Remove('screenrec')
            Invoke-ModuleHotkey 'recToggle'
            T "$fps fps: the shortcut starts" (Test-Recording)
            [void](Pump 5)
            $shown = Get-RecordingSeconds
            Invoke-ModuleHotkey 'recToggle'
            $res = Wait-Result 'screenrec'
            T "$fps fps: the shortcut stops and the file is written ($($res.Message))" (-not (Test-Recording) -and $res -and $res.Ok -and (Test-Path -LiteralPath $res.Path))
            if ($res -and $res.Ok) {
                $i = Read-Clip $res.Path
                Write-Host "  recording: $(Format-Clip $i $res)"
                T "$fps fps: $([Math]::Round($i.Seconds,2)) s (shown $([Math]::Round($shown,2)) s), measured $(Get-Fps $i) fps" ($i.Seconds -gt 4 -and $i.Seconds -lt 6 -and [Math]::Abs((Get-Fps $i) - $fps) -lt 1.5 -and $shown -gt 4)
                T "$fps fps: picture and sound are there" ($i.Red -gt 0.9 -and $i.Green -gt 0.01 -and $i.HasSound -and $i.Rms -gt 20)
            }
        }
        # sound off = no sound track
        $rc.sound = $false; Save-Store; $script:Cap.Last.Remove('screenrec')
        [void](Switch-Recording); [void](Pump 2); [void](Switch-Recording)
        $res = Wait-Result 'screenrec'
        T 'sound off: the file has no sound track' ($res -and $res.Ok -and -not (Read-Clip $res.Path).HasSound)
        $rc.sound = $true; Save-Store

        # start and stop many times in a row: the graphics card's encoder sessions are given back
        $made = 0
        foreach ($k in 1..10) {
            $script:Cap.Last.Remove('screenrec')
            [void](Switch-Recording); [void](Pump 0.9); [void](Switch-Recording)
            $res = Wait-Result 'screenrec'
            if ($res -and $res.Ok) { $made++ }
        }
        T "ten short recordings in a row all work ($made of 10)" ($made -eq 10)

        # the filmed window closes: what was filmed is kept
        $script:Cap.Last.Remove('screenrec'); $rc.fps = 60; Save-Store
        [void](Switch-Recording); [void](Pump 3)
        $script:Win.Close(); $script:Win.Dispose(); $script:Win = $null
        $res = Wait-Result 'screenrec'
        T 'the window closes while recording: stopped, file kept and playable' (-not (Test-Recording) -and $res -and $res.Ok -and (Read-Clip $res.Path).VideoFrames -gt 100)
        $script:Cap.Last.Remove('screenrec'); $script:Cap.Notice = ''
        T 'no game: recording refused, nothing created' (-not (Switch-Recording) -and $script:Cap.Notice -eq 'screenrec|No game is running')
        $cc = Get-CaptureConfig 'clips'; [void](Invoke-ModuleActiveSwitch 'clips'); [void](Pump 1.5)
        T 'no game: clips waits (no engine, no memory used)' ((Get-ClipState).State -eq 'waiting' -and -not $script:Cap.Replay)
        $script:Cap.Notice = ''
        T 'no game: saving a clip says so' (-not (Save-Clip) -and $script:Cap.Notice -eq 'clips|No game is running')
        New-TestWindow
        [void](Pump 4 { $script:Cap.Replay -and $script:Cap.Replay.State -eq 'running' })
        T 'the game comes back: the buffer starts again by itself' ((Get-ClipState).State -eq 'on')

        # quit while recording: every file is closed before the process ends
        [void](Switch-Recording); [void](Pump 3)
        $recPath = [string]$script:Cap.Rec.RecordingPath
        Stop-CaptureAll
        T 'quit while recording: the file is closed and playable' ((Test-Path -LiteralPath $recPath) -and (Read-Clip $recPath).VideoFrames -gt 100 -and -not $script:Cap.Timer -and -not $script:Cap.Rec -and -not $script:Cap.Replay)

        # the engine costs nothing once everything is off
        foreach ($id in 'clips', 'screenrec', 'screenshot') { if (Get-ModuleActive $id) { [void](Invoke-ModuleActiveSwitch $id) } }
        [void](Pump 3 { -not $script:Cap.Timer -or -not $script:Cap.Timer.Enabled })
        T 'all off: no timer, no engine' ((-not $script:Cap.Timer -or -not $script:Cap.Timer.Enabled) -and -not $script:Cap.Replay -and -not $script:Cap.Rec -and $script:Cap.Closing.Count -eq 0)
    }
    if ($tone) { $tone.Stop() }

    Write-Host 'Stretched screen: real files (simulated 1440x1080 on 1920x1080, a 4:3 test window)' -ForegroundColor Cyan
    $script:Win.ClientSize = New-Object Drawing.Size(640, 480)
    $mark = New-Object Windows.Forms.Panel; $mark.SetBounds(320, 0, 80, 60); $mark.BackColor = [Drawing.Color]::Blue; $script:Win.Controls.Add($mark)
    [void](Pump 0.5)
    function Take-Shot {
        $script:Cap.Last.Remove('screenshot'); Invoke-ModuleHotkey 'shot'
        $res = Wait-Result 'screenshot'
        if (-not $res -or -not $res.Ok) { return $null }
        $img = New-Object Drawing.Bitmap $res.Path
        $o = @{ W = $img.Width; H = $img.Height; At360 = $img.GetPixel(360, 20); At480 = $img.GetPixel(480, 20) }
        $img.Dispose(); return $o
    }
    [void](Invoke-ModuleActiveSwitch 'screenshot')
    $stretched = Shape 1440 1080 1920 1080 3 1; $bars = Shape 1440 1080 1920 1080 4 0
    $script:Sim = $stretched; $p = Take-Shot
    T "screenshot, stretched: $($p.W)x$($p.H), the picture itself is widened" ($p.W -eq 854 -and $p.H -eq 480 -and $p.At480.B -gt 200 -and $p.At480.R -lt 60 -and $p.At360.R -eq 200)
    $script:Sim = $bars; $p = Take-Shot
    T "screenshot, black bars: $($p.W)x$($p.H), as the game draws it" ($p.W -eq 640 -and $p.H -eq 480 -and $p.At360.B -gt 200)
    $script:Sim = $stretched; (Get-CaptureConfig 'screenshot').stretch = $false; $p = Take-Shot
    T "screenshot, stretched but switched off: $($p.W)x$($p.H)" ($p.W -eq 640 -and $p.H -eq 480)
    (Get-CaptureConfig 'screenshot').stretch = $true
    [void](Invoke-ModuleActiveSwitch 'screenshot')

    $rc = Get-CaptureConfig 'screenrec'; $rc.source = 'game'; $rc.res = 'source'; $rc.fps = 60; $rc.sound = $false; Save-Store
    [void](Invoke-ModuleActiveSwitch 'screenrec')
    foreach ($case in @(@('stretched', $stretched, 854), @('black bars', $bars, 640))) {
        $script:Sim = $case[1]; $script:Cap.Last.Remove('screenrec')
        [void](Switch-Recording); [void](Pump 2.5); [void](Switch-Recording)
        $res = Wait-Result 'screenrec'
        if ($res -and $res.Ok) {
            $i = Read-Clip $res.Path
            T "recording, $($case[0]): $($i.Width)x$($i.Height), filled edge to edge (colours $([Math]::Round($i.Red + $i.Green + $i.Blue, 3)))" ($i.Width -eq $case[2] -and $i.Height -eq 480 -and ($i.Red + $i.Green + $i.Blue) -gt 0.95)
        } else { T "recording, $($case[0]): no file ($($res.Message))" $false }
    }
    # the screen changes while recording: the file keeps its size, the picture takes the new shape (black bars inside it)
    $script:Sim = $stretched; $script:Cap.Last.Remove('screenrec')
    [void](Switch-Recording); [void](Pump 1.5); $script:Sim = $bars; [void](Pump 1.5)
    $now = $script:Cap.Rec.PixelAspect
    [void](Switch-Recording); $res = Wait-Result 'screenrec'
    T "stretch ends during a recording: followed ($([Math]::Round($now,3))), the file stays 854 wide and plays" ((Same $now 1) -and $res.Ok -and (Read-Clip $res.Path).Width -eq 854)
    [void](Invoke-ModuleActiveSwitch 'screenrec'); $rc.sound = $true

    $cc = Get-CaptureConfig 'clips'; $cc.res = 'source'; $cc.sound = $false; Save-Store
    $script:Sim = $stretched
    [void](Invoke-ModuleActiveSwitch 'clips')
    [void](Pump 8 { $script:Cap.Replay -and $script:Cap.Replay.State -eq 'running' })
    [void](Pump 2.5); $script:Cap.Last.Remove('clips'); [void](Save-Clip)
    $res = Wait-Result 'clips'
    if ($res -and $res.Ok) { $i = Read-Clip $res.Path; T "clip, stretched: $($i.Width)x$($i.Height)" ($i.Width -eq 854 -and $i.Height -eq 480 -and ($i.Red + $i.Green + $i.Blue) -gt 0.95) } else { T "clip, stretched: no file ($($res.Message))" $false }
    $first = $script:Cap.Replay
    $script:Sim = $bars
    [void](Pump 8 { $script:Cap.Replay -and -not [object]::ReferenceEquals($script:Cap.Replay, $first) -and $script:Cap.Replay.State -eq 'running' })
    T "clips: the screen goes to black bars, the buffer starts over in the game's format ($($script:Cap.Replay.Width)x$($script:Cap.Replay.Height))" (-not [object]::ReferenceEquals($script:Cap.Replay, $first) -and $script:Cap.Replay.Width -eq 640)
    [void](Invoke-ModuleActiveSwitch 'clips'); $cc.sound = $true; Save-Store
    [void](Pump 8 { $script:Cap.Closing.Count -eq 0 })
    $script:Sim = Shape 1920 1080 1920 1080 1 0
    $script:Win.Controls.Remove($mark); $script:Win.ClientSize = New-Object Drawing.Size(640, 360)

    Write-Host 'Pages' -ForegroundColor Cyan
    foreach ($pair in @(@('Clips', 'clips'), @('Recording', 'screenrec'), @('Screenshot', 'screenshot'))) {
        $page = $pair[0]; $id = $pair[1]
        Show-Page $page; [void](Pump 0.4)
        $cu = $script:CaptureUi[$id]
        T "$page page: opens with state, button, shortcut, folder" ($script:CurrentPage -eq $page -and $cu -and $cu.State.Text -and $cu.Button -and $u["HkBox_$($script:CaptureHotkeys[$id])"] -and $cu.Folder.Text -eq (Get-CaptureFolder $id))
        $clipped = @()
        foreach ($card in @($cu.Page.Controls | Where-Object { $_ -is [TCard] })) {
            $kids = @($card.Controls | ForEach-Object { $_ })
            foreach ($k in $kids) { if ($k.Right -gt $card.Width + 8 -or $k.Bottom -gt $card.Height + 8) { $clipped += "$($k.GetType().Name) '$($k.Text)'" } }
        }
        T "$page page: every control inside its card ($($clipped -join '; '))" ($clipped.Count -eq 0)
        if (Test-Path Function:\Open-CaptureFolder) { Open-CaptureFolder $id; Select-CaptureFolder $id }   # headless: no Explorer, no dialog
        if ($env:CLIP_SHOTS) {
            New-Item -ItemType Directory -Force $env:CLIP_SHOTS | Out-Null
            $pg = $cu.Page
            $hgt = 0; foreach ($k in $pg.Controls) { $hgt = [Math]::Max($hgt, $k.Bottom + 20) }
            $wide = $pg.Width; $oldDock = $pg.Dock; $pg.Dock = 'None'; $pg.AutoScroll = $false; $pg.Width = $wide; $pg.Height = $hgt; [void](Pump 0.2)
            $bmp = Microsoft.PowerShell.Utility\New-Object Drawing.Bitmap $pg.Width, $pg.Height
            $pg.DrawToBitmap($bmp, (New-Object Drawing.Rectangle 0, 0, $pg.Width, $pg.Height))
            $bmp.Save((Join-Path $env:CLIP_SHOTS "$id.png")); $bmp.Dispose()
            $pg.Dock = $oldDock; $pg.AutoScroll = $true
        }
    }
    T 'a sound source Windows refused is said on the page' ((Get-CaptureSoundProblem ([pscustomobject]@{ SystemSoundState = 'failed: x'; MicState = 'off' })) -like 'No sound*' -and (Get-CaptureSoundProblem ([pscustomobject]@{ SystemSoundState = 'on'; MicState = 'failed: x' })) -like '*microphone*' -and -not (Get-CaptureSoundProblem ([pscustomobject]@{ SystemSoundState = 'on'; MicState = 'off' })))
    Show-Page 'Screenshot'
    $script:Sim = Shape 1440 1080 1920 1080 3 1; Sync-CapturePage 'screenshot'; $a = $script:CaptureUi.screenshot.StretchNote.Text
    $script:Sim = Shape 1440 1080 1920 1080 4 0; Sync-CapturePage 'screenshot'; $b = $script:CaptureUi.screenshot.StretchNote.Text
    T 'the page says what it found on the screen' ($a -like 'Stretched screen*' -and $b -like 'For stretched screens*' -and $script:CaptureUi.screenshot.Toggles.stretch.Checked)
    $combo = $script:CaptureUi.clips.Choices.seconds.Combo
    T 'the lengths offered match the stored values' ($combo.Items.Count -eq $script:ClipLengths.Count)
    Set-CaptureField 'clips' 'seconds' 120
    T 'a change on the page is stored and shown' ((Get-CaptureConfig 'clips').seconds -eq 120 -and $combo.SelectedIndex -eq 3)
    Set-CaptureField 'screenrec' 'source' 'screen'
    T 'filming the whole screen: "the game only" sound is greyed, all the PC sound is shown' (-not $script:CaptureUi.screenrec.Choices.soundFrom.Combo.Enabled -and $script:CaptureUi.screenrec.Choices.soundFrom.Combo.SelectedIndex -eq 1)
    Show-Page 'Modules'; [void](Pump 0.3)
    T 'Library: the three cards, under Capture' (@('clips', 'screenrec', 'screenshot' | Where-Object { $u.ModCards[$_] }).Count -eq 3 -and $u.ModCaps['Capture'])
} catch {
    $script:Fail++; Write-Host "  FAIL exception: $($_.Exception.Message) $($_.InvocationInfo.PositionMessage)" -ForegroundColor Red
    Write-Host $_.ScriptStackTrace -ForegroundColor Red
} finally {
    if ($tone) { try { $tone.Stop() } catch { } }
    try { Stop-CaptureAll } catch { }
    try { if ($script:Win -and -not $script:Win.IsDisposed) { $script:Win.Close(); $script:Win.Dispose() } } catch { }
    try { Flush-StoreSave } catch { }
    try { [void](Close-AllOverlayWindows) } catch { }
    try { $script:Quitting = $true; if ($script:UI.Tray) { $script:UI.Tray.Visible = $false; $script:UI.Tray.Dispose() }; if ($script:Form -and -not $script:Form.IsDisposed) { $script:Form.Close() } } catch { }
    Remove-Item $data -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host "clip tests: $($script:Pass) passed, $($script:Fail) failed"
exit $(if ($script:Fail) { 1 } else { 0 })
