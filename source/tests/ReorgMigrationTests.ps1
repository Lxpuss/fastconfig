# V1 reorganisation, WP0 (docs\REORG-PLAN.md): registry kinds (Module / Tool / Game), Library order, retired modules,
# 'Coming soon' tools, page aliases (Screen / Optimization -> Presets), the new settings keys (declared, validated, kept out
# of / carried by a backup), the per-game and per-preset fields, the one-time copies of the old global values
# (Initialize-ReorgSettings), the registry v4 migration (hearts, Optimization -> PC boost on the working preset, Stats
# kept in use), and an old data file (fixtures\data-v1-old.json) loading with nothing lost.
# Dot-sourced by Run-Tests.ps1 after ModuleTests.ps1 (Check, $tmp, Games.ps1, Modules.ps1, Product.ps1 loaded).

Write-Host ''
Write-Host 'Reorganisation (WP0): registry, aliases, new keys, migrations' -ForegroundColor Cyan
$rgKeep = $script:Store; $rgCur = $script:Cur; $rgHl = $script:Headless; $script:Headless = $true

# ---- registry: kinds, pinned game page, tools first ----
$cat = @(Get-ModuleCatalog)
Check 'registry: one Game page (pinned), every live module has a master switch, no tool has one' ((@($cat | Where-Object { $_.Kind -eq 'Game' } | ForEach-Object { $_.Id }) -join ',') -eq 'game' -and (Get-Module 'game').Pinned -and -not (Get-Module 'crosshair').Pinned -and -not (Get-Module 'controller').Pinned -and @($cat | Where-Object { $_.Kind -eq 'Module' -and -not $_.Core -and -not $_.Master }).Count -eq 0 -and @($cat | Where-Object { $_.Kind -eq 'Tool' -and $_.Master }).Count -eq 0)
$lib = @(Get-StoreModules)
Check "Library: tools first, then modules; no core page, no game page ($((@($lib | ForEach-Object { $_.Kind }) | Select-Object -Unique) -join ','))" (((@($lib | ForEach-Object { $_.Kind }) -join ',') -match '^(Tool,)+Module(,Module)*$') -and @($lib | Where-Object { $_.Core -or $_.Kind -eq 'Game' }).Count -eq 0)
Check 'Library tools: Launch, PC check, Network check, Controller test, Stick calibration, Sensitivity converter, Key presets, Epic accounts, Sharing, Backup, Extra tools' ((@($lib | Where-Object { $_.Kind -eq 'Tool' } | ForEach-Object { $_.Id }) -join ',') -eq 'launch,pccheck,netdiag,controller,sticks,sensitivity,keypresets,accounts,sharing,backup,extratools')
Check 'titles: Controller test, Stick calibration, Library' ((Get-Module 'controller').Title -eq 'Controller test' -and (Get-Module 'sticks').Title -eq 'Stick calibration' -and (Get-Module 'modules').Title -eq 'Library' -and (Get-Module 'modules').Page -eq 'Modules')
Check 'sidebar sections: none for Home / game page / Library / Settings, Tools for a tool, Modules for a module' ((Get-NavSection 'Home') -eq '' -and (Get-NavSection 'Game') -eq '' -and (Get-NavSection 'Modules') -eq '' -and (Get-NavSection 'Settings') -eq '' -and (Get-NavSection 'Controller') -eq 'Tools' -and (Get-NavSection 'Launch') -eq 'Tools' -and (Get-NavSection 'Crosshair') -eq 'Modules')
Check 'retired: screen and optimization are not modules any more' (-not (Get-Module 'screen') -and -not (Get-Module 'optimization') -and (($script:RetiredModuleIds -join ',') -eq 'screen,optimization') -and $script:ModulesVersion -eq 8)
$newPages = [ordered]@{ PcCheck = 'Build-PcCheckPage'; Sensitivity = 'Build-SensitivityPage'; KeyPresets = 'Build-KeyPresetsPage'; Accounts = 'Build-AccountsPage'; Sharing = 'Build-SharingPage'; Backup = 'Build-BackupPage'; Presets = 'Build-PresetEditorPage' }
Check 'page keys: Presets and the new tool pages, each with its builder name; Screen is no page key any more' (@($newPages.Keys | Where-Object { $script:AllPages[$_] -ne $newPages[$_] }).Count -eq 0 -and -not $script:AllPages.Contains('Screen') -and $script:AllPages['Optimization'] -eq 'Build-PerfPage')
# Coming soon: with the pages loaded (Build-HomePage present), a tool whose builder is missing cannot be opened yet;
# defining the builder lights it up, nothing else changes.
# (a test tool on a test page key, so this check never depends on which work packages have landed)
$script:Store = New-DefaultStore; Initialize-GameProfiles; Initialize-Modules
$script:AllPages['ZReorgTest'] = 'Build-ZReorgTestPage'
Register-Module zreorg -Page ZReorgTest -Title 'Test tool' -Desc 'One line.' -Icon controller -Group 'Utilities' -New
function Build-HomePage { }
$soonNow = Get-ModuleBlockReason 'zreorg'; $okNow = Test-ModuleAvailable 'zreorg'; $favRefused = -not (Set-ModuleFavorite 'zreorg' $true); $newHidden = @(Get-ModuleNewIds) -notcontains 'zreorg'
function Build-ZReorgTestPage($pg) { }
$readyNow = Get-ModuleBlockReason 'zreorg'; $favOk = Set-ModuleFavorite 'zreorg' $true
Remove-Item function:Build-ZReorgTestPage, function:Build-HomePage
[void]$script:ModuleCatalog.Remove((Get-Module 'zreorg')); $script:AllPages.Remove('ZReorgTest')
Check "Coming soon until the builder exists ('$soonNow' -> '$readyNow'): not available, no heart, no New badge meanwhile; then it can be hearted" ($soonNow -eq 'Coming soon' -and $readyNow -eq '' -and -not $okNow -and $favRefused -and $newHidden -and $favOk -and (Get-Module 'zreorg') -eq $null)

