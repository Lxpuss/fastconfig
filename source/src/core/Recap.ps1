# Session recap (module 'recap', off until switched on): how long a game stayed open, shown on a card when it closes.
#   settings.recap : on, cardSeconds (how long the card stays, 0 = until closed), minMinutes (shorter sessions: no card, no history)
#   recap.json     : in the data folder: the sessions being watched (live), today's seconds, the history
# Only the process list is read (the game is never opened). Only time this app really saw is counted: the ticks while the
# game runs, never the gap while FastConfig was closed or the PC asleep.
# No UI here (the card is src\ui\RecapCard.cs, the page and the card glue are src\app\RecapPage.ps1).

$script:RecapCardChoices = @(6, 10, 15, 30, 0)
$script:RecapMinChoices = @(1, 3, 5, 10, 20)
$script:RecapHistoryMax = 30
$script:RecapTickMax = 30        # s: a longer hole between two ticks (sleep, stall, restart) is not counted
$script:RecapResumeMax = 300     # s: after a restart, a session seen longer ago than this is not the same one
$script:RecapGrace = 6           # s: the game must stay gone this long (launcher relaunch, two process names)
$script:RecapSaveEvery = 20      # s
$script:RecapFpsMin = 30         # FPS samples needed before an average is shown
$script:RecapSkipExes = @('javaw')   # any Java program: counted only when the user added it as a game

$script:Recap = @{ Data = $null; Dirty = $false; SavedAt = [datetime]::MinValue; Index = $null; IndexRef = $null; Pending = $null; PendingAt = [datetime]::MinValue; CfgRef = $null }

# ---------- Settings ----------
function Get-RecapValue($Raw, [string]$Name) { if ($null -eq $Raw -or $Raw -is [string] -or $Raw -is [ValueType]) { return $null }; $p = $Raw.PSObject.Properties[$Name]; if ($p) { return $p.Value }; return $null }
function Get-RecapChoice($Value, [int[]]$Allowed, [int]$Default) {
    if ($Value -is [int] -or $Value -is [long] -or $Value -is [double] -or $Value -is [decimal]) { foreach ($a in $Allowed) { if ([double]$Value -eq $a) { return $a } } }
    return $Default
}
function ConvertTo-RecapConfig($Raw) {
    $on = Get-RecapValue $Raw 'on'
    [pscustomobject][ordered]@{
        on          = [bool]($on -is [bool] -and $on)
        cardSeconds = Get-RecapChoice (Get-RecapValue $Raw 'cardSeconds') $script:RecapCardChoices 10
        minMinutes  = Get-RecapChoice (Get-RecapValue $Raw 'minMinutes') $script:RecapMinChoices 3
    }
}
# The live config object, cleaned once and kept in the settings.
function Get-RecapConfig {
    $s = $script:Store.settings
    $p = $s.PSObject.Properties['recap']
    if ($p -and $null -ne $p.Value -and [object]::ReferenceEquals($p.Value, $script:Recap.CfgRef)) { return $p.Value }
    $c = ConvertTo-RecapConfig $(if ($p) { $p.Value } else { $null })
    if ($p) { $s.recap = $c } else { $s | Add-Member -NotePropertyName recap -NotePropertyValue $c -Force }
    $script:Recap.CfgRef = $c
    return $c
}

