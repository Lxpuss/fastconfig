# Simple update check and install (docs\UPDATES.md). Loaded by TryhardSwitch.ps1 after the pages.
#   Start-UpdateCheck   at start (and from Settings): a background job reads latest.json
#                       {"version":"0.9.2","zip":"https://.../FastConfig-0.9.2.zip","sha256":"...","notes":"..."}
#   Start-UpdateInstall download the zip to %TEMP%, check its SHA256, extract to a staging folder, then a tiny hidden
#                       helper waits for this process to end, copies the staged files over the app folder and starts the
#                       app again. The data folder (%APPDATA%\TryhardSwitch) is never touched.
# Inactive and silent when the URL contains the OWNER/REPO placeholder (tests; the default in src\core\Paths.ps1 is live). Nothing here ever blocks the
# window thread (the network and the zip work run in a background runspace), shows a popup or plays a sound.

# ---------------- pure helpers (tested: tests\UpdaterTests.ps1) ----------------

# -1 / 0 / 1. Numeric part by part, so 0.9.10 is newer than 0.9.1; a missing part counts as 0 (0.9 = 0.9.0). $null when
# either side is not a version of 1 to 4 numeric parts.
function Compare-AppVersion([string]$A, [string]$B) {
    $rx = '^\s*v?(\d{1,6})(?:\.(\d{1,6})){0,3}\s*$'
    foreach ($v in @($A, $B)) { if (-not $v -or $v -notmatch $rx) { return $null } }
    $pa = @(($A.Trim().TrimStart('v', 'V') -split '\.') | ForEach-Object { [int]$_ })
    $pb = @(($B.Trim().TrimStart('v', 'V') -split '\.') | ForEach-Object { [int]$_ })
    for ($i = 0; $i -lt [Math]::Max($pa.Count, $pb.Count); $i++) {
        $x = if ($i -lt $pa.Count) { $pa[$i] } else { 0 }
        $y = if ($i -lt $pb.Count) { $pb[$i] } else { 0 }
        if ($x -lt $y) { return -1 }
        if ($x -gt $y) { return 1 }
    }
    return 0
}

# The URL in use: settings.updateUrl, else the constant of Paths.ps1.
function Get-UpdateUrl {
    $u = ''
    try { if ($script:Store -and $script:Store.settings) { $u = [string]$script:Store.settings.updateUrl } } catch { }
    if ($u) { return $u.Trim() }
    return [string]$script:UpdateManifestUrl
}
# Inactive: no URL, the OWNER/REPO placeholder, or a scheme other than https / file (file: local copies, tests).
function Test-UpdateConfigured([string]$Url = $(Get-UpdateUrl)) {
    if (-not $Url -or $Url -match 'OWNER/REPO') { return $false }
    return ($Url -match '^(https://|file:///?)\S+$')
}

# One installable version { version; zip; sha256; notes } -> { Version; Zip; Sha256; Notes } or $null when anything is wrong.
function ConvertTo-UpdateRelease($O) {
    if ($O -isnot [pscustomobject]) { return $null }
    $ver = [string]$O.version; $zip = [string]$O.zip; $sha = ([string]$O.sha256).Trim()
    if ($null -eq (Compare-AppVersion $ver '0')) { return $null }
    if ($zip -notmatch '^(https://|file:///?)\S+$' -or $zip.Length -gt 600) { return $null }
    if ($sha -notmatch '^[0-9a-fA-F]{64}$') { return $null }
    $notes = ([string]$O.notes) -replace '[\r\n\t]+', ' '
    if ($notes.Length -gt 300) { $notes = $notes.Substring(0, 300) }
    return [pscustomobject]@{ Version = $ver.Trim().TrimStart('v', 'V'); Zip = $zip; Sha256 = $sha.ToLowerInvariant(); Notes = $notes.Trim() }
}
# One flagged entry { version; reason; severity; fixedIn } -> { Version; Reason; Severity (minor|major|extreme); FixedIn ('' when none) } or $null.
function ConvertTo-UpdateFlag($O) {
    if ($O -isnot [pscustomobject]) { return $null }
    $ver = [string]$O.version
    if ($null -eq (Compare-AppVersion $ver '0')) { return $null }
    $reason = ([string]$O.reason) -replace '[\r\n\t]+', ' '
    if ($reason.Length -gt 200) { $reason = $reason.Substring(0, 200) }
    $sev = ([string]$O.severity).Trim().ToLowerInvariant()   # minor | major | extreme; old names: bug = major, security = extreme; anything else = major
    $sev = switch ($sev) { 'minor' { 'minor' } 'extreme' { 'extreme' } 'security' { 'extreme' } default { 'major' } }
    $fix = ([string]$O.fixedIn).Trim()
    if ($null -eq (Compare-AppVersion $fix '0')) { $fix = '' } else { $fix = $fix.TrimStart('v', 'V') }
    return [pscustomobject]@{ Version = $ver.Trim().TrimStart('v', 'V'); Reason = $reason.Trim(); Severity = $sev; FixedIn = $fix }
}

