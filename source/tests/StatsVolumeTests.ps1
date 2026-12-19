# In-game stats and App volume (0.9.3), on the product as it ships (TRYHARD_V2 off), real main window off-screen:
#   stats   part of the product, off by default, FPS switch on the Overlay tab, no FPS without admin (never a made-up number),
#           CPU / RAM / GPU read without admin rights, Game safety said on the page
#   volume  levels while Tryhard mode is on and put back by every route (Back to normal, module off, quit, crash), the
#           original saved before the change, shortcuts, the page
# The audio layer is FAKE, so no program's volume changes. One last part drives the real Windows audio sessions with
# this test process's OWN session only (a silent sound) and puts its volume back.
# Nothing touches the real screen, gamma, Fortnite file or %APPDATA%\TryhardSwitch.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -STA -File tests\StatsVolumeTests.ps1      (exit code 0 = all passed)
# FASTCONFIG_SV_SHOTS=<folder> also saves pictures of the pages.
$ErrorActionPreference = 'Stop'
$env:TRYHARD_V2 = '0'
$env:TRYHARD_LANG = 'en'
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { Write-Host 'Run with -STA'; exit 2 }

$data = Join-Path ([IO.Path]::GetTempPath()) ('fastconfig-sv-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $data | Out-Null
$env:TRYHARD_DATA = $data
$script:Root = Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'Load-App.ps1')
. (Join-Path $script:Root 'src\core\Paths.ps1')
foreach ($p in (Get-AppLoadList $script:Root 'core')) { if ((Split-Path $p -Leaf) -notin 'Paths.ps1', 'I18n.ps1') { . $p } }
$script:App.IniPath = Join-Path $data 'fake-fortnite\GameUserSettings.ini'
$script:App.FortniteProc = 'fastconfig-fake-process-never-running'
. (Join-Path $script:Root 'src\native\Loader.ps1')
Import-Native
[Th]::LoadFonts((Join-Path $script:Root 'assets\fonts'))
Import-Store
foreach ($p in (Get-AppLoadList $script:Root 'app')) { . $p }
$script:Headless = $true
$script:FD = @{ Cur = @(1920, 1080, 144) }
$script:DisplayIO = @{
    Monitors = { @([pscustomobject]@{ Name = '\\.\DISPLAY1'; Primary = $true; Label = 'Fake monitor' }) }
    Modes    = { param($Dev) foreach ($m in @(@(1920, 1080, 144), @(1440, 1080, 144), @(1280, 960, 60))) { [pscustomobject]@{ W = $m[0]; H = $m[1]; Hz = $m[2] } } }
    Current  = { param($Dev) $script:FD.Cur }
    Native   = { param($Dev) @(1920, 1080, 144) }
    Set      = { param($Dev, $W, $H, $Hz, $Fo) $script:FD.Cur = @($W, $H, 144); 0 }
    Restore  = { param($Dev) $script:FD.Cur = @(1920, 1080, 144); 0 }
    Gamma    = { param($Dev, $Bri, $Con, $Gam) $true }
    GammaDistance = { param($Dev) 0 }
}
$script:SysIO.Current = { $script:FD.Cur }
$script:SysIO.Native = { @(1920, 1080, 144) }
$script:SysIO.RestoreRes = { }
function Test-FortniteRunning { $false }
function Start-FortniteGame { $false }
function Stop-FortniteGame { }
function Start-RestoreWatcher { $true }
function Set-StartWithWindows { }
$script:Launched = New-Object Collections.ArrayList
$script:FpsIO.Launch = { param($Exe, $ArgLine, $Elevate) [void]$script:Launched.Add($ArgLine); throw (New-Object ComponentModel.Win32Exception 1223) }

