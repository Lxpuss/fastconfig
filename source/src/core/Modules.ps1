# Modules: the app is made of modules and tools. Every one is available in the Library (page key 'Modules': Open); a
# heart = listed in the sidebar (menu order, else the order they were hearted). Home, Library and Settings are core.
#   settings.modulesOn / modulesOff = modules in use / not in use. 'In use' gates the module's background features
#                             (Test-Feature, src\app\Product.ps1); it is not a switch the player sees: a module comes into
#                             use the first time its page is opened (Invoke-ModuleWake, src\app\ModulesPage.ps1), and its
#                             page's own switches decide what runs. Anything not listed follows its default.
#   settings.modulesFav     = hearted modules, oldest first (= the sidebar)
#   settings.modulesSeen    = 'New' badges already seen
#   settings.modulesActive  = modules whose master switch ('Active') was last seen on (a record: the truth is the
#                             module's own state, see Get-ModuleActive); settings.modulesMemo = what each master
#                             switch turned off, put back when it is turned on again (overlays, decor).
#   settings.modulesVersion = 1: the old Settings > Extra features switches (extraOverlays / extraCrosshair / extraPerf)
#                             became module choices (those keys are kept in step for older code); 2: no more Add switch,
#                             the hearts are exactly what the sidebar showed; 3: master switch ('Active') added, nothing
#                             changes for the player (Active = what was already running); 4: V1 reorganisation
#                             (docs\REORG-PLAN.md, WP0): 'screen' and 'optimization' retired (their hearts dropped; an
#                             Active Optimization becomes PC boost = mBoost on the working preset), 'game' is a pinned game
#                             page (no heart), 'controller' is a tool and keeps its heart.
# Game relevance reuses the game table (src\core\Games.ps1): Needs = game features, at least one picked game must have one.
#
# Three kinds, computed from the Group (Register-Module):
#   Group 'Utilities' -> Kind 'Tool'    open-and-use pages, nothing keeps running because of them (no master switch)
#   Group 'Game'      -> Kind 'Game'    the game page, one sidebar item under Home titled with the game name, pinned:
#                                       never hearted, never in the Library, shown while a picked game can use it
#   anything else     -> Kind 'Module'  live features drawn on screen, each with its master switch (On / Off)
# Tools come first everywhere (Library, sidebar, Customise menu): Get-StoreModules, Get-ModuleNavKeys.
# A module whose page builder is not loaded yet (a later work package) shows as 'Coming soon' (Test-ModulePageReady):
# defining Build-<Page>Page in its own file is all it takes to light it up.

$script:ModulesVersion = 8
$script:ModuleCatalog = New-Object Collections.Generic.List[object]
$script:RetiredModuleIds = @('screen', 'optimization')   # registry v4: gone (pages kept as aliases, src\app\Product.ps1 $script:PageAliases)

# Adding a module = one line. Page = key of $script:AllPages it opens (src\app\Product.ps1); Nav = sidebar key (default Page).
function Register-Module {
    param([Parameter(Mandatory)][string]$Id, [string]$Page = '', [string]$Title = '', [string]$Desc = '', [string]$Icon = '', [string]$Group = 'Tools',   # i18n-ok (ids)
        [string[]]$Needs = @(), [bool]$On = $true, [switch]$Core, [switch]$New, [switch]$Soon, [string]$Nav = '',
        [switch]$Master, [string]$Note = '', [string]$PageNote = '', [string]$Section = '', [switch]$Rec, [string]$Info = '', [string]$PartOf = '')   # PartOf: one line of that module's page, never listed by itself
    $old = $script:ModuleCatalog | Where-Object { $_.Id -eq $Id } | Select-Object -First 1
    if ($old) { [void]$script:ModuleCatalog.Remove($old) }
    $script:ModuleById = $null   # Get-Module's index
    $kind = if ($Group -eq 'Utilities') { 'Tool' } elseif ($Group -eq 'Game') { 'Game' } else { 'Module' }   # i18n-ok (ids)
    $script:ModuleCatalog.Add([pscustomobject]@{
        Id = $Id; Page = $Page; Nav = $(if ($Nav) { $Nav } elseif ($Page) { $Page } else { $Id }); Title = $(if ($Title) { $Title } else { $Id })
        Desc = $Desc; Icon = $(if ($Icon) { $Icon } else { $Id }); Group = $Group; Kind = $kind; Pinned = ($kind -eq 'Game'); Needs = @($Needs); On = $On; Core = [bool]$Core; New = [bool]$New; Soon = [bool]$Soon
        Master = [bool]$Master; Note = $(if ($Note) { $Note } else { '' }); PageNote = $PageNote
        Section = $(if ($Section) { $Section } else { $Group }); Rec = [bool]$Rec; Info = $Info; PartOf = $PartOf   # Section = the Library group caption; Rec = in the Recommended starter set; Info = the card's one line
    })
}

Register-Module home -Page Home -Title 'Home' -Icon home -Core   # i18n: keys
# Game page: titled with the active game's name in the sidebar (Get-NavTitle, src\app\MainWindow.ps1)
Register-Module game -Page Game -Title 'Game' -Desc 'Graphics, key presets and the account switcher.' -Icon game -Group 'Game' -Needs graphics, keys, accounts   # i18n: keys
# The fixed pages of the sidebar (0.9.4): registered before the module groups, so a page key finds its own page first
Register-Module screencol -Page Presets -Title 'Screen and colours' -Icon screen -Core   # i18n: keys
Register-Module onscreen -Page OnScreen -Title 'On screen' -Icon overlays -Core   # i18n: keys
Register-Module pcboost -Page PcBoost -Title 'PC boost' -Icon optimization -Core   # i18n: keys
Register-Module capture -Page CaptureList -Title 'Capture' -Icon screenrec -Core   # i18n: keys
# Modules: live features with a master switch
Register-Module crosshair -Page Crosshair -Title 'Crosshair' -Desc 'Your own crosshair, drawn over the game.' -Icon crosshair -Group 'On screen' -Needs crosshair -Master   # i18n: keys
Register-Module overlays -Page Overlays -Title 'On-screen keys' -Desc 'Keyboard, WASD, mouse and controller on screen.' -Icon overlays -Group 'On screen' -Master   # i18n: keys
Register-Module stats -Page Stats -Title 'In-game stats' -Desc 'FPS, CPU, GPU, RAM and ping in a corner.' -Icon stats -Group 'On screen' -On $false -New -Master   # i18n: keys
Register-Module decor -Page Decor -Title 'Decor' -Desc 'Pictures, GIFs and text on your screen.' -Icon decor -Group 'On screen' -On $false -New -Master   # i18n: keys
Register-Module nowplaying -Page NowPlaying -Title 'Now playing' -Desc 'The track playing on your PC, as a card on screen.' -Icon nowplaying -Group 'On screen' -On $false -New -Master   # i18n: keys
Register-Module mic -Page Mic -Title 'Microphone' -Desc 'Shows if your mic is open or muted, with a live level.' -Icon mic -Group 'On screen' -On $false -New -Master   # i18n: keys
# Capture (src\core\Captures.ps1): three separate modules over one engine, nothing drawn over the game, off until switched on
Register-Module clips -Page Clips -Title 'Clips' -Desc 'Keeps the last seconds; a shortcut saves them as a video.' -Icon clips -Group 'Capture' -On $false -New -Master   # i18n: keys
Register-Module screenrec -Page Recording -Title 'Screen recording' -Desc 'A shortcut starts and stops a video of your screen or game.' -Icon screenrec -Group 'Capture' -On $false -New -Master   # i18n: keys
Register-Module screenshot -Page Screenshot -Title 'Screenshot' -Desc 'A shortcut saves your screen as a picture.' -Icon screenshot -Group 'Capture' -On $false -New -Master   # i18n: keys
# App volume (src\core\AppVolume.ps1): volume and mute per program, off until switched on
Register-Module appvolume -Page AppVolume -Title 'App volume' -Desc 'Volume and mute for each app, without leaving your game.' -Icon appvolume -Group 'Sound' -On $false -New -Master   # i18n: keys
Register-Module recap -Page Recap -Title 'Session recap' -Desc 'When a game closes, a card shows how long you played.' -Icon recap -Group 'On screen' -On $false -New -Master   # i18n: keys
# Tools (Group 'Utilities'): pages you open, use and leave; no master switch. Pages of later work packages (PcCheck,
# Sensitivity, KeyPresets, Accounts, Sharing, Backup) are 'Coming soon' until their Build-<Page>Page function exists.
# Icons not drawn yet in src\ui\ModuleViews.cs (pccheck, sensitivity, keypresets, accounts, sharing, backup): hand-off to WP1.
Register-Module launch -Page Launch -Title 'Quick launch' -Desc 'Another game or preset than Home: applied, then the game starts.' -Icon game -Group 'Utilities' -New -Note 'Tool: nothing runs'   # i18n: keys
Register-Module pccheck -Page PcCheck -Title 'PC check' -Desc 'What slows your PC down, with one-click fixes.' -Icon pccheck -Group 'Utilities' -New -Note 'Tool: nothing runs'   # i18n: keys
Register-Module netdiag -Page NetDiag -Title 'Network check' -Desc 'Ping, packet loss and jitter, and what is probably wrong.' -Icon netdiag -Group 'Utilities' -Note 'Tool: nothing runs'   # i18n: keys
Register-Module controller -Page Controller -Title 'Controller test' -Desc 'Drift test, stick curves, vibration check.' -Icon controller -Group 'Utilities' -Note 'Tool: nothing runs'   # i18n: keys
Register-Module sticks -Page Sticks -Title 'Stick calibration' -Desc 'Calibrate the stick crosshair, counter a small drift.' -Icon controller -Group 'Utilities' -Note 'Tool: nothing runs'   # i18n: keys
Register-Module sensitivity -Page Sensitivity -Title 'Sensitivity' -Desc 'Same aim in another game: sensitivity, DPI and cm/360.' -Icon sensitivity -Group 'Utilities' -New -Note 'Tool: nothing runs'   # i18n: keys
Register-Module keypresets -Page KeyPresets -Title 'Key presets' -Desc 'Save, restore and share your Fortnite key bindings.' -Icon keypresets -Group 'Utilities' -Needs keys -New -Note 'Tool: nothing runs'   # i18n: keys
Register-Module accounts -Page Accounts -Title 'Epic accounts' -Desc 'Your Epic logins: save, switch, launcher restart.' -Icon accounts -Group 'Utilities' -Needs accounts -New -Note 'Tool: nothing runs'   # i18n: keys
Register-Module sharing -Page Sharing -Title 'Sharing' -Desc 'Share codes and files for presets, crosshairs and more.' -Icon sharing -Group 'Utilities' -New -Note 'Tool: nothing runs'   # i18n: keys
Register-Module backup -Page Backup -Title 'Backup' -Desc 'Export everything to one file, import it back.' -Icon backup -Group 'Utilities' -New -Note 'Tool: nothing runs'   # i18n: keys
Register-Module extratools -Page ExtraTools -Title 'Extra tools' -Desc 'Helper programs for drift, bass and video. Nothing is installed.' -Icon extratools -Group 'Utilities' -Note 'Tool: nothing runs'   # i18n: keys
# Core: the in-game quick menu's own page, then the Library (store page, page key 'Modules') and Settings at the bottom
Register-Module quickmenu -Page QuickMenu -Title 'Quick menu' -Icon quickmenu -Core   # i18n: keys
Register-Module modules -Page Modules -Title 'Library' -Icon modules -Core   # i18n: keys
Register-Module settings -Page Settings -Title 'Settings' -Icon settings -Core   # i18n: keys

