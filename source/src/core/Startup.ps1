# Start with Windows (per user, no admin, nothing installed system-wide).
#   settings.startWithWindows  FastConfig starts when you sign in to Windows
#   settings.startMinimized    ... and goes straight to the tray (flag -Minimized; nothing is applied on startup)
#   settings.startOnGame       instead of starting at sign-in, a tiny hidden watcher (src\app\StartupWatcher.ps1) starts FastConfig
#                              when your game starts (2 s cache; uses the game list of Games.ps1 when it is there). Wins over
#                              startWithWindows when both are on (the page turns the other one off).
#   settings.startMethod       run (HKCU\...\Run, default) | folder (a shortcut in the Startup folder of this user)
#   settings.startVersion      1 once an entry that already existed (older version) was adopted into the settings
#   settings.startMode         off | login | game: THE choice (WP6). startWithWindows / startOnGame are kept in step with it (older code,
#                              tests and Initialize-ReorgSettings read them); when startMode is missing the two switches decide.
#   The run / folder choice is automatic: the registry entry first, the Startup folder when the registry refuses (startMethod records it).
# Mode = login | game | off. The entry on disk is rewritten at app start when it differs (app moved, backup imported).
# Every registry / file access goes through $script:StartupIO so the tests never touch the real Run key or Startup folder.

$script:StartupValueName = 'TryhardSwitch'
$script:StartupRunKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$script:StartupIO = @{
    GetRun    = { param($Name) try { [string](Get-ItemProperty -Path $script:StartupRunKey -Name $Name -ErrorAction Stop).$Name } catch { '' } }
    SetRun    = { param($Name, $Value) if (-not (Test-Path -LiteralPath $script:StartupRunKey)) { New-Item -Path $script:StartupRunKey -Force | Out-Null }; Set-ItemProperty -Path $script:StartupRunKey -Name $Name -Value $Value }
    RemoveRun = { param($Name) Remove-ItemProperty -Path $script:StartupRunKey -Name $Name -ErrorAction SilentlyContinue }
    FolderDir = { [Environment]::GetFolderPath('Startup') }
    WriteLnk  = { param($Path, $Target, $Arguments, $WorkDir) $sh = New-Object -ComObject WScript.Shell; $l = $sh.CreateShortcut($Path); $l.TargetPath = $Target; $l.Arguments = $Arguments; $l.WorkingDirectory = $WorkDir; $l.WindowStyle = 7; $l.Save() }
    ReadLnk   = { param($Path) try { $sh = New-Object -ComObject WScript.Shell; $l = $sh.CreateShortcut($Path); [pscustomobject]@{ Target = $l.TargetPath; Arguments = $l.Arguments } } catch { $null } }
}

function Get-StartupSettings {
    $s = $script:Store.settings
    $b = { param($n, $d) $p = $s.PSObject.Properties[$n]; if ($p -and $p.Value -is [bool]) { [bool]$p.Value } else { $d } }
    $m = [string]$(if ($s.PSObject.Properties['startMethod']) { $s.startMethod } else { 'run' }); if ($m -notin 'run', 'folder') { $m = 'run' }
    $login = (& $b 'startWithWindows' $false); $game = (& $b 'startOnGame' $false)
    $sm = $s.PSObject.Properties['startMode']
    if ($sm -and $sm.Value -is [string] -and @('off', 'login', 'game') -ccontains $sm.Value) { $login = ($sm.Value -eq 'login'); $game = ($sm.Value -eq 'game') }
    [pscustomobject]@{ Login = $login; Minimized = (& $b 'startMinimized' $true); Game = $game; Method = $m }
}
# Stores the mode in startMode AND in the two older switches (they stay equal).
function Set-StartupModeFields($S, [string]$Mode) {
    if (@('off', 'login', 'game') -cnotcontains $Mode) { $Mode = 'off' }
    $S | Add-Member -NotePropertyName startMode -NotePropertyValue $Mode -Force
    $S | Add-Member -NotePropertyName startWithWindows -NotePropertyValue ($Mode -eq 'login') -Force
    $S | Add-Member -NotePropertyName startOnGame -NotePropertyValue ($Mode -eq 'game') -Force
}
function Get-StartupMode($S) { if ($S.Game) { 'game' } elseif ($S.Login) { 'login' } else { 'off' } }

