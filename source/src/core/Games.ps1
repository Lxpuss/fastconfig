# Games the player picked (first-run screen, Settings > My games) and one profile per game.
#   settings.games        = ids the player picked: 'fortnite', or 'exe:<name>' for an "Other game" (its .exe)
#   settings.gameProfiles = [ { id, name, path, preset, mStretch, mColors, mGfx, modules, launchAfter, launchDelay, launchAccount,
#                               autoActivate, autoRevert } ]   last preset + Home switches + own Activate options per game
#   settings.activeGame   = id whose profile is loaded now
#   settings.gamesVersion = 1 once the single-game data was moved into the Fortnite profile (one time, backup kept)
# Presets stay shared by every game. File checks and launches go through $script:GamesIO (the tests replace it).

$script:GamesVersion = 1
$script:GameCustomMax = 4
$script:GameFeatures = @('stretch', 'colours', 'graphics', 'crosshair', 'keys', 'accounts')   # in display order

# Supported games. Adding one = one line: id, name, process names (no .exe), what works with it.
# Overlays, Controller and Optimization work with every game and are not listed.
$script:GameCatalog = @(
    [pscustomobject]@{ id = 'fortnite'; name = 'Fortnite'; exes = @('FortniteClient-Win64-Shipping'); supports = @('stretch', 'colours', 'graphics', 'crosshair', 'keys', 'accounts') }
)
# Well-known games of the first-run grid (ids = src\data\game-safety.json). FastConfig has no game-specific support for them:
# screen, colours and crosshair, like an "Other game", but no .exe path is needed. Not in $script:GameCatalog on purpose
# (that list is the fully supported games). colour = tint of the name in the grid (our own text, no logo).
function New-ListedGame([string]$Id, [string]$Name, [string[]]$Exes, [string]$Colour) {
    [pscustomobject]@{ id = $Id; name = $Name; exes = $Exes; supports = @('stretch', 'colours', 'crosshair'); colour = $Colour }
}
$script:GameListedAll = @(
    (New-ListedGame 'valorant' 'Valorant' @('VALORANT-Win64-Shipping') '#FF4655')   # i18n-ok
    (New-ListedGame 'cs2' 'Counter-Strike 2' @('cs2') '#F0A63A')   # i18n-ok
    (New-ListedGame 'apex' 'Apex Legends' @('r5apex', 'r5apex_dx12') '#E0533D')   # i18n-ok
    (New-ListedGame 'cod' 'Call of Duty' @('cod') '#A9B46C')   # i18n-ok
    (New-ListedGame 'r6' 'Rainbow Six Siege' @('RainbowSix', 'RainbowSix_Vulkan') '#9FB4C8')   # i18n-ok
    (New-ListedGame 'overwatch2' 'Overwatch 2' @('Overwatch') '#F99E1A')   # i18n-ok
    (New-ListedGame 'pubg' 'PUBG' @('TslGame') '#F2C94C')   # i18n-ok
    (New-ListedGame 'rocketleague' 'Rocket League' @('RocketLeague') '#4F7DFF')   # i18n-ok
    (New-ListedGame 'lol' 'League of Legends' @('League of Legends') '#C8AA6E')   # i18n-ok
    (New-ListedGame 'marvelrivals' 'Marvel Rivals' @('Marvel-Win64-Shipping') '#E8344E')   # i18n-ok
    (New-ListedGame 'thefinals' 'THE FINALS' @('TheFinals', 'Discovery') '#FF4F8B')   # i18n-ok
    (New-ListedGame 'tarkov' 'Escape from Tarkov' @('EscapeFromTarkov') '#C2B98C')   # i18n-ok
    (New-ListedGame 'rust' 'Rust' @('RustClient') '#D0532F')   # i18n-ok
    (New-ListedGame 'minecraft' 'Minecraft' @('Minecraft.Windows') '#6CC04A')   # i18n-ok
    (New-ListedGame 'roblox' 'Roblox' @('RobloxPlayerBeta') '#C9CDD6')   # i18n-ok
)

# ---------- What we can say about each game (src\data\game-safety.json, docs\GAMES-RULES.md) ----------
$script:SafetyItems = @('crosshair', 'inputOverlay', 'otherOverlays', 'colors', 'stretched', 'configEdit', 'quickMenu', 'boost')
$script:SafetyItemText = @{ crosshair = 'crosshair'; inputOverlay = 'on-screen keys'; otherOverlays = 'other overlays'; colors = 'colour changes'; stretched = 'stretched resolution'; configEdit = 'settings file edits'; quickMenu = 'quick menu'; boost = 'PC boost' }   # i18n-ok
$script:SafetyGenericWarning = 'We found no official approval for this in this game. Use at your own risk.'   # i18n-ok
# Per-game warnings come only from the researched data file; without it, the generic sentence above.
$script:SafetyWarnings = @{}
# An official rule speaks against something here (the others are only "not approved"); these are listed first.
$script:SafetyRestricted = @('fortnite', 'valorant', 'apex', 'cod', 'r6', 'overwatch2', 'pubg', 'marvelrivals', 'thefinals', 'tarkov')
$script:SafetyData = $null
$script:SafetyDataPath = $null   # tests: another file
# id -> entry of src\data\game-safety.json. A missing or broken file = nothing known (nothing blocked, everything warned).
function Get-GameSafetyTable {
    if ($null -ne $script:SafetyData) { return $script:SafetyData }
    $map = @{}
    try {
        $f = $script:SafetyDataPath
        if (-not $f) { $root = if ($script:Root) { $script:Root } else { [string]$script:App.Root }; $f = Join-Path $root 'src\data\game-safety.json' }
        if (Test-Path -LiteralPath $f -PathType Leaf) {
            $json = ConvertFrom-Json ([IO.File]::ReadAllText($f))
            foreach ($e in @($json)) {
                if ($e -and $e.PSObject.Properties['games']) { foreach ($x in @($e.games)) { if ($x -and $x.id) { $map[([string]$x.id).ToLowerInvariant()] = $x } } }
                elseif ($e -and $e.PSObject.Properties['id']) { $map[([string]$e.id).ToLowerInvariant()] = $e }
            }
        }
    } catch { if (Get-Command Write-Log -ErrorAction SilentlyContinue) { Write-Log WARN "game-safety.json: $($_.Exception.Message)" } }
    $script:SafetyData = $map
    return $map
}
# { Id; Known; Block; Warn; Risky (both); Warning; Restricted }. Block = switched off while the game runs, Warn = said only.
# Unknown game or no lists = nothing is blocked, everything gets the warning.
function Get-GameSafety([string]$Id) {
    $e = (Get-GameSafetyTable)[$Id]
    $lists = @{ block = $null; warn = $null }; $warn = ''
    if ($e) {
        foreach ($k in @('block', 'warn')) {
            $p = $e.PSObject.Properties[$k]
            if ($p -and $null -ne $p.Value) { $lists[$k] = @(@($p.Value) | Where-Object { $script:SafetyItems -contains $_ }) }
        }
        $p = $e.PSObject.Properties['warning']
        if ($p -and $p.Value -is [string] -and $p.Value -notmatch '^\s*DRAFT') { $warn = (Get-CleanGameText $p.Value 220) }
    }
    $known = ($null -ne $lists.block -or $null -ne $lists.warn)
    $block = [string[]]@(@($lists.block) | Where-Object { $_ -and $script:SafetyEnforceable -contains $_ })
    $soft = [string[]]$(if ($known) { @(@($lists.warn) | Where-Object { $_ -and $block -notcontains $_ }) } else { @($script:SafetyItems) })
    if (-not $warn) { $warn = if ($script:SafetyWarnings.ContainsKey($Id)) { $script:SafetyWarnings[$Id] } else { $script:SafetyGenericWarning } }
    [pscustomobject]@{ Id = $Id; Known = $known; Block = $block; Warn = $soft; Risky = [string[]]@(@($block) + @($soft) | Where-Object { $_ }); Warning = $warn; Restricted = ($script:SafetyRestricted -contains $Id) }
}
function Get-SafetyItemsText([string[]]$Items) { return (@($Items | Where-Object { $_ } | ForEach-Object { Tx ([string]$script:SafetyItemText[$_]) }) -join ', ') }