# ---------- Known games ----------
# Every game the app knows: the catalogue, the listed games, the known process names, the picked games and the watch list.
# Array of { Id; Name; Exes }; one process name belongs to one entry.
function Get-RecapGameIndex {
    $s = $script:Store.settings
    $ref = @($s.games, $s.gameProfiles, $script:Store.games)
    $old = $script:Recap.IndexRef
    if ($null -ne $script:Recap.Index -and $old -and [object]::ReferenceEquals($old[0], $ref[0]) -and [object]::ReferenceEquals($old[1], $ref[1]) -and [object]::ReferenceEquals($old[2], $ref[2])) { return $script:Recap.Index }
    $byName = [ordered]@{}; $used = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $add = {
        param([string]$Id, [string]$Name, $Exes, [bool]$Picked)
        if (-not $Name) { return }
        foreach ($e in @($Exes)) {
            $x = [string]$e
            if (-not $x -or (-not $Picked -and $script:RecapSkipExes -contains $x) -or $used.Contains($x)) { continue }
            $k = $Name.ToLowerInvariant()
            if (-not $byName.Contains($k)) { $byName[$k] = [pscustomobject]@{ Id = $Id; Name = $Name; Exes = (New-Object Collections.Generic.List[string]) } }
            $byName[$k].Exes.Add($x); [void]$used.Add($x)
        }
    }
    foreach ($gid in @(Get-SelectedGameIds)) { $g = Get-GameInfo $gid; if ($g) { & $add ([string]$g.Id) ([string]$g.Name) $g.Exes $true } }
    foreach ($g in @($script:GameCatalog) + @($script:GameListedAll)) { if ($g) { & $add ([string]$g.id) ([string]$g.name) $g.exes $false } }
    foreach ($e in @($script:KnownGames.Keys)) { & $add ('exe:' + ([string]$e).ToLowerInvariant()) ([string]$script:KnownGames[$e]) @($e) $false }
    foreach ($g in @($script:Store.games)) { if ($g -and $g.exe -and $g.enabled) { & $add ('exe:' + ([string]$g.exe).ToLowerInvariant()) $(if ($g.name) { [string]$g.name } else { [string]$g.exe }) @($g.exe) $true } }
    $script:Recap.Index = @($byName.Values); $script:Recap.IndexRef = $ref
    return $script:Recap.Index
}

# The known games that have a process in $Names.
function Get-RecapRunning($Names) {
    $set = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($n in @($Names)) { if ($n) { [void]$set.Add([string]$n) } }
    $r = New-Object Collections.ArrayList
    foreach ($g in @(Get-RecapGameIndex)) { foreach ($e in $g.Exes) { if ($set.Contains($e)) { [void]$r.Add($g); break } } }
    return $r.ToArray()
}

# ---------- Data file ----------
function Get-RecapPath { Join-Path $script:App.DataDir 'recap.json' }
function New-RecapData { @{ Live = [ordered]@{}; Days = @{}; Sessions = (New-Object Collections.ArrayList) } }

function ConvertFrom-RecapTime($Text) {
    if ($Text -is [datetime]) { return $Text.ToUniversalTime() }
    $d = [datetime]::MinValue
    if ([datetime]::TryParse([string]$Text, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind, [ref]$d)) { return $d.ToUniversalTime() }
    return $null
}
function Get-RecapNumber($V, [double]$Max) {
    if ($V -is [bool] -or $V -isnot [ValueType]) { return 0 }
    $d = [double]$V; if ([double]::IsNaN($d) -or $d -lt 0) { return 0 }
    return [Math]::Min($Max, $d)
}
function ConvertTo-RecapText($V) { $t = (([string]$V) -replace '[\x00-\x1F\x7F]', '').Trim(); if ($t.Length -gt 60) { $t = $t.Substring(0, 60) }; return $t }

