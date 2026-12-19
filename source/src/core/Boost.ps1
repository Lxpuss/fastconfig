# PC boost and PC check (logic only; UI: src\app\BoostPage.ps1 = Build-PcBoostPanel, src\app\PcCheckPage.ps1 = Build-PcCheckPage).
#
# Boost: Windows settings changed WHILE PLAYING (Tryhard mode on, or the target app running) and put back afterwards:
#   cpuMin   Keep CPU clocks up       power plan value "Minimum processor state" = 100 % (on mains power, current plan)
#   cores    Wake all CPU cores       power plan value "Processor performance core parking min cores" = 100 %
#   usb      USB power saving off     power plan value "USB selective suspend" = disabled (on mains power)
#   pointer  No mouse acceleration    "Enhance pointer precision" off, in memory only (a sign-out brings it back anyway)
#   gameMode Game Mode on             HKCU GameBar\AutoGameModeEnabled = 1
#   capture  Background recording off HKCU GameDVR\HistoricalCaptureEnabled = 0
#   updates  Pause Windows Update     stops the wuauserv + DoSvc services if they run (admin), started again after
#   index    Pause search indexing    stops the WSearch service if it runs (admin), started again after
# Every value is written to boost.json (data folder) BEFORE it is changed; it is restored from there on Back to normal,
# when the game closes, when FastConfig quits, after a crash (Stop-PerfSession at the next start) and by the emergency
# reset. A value the user changed in the meantime is left alone. Nothing here needs a restart.
#
# Looked at and NOT offered (placebo on Windows 10 2004+ / 11, or not reversible without a restart):
#   CPU affinity / "keep the game off CPU 0"   the scheduler already spreads threads; pinning usually costs FPS
#   timer resolution request                   since Windows 10 2004 a request only affects the process that makes it
#   standby list / RAM trim                    undocumented API, admin, Windows refills the cache anyway
#   visual effects / animations off            no effect once the game covers the screen
#   Nagle / TCP ack (TcpAckFrequency...)       admin + adapter restart, and games use UDP (Fortnite does)
#   pausing Windows Update by registry         undocumented keys; stopping the service is the reversible way
#   fullscreen optimizations switch            mixed results, often worse with DX12 flip model: shown as info only
#   hardware-accelerated GPU scheduling        needs a restart: shown as info only
#
# Scan ("What slows me down"): read-only look at the PC with a fix button where a safe fix exists.
# Cleanup: temp files older than a day + graphics driver shader caches, size shown before anything is deleted.
#
# Every system access goes through $script:BoostIO (scriptblocks): the tests replace them. Nothing acts while
# $script:Headless is set (-Shots, click harness).

$script:BoostState = $null
$script:BoostTried = @{}
$script:BoostRetryAt = @{}
$script:BoostHold = $false
$script:BoostOn = $false
$script:BoostReport = ''
$script:BoostAdminNote = 'Needs FastConfig started as administrator.'   # i18n: keys

$script:BoostSubCpu = '54533251-82be-4824-96c1-47b60b740d00'
$script:BoostSubUsb = '2a737441-1930-4402-8d77-b2bebba308a3'
$script:BoostDvrKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR'
$script:BoostBarKey = 'HKCU:\Software\Microsoft\GameBar'
$script:BoostGfxKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'
$script:BoostLayersKey = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'

# Labels stay English here and are translated where shown (Tx $t.Label).
$script:BoostTweakWords = @('Keep CPU clocks up', 'Wake all CPU cores', 'No mouse acceleration', 'USB power saving off', 'Game Mode on', 'Background recording off', 'Pause Windows Update', 'Pause search indexing')   # i18n: keys
# Order = order on the page. Rec = part of "Recommended" (safe, no downside while playing).
$script:BoostTweaks = [ordered]@{
    cpuMin   = @{ Setting = 'boostCpuMin'; Kind = 'power'; Label = 'Keep CPU clocks up'; Sub = $script:BoostSubCpu; Name = '893dee8e-2bef-41e0-89c6-b55d0929964c'; Want = 100; Rec = $true; Admin = $false }   # i18n-ok
    cores    = @{ Setting = 'boostCores'; Kind = 'power'; Label = 'Wake all CPU cores'; Sub = $script:BoostSubCpu; Name = '0cc5b647-c1df-4637-891a-dec35c318583'; Want = 100; Rec = $true; Admin = $false }   # i18n-ok
    pointer  = @{ Setting = 'boostPointer'; Kind = 'mouse'; Label = 'No mouse acceleration'; Rec = $false; Admin = $false }   # i18n-ok
    usb      = @{ Setting = 'boostUsb'; Kind = 'power'; Label = 'USB power saving off'; Sub = $script:BoostSubUsb; Name = '48e6b7a6-50f5-4782-a5d4-53bb8f07e226'; Want = 0; Rec = $false; Admin = $false }   # i18n-ok
    gameMode = @{ Setting = 'boostGameMode'; Kind = 'reg'; Label = 'Game Mode on'; Key = $script:BoostBarKey; Value = 'AutoGameModeEnabled'; Want = 1; Rec = $true; Admin = $false }   # i18n-ok
    capture  = @{ Setting = 'boostCapture'; Kind = 'reg'; Label = 'Background recording off'; Key = $script:BoostDvrKey; Value = 'HistoricalCaptureEnabled'; Want = 0; Rec = $true; Admin = $false }   # i18n-ok
    updates  = @{ Setting = 'boostUpdates'; Kind = 'svc'; Label = 'Pause Windows Update'; Services = @('wuauserv', 'DoSvc'); Rec = $false; Admin = $true }   # i18n-ok
    index    = @{ Setting = 'boostIndex'; Kind = 'svc'; Label = 'Pause search indexing'; Services = @('WSearch'); Rec = $false; Admin = $true }   # i18n-ok
}

# Test sandbox: a test run (TRYHARD_DATA set, no TRYHARD_REAL_DISPLAY=1) never writes the real registry, power plan, mouse or services.
function Test-BoostSandboxed { [bool]($env:TRYHARD_DATA -and $env:TRYHARD_REAL_DISPLAY -ne '1') }