# { Exe; Args } the entry runs
function Get-StartupCommand([string]$Mode, [bool]$Minimized, [string]$Root) {
    $exe = 'powershell.exe'
    $base = '-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File'
    if ($Mode -eq 'game') { $a = '{0} "{1}" -Root "{2}"{3}' -f $base, (Join-Path $Root 'src\app\StartupWatcher.ps1'), $Root, $(if ($Minimized) { ' -Minimized' } else { '' }) }   # i18n-ok (command line)
    elseif ($env:FASTCONFIG_EXE -and (Test-Path -LiteralPath $env:FASTCONFIG_EXE)) {   # started by FastConfig.exe (src\host\Host.cs)
        $e = '"{0}"{1}' -f $env:FASTCONFIG_EXE, $(if ($Minimized) { ' -Minimized' } else { '' })
        return [pscustomobject]@{ Exe = $env:FASTCONFIG_EXE; Args = $(if ($Minimized) { '-Minimized' } else { '' }); Line = $e }
    }
    else { $a = '{0} "{1}"{2}' -f $base, (Join-Path $Root 'TryhardSwitch.ps1'), $(if ($Minimized) { ' -Minimized' } else { '' }) }
    [pscustomobject]@{ Exe = $exe; Args = $a; Line = "$exe $a" }
}
function Get-StartupLnkPath { Join-Path (& $script:StartupIO.FolderDir) 'FastConfig.lnk' }

# What is on disk now: { Mode login|game|off; Method run|folder|''; Line }
function Get-StartupEntry {
    $line = [string](& $script:StartupIO.GetRun $script:StartupValueName)
    if ($line) { return [pscustomobject]@{ Mode = $(if ($line -match 'StartupWatcher\.ps1') { 'game' } else { 'login' }); Method = 'run'; Line = $line } }
    $lnk = Get-StartupLnkPath
    $r = $null; if (Test-Path -LiteralPath $lnk) { $r = & $script:StartupIO.ReadLnk $lnk }
    if ($r) { $l = "$($r.Target) $($r.Arguments)"; return [pscustomobject]@{ Mode = $(if ($l -match 'StartupWatcher\.ps1') { 'game' } else { 'login' }); Method = 'folder'; Line = $l } }
    return [pscustomobject]@{ Mode = 'off'; Method = ''; Line = '' }
}
function Test-StartupEntryOn { (Get-StartupEntry).Mode -ne 'off' }