# ---- page aliases ----
$a = Resolve-PageAlias 'Screen'
Check "alias: Screen -> Presets, tab Screen ($($a.Page)/$($a.Tab))" ($a.Page -eq 'Presets' -and $a.Tab -eq 'Screen')
$a = Resolve-PageAlias 'Optimization'
Check "alias: Optimization -> the PC boost page while its legacy builder is not loaded ($($a.Page)/$($a.Tab))" ($a.Page -eq 'PcBoost' -and -not $a.Tab)
function Build-PerfPage($pg) { }
$a2 = Resolve-PageAlias 'Optimization'
Remove-Item function:Build-PerfPage
Check 'alias: Optimization keeps its legacy page while Build-PerfPage is loaded (until WP4)' ($a2.Page -eq 'Optimization' -and $a2.Tab -eq '')
Check 'alias: a normal page is itself, no tab' ((Resolve-PageAlias 'Crosshair').Page -eq 'Crosshair' -and (Resolve-PageAlias 'Crosshair').Tab -eq '')
[void](Resolve-PageAlias 'Screen' -Remember)
$t1 = Pop-PendingPageTab 'Game'; $t2 = Pop-PendingPageTab 'Presets'; $t3 = Pop-PendingPageTab 'Presets'
Check "pending tab: only the target page reads it, once ('$t1' '$t2' '$t3')" ($t1 -eq '' -and $t2 -eq 'Screen' -and $t3 -eq '')
[void](Resolve-PageAlias 'Screen' -Remember); [void](Resolve-PageAlias 'Home' -Remember)
Check 'pending tab: opening another page forgets it' ((Pop-PendingPageTab 'Presets') -eq '')
Check 'Test-PageAllowed: Presets (core), Screen and Optimization (aliases), Library, a tool page; not a full-build page' ((Test-PageAllowed 'Presets') -and (Test-PageAllowed 'Screen') -and (Test-PageAllowed 'Optimization') -and (Test-PageAllowed 'Modules') -and (Test-PageAllowed 'Controller') -and -not (Test-PageAllowed 'Macros') -and -not (Test-PageAllowed 'History'))
Check 'Test-Feature: optimization, perf, screen always part of the product (registry v4)' ((Test-Feature 'optimization') -and (Test-Feature 'perf') -and (Test-Feature 'screen'))