# ---------- fake audio ----------
$script:Audio = [ordered]@{}
$script:AudioCalls = New-Object Collections.ArrayList
$script:SavedBeforeSet = $true
function Add-FakeApp([string]$Key, [string]$Name, [double]$Vol, [bool]$System = $false) { $script:Audio[$Key] = [pscustomobject]@{ Key = $Key; Name = $Name; Volume = $Vol; Muted = $false; Playing = (-not $System); System = $System; Pids = [int[]]@(0) } }
function Reset-FakeAudio { $script:Audio = [ordered]@{}; Add-FakeApp 'discord' 'Discord' 0.8; Add-FakeApp 'spotify' 'Spotify' 0.6; Add-FakeApp 'system' '' 1.0 $true; $script:AudioCalls.Clear() }
function Get-Vol([string]$Key) { [int][Math]::Round($script:Audio[$Key].Volume * 100) }
$script:AppVolumeIO = @{
    List      = { @($script:Audio.Values | ForEach-Object { $_.PSObject.Copy() }) }
    SetVolume = { param($Key, $Level) if (-not $script:Audio.Contains($Key)) { return 0 }; [void]$script:AudioCalls.Add("$Key=$([int][Math]::Round($Level * 100))"); $script:Audio[$Key].Volume = $Level; 1 }
    SetMute   = { param($Key, $Mute) if (-not $script:Audio.Contains($Key)) { return 0 }; [void]$script:AudioCalls.Add("$Key mute=$Mute"); $script:Audio[$Key].Muted = $Mute; 1 }
}
Reset-FakeAudio

$script:Pass = 0; $script:Fail = 0
function T([string]$Name, $Cond) { if ($Cond) { $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor Green } else { $script:Fail++; Write-Host "  FAIL $Name" -ForegroundColor Red } }
function Pump([int]$Ms = 0) { [Windows.Forms.Application]::DoEvents(); if ($Ms) { Start-Sleep -Milliseconds $Ms; [Windows.Forms.Application]::DoEvents() } }
function Send-Click($Control) { [void]$Control.GetType().GetMethod('OnClick', [Reflection.BindingFlags]'NonPublic,Instance').Invoke($Control, @([EventArgs]::Empty)) }
function Get-DiskText { [IO.File]::ReadAllText($script:App.DataFile) }
function Save-PageShot([string]$Name) {
    if (-not $env:FASTCONFIG_SV_SHOTS) { return }
    $f = $script:Form; $bm = New-Object Drawing.Bitmap $f.Width, $f.Height
    $f.DrawToBitmap($bm, (New-Object Drawing.Rectangle 0, 0, $f.Width, $f.Height)); $bm.Save((Join-Path $env:FASTCONFIG_SV_SHOTS "$Name.png")); $bm.Dispose()
}