# ---------- Game safety while a game runs ----------
# Blocking acts on what is shown / applied only: the player's switches and presets are never rewritten, so closing the game
# (or quitting FastConfig, or a crash) puts everything back by itself. Detection is by process name, from the list the tick
# already has; a game whose process name we could not confirm ("processNames": []) cannot be detected.
$script:SafetyEnforceable = @('crosshair', 'inputOverlay', 'otherOverlays', 'configEdit', 'quickMenu')
$script:SafetyOn = @{}        # blocked item -> id of the running game that blocks it
$script:SafetyRunning = @()   # ids of the games found running
$script:SafetyExeMemo = $null

# Process name (no .exe) -> game id.
function Get-SafetyExeMap {
    $t = Get-GameSafetyTable
    $m = $script:SafetyExeMemo
    if ($m -and [object]::ReferenceEquals($m.T, $t)) { return $m.M }
    $map = @{}
    foreach ($id in @($t.Keys)) {
        $p = $t[$id].PSObject.Properties['processNames']
        if (-not $p) { continue }
        foreach ($n in @($p.Value)) { $x = ([string]$n).Trim() -replace '(?i)\.exe$', ''; if ($x) { $map[$x] = [string]$id } }
    }
    $script:SafetyExeMemo = @{ T = $t; M = $map }
    return $map
}
function Test-SafetyDetectable([string]$Id) { return [bool]((Get-SafetyExeMap).Values -contains $Id) }
# "Checked": the process name is listed AND marked "confirmed": true in the data file. Only these games are shown as watched
# while they run; every other game is "not checked, use at your own risk" (nothing is claimed for a name nobody verified).
function Test-SafetyConfirmed([string]$Id) {
    if (-not (Test-SafetyDetectable $Id)) { return $false }
    $e = (Get-GameSafetyTable)[$Id]; $p = if ($e) { $e.PSObject.Properties['confirmed'] } else { $null }
    return [bool]($p -and $p.Value -eq $true)
}

# $Names: running process names without .exe. Returns $true when what is found or blocked changed.
function Update-SafetyState($Names) {
    $found = New-Object Collections.Generic.List[string]
    if ($script:Store -and (ConvertTo-FlagBool $script:Store.settings.gameSafety $true)) {
        $map = Get-SafetyExeMap
        $all = @($Names)
        foreach ($k in @($map.Keys)) { if ($all -contains $k -and -not $found.Contains($map[$k])) { $found.Add($map[$k]) } }
    }
    $found.Sort()
    $on = @{}
    foreach ($id in $found) { foreach ($item in (Get-GameSafety $id).Block) { if (-not $on.ContainsKey($item)) { $on[$item] = $id } } }
    $was = ($script:SafetyRunning -join ',') + '|' + (@($script:SafetyOn.Keys | Sort-Object) -join ',')
    $script:SafetyRunning = $found.ToArray()
    $script:SafetyOn = $on
    return ($was -ne (($script:SafetyRunning -join ',') + '|' + (@($on.Keys | Sort-Object) -join ',')))
}
function Test-SafetyBlocked([string]$Item) { return $script:SafetyOn.ContainsKey($Item) }
function Get-SafetyGameName([string]$Id) {
    $g = Get-CatalogGame $Id
    if ($g) { return [string]$g.name }
    $e = (Get-GameSafetyTable)[$Id]
    if ($e -and $e.PSObject.Properties['name']) { return [string]$e.name }
    return $Id
}
# The item a module's own switch stands for.
function Get-SafetyModuleItem([string]$ModuleId) {
    switch ($ModuleId) { 'crosshair' { 'crosshair' } 'overlays' { 'inputOverlay' } { 'stats', 'decor', 'nowplaying', 'mic', 'optimization' -contains $_ } { 'otherOverlays' } default { '' } }
}
function Get-SafetyModuleReason([string]$ModuleId) { $i = Get-SafetyModuleItem $ModuleId; if (-not $i) { return '' }; return (Get-SafetyReason $i) }
# '' when not blocked.
function Get-SafetyReason([string]$Item) {
    if (-not $script:SafetyOn.ContainsKey($Item)) { return '' }
    return (Tx 'Off while {0} is running (Game safety)' (Get-SafetyGameName $script:SafetyOn[$Item]))
}