# ---- new settings keys: declared, validated, backup rules ----
$d = New-DefaultSettings
Check 'settings declared: startMode off, closeAction tray, streamShow empty, reorgVersion 0' ($d.startMode -eq 'off' -and $d.closeAction -eq 'tray' -and $d.PSObject.Properties['streamShow'] -and @($d.streamShow).Count -eq 0 -and $d.reorgVersion -eq 0)
$m = Merge-Settings ([pscustomobject]@{ startMode = 'LOGIN'; closeAction = 'nuke'; streamShow = @('crosshair', 'bogus', 'crosshair', 5, 'mic'); reorgVersion = 'x' })
Check "Merge-Settings: bad values back to the defaults, streamShow cleaned ($(@($m.streamShow) -join ','))" ($m.startMode -eq 'off' -and $m.closeAction -eq 'tray' -and (@($m.streamShow) -join ',') -eq 'crosshair,mic' -and $m.reorgVersion -eq 0)
$m = Merge-Settings ([pscustomobject]@{ startMode = 'game'; closeAction = 'quit'; streamShow = @('stats'); reorgVersion = 1 })
Check 'Merge-Settings: good values kept' ($m.startMode -eq 'game' -and $m.closeAction -eq 'quit' -and (@($m.streamShow) -join ',') -eq 'stats' -and $m.reorgVersion -eq 1)
$b = ConvertTo-BackupSettings ([pscustomobject]@{ startMode = 'game'; reorgVersion = 1; closeAction = 'quit'; streamShow = @('stats', 'evil;x', 'overlays') })
Check "backup: startMode (this PC) and reorgVersion never read from a file; closeAction and streamShow are ($(@($b.streamShow) -join ','))" (-not $b.Contains('startMode') -and -not $b.Contains('reorgVersion') -and $b.closeAction -eq 'quit' -and (@($b.streamShow) -join ',') -eq 'stats,overlays')
Check 'backup: closeAction must be tray or quit' (-not (ConvertTo-BackupSettings ([pscustomobject]@{ closeAction = 'nuke' })).Contains('closeAction'))
$script:Store = New-DefaultStore; $script:Store.settings.startMode = 'login'; $script:Store.settings.closeAction = 'quit'
$gb = Get-BackupSettings
Check 'backup export: closeAction and streamShow go out, startMode and reorgVersion stay on this PC' ($gb.PSObject.Properties['closeAction'] -and $gb.PSObject.Properties['streamShow'] -and -not $gb.PSObject.Properties['startMode'] -and -not $gb.PSObject.Properties['reorgVersion'])

# ---- per-game and per-preset fields ----
$gp = New-GameProfile 'fortnite' 'Fortnite'
Check 'game profile: launchAfter, launchDelay, launchAccount, autoActivate, autoRevert declared, $null = the global value' (@('launchAfter', 'launchDelay', 'launchAccount', 'autoActivate', 'autoRevert' | Where-Object { -not $gp.PSObject.Properties[$_] -or $null -ne $gp.$_ }).Count -eq 0)
$junk = @(ConvertTo-GameProfileList @([pscustomobject]@{ id = 'fortnite'; launchAfter = 'yes'; launchDelay = 99; launchAccount = ('a' * 200); autoActivate = $true; autoRevert = 3 }, [pscustomobject]@{ id = 'exe:cs2'; name = 'CS2'; path = 'C:\G\cs2.exe'; launchDelay = 'x'; launchAccount = 7; autoRevert = $false }))
Check 'game profile list: bools only, delay 0..30, account text cut at 64, junk = $null' ($null -eq $junk[0].launchAfter -and $junk[0].launchDelay -eq 30 -and $junk[0].launchAccount.Length -eq 64 -and $junk[0].autoActivate -eq $true -and $null -eq $junk[0].autoRevert -and $null -eq $junk[1].launchDelay -and $null -eq $junk[1].launchAccount -and $junk[1].autoRevert -eq $false)
Check 'preset: stretchMode fill by default, bars kept, junk = fill' ((New-Profile -Name 'a').stretchMode -eq 'fill' -and (ConvertTo-Profile ([pscustomobject]@{ name = 'b'; stretchMode = 'bars' })).stretchMode -eq 'bars' -and (ConvertTo-Profile ([pscustomobject]@{ name = 'c'; stretchMode = 'wide' })).stretchMode -eq 'fill' -and (ConvertTo-Profile ([pscustomobject]@{ name = 'd' })).stretchMode -eq 'fill')