# The "when a game starts" watcher now, not only at the next sign-in. The two actions exist only in the real app
# (Enable-StartupWatcherControl, TryhardSwitch.ps1): tests and -Shots never start or stop a process.
function Stop-StartupWatcher { if ($script:StartupIO.StopWatcher) { try { & $script:StartupIO.StopWatcher } catch { Write-Log WARN "Startup watcher stop: $($_.Exception.Message)" } } }
function Start-StartupWatcher($S, [string]$Root) {
    if ($script:StartupIO.StartWatcher) { try { & $script:StartupIO.StartWatcher (Get-StartupCommand 'game' $S.Minimized $Root) } catch { Write-Log WARN "Startup watcher start: $($_.Exception.Message)" } }
}
function Test-StartupWatcherLine([string]$CommandLine) { [bool]($CommandLine -match '(?i)-File\s+"[^"]*\\src\\app\\StartupWatcher\.ps1"') }
function Enable-StartupWatcherControl {
    $script:StartupIO.StopWatcher = {
        foreach ($p in @(Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" -ErrorAction SilentlyContinue)) {
            if ($p.ProcessId -ne $PID -and (Test-StartupWatcherLine ([string]$p.CommandLine))) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
        }
    }
    # a second one exits by itself (mutex in StartupWatcher.ps1)
    $script:StartupIO.StartWatcher = { param($C) Start-Process -FilePath $C.Exe -ArgumentList $C.Args -WindowStyle Hidden }
}

function Remove-StartupEntry {
    & $script:StartupIO.RemoveRun $script:StartupValueName
    $lnk = Get-StartupLnkPath; if (Test-Path -LiteralPath $lnk) { Remove-Item -LiteralPath $lnk -Force -ErrorAction SilentlyContinue }
}
# Writes (or removes) the entry for the settings. Returns { Ok; Message }. The registry entry is tried first; when it cannot be written
# (policy, locked key) the Startup folder shortcut is used and remembered in startMethod. No switch for it: the player never sees it.
function Write-StartupEntry($S, [string]$Root) {
    try {
        $mode = Get-StartupMode $S
        Remove-StartupEntry
        Stop-StartupWatcher   # mode off / login, or the app moved: the old watcher ends now
        if ($mode -eq 'off') { return [pscustomobject]@{ Ok = $true; Message = (Tx 'FastConfig will not start with Windows.') } }
        $c = Get-StartupCommand $mode $S.Minimized $Root
        $method = $S.Method
        if ($method -ne 'folder') {
            try { & $script:StartupIO.SetRun $script:StartupValueName $c.Line }
            catch { Write-Log WARN "Startup: registry entry refused ($($_.Exception.Message)), using the Startup folder"; $method = 'folder' }
        }
        if ($method -eq 'folder') {
            $dir = & $script:StartupIO.FolderDir; if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
            & $script:StartupIO.WriteLnk (Get-StartupLnkPath) $c.Exe $c.Args $Root
        }
        if ($method -ne $S.Method -and $script:Store -and $script:Store.settings) { $script:Store.settings | Add-Member -NotePropertyName startMethod -NotePropertyValue $method -Force; Save-Store }
        if ($mode -eq 'game') { Start-StartupWatcher $S $Root }
        $msg = if ($mode -eq 'game') { Tx 'FastConfig will start when your game starts.' } elseif ($S.Minimized) { Tx 'FastConfig will start with Windows, in the tray.' } else { Tx 'FastConfig will start with Windows.' }
        return [pscustomobject]@{ Ok = $true; Message = $msg }
    } catch { Write-Log ERROR "Startup entry: $($_.Exception.Message)"; return [pscustomobject]@{ Ok = $false; Message = (Tx 'Couldn''t change the Windows startup entry. Details in the log.') } }
}
# Stores the options and writes the entry. Login and Game exclude each other (the one just turned on wins).
function Set-StartupOptions([hashtable]$Change, [string]$Root = '') {
    if (-not $Root) { $Root = $script:Root }
    $s = $script:Store.settings
    foreach ($k in 'startWithWindows', 'startMinimized', 'startOnGame') { if (-not $s.PSObject.Properties[$k] -or $s.$k -isnot [bool]) { $s | Add-Member -NotePropertyName $k -NotePropertyValue $(if ($k -eq 'startMinimized') { $true } else { $false }) -Force } }
    if (-not $s.PSObject.Properties['startMethod'] -or $s.startMethod -notin 'run', 'folder') { $s | Add-Member -NotePropertyName startMethod -NotePropertyValue 'run' -Force }
    $cs = Get-StartupSettings; $s.startWithWindows = [bool]$cs.Login; $s.startOnGame = [bool]$cs.Game   # startMode (when there) decides; the two switches follow it
    foreach ($k in @($Change.Keys)) { if ($k -eq 'startMode') { continue } elseif ($k -eq 'startMethod') { if ($Change[$k] -in 'run', 'folder') { $s.startMethod = $Change[$k] } } else { $s.$k = [bool]$Change[$k] } }
    if ($Change.ContainsKey('startOnGame') -and $s.startOnGame) { $s.startWithWindows = $false }
    if ($Change.ContainsKey('startWithWindows') -and $s.startWithWindows) { $s.startOnGame = $false }
    if ($Change.ContainsKey('startMode') -and $Change['startMode'] -in 'off', 'login', 'game') { Set-StartupModeFields $s ([string]$Change['startMode']) }
    else { Set-StartupModeFields $s $(if ($s.startOnGame) { 'game' } elseif ($s.startWithWindows) { 'login' } else { 'off' }) }
    Save-Store
    return (Write-StartupEntry (Get-StartupSettings) $Root)
}
# App start: adopt an entry made by an older version once; then repair the entry when it differs from the settings (never headless).
function Sync-StartupEntry([string]$Root = '') {
    if (-not $Root) { $Root = $script:Root }
    $s = $script:Store.settings
    $ver = if ($s.PSObject.Properties['startVersion']) { Limit-Int $s.startVersion 0 99 0 } else { 0 }
    $e = Get-StartupEntry
    if ($ver -lt 1) {
        if ($e.Mode -ne 'off' -and -not (Get-StartupSettings).Login -and -not (Get-StartupSettings).Game) {
            Set-StartupModeFields $s $e.Mode
            $s | Add-Member -NotePropertyName startMinimized -NotePropertyValue ($e.Line -match '-Minimized') -Force
            $s | Add-Member -NotePropertyName startMethod -NotePropertyValue $(if ($e.Method) { $e.Method } else { 'run' }) -Force
        }
        $s | Add-Member -NotePropertyName startVersion -NotePropertyValue 1 -Force
        Save-Store
    }
    $S = Get-StartupSettings; $want = Get-StartupMode $S
    $cmd = if ($want -ne 'off') { (Get-StartupCommand $want $S.Minimized $Root).Line } else { '' }
    $same = ($e.Mode -eq $want) -and ($want -eq 'off' -or (($e.Line -replace '\s+', ' ') -eq ($cmd -replace '\s+', ' ') -and $e.Method -eq $S.Method))
    if ($same) { if ($want -eq 'game') { Start-StartupWatcher $S $Root }; return $false }
    return [bool](Write-StartupEntry $S $Root).Ok
}
# Uninstall / remove my data: no entry is left.
function Clear-StartupEntry { try { Remove-StartupEntry } catch { }; Stop-StartupWatcher }

# ---------- game list for the watcher / "launch when the game starts" ----------
# Process names (no .exe) of the games the player picked: Games.ps1 when loaded, else read from data.json, else Fortnite.
function Get-StartupGameExes([string]$DataFile = '') {
    if (-not $DataFile -and (Get-Command Get-SelectedGameIds -ErrorAction SilentlyContinue) -and $script:Store) {
        $l = New-Object Collections.Generic.List[string]
        foreach ($id in @(Get-SelectedGameIds)) { $i = Get-GameInfo $id; if ($i) { foreach ($e in @($i.Exes)) { $n = ([string]$e -replace '(?i)\.exe$', ''); if ($n -and -not $l.Contains($n)) { $l.Add($n) } } } }
        if ($l.Count) { return $l.ToArray() }
    }
    $l = New-Object Collections.Generic.List[string]
    try {
        if (-not $DataFile) { $dr = if ($env:TRYHARD_DATA) { $env:TRYHARD_DATA } else { Join-Path $env:APPDATA 'TryhardSwitch' }; $DataFile = Join-Path $dr 'data.json' }
        if (Test-Path -LiteralPath $DataFile) {
            $j = [IO.File]::ReadAllText($DataFile) | ConvertFrom-Json
            foreach ($g in @($j.settings.games)) {
                if ($g -is [string] -and $g -match '\Aexe:([A-Za-z0-9._ -]{1,64})\z') { $n = ($Matches[1] -replace '(?i)\.exe$', ''); if ($n -and -not $l.Contains($n)) { $l.Add($n) } }
                elseif ($g -eq 'fortnite' -and -not $l.Contains('FortniteClient-Win64-Shipping')) { $l.Add('FortniteClient-Win64-Shipping') }
            }
        }
    } catch { }
    if (-not $l.Count) { $l.Add('FortniteClient-Win64-Shipping') }
    return $l.ToArray()
}
# Is one of the names running? 2 s cache of the process list (the watcher and the app both use it).
$script:StartupProcCache = @{ At = [long]0; Set = $null }
$script:StartupIO.Procs = { try { @([Diagnostics.Process]::GetProcesses() | ForEach-Object { $_.ProcessName }) } catch { @() } }
function Test-StartupGameRunning([string[]]$Names, [long]$NowTicks = 0) {
    if (-not $NowTicks) { $NowTicks = [DateTime]::UtcNow.Ticks }
    $c = $script:StartupProcCache
    if (-not $c.Set -or ($NowTicks - $c.At) -gt [long]20000000) {
        $set = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        foreach ($n in @(& $script:StartupIO.Procs)) { [void]$set.Add([string]$n) }
        $c.Set = $set; $c.At = $NowTicks
    }
    foreach ($n in @($Names)) { if ($n -and $c.Set.Contains(([string]$n -replace '(?i)\.exe$', ''))) { return $true } }
    return $false
}
# The watcher's decision (pure): launch when a game is running, FastConfig is not, and this run of the game was not handled yet.
# Returns @{ Launch; Handled } for the next call.
function Step-StartupWatch([bool]$GameRunning, [bool]$AppRunning, [bool]$Handled) {
    if (-not $GameRunning) { return @{ Launch = $false; Handled = $false } }
    if ($AppRunning) { return @{ Launch = $false; Handled = $true } }
    if ($Handled) { return @{ Launch = $false; Handled = $true } }
    return @{ Launch = $true; Handled = $true }
}
