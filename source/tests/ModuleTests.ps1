# Modules: registry (kinds Module / Tool / Game), migrations (Extra features keys; v2 no Add switch; v3 master switch; v4 V1
# reorganisation: more in ReorgMigrationTests.ps1), hearts (sidebar order), in
# use, game relevance, first-run picks, 'New' badges, master switch ('Active' / 'Off') per module. Dot-sourced by Run-Tests.ps1 after GameTests.ps1 (Check, $tmp, Games.ps1 loaded).
. (Join-Path $script:Root 'src\core\Modules.ps1')
. (Join-Path $script:Root 'src\app\Product.ps1')

Write-Host ''
Write-Host 'Modules: registry, migration, hearts, game relevance' -ForegroundColor Cyan
$mtKeep = $script:Store

# ---- registry ----
$ids = @(Get-ModuleCatalog | ForEach-Object { $_.Id })
Check "registry: every module once ($($ids -join ','))" (($ids -join ',') -eq 'home,game,screencol,onscreen,pcboost,capture,crosshair,overlays,stats,decor,nowplaying,mic,clips,screenrec,screenshot,appvolume,recap,launch,pccheck,netdiag,controller,sticks,sensitivity,keypresets,accounts,sharing,backup,extratools,quickmenu,modules,settings')
Check 'registry: Home, Modules, Settings are core, not in the store' (((@(Get-ModuleCatalog | Where-Object { $_.Core } | ForEach-Object { $_.Id })) -join ',') -eq 'home,screencol,onscreen,pcboost,capture,quickmenu,modules,settings' -and @(Get-StoreModules | Where-Object { $_.Core }).Count -eq 0)
$ov = Get-Module 'overlays'
Check 'registry: the input overlays are one module, "On-screen keys", on the Overlays page' ($ov.Title -eq 'On-screen keys' -and $ov.Page -eq 'Overlays' -and $ov.Nav -eq 'Overlays' -and $ov.Icon -eq 'overlays')
$st = Get-Module 'stats'
Check 'registry: Stats opens its own Stats page, off by default, New' ($st.Page -eq 'Stats' -and $script:AllPages['Stats'] -eq 'Build-StatsPage' -and $st.Nav -eq 'Stats' -and -not $st.On -and $st.New -and (Get-ModuleByNav 'Stats').Id -eq 'stats')
$dc = Get-Module 'decor'
Check 'registry: Decor registered' ($dc -and $dc.Desc -eq 'Pictures, GIFs and text on your screen.')
Check 'registry: every module has a short description (store modules), an icon and a title' (@(Get-StoreModules | Where-Object { -not $_.Desc -or $_.Desc.Length -gt 64 -or -not $_.Icon -or -not $_.Title }).Count -eq 0)
$icons = @('home', 'game', 'crosshair', 'overlays', 'stats', 'controller', 'modules', 'settings', 'decor', 'nowplaying', 'extratools', 'mic', 'netdiag', 'quickmenu', 'clips', 'screenrec', 'screenshot', 'appvolume', 'recap', 'screen', 'optimization')
$iconsWp1 = @('pccheck', 'sensitivity', 'keypresets', 'accounts', 'sharing', 'backup')   # new tools: drawn by WP1 (until then the default glyph)
$csIcons = [IO.File]::ReadAllText((Join-Path $script:Root 'src\ui\ModuleViews.cs'))
Check 'icons: every module icon is drawn in ModuleViews.cs (the new tools'' icons are WP1''s)' (@(Get-ModuleCatalog | Where-Object { ($icons + $iconsWp1) -notcontains $_.Icon -or ($iconsWp1 -notcontains $_.Icon -and $csIcons -notmatch ('case "' + $_.Icon + '"')) }).Count -eq 0)
Register-Module ztest -Page Crosshair -Title 'Test' -Desc 'One line.' -Icon crosshair
Check 'registry: a new module = one line, registering it again replaces it' ((Get-Module 'ztest').Title -eq 'Test' -and $(Register-Module ztest -Title 'Again'; (Get-Module 'ztest').Title -eq 'Again' -and @(Get-ModuleCatalog | Where-Object { $_.Id -eq 'ztest' }).Count -eq 1))
[void]$script:ModuleCatalog.Remove((Get-Module 'ztest'))