function Get-ModuleCatalog { $script:ModuleCatalog.ToArray() }
# The five areas of the Library, by what the player wants to do, in the order shown. A module's Group says which one it is in.
$script:ModuleAreas = @('Screen and image', 'Over the game', 'Capture', 'PC and sound', 'Tools')   # i18n: keys#group
$script:ModuleAreaOfGroup = @{ 'Activate' = 'Screen and image'; 'On screen' = 'Over the game'; 'Capture' = 'Capture'; 'PC boost' = 'PC and sound'; 'Sound' = 'PC and sound'; 'Utilities' = 'Tools' }   # i18n-ok (ids)
function Get-ModuleArea([string]$Id) { $m = Get-Module $Id; if (-not $m) { return '' }; $a = $script:ModuleAreaOfGroup[[string]$m.Group]; if ($a) { return $a }; return 'Over the game' }   # i18n-ok (ids)
# Called ~90-800 times per UI refresh / page build: an Id index, rebuilt when the catalog changes (Register-Module clears it).
$script:ModuleById = $null
function Get-Module([string]$Id) {
    $ix = $script:ModuleById
    if ($null -eq $ix -or $ix.Count -ne $script:ModuleCatalog.Count) {
        $ix = @{}; foreach ($m in $script:ModuleCatalog) { if (-not $ix.ContainsKey([string]$m.Id)) { $ix[[string]$m.Id] = $m } }
        $script:ModuleById = $ix
    }
    if (-not $Id) { return $null }
    return $ix[$Id]
}
function Get-ModuleByNav([string]$Nav) { foreach ($m in $script:ModuleCatalog) { if ($m.Nav -eq $Nav) { return $m } }; return $null }
# The cards of the Library (store order): tools first, then modules, registration order kept. Core pages and the pinned
# game page are not in the Library.
# V2 features (src\core\Paths.ps1 $script:V2Features) are left out everywhere while hidden.
function Get-StoreModules { $l = @($script:ModuleCatalog.ToArray() | Where-Object { -not $_.Core -and $_.Kind -ne 'Game' -and -not $_.PartOf -and -not (Test-V2Hidden $_.Id) -and ($script:FortnitePart -or -not @($_.Needs | Where-Object { @('graphics', 'keys', 'accounts') -contains $_ }).Count) }); @(@($l | Where-Object { $_.Kind -eq 'Tool' }) + @($l | Where-Object { $_.Kind -eq 'Module' })) }
# Game pages (Kind 'Game') that show in the sidebar now: those the picked games can use, registration order.
function Get-GamePageIds { @($script:ModuleCatalog.ToArray() | Where-Object { $_.Kind -eq 'Game' -and (Test-ModuleAvailable $_.Id) } | ForEach-Object { $_.Id }) }
# 'Tools' / 'Modules' for a sidebar key; '' for Home, the game page(s), the Library and Settings (no section header).
function Get-NavSection([string]$NavKey) { $m = Get-ModuleByNav $NavKey; if (-not $m -or $m.Core -or $m.Kind -eq 'Game') { return '' }; if ($m.Kind -eq 'Tool') { return 'Tools' }; return 'Modules' }   # i18n-ok (ids: drawn through Tx by the sidebar)

function Get-ModuleSettingList([string]$Name) {
    $s = $script:Store.settings
    if (-not $s -or -not $s.PSObject.Properties[$Name]) { return @() }
    $out = New-Object Collections.Generic.List[string]
    [void](Get-Module ''); $ix = $script:ModuleById   # the Id index, fresh (no function call per entry)
    foreach ($x in @($s.$Name)) { if ($x -is [string] -and $x -and $(if ($ix) { $ix.ContainsKey($x) } else { [bool](Get-Module $x) }) -and -not $out.Contains($x)) { $out.Add($x) } }
    return $out.ToArray()
}
function Set-ModuleSettingList([string]$Name, [string[]]$Ids) {
    $s = $script:Store.settings
    $v = @($Ids | Where-Object { $_ })
    if ($s.PSObject.Properties[$Name]) { $s.$Name = $v } else { $s | Add-Member -NotePropertyName $Name -NotePropertyValue $v -Force }
}

# Does at least one of the games ($GameIds, default = picked games) have what the module needs?
function Test-ModuleRelevant([string]$Id, [string[]]$GameIds = $null) {
    $m = Get-Module $Id; if (-not $m) { return $false }
    if ($m.Core -or @($m.Needs).Count -eq 0) { return $true }
    if (-not $ExecutionContext.SessionState.InvokeProvider.Item.Exists('function:Test-GameFeature')) { return $true }
    if ($null -eq $GameIds) { $GameIds = @(Get-SelectedGameIds) }
    foreach ($g in @($GameIds)) {
        $cg = Get-CatalogGame $g
        if ($cg) { foreach ($n in $m.Needs) { if ($cg.supports -contains $n) { return $true } } }
        elseif ($g -like 'exe:*' -or $g -eq 'other') { foreach ($n in $m.Needs) { if (@($script:GameOther.supports) -contains $n) { return $true } } }
    }
    return $false
}

# Games a module works with: 'Every game', or the supported games that have what it needs ('Fortnite').
function Get-ModuleGamesText([string]$Id) {
    $m = Get-Module $Id; if (-not $m) { return '' }
    if (@($m.Needs).Count -eq 0 -or -not (Get-Variable GameCatalog -Scope Script -ErrorAction SilentlyContinue)) { return (Tx 'Every game') }
    foreach ($n in $m.Needs) { if (@($script:GameOther.supports) -contains $n) { return (Tx 'Every game') } }
    $names = @($script:GameCatalog | Where-Object { $g = $_; @($m.Needs | Where-Object { $g.supports -contains $_ }).Count } | ForEach-Object { $_.name })
    return ($names -join ', ')
}

# Does the page the module opens exist in this build? (a module registered before its page is written = 'Soon')
function Test-ModulePageReady($m) {
    if (-not $m.Page) { return $false }
    $ap = $script:AllPages   # (was Get-Variable: ~1 ms, called hundreds of times per Library build)
    if (-not $ap) { return $true }
    if (-not $ap.Contains($m.Page)) { return $false }
    # pages loaded (the app, not the logic tests): the function that builds the page must be there too
    # (Test-Path function: and not Get-Command: a missing builder would make Get-Command search the PATH, ~50 ms, on every refresh)
    $ip = $ExecutionContext.SessionState.InvokeProvider.Item   # the provider's own Exists: the same answer as Test-Path function:, about 10 times faster (about 900 calls per Library build)
    if ($ip.Exists('function:Build-HomePage') -and -not $ip.Exists('function:' + [string]$ap[$m.Page])) { return $false }
    return $true
}