try {
    Initialize-ProductSettings
    Initialize-GameProfiles
    Initialize-ShippedPresets '1440x1080'
    $script:Cur = ConvertTo-Profile (@(Get-Presets)[0])
    Set-AppAccent $script:Store.settings.accent
    Initialize-DeferredSave
    $script:Store.settings.launchAfter = $false
    Build-MainWindow
    $u = $script:UI
    Refresh-PresetList; Sync-UiFromProfile
    $script:Form.Show(); Pump 200

    Write-Host 'In-game stats: in the product' -ForegroundColor Cyan
    $m = Get-Module 'stats'
    T 'registry: "In-game stats", not hidden, off by default, own page' ($m.Title -eq 'In-game stats' -and -not (Test-V2Hidden 'stats') -and -not $m.On -and $m.Page -eq 'Stats' -and @(Get-StoreModules | Where-Object { $_.Id -eq 'stats' }).Count -eq 1)
    T 'off by default: no overlay, no FPS helper' (-not (Get-ModuleActive 'stats') -and -not (Get-PerfOptions).Monitor -and -not (Test-FpsHelperOn))
    $script:FpsIO.IsAdmin = { $false }
    Show-Page 'Stats'; Pump 100
    T 'page: opens on the Overlay tab, the FPS switch is on it, off' ($u.PfFps -and -not $u.PfFps.Checked -and $u.PfFps.Parent -eq $u.StCards[0])
    T "page: without admin it says what FPS needs ($($u.PfFpsStatus.Text))" ($u.PfFpsStatus.Text -eq 'Needs admin rights: Windows asks once.')
    T 'page: state says it is off' ($u.StState.Text -eq 'Off. This is how it will look.')
    Save-PageShot 'stats-overlay'
    $script:FpsIO.IsAdmin = { $true }   # no confirm box; the fake launch is refused like a cancelled Windows prompt
    $u.PfFps.Checked = $true; Pump 50
    T 'FPS refused: the switch goes back off, no helper, no number' (-not $u.PfFps.Checked -and -not (Test-FpsHelperOn) -and -not $script:Store.settings.perfShowFps -and $script:Launched.Count -eq 1 -and $script:PerfFpsNow -lt 0)
    $script:FpsIO.IsAdmin = { $false }
    $r = Get-FpsReading
    T 'FPS reading without a helper: off, -1, hint "needs admin"' ($r.State -eq 'off' -and $r.Fps -lt 0 -and (Get-FpsHint $r $false) -eq 'needs admin')
    $res = Set-ModuleActive 'stats' $true
    T 'module On: the overlay setting is on' ($res.Ok -and $script:Store.settings.perfMonitor)
    $script:SafetyOn['otherOverlays'] = 'fortnite'
    Sync-StatsPage
    T "Game safety hides it: the page says so ($($u.StState.Text))" ($u.StState.Text -match '^Hidden for now: .*Game safety')
    $script:SafetyOn.Remove('otherOverlays')
    [void](Set-ModuleActive 'stats' $false)
    foreach ($i in 3, 0) { $u.StTop.SelectedIndex = $i; Pump 50; if ($i -eq 3) { Save-PageShot 'stats-live' } }

    Write-Host 'In-game stats: the numbers (read only, no admin)' -ForegroundColor Cyan
    $k = { param($n, $v) New-Object 'Collections.Generic.KeyValuePair[string,double]' $n, $v }
    $list = [Collections.Generic.KeyValuePair[string, double][]]@(
        (& $k 'pid_1_luid_0x0_0x1_phys_0_eng_0_engtype_3D' 30), (& $k 'pid_2_luid_0x0_0x1_phys_0_eng_0_engtype_3D' 25),
        (& $k 'pid_1_luid_0x0_0x1_phys_0_eng_1_engtype_3D' 20), (& $k 'pid_1_luid_0x0_0x2_phys_0_eng_0_engtype_3D' 40))
    T "GPU: processes add up per engine; engines and cards do not ($([PerfSampler]::BusiestEngine($list)))" ([PerfSampler]::BusiestEngine($list) -eq 55)
    [void](Get-PerfSample); Start-Sleep -Milliseconds 2600
    $s = Get-PerfSample
    T "CPU read: $($s.Cpu)%" ($null -ne $s.Cpu -and $s.Cpu -ge 0 -and $s.Cpu -le 100)
    $os = Get-CimInstance Win32_OperatingSystem
    $ramGb = ($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / 1MB
    T "RAM read: $($s.Ram)% $($s.RamGb) GB (Windows says $([Math]::Round($ramGb, 1)) GB)" ($null -ne $s.RamGb -and [Math]::Abs($s.RamGb - $ramGb) -lt 1.5)
    T "GPU read or unknown, never out of range: $(if ($null -eq $s.Gpu) { '--' } else { $s.Gpu })" ($null -eq $s.Gpu -or ($s.Gpu -ge 0 -and $s.Gpu -le 100))
    $elevated = [FpsEtw]::IsAdmin
    if (-not $elevated) {
        $ok = [FpsEtw]::Start()
        T "real FPS source refuses without admin and says why ($([FpsEtw]::Error))" (-not $ok -and [FpsEtw]::Error -match 'admin')
    }

    Write-Host 'App volume: registry, settings' -ForegroundColor Cyan
    $m = Get-Module 'appvolume'
    T 'registry: own page, master switch, off by default, Sound group' ($m -and $m.Master -and -not $m.On -and $m.Group -eq 'Sound' -and $script:AllPages['AppVolume'] -eq 'Build-AppVolumePage' -and -not (Get-ModuleActive 'appvolume') -and (Get-ActivateModuleIds 'fortnite' | Out-String) -ne $null)
    $c = ConvertTo-AppVolumeConfig ([pscustomobject]@{ on = 'yes'; target = 'C:\bad'; levels = @(
                [pscustomobject]@{ key = 'discord'; name = 'Discord'; level = 25 }, [pscustomobject]@{ key = 'discord'; level = 50 },
                [pscustomobject]@{ key = 'a\b'; level = 10 }, [pscustomobject]@{ key = 'x'; level = 150 }, [pscustomobject]@{ key = 'y'; level = 'abc' }) })
    T 'settings read strictly: bad target, duplicate, bad key and bad levels dropped, "yes" is not on' (-not $c.on -and $c.target -eq '' -and @($c.levels).Count -eq 1 -and $c.levels[0].level -eq 25)
    T 'never in an exported file' ($script:BackupSettingsSkip -contains 'appVolume')

    Write-Host 'App volume: levels while active, always put back' -ForegroundColor Cyan
    Reset-FakeAudio
    Set-ActiveState $true
    Set-AppVolumeWanted 'discord' 'Discord' 25
    T 'module off: nothing changes, even while active' ($script:AudioCalls.Count -eq 0 -and (Get-Vol 'discord') -eq 80)
    Set-ActiveState $false
    [void](Set-ModuleActive 'appvolume' $true)
    T 'module on, not active: nothing changes' ($script:AudioCalls.Count -eq 0 -and (Get-ModuleActive 'appvolume'))
    $script:SavedBeforeSet = $false
    $old = $script:AppVolumeIO.SetVolume
    $script:AppVolumeIO.SetVolume = { param($Key, $Level) if (-not $script:SavedBeforeSet) { $d = (Get-DiskText | ConvertFrom-Json); $script:SavedBeforeSet = [bool](@($d.volumeSnapshot) | Where-Object { $_.key -eq $Key -and [Math]::Abs($_.original - 0.8) -lt 0.001 }) }; $script:Audio[$Key].Volume = $Level; [void]$script:AudioCalls.Add("$Key=$([int][Math]::Round($Level * 100))"); 1 }
    Set-ActiveState $true
    $msg = @(Sync-AppVolume)
    T "active: Discord lowered to its level ($($msg -join '; '))" ((Get-Vol 'discord') -eq 25 -and (Get-Vol 'spotify') -eq 60)
    T 'the original was on disk before the volume moved' $script:SavedBeforeSet
    $script:AppVolumeIO.SetVolume = $old
    $n = $script:AudioCalls.Count
    [void](Sync-AppVolume); [void](Sync-AppVolume)
    T 'nothing is re-applied on the next looks' ($script:AudioCalls.Count -eq $n)
    $script:Audio['discord'].Volume = 0.4
    [void](Sync-AppVolume)
    T 'a slider moved by hand while active stays' ((Get-Vol 'discord') -eq 40)
    T 'leftover state is seen after a crash' (Test-LeftoverState)
    $r = Invoke-Deactivate @{}
    T "Back to normal: Discord at its original again ($(Get-Vol 'discord')), nothing left" ((Get-Vol 'discord') -eq 80 -and @(Get-AppVolumeSnapshot).Count -eq 0 -and -not $script:Store.state.active)

    # an app closed when Back to normal runs
    Set-ActiveState $true; [void](Sync-AppVolume)
    $gone = $script:Audio['discord']; $script:Audio.Remove('discord')
    [void](Invoke-Deactivate @{})
    T 'closed at restore time: its original is kept on disk' (@(Get-AppVolumeSnapshot).Count -eq 1 -and (Get-DiskText) -match '"volumeSnapshot":\[\{"key":"discord"' -and @(Get-AppVolumePending) -contains 'Discord')
    $script:Audio['discord'] = $gone
    [void](Sync-AppVolume)
    T 'it opens again: volume back' ((Get-Vol 'discord') -eq 80 -and @(Get-AppVolumeSnapshot).Count -eq 0)

    # an app started while active, a level changed, a level removed
    $script:Audio.Remove('discord'); Set-ActiveState $true; [void](Sync-AppVolume)
    Add-FakeApp 'discord' 'Discord' 0.9; [void](Sync-AppVolume)
    T 'an app that starts while active gets its level' ((Get-Vol 'discord') -eq 25)
    Set-AppVolumeWanted 'discord' 'Discord' 10
    T 'level changed while active: applied, original unchanged' ((Get-Vol 'discord') -eq 10 -and [Math]::Abs(@(Get-AppVolumeSnapshot)[0].original - 0.9) -lt 0.001)
    Set-AppVolumeWanted 'discord' 'Discord' $null
    T 'level removed while active: original back' ((Get-Vol 'discord') -eq 90 -and @(Get-AppVolumeSnapshot).Count -eq 0)
    Set-AppVolumeWanted 'discord' 'Discord' 25
    [void](Set-ModuleActive 'appvolume' $false)
    T 'module switched off while active: original back at once' ((Get-Vol 'discord') -eq 90 -and @(Get-AppVolumeSnapshot).Count -eq 0)
    [void](Set-ModuleActive 'appvolume' $true)
    T 'switched on again while active: level applied' ((Get-Vol 'discord') -eq 25)

    # crash: a new process reads the file and restores
    Import-Store; $script:AppVolumeCfg = $null
    T 'after a restart the original is still known' (@(Get-AppVolumeSnapshot).Count -eq 1 -and (Test-LeftoverState))
    [void](Invoke-CrashRestore)
    T 'crash recovery: volume back' ((Get-Vol 'discord') -eq 90 -and @(Get-AppVolumeSnapshot).Count -eq 0)

    Write-Host 'App volume: Activate / Back to normal through the window' -ForegroundColor Cyan
    Reset-FakeAudio
    [void](Set-ModuleActive 'appvolume' $true)
    $script:Cur = ConvertTo-Profile (@(Get-Presets)[0]); foreach ($f in 'mScreen', 'mStretch', 'mColors', 'mGfx', 'mCross', 'mOver', 'mBoost') { if ($script:Cur.PSObject.Properties[$f]) { $script:Cur.$f = $false } }
    T 'only app levels set: Activate has work' (Test-ActivateHasWork $script:Cur 'fortnite')
    Invoke-UiActivate -Quiet; Pump 50
    T 'Activate: level applied' ($script:Store.state.active -and (Get-Vol 'discord') -eq 25)
    Invoke-UiDeactivate -Quiet; Pump 50
    T 'Back to normal: original' (-not $script:Store.state.active -and (Get-Vol 'discord') -eq 80 -and (Get-ModuleActive 'appvolume'))
    Invoke-UiActivate -Quiet; Pump 50
    [void](Invoke-ExitRestore)
    T 'quit while active: original back' ((Get-Vol 'discord') -eq 80 -and @(Get-AppVolumeSnapshot).Count -eq 0)
    [void](Set-ModuleActive 'appvolume' $false)
    Set-ActivateModuleIds @('appvolume') 'fortnite'
    Invoke-UiActivate -Quiet; Pump 50
    T 'on the Home list: Activate switches the module on and applies' ((Get-ModuleActive 'appvolume') -and (Get-Vol 'discord') -eq 25)
    Invoke-UiDeactivate -Quiet; Pump 50
    T 'and Back to normal switches it off and restores' (-not (Get-ModuleActive 'appvolume') -and (Get-Vol 'discord') -eq 80)
    Set-ActivateModuleIds @() 'fortnite'

    Write-Host 'App volume: shortcuts' -ForegroundColor Cyan
    Reset-FakeAudio
    T 'three shortcuts, none set by default' (@($script:VolumeHotkeyDefs.Keys).Count -eq 3 -and @($script:VolumeHotkeyDefs.Keys | Where-Object { Get-HotkeyBinding $_ }).Count -eq 0)
    T 'held only while the module is on' (-not (Test-HotkeyInProduct 'volUp'))
    [void](Set-ModuleActive 'appvolume' $true)
    T 'module on: in use' (Test-HotkeyInProduct 'volUp')
    $r = Invoke-AppVolumeKey 'volDown'
    T "no app chosen: says to pick one ($($r.State))" (-not $r.Ok -and $script:AudioCalls.Count -eq 0)
    Set-AppVolumeTarget 'discord' 'Discord'
    $r = Invoke-AppVolumeKey 'volDown'
    T "quieter: 10 points ($($r.Title) $($r.State))" ((Get-Vol 'discord') -eq 70 -and $r.State -eq '70%' -and (Get-Vol 'spotify') -eq 60)
    [void](Invoke-AppVolumeKey 'volUp')
    T 'louder' ((Get-Vol 'discord') -eq 80)
    $r = Invoke-AppVolumeKey 'volMute'; $muted = $script:Audio['discord'].Muted
    [void](Invoke-AppVolumeKey 'volMute')
    T 'mute and back' ($muted -and -not $script:Audio['discord'].Muted -and $r.State -eq 'Muted')
    $script:Audio.Remove('discord')
    $r = Invoke-AppVolumeKey 'volUp'
    T "chosen app not running: says so ($($r.State))" (-not $r.Ok -and $r.State -eq 'No sound from this app right now')

    Write-Host 'App volume: the page' -ForegroundColor Cyan
    Reset-FakeAudio
    Set-AppVolumeWanted 'discord' 'Discord' $null
    Set-AppVolumeWanted 'teamspeak' 'TeamSpeak' 50
    [void](Set-ModuleActive 'appvolume' $false)
    Show-Page 'AppVolume'; Pump 100
    T "one row per app, the closed one with a level too ($(@($u.VolRows.Keys) -join ','))" (@($u.VolRows.Keys).Count -eq 4 -and $u.VolRows['teamspeak'] -and -not $u.VolRows['teamspeak'].Slider.Enabled -and $u.VolRows['teamspeak'].Note.Text -eq 'not running')
    T 'Windows sounds named, sliders at the current volumes' ($u.VolRows['system'].Name.Text -eq 'System sounds' -and $u.VolRows['discord'].Slider.Value -eq 80 -and $u.VolRows['spotify'].Slider.Value -eq 60)
    $u.VolRows['spotify'].Slider.Value = 30; Pump 20
    T 'slider: that app only, module off included' ((Get-Vol 'spotify') -eq 30 -and (Get-Vol 'discord') -eq 80 -and $u.VolRows['spotify'].Value.Text -eq '30%')
    Send-Click $u.VolRows['discord'].Mute; Pump 20
    T 'mute button' ($script:Audio['discord'].Muted -and $u.VolRows['discord'].Mute.Text -eq 'Unmute')
    Send-Click $u.VolRows['discord'].Mute; Pump 20
    $u.VolRows['discord'].Active.SelectedIndex = 3; Select-AppVolumeWanted 'discord'; Pump 50
    T "a level picked: saved, and the module switches on ($($u.VolRows['discord'].Active.Items[3]))" ((Get-AppVolumeWanted 'discord').level -eq 25 -and (Get-ModuleActive 'appvolume') -and (Get-Vol 'discord') -eq 80)
    $u.VolTarget.SelectedIndex = [Array]::IndexOf([string[]]$u.VolTargetKeys, 'spotify'); Select-AppVolumeTarget
    T 'shortcut app chosen on the page' ((Get-AppVolumeConfig).target -eq 'spotify')
    T 'the three shortcut boxes are on the page' ($u.HkBox_volDown -and $u.HkBox_volUp -and $u.HkBox_volMute)
    Add-FakeApp 'chrome' 'Google Chrome' 0.5; Sync-AppVolumePage
    T 'a new app appears on the next look' ([bool]$u.VolRows['chrome'])
    Save-PageShot 'appvolume'
    Show-Page 'Modules'; Pump 100
    T "Library: App volume under PC and sound, In-game stats under Over the game" ($u.ModCaps['PC and sound'].Visible -and $u.ModCaps['Over the game'].Visible -and $u.ModCards['appvolume'].Card.Visible -and $u.ModCards['stats'].Card.Visible)
    Save-PageShot 'library'
    [void](Set-ModuleActive 'appvolume' $false)

    Write-Host 'Windows audio sessions: this test process only' -ForegroundColor Cyan
    $wav = Join-Path $data 'silence.wav'
    $ms = New-Object IO.MemoryStream; $w = New-Object IO.BinaryWriter $ms
    $len = 8000 * 2 * 3
    $w.Write([Text.Encoding]::ASCII.GetBytes('RIFF')); $w.Write([int](36 + $len)); $w.Write([Text.Encoding]::ASCII.GetBytes('WAVEfmt '))
    $w.Write([int]16); $w.Write([int16]1); $w.Write([int16]1); $w.Write([int]8000); $w.Write([int]16000); $w.Write([int16]2); $w.Write([int16]16)
    $w.Write([Text.Encoding]::ASCII.GetBytes('data')); $w.Write([int]$len); $w.Write((New-Object byte[] $len)); $w.Flush()
    [IO.File]::WriteAllBytes($wav, $ms.ToArray()); $w.Dispose()
    $player = New-Object Media.SoundPlayer $wav
    $mine = $null
    try {
        $player.PlayLooping()
        for ($i = 0; $i -lt 30 -and -not $mine; $i++) { Start-Sleep -Milliseconds 100; $mine = @([AudioSessions]::List() | Where-Object { $_.Pids -contains $PID }) | Select-Object -First 1 }
        if (-not $mine) { Write-Host '  skip no playback device: the real sessions could not be checked' -ForegroundColor Yellow }
        else {
            $alone = @($mine.Pids).Count -eq 1
            T "this process is listed: $($mine.Key), $([int]($mine.Volume * 100))%, playing $($mine.Playing)" ($mine.Key -eq (Get-Process -Id $PID).ProcessName.ToLowerInvariant())
            $before = $mine.Volume; $wasMuted = $mine.Muted
            try {
                $n = [AudioSessions]::SetVolume($mine.Key, [float]0.37, $PID)
                $now = @([AudioSessions]::List() | Where-Object { $_.Key -eq $mine.Key })[0]
                T "volume set and read back on our own session ($n session, $([Math]::Round($now.Volume * 100))%)" ($n -ge 1 -and (-not $alone -or [Math]::Abs($now.Volume - 0.37) -lt 0.01))
                [void][AudioSessions]::SetMute($mine.Key, $true, $PID)
                $now = @([AudioSessions]::List() | Where-Object { $_.Key -eq $mine.Key })[0]
                T 'mute read back' (-not $alone -or $now.Muted)
            } finally {
                [void][AudioSessions]::SetVolume($mine.Key, $before, $PID); [void][AudioSessions]::SetMute($mine.Key, $wasMuted, $PID)
            }
            $now = @([AudioSessions]::List() | Where-Object { $_.Key -eq $mine.Key })[0]
            T 'our volume put back' (-not $alone -or [Math]::Abs($now.Volume - $before) -lt 0.01)
            T 'an app that does not exist: nothing changed, no error' ([AudioSessions]::SetVolume('fastconfig-no-such-app', 0.5, 0) -eq 0)
        }
    } finally { $player.Stop(); $player.Dispose() }
} catch {
    $script:Fail++; Write-Host "  FAIL exception: $($_.Exception.Message) $($_.InvocationInfo.PositionMessage)" -ForegroundColor Red
    Write-Host $_.ScriptStackTrace
} finally {
    try { Flush-StoreSave } catch { }
    try { Close-PerfOverlay } catch { }
    try { $script:Form.Hide(); $script:Form.Dispose() } catch { }
    Remove-Item -LiteralPath $data -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host "stats and volume tests: $script:Pass passed, $script:Fail failed"
if ($script:Fail) { exit 1 }