# ---- Library areas: what the player wants to do ----
$areas = @{}; foreach ($m in @(Get-StoreModules)) { $a = Get-ModuleArea $m.Id; $areas[$a] = @($areas[$a]) + $m.Id }
Check 'areas: five, in the order shown' (($script:ModuleAreas -join '|') -eq 'Screen and image|Over the game|Capture|PC and sound|Tools')
Check 'areas: every Library module sits in one of the five' (@($areas.Keys | Where-Object { $script:ModuleAreas -notcontains $_ }).Count -eq 0)
Check "areas: capture = clips, recording, screenshot ($($areas['Capture'] -join ','))" ((@($areas['Capture'] | Where-Object { $_ }) -join ',') -eq 'clips,screenrec,screenshot')
Check 'areas: the session recap is shown over the game, app volume with the PC' ((Get-ModuleArea 'recap') -eq 'Over the game' -and (Get-ModuleArea 'appvolume') -eq 'PC and sound' -and (Get-ModuleArea 'crosshair') -eq 'Over the game')
$set = New-NameSet @('Fortnite', $null, 'fortnite', 'x')
Check 'process name set: case-insensitive, duplicates once, empty entries harmless' ($set.Contains('FORTNITE') -and $set.Contains('X') -and -not $set.Contains('y') -and (New-NameSet @()).Count -eq 0 -and (New-NameSet $null).Count -le 1)

# ---- settings declared (Merge-Settings drops unknown keys) ----
$d = New-DefaultSettings
Check 'settings: modulesOn, modulesOff, modulesFav, modulesSeen, modulesVersion declared' ($d.PSObject.Properties['modulesOn'] -and $d.PSObject.Properties['modulesOff'] -and $d.PSObject.Properties['modulesFav'] -and $d.PSObject.Properties['modulesSeen'] -and $d.modulesVersion -eq 0)

# ---- fresh install ----
$script:Store = New-DefaultStore
Initialize-GameProfiles
Initialize-Modules
Check "fresh install: defaults (Stats off) and the old sidebar as hearts, minus the retired Screen and the pinned Game ($(@(Get-ModuleFavorites) -join ','))" ((@(Get-ModuleFavorites) -join ',') -eq 'crosshair,overlays,controller' -and -not (Get-Module 'optimization') -and -not (Get-Module 'screen') -and -not (Test-ModuleOn 'stats') -and $script:Store.settings.modulesVersion -eq $script:ModulesVersion)
Check "sidebar keys: the fixed pages (0.9.4) ($(@(Get-ModuleNavKeys) -join ','))" ((@(Get-ModuleNavKeys) -join ',') -eq 'Home,Game,Presets,OnScreen,PcBoost,Modules,Settings')
Check 'Get-NavPages follows the modules' ((@(Get-NavPages) -join ',') -eq (@(Get-ModuleNavKeys) -join ','))