# ---- one-time copies (Initialize-ReorgSettings) on a fresh install ----
$script:Store = New-DefaultStore; Initialize-GameProfiles; Initialize-Modules
$script:Store.presets = @(New-Profile -Name 'P1')
Initialize-ReorgSettings
$s = $script:Store.settings; $fn = Find-GameProfile 'fortnite'
Check "fresh install: start off, close to tray, every module shown on stream, version 1 ($(@($s.streamShow) -join ','))" ($s.startMode -eq 'off' -and $s.closeAction -eq 'tray' -and (@($s.streamShow) -join ',') -eq 'crosshair,overlays,stats,decor,nowplaying,mic' -and $s.reorgVersion -eq 1)
Check 'fresh install: Fortnite gets the global launch / auto options, presets fill' ($fn.launchAfter -eq $true -and $fn.launchDelay -eq 0 -and $fn.launchAccount -eq '' -and $fn.autoActivate -eq $true -and $fn.autoRevert -eq $true -and $script:Store.presets[0].stretchMode -eq 'fill')
$s.startOnGame = $true; $s.startWithWindows = $true; $s.reorgVersion = 0; Initialize-ReorgSettings
Check 'start only when the game starts wins over start with Windows' ($s.startMode -eq 'game')
$s.launchAccount = 'acc9'; $s.gameProfiles = @(@($s.gameProfiles) + (New-GameProfile 'exe:cs2' 'CS2' 'C:\G\cs2.exe')); $s.reorgVersion = 0; Initialize-ReorgSettings
Check 'launch account copied only to games with Epic accounts' ((Find-GameProfile 'fortnite').launchAccount -eq 'acc9' -and (Find-GameProfile 'exe:cs2').launchAccount -eq '')
$s.launchDelay = 12; Initialize-ReorgSettings
Check 'runs once: a later change of the global value is not copied again' ((Find-GameProfile 'fortnite').launchDelay -eq 0)
$own = Get-GameSetting 'fortnite' 'launchDelay'
(Find-GameProfile 'fortnite').launchDelay = $null
$fallback = Get-GameSetting 'fortnite' 'launchDelay'
Check "Get-GameSetting: the game's own value ($own), else the global one ($fallback); withModules = the Activate list" ($own -eq 0 -and $fallback -eq 12 -and (Get-GameSetting 'fortnite' 'autoActivate') -eq $true -and (Get-GameSetting '' 'launchDelay') -eq 12 -and $null -eq (Get-GameSetting 'fortnite' 'nope') -and ((@(Get-GameSetting 'fortnite' 'withModules')) -join ',') -eq ((@(Get-ActivateModuleIds 'fortnite')) -join ','))

# ---- registry v4: Optimization in use but no PC boost switch on (only session history) = nothing to move ----
$script:Store = New-DefaultStore; Initialize-GameProfiles
$s = $script:Store.settings
$s.modulesVersion = 3; $s.modulesOn = @('optimization', 'overlays'); $s.optHistory = $true; [void]($s | Add-Member -NotePropertyName optAlerts -NotePropertyValue ([pscustomobject]@{ on = $true }) -Force)
$script:Store.working = New-Profile -Name 'W'; $script:Store.presets = @(New-Profile -Name 'W')
Initialize-Modules
Check 'v4: Optimization in use with only history / alerts on: no PC boost added, Stats kept in use' (-not $script:Store.working.mBoost -and -not $script:Store.presets[0].mBoost -and (Test-ModuleOn 'stats') -and $s.modulesVersion -eq 8)
# not in use at all: Stats stays as it was
$script:Store = New-DefaultStore; Initialize-GameProfiles
$s = $script:Store.settings; $s.modulesVersion = 3; $s.modulesOff = @('optimization', 'stats'); $s.boostCores = $true
$script:Store.working = New-Profile -Name 'W'
Initialize-Modules
Check 'v4: Optimization not in use: a Boost switch alone does not turn PC boost on, Stats stays off' (-not $script:Store.working.mBoost -and -not (Test-ModuleOn 'stats'))