# Any other game: the player picks its .exe.
$script:GameOther = [pscustomobject]@{ id = 'other'; name = 'Other game'; exes = @(); supports = @('stretch', 'colours', 'crosshair') }

$script:GamesIO = @{
    Exists   = { param($Path) Test-Path -LiteralPath $Path -PathType Leaf }
    Describe = { param($Path) try { [string][Diagnostics.FileVersionInfo]::GetVersionInfo($Path).FileDescription } catch { '' } }
    Start    = { param($Path) Start-Process -FilePath $Path -WorkingDirectory (Split-Path $Path -Parent) | Out-Null }
    StartUri = { param($Uri) Start-Process $Uri | Out-Null }
}
$script:GameDetect = @{ Was = $null }

function Get-CatalogGame([string]$Id) { foreach ($g in $script:GameCatalog) { if ($g.id -eq $Id) { return $g } }; foreach ($g in $script:GameListedAll) { if ($g.id -eq $Id) { return $g } } }   # no pipeline: called dozens of times per tick / page

function Get-CleanGameText($Text, [int]$Max = 40) {
    $t = (([string]$Text) -replace '[\x00-\x1F\x7F]', '').Trim()
    if ($t.Length -gt $Max) { $t = $t.Substring(0, $Max).Trim() }
    return $t
}

# "C:\Games\cs2.exe" / "cs2.exe" / "cs2" -> "cs2"; anything else -> ''.
function ConvertTo-ExeName([string]$Path) {
    $n = ([string]$Path).Trim().Trim('"')
    if ($n -match '[\\/]') { $n = Split-Path $n -Leaf }
    $n = ($n -replace '(?i)\.exe$', '').Trim()
    if ($n -notmatch '^[\w.\- ]{1,64}$') { return '' }
    return $n
}
function New-CustomGameId([string]$Path) { $e = ConvertTo-ExeName $Path; if ($e) { return ('exe:' + $e.ToLowerInvariant()) }; return '' }
function Test-GameId([string]$Id) { return [bool]((Get-CatalogGame $Id) -or ($Id -cmatch '^exe:[^A-Z]{1,64}$' -and (ConvertTo-ExeName $Id.Substring(4)) -ceq $Id.Substring(4))) }

# A rooted path to an .exe, or ''.
function ConvertTo-GamePath($Path) {
    if ($Path -isnot [string]) { return '' }
    $p = $Path.Trim().Trim('"')
    if ($p.Length -gt 260 -or $p -match '[\x00-\x1F<>|"?*]' -or $p -notmatch '(?i)\.exe$') { return '' }
    try { if (-not [IO.Path]::IsPathRooted($p)) { return '' } } catch { return '' }
    return $p
}

function New-GameProfile([string]$Id, [string]$Name = '', [string]$Path = '') {
    # modules = on-screen modules Activate turns on for THIS game ($null = the global list, settings.activateModules)
    # launchAfter / launchDelay / launchAccount / autoActivate / autoRevert = this game's own Activate options ($null = the
    # global setting; read them with Get-GameSetting, src\core\Storage.ps1). Declared by WP0, used from WP5 on.
    # listOnly = made for an entry of the Games list (Add-Game), not picked in 'My games': outside the 4-games cap
    [pscustomobject][ordered]@{ id = $Id; name = $Name; path = $Path; preset = ''; mStretch = $false; mColors = $false; mGfx = $false; modules = $null
        launchAfter = $null; launchDelay = $null; launchAccount = $null; autoActivate = $null; autoRevert = $null; listOnly = $false
        renderer = $null; rendererOriginal = $null }   # Fortnite's rendering mode (TryhardService.ps1): $null = not chosen yet
}
# The profile of a Games-list entry that has none: its own auto options, and Fortnite's parts never apply to it.
function Add-ListGameProfile([string]$Exe, [string]$Name = '') {
    $id = New-CustomGameId $Exe
    if (-not $id -or (Find-GameProfile $id)) { return }
    if ($script:GameCatalog | Where-Object { @($_.exes) -contains (ConvertTo-ExeName $Exe) }) { return }
    $p = New-GameProfile $id (Get-CleanGameText $Name 40) ''
    $p.listOnly = $true; $p.autoActivate = $true; $p.autoRevert = $true   # it activates by itself: it also goes back to normal by itself
    $script:Store.settings.gameProfiles = @(@($script:Store.settings.gameProfiles) | Where-Object { $_ }) + $p
}
function Test-ListOnlyProfile($P) { [bool]($P -and $P.PSObject.Properties['listOnly'] -and $P.listOnly -eq $true) }
function Test-GameListed([string]$Id) { [bool]($Id -like 'exe:*' -and (Test-Path Function:\Find-Game) -and (Find-Game $Id.Substring(4))) }
function Get-ActiveGameName { try { $g = Get-ActiveGame; if ($g) { return [string]$g.Name } } catch { }; return '' }

# Ids the Activate module list may hold.
$script:ActivateModuleIds = @('crosshair', 'overlays', 'stats', 'decor', 'nowplaying', 'mic', 'clips', 'screenrec', 'screenshot', 'appvolume', 'power', 'cpuclocks', 'cpucores', 'usbpower', 'mouseaccel', 'gamemode', 'bgrecording', 'winupdate', 'searchindex', 'dnd', 'cpupriority', 'fastdns', 'closeapps')   # the last 13 = the PC boost lines (src\core\BoostModules.ps1)
function ConvertTo-ActivateModuleList($List) {
    $out = New-Object Collections.Generic.List[string]
    foreach ($x in @($List)) {
        if ($x -isnot [string]) { continue }
        $n = if (Test-Path Function:\Get-SplitNewModuleId) { Get-SplitNewModuleId $x } else { '' }   # a 0.9.2 id (an imported backup)
        $id = if ($n) { $n } else { $x }
        if ($script:ActivateModuleIds -contains $id -and -not $out.Contains($id)) { $out.Add($id) }
    }
    return $out.ToArray()   # callers wrap in @()
}