# Why the module cannot be opened now ('' = it can): 'Coming soon', or 'Needs Fortnite'.
function Get-ModuleBlockReason([string]$Id) {
    $m = Get-Module $Id; if (-not $m) { return 'Unknown' }   # i18n-ok (identity, compared: Get-ModuleBlockText is the display)
    if (Test-V2Hidden $Id) { return 'Coming soon' }   # i18n-ok (V2 feature: hidden, src\core\Paths.ps1)
    if ($m.Soon -or (-not $m.PartOf -and -not (Test-ModulePageReady $m))) { return 'Coming soon' }   # i18n-ok (identity, compared by ModulesPage.ps1)
    if (-not (Test-ModuleRelevant $Id)) { return "Needs $((Get-ModuleGamesText $Id) -replace ', ', ' or ')" }   # i18n-ok (identity)
    return ''
}

# The reason above, as shown to the player (Get-ModuleBlockReason stays English: it is compared).
function Get-ModuleBlockText([string]$Id) {
    $why = [string](Get-ModuleBlockReason $Id)
    if (-not $why) { return '' }
    if ($why -like 'Needs *') { $g = @(([string](Get-ModuleGamesText $Id)) -split ', ' | Where-Object { $_ }); return (Tx 'Needs {0}' ($g -join (' ' + (Tx 'or') + ' '))) }
    return (Tx $why)
}

# In use (or the default): core = always, soon = never. Not a switch the player sees (see the top of this file).
function Test-ModuleEnabled([string]$Id) {
    $m = Get-Module $Id; if (-not $m) { return $false }
    if ($m.Core) { return $true }
    if ($m.Soon -or (Test-V2Hidden $Id)) { return $false }   # a hidden V2 feature never runs, whatever was saved
    if (Test-ModuleInList 'modulesOn' $Id) { return $true }
    if (Test-ModuleInList 'modulesOff' $Id) { return $false }
    return [bool]$m.On
}
# Is a (known) module id in a settings list? The same answer as (Get-ModuleSettingList $Name) -contains $Id without building the
# cleaned list: called for every card of the Library, every Home row and several times per tick (about 650 times per Library sync).
function Test-ModuleInList([string]$Name, [string]$Id) {
    $s = $script:Store.settings
    if (-not $s -or -not $s.PSObject.Properties[$Name]) { return $false }
    foreach ($x in @($s.$Name)) { if ($x -is [string] -and [string]::Equals($x, $Id, [StringComparison]::OrdinalIgnoreCase)) { return $true } }
    return $false
}
# In use and usable with the picked games: its background features may run (each behind its page's own switches).
function Test-ModuleOn([string]$Id) { (Test-ModuleEnabled $Id) -and (Test-ModuleRelevant $Id) }
# Can be opened and hearted now: core, or a module with a page that works with the picked games (in use or not).
function Test-ModuleAvailable([string]$Id) { $m = Get-Module $Id; [bool]($m -and ($m.Core -or -not (Get-ModuleBlockReason $Id))) }

# Old Settings > Extra features keys, kept in step (older code and data read them).
$script:ModuleLegacyKeys = @{ overlays = 'extraOverlays'; crosshair = 'extraCrosshair'; optimization = 'extraPerf' }

# In use / not in use (hearts are separate). $false = refused (core, soon, not for the picked games).
function Set-ModuleEnabled([string]$Id, [bool]$On) {
    $m = Get-Module $Id
    if (-not $m -or $m.Core -or $m.Soon) { return $false }
    if ($On -and ((Test-V2Hidden $Id) -or -not (Test-ModuleRelevant $Id))) { return $false }
    $onL = @(Get-ModuleSettingList 'modulesOn' | Where-Object { $_ -ne $Id }); $offL = @(Get-ModuleSettingList 'modulesOff' | Where-Object { $_ -ne $Id })
    if ($On) { $onL += $Id } else { $offL += $Id }
    Set-ModuleSettingList 'modulesOn' $onL; Set-ModuleSettingList 'modulesOff' $offL
    $k = $script:ModuleLegacyKeys[$Id]
    if ($k) { $script:Store.settings | Add-Member -NotePropertyName $k -NotePropertyValue $On -Force }
    Save-Store
    return $true
}

# Hearted modules that can be opened, oldest heart first (the sidebar order). A heart on a module the picked games
# cannot use is kept, hidden, and comes back when such a game is picked again.
function Get-ModuleFavorites { @(Get-MenuOrderedIds @(Get-ModuleSettingList 'modulesFav' | Where-Object { $m = Get-Module $_; $m.Kind -ne 'Game' -and (Test-ModuleAvailable $_) })) }   # menu order (Customise menu), else heart order; the game page is pinned, never a heart
# Is it hearted? Membership only (the order of the menu plays no part): the same answer as (Get-ModuleFavorites) -contains $Id, which built and
# ordered the whole list for every card of the Library (3 ms a call).
function Test-ModuleFavorite([string]$Id) {
    if (-not (Test-ModuleInList 'modulesFav' $Id)) { return $false }
    $m = Get-Module $Id
    return [bool]($m -and $m.Kind -ne 'Game' -and (Test-ModuleAvailable $Id))
}
# Heart / unheart. A new heart goes last. Hearting starts nothing. $false = refused (core, pinned game page, soon, not for these games).
function Set-ModuleFavorite([string]$Id, [bool]$On) {
    $m = Get-Module $Id
    if (-not $m -or $m.Core -or $m.Kind -eq 'Game') { return $false }
    if ($On -and -not (Test-ModuleAvailable $Id)) { return $false }
    $l = @(Get-ModuleSettingList 'modulesFav' | Where-Object { $_ -ne $Id })
    if ($On) { $l += $Id }
    Set-ModuleSettingList 'modulesFav' $l
    Save-Store
    return $true
}
function Switch-ModuleFavorite([string]$Id) { $n = -not (Test-ModuleFavorite $Id); if (Set-ModuleFavorite $Id $n) { return $n }; return (Test-ModuleFavorite $Id) }

# Sidebar keys, top to bottom (0.9.4, docs\AUDIT-LOGIQUE-0.9.3.1.md 2.1): the same list for everyone, always in this order.
# Home, the game page, Screen and colours, On screen, PC boost, Capture (only once a capture module is added), then the
# Library and Settings at the bottom. Hearts and settings.menuOrder no longer shape it.
$script:CaptureModuleIds = @('clips', 'screenrec', 'screenshot')
function Get-ModuleNavKeys {
    $l = New-Object Collections.Generic.List[string]
    $l.Add('Home')   # i18n-ok (page keys)
    foreach ($id in @(Get-GamePageIds)) { $k = (Get-Module $id).Nav; if (-not $l.Contains($k)) { $l.Add($k) } }
    $l.Add('Presets'); $l.Add('OnScreen'); $l.Add('PcBoost')   # i18n-ok (page keys)
    if (@($script:CaptureModuleIds | Where-Object { Test-ModuleAdded $_ }).Count) { $l.Add('CaptureList') }   # i18n-ok
    $l.Add('Modules'); $l.Add('Settings')   # i18n-ok (page keys)
    return $l.ToArray()
}

# A module is 'added' (on Home and its list page) when anything of the player's points at it: added from the Library or
# Home, hearted in an older version, part of Activate, always on, or running now.
function Test-ModuleAdded([string]$Id, [switch]$Chosen) {
    if (-not (Test-ModuleAvailable $Id)) { return $false }
    if (-not $Chosen -and ($Id -eq 'crosshair' -or $Id -eq 'overlays')) { return $true }   # built-in lines of Home (-Chosen: only if in use)
    if (Test-ModuleInList 'homeModules' $Id) { return $true }
    if (Test-ModuleInList 'modulesFav' $Id) { return $true }
    if (Test-AlwaysOn $Id) { return $true }
    if ($ExecutionContext.SessionState.InvokeProvider.Item.Exists('function:Get-ActivateModuleIds')) {
        $g = if (Test-Path Function:\Get-ActiveGameId) { Get-ActiveGameId } else { '' }
        if (@(Get-ActivateModuleIds $g) -contains $Id) { return $true }
    }
    return [bool](Test-ModuleInList 'modulesActive' $Id)
}