# ---- an old data file (registry v3, single global options) loads with nothing lost ----
$fx = Join-Path $PSScriptRoot 'fixtures\data-v1-old.json'
$dfKeep = [IO.File]::ReadAllBytes($script:App.DataFile)
Copy-Item -LiteralPath $fx -Destination $script:App.DataFile -Force
Import-Store
Initialize-ProductSettings
Initialize-GameProfiles
Initialize-ReorgSettings
$s = $script:Store.settings; $fn = Find-GameProfile 'fortnite'
$mine = @(Get-Presets | Where-Object { $_.name -eq 'Mine' })[0]; $other = @(Get-Presets | Where-Object { $_.name -eq 'Other' })[0]
Check 'old file: presets and the working preset kept with their values' (@(Get-Presets).Count -eq 2 -and $mine.res -eq '1440x1080' -and $mine.bri -eq 5 -and $mine.gfps -eq 240 -and $other.res -eq '1680x1050' -and $script:Store.working.name -eq 'Mine' -and $script:Store.working.mCross)
Check 'old file: the old global keys are all still there' (-not $s.launchAfter -and -not $s.stretch -and -not $s.closeToTray -and $s.autoRevert -and $s.launchDelay -eq 7 -and -not $s.streamOverlays -and $s.launchAccount -eq 'acc1' -and $s.startWithWindows -and -not $s.startOnGame -and -not $s.autoDetectGame -and $s.boostLegacy.boostCores)
Check "old file: new keys start from the old values (start $($s.startMode), close $($s.closeAction), stream '$(@($s.streamShow) -join ',')')" ($s.startMode -eq 'login' -and $s.closeAction -eq 'quit' -and @($s.streamShow).Count -eq 0 -and $s.reorgVersion -eq 1)
Check 'old file: Fortnite profile kept (preset, switches, its own module list) and got the launch / auto options' ($fn.preset -eq 'Mine' -and $fn.mStretch -and $fn.mGfx -and ((@($fn.modules)) -join ',') -eq 'crosshair,overlays,cpucores' -and $fn.launchAfter -eq $false -and $fn.launchDelay -eq 7 -and $fn.launchAccount -eq 'acc1' -and $fn.autoActivate -eq $false -and $fn.autoRevert -eq $true)
Check 'old file: every preset and the working one = black bars (stretch was off)' ($mine.stretchMode -eq 'bars' -and $other.stretchMode -eq 'bars' -and $script:Store.working.stretchMode -eq 'bars')
Check "old file: hearts minus Screen / Optimization / Game, menu order cleaned ($(@(Get-ModuleFavorites) -join ',') / $(@(Get-ModuleSettingList 'menuOrder') -join ','))" ((@(Get-ModuleFavorites) -join ',') -eq 'controller,crosshair' -and (@(Get-ModuleSettingList 'menuOrder') -join ',') -eq 'controller,crosshair' -and $s.modulesVersion -eq 8)
Check 'old file: Optimization was Active with a Boost switch on = PC boost on the working preset (and the saved one), not on the others' ($script:Store.working.mBoost -and $mine.mBoost -and -not $other.mBoost -and $s.boostLegacy.boostCores -and (Test-PresetHasBoost $mine) -and -not (Test-PresetHasBoost $other))
Check 'old file: Stats stays in use (it ran with Optimization); memos: Optimization dropped, overlays kept' ((Test-ModuleOn 'stats') -and -not $s.modulesMemo.PSObject.Properties['optimization'] -and ((@($s.modulesMemo.overlays)) -join ',') -eq 'wasd')
Check 'old file: sidebar = the fixed pages (0.9.4)' ((@(Get-ModuleNavKeys) -join ',') -eq 'Home,Game,Presets,OnScreen,PcBoost,Modules,Settings')
# saved and read back: the new fields survive data.json
Save-Store
Import-Store
$s = $script:Store.settings; $fn = Find-GameProfile 'fortnite'
Check 'save / reload: new keys, per-game fields and stretchMode survive data.json' ($s.startMode -eq 'login' -and $s.closeAction -eq 'quit' -and $s.reorgVersion -eq 1 -and $fn.launchDelay -eq 7 -and $fn.autoRevert -eq $true -and $fn.launchAccount -eq 'acc1' -and @(Get-Presets | Where-Object { $_.stretchMode -ne 'bars' }).Count -eq 0 -and $script:Store.working.stretchMode -eq 'bars' -and $script:Store.working.mBoost)
Initialize-ReorgSettings; Initialize-Modules
Check 'save / reload: nothing migrates twice' ($s.reorgVersion -eq 1 -and $s.modulesVersion -eq 8 -and (@(Get-ModuleFavorites) -join ',') -eq 'controller,crosshair')

