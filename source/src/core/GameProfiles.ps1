# Per-game profiles: a game executable is mapped to a preset.
# When an enabled game starts (auto-detect tick), its preset is loaded and Tryhard mode turns on.
#   store.games = [ { exe, name, preset ('' = current setup), enabled } ]
# Process listing goes through $script:GameIO so the tests can replace it.

$script:GamesMax = 24
$script:KnownGames = [ordered]@{
    'FortniteClient-Win64-Shipping' = 'Fortnite'   # i18n-ok
    'VALORANT-Win64-Shipping'       = 'VALORANT'   # i18n-ok
    'r5apex'                        = 'Apex Legends'   # i18n-ok
    'r5apex_dx12'                   = 'Apex Legends'   # i18n-ok
    'cs2'                           = 'Counter-Strike 2'   # i18n-ok
    'cod'                           = 'Call of Duty'   # i18n-ok
    'Marvel-Win64-Shipping'         = 'Marvel Rivals'   # i18n-ok
    'Overwatch'                     = 'Overwatch 2'   # i18n-ok
    'RainbowSix'                    = 'Rainbow Six Siege'   # i18n-ok
    'RainbowSix_Vulkan'             = 'Rainbow Six Siege'   # i18n-ok
    'RocketLeague'                  = 'Rocket League'   # i18n-ok
    'TslGame'                       = 'PUBG'   # i18n-ok
    'destiny2'                      = 'Destiny 2'   # i18n-ok
    'EscapeFromTarkov'              = 'Escape from Tarkov'   # i18n-ok
    'deadlock'                      = 'Deadlock'   # i18n-ok
    'dota2'                         = 'Dota 2'   # i18n-ok
    'League of Legends'             = 'League of Legends'   # i18n-ok
    'FragPunk'                      = 'FragPunk'   # i18n-ok
    'TheFinals'                     = 'The Finals'   # i18n-ok
    'Discovery'                     = 'The Finals'   # i18n-ok
}
# Never offered in the "add a running game" list.
$script:GamePickSkip = '^(?i)(explorer|ApplicationFrameHost|TextInputHost|SystemSettings|ShellExperienceHost|StartMenuExperienceHost|SearchHost|SearchApp|LockApp|dwm|powershell|pwsh|WindowsTerminal|conhost|cmd|Taskmgr|EpicGamesLauncher|EpicWebHelper|steam|steamwebhelper|Battle\.net|RiotClientServices|RiotClientUx|msedge|msedgewebview2|NVIDIA.*|nvcontainer|RadeonSoftware|Code|devenv|notepad)$'

$script:GameIO = @{
    Names  = { if ('ProcCache' -as [type]) { @([ProcCache]::Names()) } else { @(Get-Process -ErrorAction SilentlyContinue | ForEach-Object { $_.ProcessName }) } }   # cached by a background thread (UiWatch.cs)
    Windows = { @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero -and $_.Id -ne $PID } | ForEach-Object { [pscustomobject]@{ Name = $_.ProcessName; Title = [string]$_.MainWindowTitle } }) }
}

# "C:\Games\cs2.exe" / "cs2.exe" / "cs2" -> "cs2". Anything that is not a plain process name -> ''.
function ConvertTo-GameExe([string]$Name) {
    $n = ([string]$Name).Trim().Trim('"')
    if ($n -match '[\\/]') { $n = Split-Path $n -Leaf }
    $n = ($n -replace '(?i)\.exe$', '').Trim()
    if ($n -notmatch '^[\w.\- ]{1,64}$') { return '' }
    return $n
}

function Get-GameDisplayName([string]$Exe) {
    foreach ($k in $script:KnownGames.Keys) { if ($k -ieq $Exe) { return $script:KnownGames[$k] } }
    return $Exe
}

function New-GameEntry([string]$Exe, [string]$Preset = '', $Enabled = $true, [string]$Name = '') {
    $e = ConvertTo-GameExe $Exe
    if (-not $e) { return $null }
    $nm = (([string]$Name) -replace '[\x00-\x1F\x7F]', '').Trim()
    if ($nm.Length -gt 40) { $nm = $nm.Substring(0, 40).Trim() }
    if (-not $nm) { $nm = Get-GameDisplayName $e }
    $pr = (([string]$Preset) -replace '[\x00-\x1F\x7F]', '').Trim()
    if ($pr.Length -gt 40) { $pr = $pr.Substring(0, 40) }
    [pscustomobject][ordered]@{ exe = $e; name = $nm; preset = $pr; enabled = ($Enabled -is [bool] -and $Enabled) }
}

