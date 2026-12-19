# One test per fix of docs\REVIEW-bugs-final.md: window close vs Windows shutdown, quoted launch lines, "downloaded" native DLL,
# data.json copies, emergency reset while the app runs, quiet uninstall reset, crash message, [ ] build folder, startVersion.
# Temporary data folders, fake display / ini / startup entry, window off-screen, hidden processes. No shutdown is requested:
# the session-end message is only sent to this test's own window. Nothing is built into dist\.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -STA -File tests\FinalFixTests.ps1      (exit code 0 = all passed)
$ErrorActionPreference = 'Stop'
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { Write-Host 'Run with -STA'; exit 2 }
$data = Join-Path ([IO.Path]::GetTempPath()) ('fastconfig-final-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
[void](New-Item -ItemType Directory -Force -Path $data)
$env:TRYHARD_DATA = $data
$env:TRYHARD_KEYS_FILE = Join-Path $data 'fake-keys\ClientSettings.Sav'
$env:TRYHARD_LANG = 'en'
$script:Root = Split-Path $PSScriptRoot -Parent
$boot = [IO.File]::ReadAllText((Join-Path $script:Root 'TryhardSwitch.ps1'))
foreach ($f in 'Paths', 'Logger', 'Profile', 'Overlays', 'Decor', 'NowPlaying', 'MicState', 'NetDiag', 'Startup', 'Storage', 'NetChoice', 'Games', 'Modules', 'IniFile', 'FortniteRestore', 'ScreenMode', 'TryhardService', 'CrossLib', 'Share', 'CrossExtras', 'Macros', 'Performance', 'Optimize', 'Boost', 'BoostModules', 'SplitModules', 'Session', 'GameProfiles', 'History', 'Recovery', 'PadDrift', 'DriftFix', 'ExtraTools', 'Backup', 'Rainbow', 'Sensitivity') {
    $p = Join-Path $script:Root "src\core\$f.ps1"; if (-not (Test-Path -LiteralPath $p)) { $p = Join-Path $script:Root "src\v2\core\$f.ps1" }; if (Test-Path -LiteralPath $p) { . $p }
}
$script:App.IniPath = Join-Path $data 'fake-fortnite\GameUserSettings.ini'
$script:App.FortniteProc = 'fastconfig-fake-process-never-running'
[void](New-Item -ItemType Directory -Force -Path (Split-Path $script:App.IniPath))
[IO.File]::WriteAllText($script:App.IniPath, "[/Script/FortniteGame.FortGameUserSettings]`r`nbUseVSync=False`r`nResolutionSizeX=1920`r`nResolutionSizeY=1080`r`nFullscreenMode=0`r`n`r`n[ScalabilityGroups]`r`nsg.ViewDistanceQuality=3`r`nsg.ShadowQuality=3`r`n", (New-Object Text.UTF8Encoding $false))
. (Join-Path $script:Root 'src\native\Loader.ps1')
Import-Native
[Th]::LoadFonts((Join-Path $script:Root 'assets\fonts'))
Import-Store
foreach ($f in 'Product', 'NetPage', 'UiKit', 'Actions', 'MainWindow', 'Pages', 'SettingsPage', 'BackupPage', 'PresetEditorPage', 'PcCheckPage', 'SensitivityPage', 'CrosshairPage', 'OverlaysPage', 'OverlayEditorPage', 'SharePage', 'CrossExtrasPage', 'DecorPage', 'NowPlayingPage', 'MicPage', 'NetDiagPage', 'MacrosPage', 'PerfPage', 'StatsPage', 'OptimizePage', 'BoostPage', 'BoostModulePage', 'SplitModulePage', 'ControllerPage', 'SticksPage', 'ExtraToolsPage', 'QuickMenu', 'Hotkeys', 'SessionPage', 'GamesPage', 'HistoryPage', 'Streamer', 'FirstRun', 'ModulesPage', 'StartupSettings', 'LaunchPage') {
    $p = Join-Path $script:Root "src\app\$f.ps1"; if (-not (Test-Path -LiteralPath $p)) { $p = Join-Path $script:Root "src\v2\app\$f.ps1" }; if (Test-Path -LiteralPath $p) { . $p }
}
$script:Headless = $true

$script:FD = @{ Cur = @(1920, 1080, 144) }
$script:DisplayIO = @{
    Monitors = { @([pscustomobject]@{ Name = '\\.\DISPLAY1'; Primary = $true; Label = 'Fake monitor' }) }
    Modes    = { param($Dev) foreach ($m in @(@(1920, 1080, 144), @(1440, 1080, 144))) { [pscustomobject]@{ W = $m[0]; H = $m[1]; Hz = $m[2] } } }
    Current  = { param($Dev) $script:FD.Cur }
    Native   = { param($Dev) @(1920, 1080, 144) }
    Set      = { param($Dev, $W, $H, $Hz, $Fo) $script:FD.Cur = @($W, $H, 144); 0 }
    Restore  = { param($Dev) $script:FD.Cur = @(1920, 1080, 144); 0 }
    Gamma    = { param($Dev, $Bri, $Con, $Gam) $true }
    GammaDistance = { param($Dev) 0 }
}
$script:SysIO.Current = { $script:FD.Cur }
$script:SysIO.Native = { @(1920, 1080, 144) }
$script:SysIO.RestoreRes = { [void](& $script:DisplayIO.Restore '') }
$script:Reg = @{}
$script:StartupIO = @{
    GetRun = { param($Name) [string]$script:Reg[$Name] }; SetRun = { param($Name, $Value) $script:Reg[$Name] = $Value }; RemoveRun = { param($Name) $script:Reg.Remove($Name) }
    FolderDir = { Join-Path $data 'startup-folder' }; WriteLnk = { param($a, $b, $c, $d) }; ReadLnk = { param($a) $null }; Procs = { @() }
}
function Start-FortniteGame { $false }
function Stop-FortniteGame { }
function Start-RestoreWatcher { $true }
function Test-FortniteRunning { $false }
function Show-Toast([string]$Text, [int]$Kind = 0) { }
function Show-ModuleOsd { }
$script:GameSettleMs = 0; $script:AutoRevertSettleMs = 0

$script:Pass = 0; $script:Fail = 0
function T([string]$Name, $Cond) { if ($Cond) { $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor Green } else { $script:Fail++; Write-Host "  FAIL $Name" -ForegroundColor Red } }
function Section([string]$Name, [scriptblock]$Body) {
    try { . $Body } catch { $script:Fail++; Write-Host "  FAIL $Name : $($_.Exception.Message)  @ $($_.InvocationInfo.ScriptLineNumber) $($_.InvocationInfo.ScriptName)" -ForegroundColor Red }
}
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$utf8 = New-Object Text.UTF8Encoding $false
$procs = New-Object Collections.ArrayList

Section 'data.json' {
    $file = $script:App.DataFile
    $script:StoreReadTries = 2
    function Reset-Data { Remove-Item -Path (Join-Path $data 'data.json*') -Force -ErrorAction SilentlyContinue; Import-Store }
    Reset-Data
    Save-Preset (New-Profile -Name 'One'); Save-Preset (New-Profile -Name 'Two')
    T 'save: the previous version stays as data.json.bak, no .tmp left' ((Test-Path -LiteralPath "$file.bak") -and -not (Test-Path -LiteralPath "$file.tmp") -and [IO.File]::ReadAllText("$file.bak") -match '"One"' -and [IO.File]::ReadAllText("$file.bak") -notmatch '"Two"')
    Save-Store
    [IO.File]::WriteAllBytes($file, (New-Object byte[] 300)); Import-Store
    T 'damaged file (zeros): presets come back from the copy, the bad file is set aside' (@(Get-Presets).Count -eq 2 -and @(Get-ChildItem -LiteralPath $data -Filter 'data.json.corrupt*').Count -ge 1 -and [IO.File]::ReadAllText($file) -match '"Two"')
    [IO.File]::WriteAllText($file, 'null'); Import-Store
    T "a file holding 'null' is treated as damaged" (@(Get-Presets).Count -eq 2)
    Move-Item -LiteralPath $file -Destination "$file.tmp" -Force; Remove-Item -LiteralPath "$file.bak" -Force; Import-Store
    T 'save cut off (only data.json.tmp): read from it' (@(Get-Presets).Count -eq 2 -and (Test-Path -LiteralPath $file))
    Save-Store
    $good = [IO.File]::ReadAllText($file)
    $lock = [IO.File]::Open($file, 'Open', 'ReadWrite', 'None')
    try {
        Import-Store
        T 'locked file: flagged, presets read from the copy' ($script:StoreLocked -and @(Get-Presets).Count -eq 2)
        Save-Preset (New-Profile -Name 'Three')
    } finally { $lock.Dispose() }
    Save-Store
    T 'locked file: never written over, even after it is free again' ([IO.File]::ReadAllText($file) -ceq $good)
    Import-Store
    T 'locked file: read normally at the next load' (-not $script:StoreLocked -and @(Get-Presets).Count -eq 2)
    Remove-Item -LiteralPath "$file.bak" -Force -ErrorAction SilentlyContinue
    $lock = [IO.File]::Open($file, 'Open', 'ReadWrite', 'None')
    try { Import-Store } finally { $lock.Dispose() }
    T 'locked file with no copy: the good file survives the start' ([IO.File]::ReadAllText($file) -ceq $good)
    Import-Store
}

Section 'speed: identical saves, clean presets' {
    $file = $script:App.DataFile
    Remove-Item -Path (Join-Path $data 'data.json*'), (Join-Path $data 'profile-ok.txt') -Force -ErrorAction SilentlyContinue
    Import-Store
    Save-Preset (New-Profile -Name 'Fast A' -Gq 2); Save-Preset (New-Profile -Name 'Fast B' -Con 130)
    Save-Store   # first identical save: .bak catches up with data.json
    T 'identical save: data.json.bak equals data.json' ([IO.File]::ReadAllText("$file.bak") -ceq [IO.File]::ReadAllText($file))
    $t0 = (Get-Item -LiteralPath $file).LastWriteTimeUtc.Ticks; $b0 = (Get-Item -LiteralPath "$file.bak").LastWriteTimeUtc.Ticks; Start-Sleep -Milliseconds 30
    Save-Store; Save-Store
    T 'further identical saves write nothing' ((Get-Item -LiteralPath $file).LastWriteTimeUtc.Ticks -eq $t0 -and (Get-Item -LiteralPath "$file.bak").LastWriteTimeUtc.Ticks -eq $b0)
    $script:Store.settings | Add-Member -NotePropertyName speedProbe -NotePropertyValue 7 -Force; Save-Store
    T 'a real change is written' ([IO.File]::ReadAllText($file) -match '"speedProbe":7')
    [IO.File]::WriteAllText($file, 'damaged'); Save-Store
    T 'file changed behind our back: written again' ([IO.File]::ReadAllText($file) -match '"speedProbe":7')
    # presets known to be clean are used as they are; edited ones are cleaned again
    Import-Store
    $known = $script:ProfileOk.Known.Count
    T 'clean presets remembered (profile-ok.txt)' ($known -ge 2 -and (Test-Path -LiteralPath (Join-Path $data 'profile-ok.txt')))
    $j = [IO.File]::ReadAllText($file) | ConvertFrom-Json; $j.presets[1].con = 999; [IO.File]::WriteAllText($file, ($j | ConvertTo-Json -Depth 12 -Compress))
    Import-Store
    T 'a known clean preset loads as before' (@(Get-Presets | Where-Object { $_.name -eq 'Fast A' -and $_.gq -eq 2 }).Count -eq 1)
    T 'an edited preset is cleaned (contrast clamped)' (@(Get-Presets | Where-Object { $_.name -eq 'Fast B' -and $_.con -eq 200 }).Count -eq 1)
    Set-Content -LiteralPath (Join-Path $data 'profile-ok.txt') -Value 'another code signature' -Encoding ASCII
    Import-Store
    T 'cache of another code version is ignored' (@(Get-Presets).Count -eq 2 -and $script:ProfileOk.Known.Count -ge 1)
    T 'Limit-Int: integers clamp, text and doubles as before' ((Limit-Int 5 0 3 9) -eq 3 -and (Limit-Int -5 0 3 9) -eq 0 -and (Limit-Int '2' 0 3 9) -eq 2 -and (Limit-Int 2.6 0 3 9) -eq 3 -and (Limit-Int 'x' 0 3 9) -eq 9)
    Import-Store
}

Section 'startup values' {
    $script:Store.settings.startVersion = 'abc'
    [void](Sync-StartupEntry)
    T 'a hand-edited startVersion does not stop the entry sync' ($script:Store.settings.startVersion -eq 1)
}

Section 'launch lines' {
    $dir = Join-Path $data 'John Smith\Fast Config'
    [void](New-Item -ItemType Directory -Force -Path $dir)
    $probe = Join-Path $dir 'TryhardSwitch.ps1'
    [IO.File]::WriteAllText($probe, "param([switch]`$Reset, [string]`$Shots = '', [switch]`$Minimized, [switch]`$Silent)`r`n[IO.File]::WriteAllText((Join-Path `$PSScriptRoot 'ran.txt'), `"`$Reset|`$Minimized|`$Silent|`$Shots`")", $utf8)
    $ran = Join-Path $dir 'ran.txt'
    function Get-ArgsCode([string]$File) {
        $ast = [Management.Automation.Language.Parser]::ParseFile($File, [ref]$null, [ref]$null)
        $as = $ast.Find({ param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$a' -and $n.Right.Extent.Text -match "'-File'" }, $true)
        $st = @($as.Parent.Statements); $i = [Array]::IndexOf($st, $as)
        ($st[$i..($st.Count - 1)] | ForEach-Object { $_.Extent.Text } | Where-Object { $_ -notmatch '^(Start-Process|return)' -and $_ -notmatch 'Start-Process' }) -join "`n"
    }
    $app = $probe; $Minimized = $true
    . ([scriptblock]::Create((Get-ArgsCode (Join-Path $script:Root 'src\app\StartupWatcher.ps1'))))
    $p = Start-Process $ps -ArgumentList $a -WindowStyle Hidden -PassThru; [void]$p.WaitForExit(60000)
    T 'game watcher: starts the app from a folder with spaces' ((Test-Path -LiteralPath $ran) -and [IO.File]::ReadAllText($ran) -eq 'False|True|False|')
    Remove-Item -LiteralPath $ran -ErrorAction SilentlyContinue
    $code = (Get-ArgsCode (Join-Path $script:Root 'TryhardSwitch.ps1')).Replace('$PSCommandPath', '$probe')
    $Reset = $true; $Silent = $true; $Minimized = $false; $Lang = ''; $Shots = (Join-Path $dir 'my shots') + '\'
    . ([scriptblock]::Create($code))
    $p = Start-Process $ps -ArgumentList $a -WindowStyle Hidden -PassThru; [void]$p.WaitForExit(60000)
    T 'STA relaunch: script path, -Shots folder with spaces, -Silent' ((Test-Path -LiteralPath $ran) -and [IO.File]::ReadAllText($ran) -eq "True|False|True|$($Shots.TrimEnd('\'))")
    $line = (Get-StartupCommand 'game' $true 'C:\Users\John Smith\FastConfig').Line
    T 'Run key lines quote their paths' ($line -match '-File "C:\\Users\\John Smith\\FastConfig\\src\\app\\StartupWatcher.ps1" -Root "C:\\Users\\John Smith\\FastConfig"' -and (Get-StartupCommand 'login' $false 'C:\a b').Line -match '"C:\\a b\\TryhardSwitch.ps1"|^"[^"]+"')
}

Section 'downloaded DLL' {
    $dll = @(Get-ChildItem -LiteralPath $script:App.BinDir -Filter 'Tryhard.*.dll')[0]
    function Set-Mark([string]$f) { Set-Content -LiteralPath $f -Stream Zone.Identifier -Value "[ZoneTransfer]`r`nZoneId=3" }
    function Test-Mark([string]$f) { [bool](Get-Item -LiteralPath $f -Stream Zone.Identifier -ErrorAction SilentlyContinue) }

    $d2 = Join-Path $data 'marked'; [void](New-Item -ItemType Directory -Force -Path (Join-Path $d2 'bin'))
    $copy = Join-Path $d2 "bin\$($dll.Name)"; [IO.File]::WriteAllBytes($copy, [IO.File]::ReadAllBytes($dll.FullName)); Set-Mark $copy
    $q = { param($s) $s.Replace("'", "''") }
    $run = "`$ErrorActionPreference='Stop'; `$env:TRYHARD_DATA='$(& $q $d2)'; `$script:Root='$(& $q $script:Root)'; . (Join-Path `$script:Root 'src\core\Paths.ps1'); . (Join-Path `$script:Root 'src\core\Logger.ps1'); . (Join-Path `$script:Root 'src\native\Loader.ps1'); Import-Native; Write-Log INFO 'loaded'"
    $p = Start-Process $ps -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -STA -EncodedCommand ' + [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($run))) -WindowStyle Hidden -PassThru
    [void]$p.WaitForExit(120000)
    $log = [IO.File]::ReadAllText((Join-Path $d2 'app.log'))
    if ($log -match 'Cache natif inutilisable|Code natif compile') { Write-Host $log }
    T 'loader: a marked DLL is unblocked and used, nothing recompiled' ($log -match 'loaded' -and $log -notmatch 'Cache natif inutilisable|Code natif compile' -and -not (Test-Mark $copy))

    # FastConfig.exe (src\host\Host.cs), compiled with warnings as errors and called by reflection
    $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    $out = Join-Path $data 'hosttest.dll'
    $msg = & $csc /nologo /warnaserror+ /target:library "/out:$out" /r:System.dll /r:System.Windows.Forms.dll /r:System.Drawing.dll "/r:$([powershell].Assembly.Location)" (Join-Path $script:Root 'src\host\Host.cs') (Join-Path $script:Root 'src\ui\IntroShapes.cs')
    T "Host.cs compiles with warnings as errors $msg" ($LASTEXITCODE -eq 0)
    $type = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($out)).GetType('FastConfigHost')
    $bf = [Reflection.BindingFlags]'NonPublic,Static'
    $appDir = Join-Path $data 'zip'; [void](New-Item -ItemType Directory -Force -Path (Join-Path $appDir 'bin'))
    $src = Join-Path $appDir "bin\$($dll.Name)"; [IO.File]::WriteAllBytes($src, [IO.File]::ReadAllBytes($dll.FullName)); Set-Mark $src
    $type.GetField('appDir', $bf).SetValue($null, $appDir)
    $bin = Join-Path $data 'placed'; $dest = Join-Path $bin $dll.Name
    [void]$type.GetMethod('PlaceNativeDll', $bf).Invoke($null, [object[]]@([string]$bin))
    T 'host: the DLL placed from a downloaded zip carries no mark' ((Test-Path -LiteralPath $dest) -and -not (Test-Mark $dest) -and (Get-Item -LiteralPath $dest).Length -eq $dll.Length)
    Set-Mark $dest
    [void]$type.GetMethod('PlaceNativeDll', $bf).Invoke($null, [object[]]@([string]$bin))
    T 'host: a DLL left marked by an older version is unblocked' (-not (Test-Mark $dest))
    T 'host: second-launch event names match the app' ($type.GetMethod('ShowSignalName', $bf).Invoke($null, [object[]]@([string]$script:App.DataDir)) -ceq (Get-ShowSignalName))
    $m = $type.GetMethod('CrashMessage', $bf)
    T 'crash box: says the screen is back only when something was restored' ($m.Invoke($null, [object[]]@('app')) -match 'put back to normal' -and $m.Invoke($null, [object[]]@('')) -notmatch 'put back' -and $m.Invoke($null, [object[]]@('')) -match 'Emergency reset')
}