# Launchers, one line per game: how the game is started with its settings already applied. Kind 'epic' = Epic protocol URI
# (Fortnite: com.epicgames.launcher://apps/Fortnite?action=launch&silent=true), 'exe' = the .exe the player picked.
$script:GameLaunchers = @{
    fortnite = [pscustomobject]@{ Kind = 'epic'; Uri = 'com.epicgames.launcher://apps/fn%3A4fe75bbc5a674f4f9b356b5c90567da5%3AFortnite?action=launch&silent=true'; Label = 'Epic Games' }   # i18n-ok
}

# Validated profile list from data.json: unknown fields dropped, duplicates removed, at most 4 other games.
function ConvertTo-GameProfileList($List) {
    $out = New-Object Collections.Generic.List[object]
    $seen = @{}; $custom = 0
    foreach ($g in @($List)) {
        if ($null -eq $g -or $g -is [string] -or $g -is [ValueType]) { continue }
        $id = ([string]$g.id).Trim().ToLowerInvariant()
        if (-not (Test-GameId $id) -or $seen.ContainsKey($id)) { continue }
        $cat = Get-CatalogGame $id
        $lo = $false
        if (-not $cat) {
            $lo = (Test-ListOnlyProfile $g) -and (Test-GameListed $id)
            if (-not $lo) { if ($custom -ge $script:GameCustomMax) { continue }; $custom++ }
        }
        $seen[$id] = $true
        $name = if ($cat) { $cat.name } else { Get-CleanGameText $g.name 40 }
        if (-not $name) { $name = $id.Substring(4) }
        $p = New-GameProfile $id $name $(if ($cat) { '' } else { ConvertTo-GamePath $g.path })
        $p.preset = Get-CleanGameText $g.preset 40
        foreach ($f in 'mStretch', 'mColors', 'mGfx') { $v = $g.PSObject.Properties[$f]; $p.$f = [bool]($v -and $v.Value -is [bool] -and $v.Value) }
        if (-not (($cat) -and $cat.supports -contains 'graphics')) { $p.mGfx = $false }
        $mp = $g.PSObject.Properties['modules']
        if ($mp -and $null -ne $mp.Value -and $mp.Value -isnot [string]) { $p.modules = @(ConvertTo-ActivateModuleList $mp.Value) }
        foreach ($f in 'launchAfter', 'autoActivate', 'autoRevert') { $v = $g.PSObject.Properties[$f]; if ($v -and $v.Value -is [bool]) { $p.$f = $v.Value } }
        $v = $g.PSObject.Properties['launchDelay']; if ($v -and ($v.Value -is [int] -or $v.Value -is [long] -or $v.Value -is [double])) { $p.launchDelay = Limit-Int $v.Value 0 30 0 }
        $v = $g.PSObject.Properties['launchAccount']; if ($v -and $v.Value -is [string]) { $p.launchAccount = Get-CleanGameText $v.Value 64 }
        $p.listOnly = $lo
        foreach ($f in 'renderer', 'rendererOriginal') { $v = $g.PSObject.Properties[$f]; if ($v -and $v.Value -is [string] -and @('', 'es31', 'sm6', 'sm5') -contains $v.Value) { $p.$f = [string]$v.Value } }
        $out.Add($p)
    }
    return $out.ToArray()
}

function Find-GameProfile([string]$Id) { foreach ($p in @($script:Store.settings.gameProfiles)) { if ($p -and $p.id -eq $Id) { return $p } } }

# The stored profile of a game (created for a supported game the first time).
function Get-GameProfile([string]$Id) {
    $p = Find-GameProfile $Id
    if ($p) { return $p }
    $cat = Get-CatalogGame $Id
    if (-not $cat) { return $null }
    $p = New-GameProfile $cat.id $cat.name
    $script:Store.settings.gameProfiles = @(@($script:Store.settings.gameProfiles) | Where-Object { $_ }) + $p
    return $p
}

function ConvertTo-GameIdList($List) {
    $out = New-Object Collections.Generic.List[string]
    foreach ($x in @($List)) {
        if ($x -isnot [string]) { continue }
        $id = $x.Trim().ToLowerInvariant()
        if ((Test-GameId $id) -and -not $out.Contains($id)) { $out.Add($id) }
    }
    return $out.ToArray()
}

# Games picked by the player; nothing picked (Skip, older data) = Fortnite.
# Asked 30-80 times per page build / tick: the answer is kept while settings.games, settings.gameProfiles and the catalog
# are the same objects (every writer replaces those lists, none edits them in place).
$script:SelGamesMemo = $null
function Get-SelectedGameIds {
    $s = $script:Store.settings; $gl = $s.games; $pl = $s.gameProfiles; $mm = $script:SelGamesMemo
    if ($mm -and $null -ne $gl -and [object]::ReferenceEquals($mm.G, $gl) -and [object]::ReferenceEquals($mm.P, $pl) -and [object]::ReferenceEquals($mm.C, $script:GameCatalog)) { return $mm.R }
    $ids = New-Object Collections.Generic.List[string]
    foreach ($g in @(ConvertTo-GameIdList $gl)) { if ((Get-CatalogGame $g) -or (Find-GameProfile $g)) { $ids.Add($g) } }
    $r = if ($ids.Count -eq 0) { [string[]]@('fortnite') } else { $ids.ToArray() }
    $script:SelGamesMemo = @{ G = $gl; P = $pl; C = $script:GameCatalog; R = $r }
    return $r
}

# { Id, Name, Exes, Path, Supports, Custom } or $null.
function Get-GameInfo([string]$Id) {
    $cat = Get-CatalogGame $Id
    if ($cat) {
        # Custom: not handled as Fortnite (no Epic launch, no Fortnite files): every other game, and Fortnite without its plugin
        $fn = $cat.id -eq 'fortnite' -and (Test-FortnitePart)
        return [pscustomobject]@{ Id = $cat.id; Name = $cat.name; Exes = @($cat.exes); Path = ''; Supports = @($cat.supports | Where-Object { $cat.id -ne 'fortnite' -or $fn -or @('graphics', 'keys', 'accounts') -notcontains $_ }); Custom = (-not $fn) }
    }
    $p = Find-GameProfile $Id
    if (-not $p) { return $null }
    $e = ConvertTo-ExeName $(if ($p.path) { $p.path } else { $Id.Substring(4) })
    return [pscustomobject]@{ Id = $p.id; Name = $(if ($p.name) { [string]$p.name } else { $e }); Exes = @($e); Path = [string]$p.path; Supports = @($script:GameOther.supports); Custom = $true }
}