# One time (0.9.4): the 'On Home' heart is gone. What it hid from Activate is switched off where the switch now lives,
# so Activate does exactly what it did. The old lists are copied to settings.navLegacy first; nothing is deleted.
function Invoke-NavMigration {
    $st = $script:Store; $s = $st.settings
    if ($null -ne (Get-ModProp $s 'navLegacy')) { return $false }
    $hidden = @(@(Get-ModProp $s 'homeHidden') | Where-Object { $_ -is [string] -and $_ })
    $presets = @(@($st.presets) | Where-Object { $_ })
    if ($st.working -and $st.working -isnot [string]) { $presets += $st.working }
    if ($script:Cur -and $presets -notcontains $script:Cur) { $presets += $script:Cur }
    $keep = @(foreach ($p in $presets) { [pscustomobject]@{ name = [string](Get-ModProp $p 'name'); mStretch = (Get-ModProp $p 'mStretch'); mColors = (Get-ModProp $p 'mColors'); mGfx = (Get-ModProp $p 'mGfx'); gfxParts = (Get-ModProp $p 'gfxParts'); colParts = (Get-ModProp $p 'colParts') } })
    Set-ModProp $s 'navLegacy' ([pscustomobject]@{
            homeHidden = $hidden; homeModules = @(Get-ModProp $s 'homeModules'); modulesFav = @(Get-ModProp $s 'modulesFav'); menuOrder = @(Get-ModProp $s 'menuOrder')
            activateModules = (Get-ModProp $s 'activateModules'); presets = $keep })
    if (-not $hidden.Count) { Save-Store; return $true }
    $drop = New-Object Collections.Generic.List[string]
    foreach ($id in $hidden) {
        $g = if (Test-Path Function:\Get-SplitGroup) { Get-SplitGroup $id } else { $null }
        if ($g -and $g.Family -eq 'boost') { foreach ($x in $g.Parts) { $drop.Add([string]$x) }; continue }
        if (-not $g -and $id -ne 'stretch') { $drop.Add([string]$id) }
    }
    foreach ($p in $presets) {
        if ($hidden -contains 'stretch' -and (Get-ModProp $p 'mStretch')) { Set-ModProp $p 'mStretch' $false }
        if ($hidden -contains 'colours' -and (Get-ModProp $p 'mColors')) { Set-ModProp $p 'mColors' $false }
        $gfxOff = @('gfx', 'gfxperf' | Where-Object { $hidden -contains $_ })
        if ($gfxOff.Count -and (Get-ModProp $p 'mGfx') -and (Test-Path Function:\Get-PresetSplitParts)) {
            $off = @($gfxOff | ForEach-Object { (Get-SplitGroup $_).Parts })
            Set-PresetSplitParts $p 'gfx' @(Get-PresetSplitParts $p 'gfx' | Where-Object { $off -notcontains $_ })
        }
        if ($p.PSObject.Properties['mScreen'] -and -not (Get-ModProp $p 'mStretch') -and -not (Get-ModProp $p 'mColors')) { $p.mScreen = $false }
    }
    if ($drop.Count) {
        if ($null -ne (Get-ModProp $s 'activateModules')) { $s.activateModules = @(@($s.activateModules) | Where-Object { $drop -notcontains $_ }) }
        foreach ($e in @(@(Get-ModProp $s 'presetModules') | Where-Object { $_ -and $_.PSObject.Properties['ids'] })) { $e.ids = @(@($e.ids) | Where-Object { $drop -notcontains $_ }) }
        foreach ($gp in @(@(Get-ModProp $s 'gameProfiles') | Where-Object { $_ -and $_.PSObject.Properties['modules'] -and $null -ne $_.modules -and $_.modules -isnot [string] })) { $gp.modules = @(@($gp.modules) | Where-Object { $drop -notcontains $_ }) }
    }
    Set-ModProp $s 'homeHidden' @()
    Set-ModProp $s 'homeModules' @(@(Get-ModProp $s 'homeModules') | Where-Object { $_ -is [string] -and $hidden -notcontains $_ })
    Save-Store
    return $true
}

# 'New' badges not seen yet (modules that can be opened: not 'Soon', page written).
function Get-ModuleNewIds { $seen = @(Get-ModuleSettingList 'modulesSeen'); @(Get-StoreModules | Where-Object { $_.New -and -not $_.Soon -and (Test-ModulePageReady $_) -and $seen -notcontains $_.Id } | ForEach-Object { $_.Id }) }
function Set-ModulesSeen { $l = @(Get-ModuleSettingList 'modulesSeen') + @(Get-ModuleNewIds); Set-ModuleSettingList 'modulesSeen' $l; Save-Store }

# Modules a first run turns on (and hearts) for these games: the default ones that work with them.
function Get-ModulePicksForGames([string[]]$GameIds) { @(Get-StoreModules | Where-Object { $_.On -and $_.Kind -eq 'Module' -and $_.Group -ne 'PC boost' -and -not ((Test-Path Function:\Get-SplitGroup) -and (Get-SplitGroup $_.Id)) -and -not $_.Soon -and (Test-ModuleRelevant $_.Id $GameIds) } | ForEach-Object { $_.Id }) }
# Tools a fresh menu lists (docs\REORG-PLAN.md 2.1): PC check, Controller test. A heart on a tool whose page is not written
# yet is kept hidden and shows once the page exists (Get-ModuleFavorites). 'Launch with my settings' stays in the Library only:
# Activate already starts the game (docs\REVIEW-usability-final.md P2-5); a menu that already has it keeps it.
$script:DefaultToolIds = @('pccheck', 'controller')
function Set-ModulesForGames([string[]]$GameIds) {
    $picks = @(Get-ModulePicksForGames $GameIds)
    $onL = @(Get-ModuleSettingList 'modulesOn' | Where-Object { $picks -notcontains $_ }) + $picks
    Set-ModuleSettingList 'modulesOn' $onL
    Set-ModuleSettingList 'modulesOff' @(Get-ModuleSettingList 'modulesOff' | Where-Object { $picks -notcontains $_ })
    $fav = @(Get-ModuleSettingList 'modulesFav'); foreach ($p in @($script:DefaultToolIds | Where-Object { Test-ModuleRelevant $_ $GameIds }) + $picks) { if ($fav -notcontains $p) { $fav += $p } }
    Set-ModuleSettingList 'modulesFav' $fav
    foreach ($p in $picks) { $k = $script:ModuleLegacyKeys[$p]; if ($k) { $script:Store.settings | Add-Member -NotePropertyName $k -NotePropertyValue $true -Force } }
    Save-Store
}

# Startup: cleans the lists; once, the Extra features switches become module choices and the old sidebar becomes the hearts.
function Initialize-Modules {
    $s = $script:Store.settings
    $ver = 0; if ($s.PSObject.Properties['modulesVersion']) { $ver = Limit-Int $s.modulesVersion 0 99 0 }
    # 0.9.2 ids that no longer exist become their module, before anything reads (and drops) unknown ids
    if (Test-Path Function:\Convert-SplitModuleLists) { try { Convert-SplitModuleLists } catch { Write-Log WARN "Module groups, lists: $($_.Exception.Message)" } }
    # v4 needs the raw lists: the retired ids vanish from Get-ModuleSettingList (unknown ids are dropped when read)
    $optWasActive = $false; $optInUse = $false
    if ($ver -lt 4) { $optInUse = Test-RetiredOptimizationInUse $ver; $optWasActive = $optInUse -and (Test-RetiredOptimizationBoost) }
    foreach ($n in 'modulesOn', 'modulesOff', 'modulesFav', 'modulesSeen') { Set-ModuleSettingList $n @(Get-ModuleSettingList $n | Where-Object { -not (Get-Module $_).Core }) }
    if ($ver -lt 1) {
        $b = { param($k, $d) if ($s.PSObject.Properties[$k] -and $s.$k -is [bool]) { [bool]$s.$k } else { $d } }
        $ov = & $b 'extraOverlays' $true; $cr = & $b 'extraCrosshair' $true; $pf = & $b 'extraPerf' $false
        $state = [ordered]@{ overlays = $ov; crosshair = $cr; optimization = $pf; stats = $pf }   # the Stats tile came with Performance tools
        $onL = @(Get-ModuleSettingList 'modulesOn'); $offL = @(Get-ModuleSettingList 'modulesOff')
        foreach ($k in $state.Keys) { if ($onL -notcontains $k -and $offL -notcontains $k) { if ($state[$k]) { $onL += $k } else { $offL += $k } } }
        Set-ModuleSettingList 'modulesOn' $onL; Set-ModuleSettingList 'modulesOff' $offL
        # the sidebar the player had stays as it was: those pages become hearts, in the old order
        $fav = @(Get-ModuleSettingList 'modulesFav')
        foreach ($id in 'screen', 'game', 'crosshair', 'overlays', 'controller', 'optimization') { if ((Test-ModuleEnabled $id) -and $fav -notcontains $id) { $fav += $id } }
        Set-ModuleSettingList 'modulesFav' $fav
    }
    if ($ver -lt 2) {
        # the Add switch is gone and a heart no longer needs the module to be on: hearts on modules that were off (not in
        # the sidebar then) are dropped, so the sidebar stays exactly as it was. 'In use' (modulesOn / modulesOff) is kept.
        Set-ModuleSettingList 'modulesFav' @(Get-ModuleSettingList 'modulesFav' | Where-Object { Test-ModuleEnabled $_ })
    }
    if ($ver -lt 3) {
        # master switch: Active is read from what runs, so whatever was on stays on; the record starts from it
        [void](Save-ModuleActiveRecord -NoSave)
    }
    if ($ver -lt 4) {
        # V1 reorganisation (docs\REORG-PLAN.md, WP0). Lossless: every switch of the retired modules stays where it was.
        #  - hearts on 'screen' / 'optimization' dropped (their pages become the Presets editor / PC boost / Stats / PC check)
        #  - 'game' heart dropped: the game page is pinned under Home
        #  - 'controller' keeps its heart (now a tool, 'Controller test')
        #  - an Active Optimization becomes PC boost on the working preset (mBoost = true)
        foreach ($n in 'modulesFav', 'menuOrder') { if ($s.PSObject.Properties[$n]) { Set-ModuleSettingList $n @(Get-ModuleSettingList $n | Where-Object { $_ -ne 'game' }) } }
        $mm = Get-ModProp $s 'modulesMemo'
        if ($mm -is [pscustomobject] -and $mm.PSObject.Properties['optimization']) { $mm.PSObject.Properties.Remove('optimization') }
        if ($optWasActive) { [void](Set-WorkingPresetBoost) }
        # Stats used to run with the Optimization module in use (shared monitor code): it stays in use for those players
        if ($optInUse) {
            Set-ModuleSettingList 'modulesOn' (@(Get-ModuleSettingList 'modulesOn' | Where-Object { $_ -ne 'stats' }) + 'stats')
            Set-ModuleSettingList 'modulesOff' @(Get-ModuleSettingList 'modulesOff' | Where-Object { $_ -ne 'stats' })
        }
    }
    if ($ver -lt 5) {
        # 0.9.2: PC boost split into one module per tweak (src\core\BoostModules.ps1). Lossless and idempotent.
        try { if (Test-Path Function:\Invoke-BoostModulesMigration) { [void](Invoke-BoostModulesMigration) } } catch { Write-Log WARN "PC boost split: $($_.Exception.Message)" }
    }
    if ($ver -lt 7) {
        # 0.9.2.1: the 0.9.2 one-setting modules are grouped again (src\core\SplitModules.ps1). Lossless, idempotent.
        try { if (Test-Path Function:\Invoke-GroupModulesMigration) { [void](Invoke-GroupModulesMigration $ver) } } catch { Write-Log WARN "Module groups: $($_.Exception.Message)" }
    }
    if ($ver -lt 8) { try { [void](Invoke-NavMigration) } catch { Write-Log WARN "Navigation migration: $($_.Exception.Message)" } }
    if ($ver -lt $script:ModulesVersion) { $s | Add-Member -NotePropertyName modulesVersion -NotePropertyValue $script:ModulesVersion -Force }
}