[IO.File]::WriteAllBytes($script:App.DataFile, $dfKeep)
# Initialize-AutoFollow (src\core\Games.ps1): once, an automatic activation is made to follow the game; later choices kept
$script:Store = New-DefaultStore; Initialize-GameProfiles; $script:Store.settings.autoFollowVersion = 0; $script:Store.settings.autoDetectGame = $true; $script:Store.settings.autoRevert = $false
$gpF = Find-GameProfile 'fortnite'
if ($gpF) { $gpF.autoActivate = $true; $gpF.autoRevert = $false }
Initialize-AutoFollow
$f1 = $script:Store.settings.autoRevert; $f1g = if ($gpF) { $gpF.autoRevert } else { $true }
$script:Store.settings.autoRevert = $false; if ($gpF) { $gpF.autoRevert = $false }; Initialize-AutoFollow
Check 'P1-1 migration: auto activate now reverts when the game closes, once; a later off is kept' ($f1 -and $f1g -and -not $script:Store.settings.autoRevert -and $script:Store.settings.autoFollowVersion -ge 1 -and (-not $gpF -or $gpF.autoRevert -eq $false))
$script:Store = New-DefaultStore; Initialize-GameProfiles; $script:Store.settings.autoFollowVersion = 0; $script:Store.settings.autoDetectGame = $false; $script:Store.settings.autoRevert = $false
$gpF = Find-GameProfile 'fortnite'; if ($gpF) { $gpF.autoActivate = $false; $gpF.autoRevert = $false }
Initialize-AutoFollow
Check 'P1-1 migration: nothing automatic = nothing changed' (-not $script:Store.settings.autoRevert -and (-not $gpF -or $gpF.autoRevert -eq $false))
# 0.9.4 (Invoke-NavMigration): the 'On Home' heart is gone; what it hid from Activate is switched off, the old lists are kept
$nmFile = [IO.File]::ReadAllBytes($script:App.DataFile)
$script:Store = New-DefaultStore; Initialize-GameProfiles; Initialize-Modules; $script:Cur = $null; $script:Store.working = $null
$s = $script:Store.settings
[void]$s.PSObject.Properties.Remove('navLegacy')
$nmP = New-Profile -Name 'Nav' -Res '1440x1080' -MScreen $true -MGfx $true
$nmP | Add-Member -NotePropertyName mStretch -NotePropertyValue $true -Force; $nmP | Add-Member -NotePropertyName mColors -NotePropertyValue $true -Force
$script:Store.presets = @($nmP)
$s | Add-Member -NotePropertyName homeHidden -NotePropertyValue @('stretch', 'colours', 'crosshair') -Force
$s | Add-Member -NotePropertyName homeModules -NotePropertyValue @('crosshair', 'overlays') -Force
$s | Add-Member -NotePropertyName activateModules -NotePropertyValue @('crosshair', 'overlays') -Force
$nm1 = Invoke-NavMigration
Check 'navigation migration: what Home hid from Activate is switched off (screen, colours, crosshair), the rest stays' ($nm1 -and -not $nmP.mStretch -and -not $nmP.mColors -and -not $nmP.mScreen -and (@($s.activateModules) -join ',') -eq 'overlays' -and (@($s.homeModules) -join ',') -eq 'overlays' -and @($s.homeHidden).Count -eq 0)
Check 'navigation migration: the old lists and preset switches are copied to settings.navLegacy' ((@($s.navLegacy.homeHidden) -join ',') -eq 'stretch,colours,crosshair' -and (@($s.navLegacy.activateModules) -join ',') -eq 'crosshair,overlays' -and @($s.navLegacy.presets)[0].mStretch -and @($s.navLegacy.presets)[0].mColors)
$nmP.mStretch = $true
Check 'navigation migration: runs once' (-not (Invoke-NavMigration) -and $nmP.mStretch)
[IO.File]::WriteAllBytes($script:App.DataFile, $nmFile)
$script:Store = $rgKeep; $script:Cur = $rgCur; $script:Headless = $rgHl