# ---- migration from Extra features (one time, lossless) ----
$script:Store = New-DefaultStore
$s = $script:Store.settings
$s.extraOverlays = $false; $s.extraCrosshair = $true; $s.extraPerf = $true
Initialize-GameProfiles
Initialize-Modules
Check 'migration: Overlays off, Crosshair on, Stats on (came with Performance tools, kept by v4)' (-not (Test-ModuleOn 'overlays') -and (Test-ModuleOn 'crosshair') -and (Test-ModuleOn 'stats'))
Check "migration: the pages the sidebar had become hearts, in the old order ($(@(Get-ModuleFavorites) -join ','))" ((@(Get-ModuleFavorites) -join ',') -eq 'crosshair,controller')
Check 'migration: Test-Feature reads the modules (overlays off, crosshair on; perf / optimization / screen always on since v4)' (-not (Test-Feature 'overlays') -and (Test-Feature 'crosshair') -and (Test-Feature 'perf') -and (Test-Feature 'optimization') -and (Test-Feature 'screen') -and (Test-Feature 'stats'))
Check 'retired modules: Optimization / Screen cannot be put in use or hearted' (-not (Set-ModuleEnabled 'optimization' $true) -and -not (Set-ModuleFavorite 'optimization' $true) -and -not (Set-ModuleFavorite 'screen' $true) -and (Get-ModuleBlockReason 'optimization') -eq 'Unknown')
[void](Set-ModuleEnabled 'crosshair' $false)
Initialize-Modules
Check 'migration runs once: the old keys do not override later choices' (-not (Test-ModuleOn 'crosshair') -and -not (Test-ModuleOn 'overlays') -and $s.modulesVersion -eq $script:ModulesVersion)
[void](Set-ModuleEnabled 'crosshair' $true)
# survives a save / reload (lists of one item included)
[void](Set-ModuleEnabled 'stats' $false)
$re = Merge-Settings ((ConvertTo-Json -InputObject $script:Store -Depth 8 -Compress | ConvertFrom-Json).settings)
$script:Store.settings = $re; $s = $re
Check "reload: choices and hearts kept ($(@(Get-ModuleFavorites) -join ','))" (-not (Test-ModuleOn 'stats') -and (Test-ModuleOn 'crosshair') -and (@(Get-ModuleFavorites) -join ',') -eq 'crosshair,controller' -and $re.modulesVersion -eq $script:ModulesVersion)

# ---- add / remove, hearts, sidebar order ----
Register-Module zsoon -Page Crosshair -Title 'Later' -Desc 'One line.' -Soon
Register-Module zpage -Page NoSuchPage -Title 'No page yet' -Desc 'One line.' -New
Check 'core modules cannot be put out of use or hearted; Soon / page not written = Coming soon, not openable, no heart' (-not (Set-ModuleEnabled 'home' $false) -and -not (Set-ModuleEnabled 'settings' $false) -and -not (Set-ModuleFavorite 'modules' $true) -and -not (Set-ModuleEnabled 'zsoon' $true) -and -not (Set-ModuleFavorite 'zsoon' $true) -and (Get-ModuleBlockReason 'zpage') -eq 'Coming soon' -and -not (Test-ModuleAvailable 'zpage') -and -not (Set-ModuleFavorite 'zpage' $true) -and (Test-ModuleOn 'home') -and (Test-ModuleAvailable 'home'))
Check "'New' only for modules that can be opened" (@(Get-ModuleNewIds) -notcontains 'zpage')
[void]$script:ModuleCatalog.Remove((Get-Module 'zsoon')); [void]$script:ModuleCatalog.Remove((Get-Module 'zpage'))
Check 'every module is available: one not in use can be hearted (heart = added to the lists), hearting does not put it in use' ((Test-ModuleAvailable 'overlays') -and (Set-ModuleFavorite 'overlays' $true) -and (Test-ModuleFavorite 'overlays') -and -not (Test-ModuleOn 'overlays') -and -not (Test-Feature 'overlays') -and (Test-ModuleAdded 'overlays'))
[void](Set-ModuleFavorite 'overlays' $false)
[void](Set-ModuleEnabled 'overlays' $true)
Check 'in use (first open): background features allowed, old extraOverlays key kept in step, still not hearted' ((Test-ModuleOn 'overlays') -and (Test-Feature 'overlays') -and $s.extraOverlays -and -not (Test-ModuleFavorite 'overlays'))
[void](Switch-ModuleFavorite 'overlays'); [void](Switch-ModuleFavorite 'crosshair'); [void](Switch-ModuleFavorite 'crosshair')
Check "hearts: order = when hearted (unheart + heart again = last) ($(@(Get-ModuleFavorites) -join ','))" ((@(Get-ModuleFavorites) -join ',') -eq 'controller,overlays,crosshair')
Check "sidebar keys do not follow the hearts any more ($(@(Get-ModuleNavKeys) -join ','))" ((@(Get-ModuleNavKeys) -join ',') -eq 'Home,Game,Presets,OnScreen,PcBoost,Modules,Settings')
[void](Set-ModuleEnabled 'crosshair' $false)
Check 'in use and heart are separate: not in use keeps the heart and the sidebar item, its features stop' ((Test-ModuleFavorite 'crosshair') -and -not $s.extraCrosshair -and -not (Test-Feature 'crosshair'))
[void](Set-ModuleEnabled 'crosshair' $true); [void](Set-ModuleFavorite 'crosshair' $false)
Check 'unhearted: leaves the sidebar, still in use (its features keep running)' ((Test-ModuleOn 'crosshair') -and (Test-Feature 'crosshair') -and -not (Test-ModuleFavorite 'crosshair') -and (@(Get-ModuleNavKeys) -notcontains 'Crosshair'))
[void](Set-ModuleEnabled 'stats' $true); [void](Set-ModuleFavorite 'stats' $true)
Check "Stats hearted: added to the lists, no sidebar entry of its own ($(@(Get-ModuleNavKeys) -join ','))" ((Test-ModuleAdded 'stats') -and (@(Get-ModuleNavKeys) -notcontains 'Stats'))