# Registry v4 migration helpers (raw settings lists, read before the retired ids are filtered out).
# Was the retired Optimization module in use?
function Test-RetiredOptimizationInUse([int]$Ver) {
    $s = $script:Store.settings
    $raw = { param($n) @(@(Get-ModProp $s $n) | Where-Object { $_ -is [string] }) }
    return [bool](((& $raw 'modulesOn') -contains 'optimization') -or ((& $raw 'modulesActive') -contains 'optimization') -or
        ($Ver -lt 1 -and (Test-ModTrue (Get-ModProp $s 'extraPerf')) -and (& $raw 'modulesOff') -notcontains 'optimization'))
}
# Was one of its PC boost switches on (Boost tweaks, apps to close, Do not disturb, power plan, priority, fast DNS)?
# Session history and alerts alone do not count: they move to the Stats page.
function Test-RetiredOptimizationBoost {
    $h = Get-ModuleOptState
    foreach ($k in 'optHistory', 'alertsOn') { $h.Remove($k) }
    return [bool](Test-ModuleOptAny $h)
}
# PC boost on for the working preset (store.working and the saved preset of the same name). $true = something changed.
function Set-WorkingPresetBoost {
    $st = $script:Store; $done = $false
    $w = $st.working
    $name = if ($w -and $w.PSObject.Properties['name']) { [string]$w.name } elseif ($st.settings.PSObject.Properties['lastPreset']) { [string]$st.settings.lastPreset } else { '' }
    if ($w -and $w -isnot [string]) { Set-ModProp $w 'mBoost' $true; $done = $true }
    foreach ($p in @($st.presets)) { if ($p -and $name -and [string]$p.name -eq $name) { Set-ModProp $p 'mBoost' $true; $done = $true } }
    return $done
}

# ---------- Master switch ('Active' / 'Off') ----------
# Modules registered with -Master have one big switch (store card + page header). What 'Active' means, per module
# (the page's own detailed switches stay inside it):
#   crosshair     the crosshair is shown (= the page's 'Show crosshair', $script:Cur.mCross)
#   overlays      at least one input overlay (keyboard, WASD, mouse, pad, custom) is switched on. Off switches them all
#                 off and remembers which were on; On puts those back (none remembered: WASD)
#   stats         the stats overlay is on (settings.perfMonitor). Off also stops the real FPS helper
#   decor         at least one decor item is shown. Off hides them all and remembers which; On puts those back (none
#                 remembered: all). No item yet: cannot be turned on ('Add a picture or text first')
#   nowplaying / mic  their own config's 'on'
# (The Optimization module and its master switch were retired by registry v4: the PC boost list is global, each part
# behind its own switch; a preset only says whether Activate includes PC boost, mBoost.)
# Active is read from those states (never a separate flag that could lie), so a page switch turned on by hand makes the
# module Active too. Off = nothing of the module runs: no window, no timer, no sampler. Turning a module on also puts it
# in use (Set-ModuleEnabled). Modules without a master switch show Note ('Always available') instead.
$script:ModuleOverKindsDefault = @('kb', 'wasd', 'mouse', 'pad')
$script:ModuleOptKeysDefault = @('boostCpuMin', 'boostCores', 'boostPointer', 'boostUsb', 'boostGameMode', 'boostCapture', 'boostUpdates', 'boostIndex')
$script:ModuleOptExtraKeys = @('optKill', 'perfDnd', 'perfPower', 'perfPriority', 'optHistory')

function Test-ModuleHasMaster([string]$Id) { $m = Get-Module $Id; [bool]($m -and $m.Master -and -not $m.Core) }
# Label shown instead of a switch ('' = the module has a switch, or is core). -Page: the page header text.
function Get-ModuleNote([string]$Id, [switch]$Page) {
    $m = Get-Module $Id; if (-not $m -or $m.Core -or $m.Master) { return '' }
    if ($Page -and $m.PageNote) { return [string]$m.PageNote }
    return [string]$m.Note
}

function Get-ModProp($O, [string]$Name) { if ($null -ne $O -and $O.PSObject.Properties[$Name]) { return $O.$Name }; return $null }
function Set-ModProp($O, [string]$Name, $Value) { if ($O.PSObject.Properties[$Name]) { $O.$Name = $Value } else { $O | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force } }
function Test-ModTrue($V) { if ($V -is [bool]) { return $V }; if ($V -is [string]) { return ($V.Trim() -in 'true', '1') }; if ($V -is [int] -or $V -is [long]) { return ($V -eq 1) }; return $false }

# Every input overlay item (built-in ones of the current preset + custom ones): Kind, Item (has .on).
function Get-ModuleOverItems {
    $l = New-Object Collections.Generic.List[object]
    $kinds = if (Get-Variable OverKinds -Scope Script -ErrorAction SilentlyContinue) { @($script:OverKinds) } else { $script:ModuleOverKindsDefault }
    if ($script:Cur -and (Get-ModProp $script:Cur 'over')) {
        foreach ($k in $kinds) { $it = Get-ModProp $script:Cur.over $k; if ($it -and $it.PSObject.Properties['on']) { $l.Add([pscustomobject]@{ Kind = $k; Item = $it }) } }
    }
    # custom overlays: through the page's list when it is loaded (it cleans the stored list once per session)
    $cl = if (Test-Path Function:\Get-OverCustomList) { @(Get-OverCustomList) } else { @(Get-ModProp $script:Store.settings 'customOverlays') }
    foreach ($c in $cl) { if ($c -and (Get-ModProp $c 'id') -and $c.PSObject.Properties['on']) { $l.Add([pscustomobject]@{ Kind = [string]$c.id; Item = $c }) } }
    return $l.ToArray()
}
function Get-ModuleDecorItems { @(@(Get-ModProp $script:Store.settings 'decorItems') | Where-Object { $_ -and (Get-ModProp $_ 'id') -and $_.PSObject.Properties['on'] }) }
function Get-ModuleOptKeys {
    $b = if (Get-Variable BoostTweaks -Scope Script -ErrorAction SilentlyContinue) { @($script:BoostTweaks.Values | ForEach-Object { [string]$_.Setting }) } else { $script:ModuleOptKeysDefault }
    return @(@($b) + $script:ModuleOptExtraKeys)
}
# The Optimization switches now: switch name -> value (bools, optDns 'auto'..., alertsOn).
function Get-ModuleOptState {
    $s = $script:Store.settings; $h = [ordered]@{}
    foreach ($k in Get-ModuleOptKeys) { $h[$k] = Test-ModTrue (Get-ModProp $s $k) }
    $d = [string](Get-ModProp $s 'optDns'); $h['optDns'] = if ($d) { $d.ToLower() } else { 'auto' }
    $h['alertsOn'] = Test-ModTrue (Get-ModProp (Get-ModProp $s 'optAlerts') 'on')
    return $h
}
function Test-ModuleOptAny($H) { foreach ($k in @($H.Keys)) { if ($k -eq 'optDns') { if ($H[$k] -and $H[$k] -ne 'auto') { return $true } } elseif ($H[$k] -eq $true) { return $true } }; return $false }