function Get-ActiveGameId {
    $ids = @(Get-SelectedGameIds); $a = [string]$script:Store.settings.activeGame
    if ($ids -contains $a) { return $a }
    return $ids[0]
}
function Get-ActiveGame { Get-GameInfo (Get-ActiveGameId) }
# The one switch for everything Fortnite / Epic: the Fortnite plugin (src\core\Plugins.ps1). Without it Fortnite is a game
# like the others (stretched screen, colours, crosshair): no Fortnite page, graphics row, rendering mode, launch or files.
if ($null -eq $script:FortnitePart) { $script:FortnitePart = $false }   # set by the plugin when it is loaded (plugins\fortnite\core\Part.ps1)
function Test-FortnitePart { return [bool]$script:FortnitePart }
function Test-GameFeature([string]$Feature, [string]$Id = '') {
    if (-not $Id) { $Id = Get-ActiveGameId }
    $g = Get-GameInfo $Id
    return [bool]($g -and $g.Supports -contains $Feature)
}
# A game whose profile may keep "with graphics": asked for what is SAVED, so removing the plugin loses no choice.
function Test-GameKeepsGfx([string]$Id) {
    if (-not $Id) { $Id = Get-ActiveGameId }
    $cat = Get-CatalogGame $Id
    return [bool]($cat -and $cat.supports -contains 'graphics')
}
function Test-AnyGameFeature([string]$Feature) { foreach ($i in @(Get-SelectedGameIds)) { if (Test-GameFeature $Feature $i) { return $true } }; return $false }
# The Game page holds Fortnite's Graphics / Keys / Accounts: shown when a picked game supports one of them.
function Test-GamePageWanted { return ((Test-AnyGameFeature 'graphics') -or (Test-AnyGameFeature 'keys') -or (Test-AnyGameFeature 'accounts')) }

# "Stretch, colours, graphics, crosshair, keys, accounts"
function Get-GameFeatureText([string[]]$Supports) {
    $w = @($script:GameFeatures | Where-Object { $Supports -contains $_ })
    if ($w.Count -eq 0) { return '' }
    $t = $w -join ', '
    return ($t.Substring(0, 1).ToUpperInvariant() + $t.Substring(1))
}

# Display name for a picked .exe: known game, else the file description, else the file name.
function Get-CustomGameName([string]$Path) {
    $e = ConvertTo-ExeName $Path
    if ((Test-Path Function:\Get-GameDisplayName)) { $k = Get-GameDisplayName $e; if ($k -and $k -ne $e) { return $k } }
    $d = Get-CleanGameText (& $script:GamesIO.Describe $Path) 60
    if ($d.Length -ge 2 -and $d.Length -le 32) { return $d }
    return $e
}

# Adds an "Other game" from its .exe (not picked yet: see Complete-GameSelection). Returns { Ok, Id, Message }.
# An .exe of a supported game returns that game's id.
function Add-CustomGame([string]$Path) {
    $r = [pscustomobject]@{ Ok = $false; Id = ''; Message = '' }
    $p = ConvertTo-GamePath $Path
    if (-not $p) { $r.Message = (Tx 'Pick the game''s .exe file'); return $r }
    if (-not (& $script:GamesIO.Exists $p)) { $r.Message = (Tx 'File not found'); return $r }
    $exe = ConvertTo-ExeName $p; $id = New-CustomGameId $p
    if (-not $id) { $r.Message = (Tx 'This file name cannot be used'); return $r }
    $cat = $script:GameCatalog | Where-Object { @($_.exes) -contains $exe } | Select-Object -First 1
    if ($cat) { $r.Ok = $true; $r.Id = $cat.id; $r.Message = (Tx 'That is {0}' $cat.name); return $r }
    $old = Find-GameProfile $id
    if ($old -and -not (Test-ListOnlyProfile $old)) { $old.path = $p; $r.Ok = $true; $r.Id = $id; Save-Store; return $r }
    if (@($script:Store.settings.gameProfiles | Where-Object { $_ -and -not (Get-CatalogGame $_.id) -and -not (Test-ListOnlyProfile $_) }).Count -ge $script:GameCustomMax) { $r.Message = (Tx '{0} other games at most' $script:GameCustomMax); return $r }
    if ($old) { $old.path = $p; $old.listOnly = $false; $r.Ok = $true; $r.Id = $id; Save-Store; return $r }
    $script:Store.settings.gameProfiles = @(@($script:Store.settings.gameProfiles) | Where-Object { $_ }) + (New-GameProfile $id (Get-CleanGameText (Get-CustomGameName $p) 40) $p)
    # "Activate when the game starts" / "Back to normal when the game closes" watch this list (src\core\GameProfiles.ps1)
    if ((Test-Path Function:\Add-Game) -and -not (Find-Game $exe)) { [void](Add-Game $exe) }
    Save-Store
    $r.Ok = $true; $r.Id = $id
    return $r
}

# The player's choice (first-run screen or Settings > My games). Other games left out are forgotten. $false = nothing valid.
# -AllowEmpty (first run, no game picked): stores an empty list; Get-SelectedGameIds then falls back to Fortnite, as for old data.
function Complete-GameSelection([string[]]$Ids, [switch]$AllowEmpty) {
    $s = $script:Store.settings
    $ids = @(ConvertTo-GameIdList $Ids | Where-Object { (Get-CatalogGame $_) -or (Find-GameProfile $_) })
    if ($ids.Count -eq 0 -and -not $AllowEmpty) { return $false }
    foreach ($g in @($s.gameProfiles | Where-Object { $_ -and -not (Get-CatalogGame $_.id) -and $ids -notcontains $_.id -and -not (Test-ListOnlyProfile $_) })) {
        $e = $g.id.Substring(4)
        if ((Test-Path Function:\Find-Game) -and (Find-Game $e)) {
            if (-not (Find-Game $e).preset) { [void](Remove-Game $e) } elseif ($g.PSObject.Properties['listOnly']) { $g.listOnly = $true }   # still in the Games list: keeps its profile
        }
    }
    foreach ($g in @($s.gameProfiles | Where-Object { $_ -and $ids -contains $_.id -and (Test-ListOnlyProfile $_) })) { $g.listOnly = $false }   # picked now
    $s.gameProfiles = @(@($s.gameProfiles) | Where-Object { $_ -and ((Get-CatalogGame $_.id) -or $ids -contains $_.id -or (Test-ListOnlyProfile $_)) })
    $s.games = $ids
    $s.firstRunDone = $true
    Save-Store
    return $true
}