# ---- game relevance ----
$s.gameProfiles = @(New-GameProfile 'exe:cs2' 'Counter-Strike 2' 'C:\G\cs2.exe'); $s.games = @('exe:cs2')
Check 'only another game: Game needs Fortnite (reason), no game page in the sidebar' (-not (Test-ModuleRelevant 'game') -and (Get-ModuleBlockReason 'game') -eq 'Needs Fortnite' -and -not (Test-ModuleOn 'game') -and (@(Get-ModuleNavKeys) -notcontains 'Game') -and @(Get-GamePageIds).Count -eq 0)
Check 'only another game: Game cannot be opened or hearted; Crosshair and Controller test still work; Key presets / Epic accounts need Fortnite' (-not (Set-ModuleEnabled 'game' $true) -and -not (Test-ModuleAvailable 'game') -and -not (Set-ModuleFavorite 'game' $true) -and (Test-ModuleOn 'crosshair') -and (Test-ModuleRelevant 'controller') -and (Get-ModuleBlockReason 'controller') -eq '' -and (Get-ModuleBlockReason 'keypresets') -eq 'Needs Fortnite' -and (Get-ModuleBlockReason 'accounts') -eq 'Needs Fortnite')
Check 'games line: Every game / Fortnite' ((Get-ModuleGamesText 'overlays') -eq 'Every game' -and (Get-ModuleGamesText 'crosshair') -eq 'Every game' -and (Get-ModuleGamesText 'game') -eq 'Fortnite')
$s.games = @('fortnite', 'exe:cs2')
Check 'Fortnite picked again: Game back in the sidebar where it was hearted' ((Test-ModuleOn 'game') -and (@(Get-ModuleNavKeys))[1] -eq 'Game')
Check 'first-run picks (modules only, on by default): Crosshair, On-screen keys for Fortnite and for another game' ((@(Get-ModulePicksForGames @('fortnite')) -join ',') -eq 'crosshair,overlays' -and (@(Get-ModulePicksForGames @('exe:cs2')) -join ',') -eq 'crosshair,overlays')

# ---- first run on a fresh install ----
$script:Store = New-DefaultStore
Initialize-GameProfiles; Initialize-Modules
[void](Set-ModuleEnabled 'controller' $false)
$script:Store.settings.gameProfiles = @(New-GameProfile 'exe:cs2' 'Counter-Strike 2' 'C:\G\cs2.exe')
Set-ModulesForGames @('exe:cs2')
$fv = @(Get-ModuleFavorites)
Check "first run (another game only): default tools and modules hearted, modules on ($($fv -join ','))" ((Test-ModuleFavorite 'controller') -and -not (Test-ModuleFavorite 'launch') -and (Test-ModuleOn 'crosshair') -and (Test-ModuleOn 'overlays') -and (Test-ModuleFavorite 'overlays') -and $fv -notcontains 'game' -and $script:Store.settings.extraOverlays)