# The module's own state says it runs (in use or not). $null = cannot tell here (no preset loaded): the record decides.
function Test-ModuleRunsRaw([string]$Id) {
    $s = $script:Store.settings
    switch ($Id) {
        'crosshair' { if (-not $script:Cur) { return $null }; return (Test-ModTrue (Get-ModProp $script:Cur 'mCross')) }
        'overlays' { if (-not $script:Cur) { return $null }; foreach ($x in @(Get-ModuleOverItems)) { if (Test-ModTrue $x.Item.on) { return $true } }; return $false }
        'stats' { return (Test-ModTrue (Get-ModProp $s 'perfMonitor')) }
        'decor' { foreach ($x in @(Get-ModuleDecorItems)) { if (Test-ModTrue $x.on) { return $true } }; return $false }
        'mic' { if (-not (Test-Path Function:\Get-MicConfig)) { return $false }; return (Test-ModTrue (Get-MicConfig).on) }
        'nowplaying' { if (-not (Test-Path Function:\Get-NowPlayingConfig)) { return $false }; return (Test-ModTrue (Get-NowPlayingConfig).on) }
        'recap' { if (-not (Test-Path Function:\Get-RecapConfig)) { return $false }; return (Test-ModTrue (Get-RecapConfig).on) }
        'appvolume' { if (-not (Test-Path Function:\Get-AppVolumeConfig)) { return $false }; return (Test-ModTrue (Get-AppVolumeConfig).on) }
        { $_ -eq 'clips' -or $_ -eq 'screenrec' -or $_ -eq 'screenshot' } { if (-not (Test-Path Function:\Get-CaptureConfig)) { return $false }; return (Test-ModTrue (Get-CaptureConfig $Id).on) }
    }
    $ip = $ExecutionContext.SessionState.InvokeProvider.Item   # (Exists = Test-Path function:, without the cmdlet: this runs for every card and row)
    if ($ip.Exists('function:Get-BoostModuleDef') -and (Get-BoostModuleDef $Id)) { return (Test-BoostModuleOn $Id) }   # the PC boost modules (armed = its own setting)
    if ($ip.Exists('function:Get-SplitGroup') -and (Get-SplitGroup $Id)) { return (Test-SplitGroupOn $Id) }   # graphics, colours, PC boost groups: at least one line on
    return $false
}
# Master switch on: the module is in use and its own state says it runs. (Before registry v4 Stats also ran with the
# Optimization module in use; the v4 migration put Stats in use for those players.)
function Get-ModuleActive([string]$Id) {
    if (-not (Test-ModuleHasMaster $Id) -or -not (Test-ModuleRelevant $Id)) { return $false }
    $use = Test-ModuleEnabled $Id
    if (-not $use) { return $false }
    $r = Test-ModuleRunsRaw $Id
    if ($null -eq $r) { return ((Get-ModuleSettingList 'modulesActive') -contains $Id) }
    return [bool]$r
}
function Get-ModuleActiveIds { @(Get-StoreModules | Where-Object { $_.Master -and (Get-ModuleActive $_.Id) } | ForEach-Object { $_.Id }) }
# settings.modulesActive follows what runs (written only when it changes). $true = it changed.
function Save-ModuleActiveRecord([switch]$NoSave) {
    $old = @(Get-ModuleSettingList 'modulesActive'); $new = @()
    foreach ($m in @(Get-StoreModules | Where-Object { $_.Master })) {
        $use = Test-ModuleEnabled $m.Id
        $r = Test-ModuleRunsRaw $m.Id
        $on = if ($null -eq $r) { $old -contains $m.Id } else { $use -and [bool]$r -and (Test-ModuleRelevant $m.Id) }
        if ($on) { $new += $m.Id }
    }
    if (($old -join ',') -eq ($new -join ',')) { return $false }
    Set-ModuleSettingList 'modulesActive' $new
    if (-not $NoSave) { Save-Store }
    return $true
}

# settings.modulesMemo: { overlays = [kinds], decor = [ids] }
function Get-ModuleMemo {
    $s = $script:Store.settings
    $m = Get-ModProp $s 'modulesMemo'
    if ($null -eq $m -or $m -isnot [pscustomobject]) { $m = [pscustomobject]@{}; Set-ModProp $s 'modulesMemo' $m }
    return $m
}
function Get-ModuleMemoList([string]$Id) { @(@(Get-ModProp (Get-ModuleMemo) $Id) | Where-Object { $_ -is [string] -and $_ -match '\A[A-Za-z0-9_-]{1,24}\z' }) }

# Back to normal switches every on-screen module off, switched on by Activate or by hand. What was on is kept in
# modulesMemo.restore and comes back with the next Activate. Returns the ids switched off.
$script:ScreenModuleIds = @('crosshair', 'overlays', 'stats', 'decor', 'nowplaying', 'mic')
function Get-ScreenModulesOn { @($script:ScreenModuleIds | Where-Object { (Test-ModuleHasMaster $_) -and (Get-ModuleActive $_) }) }
function Stop-ScreenModules {
    $off = @()
    foreach ($id in @(Get-ScreenModulesOn)) {
        if (Test-AlwaysOn $id) { continue }   # 'On all the time' stays
        try { $r = Set-ModuleActive $id $false; if (-not $r.Active) { $off += $id } } catch { Write-Log WARN "Back to normal, $id : $($_.Exception.Message)" }
    }
    if ($off.Count) { Set-ModProp (Get-ModuleMemo) 'restore' @(@(Get-ModuleMemoList 'restore') + $off | Select-Object -Unique); Save-Store }
    return $off
}

# Back to normal for what Activate switched on (modulesMemo 'activated' / 'boostKeys'), without the window: startup state repair
# and -Reset. The window's own Back to normal uses Stop-ActivateModules (src\app\Actions.ps1).
function Clear-ActivateMemo {
    try {
        $ids = @(Get-ModuleMemoList 'activated'); $keys = @(Get-ModuleMemoList 'boostKeys')
        if (-not $script:Cur -and $script:Store.working) { $script:Cur = ConvertTo-Profile $script:Store.working; $script:Store.working = $script:Cur }
        [void](Stop-ScreenModules)
        if ($ids.Count -eq 0 -and $keys.Count -eq 0) { return }
        foreach ($id in $ids) {
            try { if ((Test-ModuleHasMaster $id) -and -not (Test-AlwaysOn $id) -and (Get-ModuleActive $id)) { [void](Set-ModuleActive $id $false) } } catch { Write-Log WARN "Activate memo, $id : $($_.Exception.Message)" }
        }
        if (Get-Command Set-BoostSetting -ErrorAction SilentlyContinue) { foreach ($k in $keys) { Set-BoostSetting $k $false } }
        Set-ModProp (Get-ModuleMemo) 'activated' @()
        Set-ModProp (Get-ModuleMemo) 'boostKeys' @()
        Save-Store
    } catch { Write-Log WARN "Activate memo: $($_.Exception.Message)" }
}