# File content (anything) -> clean data.
function ConvertTo-RecapData($O) {
    $d = New-RecapData
    foreach ($e in @(Get-RecapValue $O 'live') | Select-Object -First 8) {
        $id = ConvertTo-RecapText (Get-RecapValue $e 'id'); $start = ConvertFrom-RecapTime (Get-RecapValue $e 'start'); $seen = ConvertFrom-RecapTime (Get-RecapValue $e 'seen')
        if (-not $id -or $null -eq $start -or $null -eq $seen) { continue }
        $d.Live[$id] = [pscustomobject]@{ Id = $id; Name = ConvertTo-RecapText (Get-RecapValue $e 'name'); Exes = @(); Start = $start; Seen = $seen
            Sec = (Get-RecapNumber (Get-RecapValue $e 'sec') 604800); FpsSum = (Get-RecapNumber (Get-RecapValue $e 'fpsSum') 1e12); FpsN = [int](Get-RecapNumber (Get-RecapValue $e 'fpsN') 1e7); Gone = $null; Loaded = $true }
    }
    foreach ($e in @(Get-RecapValue $O 'days') | Select-Object -First 200) {
        $day = [string](Get-RecapValue $e 'day'); $id = ConvertTo-RecapText (Get-RecapValue $e 'id')
        if ($day -match '^\d{4}-\d{2}-\d{2}$' -and $id) { $d.Days["$day|$id"] = [double](Get-RecapNumber (Get-RecapValue $e 'sec') 86400) }
    }
    foreach ($e in @(Get-RecapValue $O 'sessions') | Select-Object -Last $script:RecapHistoryMax) {
        $name = ConvertTo-RecapText (Get-RecapValue $e 'name'); $end = ConvertFrom-RecapTime (Get-RecapValue $e 'end')
        if (-not $name -or $null -eq $end) { continue }
        [void]$d.Sessions.Add([pscustomobject]@{ Id = ConvertTo-RecapText (Get-RecapValue $e 'id'); Name = $name; End = $end
                Sec = [int](Get-RecapNumber (Get-RecapValue $e 'sec') 604800); Fps = [int](Get-RecapNumber (Get-RecapValue $e 'fps') 100000)
                Clips = [int](Get-RecapNumber (Get-RecapValue $e 'clips') 100000); Shots = [int](Get-RecapNumber (Get-RecapValue $e 'shots') 100000); Videos = [int](Get-RecapNumber (Get-RecapValue $e 'videos') 100000) })
    }
    return $d
}

function Get-RecapData {
    if ($null -ne $script:Recap.Data) { return $script:Recap.Data }
    $o = $null
    $p = Get-RecapPath
    if (Test-Path -LiteralPath $p) {
        try { $o = [IO.File]::ReadAllText($p) | ConvertFrom-Json } catch { Write-Log WARN "Session recap file unreadable: $($_.Exception.Message)" }
    }
    $script:Recap.Data = ConvertTo-RecapData $o
    return $script:Recap.Data
}

function Save-RecapData {
    if ($null -eq $script:Recap.Data) { return }
    $d = $script:Recap.Data
    $live = @(foreach ($e in @($d.Live.Values)) { [ordered]@{ id = $e.Id; name = $e.Name; start = $e.Start.ToString('o'); seen = $e.Seen.ToString('o'); sec = [Math]::Round($e.Sec, 1); fpsSum = [Math]::Round($e.FpsSum, 1); fpsN = $e.FpsN } })
    $days = @(foreach ($k in @($d.Days.Keys)) { $a = $k -split '\|', 2; [ordered]@{ day = $a[0]; id = $a[1]; sec = [Math]::Round($d.Days[$k], 1) } })
    $sessions = @(foreach ($s in $d.Sessions) { [ordered]@{ id = $s.Id; name = $s.Name; end = $s.End.ToString('o'); sec = $s.Sec; fps = $s.Fps; clips = $s.Clips; shots = $s.Shots; videos = $s.Videos } })
    $p = Get-RecapPath
    try {
        $json = [ordered]@{ version = 1; live = $live; days = $days; sessions = $sessions } | ConvertTo-Json -Depth 5 -Compress
        [IO.File]::WriteAllText("$p.tmp", $json, (New-Object Text.UTF8Encoding $false))
        if ([IO.File]::Exists($p)) { [IO.File]::Replace("$p.tmp", $p, [NullString]::Value) } else { [IO.File]::Move("$p.tmp", $p) }
        $script:Recap.Dirty = $false; $script:Recap.SavedAt = [datetime]::UtcNow
    } catch { Write-Log WARN "Session recap not saved: $($_.Exception.Message)" }
}