# Current preset + Home switches go into the game's profile.
function Save-GameProfileState([string]$Id, $Cur) {
    $gp = Find-GameProfile $Id
    if (-not $gp -and (Get-CatalogGame $Id)) { $gp = Get-GameProfile $Id }
    if (-not $gp -or -not $Cur) { return }
    $gp.preset = [string]$Cur.name; $gp.mStretch = [bool]$Cur.mStretch; $gp.mColors = [bool]$Cur.mColors
    $gp.mGfx = [bool]$Cur.mGfx -and (Test-GameKeepsGfx $Id)
}

# Leaves $FromId (its state saved from $Cur), makes $Id the active game and returns the profile to load: the game's
# last preset (or the current one for a game seen for the first time) with that game's own switches. $null = not picked.
function Switch-GameProfile([string]$Id, $Cur, [string]$FromId = '') {
    if (@(Get-SelectedGameIds) -notcontains $Id) { return $null }
    if (-not $FromId) { $FromId = Get-ActiveGameId }
    if ($Cur -and $FromId) { Save-GameProfileState $FromId $Cur }
    $script:Store.settings.activeGame = $Id
    $gp = Get-GameProfile $Id
    if (-not $gp) { return $null }
    $src = $null
    if ($gp.preset) { $src = @(Get-Presets) | Where-Object { $_.name -eq $gp.preset } | Select-Object -First 1 }
    if (-not $src) { $src = if ($Cur) { $Cur } else { @(Get-Presets)[0] } }
    if (-not $src) { return $null }
    $p = ConvertTo-Profile $src
    $p.mStretch = [bool]$gp.mStretch; $p.mColors = [bool]$gp.mColors
    $p.mGfx = [bool]$gp.mGfx -and (Test-GameKeepsGfx $Id)
    $p.mScreen = [bool]($p.mStretch -or $p.mColors)
    $gp.preset = [string]$p.name
    return $p
}

function New-NameSet($Names) {
    # built by .NET in one call: a PowerShell loop over some 300 process names cost milliseconds, several times per tick
    return , [Collections.Generic.HashSet[string]]::new([string[]]@($Names), [StringComparer]::OrdinalIgnoreCase)
}
function Test-GameRunning($Info, $Names) {
    if (-not $Info) { return $false }
    $set = New-NameSet $Names
    foreach ($e in @($Info.Exes)) { if ($e -and $set.Contains($e)) { return $true } }
    return $false
}

# Picked game running now ('' = none); the active game wins when several run.
function Find-RunningGameId($Names) {
    $act = Get-ActiveGameId; $hit = ''
    foreach ($id in @(Get-SelectedGameIds)) {
        if (Test-GameRunning (Get-GameInfo $id) $Names) { if ($id -eq $act) { return $id }; if (-not $hit) { $hit = $id } }
    }
    return $hit
}

# 2 s tick: id of the game to switch to, or ''. Only when a game STARTS (an edge), never while Tryhard mode is on.
function Step-GameDetect($Names, [bool]$Active) {
    $det = Find-RunningGameId $Names
    $was = $script:GameDetect.Was
    $script:GameDetect.Was = $det
    if (-not $det -or $det -eq $was -or $Active -or $det -eq (Get-ActiveGameId)) { return '' }
    return $det
}

# Starts an "Other game" from its .exe (Fortnite starts through Epic, see Start-FortniteGame). { Ok, Launched, Message }
function Start-GameExe($Info, $Names = $null) {
    $r = [pscustomobject]@{ Ok = $false; Launched = $false; Message = '' }
    if (-not $Info) { $r.Message = (Tx 'no game'); return $r }
    if (-not $Info.Path) { $r.Message = (Tx 'no .exe known for {0}' $Info.Name); return $r }
    if ($null -ne $Names -and (Test-GameRunning $Info $Names)) { $r.Ok = $true; $r.Message = (Tx '{0} is already running' $Info.Name); return $r }
    if (-not (& $script:GamesIO.Exists $Info.Path)) { $r.Message = (Tx '{0} not found ({1})' $Info.Name $Info.Path); return $r }
    try { & $script:GamesIO.Start $Info.Path; $r.Ok = $true; $r.Launched = $true; $r.Message = (Tx '{0} launched' $Info.Name) }
    catch { Write-Log WARN "Launch $($Info.Path): $($_.Exception.Message)"; $r.Message = (Tx 'could not launch {0}' $Info.Name) }
    return $r
}

# Before data.json is read the first time by this version: a copy of the file as it was (kept once).
function Backup-StoreBeforeGames([string]$File) {
    try {
        $bak = Join-Path (Split-Path $File -Parent) 'data.before-games.json'
        if (-not (Test-Path -LiteralPath $File) -or (Test-Path -LiteralPath $bak)) { return '' }
        if ([IO.File]::ReadAllText($File) -match '"gamesVersion"\s*:\s*[1-9]') { return '' }
        Copy-Item -LiteralPath $File -Destination $bak -Force
        Write-Log INFO "Games: data.json copied to $bak before the per-game migration"
        return $bak
    } catch { Write-Log WARN "Games backup: $($_.Exception.Message)"; return '' }
}