# ---------- Home hearts and 'On all the time' ----------
# Hearted = shown in the Home list and sentence, and Activate may turn it on. The six built-in lines are hearted unless
# un-hearted (settings.homeHidden); another module is hearted when it was added to Home or is in the Activate list.
$script:HomeBuiltinIds = @('stretch', 'colours', 'gfx', 'gfxperf', 'crosshair', 'overlays')   # (PC boost: three modules, src\core\SplitModules.ps1)
function Test-HomeHeart([string]$Id, [string]$GameId = '') {
    if (@($script:Store.settings.homeHidden) -contains $Id) { return $false }   # (parts are not module ids: read raw)
    $ip = $ExecutionContext.SessionState.InvokeProvider.Item   # (Exists = Test-Path function:, without the cmdlet: called for every card and row)
    # a PC boost line follows its module's heart: off Home, Activate leaves all of it alone
    if ($ip.Exists('function:Get-SplitPartGroup')) { $pg = Get-SplitPartGroup $Id; if ($pg -and @($script:Store.settings.homeHidden) -contains $pg) { return $false } }
    if ($script:HomeBuiltinIds -contains $Id) { return $true }
    # a PC boost module is on Home as soon as Activate does one of its lines
    if ($ip.Exists('function:Get-SplitGroup') -and $ip.Exists('function:Get-ActivateModuleIds')) {
        $g = Get-SplitGroup $Id
        if ($g -and $g.Family -eq 'boost') { $gm = if ($GameId) { $GameId } elseif ($ip.Exists('function:Get-ActiveGameId')) { Get-ActiveGameId } else { '' }; if (@(Get-ActivateModuleIds $gm | Where-Object { $g.Parts -contains $_ }).Count) { return $true } }
    }
    if (@($script:Store.settings.homeModules) -contains $Id) { return $true }
    if (-not $ip.Exists('function:Get-ActivateModuleIds')) { return $false }
    if (-not $GameId -and $ip.Exists('function:Get-ActiveGameId')) { $GameId = Get-ActiveGameId }
    return (@(Get-ActivateModuleIds $GameId) -contains $Id)
}
# A copy of the preset without its un-hearted parts (the preset itself is not changed).
function Get-HeartedProfile($P) {
    if (-not $P) { return $P }
    $c = $null
    if ($P.PSObject.Properties['mStretch'] -and $P.mStretch -and -not (Test-HomeHeart 'stretch')) { $c = $P.PSObject.Copy(); $c.mStretch = $false }
    # Fortnite graphics / performance and Colours: a module taken off Home leaves its lines alone (src\core\SplitModules.ps1)
    if (Test-Path Function:\Get-SplitHeartedProfile) { $r = Get-SplitHeartedProfile $(if ($c) { $c } else { $P }); if ($r) { $c = $r } }
    # quick menu 'Stretched screen (this session)': over the preset's own switch, until Back to normal (never saved)
    $o = if ($script:QM) { $script:QM.Stretch } else { $null }
    if ($o -and [string]$o.Name -ceq [string]$P.name -and $P.PSObject.Properties['mStretch'] -and [bool]$o.On -ne [bool]$(if ($c) { $c.mStretch } else { $P.mStretch })) {
        if (-not $c) { $c = $P.PSObject.Copy() }
        $c.mStretch = [bool]$o.On
        if ($c.PSObject.Properties['mScreen'] -and $c.mStretch) { $c.mScreen = $true }
    }
    if (-not $c) { return $P }
    if ($c.PSObject.Properties['mScreen'] -and -not $c.mStretch -and -not $c.mColors) { $c.mScreen = $false }
    return $c
}
# Only on-screen modules can be 'On all the time' (never the screen, colours, Fortnite graphics or PC boost).
function Get-AlwaysOnIds { if (-not $script:Store) { return }; @(Get-ModuleSettingList 'alwaysOn' | Where-Object { $script:ScreenModuleIds -contains $_ }) }
function Test-AlwaysOn([string]$Id) { @(Get-AlwaysOnIds) -contains $Id }
# The marked modules that are not running are switched on (startup, preset loaded, Back to normal).
function Sync-AlwaysOn {
    foreach ($id in @(Get-AlwaysOnIds)) {
        try { if ((Test-ModuleHasMaster $id) -and (Test-ModuleAvailable $id) -and -not (Get-ModuleActive $id)) { [void](Set-ModuleActive $id $true) } } catch { Write-Log WARN "On all the time, $id : $($_.Exception.Message)" }
    }
}

function New-ModuleActiveResult([bool]$Ok, [bool]$Active, [string]$Message = '') { [pscustomobject]@{ Ok = $Ok; Active = $Active; Message = $Message } }

# Master switch. Changes the module's own switches, then the live part follows (windows shown / hidden, PC tweaks put
# back), through the functions the pages already use (each called only if loaded). Returns Ok, Active, Message.
function Set-ModuleActive([string]$Id, [bool]$On) {
    $m = Get-Module $Id
    if (-not (Test-ModuleHasMaster $Id)) { return (New-ModuleActiveResult $false $false (Tx 'No switch for this module')) }
    if (-not (Test-ModuleAvailable $Id)) { return (New-ModuleActiveResult $false $false (Get-ModuleBlockText $Id)) }
    # Game safety: nothing blocked can be switched on while the game runs (Activate keeps the switch for later: SafetyKeepState)
    if ($On -and -not $script:SafetyKeepState -and (Test-Path Function:\Get-SafetyModuleReason)) { $why = Get-SafetyModuleReason $Id; if ($why) { return (New-ModuleActiveResult $false (Get-ModuleActive $Id) $why) } }
    $s = $script:Store.settings; $msg = ''
    if ((Test-Path Function:\Get-BoostModuleDef) -and (Get-BoostModuleDef $Id)) {   # PC boost modules: arm / disarm the tweak (src\core\BoostModules.ps1)
        if ($On -and -not (Test-ModuleEnabled $Id)) { [void](Set-ModuleEnabled $Id $true) }
        $r = Set-BoostModuleOn $Id $On
        [void](Save-ModuleActiveRecord)
        return $r
    }
    if ((Test-Path Function:\Get-SplitGroup) -and (Get-SplitGroup $Id)) {   # graphics, colours, PC boost groups (src\core\SplitModules.ps1)
        if ($On -and -not (Test-ModuleEnabled $Id)) { [void](Set-ModuleEnabled $Id $true) }
        $r = Set-SplitGroupOn $Id $On
        [void](Save-ModuleActiveRecord)
        return $r
    }
    # refuse BEFORE enabling: a refused Decor must not leave the module switched on
    if ($On -and $Id -eq 'decor' -and -not @(Get-ModuleDecorItems).Count) { return (New-ModuleActiveResult $false $false (Tx 'Add a picture or text first')) }
    if ($On -and -not (Test-ModuleEnabled $Id)) { if (-not (Set-ModuleEnabled $Id $true)) { return (New-ModuleActiveResult $false $false (Tx 'Cannot turn on')) } }
    try {
        switch ($Id) {
            'crosshair' {
                if (-not $script:Cur) { return (New-ModuleActiveResult $false (Get-ModuleActive $Id) (Tx 'No preset loaded')) }
                Set-ModProp $script:Cur 'mCross' $On
                if (Get-Command Save-Working -ErrorAction SilentlyContinue) { Save-Working } else { Save-Store }
                if (Get-Command Update-CrossAuto -ErrorAction SilentlyContinue) { Update-CrossAuto -Force }
                if (Get-Command Sync-ModuleSwitches -ErrorAction SilentlyContinue) { Sync-ModuleSwitches }
            }
            'overlays' {
                if (-not $script:Cur) { return (New-ModuleActiveResult $false (Get-ModuleActive $Id) (Tx 'No preset loaded')) }
                $items = @(Get-ModuleOverItems)
                if ($On) {
                    $want = @(Get-ModuleMemoList 'overlays' | Where-Object { $k = $_; @($items | Where-Object { $_.Kind -eq $k }).Count })
                    if (-not $want.Count) { $want = @('wasd') }
                    foreach ($x in $items) { if ($want -contains $x.Kind) { $x.Item.on = $true } }
                    Set-ModProp (Get-ModuleMemo) 'overlays' @()
                } else {
                    $was = @($items | Where-Object { Test-ModTrue $_.Item.on } | ForEach-Object { $_.Kind })
                    if ($was.Count) { Set-ModProp (Get-ModuleMemo) 'overlays' $was }
                    foreach ($x in $items) { $x.Item.on = $false }
                }
                if (Get-Command Save-Working -ErrorAction SilentlyContinue) { Save-Working }
                Save-Store
                if (Get-Command Sync-OverlaysUi -ErrorAction SilentlyContinue) { Sync-OverlaysUi }   # tiles + windows (Update-OverlayWindows)
            }
            'stats' {
                if (-not $On -and (Get-Command Get-PerfOptions -ErrorAction SilentlyContinue) -and (Get-PerfOptions).ShowFps) {
                    if (Get-Command Set-PerfFpsSwitch -ErrorAction SilentlyContinue) { Set-PerfFpsSwitch $false } else { Set-ModProp $s 'perfShowFps' $false }
                    if (Get-Command Stop-PerfFps -ErrorAction SilentlyContinue) { Stop-PerfFps }
                }
                if (Get-Command Set-PerfMonitorOn -ErrorAction SilentlyContinue) { Set-PerfMonitorOn $On } else { Set-ModProp $s 'perfMonitor' $On; Save-Store }
                if (Get-Command Update-StatsUi -ErrorAction SilentlyContinue) { try { Update-StatsUi } catch { } }   # Stats page + overlay (src\app\PerfPage.ps1)
            }
            'decor' {
                $items = @(Get-ModuleDecorItems)
                if ($On) {
                    if (-not $items.Count) { return (New-ModuleActiveResult $false $false (Tx 'Add a picture or text first')) }
                    $want = @(Get-ModuleMemoList 'decor' | Where-Object { $k = $_; @($items | Where-Object { [string]$_.id -eq $k }).Count })
                    foreach ($x in $items) { if (-not $want.Count -or $want -contains [string]$x.id) { $x.on = $true } }
                    Set-ModProp (Get-ModuleMemo) 'decor' @()
                } else {
                    $was = @($items | Where-Object { Test-ModTrue $_.on } | ForEach-Object { [string]$_.id })
                    if ($was.Count) { Set-ModProp (Get-ModuleMemo) 'decor' $was }
                    foreach ($x in $items) { $x.on = $false }
                }
                Save-Store
                if (Get-Command Update-DecorWindows -ErrorAction SilentlyContinue) { Update-DecorWindows }
                if (Get-Command Sync-DecorUi -ErrorAction SilentlyContinue) { Sync-DecorUi }
            }
            'mic' {
                if (Test-Path Function:\Set-MicOn) { Set-MicOn $On }
                if (-not $On -and (Test-Path Function:\Stop-MicOverlay)) { Stop-MicOverlay }
                if (Test-Path Function:\Sync-MicPage) { try { Sync-MicPage } catch { } }
            }
            'nowplaying' {
                if (Get-Command Set-NowPlayingOn -ErrorAction SilentlyContinue) { Set-NowPlayingOn $On }
                if (Get-Command Sync-NowPlayingPage -ErrorAction SilentlyContinue) { try { Sync-NowPlayingPage } catch { } }
            }
            'appvolume' { if (Test-Path Function:\Set-AppVolumeOn) { Set-AppVolumeOn $On } }   # src\core\AppVolume.ps1
            'recap' { if (Test-Path Function:\Set-RecapOn) { Set-RecapOn $On }; if (Get-Command Sync-RecapPage -ErrorAction SilentlyContinue) { try { Sync-RecapPage } catch { } } }
            { $_ -in 'clips', 'screenrec', 'screenshot' } {   # src\core\Captures.ps1
                if (Test-Path Function:\Set-CaptureOn) { Set-CaptureOn $Id $On }
            }
        }
    } catch {
        if (Get-Command Write-Log -ErrorAction SilentlyContinue) { Write-Log WARN "Module $Id master switch: $($_.Exception.Message)" }
        return (New-ModuleActiveResult $false (Get-ModuleActive $Id) (Tx 'Could not change it (see the log)'))
    }
    if (-not $On -and (Get-Command Close-ModuleLeftovers -ErrorAction SilentlyContinue)) { Close-ModuleLeftovers $Id }   # its windows go now (src\app\Actions.ps1)
    if (Get-Command Sync-ModuleWindows -ErrorAction SilentlyContinue) { Sync-ModuleWindows @($Id) }   # the one reconcile: screen = state
    [void](Save-ModuleActiveRecord)
    $act = Get-ModuleActive $Id
    if (-not $msg) { $msg = if ($act) { Tx '{0} on' (Tx $m.Title) } else { Tx '{0} off' (Tx $m.Title) } }
    return (New-ModuleActiveResult ($act -eq $On) $act $msg)
}
# 'Activate all' / 'Off for all': every module the picked games can use goes through Set-ModuleActive, then ONE reconcile.
# Returns the ids that could not change.
function Set-AllModulesActive([bool]$On) {
    $bad = New-Object Collections.Generic.List[string]
    foreach ($m in @(Get-StoreModules | Where-Object { $_.Master -and (Test-ModuleAvailable $_.Id) })) {
        $r = Set-ModuleActive $m.Id $On
        if (-not $r.Ok -and (Get-ModuleActive $m.Id) -ne $On) { $bad.Add($m.Id) }
    }
    if (Test-Path Function:\Sync-ModuleWindows) { Sync-ModuleWindows }
    return $bad.ToArray()
}
function Switch-ModuleActive([string]$Id) { Set-ModuleActive $Id (-not (Get-ModuleActive $Id)) }