# ---- 'New' badges ----
$nw = @(Get-ModuleNewIds)
Check "new: Stats and the new tools until seen ($($nw -join ','))" ($nw -contains 'stats' -and $nw -contains 'launch' -and $nw -contains 'sharing' -and $nw -notcontains 'crosshair' -and $nw -notcontains 'game')
Set-ModulesSeen
Check 'new: seen once, gone' (@(Get-ModuleNewIds).Count -eq 0 -and @($script:Store.settings.modulesSeen).Count -eq $nw.Count)

# ---- version 2 (Add switch removed): the sidebar stays exactly as it was ----
$script:Store = New-DefaultStore
Initialize-GameProfiles
$s = $script:Store.settings
$s.modulesVersion = 1; $s.modulesOn = @('overlays'); $s.modulesOff = @('crosshair', 'optimization', 'stats'); $s.modulesFav = @('screen', 'crosshair', 'game', 'overlays')
Initialize-Modules
Check "v2 migration: hearts = what the sidebar showed (a heart on a module that was off is dropped; v4 drops Screen and Game) ($(@(Get-ModuleFavorites) -join ','))" ((@(Get-ModuleFavorites) -join ',') -eq 'overlays' -and $s.modulesVersion -eq $script:ModulesVersion)
Check 'v2 migration: in use kept (a module that was on keeps working, one that was off stays quiet but can be opened)' ((Test-Feature 'overlays') -and -not (Test-Feature 'crosshair') -and -not (Test-ModuleOn 'stats') -and (Test-ModuleAvailable 'crosshair'))
[void](Set-ModuleFavorite 'crosshair' $true); Initialize-Modules
Check 'v2 migration runs once (a heart given later on a module not in use stays)' (Test-ModuleFavorite 'crosshair')