# ---------- What happened during a session ----------
# Files of one capture module written between two moments (their name carries the time, src\core\Captures.ps1).
function Get-RecapFileCount([string]$Folder, [string[]]$Words, [string]$Ext, [datetime]$From, [datetime]$To) {
    if (-not $Folder -or -not [IO.Directory]::Exists($Folder)) { return 0 }
    $rx = '^(?:' + (($Words | ForEach-Object { [regex]::Escape($_) }) -join '|') + ') (\d{4}-\d{2}-\d{2} \d{2}-\d{2}-\d{2})(?: \(\d+\))?\.' + $Ext + '$'
    $n = 0
    try {
        foreach ($f in [IO.Directory]::EnumerateFiles($Folder, "*.$Ext")) {
            if ([IO.Path]::GetFileName($f) -notmatch $rx) { continue }
            $t = [datetime]::ParseExact($Matches[1], 'yyyy-MM-dd HH-mm-ss', [Globalization.CultureInfo]::InvariantCulture)
            if ($t -ge $From.AddSeconds(-1) -and $t -le $To.AddSeconds(1)) { $n++ }
        }
    } catch { Write-Log WARN "Session recap, folder not read: $($_.Exception.Message)" }
    return $n
}
# { Clips; Shots; Videos } (0 when the capture modules are not there).
function Get-RecapMedia([datetime]$StartUtc, [datetime]$EndUtc) {
    $r = [pscustomobject]@{ Clips = 0; Shots = 0; Videos = 0 }
    if (-not (Get-Command Get-CaptureFolder -ErrorAction SilentlyContinue)) { return $r }
    $from = $StartUtc.ToLocalTime(); $to = $EndUtc.ToLocalTime()
    try {
        $r.Clips = Get-RecapFileCount (Get-CaptureFolder 'clips') @('Clip', (Tx 'Clip')) 'mp4' $from $to
        $r.Videos = Get-RecapFileCount (Get-CaptureFolder 'screenrec') @('Recording', (Tx 'Recording')) 'mp4' $from $to
        $r.Shots = Get-RecapFileCount (Get-CaptureFolder 'screenshot') @('Screenshot', (Tx 'Screenshot')) 'png' $from $to
    } catch { Write-Log WARN "Session recap, captures not counted: $($_.Exception.Message)" }
    return $r
}

# The FPS measured now, if the FPS counter runs and it measures one of the running games. -1 = no real number.
function Get-RecapFpsSample($Running) {
    if (-not (Get-Command Test-FpsHelperOn -ErrorAction SilentlyContinue) -or -not (Test-FpsHelperOn)) { return $null }
    try {
        $f = Get-FpsReading
        if ($f.State -ne 'ok' -or $f.Fps -lt 1 -or $f.Fps -gt 100000) { return $null }
        $name = [IO.Path]::GetFileName([string]$f.Name) -replace '(?i)\.exe$', ''
        foreach ($g in @($Running)) { if ($g.Exes -contains $name) { return [pscustomobject]@{ Id = $g.Id; Fps = [double]$f.Fps } } }
    } catch { }
    return $null
}

# ---------- The watch ----------
function Get-RecapToday([string]$Id, [datetime]$Now = (Get-Date)) {
    $d = Get-RecapData
    $k = $Now.ToString('yyyy-MM-dd') + "|$Id"
    if ($d.Days.ContainsKey($k)) { return [int]$d.Days[$k] }
    return 0
}
function Add-RecapDay($Data, [string]$Id, [double]$Seconds, [datetime]$Now) {
    $k = $Now.ToString('yyyy-MM-dd') + "|$Id"
    if (-not $Data.Days.ContainsKey($k)) {
        $keep = $Now.Date.AddDays(-7).ToString('yyyy-MM-dd')
        foreach ($old in @($Data.Days.Keys)) { if ($old.Substring(0, 10) -lt $keep) { $Data.Days.Remove($old) } }
        $Data.Days[$k] = 0.0
    }
    $Data.Days[$k] = [Math]::Min(86400.0, $Data.Days[$k] + $Seconds)
}

# One session is over: into the history (when long enough). Returns what the card shows, or $null.
function Complete-RecapSession($Data, $Live, $Config) {
    $Data.Live.Remove($Live.Id)
    $sec = [int][Math]::Floor($Live.Sec)
    if ($sec -lt $Config.minMinutes * 60) { return $null }
    $media = Get-RecapMedia $Live.Start $Live.Seen
    $fps = if ($Live.FpsN -ge $script:RecapFpsMin) { [int][Math]::Round($Live.FpsSum / $Live.FpsN) } else { 0 }
    $s = [pscustomobject]@{ Id = $Live.Id; Name = $Live.Name; End = $Live.Seen; Sec = $sec; Fps = $fps; Clips = $media.Clips; Shots = $media.Shots; Videos = $media.Videos }
    [void]$Data.Sessions.Add($s)
    while ($Data.Sessions.Count -gt $script:RecapHistoryMax) { $Data.Sessions.RemoveAt(0) }
    return $s
}