function New-DefaultGames { @(New-GameEntry 'FortniteClient-Win64-Shipping') }

# Validated list from any object (data.json): unknown fields dropped, duplicates removed, capped.
function ConvertTo-GameList($List) {
    $out = New-Object Collections.Generic.List[object]
    $seen = @{}
    foreach ($g in @($List)) {
        if ($null -eq $g -or $g -is [string] -or $g -is [ValueType]) { continue }
        $en = $g.PSObject.Properties['enabled']
        $e = New-GameEntry ([string]$g.exe) ([string]$g.preset) $(if ($en) { $en.Value } else { $true }) ([string]$g.name)
        if (-not $e -or $seen.ContainsKey($e.exe.ToLower())) { continue }
        $seen[$e.exe.ToLower()] = $true
        $out.Add($e)
        if ($out.Count -ge $script:GamesMax) { break }
    }
    return $out.ToArray()   # callers wrap in @()
}

function Get-Games { @($script:Store.games | Where-Object { $_ }) }
function Find-Game([string]$Exe) { @(Get-Games) | Where-Object { $_.exe -ieq $Exe } | Select-Object -First 1 }

# Returns the new entry, or $null (invalid name, already in the list, list full).
function Add-Game([string]$Exe, [string]$Preset = '') {
    $e = New-GameEntry $Exe $Preset $true
    if (-not $e -or (Find-Game $e.exe) -or @(Get-Games).Count -ge $script:GamesMax) { return $null }
    $script:Store.games = @(Get-Games) + $e
    if (Get-Command Add-ListGameProfile -ErrorAction SilentlyContinue) { Add-ListGameProfile $e.exe $e.name }   # src\core\Games.ps1
    Save-Store
    return $e
}

function Remove-Game([string]$Exe) {
    $before = @(Get-Games).Count
    $script:Store.games = @(@(Get-Games) | Where-Object { $_.exe -ine $Exe })
    if (Get-Command Test-ListOnlyProfile -ErrorAction SilentlyContinue) {
        $id = 'exe:' + (ConvertTo-GameExe $Exe).ToLowerInvariant()
        if (Test-ListOnlyProfile (Find-GameProfile $id)) { $script:Store.settings.gameProfiles = @(@($script:Store.settings.gameProfiles) | Where-Object { $_ -and $_.id -ne $id }) }
    }
    Save-Store
    return (@(Get-Games).Count -lt $before)
}

function Set-GamePreset([string]$Exe, [string]$Preset) {
    $g = Find-Game $Exe; if (-not $g) { return $false }
    $g.preset = (New-GameEntry $Exe $Preset).preset; Save-Store; return $true
}

function Set-GameEnabled([string]$Exe, [bool]$On) {
    $g = Find-Game $Exe; if (-not $g) { return $false }
    $g.enabled = $On; Save-Store; return $true
}

function Get-RunningProcessNames { try { @(& $script:GameIO.Names) } catch { @() } }

# First enabled game (list order) whose process is in $Names, or $null.
function Find-RunningGame($Names) {
    $set = [Collections.Generic.HashSet[string]]::new([string[]]@($Names), [StringComparer]::OrdinalIgnoreCase)
    foreach ($g in @(Get-Games)) { if ($g.enabled -and $set.Contains($g.exe)) { return $g } }
    return $null
}

# The game's preset, or $null when it uses the current setup (or its preset was deleted).
function Get-GamePresetProfile($Game) {
    if (-not $Game -or -not $Game.preset) { return $null }
    $p = @(Get-Presets) | Where-Object { $_.name -eq $Game.preset } | Select-Object -First 1
    if ($p) { return (ConvertTo-Profile $p) }
    return $null
}

# Windows that could be games: one row per process name, known games first, already-added ones left out.
function Get-PickableProcesses {
    $rows = @{}
    foreach ($w in @(try { & $script:GameIO.Windows } catch { @() })) {
        $n = ConvertTo-GameExe $w.Name
        if (-not $n -or $n -match $script:GamePickSkip -or (Find-Game $n) -or $rows.ContainsKey($n.ToLower())) { continue }
        $known = $false; foreach ($k in $script:KnownGames.Keys) { if ($k -ieq $n) { $known = $true } }
        $title = ([string]$w.Title).Trim()
        $rows[$n.ToLower()] = [pscustomobject]@{ Exe = $n; Name = $(if ($known) { Get-GameDisplayName $n } elseif ($title) { $title } else { $n }); Known = $known }
    }
    @($rows.Values | Sort-Object @{ e = { -not $_.Known } }, @{ e = { $_.Name } })
}