$script:BoostIO = @{
    IsAdmin     = { Test-IsAdmin }
    Now         = { Get-Date }
    RegRead     = { param($Key, $Name) try { (Get-ItemProperty -LiteralPath $Key -Name $Name -ErrorAction Stop).$Name } catch { $null } }
    RegWrite    = { param($Key, $Name, $Value) if (Test-BoostSandboxed) { return }; if (-not (Test-Path -LiteralPath $Key)) { [void](New-Item -Path $Key -Force) }; [void](New-ItemProperty -LiteralPath $Key -Name $Name -Value ([int]$Value) -PropertyType DWord -Force) }
    RegDelete   = { param($Key, $Name) if (Test-BoostSandboxed) { return }; Remove-ItemProperty -LiteralPath $Key -Name $Name -ErrorAction Stop }
    RegNames    = { param($Key) try { @((Get-Item -LiteralPath $Key -ErrorAction Stop).GetValueNames()) } catch { @() } }
    PowerActive = { (powercfg /getactivescheme) -join "`n" }
    PowerQuery  = { param($Scheme, $Sub, $Setting) (powercfg /query $Scheme $Sub $Setting) -join "`n" }
    PowerSetAc  = { param($Scheme, $Sub, $Setting, [int]$Value) if (Test-BoostSandboxed) { return $false }; $null = powercfg /setacvalueindex $Scheme $Sub $Setting $Value; ($LASTEXITCODE -eq 0) }
    PowerApply  = { param($Scheme) if (Test-BoostSandboxed) { return $false }; $null = powercfg /setactive $Scheme; ($LASTEXITCODE -eq 0) }
    MouseGet    = { if ('BoostNative' -as [type]) { $v = [BoostNative]::GetMouse(); if ($v) { , @([int]$v[0], [int]$v[1], [int]$v[2]) } } }
    MouseSet    = { param([int]$T1, [int]$T2, [int]$Accel) if (Test-BoostSandboxed) { return $false }; if ('BoostNative' -as [type]) { [bool][BoostNative]::SetMouse($T1, $T2, $Accel) } else { $false } }
    SvcStatus   = { param($Name) try { [string](Get-Service -Name $Name -ErrorAction Stop).Status } catch { '' } }
    SvcStop     = { param($Name) if (Test-BoostSandboxed) { return $false }; Stop-Service -Name $Name -Force -ErrorAction Stop; $true }
    SvcStart    = { param($Name) if (Test-BoostSandboxed) { return $false }; Start-Service -Name $Name -ErrorAction Stop; $true }
    # scan (read only)
    ProcSample  = {
        $a = @{}
        foreach ($p in @(Get-Process -ErrorAction SilentlyContinue)) { try { $a[$p.Id] = $p.TotalProcessorTime.TotalMilliseconds } catch { } }
        $sw = [Diagnostics.Stopwatch]::StartNew(); Start-Sleep -Milliseconds 600
        $ms = [Math]::Max(1.0, $sw.Elapsed.TotalMilliseconds) * [Environment]::ProcessorCount
        @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Id -ne 0 -and $_.Id -ne $PID } | ForEach-Object {
            $cpu = 0.0; try { if ($a.ContainsKey($_.Id)) { $cpu = [Math]::Max(0.0, ($_.TotalProcessorTime.TotalMilliseconds - $a[$_.Id]) / $ms * 100) } } catch { }
            [pscustomobject]@{ Name = $_.ProcessName; Cpu = $cpu; Ram = [long]$_.WorkingSet64; Title = [string]$_.MainWindowTitle }
        }) }
    Memory      = { $o = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop; [pscustomobject]@{ FreeKb = [long]$o.FreePhysicalMemory; TotalKb = [long]$o.TotalVisibleMemorySize } }
    Disk        = { $d = New-Object IO.DriveInfo ($env:SystemDrive); [pscustomobject]@{ Name = $d.Name.TrimEnd('\'); Free = [long]$d.AvailableFreeSpace; Total = [long]$d.TotalSize } }
    Startup     = {
        $names = New-Object Collections.Generic.List[string]
        $approved = @{}
        foreach ($k in 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder') {
            try { $i = Get-Item -LiteralPath $k -ErrorAction Stop; foreach ($n in $i.GetValueNames()) { $b = $i.GetValue($n); if ($b -is [byte[]] -and $b.Length -gt 0 -and ($b[0] -band 1)) { $approved[$n.ToLower()] = $true } } } catch { }
        }
        foreach ($k in 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run') {
            try { foreach ($n in (Get-Item -LiteralPath $k -ErrorAction Stop).GetValueNames()) { if ($n -and -not $approved.ContainsKey($n.ToLower())) { $names.Add($n) } } } catch { }
        }
        foreach ($d in [Environment]::GetFolderPath('Startup'), [Environment]::GetFolderPath('CommonStartup')) {
            try { foreach ($f in @(Get-ChildItem -LiteralPath $d -File -ErrorAction Stop | Where-Object { $_.Name -ne 'desktop.ini' })) { if (-not $approved.ContainsKey($f.Name.ToLower())) { $names.Add($f.BaseName) } } } catch { }
        }
        , $names.ToArray() }
    OpenStartup = { Start-Process 'ms-settings:startupapps' }
    # Starts the given command line with administrator rights (Windows asks once). Win32Exception 1223 = refused.
    Elevate     = { param([string]$Exe, [string]$ArgLine)
        $si = New-Object Diagnostics.ProcessStartInfo $Exe, $ArgLine
        $si.UseShellExecute = $true; $si.WindowStyle = 'Hidden'; $si.Verb = 'runas'
        [void][Diagnostics.Process]::Start($si) }
    CleanRoots  = {
        $l = $env:LOCALAPPDATA
        @(
            [pscustomobject]@{ Kind = 'temp'; Path = $env:TEMP },
            [pscustomobject]@{ Kind = 'shader'; Path = (Join-Path $l 'D3DSCache') },
            [pscustomobject]@{ Kind = 'shader'; Path = (Join-Path $l 'NVIDIA\DXCache') },
            [pscustomobject]@{ Kind = 'shader'; Path = (Join-Path $l 'NVIDIA\GLCache') },
            [pscustomobject]@{ Kind = 'shader'; Path = (Join-Path $l 'AMD\DxCache') },
            [pscustomobject]@{ Kind = 'shader'; Path = (Join-Path $l 'AMD\DxcCache') },
            [pscustomobject]@{ Kind = 'shader'; Path = (Join-Path $l 'AMD\VkCache') },
            [pscustomobject]@{ Kind = 'shader'; Path = (Join-Path $l 'Intel\ShaderCache') }
        ) }
}

function Test-BoostAdmin { try { return [bool](& $script:BoostIO.IsAdmin) } catch { return $false } }
function Get-BoostNow { try { return [datetime](& $script:BoostIO.Now) } catch { return Get-Date } }
function Test-BoostSetting([string]$Key) {
    $t = $script:BoostTweaks[$Key]; if (-not $t) { return $false }
    $s = $script:Store.settings
    if ($s -and $s.PSObject.Properties[$t.Setting]) { return (ConvertTo-StrictBool $s.($t.Setting)) }
    return $false
}
function Test-BoostGuid([string]$G) { [string]$G -match "^$($script:GuidPattern)$" }
# Whole number inside [Min, Max], else -1 (never clamped: an odd value in the file means the entry is dropped).
function Get-BoostInt($V, [int]$Min, [int]$Max) { $n = 0; if ($V -is [bool] -or $null -eq $V -or -not [int]::TryParse([string]$V, [ref]$n) -or $n -lt $Min -or $n -gt $Max) { return -1 }; return $n }

# ---------- State file (boost.json): what to put back. Tolerant read, atomic write ----------
function Get-BoostFile { Join-Path $script:App.DataDir 'boost.json' }

# Only shapes that match the tweak definition survive: a hand-edited file can never make FastConfig write another
# registry value, another power setting, start another service, or pass anything but a GUID to powercfg.
function ConvertTo-BoostPart([string]$Key, $O) {
    $t = $script:BoostTweaks[$Key]
    if (-not $t -or $null -eq $O -or $O -is [string] -or $O -is [ValueType]) { return $null }
    switch ($t.Kind) {
        'power' {
            $g = ([string](Get-StatsProp $O 'scheme')).ToLowerInvariant()
            if (-not (Test-BoostGuid $g)) { return $null }
            $ac = Get-BoostInt (Get-StatsProp $O 'ac') 0 100
            if ($ac -lt 0) { return $null }
            return [pscustomobject][ordered]@{ scheme = $g; ac = $ac; applied = [int]$t.Want }
        }
        'mouse' {
            $v = @(@(Get-StatsProp $O 'orig') | ForEach-Object { Get-BoostInt $_ 0 20 })
            if ($v.Count -ne 3 -or @($v | Where-Object { $_ -lt 0 }).Count -or $v[2] -gt 2 -or $v[2] -lt 1) { return $null }
            return [pscustomobject][ordered]@{ orig = $v }
        }
        'reg' {
            $ex = Get-StatsBool (Get-StatsProp $O 'existed') $false
            $val = Get-BoostInt (Get-StatsProp $O 'value') 0 2
            if ($val -lt 0) { return $null }
            return [pscustomobject][ordered]@{ existed = $ex; value = $val }
        }
        'svc' {
            $ok = @(@(Get-StatsProp $O 'stopped') | ForEach-Object { [string]$_ } | Where-Object { $t.Services -contains $_ } | Select-Object -Unique)
            if ($ok.Count -eq 0) { return $null }
            return [pscustomobject][ordered]@{ stopped = $ok }
        }
    }
    return $null
}

function Read-BoostState {
    $st = @{}
    $f = Get-BoostFile
    try {
        if ((Test-Path -LiteralPath $f) -and (Get-Item -LiteralPath $f).Length -lt 65536) {
            $o = [IO.File]::ReadAllText($f) | ConvertFrom-Json
            foreach ($k in $script:BoostTweaks.Keys) { $p = ConvertTo-BoostPart $k (Get-StatsProp $o $k); if ($p) { $st[$k] = $p } }
        }
    } catch { Write-Log WARN "boost.json unreadable, ignored: $($_.Exception.Message)" }
    return $st
}
function Get-BoostState { if ($null -eq $script:BoostState) { $script:BoostState = Read-BoostState }; return $script:BoostState }
function Save-BoostState {
    $f = Get-BoostFile
    $st = Get-BoostState
    try {
        if ($st.Count -eq 0) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue; return }
        $o = [ordered]@{}; foreach ($k in $script:BoostTweaks.Keys) { if ($st.ContainsKey($k)) { $o[$k] = $st[$k] } }
        [IO.File]::WriteAllText("$f.tmp", (ConvertTo-Json -InputObject ([pscustomobject]$o) -Depth 5 -Compress), (New-Object Text.UTF8Encoding $false))
        Move-Item -LiteralPath "$f.tmp" -Destination $f -Force
    } catch { Write-Log ERROR "boost.json not saved: $($_.Exception.Message)" }
}
function Get-BoostPart([string]$Key) { $st = Get-BoostState; if ($st.ContainsKey($Key)) { return $st[$Key] }; return $null }
function Set-BoostPart([string]$Key, $Part) { (Get-BoostState)[$Key] = $Part; Save-BoostState }
function Clear-BoostPart([string]$Key) { $st = Get-BoostState; if ($st.ContainsKey($Key)) { $st.Remove($Key); Save-BoostState } }
function Test-BoostSnapshot { [bool]((Get-BoostState).Count -gt 0) }

# ---------- Power plan values (AC only: on battery nothing changes) ----------
function Get-BoostActiveScheme {
    try { $m = [regex]::Match([string](& $script:BoostIO.PowerActive), $script:GuidPattern); if ($m.Success) { return $m.Value.ToLowerInvariant() } } catch { }
    return $null
}
# "powercfg /query" is translated, so the numbers are read, not the words: the last two 0x........ are AC then DC.
function Get-BoostPowerAc([string]$Scheme, [string]$Sub, [string]$Setting) {
    try {
        $t = [string](& $script:BoostIO.PowerQuery $Scheme $Sub $Setting)
        if ($t.IndexOf($Setting, [StringComparison]::OrdinalIgnoreCase) -lt 0) { return $null }
        $m = [regex]::Matches($t, '0x([0-9a-fA-F]{8})')
        if ($m.Count -lt 2) { return $null }
        return [Convert]::ToInt32($m[$m.Count - 2].Groups[1].Value, 16)
    } catch { return $null }
}

function Enable-BoostPower([string]$Key) {
    $t = $script:BoostTweaks[$Key]; $r = New-PerfResult
    $sch = Get-BoostActiveScheme
    if (-not $sch) { $r.Ok = $false; $r.Messages.Add((Tx '{0}: power plan unreadable, nothing changed' (Tx $t.Label))); return $r }
    $cur = Get-BoostPowerAc $sch $t.Sub $t.Name
    if ($null -eq $cur) { $r.Messages.Add((Tx '{0}: not available on this PC' (Tx $t.Label))); return $r }
    if ($cur -eq [int]$t.Want) { $r.Messages.Add((Tx '{0}: already set' (Tx $t.Label))); return $r }
    Set-BoostPart $Key ([pscustomobject][ordered]@{ scheme = $sch; ac = [int]$cur; applied = [int]$t.Want })   # remember first
    $ok = $false
    try { $ok = [bool](& $script:BoostIO.PowerSetAc $sch $t.Sub $t.Name ([int]$t.Want)); if ($ok) { [void](& $script:BoostIO.PowerApply $sch) } } catch { Write-Log WARN "$($t.Label): $($_.Exception.Message)" }
    if ($ok) { $r.Changed = $true; $r.Messages.Add((Tx $t.Label)) }
    else { Clear-BoostPart $Key; $r.Ok = $false; $r.Messages.Add((Tx '{0}: Windows refused the change' (Tx $t.Label))) }
    return $r
}

function Restore-BoostPower([string]$Key) {
    $t = $script:BoostTweaks[$Key]; $r = New-PerfResult
    $p = Get-BoostPart $Key
    if (-not $p) { return $r }
    $cur = Get-BoostPowerAc $p.scheme $t.Sub $t.Name
    if ($null -eq $cur) { Clear-BoostPart $Key; $r.Messages.Add((Tx '{0}: plan gone, nothing to restore' (Tx $t.Label))); return $r }
    if ($cur -ne [int]$p.applied) { Clear-BoostPart $Key; $r.Messages.Add((Tx '{0}: changed meanwhile, left as is' (Tx $t.Label))); return $r }
    $ok = $false
    try {
        $ok = [bool](& $script:BoostIO.PowerSetAc $p.scheme $t.Sub $t.Name ([int]$p.ac))
        if ($ok -and (Get-BoostActiveScheme) -eq $p.scheme) { [void](& $script:BoostIO.PowerApply $p.scheme) }
    } catch { Write-Log WARN "$($t.Label) restore: $($_.Exception.Message)" }
    if ($ok) { Clear-BoostPart $Key; $r.Changed = $true; $r.Messages.Add((Tx '{0} restored' (Tx $t.Label))) }
    else { $r.Ok = $false; $r.Messages.Add((Tx '{0}: not restored yet (will retry)' (Tx $t.Label))) }
    return $r
}

# ---------- Mouse acceleration (in memory only) ----------
function Get-BoostMouse { try { $v = @(& $script:BoostIO.MouseGet | ForEach-Object { $_ }); if ($v.Count -eq 3) { return , @([int]$v[0], [int]$v[1], [int]$v[2]) } } catch { }; return $null }

function Enable-BoostMouse([string]$Key) {
    $t = $script:BoostTweaks[$Key]; $r = New-PerfResult
    $v = Get-BoostMouse
    if (-not $v) { $r.Ok = $false; $r.Messages.Add((Tx '{0}: mouse settings unreadable' (Tx $t.Label))); return $r }
    if ($v[2] -eq 0) { $r.Messages.Add((Tx '{0}: already off' (Tx $t.Label))); return $r }
    $part = ConvertTo-BoostPart $Key ([pscustomobject]@{ orig = $v })
    if (-not $part) { $r.Messages.Add((Tx '{0}: unusual mouse values, left as is' (Tx $t.Label))); return $r }
    Set-BoostPart $Key $part
    $ok = $false; try { $ok = [bool](& $script:BoostIO.MouseSet $v[0] $v[1] 0) } catch { }
    if ($ok) { $r.Changed = $true; $r.Messages.Add((Tx $t.Label)) } else { Clear-BoostPart $Key; $r.Ok = $false; $r.Messages.Add((Tx '{0}: Windows refused the change' (Tx $t.Label))) }
    return $r
}

function Restore-BoostMouse([string]$Key) {
    $t = $script:BoostTweaks[$Key]; $r = New-PerfResult
    $p = Get-BoostPart $Key
    if (-not $p) { return $r }
    $v = Get-BoostMouse
    if ($v -and $v[2] -ne 0) { Clear-BoostPart $Key; $r.Messages.Add((Tx 'Mouse acceleration changed meanwhile, left as is')); return $r }
    $ok = $false; try { $ok = [bool](& $script:BoostIO.MouseSet $p.orig[0] $p.orig[1] $p.orig[2]) } catch { }
    if ($ok) { Clear-BoostPart $Key; $r.Changed = $true; $r.Messages.Add((Tx 'mouse acceleration restored')) }
    else { $r.Ok = $false; $r.Messages.Add((Tx 'mouse acceleration not restored yet (will retry)')) }
    return $r
}

# ---------- Registry values (HKCU) ----------
function Enable-BoostReg([string]$Key) {
    $t = $script:BoostTweaks[$Key]; $r = New-PerfResult
    $orig = $null; try { $orig = & $script:BoostIO.RegRead $t.Key $t.Value } catch { }
    $cur = if ($null -ne $orig) { try { [int]$orig } catch { -1 } } else { $null }
    $default = if ($Key -eq 'gameMode') { 1 } else { 0 }     # Windows defaults when the value is missing
    if (($null -ne $cur -and $cur -eq [int]$t.Want) -or ($null -eq $cur -and $default -eq [int]$t.Want)) { $r.Messages.Add((Tx '{0}: already set in Windows' (Tx $t.Label))); return $r }
    $val = if ($null -ne $cur -and $cur -ge 0 -and $cur -le 2) { $cur } else { $default }
    Set-BoostPart $Key ([pscustomobject][ordered]@{ existed = ($null -ne $orig); value = $val })   # remember first
    try { & $script:BoostIO.RegWrite $t.Key $t.Value ([int]$t.Want); $r.Changed = $true; $r.Messages.Add((Tx $t.Label)) }
    catch { Clear-BoostPart $Key; $r.Ok = $false; $r.Messages.Add((Tx '{0}: not changed ({1})' (Tx $t.Label) $_.Exception.Message)) }
    return $r
}

function Restore-BoostReg([string]$Key) {
    $t = $script:BoostTweaks[$Key]; $r = New-PerfResult
    $p = Get-BoostPart $Key
    if (-not $p) { return $r }
    $cur = $null; try { $cur = & $script:BoostIO.RegRead $t.Key $t.Value } catch { }
    if ($null -eq $cur -or [string]$cur -ne [string]$t.Want) { Clear-BoostPart $Key; $r.Messages.Add((Tx '{0}: changed meanwhile, left as is' (Tx $t.Label))); return $r }
    try {
        if ($p.existed) { & $script:BoostIO.RegWrite $t.Key $t.Value ([int]$p.value) } else { & $script:BoostIO.RegDelete $t.Key $t.Value }
        Clear-BoostPart $Key; $r.Changed = $true; $r.Messages.Add((Tx '{0} undone' (Tx $t.Label)))
    } catch { $r.Ok = $false; $r.Messages.Add((Tx '{0}: not restored yet (will retry)' (Tx $t.Label))) }
    return $r
}

# ---------- Services (admin): only the ones that were running are stopped, and only those are started again ----------
function Enable-BoostSvc([string]$Key) {
    $t = $script:BoostTweaks[$Key]; $r = New-PerfResult
    if (-not (Test-BoostAdmin)) { $r.Messages.Add((Tx '{0}: needs FastConfig started as administrator' (Tx $t.Label))); return $r }
    $stopped = New-Object Collections.Generic.List[string]
    $failed = @()
    foreach ($n in $t.Services) {
        $s = ''; try { $s = [string](& $script:BoostIO.SvcStatus $n) } catch { }
        if ($s -ne 'Running') { continue }
        $stopped.Add($n)
        Set-BoostPart $Key ([pscustomobject][ordered]@{ stopped = $stopped.ToArray() })   # remember first
        $ok = $false; try { $ok = [bool](& $script:BoostIO.SvcStop $n) } catch { Write-Log WARN "$($t.Label) ($n): $($_.Exception.Message)" }
        if (-not $ok) { [void]$stopped.Remove($n); $failed += $n; if ($stopped.Count) { Set-BoostPart $Key ([pscustomobject][ordered]@{ stopped = $stopped.ToArray() }) } else { Clear-BoostPart $Key } }
    }
    if ($stopped.Count) { $r.Changed = $true; $r.Messages.Add((Tx $t.Label)) }
    elseif (-not $failed.Count) { $r.Messages.Add((Tx '{0}: nothing running' (Tx $t.Label))) }
    if ($failed.Count) { $r.Ok = $false; $r.Messages.Add((Tx '{0}: Windows refused to stop {1}' (Tx $t.Label) ($failed -join ', '))) }
    return $r
}

function Restore-BoostSvc([string]$Key) {
    $t = $script:BoostTweaks[$Key]; $r = New-PerfResult
    $p = Get-BoostPart $Key
    if (-not $p) { return $r }
    if (-not (Test-BoostAdmin)) { $r.Ok = $false; $r.Messages.Add((Tx '{0}: restarts with Windows (needs admin to restart now)' (Tx $t.Label))); return $r }
    $left = @()
    foreach ($n in @($p.stopped)) {
        $s = ''; try { $s = [string](& $script:BoostIO.SvcStatus $n) } catch { }
        if ($s -ne 'Stopped') { continue }       # already back (Windows starts these on demand) or gone
        try { [void](& $script:BoostIO.SvcStart $n) } catch { $left += $n; Write-Log WARN "$($t.Label) restore ($n): $($_.Exception.Message)" }
    }
    if ($left.Count) { Set-BoostPart $Key ([pscustomobject][ordered]@{ stopped = $left }); $r.Ok = $false; $r.Messages.Add((Tx '{0}: {1} not started yet (will retry)' (Tx $t.Label) ($left -join ', '))) }
    else { Clear-BoostPart $Key; $r.Changed = $true; $r.Messages.Add($(if ($Key -eq 'updates') { Tx 'Windows Update resumed' } else { Tx 'search indexing resumed' })) }
    return $r
}

function Invoke-BoostEnable([string]$Key) {
    switch ($script:BoostTweaks[$Key].Kind) { 'power' { Enable-BoostPower $Key } 'mouse' { Enable-BoostMouse $Key } 'reg' { Enable-BoostReg $Key } 'svc' { Enable-BoostSvc $Key } }
}
function Invoke-BoostRestore([string]$Key) {
    switch ($script:BoostTweaks[$Key].Kind) { 'power' { Restore-BoostPower $Key } 'mouse' { Restore-BoostMouse $Key } 'reg' { Restore-BoostReg $Key } 'svc' { Restore-BoostSvc $Key } }
}

# ---------- Session ----------
function Add-BoostResult($Res, $X) {
    if (-not $X) { return }
    foreach ($m in $X.Messages) { $Res.Messages.Add($m) }
    if (-not $X.Ok) { $Res.Ok = $false }
    if ($X.Changed) { $Res.Changed = $true }
}

# In line with the switches: $On = playing. Each tweak is tried once per play session (no powercfg every 2 s when
# Windows refuses), a failed restore is retried at most once a minute.
function Sync-Boost([bool]$On) {
    $res = New-PerfResult
    if ($script:Headless) { return $res }
    $now = Get-BoostNow
    foreach ($k in $script:BoostTweaks.Keys) {
        if ($script:Busy) { Invoke-UiPump }   # powercfg / services take a moment each: the window keeps painting
        $want = $On -and (Test-BoostSetting $k)
        $snap = Get-BoostPart $k
        if ($want -and -not $snap -and -not $script:BoostTried.ContainsKey($k)) {
            $script:BoostTried[$k] = $true
            Add-BoostResult $res (Invoke-BoostEnable $k)
        } elseif (-not $want -and $snap) {
            if ($script:BoostRetryAt.ContainsKey($k) -and $now -lt $script:BoostRetryAt[$k]) { continue }
            $x = Invoke-BoostRestore $k
            if ($x -and -not $x.Ok) { $script:BoostRetryAt[$k] = $now.AddSeconds(60) } else { $script:BoostRetryAt.Remove($k) }
            Add-BoostResult $res $x
        }
        if (-not $want) { $script:BoostTried.Remove($k) }
    }
    $script:BoostOn = $On
    if ($res.Changed -or -not $res.Ok) { $script:BoostReport = ($res.Messages -join ' · '); Write-Log INFO "Boost: $($script:BoostReport)" }
    return $res
}

# Everything back now (Back to normal, quit, crash recovery, Undo all). Ignores the retry delay.
function Restore-BoostAll {
    $res = New-PerfResult
    if ($script:Headless) { return $res }
    foreach ($k in $script:BoostTweaks.Keys) { if (Get-BoostPart $k) { Add-BoostResult $res (Invoke-BoostRestore $k) } }
    $script:BoostTried = @{}; $script:BoostRetryAt = @{}; $script:BoostOn = $false
    if ($res.Messages.Count) { $script:BoostReport = ($res.Messages -join ' · '); Write-Log INFO "Boost restored: $($script:BoostReport)" }
    return $res
}

# Is there anything for the 2 s tick to do? (a Boost switch on, or a tweak still to put back)
function Test-BoostBusy {
    foreach ($k in $script:BoostTweaks.Keys) { if (Test-BoostSetting $k) { return $true } }
    return (Test-BoostSnapshot)
}
function Test-BoostFeature { -not (Test-Path Function:\Test-Feature) -or (Test-Feature 'perf') }
# Only while FastConfig is Active with the preset's PC boost switch on (Test-PcBoostOn, src\core\Performance.ps1): that switch
# is the one master (docs\REVIEW-usability-final.md P1-2). The game running on its own no longer turns the boost list on.
function Test-BoostPlaying([bool]$Running) { [bool](Test-PcBoostSession) }

# Should the switched-on tweaks be applied right now?
function Test-BoostWanted($Running = $null) {
    if (-not (Test-BoostFeature)) { return $false }
    if ($null -eq $Running) { $Running = Test-PerfTargetRunning }
    $playing = Test-BoostPlaying ([bool]$Running)
    if (-not $playing) { $script:BoostHold = $false }
    return [bool]($playing -and -not $script:BoostHold)
}

# Every 2 s (Invoke-PerfTick): the game started / closed, a switch changed.
function Invoke-BoostTick {
    if ($script:Headless) { return }
    if (-not (Test-BoostBusy)) { $script:BoostTried = @{}; return }   # no Boost switch on, nothing to put back: costs nothing
    $x = Sync-Boost (Test-BoostWanted)
    if ($x.Changed -and (Test-Path Function:\Sync-BoostUi)) { Sync-BoostUi }
}

# Tryhard mode on (Start-PerfSession) / Back to normal (Stop-PerfSession). Back to normal while the game still runs:
# everything comes back and stays back until the game closes ("hold").
function Start-BoostSession { if ($script:Headless) { return (New-PerfResult) }; $script:BoostHold = $false; return (Sync-Boost (Test-BoostWanted)) }
function Stop-BoostSession {
    $r = Restore-BoostAll
    if (-not $script:Headless -and (Test-PerfTargetRunning)) { $script:BoostHold = $true }
    return $r
}
function Close-BoostSession { if (-not $script:Headless) { [void](Restore-BoostAll) } }

# A switch changed on the page: apply / undo now if playing.
function Update-BoostNow {
    $script:BoostTried = @{}
    return (Sync-Boost (Test-BoostWanted))
}

function Set-BoostSetting([string]$Key, [bool]$On) {
    $t = $script:BoostTweaks[$Key]; if (-not $t) { return }
    Set-PerfSettingValue $t.Setting $On
}

# "Recommended": turns on the safe set (others untouched). "Undo all": every switch off, everything back now.
function Invoke-BoostRecommended {
    foreach ($k in $script:BoostTweaks.Keys) { if ($script:BoostTweaks[$k].Rec) { Set-BoostSetting $k $true } }
    Save-Store
    return (Update-BoostNow)
}
function Invoke-BoostUndoAll {
    foreach ($k in $script:BoostTweaks.Keys) { Set-BoostSetting $k $false }
    Save-Store
    $r = Restore-BoostAll
    if (-not $script:Headless -and (Test-BoostPlaying (Test-PerfTargetRunning))) { $script:BoostHold = $true }
    return $r
}

# One row per tweak for the page: On (switch), Active (changed now), Locked (needs admin, not admin).
function Get-BoostRows {
    $admin = Test-BoostAdmin
    foreach ($k in $script:BoostTweaks.Keys) {
        $t = $script:BoostTweaks[$k]
        [pscustomobject]@{ Key = $k; Label = $t.Label; On = (Test-BoostSetting $k); Active = [bool](Get-BoostPart $k); Locked = [bool]($t.Admin -and -not $admin); Rec = [bool]$t.Rec }
    }
}

# "Restart as admin": a hidden elevated helper waits for this process to end, then starts FastConfig again the way it was
# started (FastConfig.exe, or the script). Windows asks for permission once. Returns { Ok; Cancelled; Message }: the caller
# quits the app after Ok. Refused while Tryhard mode is on (the screen would stay changed) and in preview mode.
function Start-BoostAdminRestart {
    $r = [pscustomobject]@{ Ok = $false; Cancelled = $false; Message = '' }
    if (Test-BoostAdmin) { $r.Message = (Tx 'FastConfig already has admin rights.'); return $r }
    if ($script:Store.state.active) { $r.Message = (Tx 'Go back to normal first, then restart as admin.'); return $r }
    if ($script:Headless) { $r.Message = 'not in preview mode'; return $r }   # i18n-ok
    $q = { param([string]$s) "'" + ($s -replace "'", "''") + "'" }
    $exe = [string]$env:FASTCONFIG_EXE
    if ($exe -and (Test-Path -LiteralPath $exe)) { $start = "Start-Process -FilePath $(& $q $exe)" }   # i18n-ok
    else {
        $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $arg = "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$(Join-Path $script:Root 'TryhardSwitch.ps1')`""
        $start = "Start-Process -FilePath $(& $q $ps) -ArgumentList $(& $q $arg)"   # i18n-ok
    }
    $cmd = "try { Wait-Process -Id $PID -Timeout 60 -ErrorAction Stop } catch { }; $start"   # i18n-ok
    $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
    $helper = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    try {
        & $script:BoostIO.Elevate $helper "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -EncodedCommand $enc"
        $r.Ok = $true; $r.Message = (Tx 'Restarting with admin rights.')
        Write-Log INFO 'Restart as admin requested'
    } catch {
        $e = $_.Exception
        while ($e.InnerException -and -not ($e -is [ComponentModel.Win32Exception])) { $e = $e.InnerException }
        if ($e -is [ComponentModel.Win32Exception] -and $e.NativeErrorCode -eq 1223) { $r.Cancelled = $true; $r.Message = (Tx 'Cancelled: admin rights were not granted.') }
        else { $r.Message = (Tx 'Could not restart as admin: {0}' $e.Message) }
    }
    return $r
}

# ---------- Scan: "What slows me down" (read only) ----------
function Get-BoostProcRows($Procs, [int]$Max = 8) {
    $g = @{}
    foreach ($p in @($Procs)) {
        $n = ConvertTo-PerfProcName ([string]$p.Name)
        if (-not $n -or $n -match '^(?i)(idle|system|memory compression|registry|secure system)$') { continue }
        $k = $n.ToLower()
        if (-not $g.ContainsKey($k)) { $g[$k] = [pscustomobject]@{ Name = $n; Cpu = 0.0; Ram = [long]0; Count = 0; Title = '' } }
        $e = $g[$k]; $e.Cpu += [double]$p.Cpu; $e.Ram += [long]$p.Ram; $e.Count++
        if (-not $e.Title -and $p.Title) { $e.Title = [string]$p.Title }
    }
    $all = @($g.Values)
    $byCpu = @($all | Where-Object { $_.Cpu -ge 1 } | Sort-Object Cpu -Descending | Select-Object -First 5)
    $out = New-Object Collections.Generic.List[object]
    foreach ($e in $byCpu) { $out.Add($e) }
    foreach ($e in @($all | Sort-Object Ram -Descending)) { if ($out.Count -ge $Max) { break }; if (-not $out.Contains($e)) { $out.Add($e) } }
    return $out.ToArray()
}

function Format-BoostGb([long]$Bytes) { $inv = [Globalization.CultureInfo]::InvariantCulture; if ($Bytes -ge 1GB) { return (Tx '{0} GB' (Format-Num ($Bytes / 1GB) '0.0')) }; return (Tx '{0} MB' ([string][Math]::Round($Bytes / 1MB))) }

# $Procs / $Memory: already measured on a background thread (Start-BoostScanAsync); null = measure here.
function Get-BoostScanData($Procs = $null, $Memory = $null) {
    $d = [ordered]@{}
    $d.Procs = if ($null -ne $Procs) { @($Procs) } else { @(try { & $script:BoostIO.ProcSample } catch { @() }) }
    $d.Plan = Get-PerfActivePlan
    $d.GameMode = $(try { & $script:BoostIO.RegRead $script:BoostBarKey 'AutoGameModeEnabled' } catch { $null })
    $d.Recording = $(try { & $script:BoostIO.RegRead $script:BoostDvrKey 'HistoricalCaptureEnabled' } catch { $null })
    $d.Mouse = Get-BoostMouse
    $d.Startup = @(try { & $script:BoostIO.Startup | ForEach-Object { $_ } } catch { @() })
    $d.Disk = $(try { & $script:BoostIO.Disk } catch { $null })
    $d.Memory = if ($null -ne $Memory) { $Memory } else { $(try { & $script:BoostIO.Memory } catch { $null }) }
    $d.Hags = $(try { & $script:BoostIO.RegRead $script:BoostGfxKey 'HwSchMode' } catch { $null })
    $d.Fso = $false
    $proc = Get-PerfTargetProc
    try {
        foreach ($n in @(& $script:BoostIO.RegNames $script:BoostLayersKey)) {
            if ([string]$n -like "*\$proc.exe") { $v = [string](& $script:BoostIO.RegRead $script:BoostLayersKey $n); if ($v -match 'DISABLEDXMAXIMIZEDWINDOWEDMODE') { $d.Fso = $true } }
        }
    } catch { }
    $d.At = Get-BoostNow
    return [pscustomobject]$d
}

# The two slow parts of a scan (CPU sample over 0.6 s, memory through CIM) on a background thread: the window stays alive.
# Receive-BoostScanAsync returns $null while it runs, then { Procs; Memory } (empty when it failed).
function Start-BoostScanAsync {
    $ps = [powershell]::Create()
    [void]$ps.AddScript("`$p = & { $($script:BoostIO.ProcSample.ToString()) }; `$m = try { & { $($script:BoostIO.Memory.ToString()) } } catch { `$null }; [pscustomobject]@{ Procs = @(`$p); Memory = `$m }")   # i18n-ok
    return [pscustomobject]@{ Ps = $ps; Handle = $ps.BeginInvoke() }
}
function Receive-BoostScanAsync($Job) {
    if (-not $Job.Handle.IsCompleted) { return $null }
    $r = $null
    try { $r = @($Job.Ps.EndInvoke($Job.Handle))[0] } catch { Write-Log WARN "Scan: $($_.Exception.Message)" }
    try { $Job.Ps.Dispose() } catch { }
    if (-not $r) { $r = [pscustomobject]@{ Procs = @(); Memory = $null } }
    return $r
}

# Data -> rows { Key, Label, Value, Level (good | warn | info), Note, Fix (action) , FixText }.
function Get-BoostChecks($D) {
    $rows = New-Object Collections.Generic.List[object]
    $add = { param($k, $l, $v, $lv, $note, $fix, $ft) $rows.Add([pscustomobject]@{ Key = $k; Label = $l; Value = $v; Level = $lv; Note = $note; Fix = $fix; FixText = $ft }) }
    $s = $script:Store.settings
    # power plan
    $pn = if ($D.Plan -and $D.Plan.Name) { $D.Plan.Name } else { 'Unknown' }   # i18n-ok (translated by the page)
    if ($D.Plan -and $D.Plan.Guid) {   # Windows names the plans in its own language: say them in English
        $en = @{ <#i18n-ok#> '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c' = 'High performance'; '381b4222-f694-41f0-9685-ff5bb260df2e' = 'Balanced'; 'a1841308-3541-4fab-bc81-f71556f20b4a' = 'Power saver'; 'e9a42b02-d5df-448d-aa00-03f14749eb61' = 'Ultimate performance' }[([string]$D.Plan.Guid).ToLower()]   # i18n-ok
        if ($en) { $pn = $en }
    }
    $okPlan = ($D.Plan -and ($D.Plan.Guid -eq $script:HighPerfGuid -or $D.Plan.Name -match $script:PerfOkPlanName))
    if ($okPlan) { & $add 'power' (Tx 'Power plan') $pn 'good' '' '' '' }
    elseif (ConvertTo-StrictBool $s.perfPower) { & $add 'power' (Tx 'Power plan') $pn 'good' (Tx 'On while you play.') '' '' }
    else { & $add 'power' (Tx 'Power plan') $pn 'warn' (Tx 'Switch it on in PC boost.') 'power' (Tx 'Fix') }
    # Game Mode (missing value = on, the Windows default)
    $gm = ($null -eq $D.GameMode -or [string]$D.GameMode -eq '1')
    if ($gm) { & $add 'gameMode' (Tx 'Game Mode') (Tx 'On' -C win) 'good' '' '' '' }
    elseif (Test-BoostSetting 'gameMode') { & $add 'gameMode' (Tx 'Game Mode') (Tx 'Off' -C win) 'good' (Tx 'Turned on while playing.') '' '' }
    else { & $add 'gameMode' (Tx 'Game Mode') (Tx 'Off' -C win) 'warn' (Tx 'Turn it on while playing.') 'gameMode' (Tx 'Fix') }
    # background recording (missing value = off)
    $rec = ([string]$D.Recording -eq '1')
    if (-not $rec) { & $add 'capture' (Tx 'Background recording') (Tx 'Off' -C win) 'good' '' '' '' }
    elseif (Test-BoostSetting 'capture') { & $add 'capture' (Tx 'Background recording') (Tx 'On' -C win) 'good' (Tx 'Turned off while playing.') '' '' }
    else { & $add 'capture' (Tx 'Background recording') (Tx 'On' -C win) 'warn' (Tx 'Records all the time. May cost FPS.') 'capture' (Tx 'Fix') }
    # mouse acceleration
    if ($D.Mouse) {
        if ($D.Mouse[2] -eq 0) { & $add 'pointer' (Tx 'Mouse acceleration') (Tx 'Off' -C win) 'good' '' '' '' }
        elseif (Test-BoostSetting 'pointer') { & $add 'pointer' (Tx 'Mouse acceleration') (Tx 'On' -C win) 'good' (Tx 'Turned off while playing.') '' '' }
        else { & $add 'pointer' (Tx 'Mouse acceleration') (Tx 'On' -C win) 'info' (Tx 'Matters in games without raw input.') 'pointer' (Tx 'Fix') }
    }
    # startup apps
    $n = @($D.Startup).Count
    & $add 'startup' (Tx 'Startup apps') "$n" $(if ($n -ge 8) { 'warn' } else { 'info' }) $(if ($n -ge 8) { Tx 'Slower boot, more in the background.' } else { Tx 'Start with Windows.' }) 'startup' (Tx 'Open')
    # disk
    if ($D.Disk -and $D.Disk.Total -gt 0) {
        $pct = [Math]::Round(100.0 * $D.Disk.Free / $D.Disk.Total)
        $low = ($pct -lt 10 -or $D.Disk.Free -lt 15GB)
        & $add 'disk' (Tx 'Free space ({0})' $D.Disk.Name) "$(Format-BoostGb $D.Disk.Free)" $(if ($low) { 'warn' } else { 'good' }) $(if ($low) { Tx 'Low: updates and shader caches need room.' } else { Tx '{0} % free' $pct }) $(if ($low) { 'clean' } else { '' }) (Tx 'Clean' -C fix)
    }
    # memory
    if ($D.Memory -and $D.Memory.TotalKb -gt 0) {
        $free = [long]$D.Memory.FreeKb * 1KB; $tot = [long]$D.Memory.TotalKb * 1KB
        $pct = [Math]::Round(100.0 * $free / $tot)
        & $add 'ram' (Tx 'Free memory') (Tx '{0} of {1}' (Format-BoostGb $free) (Format-BoostGb $tot)) $(if ($pct -lt 15) { 'warn' } else { 'good' }) $(if ($pct -lt 15) { Tx 'Close heavy apps (list on the left).' } else { '' }) '' ''
    }
    # GPU scheduling (info: changing it needs a restart)
    $hv = [string]$D.Hags
    $hs = switch ($hv) { '2' { Tx 'On' -C win } '1' { Tx 'Off' -C win } default { Tx 'Not set' } }
    & $add 'hags' (Tx 'GPU scheduling') $hs 'info' (Tx 'Windows setting, needs a restart.') '' ''
    # fullscreen optimizations for the target app
    $tn = (Get-PerfTarget).Name
    if ($D.Fso) { & $add 'fso' (Tx 'Fullscreen optimizations') (Tx 'Off' -C win) 'info' (Tx 'Turned off for {0} in its Properties.' $tn) '' '' }
    else { & $add 'fso' (Tx 'Fullscreen optimizations') (Tx 'Default' -C win) 'good' '' '' '' }
    return $rows.ToArray()
}

# One-click fixes. Each only turns on a FastConfig switch (applied while playing, undone after) or opens a Windows page.
function Invoke-BoostFix([string]$Action) {
    switch ($Action) {
        'power' { Set-PerfSettingValue 'perfPower' $true; Save-Store; return (Tx 'High performance plan is on in PC boost.') }
        'gameMode' { Set-BoostSetting 'gameMode' $true; Save-Store; [void](Update-BoostNow); return (Tx 'Game Mode turns on while you play.') }
        'capture' { Set-BoostSetting 'capture' $true; Save-Store; [void](Update-BoostNow); return (Tx 'Background recording turns off while you play.') }
        'pointer' { Set-BoostSetting 'pointer' $true; Save-Store; [void](Update-BoostNow); return (Tx 'Mouse acceleration turns off while you play.') }
        'startup' { if (-not $script:Headless) { try { & $script:BoostIO.OpenStartup } catch { } }; return (Tx 'Startup apps opened in Windows Settings.') }
        'close' { return '' }
    }
    return ''
}

# Heavy app -> "close while playing" (the apps-to-close list of PC boost, which turns on).
function Add-BoostCloseApp([string]$Name) {
    $r = Add-OptKillApp $Name
    if ($r.Ok) { Set-PerfSettingValue 'optKill' $true; Save-Store; $r.Message = (Tx 'Added: {0}. Closed when PC boost is on in your preset.' $Name) }
    return $r
}

# ---------- Cleanup: temp files older than a day + driver shader caches ----------
function Test-BoostCleanRoot($Root) {
    $p = [string]$Root.Path
    if (-not $p -or -not [IO.Path]::IsPathRooted($p) -or $p.Length -lt 8) { return $false }
    $full = [IO.Path]::GetFullPath($p).TrimEnd('\')
    $leaf = Split-Path $full -Leaf
    if ($Root.Kind -eq 'temp' -and $leaf -notmatch '^(?i)(Temp|Tmp)$') { return $false }
    if ($Root.Kind -eq 'shader' -and $leaf -notmatch '^(?i)(D3DSCache|DXCache|GLCache|DxCache|DxcCache|VkCache|ShaderCache)$') { return $false }
    if ($Root.Kind -notin @('temp', 'shader')) { return $false }
    if ($full -ieq [string]$env:SystemRoot -or $full -ieq [string]$env:USERPROFILE -or $full -ieq [string]$env:LOCALAPPDATA) { return $false }
    if (-not (Test-Path -LiteralPath $full -PathType Container)) { return $false }
    try { if ((Get-Item -LiteralPath $full -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { return $false } } catch { return $false }
    return $true
}

# Files to delete (never through a junction / link, at most 8 levels and 50 000 files per folder).
function Get-BoostCleanFiles([string]$Root, [datetime]$Before) {
    if ('FileWalk' -as [type]) {   # same walk in C# on a pool thread (src\ui\UiWatch.cs); the window keeps pumping meanwhile
        $t = [FileWalk]::OlderThan($Root, $Before, 8, 50000)
        while (-not $t.IsCompleted) { Invoke-UiPump; [void]$t.Wait(15) }
        $files = New-Object Collections.Generic.List[IO.FileInfo]
        try { $files = $t.Result } catch { }
        return $files
    }
    $files = New-Object Collections.Generic.List[IO.FileInfo]
    $walk = {
        param([IO.DirectoryInfo]$dir, [int]$depth)
        try {
            foreach ($f in $dir.GetFiles()) {
                if ($files.Count -ge 50000) { return }
                if (($files.Count % 200) -eq 199) { Invoke-UiPump }
                if ($f.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                if ($f.LastWriteTime -lt $Before) { $files.Add($f) }
            }
            if ($depth -ge 8) { return }
            foreach ($d in $dir.GetDirectories()) { if (-not ($d.Attributes -band [IO.FileAttributes]::ReparsePoint)) { & $walk $d ($depth + 1) } }
        } catch { }
    }
    & $walk (New-Object IO.DirectoryInfo $Root) 0
    return $files
}

# Plan: what would be deleted, with sizes. Shader caches are left out while a game runs.
function Get-BoostCleanPlan {
    $now = Get-BoostNow
    $gameOn = [bool]((Test-PerfTargetRunning) -or ((Test-Path Function:\Test-FortniteRunning) -and (Test-FortniteRunning)))
    $plan = [pscustomobject]@{ Groups = @(); TempBytes = [long]0; ShaderBytes = [long]0; Files = 0; ShaderSkipped = $false }
    $groups = @()
    foreach ($root in @(try { & $script:BoostIO.CleanRoots } catch { @() })) {
        if (-not (Test-BoostCleanRoot $root)) { continue }
        if ($root.Kind -eq 'shader' -and $gameOn) { $plan.ShaderSkipped = $true; continue }
        $before = if ($root.Kind -eq 'temp') { $now.AddDays(-1) } else { $now.AddMinutes(1) }
        $files = Get-BoostCleanFiles ([IO.Path]::GetFullPath($root.Path).TrimEnd('\')) $before
        $bytes = [long]0; foreach ($f in $files) { $bytes += $f.Length }
        $groups += [pscustomobject]@{ Kind = $root.Kind; Path = [IO.Path]::GetFullPath($root.Path).TrimEnd('\'); Files = $files; Bytes = $bytes }
        if ($root.Kind -eq 'temp') { $plan.TempBytes += $bytes } else { $plan.ShaderBytes += $bytes }
        $plan.Files += $files.Count
    }
    $plan.Groups = $groups
    return $plan
}

# Deletes the planned files (each one checked again: still inside its folder, not a link). Files in use are skipped.
# Empty sub-folders left behind are removed; the cache / temp folders themselves stay.
function Invoke-BoostClean($Plan) {
    $out = [pscustomobject]@{ Freed = [long]0; Deleted = 0; Skipped = 0; Message = '' }
    if ($script:Headless) { $out.Message = 'not in preview mode'; return $out }   # i18n-ok
    foreach ($g in @($Plan.Groups)) {
        $root = $g.Path.TrimEnd('\') + '\'
        foreach ($f in @($g.Files)) {
            if ((($out.Deleted + $out.Skipped) % 100) -eq 99) { Invoke-UiPump }
            try {
                $full = [IO.Path]::GetFullPath($f.FullName)
                if (-not $full.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) { $out.Skipped++; continue }
                $fi = New-Object IO.FileInfo $full
                if (-not $fi.Exists -or ($fi.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
                $len = $fi.Length
                if ($fi.Attributes -band [IO.FileAttributes]::ReadOnly) { $fi.Attributes = $fi.Attributes -band (-bnot [IO.FileAttributes]::ReadOnly) }
                $fi.Delete()
                $out.Freed += $len; $out.Deleted++
            } catch { $out.Skipped++ }
        }
        # empty sub-folders, deepest first; links / junctions are never entered nor removed
        $limit = (Get-BoostNow).AddDays(-1)
        $prune = {
            param([IO.DirectoryInfo]$dir, [int]$depth)
            try {
                foreach ($d in $dir.GetDirectories()) {
                    if ($d.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                    if ($depth -lt 8) { & $prune $d ($depth + 1) }
                    if ($g.Kind -eq 'temp' -and $d.CreationTime -gt $limit) { continue }   # a folder an app just made
                    try { if (@($d.GetFileSystemInfos()).Count -eq 0) { $d.Delete() } } catch { }
                }
            } catch { }
        }
        & $prune (New-Object IO.DirectoryInfo $g.Path) 0
    }
    $out.Message = if ($out.Skipped) { Txn $out.Skipped '{1} freed · {0} file(s) in use, skipped' '{1} freed · {0} file(s) in use, skipped' (Format-Bytes $out.Freed) } else { Tx '{0} freed' (Format-Bytes $out.Freed) }
    Write-Log INFO "Cleanup: $($out.Message)"
    return $out
}