Section 'second launch' {
    $name = Get-ShowSignalName
    T 'second launch: nobody listening, no answer' (-not [ShowSignal]::Ask($name, 100))
    $c = New-Object Windows.Forms.Control; $null = $c.Handle
    $script:Shows = 0
    [ShowSignal]::Listen($name, $c, [Func[bool]] { $script:Shows++; return ($script:Shows -eq 1) })
    function Ask-Running {
        $other = [powershell]::Create().AddScript('param($n) [ShowSignal]::Ask($n, 1500)').AddArgument($name)
        $h = $other.BeginInvoke()
        while (-not $h.IsCompleted) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 10 }
        $r = [bool]($other.EndInvoke($h))[0]; $other.Dispose(); return $r
    }
    T 'second launch: the running one shows its window (on its own thread) and answers' ((Ask-Running) -and $script:Shows -eq 1)
    T 'second launch: one that is quitting does not answer' ((-not (Ask-Running)) -and $script:Shows -eq 2)
    [ShowSignal]::Stop(); $c.Dispose()
}

Section 'stop the running app' {
    $name = 'Local\FastConfigTest.' + [guid]::NewGuid().ToString('N')
    $child = Join-Path $data 'stand-in.ps1'
    [IO.File]::WriteAllText($child, @'
param([string]$Mutex, [string]$Event, [string]$Dir, [string]$Mode)
$new = $false; $m = New-Object Threading.Mutex($true, $Mutex, [ref]$new)
$e = New-Object Threading.EventWaitHandle($false, [Threading.EventResetMode]::ManualReset, $Event)
if ($Mode -ne 'unmarked') { [IO.File]::WriteAllText((Join-Path $Dir 'running.lock'), "$PID $((Get-Date).ToString('o'))") }
[IO.File]::WriteAllText((Join-Path $Dir 'ready.txt'), 'ok')
if ($Mode -eq 'answers') { [void]$e.WaitOne(60000); $m.ReleaseMutex(); $m.Dispose(); [IO.File]::WriteAllText((Join-Path $Dir 'asked.txt'), 'ok') } else { Start-Sleep -Seconds 60 }
'@, $utf8)
    function Start-StandIn([string]$Mode) {
        Remove-Item -LiteralPath (Join-Path $data 'ready.txt'), (Join-Path $data 'running.lock') -Force -ErrorAction SilentlyContinue
        $p = Start-Process $ps -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "{0}" -Mutex "{1}" -Event "{2}" -Dir "{3}" -Mode {4}' -f $child, $name, (Get-ResetEventName), $data, $Mode) -WindowStyle Hidden -PassThru
        [void]$procs.Add($p)
        for ($i = 0; $i -lt 300 -and -not (Test-Path -LiteralPath (Join-Path $data 'ready.txt')); $i++) { Start-Sleep -Milliseconds 100 }
        return $p
    }
    T 'reset: nothing running is left alone' ((Stop-RunningApp -MutexName $name) -eq 'none')
    $p = Start-StandIn 'answers'
    T 'reset: a running app is asked to close and does' ((Stop-RunningApp -MutexName $name) -eq 'closed' -and (Test-Path -LiteralPath (Join-Path $data 'asked.txt')))
    $p = Start-StandIn 'hung'
    T 'reset: one that does not answer is stopped' ((Stop-RunningApp -TimeoutMs 700 -MutexName $name) -eq 'stopped' -and $p.HasExited)
    $p = Start-StandIn 'unmarked'
    T 'reset: a process it cannot identify is never killed, and that is reported' ((Stop-RunningApp -TimeoutMs 500 -MutexName $name) -eq 'running' -and -not $p.HasExited)
    $p.Kill()
    T 'reset: the app is stopped before data.json is read' ($boot.IndexOf('$stopped = if ($Reset) { Stop-RunningApp }') -gt 0 -and $boot.IndexOf('$stopped = if ($Reset) { Stop-RunningApp }') -lt $boot.IndexOf("`nImport-Store"))
    T 'reset: -Silent shows no box, the silent uninstaller passes it' ($boot -match 'if \(\$Silent\) \{ return \}' -and [IO.File]::ReadAllText((Join-Path $script:Root 'installer\Setup.cs')) -match 'Env\.Silent\) psArgs \+= " -Silent"')
}

Section 'window closing' {
    Initialize-ProductSettings
    Initialize-GameProfiles
    Save-Preset (New-Profile -Name 'Alpha' -Res '1440x1080' -MScreen $true -MGfx $true)
    Initialize-ReorgSettings
    $script:Cur = ConvertTo-Profile (@(Get-Presets | Where-Object { $_.name -eq 'Alpha' })[0])
    $script:Cur.mScreen = $true; $script:Cur.mStretch = $true; $script:Cur.mGfx = $true; $script:Cur.mCross = $false
    $script:Store.working = $script:Cur
    Build-MainWindow
    $f = $script:Form
    $script:Asked = 0
    function Request-Close { $script:Asked++ }
    $f.Show(); [Windows.Forms.Application]::DoEvents()
    Add-Type -Namespace FcTest -Name Win -MemberDefinition '[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern System.IntPtr SendMessage(System.IntPtr h, int msg, System.IntPtr w, System.IntPtr l);'
    function Turn-On { Invoke-UiActivate -Quiet; [bool]$script:Store.state.active -and $script:FD.Cur[0] -eq 1440 }
    function Test-Normal { -not $script:Store.state.active -and $script:FD.Cur[0] -eq 1920 -and [IO.File]::ReadAllText($script:App.IniPath) -match 'ResolutionSizeX=1920' -and [IO.File]::ReadAllText($script:App.DataFile) -match '"state":\{"active":false' }
    # an automatic return with Fortnite's 'Activate when it starts' on: screen and state back, its settings file kept for next time
    function Test-NormalKept { -not $script:Store.state.active -and $script:FD.Cur[0] -eq 1920 -and (Test-GameKeepWanted) -and (Test-GameKeptFlag) -and [IO.File]::ReadAllText($script:App.IniPath) -match 'ResolutionSizeX=1440' -and [IO.File]::ReadAllText($script:App.DataFile) -match '"state":\{"active":false' }

    $f.Close(); [Windows.Forms.Application]::DoEvents()
    T 'close button: refused by the window, handled by Request-Close (tray or quit)' (-not $f.IsDisposed -and $script:Asked -eq 1)

    T 'setup: active on the fake screen' (Turn-On)
    Set-RunMarker
    $res = [FcTest.Win]::SendMessage($f.Handle, 0x11, [IntPtr]::Zero, [IntPtr]::Zero)   # WM_QUERYENDSESSION to our own window
    T 'Windows shutting down: not refused' ($res -eq [IntPtr]1)
    T 'Windows shutting down: screen and saved state back to normal, Fortnite file kept (auto mode), run marker gone' ((Test-NormalKept) -and -not (Test-UncleanExit))
    T 'Windows shutting down: nothing torn down (a cancelled shutdown leaves the app working)' (-not $script:Quitting -and -not $f.IsDisposed)

    Set-RunMarker; $script:Busy = $true
    $res = [FcTest.Win]::SendMessage($f.Handle, 0x11, [IntPtr]::Zero, [IntPtr]::Zero)
    $script:Busy = $false
    T 'Windows shutting down mid-change: still not refused, the run marker stays' ($res -eq [IntPtr]1 -and (Test-UncleanExit))

    # emergency reset request received by the app
    [void](Turn-On)
    $script:ResetRequest = New-ResetRequestEvent
    T 'emergency reset listener: quiet while nothing is asked' (-not (Step-EmergencyResetRequest) -and $script:Store.state.active)
    [void]$script:ResetRequest.Set()
    T 'emergency reset request: back to normal and the app quits' ((Step-EmergencyResetRequest) -and $script:Quitting -and (Test-Normal) -and $f.IsDisposed)
    $script:ResetRequest.Dispose(); $script:ResetRequest = $null

    # Task Manager and the other reasons that are not the user's click
    $script:Quitting = $false
    $script:Form = New-Object HeadlessForm
    [void](Turn-On)
    Set-RunMarker
    Invoke-ForcedClose ([Windows.Forms.CloseReason]::TaskManagerClosing)
    T 'Task Manager close: screen restored, Fortnite file kept (auto mode), full quit, no dialog' ((Test-NormalKept) -and $script:Quitting -and -not (Test-UncleanExit))
}

Section 'build into a folder with [ ]' {
    $out = Join-Path $data 'build [1]\FastConfig'
    $log = Join-Path $data 'build.log'
    $p = Start-Process $ps -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "{0}" -OutDir "{1}" -NoZip' -f (Join-Path $script:Root 'tools\Build-Exe.ps1'), $out) -WindowStyle Hidden -PassThru -RedirectStandardOutput $log -RedirectStandardError "$log.err"
    $null = $p.Handle
    [void]$p.WaitForExit(240000)
    T 'Build-Exe: both programs, the app and the DLL in a [ ] folder' ($p.ExitCode -eq 0 -and (Test-Path -LiteralPath (Join-Path $out 'FastConfig.exe')) -and (Test-Path -LiteralPath (Join-Path $out 'FastConfig - Emergency reset.exe')) -and @(Get-ChildItem -LiteralPath (Join-Path $out 'bin') -Filter 'Tryhard.*.dll').Count -eq 1)
}

foreach ($p in $procs) { try { if (-not $p.HasExited) { $p.Kill() } } catch { } }
Start-Sleep -Milliseconds 300
Remove-Item -LiteralPath $data -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "final fix tests: $script:Pass passed, $script:Fail failed"
exit $(if ($script:Fail) { 1 } else { 0 })