# One look at the running games. Returns the sessions that just ended and deserve a card.
function Step-Recap($Running, [datetime]$Now = (Get-Date)) {
    $d = Get-RecapData; $cfg = Get-RecapConfig
    $utc = $Now.ToUniversalTime(); $done = @(); $changed = $false
    $byId = @{}; foreach ($g in @($Running)) { $byId[$g.Id] = $g }
    # sessions read from the file: go on only when the game still runs and it was seen a moment ago
    foreach ($e in @($d.Live.Values | Where-Object { $_.Loaded })) {
        $e.Loaded = $false
        $gap = ($utc - $e.Seen).TotalSeconds
        if (-not $byId.ContainsKey($e.Id) -or $gap -gt $script:RecapResumeMax -or $gap -lt -60) {
            [void](Complete-RecapSession $d $e $cfg); $changed = $true   # kept in the history with the time seen, no card
        } else { $e.Seen = $utc }
    }
    foreach ($id in @($byId.Keys)) {
        $g = $byId[$id]
        if (-not $d.Live.Contains($id)) {
            $d.Live[$id] = [pscustomobject]@{ Id = $id; Name = $g.Name; Exes = @($g.Exes); Start = $utc; Seen = $utc; Sec = 0.0; FpsSum = 0.0; FpsN = 0; Gone = $null; Loaded = $false }
            $changed = $true; continue
        }
        $e = $d.Live[$id]; $e.Gone = $null
        $dt = ($utc - $e.Seen).TotalSeconds
        if ($dt -gt 0 -and $dt -le $script:RecapTickMax) { $e.Sec += $dt; Add-RecapDay $d $id $dt $Now }
        if ($dt -ne 0) { $e.Seen = $utc; $script:Recap.Dirty = $true }
    }
    $f = Get-RecapFpsSample $Running
    if ($f -and $d.Live.Contains($f.Id)) { $d.Live[$f.Id].FpsSum += $f.Fps; $d.Live[$f.Id].FpsN++ }
    foreach ($e in @($d.Live.Values)) {
        if ($byId.ContainsKey($e.Id)) { continue }
        if ($null -eq $e.Gone) { $e.Gone = $utc; continue }
        if (($utc - $e.Gone).TotalSeconds -ge $script:RecapGrace) {
            $s = Complete-RecapSession $d $e $cfg; $changed = $true
            if ($s) { $done += $s }
        }
    }
    if ($changed -or ($script:Recap.Dirty -and ([datetime]::UtcNow - $script:Recap.SavedAt).TotalSeconds -ge $script:RecapSaveEvery)) { Save-RecapData }
    return $done
}

# Module switched off: what was being watched is forgotten (nothing is counted while it is off).
function Stop-RecapWatch {
    $script:Recap.Pending = $null
    if ($null -eq $script:Recap.Data -and -not (Test-Path -LiteralPath (Get-RecapPath))) { return }
    $d = Get-RecapData
    if ($d.Live.Count) { $d.Live.Clear(); Save-RecapData }
}
function Clear-RecapHistory {
    $d = Get-RecapData
    $d.Sessions.Clear(); $d.Days.Clear(); Save-RecapData
}

# '2 h 14 min' / '45 min' / '30 s'
function Format-RecapDuration([double]$Seconds) {
    $s = [int][Math]::Max(0, [Math]::Floor($Seconds))
    if ($s -lt 60) { return (Tx '{0} s' $s) }
    $m = [int][Math]::Floor($s / 60); $h = [int][Math]::Floor($m / 60)
    if ($h -gt 0) { return (Tx '{0} h {1} min' $h ($m % 60)) }
    return (Tx '{0} min' $m)
}