# Startup: cleans the game settings; once (gamesVersion), the single-game setup becomes the Fortnite profile.
# Players who already used FastConfig keep Fortnite and are not shown the first-run screen.
function Initialize-GameProfiles {
    $s = $script:Store.settings
    $s.gameProfiles = @(ConvertTo-GameProfileList $s.gameProfiles)
    $s.games = @(ConvertTo-GameIdList $s.games | Where-Object { (Get-CatalogGame $_) -or (Find-GameProfile $_) })
    $s.firstRunDone = ConvertTo-FlagBool $s.firstRunDone $false
    if ((Limit-Int $s.gamesVersion 0 99 0) -lt $script:GamesVersion) {
        $fn = Get-GameProfile 'fortnite'
        $w = $script:Store.working
        if (@(Get-Presets).Count -gt 0 -or $null -ne $w) {
            $fn.preset = if ($w -and $w.name) { [string]$w.name } elseif ($s.lastPreset) { [string]$s.lastPreset } else { [string](@(Get-Presets)[0].name) }
            if ($w) { $fn.mStretch = [bool]$w.mStretch; $fn.mColors = [bool]$w.mColors; $fn.mGfx = [bool]$w.mGfx }
            $s.firstRunDone = $true
            if (@($s.games).Count -eq 0) { $s.games = @('fortnite') }
            Write-Log INFO "Games: setup moved to the Fortnite profile (preset '$($fn.preset)')"
        }
        $s.gamesVersion = $script:GamesVersion
    }
    $s.activeGame = Get-ActiveGameId
    [void](Get-GameProfile 'fortnite')
    if (Test-Path Function:\Get-Games) { foreach ($e in @(Get-Games)) { Add-ListGameProfile ([string]$e.exe) ([string]$e.name) } }   # entries added before they had a profile
    Initialize-PresetModel
    Save-Store
}

# ---------- Preset model ----------
# A preset = Screen (stretch) + Colours + Game graphics, each with its own include switch (mStretch / mColors / mGfx), plus a
# PC boost row (mBoost) and the game it was made for (game, '' = every game). Crosshair / overlays / stats / decor are NOT in
# the preset: they are global (settings.activateModules) with an optional per-game override (gameProfile.modules).
# Old presets: ConvertTo-Profile gives them mBoost = $false and game = '' (nothing changes for them); this one-time pass
# (settings.presetsVersion) only rewrites the stored lists so the new fields are saved.
function Initialize-PresetModel {
    try {
        $s = $script:Store.settings
        if ((Limit-Int $s.presetsVersion 0 99 0) -ge 1) { return }
        $script:Store.presets = @(@($script:Store.presets) | ForEach-Object { ConvertTo-Profile $_ } | Where-Object { $_ })
        if ($script:Store.working) { $script:Store.working = ConvertTo-Profile $script:Store.working }
        $s | Add-Member -NotePropertyName presetsVersion -NotePropertyValue 1 -Force
    } catch { Write-Log WARN "Preset model migration: $($_.Exception.Message)" }
}

# Game id of a process name: a catalog game, or the picked 'exe:<name>' game; '' = not a game FastConfig knows.
function Get-GameIdForExe([string]$Exe) {
    $e = ConvertTo-ExeName $Exe
    if (-not $e) { return '' }
    foreach ($cat in $script:GameCatalog) { if (@($cat.exes) -contains $e) { return [string]$cat.id } }
    $id = 'exe:' + $e.ToLowerInvariant()
    if (Find-GameProfile $id) { return $id }
    foreach ($g in $script:GameListedAll) { if (@($g.exes) -contains $e -and @($script:Store.settings.games) -contains $g.id) { return [string]$g.id } }
    return ''
}

# Presets made for the game, plus the ones for every game.
function Get-PresetsForGame([string]$GameId = '') {
    @(Get-Presets | Where-Object { $_ -and (-not [string]$_.game -or -not $GameId -or [string]$_.game -eq $GameId) })
}

# A new preset for a game (every picked game can have its own): copy of $From, or a neutral one. Parts the game cannot use
# are switched off. Saved; returns the preset or $null.
function New-PresetForGame([string]$GameId, [string]$Name = '', $From = $null) {
    $info = Get-GameInfo $GameId
    if (-not $info) { return $null }
    $n = if ($Name) { $Name } else { Tx '{0} preset' $info.Name }
    if ($n.Length -gt 36) { $n = $n.Substring(0, 36).Trim() }
    $n = Get-UniquePresetName $n
    $p = if ($From) { ConvertTo-Profile $From } else { New-Profile -Name $n }
    $p.name = $n; $p.game = $GameId
    if (-not (Test-GameKeepsGfx $GameId)) { $p.mGfx = $false }
    if ($info.Supports -notcontains 'stretch') { $p.mStretch = $false; $p.res = '' }
    if ($info.Supports -notcontains 'colours') { $p.mColors = $false }
    $p.mScreen = [bool]($p.mStretch -or $p.mColors)
    Save-Preset $p
    return $p
}

# The preset a game loads (its profile): $null name = none.
function Set-GameActivePreset([string]$GameId, [string]$PresetName) {
    $gp = Find-GameProfile $GameId
    if (-not $gp -and (Get-CatalogGame $GameId)) { $gp = Get-GameProfile $GameId }
    if (-not $gp) { return $false }
    $gp.preset = Get-CleanGameText $PresetName 40
    Save-Store
    return $true
}

# On-screen modules Activate turns on for a game: its own list when it has one, else the global list.
function Get-ActivateModuleIds([string]$GameId = '') {
    $list = $null
    if ($GameId) {
        $gp = Find-GameProfile $GameId
        if ($gp -and $gp.PSObject.Properties['modules'] -and $null -ne $gp.modules -and $gp.modules -isnot [string]) { $list = @($gp.modules) }
    }
    if ($null -eq $list) { $s = $script:Store.settings; $list = if ($s.PSObject.Properties['activateModules']) { @($s.activateModules) } else { @() } }
    return @(ConvertTo-ActivateModuleList $list)
}
function Set-ActivateModuleIds([string[]]$Ids, [string]$GameId = '', [switch]$Global) {
    $l = @(ConvertTo-ActivateModuleList $Ids)
    $gp = if ($GameId -and -not $Global) { Find-GameProfile $GameId } else { $null }
    if ($gp) { $gp.modules = $l } else { $script:Store.settings.activateModules = $l }
    Save-Store
}
# Back to the global list for this game.
function Clear-GameActivateModules([string]$GameId) { $gp = Find-GameProfile $GameId; if ($gp) { $gp.modules = $null; Save-Store } }

