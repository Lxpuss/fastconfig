# Session overlay data: settings model, playtime per day and per game, session timer, FPS statistics.
# No UI here (the window lives in src\ui\SessionOverlay.cs, the page in src\app\SessionPage.ps1).
#   settings.sessionOverlay : on, onlyPlaying, layout 'vertical'|'horizontal', x / y (0..1000 per mille of the free room),
#                             scale 70..160, alpha 30..100, color '#RRGGBB'|'rainbow' (old 'auto' = white), speed 1..10,
#                             labels (tiny unit labels), loadColor (green / amber / red values), widgets { name: bool }
#   settings.playtime       : { 'yyyy-MM-dd': { '<game>': seconds } }  (last 14 days, 8 games a day, 0..86400 s)
# Invoke-SessionTick is called by the 2 s app tick (Invoke-Tick).

$script:SessionWidgets = [ordered]@{
    clock = $true; clock24 = $true; date = $false; battery = $false
    timer = $true; today = $true; week = $false
    fps = $true; avg = $false; low = $false
    cpu = $false; gpu = $false; ram = $false
}
$script:PlaytimeDays = 14
$script:PlaytimeGames = 8
$script:SessionFpsMax = 10800      # 6 h of samples every 2 s

$script:SessionRun = @{ Start = $null; Last = $null; Game = ''; Fps = (New-Object Collections.Generic.List[double]); Lows = (New-Object Collections.Generic.List[double]); SavedAt = [datetime]::MinValue; Play = $null; Dirty = $false }

function Get-SessionBool($Value, [bool]$Default) {
    if ($Value -is [bool]) { return $Value }
    if ($Value -is [int] -or $Value -is [long]) { if ($Value -eq 1) { return $true }; if ($Value -eq 0) { return $false } }
    if ($Value -is [string]) { if ($Value -ieq 'true') { return $true }; if ($Value -ieq 'false') { return $false } }
    return $Default
}
function Get-SessionProp($O, [string]$Name) {
    if ($null -eq $O -or $O -is [string] -or $O -is [ValueType] -or $O -is [array]) { return $null }
    if ($O -is [Collections.IDictionary]) { if ($O.Contains($Name)) { return $O[$Name] }; return $null }
    $p = $O.PSObject.Properties[$Name]; if ($p) { return $p.Value }; return $null
}

# Clean overlay settings from anything (file, old version, hand-edited JSON).
function New-SessionConfig($O = $null) {
    $col = Get-SessionProp $O 'color'
    $color = if ($col -is [string] -and $col.Trim() -ieq 'auto') { '#FFFFFF' } else { ConvertTo-ColorSpec $col '#FFFFFF' }
    $lay = Get-SessionProp $O 'layout'
    $wsrc = Get-SessionProp $O 'widgets'
    $w = [ordered]@{}
    foreach ($k in $script:SessionWidgets.Keys) { $w[$k] = Get-SessionBool (Get-SessionProp $wsrc $k) $script:SessionWidgets[$k] }
    [pscustomobject][ordered]@{
        on          = Get-SessionBool (Get-SessionProp $O 'on') $false
        onlyPlaying = Get-SessionBool (Get-SessionProp $O 'onlyPlaying') $true
        layout      = $(if ($lay -is [string] -and $lay -ieq 'horizontal') { 'horizontal' } else { 'vertical' })
        x           = Limit-Int (Get-SessionProp $O 'x') 0 1000 985
        y           = Limit-Int (Get-SessionProp $O 'y') 0 1000 15
        scale       = Limit-Int (Get-SessionProp $O 'scale') 70 160 100
        alpha       = Limit-Int (Get-SessionProp $O 'alpha') 30 100 100
        color       = $color
        speed       = Limit-Int (Get-SessionProp $O 'speed') 1 10 4
        labels      = Get-SessionBool (Get-SessionProp $O 'labels') $false
        loadColor   = Get-SessionBool (Get-SessionProp $O 'loadColor') $false
        widgets     = [pscustomobject]$w
    }
}

# The live config object, normalised once and kept in the settings (edits go straight into it).
function Get-SessionConfig {
    $s = $script:Store.settings
    $cur = Get-SessionProp $s 'sessionOverlay'
    if ($null -eq $cur -or -not $cur.PSObject.Properties['widgets'] -or $cur.widgets -isnot [pscustomobject] -or -not $script:SessionRun.ConfigChecked) {
        $cfg = New-SessionConfig $cur
        if ($s.PSObject.Properties['sessionOverlay']) { $s.sessionOverlay = $cfg } else { $s | Add-Member -NotePropertyName sessionOverlay -NotePropertyValue $cfg -Force }
        $script:SessionRun.ConfigChecked = $true
        return $cfg
    }
    return $cur
}