# ---- master switch ('Active' / 'Off') ----
Write-Host 'Modules: master switch' -ForegroundColor Cyan
$mtCur = $script:Cur; $mtHl = $script:Headless; $script:Headless = $true   # nothing may touch the PC (Boost / DNS / apps)
Check 'master: every module (crosshair, input overlays, stats, decor, now playing, mic, capture, app volume, recap) has a switch; tools say why not' ((@(Get-StoreModules | Where-Object { $_.Master } | ForEach-Object { $_.Id }) -join ',') -eq 'crosshair,overlays,stats,decor,nowplaying,mic,clips,screenrec,screenshot,appvolume,recap' -and @(Get-StoreModules | Where-Object { ($_.Kind -eq 'Module') -ne [bool]$_.Master }).Count -eq 0 -and (Get-ModuleNote 'game') -eq '' -and (Get-ModuleNote 'controller') -eq 'Tool: nothing runs' -and (Get-ModuleNote 'crosshair') -eq '' -and (Get-ModuleNote 'home') -eq '' -and -not (Test-ModuleHasMaster 'settings'))
Check 'master: settings declared (modulesActive, modulesMemo)' ((New-DefaultSettings).PSObject.Properties['modulesActive'] -and (New-DefaultSettings).PSObject.Properties['modulesMemo'])
Check 'master: switch drawn in ModuleViews.cs (ActiveSwitch, card ActiveBtn / Note)' ($csIcons -match 'class ActiveSwitch' -and $csIcons -match 'ActiveBtn')
$script:Store = New-DefaultStore
Initialize-GameProfiles; Initialize-Modules
$s = $script:Store.settings
$script:Cur = Get-DefaultProfile '1440x1080'
$r = Set-ModuleActive 'controller' $true
Check 'master: a tool has no switch and refuses (Controller test)' (-not $r.Ok -and -not (Get-ModuleActive 'controller'))
# crosshair = 'Show crosshair'
$script:Cur.mCross = $false
Check 'crosshair: off while Show crosshair is off' (-not (Get-ModuleActive 'crosshair'))
$script:Cur.mCross = $true
Check 'crosshair: Show crosshair turned on by hand = Active (read from the state, no separate flag)' (Get-ModuleActive 'crosshair')
$r = Set-ModuleActive 'crosshair' $false
Check 'crosshair Off: Show crosshair off, module stays in use (page switches keep working)' ($r.Ok -and -not $r.Active -and -not $script:Cur.mCross -and (Test-ModuleOn 'crosshair') -and (Test-Feature 'crosshair') -and $r.Message -eq 'Crosshair off')
$r = Set-ModuleActive 'crosshair' $true
Check 'crosshair On: shown again' ($r.Ok -and $r.Active -and $script:Cur.mCross -and $r.Message -eq 'Crosshair on')
# input overlays: remembers each one
$script:Cur.over.wasd.on = $false; $script:Cur.over.mouse.on = $true; $script:Cur.over.pad.on = $true; $script:Cur.over.kb.on = $false
Check 'overlays: Active while one overlay is on' (Get-ModuleActive 'overlays')
$r = Set-ModuleActive 'overlays' $false
Check 'overlays Off: all off, which ones were on is remembered' ($r.Ok -and -not (Get-ModuleActive 'overlays') -and -not $script:Cur.over.mouse.on -and -not $script:Cur.over.pad.on -and ((@(Get-ModuleMemoList 'overlays') -join ',') -eq 'mouse,pad'))
$r = Set-ModuleActive 'overlays' $false
Check 'overlays Off twice: the memory is kept' ((@(Get-ModuleMemoList 'overlays') -join ',') -eq 'mouse,pad')
$re = Merge-Settings ((ConvertTo-Json -InputObject $script:Store -Depth 8 -Compress | ConvertFrom-Json).settings); $script:Store.settings = $re; $s = $re
Check 'overlays: the memory survives a save / reload' ((@(Get-ModuleMemoList 'overlays') -join ',') -eq 'mouse,pad')
$r = Set-ModuleActive 'overlays' $true
Check 'overlays On: exactly those come back (mouse, pad; WASD and keyboard stay off)' ($r.Ok -and $script:Cur.over.mouse.on -and $script:Cur.over.pad.on -and -not $script:Cur.over.wasd.on -and -not $script:Cur.over.kb.on -and @(Get-ModuleMemoList 'overlays').Count -eq 0)
foreach ($k in 'kb', 'wasd', 'mouse', 'pad') { $script:Cur.over.$k.on = $false }
$r = Set-ModuleActive 'overlays' $true
Check 'overlays On with nothing remembered: WASD' ($r.Ok -and $script:Cur.over.wasd.on -and -not $script:Cur.over.mouse.on)
$s.customOverlays = @([pscustomobject]@{ id = 'c1'; on = $true })
[void](Set-ModuleActive 'overlays' $false)
Check 'overlays Off: custom overlays too' (-not $s.customOverlays[0].on -and (@(Get-ModuleMemoList 'overlays') -join ',') -eq 'wasd,c1')
[void](Set-ModuleActive 'overlays' $true)
Check 'overlays On: custom overlay back' ($s.customOverlays[0].on -and $script:Cur.over.wasd.on)
# stats = stats overlay
Check 'stats: off by default (not in use, overlay off)' (-not (Get-ModuleActive 'stats') -and -not (Test-ModuleOn 'stats'))
$r = Set-ModuleActive 'stats' $true
Check 'stats On: comes into use, stats overlay on' ($r.Ok -and $r.Active -and $s.perfMonitor -eq $true -and (Test-ModuleOn 'stats') -and (Test-Feature 'stats'))
$s.perfShowFps = $true
$r = Set-ModuleActive 'stats' $false
Check 'stats Off: overlay off and the real FPS helper switch off' ($r.Ok -and -not $r.Active -and $s.perfMonitor -eq $false -and $s.perfShowFps -eq $false)
# decor = every item, each remembered
$r = Set-ModuleActive 'decor' $true
Check 'decor: nothing in it yet = cannot be turned on, says why, and is NOT left switched on' (-not $r.Ok -and -not $r.Active -and $r.Message -eq 'Add a picture or text first' -and -not (Test-ModuleEnabled 'decor'))
[void](Set-ModuleEnabled 'decor' $true)   # in use once the player has items to show
$l = Add-DecorItem @() 'text' @{ text = 'GG' }; $l = Add-DecorItem $l 'text' @{ text = 'EZ' }
$s.decorItems = @(ConvertTo-DecorItems $l); $s.decorItems[1].on = $false
$d1 = [string]$s.decorItems[0].id; $d2 = [string]$s.decorItems[1].id
Check "decor: Active while an item is shown ($d1 on, $d2 off)" (Get-ModuleActive 'decor')
$r = Set-ModuleActive 'decor' $false
Check 'decor Off: every item hidden, the shown one remembered' ($r.Ok -and -not $s.decorItems[0].on -and -not $s.decorItems[1].on -and (@(Get-ModuleMemoList 'decor') -join ',') -eq $d1)
$r = Set-ModuleActive 'decor' $true
Check 'decor On: only the remembered item comes back' ($r.Ok -and $s.decorItems[0].on -and -not $s.decorItems[1].on)
[void](Set-ModuleActive 'decor' $false); $s.decorItems = @($s.decorItems[1]); $s.modulesMemo.decor = @($d1)
$r = Set-ModuleActive 'decor' $true
Check 'decor On: remembered item deleted since = all items shown' ($r.Ok -and $s.decorItems[0].on)
# optimization: retired by registry v4 (PC boost is global; a preset says only whether Activate includes it, mBoost)
Check 'optimization: no master switch any more (retired)' (-not (Test-ModuleHasMaster 'optimization') -and -not (Set-ModuleActive 'optimization' $true).Ok -and -not (Get-ModuleActive 'optimization'))
# record + other game
[void](Save-ModuleActiveRecord)
Check "record: modulesActive = what runs ($(@(Get-ModuleSettingList 'modulesActive') -join ','))" ((@(Get-ModuleSettingList 'modulesActive') -join ',') -eq (@(Get-ModuleActiveIds) -join ','))
$s.gameProfiles = @(New-GameProfile 'exe:cs2' 'Counter-Strike 2' 'C:\G\cs2.exe'); $s.games = @('exe:cs2')
Register-Module zmaster -Page Crosshair -Title 'Z' -Desc 'One line.' -Needs graphics -Master
Check 'master: a module the picked games cannot use is never Active and cannot be turned on' (-not (Get-ModuleActive 'zmaster') -and -not (Set-ModuleActive 'zmaster' $true).Ok)
[void]$script:ModuleCatalog.Remove((Get-Module 'zmaster'))
# v3 migration: whatever ran keeps running
$script:Store = New-DefaultStore
Initialize-GameProfiles
$s = $script:Store.settings
$s.modulesVersion = 2; $s.modulesOn = @('overlays', 'crosshair', 'stats'); $s.modulesOff = @('optimization'); $s.perfMonitor = $true; $s.boostCores = $true
$script:Cur = Get-DefaultProfile ''; $script:Cur.mCross = $true; $script:Cur.over.wasd.on = $true   # an old saved preset: WASD on written out (new presets: every overlay off, P2)
Initialize-Modules
Check "v3 migration: Active = what was on (crosshair, WASD overlay, stats overlay; Optimization not in use) ($(@(Get-ModuleSettingList 'modulesActive') -join ','))" ((Get-ModuleActive 'crosshair') -and (Get-ModuleActive 'overlays') -and (Get-ModuleActive 'stats') -and -not (Get-ModuleActive 'optimization') -and (@(Get-ModuleSettingList 'modulesActive') -join ',') -eq 'crosshair,overlays,stats' -and $s.modulesVersion -eq $script:ModulesVersion -and $s.boostLegacy.boostCores -and $script:Cur.mCross)   # 0.9.2: the old switch is kept in boostLegacy and cleared (BoostModules.ps1)
$script:Cur = $null
Check 'no preset loaded: crosshair / overlays fall back on the record' ((Get-ModuleActive 'crosshair') -and (Get-ModuleActive 'overlays'))
$script:Cur = $mtCur; $script:Headless = $mtHl