# ---------- per-game options (WP5): launchAfter / launchDelay / launchAccount / autoActivate / autoRevert ----------
# Read with Get-GameSetting (src\core\Storage.ps1: the game's own value, else the global one); written here. The Game page
# (src\app\GamesPage.ps1) is the only editor. Changing one game never moves another: before the first write every profile
# that still follows the global value gets that value written into it.
$script:GameSettingNames = @('launchAfter', 'launchDelay', 'launchAccount', 'autoActivate', 'autoRevert')
# The old global keys were Fortnite's values. Until every reader (Actions.ps1, Home, MainWindow) asks Get-GameSetting, a write
# for Fortnite is mirrored into them so Activate honours it. Set to $false once those readers are switched over.
$script:GameSettingMirrorLegacy = $false
$script:GameSettingLegacyKey = @{ launchAfter = 'launchAfter'; launchDelay = 'launchDelay'; launchAccount = 'launchAccount'; autoActivate = 'autoDetectGame'; autoRevert = 'autoRevert' }
function Set-GameSetting([string]$GameId, [string]$Name, $Value) {
    if ($script:GameSettingNames -notcontains $Name) { return $false }
    $gp = Get-GameProfile $GameId
    if (-not $gp -or -not $gp.PSObject.Properties[$Name]) { return $false }
    foreach ($o in @($script:Store.settings.gameProfiles)) {
        if (-not $o) { continue }
        foreach ($n in $script:GameSettingNames) { if ($o.PSObject.Properties[$n] -and $null -eq $o.$n) { $o.$n = Get-GameSetting ([string]$o.id) $n } }
    }
    $v = switch ($Name) { 'launchDelay' { Limit-Int $Value 0 30 0 } 'launchAccount' { Get-CleanGameText $Value 64 } default { [bool]$Value } }
    $gp.$Name = $v
    if ($script:GameSettingMirrorLegacy -and $GameId -eq 'fortnite') {
        $k = $script:GameSettingLegacyKey[$Name]; $s = $script:Store.settings
        if ($s.PSObject.Properties[$k]) { $s.$k = $v } else { $s | Add-Member -NotePropertyName $k -NotePropertyValue $v -Force }
    }
    Save-Store
    return $true
}
# What the game does by itself when it starts / closes: { Activate; Revert } (bools).
function Get-GameAutoOptions([string]$GameId) {
    [pscustomobject]@{ Activate = [bool](Get-GameSetting $GameId 'autoActivate'); Revert = [bool](Get-GameSetting $GameId 'autoRevert') }
}
# One time (settings.autoFollowVersion 0 -> 1, docs\REVIEW-usability-final.md P1-1): "Back to normal when it closes" was off by
# default while "Activate when it starts" was on, so the desktop stayed stretched after the game. Where a game activates by
# itself and does not go back by itself, it now does. Games that do not auto-activate keep their value; any choice made
# after this runs is kept (it never runs again). Called at the end of Initialize-ReorgSettings (src\core\Storage.ps1).
$script:AutoFollowVersion = 1
function Initialize-AutoFollow {
    try {
        $s = $script:Store.settings
        if ((Limit-Int $s.autoFollowVersion 0 99 0) -ge $script:AutoFollowVersion) { return }
        $n = 0
        if ((ConvertTo-FlagBool $s.autoDetectGame $true) -and -not (ConvertTo-FlagBool $s.autoRevert $true)) { $s.autoRevert = $true; $n++ }
        foreach ($gp in @($s.gameProfiles)) {
            if (-not $gp -or -not $gp.PSObject.Properties['autoRevert']) { continue }
            if ($gp.autoRevert -eq $false -and [bool](Get-GameSetting ([string]$gp.id) 'autoActivate')) { $gp.autoRevert = $true; $n++ }
        }
        if ($s.PSObject.Properties['autoFollowVersion']) { $s.autoFollowVersion = $script:AutoFollowVersion } else { $s | Add-Member -NotePropertyName autoFollowVersion -NotePropertyValue $script:AutoFollowVersion -Force }
        if ($n) { Write-Log INFO "Auto follow: Back to normal when the game closes turned on ($n)" }
    } catch { Write-Log WARN "Auto follow migration: $($_.Exception.Message)" }
}
# The saved Epic account Activate / Launch uses for a game: its id, or '' (the launcher's current account, or the game has none).
function Get-GameLaunchAccountId([string]$GameId) {
    if (-not (Test-GameFeature 'accounts' $GameId)) { return '' }
    $a = [string](Get-GameSetting $GameId 'launchAccount')
    if ($a -and @(Get-Accounts | Where-Object { $_.id -eq $a }).Count) { return $a }
    return ''
}

# Starts the game through its launcher (Epic URI for Fortnite, the picked .exe for others). Settings are applied by the
# caller first. { Ok, Message }
function Start-GameWithLauncher([string]$GameId) {
    $r = [pscustomobject]@{ Ok = $false; Message = '' }
    if ($GameId -eq 'fortnite' -and (Get-Command Sync-RendererChoice -ErrorAction SilentlyContinue)) { [void](Sync-RendererChoice -Now) }
    $info = Get-GameInfo $GameId
    if (-not $info) { $r.Message = (Tx 'Game not found'); return $r }
    $l = $script:GameLaunchers[$GameId]
    if ($l -and $l.Kind -eq 'epic' -and (Test-FortnitePart)) {
        try { & $script:GamesIO.StartUri $l.Uri; $r.Ok = $true; $r.Message = (Tx '{0} is starting through {1}' $info.Name $l.Label) }
        catch { Write-Log WARN "Launch $GameId : $($_.Exception.Message)"; $r.Message = (Tx 'Could not start {0}. Is {1} installed?' $info.Name $l.Label) }
        return $r
    }
    $x = Start-GameExe $info (Get-RunningProcessNames)
    $r.Ok = [bool]$x.Ok; $r.Message = [string]$x.Message
    return $r
}