# ---------- Playtime ----------
function Test-PlaytimeGame([string]$Name) { return ($Name -match '^[\w .\-]{1,40}$') }

# Hashtable { day -> { game -> seconds } }, validated and capped (most recent days kept).
function ConvertTo-PlaytimeData($O, [datetime]$Now = (Get-Date)) {
    $d = @{}
    if ($null -eq $O -or $O -is [string] -or $O -is [ValueType] -or $O -is [array]) { return $d }
    $pairs = if ($O -is [Collections.IDictionary]) { @($O.Keys | ForEach-Object { [pscustomobject]@{ Name = [string]$_; Value = $O[$_] } }) } else { @($O.PSObject.Properties | ForEach-Object { [pscustomobject]@{ Name = $_.Name; Value = $_.Value } }) }
    foreach ($p in $pairs) {
        $day = [datetime]::MinValue
        if ($p.Name -notmatch '^\d{4}-\d{2}-\d{2}$' -or -not [datetime]::TryParseExact($p.Name, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$day)) { continue }
        $games = @{}
        $v = $p.Value
        if ($null -eq $v -or $v -is [string] -or $v -is [ValueType] -or $v -is [array]) { continue }
        $gp = if ($v -is [Collections.IDictionary]) { @($v.Keys | ForEach-Object { [pscustomobject]@{ Name = [string]$_; Value = $v[$_] } }) } else { @($v.PSObject.Properties | ForEach-Object { [pscustomobject]@{ Name = $_.Name; Value = $_.Value } }) }
        foreach ($g in $gp) {
            if ($games.Count -ge $script:PlaytimeGames) { break }
            if (-not (Test-PlaytimeGame $g.Name)) { continue }
            $sec = Limit-Int $g.Value 0 86400 0
            if ($sec -gt 0) { $games[$g.Name] = $sec }
        }
        if ($games.Count) { $d[$p.Name] = $games }
    }
    Limit-PlaytimeData $d $Now
    return $d
}

function Limit-PlaytimeData([hashtable]$Data, [datetime]$Now = (Get-Date)) {
    $keep = @($Data.Keys | Sort-Object -Descending | Select-Object -First $script:PlaytimeDays)
    $oldest = $Now.Date.AddDays(-($script:PlaytimeDays - 1)).ToString('yyyy-MM-dd')
    foreach ($k in @($Data.Keys)) { if ($keep -notcontains $k -or $k -lt $oldest -or $k -gt $Now.Date.AddDays(1).ToString('yyyy-MM-dd')) { $Data.Remove($k) } }
}

function Add-Playtime([hashtable]$Data, [datetime]$When, [string]$Game, [double]$Seconds) {
    if ($Seconds -le 0 -or -not (Test-PlaytimeGame $Game)) { return }
    $k = $When.ToString('yyyy-MM-dd')
    if (-not $Data.ContainsKey($k)) { $Data[$k] = @{}; Limit-PlaytimeData $Data $When }
    $day = $Data[$k]
    if (-not $day.ContainsKey($Game)) { if ($day.Count -ge $script:PlaytimeGames) { return }; $day[$Game] = 0 }
    $day[$Game] = [int][Math]::Min(86400, [double]$day[$Game] + $Seconds)
}

# Today and this week (since Monday) in seconds for one game.
function Get-PlaytimeTotals([hashtable]$Data, [string]$Game, [datetime]$Now = (Get-Date)) {
    $today = 0; $week = 0
    $back = (([int]$Now.DayOfWeek) + 6) % 7          # Monday = 0
    for ($i = 0; $i -le $back; $i++) {
        $k = $Now.Date.AddDays(-$i).ToString('yyyy-MM-dd')
        if ($Data.ContainsKey($k) -and $Data[$k].ContainsKey($Game)) {
            $v = [int]$Data[$k][$Game]
            $week += $v; if ($i -eq 0) { $today = $v }
        }
    }
    [pscustomobject]@{ Today = $today; Week = $week }
}

function Get-PlaytimeStore {
    if ($null -eq $script:SessionRun.Play) { $script:SessionRun.Play = ConvertTo-PlaytimeData (Get-SessionProp $script:Store.settings 'playtime') }
    return $script:SessionRun.Play
}
function Save-Playtime([switch]$Force) {
    $r = $script:SessionRun
    if (-not $r.Dirty -and -not $Force) { return }
    $s = $script:Store.settings
    $copy = @{}; foreach ($k in $r.Play.Keys) { $copy[$k] = $r.Play[$k] }
    if ($s.PSObject.Properties['playtime']) { $s.playtime = $copy } else { $s | Add-Member -NotePropertyName playtime -NotePropertyValue $copy -Force }
    $r.Dirty = $false; $r.SavedAt = Get-Date
    Save-Store
}