# latest.json text -> { Version; Zip; Sha256; Notes; Flagged; Releases } or $null for anything wrong (bad JSON, bad version, zip
# not https / file, hash not 64 hex digits). The text is data: only the known fields are read. Flagged / Releases are optional
# arrays (docs\UPDATES.md); a malformed entry is dropped on its own, never the whole manifest (at most 50 of each).
function ConvertFrom-UpdateManifest([string]$Text) {
    if (-not $Text -or $Text.Length -gt 65536) { return $null }
    try { $j = $Text.TrimStart([char]0xFEFF) | ConvertFrom-Json -ErrorAction Stop } catch { return $null }
    if ($j -isnot [pscustomobject]) { return $null }
    $top = ConvertTo-UpdateRelease $j
    if (-not $top) { return $null }
    $flagged = @(); $releases = @()
    try { $flagged = @(@($j.flagged) | Select-Object -First 50 | ForEach-Object { ConvertTo-UpdateFlag $_ } | Where-Object { $_ }) } catch { $flagged = @() }
    try { $releases = @(@($j.releases) | Select-Object -First 50 | ForEach-Object { ConvertTo-UpdateRelease $_ } | Where-Object { $_ }) } catch { $releases = @() }
    $top | Add-Member -NotePropertyName Flagged -NotePropertyValue $flagged
    $top | Add-Member -NotePropertyName Releases -NotePropertyValue $releases
    $top | Add-Member -NotePropertyName Importance -NotePropertyValue $(if (([string]$j.importance).Trim().ToLowerInvariant() -eq 'small') { 'small' } else { 'normal' })   # small | normal (default, unknown = normal)
    return $top
}

# Is this manifest newer than the running version?
function Test-UpdateNewer($Info, [string]$Running = [string]$script:App.Version) {
    if (-not $Info) { return $false }
    $c = Compare-AppVersion ([string]$Info.Version) $Running
    return ($null -ne $c -and $c -gt 0)
}

# What to offer for the running version. -> { Flagged; Reason; Severity; Choices }, Choices = 0..2 of { Kind; Version; Zip; Sha256; Notes }.
#  - running version not flagged: the newest one if it is newer (as before), else nothing. Never anything else.
#  - running version flagged: 'fix' = fixedIn if it can be installed (it is the newest, or listed in releases) and is above the
#    running version and not itself flagged, else the lowest unflagged release above the running version; 'latest' = the newest.
#    Same version for both = one choice (Kind 'latest').
function Get-UpdatePlan($Info, [string]$Running = [string]$script:App.Version) {
    $plan = [pscustomobject]@{ Flagged = $false; Reason = ''; Severity = ''; Small = $false; Choices = @() }
    if (-not $Info) { return $plan }
    $flags = @(@($Info.Flagged) | Where-Object { $_ -and (Compare-AppVersion ([string]$_.Version) $Running) -eq 0 })
    $hit = if ($flags.Count) { $flags[0] } else { $null }
    $newer = Test-UpdateNewer $Info $Running
    $latest = [pscustomobject]@{ Kind = 'latest'; Version = [string]$Info.Version; Zip = [string]$Info.Zip; Sha256 = [string]$Info.Sha256; Notes = [string]$Info.Notes }
    if (-not $hit) { if ($newer) { $plan.Choices = @($latest); $plan.Small = ([string]$Info.Importance -eq 'small') }; return $plan }   # small = quiet: no Home banner (a flagged installed version never gets here)
    $plan.Flagged = $true; $plan.Reason = [string]$hit.Reason; $plan.Severity = [string]$hit.Severity
    if (-not $newer) { return $plan }
    if ($plan.Severity -eq 'minor') { $plan.Choices = @($latest); return $plan }   # minor: calm info, one plain Update (the newest)
    $isFlagged = { param($v) @(@($Info.Flagged) | Where-Object { $_ -and (Compare-AppVersion ([string]$_.Version) $v) -eq 0 }).Count -gt 0 }
    $cands = @($latest)
    foreach ($r in @($Info.Releases)) {
        if (-not $r) { continue }
        $above = Compare-AppVersion ([string]$r.Version) $Running; $below = Compare-AppVersion ([string]$r.Version) ([string]$Info.Version)
        if ($null -ne $above -and $above -gt 0 -and $null -ne $below -and $below -le 0 -and -not (& $isFlagged ([string]$r.Version))) { $cands += $r }
    }
    $fix = $null
    if ($hit.FixedIn) { foreach ($c in $cands) { if ((Compare-AppVersion ([string]$c.Version) ([string]$hit.FixedIn)) -eq 0) { $fix = $c; break } } }
    if (-not $fix) {
        foreach ($c in $cands) {
            if ((& $isFlagged ([string]$c.Version)) -and $c -ne $latest) { continue }
            if (-not $fix -or (Compare-AppVersion ([string]$c.Version) ([string]$fix.Version)) -lt 0) { $fix = $c }
        }
    }
    if ($fix -and (Compare-AppVersion ([string]$fix.Version) ([string]$Info.Version)) -ne 0) {
        $plan.Choices = @([pscustomobject]@{ Kind = 'fix'; Version = [string]$fix.Version; Zip = [string]$fix.Zip; Sha256 = [string]$fix.Sha256; Notes = [string]$fix.Notes }, $latest)
    } else { $plan.Choices = @($latest) }
    return $plan
}