# ---------- Menu customisation ----------
# ONE place decides what the sidebar (and the 'Your modules' card on Home) shows: the hearted modules and tools, in the
# order chosen on the 'Customise menu' screen (Modules store header, Settings > Menu). settings.modulesFav = what is shown;
# settings.menuOrder = the order of EVERY module and tool, hidden ones included (they come back where they were).
# Empty menuOrder = heart order, as before. The sidebar groups the tools first, then the modules (Get-ModuleNavKeys).
function Get-MenuOrderedIds([string[]]$Ids) {
    $ids = @($Ids | Where-Object { $_ })
    $ord = @(Get-ModuleSettingList 'menuOrder')
    $known = @($ord | Where-Object { $ids -contains $_ })
    $rest = @($ids | Where-Object { $ord -notcontains $_ })
    return @(@($known) + @($rest))
}

# Rows of the Customise menu screen for one kind ('Module' | 'Tool'), in menu order. Shown = in the sidebar now;
# Why = '' or the reason it cannot be shown ('Coming soon', 'Needs Fortnite'). 'Soon' modules are left out.
function Get-MenuEntries([string]$Kind) {
    $all = @(Get-StoreModules | Where-Object { $_.Kind -eq $Kind -and -not $_.Soon } | ForEach-Object { $_.Id })
    $fav = @(Get-ModuleSettingList 'modulesFav'); $ord = @(Get-ModuleSettingList 'menuOrder')
    $first = @($ord | Where-Object { $all -contains $_ })
    $favRest = @($fav | Where-Object { $all -contains $_ -and $first -notcontains $_ })
    $hidRest = @($all | Where-Object { $first -notcontains $_ -and $fav -notcontains $_ })
    $out = New-Object Collections.Generic.List[object]
    foreach ($id in @(@($first) + @($favRest) + @($hidRest))) {
        $m = Get-Module $id; if (-not $m) { continue }
        $why = [string](Get-ModuleBlockReason $id)
        $out.Add([pscustomobject]@{ Id = $id; Title = [string]$m.Title; Icon = [string]$m.Icon; Desc = [string]$m.Desc; Shown = [bool](-not $why -and ($fav -contains $id)); Why = $why })
    }
    return $out.ToArray()
}

# Saves the chosen menu. $Order = ids in the chosen order (modules and tools; ids not named keep their old place after
# the named ones), $Shown = the ids that show in the sidebar. A heart on a module the picked games cannot use is kept.
function Set-MenuLayout([string[]]$Order, [string[]]$Shown) {
    $ord = New-Object Collections.Generic.List[string]
    foreach ($id in @($Order)) { $m = Get-Module $id; if ($m -and -not $m.Core -and -not $ord.Contains([string]$id)) { $ord.Add([string]$id) } }
    foreach ($id in @(Get-ModuleSettingList 'menuOrder')) { if (-not $ord.Contains($id)) { $ord.Add($id) } }
    $shownIds = @($Shown)
    $fav = New-Object Collections.Generic.List[string]
    foreach ($id in $ord) { if ($shownIds -contains $id -and (Test-ModuleAvailable $id) -and -not $fav.Contains($id)) { $fav.Add($id) } }
    foreach ($id in @(Get-ModuleSettingList 'modulesFav')) {
        if ($fav.Contains($id)) { continue }
        if (-not (Test-ModuleAvailable $id) -or $ord -notcontains $id) { $fav.Add($id) }   # blocked hearts, and ones the screen did not list, stay
    }
    Set-ModuleSettingList 'menuOrder' $ord.ToArray()
    Set-ModuleSettingList 'modulesFav' $fav.ToArray()
    Save-Store
    return $true
}

# Back to the menu a fresh install gets for the picked games (blocked hearts stay).
function Reset-MenuLayout {
    $g = if (Test-Path Function:\Get-SelectedGameIds) { @(Get-SelectedGameIds) } else { @('fortnite') }
    $picks = @(@($script:DefaultToolIds | Where-Object { Test-ModuleRelevant $_ $g }) + @(Get-ModulePicksForGames $g))
    $keep = @(Get-ModuleSettingList 'modulesFav' | Where-Object { -not (Test-ModuleAvailable $_) -and $picks -notcontains $_ })
    Set-ModuleSettingList 'menuOrder' @()
    Set-ModuleSettingList 'modulesFav' @(@($picks) + @($keep))
    Save-Store
    return $true
}

# Home 'Your modules': the menu's modules (Kind 'Module': no tool, no game page), menu order.
function Get-HomeModuleIds { @(Get-ModuleFavorites | Where-Object { $m = Get-Module $_; $m -and $m.Kind -eq 'Module' }) }
# Home 'Tools': the tools in the menu, menu order.
function Get-HomeToolIds { @(Get-ModuleFavorites | Where-Object { $m = Get-Module $_; $m -and $m.Kind -eq 'Tool' }) }

# First-run picks from the three questions (src\app\FirstRun.ps1): menu, order and the preset name to select.
#   $Input  controller | keyboard | both ('' = both)     $Screen  stretched | native | light ('' = stretched)
# Menu (docs\REORG-PLAN.md 2.1), tools first: PC check, Controller test
# for controller / both; then the modules: the default ones for these games (Crosshair, On-screen keys), Stats and Decor
# unless the PC is light. Nothing is switched on here: the menu only lists them, the player turns each on from Home.
function Get-SetupPicks([string[]]$GameIds, [string]$InputKind = '', [string]$ScreenKind = '') {
    $ids = New-Object Collections.Generic.List[string]
    $pad = ($InputKind -eq 'controller' -or $InputKind -eq 'both' -or -not $InputKind)
    foreach ($t in $script:DefaultToolIds) {
        if ($t -eq 'controller' -and -not $pad) { continue }   # keyboard and mouse only: no Controller test in the menu
        if (Test-ModuleRelevant $t $GameIds) { $ids.Add($t) }   # PC check: a hidden heart until its page lands (WP4)
    }
    foreach ($id in @(Get-ModulePicksForGames $GameIds)) { if (-not $ids.Contains($id)) { $ids.Add($id) } }
    if ($ScreenKind -ne 'light') { foreach ($x in 'stats', 'decor') { if (-not $ids.Contains($x) -and (Test-ModuleRelevant $x $GameIds)) { $ids.Add($x) } } }
    $preset = switch ($ScreenKind) { 'native' { 'Balanced' } 'light' { 'Performance' } default { 'Tryhard' } }   # i18n-ok (shipped preset names = ids)
    [pscustomobject]@{ Modules = $ids.ToArray(); Preset = $preset }
}