# ---- Customise menu and first-run picks (Wave C) ----
Write-Host 'Modules: Customise menu, setup picks' -ForegroundColor Cyan
$script:Store = New-DefaultStore; Initialize-GameProfiles
$script:Cur = Get-DefaultProfile ''
Initialize-Modules
Check 'default settings declare menuOrder, setupScreen, setupInput' ($script:Store.settings.PSObject.Properties['menuOrder'] -and $script:Store.settings.PSObject.Properties['setupScreen'] -and $script:Store.settings.PSObject.Properties['setupInput'])
$mods0 = @(Get-MenuEntries 'Module'); $tools0 = @(Get-MenuEntries 'Tool')
Check "menu entries: modules and tools listed apart ($($mods0.Count) / $($tools0.Count))" ($mods0.Count -ge 5 -and $tools0.Count -ge 1 -and -not @($mods0 | Where-Object { (Get-Module $_.Id).Kind -ne 'Module' }).Count)
$ordIds = @($mods0 | ForEach-Object { $_.Id }); $rev = @($ordIds[($ordIds.Count - 1)..0])
[void](Set-MenuLayout (@($rev) + @($tools0 | ForEach-Object { $_.Id })) @($rev | Select-Object -First 2))
Check 'Set-MenuLayout: order saved, only the shown ones are favourites, in that order' ((@(Get-ModuleSettingList 'menuOrder'))[0] -eq $rev[0] -and (@(Get-ModuleFavorites) -join ',') -eq ((@($rev | Select-Object -First 2 | Where-Object { Test-ModuleAvailable $_ })) -join ','))
$back = ConvertTo-BackupSettings ([pscustomobject]@{ menuOrder = @('stats', 'crosshair', 'bogus'); setupScreen = 'native'; setupInput = 'keyboard' })
Check "backup: menuOrder, setupScreen and setupInput survive ($(@($back.menuOrder) -join ','))" ((@($back.menuOrder) -join ',') -eq 'stats,crosshair' -or (@($back.menuOrder) -contains 'stats') -and $back.setupScreen -eq 'native' -and $back.setupInput -eq 'keyboard')
[void](Reset-MenuLayout)
Check 'Reset-MenuLayout: custom order cleared' (@(Get-ModuleSettingList 'menuOrder').Count -eq 0)
$pk = Get-SetupPicks @('fortnite') 'keyboard' 'light'
Check "setup picks: keyboard + weaker PC = tools first (PC check; Launch not by default), no Controller test, no Stats, preset Performance ($($pk.Modules -join ','))" (($pk.Modules -join ',') -eq 'pccheck,crosshair,overlays' -and $pk.Modules -notcontains 'controller' -and $pk.Modules -notcontains 'stats' -and $pk.Preset -eq 'Performance')
$pk = Get-SetupPicks @('fortnite') 'both' 'stretched'
Check "setup picks: both + stretched = Controller and Stats in, preset Tryhard ($($pk.Modules -join ','))" ($pk.Modules -contains 'controller' -and $pk.Preset -eq 'Tryhard')
Check 'setup picks: normal screen = preset Balanced' ((Get-SetupPicks @('fortnite') 'both' 'native').Preset -eq 'Balanced')
$script:Store = $mtKeep