# ---------------- the worker: runs in a background runspace (no Tx, no UI, no $script: state) ----------------
# Mode 'check': A = url, B = timeout ms          -> { Ok; Text }
# Mode 'stage': A = zip url, B = sha256, C = work folder -> { Ok; Code = ok|download|hash|extract|layout; Root }
$script:UpdateWorker = {
    param([string]$Mode, [string]$A, [string]$B, [string]$C)
    $ErrorActionPreference = 'Stop'
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }
    if ($Mode -eq 'check') {
        try {
            $ms = [int]$B
            if ($A -match '^file:') { $text = [IO.File]::ReadAllText(([uri]$A).LocalPath) }
            else {
                if (-not ('NetGate' -as [type]) -or -not [NetGate]::Try()) { throw 'offline' }   # src\native\NetGate.cs
                $rq = [Net.HttpWebRequest]::Create($A); $rq.Timeout = $ms; $rq.ReadWriteTimeout = $ms; $rq.UserAgent = 'FastConfig-update'
                $rs = $rq.GetResponse()
                try {
                    if ($rs.ContentLength -gt 65536) { throw 'too large' }
                    $sr = New-Object IO.StreamReader($rs.GetResponseStream()); try { $text = $sr.ReadToEnd() } finally { $sr.Dispose() }
                } finally { $rs.Close() }
            }
            return [pscustomobject]@{ Ok = $true; Text = [string]$text }
        } catch { return [pscustomobject]@{ Ok = $false; Text = '' } }
    }
    # ---- stage ----
    $r = { param($ok, $code, $root) [pscustomobject]@{ Ok = $ok; Code = $code; Root = $root } }
    $work = [IO.Path]::GetFullPath($C)
    try { if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }; [void](New-Item -ItemType Directory -Force -Path $work) }
    catch { return (& $r $false 'download' '') }
    $zip = Join-Path $work 'package.zip'
    # read in pieces: switching the internet off stops a download on its way
    try {
        $local = $false; try { $u = [uri]$A; $local = $u.IsFile -and -not $u.IsUnc } catch { }
        if (-not $local -and (-not ('NetGate' -as [type]) -or -not [NetGate]::Try())) { throw 'offline' }
        $wc = New-Object Net.WebClient
        try {
            $wc.Headers['User-Agent'] = 'FastConfig-update'
            $in = $wc.OpenRead($A)
            try {
                $out = [IO.File]::Create($zip)
                try {
                    $buf = New-Object byte[] 65536; $total = [long]0
                    while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
                        if (-not $local -and -not [NetGate]::Allowed) { throw 'offline' }
                        $total += $n; if ($total -gt 800MB) { throw 'too large' }
                        $out.Write($buf, 0, $n)
                    }
                } finally { $out.Dispose() }
            } finally { $in.Dispose() }
        } finally { $wc.Dispose() }
    } catch { Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue; return (& $r $false 'download' '') }
    try { $h = (Get-FileHash -Algorithm SHA256 -LiteralPath $zip).Hash } catch { return (& $r $false 'download' '') }
    if (-not $B -or $h -ne $B.Trim().ToUpperInvariant()) { Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue; return (& $r $false 'hash' '') }
    $dest = Join-Path $work 'new'
    try {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [void](New-Item -ItemType Directory -Force -Path $dest)
        $destFull = [IO.Path]::GetFullPath($dest).TrimEnd('\') + '\'
        $za = [IO.Compression.ZipFile]::OpenRead($zip)
        try {
            if ($za.Entries.Count -gt 20000) { throw 'too many entries' }
            $total = [long]0
            foreach ($e in $za.Entries) {
                $total += $e.Length; if ($total -gt 800MB) { throw 'too large' }
                $p = [IO.Path]::GetFullPath((Join-Path $dest ($e.FullName -replace '/', '\')))
                if (-not $p.StartsWith($destFull, [StringComparison]::OrdinalIgnoreCase)) { throw 'bad path' }   # zip-slip
                if ($e.FullName.EndsWith('/') -or $e.FullName.EndsWith('\')) { [void](New-Item -ItemType Directory -Force -Path $p); continue }
                [void](New-Item -ItemType Directory -Force -Path (Split-Path -Parent $p))
                [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $p, $true)
            }
        } finally { $za.Dispose() }
    } catch { return (& $r $false 'extract' '') }
    # the app folder is the extracted root, or its only sub folder (a zip made of one folder)
    $root = $dest
    if (-not (Test-Path -LiteralPath (Join-Path $root 'TryhardSwitch.ps1'))) {
        $subs = @(Get-ChildItem -LiteralPath $dest -Directory -Force)
        if ($subs.Count -eq 1) { $root = $subs[0].FullName }
    }
    if (-not (Test-Path -LiteralPath (Join-Path $root 'TryhardSwitch.ps1')) -or -not (Test-Path -LiteralPath (Join-Path $root 'src'))) { return (& $r $false 'layout' '') }
    # no "downloaded from the internet" mark on what we copy (Zone.Identifier stream)
    try { Get-ChildItem -LiteralPath $root -Recurse -File -Force | Unblock-File -ErrorAction SilentlyContinue } catch { }
    Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
    return (& $r $true 'ok' $root)
}

# Runs the worker on the calling thread (tests) or returns the result of a background run (below).
function Invoke-UpdateWorker([string]$Mode, [string]$A, [string]$B, [string]$C) { & $script:UpdateWorker $Mode $A $B $C }

# ---------------- the relaunch step ----------------
# The text of the hidden helper: wait for $WaitPid to end, copy $StageRoot over $AppDir (robocopy: adds and overwrites, never
# deletes, never looks at the data folder), remove the staging folder, start the app again. A failed copy is tried three
# times; if it still fails the old app starts again (files are only ever overwritten by complete copies) and a line is
# written to %TEMP%\FastConfig-update-error.txt.
function Get-UpdateHelperCommand([int]$WaitPid, [string]$StageRoot, [string]$AppDir, [string]$WorkDir, [string]$Exe, [string]$ExeArgs) {
    $q = { param([string]$s) "'" + ($s -replace "'", "''") + "'" }
    @(
        "Remove-Item Env:TRYHARD_LANG -ErrorAction SilentlyContinue",
        "try { Wait-Process -Id $WaitPid -Timeout 90 -ErrorAction Stop } catch { }",
        "Start-Sleep -Milliseconds 800",
        "`$ok = `$false",
        "for (`$i = 0; `$i -lt 3 -and -not `$ok; `$i++) { & robocopy.exe $(& $q $StageRoot) $(& $q $AppDir) /E /IS /IT /R:3 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null; if (`$LASTEXITCODE -lt 8) { `$ok = `$true } else { Start-Sleep -Seconds 2 } }",
        "if (-not `$ok) { try { [IO.File]::WriteAllText((Join-Path `$env:TEMP 'FastConfig-update-error.txt'), 'Update copy failed ' + [DateTime]::Now) } catch { } }",
        "Remove-Item -LiteralPath $(& $q $WorkDir) -Recurse -Force -ErrorAction SilentlyContinue",
        "Start-Process -FilePath $(& $q $Exe) -ArgumentList $(& $q $ExeArgs)"
    ) -join '; '
}

# Starts the hidden helper. Replaceable by tests ($script:UpdateIO.Launch).
$script:UpdateIO = @{
    Launch = { param([string]$Exe, [string]$Arguments) Start-Process -FilePath $Exe -ArgumentList $Arguments -WindowStyle Hidden }
    Quit = { Invoke-UiQuit $true }
    GameRunning = {
        try {
            if ((Test-Path Function:\Test-FortniteRunning) -and (Test-FortniteRunning)) { return $true }
            if ((Test-Path Function:\Test-SupportGameRunning) -and (Test-SupportGameRunning (Get-RunningProcessNames))) { return $true }
        } catch { return $true }   # cannot tell: not now
        return $false
    }
    Visible = { try { return [bool]($script:Form -and $script:Form.Visible) } catch { return $false } }
    # runs $Action on the window thread after $Ms ms (tests run it at once)
    Delay = { param([int]$Ms, [scriptblock]$Action) $t = New-Object Windows.Forms.Timer; $t.Interval = [Math]::Max(1, $Ms); $t.Tag = $Action; $t.Add_Tick({ $this.Stop(); $a = $this.Tag; $this.Dispose(); & $a }); $t.Start() }
}
function Get-UpdateAppDir { if ($script:Root) { return [string]$script:Root }; return (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) }

# Called with the staged root. $true when the helper is started (the caller then quits the app).
function Start-UpdateRelaunch([string]$StageRoot, [string]$WorkDir) {
    $appDir = (Get-UpdateAppDir).TrimEnd('\')
    if (-not (Test-Path -LiteralPath (Join-Path $appDir 'TryhardSwitch.ps1')) -or -not (Test-Path -LiteralPath (Join-Path $StageRoot 'TryhardSwitch.ps1'))) { return $false }
    $exe = [string]$env:FASTCONFIG_EXE
    $hidden = $false; if ($script:Upd -and $script:Upd.Auto -and $script:Form) { $hidden = -not (& $script:UpdateIO.Visible) }   # in the tray: stays there
    if ($exe -and (Test-Path -LiteralPath $exe)) { $run = $exe; $runArgs = $(if ($hidden) { '-Minimized' } else { '' }) }
    else {
        $run = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $runArgs = "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$(Join-Path $appDir 'TryhardSwitch.ps1')`""
        if ($hidden) { $runArgs += ' -Minimized' }
    }
    $cmd = Get-UpdateHelperCommand $PID $StageRoot $appDir $WorkDir $run $runArgs
    $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    try { & $script:UpdateIO.Launch $ps "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -EncodedCommand $enc"; return $true } catch { return $false }
}

# ---------------- state and background jobs ----------------
# Status: idle | checking | available | flagged (known problem, nothing to install) | current | failed. Message: the plain one-line error (install), '' otherwise.
$script:Upd = @{ Status = 'idle'; Info = $null; Plan = $null; Target = ''; AutoTried = $false; Auto = $false; Message = '';Busy = $false; Manual = $false; Job = $null; Timer = $null }

function Get-UpdateWorkDir { Join-Path ([IO.Path]::GetTempPath()) 'FastConfig-update' }

# One background job at a time: $Done runs on the window thread with the worker's result (or $null on timeout / error).
function Start-UpdateJob([string[]]$WorkerArgs, [int]$LimitSeconds, [scriptblock]$Done) {
    if (-not (Test-NetAllowedFor $WorkerArgs[1])) { & $Done $null; return }   # offline: nothing is started
    $rs = $null; $ps = $null
    try {
        $rs = [Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace(); $rs.Open()
        $ps = [Management.Automation.PowerShell]::Create(); $ps.Runspace = $rs
        [void]$ps.AddScript($script:UpdateWorker.ToString())
        foreach ($a in $WorkerArgs) { [void]$ps.AddArgument([string]$a) }
        $script:Upd.Job = @{ Ps = $ps; Rs = $rs; Handle = $ps.BeginInvoke(); Done = $Done; Started = [DateTime]::Now; Limit = $LimitSeconds }
    } catch { try { if ($ps) { $ps.Dispose() }; if ($rs) { $rs.Dispose() } } catch { }; & $Done $null; return }
    if (-not $script:Upd.Timer) {
        $t = New-Object Windows.Forms.Timer; $t.Interval = 300
        $t.Add_Tick({ Step-UpdateJob })
        $script:Upd.Timer = $t
    }
    $script:Upd.Timer.Start()
}
function Step-UpdateJob {
    $j = $script:Upd.Job; if (-not $j) { if ($script:Upd.Timer) { $script:Upd.Timer.Stop() }; return }
    $result = $null; $finished = $false
    if ($j.Handle.IsCompleted) {
        $finished = $true
        try { $out = @($j.Ps.EndInvoke($j.Handle)); if ($out.Count) { $result = $out[-1] } } catch { $result = $null }
    } elseif (([DateTime]::Now - $j.Started).TotalSeconds -gt $j.Limit) {
        $finished = $true
        try { [void]$j.Ps.BeginStop($null, $null) } catch { }
    }
    if (-not $finished) { return }
    $script:Upd.Job = $null; $script:Upd.Timer.Stop()
    try { if ($j.Handle.IsCompleted) { $j.Ps.Dispose(); $j.Rs.Dispose() } } catch { }
    try { & $j.Done $result } catch { try { Write-Log WARN "Update: $($_.Exception.Message)" } catch { } }
}

# ---- settings the check keeps: the pending update (so the banner is back at every start) and the automatic install ----
function Get-UpdateSetting([string]$Name) { try { $p = $script:Store.settings.PSObject.Properties[$Name]; if ($p) { return $p.Value } } catch { }; return $null }
function Set-UpdateSetting([string]$Name, $Value) {
    try {
        $s = $script:Store.settings
        if ($s.PSObject.Properties[$Name]) { $s.$Name = $Value } else { $s | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force }
        Save-Store
    } catch { }
}
# 'Install updates automatically' (Settings > Updates, on by default).
function Test-UpdateAutoSetting { return ((Get-UpdateSetting 'updateAuto') -eq $true) }
function Set-UpdateAutoSetting([bool]$On) {
    if ($On) { Set-UpdateSetting 'updateAutoTried' '' }   # switched on again: one more try for a version that failed
    Set-UpdateSetting 'updateAuto' $On
}

# latest.json text + the plan it gives, into the state. $false when there is nothing to offer.
function Set-UpdatePending($Info, $Plan) {
    $s = $script:Upd
    # 'available' = something to install; 'flagged' = this version has a known problem but nothing newer is installable (notice only)
    if ($Plan -and $Plan.Choices.Count) { $s.Info = $Info; $s.Plan = $Plan; $s.Status = 'available'; return $true }
    if ($Plan -and $Plan.Flagged) { $s.Info = $Info; $s.Plan = $Plan; $s.Status = 'flagged'; return $true }
    return $false
}
# The update found by an earlier check (kept in settings.updateManifest): shown again at once, also offline. Forgotten once
# this version has caught up.
function Restore-UpdatePending {
    if ($script:Upd.Info) { return $false }
    $text = [string](Get-UpdateSetting 'updateManifest')
    if (-not $text) { return $false }
    $info = ConvertFrom-UpdateManifest $text
    $plan = $null; if ($info) { try { $plan = Get-UpdatePlan $info } catch { $plan = $null } }
    if (-not $info -or -not (Set-UpdatePending $info $plan)) { Set-UpdateSetting 'updateManifest' ''; return $false }
    Sync-UpdateUi
    return $true
}

# Check. At every start of the real app (and from the Settings button, -Force, which says what happened). Silent on failure.
function Start-UpdateCheck([switch]$Force) {
    $s = $script:Upd
    if ($s.Job -or $s.Busy) { return $false }
    if (-not (Test-UpdateConfigured)) { return $false }
    if (-not (Test-NetAllowedFor (Get-UpdateUrl))) { Sync-UpdateUi; return $false }   # offline: no check, and no saved offer shown
    if (-not $Force) {
        if ($script:Headless) { return $false }
        [void](Restore-UpdatePending)
    }
    $s.Manual = [bool]$Force; $s.Message = ''
    if ($Force -or -not $s.Info) { $s.Status = 'checking' }   # a known update stays on screen while checking again
    try { $script:Store.settings.updateCheckedAt = [DateTime]::Now.ToString('o'); Save-Store } catch { }
    Sync-UpdateUi
    Start-UpdateJob @('check', (Get-UpdateUrl), '3000') 8 { param($r) Complete-UpdateCheck $r }
    return $true
}
function Complete-UpdateCheck($R) {
    $s = $script:Upd; $info = $null
    if ($R -and $R.Ok) { $info = ConvertFrom-UpdateManifest ([string]$R.Text) }
    $plan = $null
    if ($info) { try { $plan = Get-UpdatePlan $info } catch { $plan = $null } }
    if ($info -and $plan) {
        $s.Message = ''
        if (Set-UpdatePending $info $plan) { Set-UpdateSetting 'updateManifest' ([string]$R.Text) }
        else { $s.Status = 'current'; $s.Info = $null; $s.Plan = $null; Set-UpdateSetting 'updateManifest' ''; Set-UpdateSetting 'updateAutoTried' '' }
    } else {
        # no answer: what was already known stays
        if ($s.Info) { [void](Set-UpdatePending $s.Info $s.Plan); if ($s.Manual) { $s.Message = (Tx 'Could not check for updates.') } }
        else { $s.Status = $(if ($s.Manual) { 'failed' } else { 'idle' }) }
        try { Write-Log INFO 'Update check: no usable answer' } catch { }
    }
    try { $script:Store.settings.updateLastResult = $(if (-not $info) { 'fail' } elseif ($plan -and ($plan.Choices.Count -or $plan.Flagged)) { 'available' } else { 'current' }); Save-Store } catch { }
    Sync-UpdateUi
    # installs by itself: an extreme problem always, any newer version when the setting is on; only after a fresh answer
    if ($info -and $plan -and $plan.Choices.Count -and -not $s.AutoTried -and -not $s.Busy) {
        if (($plan.Flagged -and $plan.Severity -eq 'extreme') -or (Test-UpdateAutoSetting)) { [void](Start-UpdateAuto) }
    }
}

# Why an automatic install must not happen now ('' = it may): a configuration is Active, a game is running, this version was
# already tried once (a failed install never loops: the banner stays), or the app runs from a source tree.
function Get-UpdateAutoBlock([string]$Version, [switch]$Running) {
    if ($script:Store -and $script:Store.state.active) { return 'active' }
    if (& $script:UpdateIO.GameRunning) { return 'game' }
    if (-not $Running -and [string](Get-UpdateSetting 'updateAutoTried') -ceq $Version) { return 'tried' }
    if (Test-Path -LiteralPath (Join-Path (Get-UpdateAppDir) 'tests')) { return 'sources' }
    return ''
}

# The Update buttons: download, check, extract, hand over to the helper, quit. Only ever from a click.
# -Kind 'fix' | 'latest' picks one of the plan's choices; no kind = the newest (the only one when the version is not flagged).
function Start-UpdateAuto {
    $s = $script:Upd
    if ($s.AutoTried -or $s.Busy -or $s.Job -or -not $s.Plan -or -not @($s.Plan.Choices).Count) { return $false }
    if (Get-UpdateAutoBlock ([string]$s.Plan.Choices[0].Version)) { return $false }
    $s.AutoTried = $true; $s.Auto = $true
    Sync-UpdateUi
    $go = {
        $s2 = $script:Upd; $v = [string]$(if ($s2.Plan -and @($s2.Plan.Choices).Count) { $s2.Plan.Choices[0].Version })
        if (-not $v -or (Get-UpdateAutoBlock $v)) { $s2.Auto = $false; Sync-UpdateUi; return }
        Set-UpdateSetting 'updateAutoTried' $v   # written first: whatever happens next, this version is not tried again by itself
        if (-not (Start-UpdateInstall 'first')) { $s2.Auto = $false; Sync-UpdateUi }
    }
    $wait = if (& $script:UpdateIO.Visible) { 3000 } else { 1 }   # a visible window shows the message for ~3 s first
    try { & $script:UpdateIO.Delay $wait $go } catch { $s.Auto = $false; Sync-UpdateUi; return $false }
    return $true
}
function Start-UpdateInstall([string]$Kind = '') {
    $s = $script:Upd
    if ($s.Busy -or $s.Job -or -not $s.Info) { return $false }
    $choices = @(); if ($s.Plan) { $choices = @($s.Plan.Choices) }
    if (-not $choices.Count) { return $false }
    if (-not (Test-NetAllowedFor ([string]$choices[0].Zip))) { Sync-UpdateUi; return $false }
    $pick = $choices[$choices.Count - 1]
    if ($Kind -eq 'first') { $pick = $choices[0] }   # the automatic one: just above, never skipping ahead (Choices[0] = fixedIn / next above, or the newest when it is the only fix)
    elseif ($Kind) { $pick = $choices | Where-Object { $_.Kind -eq $Kind } | Select-Object -First 1; if (-not $pick) { return $false } }
    if ($script:Store -and $script:Store.state.active) { $s.Message = (Tx 'Go back to normal first, then update.'); Sync-UpdateUi; return $false }
    $s.Busy = $true; $s.Message = ''; $s.Target = [string]$pick.Version
    Sync-UpdateUi
    Start-UpdateJob @('stage', [string]$pick.Zip, [string]$pick.Sha256, (Get-UpdateWorkDir)) 900 { param($r) Complete-UpdateInstall $r }
    return $true
}
function Get-UpdateErrorText([string]$Code) {
    switch ($Code) {
        'hash'    { Tx 'The download is damaged. Nothing was changed.' }
        'extract' { Tx 'The update file could not be opened. Nothing was changed.' }
        'layout'  { Tx 'The update file looks wrong. Nothing was changed.' }
        default   { Tx 'Could not download the update. Nothing was changed.' }
    }
}
function Complete-UpdateInstall($R) {
    $s = $script:Upd
    if (-not $R) { $s.Busy = $false; $s.Auto = $false; $s.Message = (Get-UpdateErrorText 'download'); Sync-UpdateUi; return }
    if (-not $R.Ok) {
        $s.Busy = $false; $s.Auto = $false; $s.Message = (Get-UpdateErrorText ([string]$R.Code)); Sync-UpdateUi
        try { Write-Log WARN "Update stopped: $($R.Code)" } catch { }
        return
    }
    # the download can take a while: an automatic install never restarts the app under a game or an Active configuration
    if ($s.Auto -and (Get-UpdateAutoBlock $s.Target -Running)) {
        $s.Busy = $false; $s.Auto = $false; Set-UpdateSetting 'updateAutoTried' ''; Sync-UpdateUi; return
    }
    if (-not (Start-UpdateRelaunch ([string]$R.Root) (Get-UpdateWorkDir))) {
        $s.Busy = $false; $s.Auto = $false; $s.Message = (Tx 'Could not start the update. Nothing was changed.'); Sync-UpdateUi; return
    }
    try { Write-Log INFO "Update $($s.Target): staged, restarting" } catch { }
    & $script:UpdateIO.Quit
}

# ---------------- UI: Home pill and Settings card ----------------
# A flagged running version (known problem) shows the notice instead of the plain "Update x available" pill, with one or two
# buttons: 'Update to <fix>' and 'Update to the latest (<latest>)' (one 'Update to <v>' when both are the same version).
function Test-UpdateSmall { $s = $script:Upd; return [bool]($s.Info -and $s.Plan -and $s.Plan.Small -and -not $s.Plan.Flagged -and $s.Status -eq 'available') }
function Test-UpdateNotice { $s = $script:Upd; return [bool]($s.Info -and $s.Plan -and $s.Plan.Flagged -and $s.Status -in @('available', 'flagged')) }
function Get-UpdateNoticeText([int]$Max = 0) {
    $reason = ([string]$script:Upd.Plan.Reason).Trim().TrimEnd('.', ' ')
    if ($Max -gt 0 -and $reason.Length -gt $Max) { $reason = $reason.Substring(0, $Max - 3).TrimEnd() + '...' }
    if (-not $reason) { return (Tx 'This version has a known problem.') }
    return (Tx 'This version has a known problem: {0}.' $reason)
}
function Get-UpdateAutoText {
    $reason = ([string]$script:Upd.Plan.Reason).Trim().TrimEnd('.', ' ')
    if (-not $reason) { return (Tx 'Updating because this version has a serious problem.') }
    return (Tx 'Updating because this version has a serious problem: {0}.' $reason)
}
# Button captions for the plan: @(first, second); second is '' when there is a single choice.
function Get-UpdateChoiceLabels {
    $c = @(); if ($script:Upd.Plan) { $c = @($script:Upd.Plan.Choices) }
    if ($c.Count -ge 2) { return @((Tx 'Update to {0}' $c[0].Version), (Tx 'Update to the latest ({0})' $c[1].Version)) }
    if ($c.Count -eq 1) { return @($(if ((Test-UpdateNotice) -and $script:Upd.Plan.Severity -ne 'minor') { Tx 'Update to {0}' $c[0].Version } else { Tx 'Update' }), '') }
    return @('', '')
}
function Get-UpdateStatusText {
    $s = $script:Upd
    if ((Test-UpdateConfigured) -and -not (Test-NetAllowedFor (Get-UpdateUrl))) { return (Tx 'Offline: FastConfig does not check for updates.') }
    if ($s.Auto -and $s.Plan -and -not $s.Message) { if ($s.Plan.Flagged) { return (Get-UpdateAutoText) }; return (Tx 'Updating...') }
    if ($s.Busy) { return (Tx 'Updating...') }
    if ($s.Message) { if (Test-UpdateNotice) { return ((Get-UpdateNoticeText) + ' ' + $s.Message) }; return $s.Message }   # a failed install keeps the reason in view
    if (Test-UpdateNotice) { return (Get-UpdateNoticeText) }
    switch ($s.Status) {
        'checking'  { return (Tx 'Checking...') }
        'available' { if (Test-UpdateSmall) { return (Tx 'Small update available: {0}' $s.Info.Version) }; return (Tx 'Update {0} available' $s.Info.Version) }
        'current'   { return (Tx 'You are up to date.') }
        'failed'    { return (Tx 'Could not check for updates.') }
    }
    return ''
}
function Move-UpdateBanner {
    $p = $script:UI.UpdBanner; if ($p -and -not $p.IsDisposed -and $p.Parent) { $p.Left = [Math]::Max(0, $p.Parent.ClientSize.Width - $p.Width - 24); $p.Top = 10 }
}
function Sync-UpdateUi {
    $u = $script:UI; if (-not $u) { return }
    $s = $script:Upd
    $online = Test-NetAllowedFor (Get-UpdateUrl)
    $avail = [bool]($online -and $s.Info -and ($s.Status -in @('available', 'flagged')))
    $notice = $online -and (Test-UpdateNotice)
    $hasChoice = [bool]($online -and $s.Plan -and @($s.Plan.Choices).Count)
    $lb = Get-UpdateChoiceLabels
    $two = [bool]$lb[1]
    $text = Get-UpdateStatusText
    try {
        if ($u.UpdBanner -and -not $u.UpdBanner.IsDisposed) {
            $b = $u.UpdBanner
            if ($notice) {
                $b.Size = New-Object Drawing.Size(420, $(if ($hasChoice) { 108 } else { 66 }))
                $u.UpdBannerText.SetBounds(14, 8, 392, 52); $u.UpdBannerText.AutoEllipsis = $false; $u.UpdBannerText.TextAlign = 'TopLeft'
                $u.UpdBannerText.Text = $(if ($s.Busy -or $s.Message -or $s.Auto) { $text } else { Get-UpdateNoticeText 110 })
                $u.UpdBannerBtn.SetBounds(14, 66, 190, 30); $u.UpdBannerBtn2.SetBounds(214, 66, 190, 30)
            } else {
                $b.Size = New-Object Drawing.Size(300, 44)
                $u.UpdBannerText.SetBounds(14, 10, 170, 24); $u.UpdBannerText.AutoEllipsis = $true; $u.UpdBannerText.TextAlign = 'MiddleLeft'
                $u.UpdBannerText.Text = $text
                $u.UpdBannerBtn.SetBounds(196, 7, 90, 30)
            }
            $u.UpdBannerBtn.Text = $lb[0]; $u.UpdBannerBtn.Visible = $hasChoice; $u.UpdBannerBtn.Enabled = -not $s.Busy
            $u.UpdBannerBtn2.Text = $lb[1]; $u.UpdBannerBtn2.Visible = ($hasChoice -and $two); $u.UpdBannerBtn2.Enabled = -not $s.Busy
            Move-UpdateBanner
            $showB = $avail   # on Home at every start while an update waits (a small one too)
            $b.Visible = $showB
            if ($showB) { $b.BringToFront() }
        }
        if ($u.UpdCard -and -not $u.UpdCard.IsDisposed) {
            $line = $text
            if ($avail -and -not $notice -and -not $s.Busy -and -not $s.Message -and $s.Info.Notes) { $line = "$text. $($s.Info.Notes)" }
            $c = $u.UpdCard
            $want = $(if ($notice -and $hasChoice) { 164 } else { 128 })
            if ($u.UpdAuto) { $u.UpdAuto.Top = $want - 42; $was = $script:Loading; $script:Loading = $true; try { $u.UpdAuto.Checked = Test-UpdateAutoSetting } finally { $script:Loading = $was } }
            if ($notice) {
                $u.UpdText.SetBounds(22, 44, 716, $(if ($hasChoice) { 36 } else { 30 })); $u.UpdText.AutoEllipsis = $false; $u.UpdText.TextAlign = 'TopLeft'
                $u.UpdInstall.SetBounds(22, 88, 220, 30); $u.UpdInstall2.SetBounds(252, 88, 240, 30)
                if (-not $hasChoice) { $u.UpdCheck.SetBounds(540, 40, 190, 30) } else { $u.UpdCheck.SetBounds(540, 88, 190, 30) }
            } else {
                $u.UpdText.SetBounds(22, 44, 400, 30); $u.UpdText.AutoEllipsis = $true; $u.UpdText.TextAlign = 'MiddleLeft'
                $u.UpdInstall.SetBounds(438, 40, 90, 30); $u.UpdCheck.SetBounds(540, 40, 190, 30)
            }
            $u.UpdText.Text = $line
            $u.UpdInstall.Text = $lb[0]; $u.UpdInstall.Visible = $hasChoice; $u.UpdInstall.Enabled = -not $s.Busy
            $u.UpdInstall2.Text = $lb[1]; $u.UpdInstall2.Visible = ($hasChoice -and $two); $u.UpdInstall2.Enabled = -not $s.Busy
            $u.UpdCheck.Enabled = $online -and -not ($s.Busy -or $s.Status -eq 'checking')
            if ($u.UpdAuto) { $u.UpdAuto.Enabled = $online }
            if ($c.Height -ne $want) {
                $c.Height = $want; $c.Invalidate()
                if (Test-Path Function:\Update-SettingsLayout) { try { Update-SettingsLayout } catch { } }   # the cards below move
            }
        }
    } catch { }
}
function Add-UpdateBanner($Pg) {
    $u = $script:UI
    if (-not (Test-UpdateConfigured)) { return }
    $c = Add-Card $Pg '' 0 10 300 44
    $c.Anchor = 'Top, Right'
    $u.UpdBanner = $c
    $u.UpdBannerText = Add-Text $c '' 14 10 170 24 9.5 'Text'; $u.UpdBannerText.TextAlign = 'MiddleLeft'; $u.UpdBannerText.AutoEllipsis = $true
    $u.UpdBannerBtn = Add-Btn $c (Tx 'Update') 196 7 90 30 -Primary
    $u.UpdBannerBtn.Add_Click({ [void](Start-UpdateInstall $(if (@($script:Upd.Plan.Choices).Count -ge 2) { 'fix' } else { '' })) })
    $u.UpdBannerBtn2 = Add-Btn $c '' 214 66 190 30
    $u.UpdBannerBtn2.Visible = $false
    $u.UpdBannerBtn2.Add_Click({ [void](Start-UpdateInstall 'latest') })
    $Pg.Add_Resize({ Move-UpdateBanner }); Move-UpdateBanner
    $c.Visible = $false
    Sync-UpdateUi
}
function Add-UpdateCard($Pg) {
    $u = $script:UI
    if (-not (Test-UpdateConfigured)) { return }   # no real URL: no card, nothing to click
    $c = Add-Card $Pg '' 40 0 760 128; [void]$u.SCards.Add($c)
    $u.UpdCard = $c
    $u.UpdAuto = Add-Switch $c (Tx 'Install updates automatically') 17 86 500
    $u.UpdAuto.Add_CheckedChanged({ if (-not $script:Loading) { Set-UpdateAutoSetting ([bool]$this.Checked) } })
    [void](Add-Caption $c (Tx 'Updates') 22 14 200)
    $u.UpdText = Add-Text $c '' 22 44 400 30 9.5 'Muted'; $u.UpdText.TextAlign = 'MiddleLeft'; $u.UpdText.AutoEllipsis = $true
    $u.UpdInstall = Add-Btn $c (Tx 'Update') 438 40 90 30 -Primary
    $u.UpdInstall.Visible = $false
    $u.UpdInstall.Add_Click({ [void](Start-UpdateInstall $(if (@($script:Upd.Plan.Choices).Count -ge 2) { 'fix' } else { '' })) })
    $u.UpdInstall2 = Add-Btn $c '' 252 88 240 30
    $u.UpdInstall2.Visible = $false
    $u.UpdInstall2.Add_Click({ [void](Start-UpdateInstall 'latest') })
    $u.UpdCheck = Add-Btn $c (Tx 'Check for updates') 540 40 190 30
    $u.UpdCheck.Add_Click({ [void](Start-UpdateCheck -Force) })
    Sync-UpdateUi
}