# ---------- Session stats ----------
function Reset-SessionStats { $script:SessionRun.Fps.Clear(); $script:SessionRun.Lows.Clear() }
function Add-SessionFps([double]$Fps, [double]$Low = -1) {
    $r = $script:SessionRun
    if ($Fps -lt 1 -or $Fps -gt 100000 -or [double]::IsNaN($Fps)) { return }
    if ($r.Fps.Count -ge $script:SessionFpsMax) { $r.Fps.RemoveAt(0) }
    $r.Fps.Add($Fps)
    if ($Low -ge 1 -and $Low -le 100000) { if ($r.Lows.Count -ge $script:SessionFpsMax) { $r.Lows.RemoveAt(0) }; $r.Lows.Add($Low) }
}
# Average FPS and 1 % low of the session (mean of the slowest 1 % of the 1 % low readings; -1 when unknown).
function Get-SessionFpsStats {
    $r = $script:SessionRun
    $o = [pscustomobject]@{ Avg = -1.0; Low = -1.0; Count = $r.Fps.Count }
    if ($r.Fps.Count -lt 1) { return $o }
    $sum = 0.0; foreach ($v in $r.Fps) { $sum += $v }
    $o.Avg = $sum / $r.Fps.Count
    [double[]]$a = $(if ($r.Lows.Count) { $r.Lows.ToArray() } else { $r.Fps.ToArray() })
    if ($a.Count -ge 5) {
        [Array]::Sort($a)
        $n = [Math]::Max(1, [int][Math]::Floor($a.Count / 100))
        $s2 = 0.0; for ($i = 0; $i -lt $n; $i++) { $s2 += $a[$i] }
        $o.Low = $s2 / $n
    }
    return $o
}

function Get-SessionGameName {
    if (Get-Command Get-ActiveGameName -ErrorAction SilentlyContinue) { try { $n = [string](Get-ActiveGameName); if (Test-PlaytimeGame $n) { return $n } } catch { } }
    return 'Fortnite'
}

# Called every 2 s. $Running / $Active can be passed by tests.
function Invoke-SessionTick([datetime]$Now = (Get-Date), $Running = $null, $Active = $null, [string]$Game = '') {
    $r = $script:SessionRun
    if ($null -eq $Running) { $Running = [bool]($script:FnWas -or -not [string]::IsNullOrEmpty([string]$script:GameWas)) }
    if ($null -eq $Active) { $Active = [bool]$script:Store.state.active }
    $play = Get-PlaytimeStore
    if ($Running -or $Active) {
        if ($null -eq $r.Start) { $r.Start = $Now; Reset-SessionStats }
    } elseif ($null -ne $r.Start) { $r.Start = $null }
    if ($Running) {
        $r.Game = if (Test-PlaytimeGame $Game) { $Game } else { Get-SessionGameName }
        if ($null -ne $r.Last) {
            $dt = ($Now - $r.Last).TotalSeconds
            if ($dt -gt 0 -and $dt -le 10) { Add-Playtime $play $Now $r.Game $dt; $r.Dirty = $true }
        }
        $r.Last = $Now
    } else { $r.Last = $null }
    if ($r.Dirty -and ($Now - $r.SavedAt).TotalSeconds -ge 60) { Save-Playtime }
    if ((Get-Command Test-FpsHelperOn -ErrorAction SilentlyContinue) -and (Test-FpsHelperOn) -and $null -ne $r.Start) {
        try { $f = Get-FpsReading; if ($f.State -eq 'ok') { Add-SessionFps $f.Fps $f.Low1 } } catch { }
    }
    if (Get-Command Update-SessionOverlay -ErrorAction SilentlyContinue) { Update-SessionOverlay }
}

# Everything the overlay shows, in one object.
function Get-SessionSnapshot([datetime]$Now = (Get-Date)) {
    $r = $script:SessionRun
    $game = if ($r.Game) { $r.Game } else { Get-SessionGameName }
    $t = Get-PlaytimeTotals (Get-PlaytimeStore) $game $Now
    $st = Get-SessionFpsStats
    $fps = -1.0
    if ((Get-Command Test-FpsHelperOn -ErrorAction SilentlyContinue) -and (Test-FpsHelperOn)) { try { $f = Get-FpsReading; if ($f.State -eq 'ok') { $fps = [double]$f.Fps } } catch { } }
    [pscustomobject]@{
        Game = $game; Start = $r.Start; Counting = ($null -ne $r.Last)
        Today = $t.Today; Week = $t.Week; Fps = $fps; Avg = $st.Avg; Low = $st.Low
    }
}

function Test-SessionPlaying { [bool]($script:FnWas -or -not [string]::IsNullOrEmpty([string]$script:GameWas) -or $script:Store.state.active) }   # any picked game, not Fortnite only
