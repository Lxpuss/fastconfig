# Persistence: a single data.json file (presets, settings, state, Fortnite settings backup).
# - ecriture atomique (fichier temporaire puis remplacement) : jamais de fichier a moitie ecrit
# - fichier corrompu : mis de cote en .corrupt, l'appli repart proprement
# - migration automatique depuis l'ancien format (tryhard-data.json) sans rien perdre

$script:StoreVersion = 2
$script:StreamShowIds = @('crosshair', 'overlays', 'stats', 'decor', 'nowplaying', 'mic')   # settings.streamShow may hold these

function New-DefaultSettings {
    [pscustomobject]@{
        launchAfter   = $true      # lancer Fortnite apres activation
        stretch       = $true      # etirer en plein ecran (pas de bandes noires)
        closeToTray   = $true      # la croix reduit dans la zone de notification si le mode est actif
        hotkeyEnabled = $false     # raccourci clavier global
        hotkey        = 'Ctrl + Alt + T'   # i18n-ok
        autoDetect    = $false     # "Activate when the game starts" (screen + colours of the current preset)
        autoRevert    = $true      # "Back to normal when the game closes" (any activation, once the game ran while on); on by default: an automatic Activate never outlives the game
        autoFollowVersion = 0      # 1 once Initialize-AutoFollow turned autoRevert on where the game auto-activates (src\core\Games.ps1)
        launchDelay   = 0          # "Delay before launching the game": seconds between applying and launching (0-30)
        autoSwitchV1  = $false     # one-time reset of autoRevert when it became a visible switch (Product.ps1)
        lastPreset    = ''
        macrosEnabled = $false     # macros : raccourcis globaux qui lancent une action
        macroKeysInGames = $false  # macros : autoriser l'envoi de touches meme si un jeu protege est ouvert (risque anti-triche)
        perfDnd       = $false     # optimiseur : couper les notifications pendant la session
        perfPower     = $false     # optimiseur : plan d'alimentation Performances elevees
        perfPriority  = $false     # optimiseur : priorite elevee du processus Fortnite
        perfMonitor   = $false     # moniteur CPU/GPU/RAM en calque
        perfColor     = 'auto'     # moniteur : couleur du texte ('auto' = selon la charge, '#RRGGBB' ou effet 'fx:...', voir Overlays.ps1)
        perfScale     = 100        # moniteur : taille 70..160 %
        perfAlpha     = 100        # moniteur : opacite 30..100 %
        perfShowFps   = $false     # vrais FPS dans le calque (assistant administrateur, lance seulement a la demande)
        perfFpsProcess = ''        # FPS : nom du processus a suivre ('' = Fortnite, sinon l'appli au premier plan)
        perfTarget    = ''         # app suivie (FPS, calque, priorite) : 'fortnite' | 'custom' (perfFpsProcess) ; '' = custom si perfFpsProcess est rempli
        statsOverlay  = $null      # calque de chiffres : metriques, position par resolution, disposition, serveur de ping (src\core\Performance.ps1)
        accent        = 'Lime'     # accent colour (the look's lime)   # i18n-ok
        bgColor       = ''         # '#RRGGBB' = own background, '' = the theme's (live: src\app\Theme.ps1)
        accent2       = ''         # gradient accent: 2nd and 3rd stop '#RRGGBB' after accent, '' = solid
        accent3       = ''
        textColor     = ''         # '#RRGGBB' = own text colour, '' = the theme's
        theme         = 'dark'     # 'dark' or 'light'   # i18n-ok
        userThemes    = @()        # saved themes: { name, accent, accent2, accent3, bg, text, theme, areas } (ConvertTo-UserThemes)
        themeAreas    = ''         # gradient / own colours per area (accent direction, bg, side, panel, title): ConvertTo-ThemeAreaText
        themesVersion = 0          # 1 once a look from a removed built-in theme was kept under "yours" (Merge-Settings)
        lookV1        = $false     # the lime look is in place (older data: White accent moved to Lime once)   # i18n-ok
        quickMenu     = $true      # menu rapide en jeu
        # F8, one key with no modifier: Fortnite binds only F1-F5 by default, and players put Crouch / Sprint on Alt, Ctrl or
        # Shift (Alt + Q opened the menu while crouch-strafing on AZERTY). Not a NVIDIA (Alt+Z, Alt+R, Alt+F1/F2/F3/F9/F10/F12),
        # AMD (Alt+R, Ctrl+Shift+...), Steam (Shift+Tab, F12) or Windows default. A clash with the player's own Fortnite keys
        # is shown when the key is set (src\core\FortniteKeys.ps1 Find-FortniteKeyClash).
        quickMenuKey  = 'F8'   # i18n-ok
        quickMenuKeyVersion = 0    # 2 once an old default (Alt + F1 = NVIDIA's screenshot key, Alt + Q) was moved to F8 (Merge-Settings)
        quickMenuHide = @()        # Quick menu page: rows left out ('preset', 'mod:<id>', 'colours', 'xstyle', 'overkinds', 'macros', 'session')
        quickMenuOrder = @()       # order of the module rows (module ids; the others follow in menu order)
        quickMenuOpacity = 100     # 50..100 %
        quickMenuSize = 100        # 80..130 %
        quickMenuPosition = 0      # 0..8, 3 x 3 grid of the screen (0 = top left)
        quickMenuLayout = 0        # 2 once the old default place (middle left) was moved to the top left corner (square card)
        quickMenuScreen = 0        # screen index (0 = primary)
        streamerMode  = $false     # hide FastConfig's own overlays from screen capture (OBS, Discord...)
        streamOverlays = $true     # streamer mode: crosshair and input overlays stay visible on stream
        uiOpen        = ''         # folds the player left open ("More options" rows): comma list of names, see Get-UiFold below
        glass         = $true      # "liquid glass" effects on sliders, switches, segmented, sidebar (src\ui\Glass.cs)
        screenFade    = $true      # soft fade over a resolution change (Settings > Transition)
        screenFadeSpeed = 'normal' # 'fast' | 'normal' | 'slow' (monitors that take longer to come back)
        lowFx         = $false     # efficiency mode: no glass / glow / animations, static rainbow, slower overlay clock
        hotkeys       = $null      # module hotkeys { tryhard, crosshair, overlays, perf, session } (src\app\Hotkeys.ps1)
        sessionOverlay = $null     # session overlay settings (src\core\Session.ps1, New-SessionConfig)
        playtime      = $null      # playtime per day and game (src\core\Session.ps1)
        extraOverlays = $true      # v1 product: Overlays tab + input overlays (Settings > Extra features)
        extraCrosshair = $true     # Crosshair tab
        crossLibrary   = @()       # "My crosshairs": { name, json } saved from the Crosshair page (src\app\CrosshairPage.ps1)
        uiRevision2    = $false    # one-time switch of the crosshair / overlays pages to ON (Product.ps1)
        activeAccount  = ''        # Epic account saved by FastConfig that is signed in now (src\core\Accounts.ps1)
        launchAccount  = ''        # account Activate launches the game with ('' = current)
        padHistory     = @()       # controller drift tests (src\core\PadDrift.ps1)
        padTune        = $null     # stick / trigger response curves, read through ConvertTo-PadTune (src\core\PadDrift.ps1)
        extraPerf     = $false     # v1 product: Performance tab + monitor / session optimizer
        optKill       = $false     # Optimization > Apps: close the chosen background apps while playing (src\core\Optimize.ps1)
        optKillApps   = @()        # process names to close (protected names are never closed)
        optKillForce  = $false     # force close an app that is still open after 8 s
        optReopen     = $true      # reopen the closed apps when the session ends
        optDns        = 'auto'     # DNS while Tryhard mode is on: auto | cloudflare | google | quad9 (needs admin rights)
        optDnsLast    = 'cloudflare'   # the DNS chosen last: the 'Fast DNS' module turns optDns back to it (src\core\BoostModules.ps1)
        boostLegacy   = $null      # 0.9.2 migration: the PC boost switches as they were in 0.9.1 (kept, never read again)
        optAlerts     = $null     # alerts over the game (ping, loss, CPU, GPU thresholds), New-OptAlertConfig
        optHistory    = $true      # record one line per game session (sessions.json in the data folder)
        boostCpuMin   = $false     # Optimization > Boost, applied while playing and undone after (src\core\Boost.ps1): min processor state 100 %
        boostCores    = $false     # core parking off
        boostPointer  = $false     # Enhance pointer precision off (in memory only)
        boostUsb      = $false     # USB selective suspend off
        boostGameMode = $false     # Game Mode on
        boostCapture  = $false     # background recording off
        boostUpdates  = $false     # Windows Update services stopped (admin)
        boostIndex    = $false     # search indexer stopped (admin)
        overOnlyTryhard = $false   # input overlays only while Tryhard mode is on (default: shown as soon as switched on)
        crossOnlyPlaying = $false  # crosshair only while playing (default: on screen all the time once switched on)
        crossCentreOn = 'game'     # crosshair centre: 'game' = the game's window when it runs (else the screen) | 'screen'
        crossNudgeX   = 0          # crosshair nudge left / right (px, -50..50)
        crossNudgeY   = 0          # crosshair nudge up / down (px, -50..50)
        crossFollowFortnite = $true   # stick follow reads Fortnite's own settings by itself (only when Fortnite is a picked game)
        crossPadOverride = $false     # ... but the player's typed stick values win
        crossCal      = @()        # accepted 'Calibrate from Fortnite' measures, one per game size { w, h, maxPct, zone, inner, exp100, smooth, at }
        crossSlotsOn  = $false     # Keys tab: switch crosshair with the weapon-slot keys
        crossSlots    = @()        # 5 x { vk, text, item } (item = My crosshairs name, '' = normal crosshair)
        customOverlays = @()       # custom key overlays (up to 6), read through ConvertTo-CustomOverlays (src\core\Overlays.ps1)
        kbLayoutDone  = $false     # overlays layout set once from the PC keyboard (AZERTY -> Z Q S D)
        shippedPresets = $false    # Tryhard / Performance / Balanced presets added once
        firstRunDone  = $false     # first-run screen "Which games do you play?" answered or skipped (src\app\FirstRun.ps1)
        gameSafety    = $true      # Game safety (first run, recommended): risky items off while a risky game runs (enforcement elsewhere)
        gpuVendor     = ''         # graphics card of this PC as said in the first run: '' (not asked) | nvidia | amd | intel
        epicPath      = ''         # Epic Games Launcher folder chosen by the player ('' = found by itself)
        plugins       = @()        # ids of the plugins the player has or wants (src\core\Plugins.ps1): brought back after an update
        pluginsMigrated = $false   # once: a setup made before plugins existed that uses Fortnite wants its plugin
        games         = @()        # game ids picked by the player: 'fortnite', 'exe:<name>' (src\core\Games.ps1); empty = Fortnite
        gameProfiles  = @()        # per game: last preset, Home switches, .exe path (src\core\Games.ps1)
        activeGame    = ''         # game whose profile is loaded now
        gamesVersion  = 0          # 1 = single-game data moved into the Fortnite profile (one time, data.before-games.json kept)
        modulesOn     = @()        # modules added on the Modules page (src\core\Modules.ps1); others follow their default
        modulesOff    = @()        # modules removed
        modulesFav    = @()        # hearted modules, oldest first = sidebar order
        modulesSeen   = @()        # 'New' badges already seen
        modulesVersion = 0         # 1 = Extra features switches moved to module choices (one time)
        modulesActive = @()        # modules whose master switch ('Active') was last seen on (record; src\core\Modules.ps1 Get-ModuleActive)
        modulesMemo   = $null      # what each master switch turned off, put back on 'Active' { overlays, decor, optimization }
        decorItems    = @()        # Decor module: pictures / GIFs / text on screen (up to 12), read through ConvertTo-DecorItems (src\core\Decor.ps1)
        overlaySoftShadow = $false # soft blurred shadow under quick menu / session timer text (off = crisp 1 px outline, TextFx.SoftShadow)
        statsProfiles = @()        # Stats page: my saved stats looks [{ name; data { cfg; look } }] (up to 12, src\core\Performance.ps1)
        decorFontFav  = @()        # Decor text font picker: favourite family names (up to 30, src\core\Decor.ps1)
        nowPlaying    = $null      # Now playing module: card look, show rules, hotkeys live in settings.hotkeys (src\core\NowPlaying.ps1, ConvertTo-NowPlayingConfig)
        clips         = $null      # Clips module (replay buffer): src\core\Captures.ps1, ConvertTo-CaptureConfig
        screenRec     = $null      # Screen recording module (same file)
        screenshot    = $null      # Screenshot module (same file)
        appVolume     = $null      # App volume module: on, shortcut target, levels while Tryhard mode is on (src\core\AppVolume.ps1)
        recap         = $null      # Session recap module: on, card time, shortest session (src\core\Recap.ps1, ConvertTo-RecapConfig)
        rulesWarningHide = $false  # 'Do not show again' of the warning at launch (src\app\RulesWarning.ps1)
        netChoice = ''             # the internet choice: '' not answered, 'on', 'off' (src\core\NetChoice.ps1)
        whatsNewSeen = ''          # version whose What's new was shown (src\app\RulesWarning.ps1)
        micOverlay    = $null      # Microphone module: overlay look, show rules, Discord (experimental); secrets DPAPI-protected, never in a backup (src\core\MicState.ps1, ConvertTo-MicConfig)
        netDiag       = $null      # Network check tool: Epic endpoints on/off, check length, history (src\core\NetDiag.ps1, ConvertTo-NetDiagConfig)
        startWithWindows = $false  # Start with Windows: FastConfig at sign-in (src\core\Startup.ps1)
        startMinimized = $true     # ... straight to the tray
        startOnGame   = $false     # ... or only when the game starts (hidden watcher, src\app\StartupWatcher.ps1)
        startMethod   = 'run'      # run (HKCU Run) | folder (Startup folder shortcut)
        startVersion  = 0          # 1 once an entry made by an older version was adopted
        decorFontRecent = @()      # Decor text font picker: recently picked family names, newest first (up to 8)
        padDriftOn    = $false     # Stick calibration & drift: counter minimal drift for FastConfig's own stick-follow crosshair (src\core\DriftFix.ps1)
        padDriftIgnore = 5         # ... ignore zone (% of full stick travel, 0..20) used when a controller has no own measure
        padDriftSlots = @()        # ... per controller (XInput slot 0..3): { slot, offX, offY (1/1000 of travel), ignore (%), at }
        autoDetectGame = $true     # a configured game starts: its preset is activated; it ends: Back to normal (src\app\Actions.ps1 Start-AutoGameActivate)
        activateModules = @()      # on-screen modules Activate switches on (crosshair, overlays, stats, decor, nowplaying, mic); a game profile may override it
        homeModules   = @()        # modules added to the Home list under the built-in lines ("+ Add a module": decor, nowplaying...)
        homeHidden    = @()        # modules the player un-hearted: not on Home, never turned on by Activate (src\core\Modules.ps1 Test-HomeHeart)
        alwaysOn      = @()        # 'On all the time': on in Normal and Active (crosshair, overlays, stats, decor, nowplaying, mic)
        alwaysOpen    = $false     # that Home section is open
        presetModules = @()        # the Home list kept with each preset: [{ name; ids }] (src\app\Pages.ps1 Use-PresetModules)
        presetsVersion = 0         # 1 = presets carry mBoost / game (one-time safe migration, src\core\Games.ps1 Initialize-PresetModel)
        launchWith    = $null      # 'Launch with my settings' utility: { game, preset } last choice (src\app\LaunchPage.ps1)
        padButtonMap  = $null      # controller buttons copied from Fortnite { layout, at, map { A = 'Jump', ... } } (src\core\FortniteKeys.ps1)
        menuOrder     = @()        # Customise menu: the order chosen for every module and tool, hidden ones keep their place (src\core\Modules.ps1, Set-MenuLayout)
        setupScreen   = ''         # first run, question 2: stretched | native | light ('' = not asked)
        setupInput    = ''         # first run, question 3: controller | keyboard | both ('' = not asked)
        updateUrl     = ''         # update check: '' = $script:UpdateManifestUrl (src\core\Paths.ps1), else another latest.json URL (src\app\Updater.ps1)
        updateCheckedAt = ''       # update check: when the last automatic check ran (round-trip date)
        updateLastResult = ''      # update check: fail | current | available ('' = none yet)
        updateManifest = ''        # latest.json of a found update: the banner is back at every start until this version has caught up
        updateAuto = $true         # 'Install updates automatically' (Settings > Updates)
        updateAutoTried = ''       # the version an automatic install was started for: never tried twice
        supportLaunches = 0        # "Support FastConfig" (src\core\Support.ps1): how many times the app was started
        supportLastShown = ''      # when the support reminder last showed (round-trip date); it shows from the 3rd start, then at most every 7 days
        supportCode = ''           # a valid supporter code, checked offline: no more reminders, a Supporter badge in Settings
        language      = ''         # UI language: '' (not chosen: Windows display language) | en | fr (src\core\I18n.ps1, I0)
        # Reorganisation (docs\REORG-PLAN.md, declared by WP0; the old keys above stay the source of truth until the owning
        # package switches over, Initialize-ReorgSettings copies their values once so nothing is lost):
        startMode     = 'off'      # off | login | game: one choice for startWithWindows / startOnGame (WP6)
        closeAction   = 'tray'     # tray | quit: what the window's X does (closeToTray) (WP6)
        streamShow    = @()        # streamer mode: on-screen module ids that stay visible on stream (streamOverlays = all) (WP6)
        reorgVersion  = 0          # 1 once Initialize-ReorgSettings copied the old values into the new keys
        windowPlace   = ''         # main window: "x;y;w;h;max" = restored bounds + maximised (0.9.1, src\ui\WindowChrome.cs WinPlace); '' = first start (design size, centred)
    }
}

# One-time copy of the old global values into the reorganised keys (settings.reorgVersion 0 -> 1). Lossless: the old keys
# are kept, the new ones only start from the same values. Per game (gameProfiles, src\core\Games.ps1): launchAfter,
# launchDelay, launchAccount (games with Epic accounts only), autoActivate (autoDetectGame), autoRevert. Per preset
# (presets + working): stretchMode fill | bars from settings.stretch. Needs Initialize-GameProfiles first.
$script:ReorgVersion = 1
function Initialize-ReorgSettings {
    try {
        $s = $script:Store.settings
        if ((Limit-Int $s.reorgVersion 0 99 0) -ge $script:ReorgVersion) { return }
        $s.startMode = if ((ConvertTo-FlagBool $s.startOnGame $false)) { 'game' } elseif ((ConvertTo-FlagBool $s.startWithWindows $false)) { 'login' } else { 'off' }
        $s.closeAction = if ((ConvertTo-FlagBool $s.closeToTray $true)) { 'tray' } else { 'quit' }
        $s.streamShow = @(); if ((ConvertTo-FlagBool $s.streamOverlays $true)) { $s.streamShow = @($script:StreamShowIds) }   # (an if-expression would turn @() into $null)
        foreach ($gp in @($s.gameProfiles)) {
            if (-not $gp -or -not $gp.PSObject.Properties['launchAfter']) { continue }
            $gp.launchAfter = ConvertTo-FlagBool $s.launchAfter $true
            $gp.launchDelay = Limit-Int $s.launchDelay 0 30 0
            $cat = if (Get-Command Get-CatalogGame -ErrorAction SilentlyContinue) { Get-CatalogGame $gp.id } else { $null }
            $gp.launchAccount = if ($cat -and @($cat.supports) -contains 'accounts') { [string]$s.launchAccount } else { '' }
            $gp.autoActivate = ConvertTo-FlagBool $s.autoDetectGame $true
            $gp.autoRevert = ConvertTo-FlagBool $s.autoRevert $true
        }
        $mode = if ((ConvertTo-FlagBool $s.stretch $true)) { 'fill' } else { 'bars' }
        foreach ($p in @(@($script:Store.presets) + @($script:Store.working))) {
            if ($p) { $p | Add-Member -NotePropertyName stretchMode -NotePropertyValue $mode -Force }
        }
        $s.reorgVersion = $script:ReorgVersion
        Write-Log INFO "Reorg settings: start=$($s.startMode) close=$($s.closeAction) stretchMode=$mode"
    } catch { Write-Log WARN "Reorg settings migration: $($_.Exception.Message)" }
    finally { if (Get-Command Initialize-AutoFollow -ErrorAction SilentlyContinue) { Initialize-AutoFollow } }   # once, after the per-game copy (src\core\Games.ps1)
}

# A per-game setting: the game profile's own value when it has one, else the global setting it came from.
# Names: launchAfter, launchDelay, launchAccount, autoActivate (global autoDetectGame), autoRevert, withModules (= the
# profile's 'modules' list, Get-ActivateModuleIds).
function Get-GameSetting([string]$GameId, [string]$Name) {
    if ($Name -eq 'withModules') { return @(Get-ActivateModuleIds $GameId) }
    $global = @{ launchAfter = 'launchAfter'; launchDelay = 'launchDelay'; launchAccount = 'launchAccount'; autoActivate = 'autoDetectGame'; autoRevert = 'autoRevert' }
    if (-not $global.ContainsKey($Name)) { return $null }
    $gp = if ($GameId -and (Get-Command Find-GameProfile -ErrorAction SilentlyContinue)) { Find-GameProfile $GameId } else { $null }
    if ($gp -and $gp.PSObject.Properties[$Name] -and $null -ne $gp.$Name) { return $gp.$Name }
    return $script:Store.settings.($global[$Name])
}

function New-DefaultStore {
    [pscustomobject]@{
        version  = $script:StoreVersion
        presets  = @()
        macros   = @()         # macros : { name, trigger, action, arg, enabled }
        snapshot = $null
        perfSnapshot = $null   # valeurs d'origine de l'optimiseur de session (notifications, plan d'alimentation)
        volumeSnapshot = @()   # app volumes changed and not yet put back (src\core\AppVolume.ps1)
        working  = $null       # profil en cours d'edition (retrouve a la reouverture)
        state    = [pscustomobject]@{ active = $false }
        settings = New-DefaultSettings
        games    = $(if (Get-Command New-DefaultGames -ErrorAction SilentlyContinue) { @(New-DefaultGames) } else { @() })   # per-game profiles
        history  = @()         # changes applied to the system (src\core\History.ps1)
    }
}

# The colour areas of a theme: "accent=@90;bg=#a,#b@45;side=#a@0;panel=#a,#b,#c@135;title=#a,#b@0". Rebuilt part by part,
# in that order; anything that is not exactly this is dropped. (accent: only the direction, its colours are accent..accent3.)
function ConvertTo-ThemeAreaText($Text) {
    if ($Text -isnot [string] -or $Text.Length -gt 300) { return '' }
    $found = @{}
    foreach ($part in $Text.Split(';')) {
        if ($part -cnotmatch '\A(accent|bg|side|panel|title)=((?:#[0-9A-Fa-f]{6})(?:,#[0-9A-Fa-f]{6}){0,2})?(?:@(0|45|90|135))?\z') { continue }
        $name = $Matches[1]; $cols = [string]$Matches[2]; $angle = [string]$Matches[3]
        if ($name -ceq 'accent') { if ($angle) { $found[$name] = "accent=@$angle" }; continue }
        if (-not $cols -or ($name -ceq 'bg' -and $cols -notmatch ',')) { continue }
        $found[$name] = "$name=$($cols.ToUpperInvariant())@$(if ($angle) { $angle } else { '45' })"   # i18n-ok
    }
    return (@(foreach ($k in 'accent', 'bg', 'side', 'panel', 'title') { if ($found.ContainsKey($k)) { $found[$k] } }) -join ';')
}

# Built-in themes that are gone (only Lime and Cherry blossom stay): whoever uses one keeps it as a theme of their own.
$script:RetiredThemes = @(
    @{ name = 'Toxic lagoon'; accent = '#F4FF52'; accent2 = '#7BE000'; accent3 = '#00A878'; bg = '#0A1005'; text = '#F2F4EC'; theme = 'dark' },
    @{ name = 'Ultramarine'; accent = '#6AE3FF'; accent2 = '#2B6BFF'; accent3 = '#2A14B8'; bg = '#040714'; text = '#F2F4F8'; theme = 'dark' },
    @{ name = 'Burgundy and cream'; accent = '#F4E3C1'; accent2 = ''; accent3 = ''; bg = '#3A0F1B'; text = '#FBF1E4'; theme = 'dark' },
    @{ name = 'Concrete and red'; accent = '#FF4438'; accent2 = ''; accent3 = ''; bg = '#2B2D31'; text = '#F4F4F2'; theme = 'dark' })
function Save-RetiredTheme($S) {
    if ((Limit-Int $S.themesVersion 0 99 0) -ge 1) { return }
    $S.themesVersion = 1
    foreach ($p in $script:RetiredThemes) {
        if ([string]$S.accent -ne $p.accent -or [string]$S.accent2 -ne $p.accent2 -or [string]$S.accent3 -ne $p.accent3 -or [string]$S.bgColor -ne $p.bg) { continue }
        $list = @($S.userThemes | Where-Object { $_ })
        if ($list.Count -ge $script:MaxUserThemes -or @($list | Where-Object { [string]$_.name -eq $p.name }).Count) { return }
        $S.userThemes = @($list + [pscustomobject]@{ name = $p.name; accent = $p.accent; accent2 = $p.accent2; accent3 = $p.accent3; bg = $p.bg; text = $p.text; theme = $p.theme; areas = '' })
        return
    }
}

# The user's saved themes (Settings > Appearance), rebuilt entry by entry: also what a backup import goes through.
# A name (1..24 characters, one per theme), the accent '#RRGGBB' or an accent name, the other colours '#RRGGBB' or ''.
$script:MaxUserThemes = 24
function ConvertTo-UserThemes($List) {
    $out = @(); $seen = @{}
    foreach ($e in @($List)) {
        if ($out.Count -ge $script:MaxUserThemes) { break }
        if ($null -eq $e -or $e -is [string] -or $e -is [ValueType]) { continue }
        $v = @{}
        foreach ($k in 'name', 'accent', 'accent2', 'accent3', 'bg', 'text', 'theme', 'areas') { $p = $e.PSObject.Properties[$k]; $v[$k] = if ($p -and $p.Value -is [string]) { $p.Value } else { '' } }
        $n = ($v.name -replace '[\x00-\x1F\x7F]', ' ').Trim()
        if (-not $n -or $n.Length -gt 24 -or $seen.ContainsKey($n.ToLowerInvariant())) { continue }
        if ($v.accent -cnotmatch '\A(#[0-9A-Fa-f]{6}|[A-Za-z]{1,20})\z') { continue }
        $bad = $false; foreach ($k in 'accent2', 'accent3', 'bg', 'text') { if ($v[$k] -cnotmatch '\A(#[0-9A-Fa-f]{6})?\z') { $bad = $true } }
        if ($bad) { continue }
        $seen[$n.ToLowerInvariant()] = $true
        $out += [pscustomobject]@{ name = $n; accent = $v.accent; accent2 = $v.accent2; accent3 = $v.accent3; bg = $v.bg; text = $v.text; theme = $(if ($v.theme -ceq 'light') { 'light' } else { 'dark' }); areas = (ConvertTo-ThemeAreaText $v.areas) }   # i18n-ok
    }
    return $out
}

# ---------- Folds ("More options" rows): closed by default, the player's choice is remembered in settings.uiOpen ----------
# A fold name is a short word ('settings', 'boost'...). The list is a comma string so it travels in a backup like any setting.
function Get-UiFold([string]$Name) {
    $s = $script:Store.settings
    $p = if ($s) { $s.PSObject.Properties['uiOpen'] } else { $null }
    if (-not $p -or $p.Value -isnot [string]) { return $false }
    return (@($p.Value.Split(',')) -contains $Name)
}
function Set-UiFold([string]$Name, [bool]$Open) {
    if ($Name -notmatch '\A[a-z][a-z0-9-]{0,23}\z') { return }
    $s = $script:Store.settings
    $cur = @(if ($s.PSObject.Properties['uiOpen'] -and $s.uiOpen -is [string]) { $s.uiOpen.Split(',') | Where-Object { $_ -and $_ -ne $Name } })
    if ($Open) { $cur += $Name }
    $v = (($cur | Select-Object -Unique) -join ',')
    if ($s.PSObject.Properties['uiOpen']) { $s.uiOpen = $v } else { $s | Add-Member -NotePropertyName uiOpen -NotePropertyValue $v -Force }
    Save-Store
}
function Reset-UiFolds { $s = $script:Store.settings; if ($s.PSObject.Properties['uiOpen']) { $s.uiOpen = '' }; Save-Store }

function Merge-Settings($Loaded) {
    $s = New-DefaultSettings
    if ($null -ne $Loaded) {
        foreach ($p in $s.PSObject.Properties) {
            $v = $Loaded.PSObject.Properties[$p.Name]
            if ($null -ne $v -and $null -ne $v.Value) { $s.($p.Name) = $v.Value }
        }
    }
    foreach ($b in 'macrosEnabled', 'macroKeysInGames', 'streamerMode') { if ($s.$b -isnot [bool]) { $s.$b = $false } }   # valeur douteuse = prudence
    if ($s.streamOverlays -isnot [bool]) { $s.streamOverlays = $true }
    $s.autoDetect = ConvertTo-FlagBool $s.autoDetect $false
    $s.plugins = @(@($s.plugins) | Where-Object { $_ -is [string] -and $_ -cmatch '\A[a-z]{1,24}\z' } | Select-Object -Unique)
    $s.pluginsMigrated = ConvertTo-FlagBool $s.pluginsMigrated $false
    $s.autoRevert = ConvertTo-FlagBool $s.autoRevert $true
    $s.autoFollowVersion = Limit-Int $s.autoFollowVersion 0 99 0
    $s.autoDetectGame = ConvertTo-FlagBool $s.autoDetectGame $true
    $s.activateModules = @(@($s.activateModules) | Where-Object { $_ -is [string] -and $_ -match '\A[a-z]{1,24}\z' -and (-not $script:ActivateModuleIds -or $script:ActivateModuleIds -contains $_) } | Select-Object -Unique)
    $s.homeModules = @(@($s.homeModules) | Where-Object { $_ -is [string] -and $_ -match '\A[a-z]{1,24}\z' } | Select-Object -Unique)
    foreach ($k in 'homeHidden', 'alwaysOn') { $s.$k = @(@($s.$k) | Where-Object { $_ -is [string] -and $_ -match '\A[a-z]{1,24}\z' } | Select-Object -Unique) }
    $s.alwaysOpen = [bool]($s.alwaysOpen -eq $true)
    if ($s.rulesWarningHide -isnot [bool]) { $s.rulesWarningHide = $false }
    if ($s.netChoice -isnot [string] -or @('on', 'off') -cnotcontains $s.netChoice) { $s.netChoice = '' }
    if ($s.whatsNewSeen -isnot [string] -or $s.whatsNewSeen.Length -gt 32) { $s.whatsNewSeen = '' }
    $s.presetModules = @(@($s.presetModules) | Where-Object { $_ -and $_.PSObject.Properties['name'] -and $_.name -is [string] -and $_.PSObject.Properties['ids'] } | Select-Object -First 64)
    $s.presetsVersion = Limit-Int $s.presetsVersion 0 99 0
    $s.launchDelay = Limit-Int $s.launchDelay 0 30 0
    if ($s.uiOpen -isnot [string]) { $s.uiOpen = '' }   # fold names the player left open
    if ($s.windowPlace -isnot [string]) { $s.windowPlace = '' }   # main window place text (parsed, and fitted to the screens, when the window opens)
    if ($s.startMode -isnot [string] -or @('off', 'login', 'game') -cnotcontains $s.startMode) { $s.startMode = 'off' }
    if ($s.closeAction -isnot [string] -or @('tray', 'quit') -cnotcontains $s.closeAction) { $s.closeAction = 'tray' }
    $s.streamShow = @(@($s.streamShow) | Where-Object { $_ -is [string] -and $script:StreamShowIds -contains $_ } | Select-Object -Unique)
    $s.reorgVersion = Limit-Int $s.reorgVersion 0 99 0
    # once: an old default quick-menu key (Alt + F1 = NVIDIA's screenshot key; Alt + Q, briefly) still in place = moved to F8
    if ((Limit-Int $s.quickMenuKeyVersion 0 99 0) -lt 2) {
        if ($s.quickMenuKey -is [string] -and @('Alt+F1', 'Alt+Q') -contains ($s.quickMenuKey -replace '\s', '')) { $s.quickMenuKey = 'F8' }   # i18n-ok
        $s.quickMenuKeyVersion = 2
    }
    $s.gameSafety = ConvertTo-FlagBool $s.gameSafety $true
    if ($s.gpuVendor -isnot [string] -or @('', 'nvidia', 'amd', 'intel') -cnotcontains $s.gpuVendor) { $s.gpuVendor = '' }
    if ($s.epicPath -isnot [string] -or $s.epicPath.Length -gt 260 -or $s.epicPath -match '[\x00-\x1F<>|"?*]' -or $s.epicPath -notmatch '^($|[A-Za-z]:\\)') { $s.epicPath = '' }   # a local folder only
    $s.userThemes = @(ConvertTo-UserThemes $s.userThemes)
    $s.themeAreas = ConvertTo-ThemeAreaText $s.themeAreas
    Save-RetiredTheme $s
    $s.quickMenuHide = @(@($s.quickMenuHide) | Where-Object { $_ -is [string] -and $_ -match '\A[a-z:]{1,32}\z' } | Select-Object -Unique)
    $s.quickMenuOrder = @(@($s.quickMenuOrder) | Where-Object { $_ -is [string] -and $_ -match '\A[a-z]{1,24}\z' } | Select-Object -Unique)
    $s.quickMenuOpacity = Limit-Int $s.quickMenuOpacity 50 100 100
    $s.quickMenuSize = Limit-Int $s.quickMenuSize 80 130 100
    $s.quickMenuPosition = Limit-Int $s.quickMenuPosition 0 8 0
    # once: the square card sits in a corner; a menu still at the old default (3 = middle left) moves to the top left
    if ((Limit-Int $s.quickMenuLayout 0 99 0) -lt 2) {
        if ($s.quickMenuPosition -eq 3) { $s.quickMenuPosition = 0 }
        $s.quickMenuLayout = 2
    }
    $s.quickMenuScreen = Limit-Int $s.quickMenuScreen 0 15 0
    if ($s.updateUrl -isnot [string] -or $s.updateUrl.Length -gt 500) { $s.updateUrl = '' }
    if ($s.updateCheckedAt -isnot [string] -or $s.updateCheckedAt.Length -gt 40) { $s.updateCheckedAt = '' }
    if (@('', 'fail', 'current', 'available') -cnotcontains $s.updateLastResult) { $s.updateLastResult = '' }
    if ($s.updateManifest -isnot [string] -or $s.updateManifest.Length -gt 65536) { $s.updateManifest = '' }
    if ($s.updateAuto -isnot [bool]) { $s.updateAuto = $true }
    if ($s.updateAutoTried -isnot [string] -or $s.updateAutoTried.Length -gt 40) { $s.updateAutoTried = '' }
    $s.supportLaunches = Limit-Int $s.supportLaunches 0 100000 0
    if ($s.supportLastShown -isnot [string] -or $s.supportLastShown.Length -gt 40) { $s.supportLastShown = '' }
    if ($s.supportCode -isnot [string] -or $s.supportCode.Length -gt 40) { $s.supportCode = '' }
    if ($s.language -isnot [string] -or @('', 'en', 'fr') -cnotcontains $s.language) { $s.language = '' }   # src\core\I18n.ps1
    if (Get-Command ConvertTo-DecorItems -ErrorAction SilentlyContinue) { $s.decorItems = @(ConvertTo-DecorItems $s.decorItems) }   # src\core\Decor.ps1
    if (Get-Command ConvertTo-DecorFontList -ErrorAction SilentlyContinue) { $s.decorFontFav = @(ConvertTo-DecorFontList $s.decorFontFav 30); $s.decorFontRecent = @(ConvertTo-DecorFontList $s.decorFontRecent 8) }
    return $s
}

function Convert-LegacyStore($Old) {
    $st = New-DefaultStore
    $st.presets = @(@($Old.presets) | ForEach-Object { ConvertTo-Profile $_ } | Where-Object { $_ })
    if ($Old.snap) { $st.snapshot = @($Old.snap) ; $st.state.active = $true }
    if ($null -ne $Old.launch)  { $st.settings.launchAfter = [bool]$Old.launch }
    if ($null -ne $Old.stretch) { $st.settings.stretch = [bool]$Old.stretch }
    return $st
}

# The very first TryhardSwitch kept tryhard-data.json next to its launcher (TryhardSwitch.ps1), one folder above this app's
# folder. Only that layout is migrated: never when TRYHARD_DATA points the app at another data folder (tests, portable
# runs), and never a tryhard-data.json that merely sits in a folder without the old launcher (a stranger's file in
# Downloads, a parent folder of a copy of the app).
function Find-LegacyStore {
    if ($env:TRYHARD_DATA) { return $null }
    $root = [string]$script:App.Root
    if (-not $root) { return $null }
    $cands = @()
    $parent = Split-Path $root -Parent
    if ($parent) { $cands += @{ Dir = $parent; Launcher = 'TryhardSwitch.ps1' } }
    $cands += @{ Dir = $root; Launcher = '' }   # the old data file inside the app folder itself
    foreach ($c in $cands) {
        $f = Join-Path $c.Dir 'tryhard-data.json'
        if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { continue }
        if ($c.Launcher -and -not (Test-Path -LiteralPath (Join-Path $c.Dir $c.Launcher) -PathType Leaf)) { continue }
        return $f
    }
    return $null
}

# Text of a data file, or $null when it cannot be opened (held by an antivirus, a backup tool...) after a few tries.
$script:StoreReadTries = 15
function Read-StoreText([string]$Path) {
    for ($i = 1; $i -le $script:StoreReadTries; $i++) {
        try { return [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8) }
        catch { if ($i -eq $script:StoreReadTries) { Write-Log WARN "Cannot open $Path : $($_.Exception.Message)" } else { Start-Sleep -Milliseconds 150 } }
    }
    return $null
}

# ---- Presets already known to be clean (start-up speed) ----
# ConvertTo-Profile rebuilds and clamps a preset (about 35 ms each). A preset that comes out of it unchanged (same JSON) is
# remembered by the SHA1 of that JSON in <data>\profile-ok.txt, with a signature of the code that cleans it (version, the files
# that define it). At the next start the same JSON is known to be clean and is used as it is. Anything else (edited by hand,
# written by another build, code changed, damaged cache file) is cleaned as always, so validation is never skipped for new text.
$script:ProfileOk = $null
function Get-TextHash([string]$Text) {
    $h = [Security.Cryptography.SHA1]::Create()
    try { return [BitConverter]::ToString($h.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text))) } finally { $h.Dispose() }
}
function Get-ProfileCleanSig {
    if (-not $PSScriptRoot) { return '' }
    $parts = New-Object Collections.Generic.List[string]
    $parts.Add([string]$script:App.Version)
    $parts.Add([string][bool](Test-Path Function:\Get-CatalogGame))   # New-Profile accepts a game id only when the catalog is loaded
    foreach ($n in 'Profile', 'Overlays', 'Games', 'CrossLib', 'Performance') {
        $fi = New-Object IO.FileInfo (Join-Path $PSScriptRoot "$n.ps1")
        if (-not $fi.Exists) { return '' }
        $parts.Add("$n.$($fi.Length).$($fi.LastWriteTimeUtc.Ticks)")
    }
    return ($parts -join '|')
}
function Initialize-ProfileOk {
    $script:ProfileOk = $null
    try {
        $sig = Get-ProfileCleanSig
        if (-not $sig) { return }
        $ok = @{ Sig = $sig; Known = (New-Object Collections.Generic.HashSet[string]); Used = (New-Object Collections.Generic.HashSet[string]); Dirty = $false; File = (Join-Path $script:App.DataDir 'profile-ok.txt') }
        if ([IO.File]::Exists($ok.File)) {
            $lines = [IO.File]::ReadAllLines($ok.File)
            if ($lines.Count -gt 0 -and $lines[0] -ceq $sig) { for ($i = 1; $i -lt [Math]::Min($lines.Count, 200); $i++) { if ($lines[$i] -match '^[0-9A-F-]{59}$') { [void]$ok.Known.Add($lines[$i]) } } }
        }
        $script:ProfileOk = $ok
    } catch { $script:ProfileOk = $null }
}
function Save-ProfileOk {
    $ok = $script:ProfileOk
    if (-not $ok) { return }
    try {
        if (-not $ok.Dirty -and $ok.Used.Count -eq $ok.Known.Count) { return }   # nothing new, nothing gone
        $l = New-Object Collections.Generic.List[string]; $l.Add($ok.Sig); foreach ($k in $ok.Used) { $l.Add($k) }
        [IO.File]::WriteAllLines($ok.File, $l)
        $ok.Known = New-Object Collections.Generic.HashSet[string] (,[string[]]@($ok.Used)); $ok.Dirty = $false
    } catch { }
}
# ConvertTo-Profile for the data file: same result, without the work for a preset known to be clean.
function ConvertTo-ProfileKnown($Obj) {
    $ok = $script:ProfileOk
    if (-not $ok -or $Obj -isnot [pscustomobject]) { return (ConvertTo-Profile $Obj) }
    $key = $null
    try { $key = Get-TextHash (ConvertTo-Json -InputObject $Obj -Depth 12 -Compress) } catch { }
    if ($key -and $ok.Known.Contains($key)) { [void]$ok.Used.Add($key); return $Obj }
    $p = ConvertTo-Profile $Obj
    if ($key -and $p) {
        try { if ((Get-TextHash (ConvertTo-Json -InputObject $p -Depth 12 -Compress)) -ceq $key) { [void]$ok.Used.Add($key); [void]$ok.Known.Add($key); $ok.Dirty = $true } } catch { }
    }
    return $p
}

# The store held by the text of a data file. Throws when the text is not one (empty, zeros, cut off, 'null').
function ConvertFrom-StoreText([string]$Text) {
    $o = $Text | ConvertFrom-Json
    if ($o -isnot [pscustomobject] -or -not ($o.PSObject.Properties['presets'] -or $o.PSObject.Properties['settings'])) { throw 'not a FastConfig data file' }
    $store = New-DefaultStore
    $store.presets  = @(@($o.presets) | ForEach-Object { ConvertTo-ProfileKnown $_ } | Where-Object { $_ })
    $store.macros = @(ConvertTo-MacroList $o.macros)
    if ($o.snapshot) { $store.snapshot = @($o.snapshot) }
    if ($o.perfSnapshot) { $store.perfSnapshot = $o.perfSnapshot }
    if ($o.volumeSnapshot -and (Test-Path Function:\ConvertTo-AppVolumeSnapshot)) { $store.volumeSnapshot = @(ConvertTo-AppVolumeSnapshot $o.volumeSnapshot) }
    if ($o.working) { $store.working = ConvertTo-ProfileKnown $o.working }
    if ($o.state) {
        $store.state.active = (ConvertTo-FlagBool $o.state.active $false)
        if (ConvertTo-FlagBool $o.state.pendingRestore $false) { $store.state | Add-Member -NotePropertyName pendingRestore -NotePropertyValue $true -Force }
        if (ConvertTo-FlagBool $o.state.gameKept $false) { $store.state | Add-Member -NotePropertyName gameKept -NotePropertyValue $true -Force }   # TryhardService.ps1
        if (ConvertTo-FlagBool $o.state.autoActive $false) { $store.state | Add-Member -NotePropertyName autoActive -NotePropertyValue $true -Force }   # TryhardService.ps1
        if (@('es31', 'sm6', 'sm5') -contains [string]$o.state.pendingRenderer) { $store.state | Add-Member -NotePropertyName pendingRenderer -NotePropertyValue ([string]$o.state.pendingRenderer) -Force }   # rendering mode waiting for the game to close
        # monitors (other than the primary) FastConfig changed: put back by "back to normal" / the emergency reset
        $scr = @(@($o.state.screens) | Where-Object { $_ -is [string] -and $_ -match '^\\\\\.\\DISPLAY\d{1,2}$' } | Select-Object -Unique)
        if ($scr.Count) { $store.state | Add-Member -NotePropertyName screens -NotePropertyValue $scr -Force }
        # what FastConfig stretched (TryhardService.ps1 Repair-StretchSnapshot)
        $pg = $o.state.pendingGfx   # Fortnite settings waiting for the game to close (TryhardService.ps1)
        if ($pg) {
            $ch = @(@($pg.changes) | Where-Object { $_ -and [string]$_.key -match '^[A-Za-z0-9._]{1,80}$' -and [string]$_.section -match '^[^\r\n\[\]]{1,80}$' -and [string]$_.value -match '^[^\r\n]{0,80}$' })
            if ($ch.Count) { $store.state | Add-Member -NotePropertyName pendingGfx -NotePropertyValue ([pscustomobject]@{ res = $(if ([string]$pg.res -match '^\d{3,5}x\d{3,5}$') { [string]$pg.res } else { '' }); changes = $ch }) -Force }
        }
        foreach ($n in 'stretchRes', 'stretchNative') { if ([string]$o.state.$n -match '^\d{3,5}x\d{3,5}$') { $store.state | Add-Member -NotePropertyName $n -NotePropertyValue ([string]$o.state.$n) -Force } }
    }
    $store.settings = Merge-Settings $o.settings
    if ($o.PSObject.Properties['games'] -and (Get-Command ConvertTo-GameList -ErrorAction SilentlyContinue)) { $store.games = @(ConvertTo-GameList $o.games) }
    if ($o.history -and (Get-Command ConvertTo-HistoryList -ErrorAction SilentlyContinue)) { $store.history = @(ConvertTo-HistoryList $o.history) }
    return $store
}

# data.json, else (damaged, locked, or a save cut off) the newest good copy next to it (.tmp / .bak), else defaults.
# $script:StoreLocked: the file is there but cannot be opened. It may be perfectly good, so nothing is written over it.
function Import-Store {
    $file = $script:App.DataFile
    $store = $null
    $recover = $false
    $script:StoreLocked = $false
    Initialize-ProfileOk   # presets known to be clean (profile-ok.txt)
    if (Test-Path -LiteralPath $file) {
        if (Get-Command Backup-StoreBeforeGames -ErrorAction SilentlyContinue) { [void](Backup-StoreBeforeGames $file) }   # once, before the per-game migration
        $text = Read-StoreText $file
        if ($null -eq $text) { $script:StoreLocked = $true; $recover = $true; Write-Log ERROR 'data.json is locked by another program: it will not be overwritten' }
        else {
            try { $store = ConvertFrom-StoreText $text }
            catch {
                $recover = $true
                Write-Log ERROR "data.json unreadable, set aside: $($_.Exception.Message)"
                try {
                    $bad = "$file.corrupt"
                    if (Test-Path -LiteralPath $bad) { $bad = "$file.corrupt-" + (Get-Date).ToString('yyyyMMdd-HHmmss-fff') }   # an earlier one is kept
                    Move-Item -LiteralPath $file -Destination $bad
                } catch { }
            }
        }
    } elseif (Test-Path -LiteralPath "$file.tmp") { $recover = $true }   # a save was cut off between the two files
    if ($recover) {
        $copies = @("$file.tmp", "$file.bak" | Where-Object { Test-Path -LiteralPath $_ } | Sort-Object { [IO.File]::GetLastWriteTimeUtc($_) } -Descending)
        foreach ($c in $copies) {
            try { $t = Read-StoreText $c; if ($null -ne $t) { $store = ConvertFrom-StoreText $t; Write-Log WARN "Data read from the copy $c"; break } }
            catch { Write-Log WARN "Copy not usable: $c" }
        }
    } elseif (-not $store) {
        $legacy = Find-LegacyStore
        if ($legacy) {
            try {
                $store = Convert-LegacyStore (Get-Content -Raw -Encoding UTF8 -LiteralPath $legacy | ConvertFrom-Json)
                $script:LegacyMigratedFrom = $legacy   # the window says so once it is up (TryhardSwitch.ps1 / Invoke-Tick)
                Write-Log INFO "Data migrated from $legacy"
            } catch { Write-Log ERROR "Migration failed: $($_.Exception.Message)"; $store = $null }
        }
    }
    if ($null -eq $store) { $store = New-DefaultStore }
    $script:Store = $store
    Save-Store
    Save-ProfileOk
}

# Atomic: written to .tmp and flushed to disk, then swapped in; the previous version stays as .bak.
function Save-Store {
    if ($script:StoreLocked) { Write-Log WARN 'Save skipped: data.json is locked and is left as it is'; return }
    try {
        $file = $script:App.DataFile
        # compact: ~6x smaller and faster than the indented form. Depth 12: the default store already nests 7 levels (preset >
        # crosshair > ...), and anything deeper than -Depth is silently saved as a type name and lost
        $json = ConvertTo-Json -InputObject $script:Store -Depth 12 -Compress
        # Nothing changed since the last save (Activate saves the same data several times): the file already holds exactly
        # this text, so the write + flush + swap is skipped. Only when the file on disk is still the one we wrote (same size
        # and time); anything else (restored, edited, deleted by another program) is written as always.
        $sv = $script:StoreSaved
        if ($sv -and $sv.Json -ceq $json) {
            $fi = New-Object IO.FileInfo $file
            if ($fi.Exists -and $fi.Length -eq $sv.Length -and $fi.LastWriteTimeUtc.Ticks -eq $sv.Ticks) {
                # the first identical save still brings data.json.bak up to the current version (as every save did before: the
                # copy to fall back on is never older than the last change); the following ones do nothing at all
                if (-not $sv.BakSynced) {
                    try {
                        $bt = "$file.bak.tmp"; [IO.File]::Copy($file, $bt, $true)
                        if ([IO.File]::Exists("$file.bak")) { [IO.File]::Replace($bt, "$file.bak", [NullString]::Value) } else { [IO.File]::Move($bt, "$file.bak") }
                        $sv.BakSynced = $true
                    } catch { try { [IO.File]::Delete("$file.bak.tmp") } catch { } }
                }
                return
            }
        }
        $script:StoreSaved = $null
        $tmp = "$file.tmp"
        $bytes = (New-Object Text.UTF8Encoding $false).GetBytes($json)
        $fs = New-Object IO.FileStream($tmp, [IO.FileMode]::Create, [IO.FileAccess]::Write, [IO.FileShare]::None)
        try { $fs.Write($bytes, 0, $bytes.Length); $fs.Flush($true) } finally { $fs.Dispose() }
        if (-not (Test-Path -LiteralPath $file)) { [IO.File]::Move($tmp, $file); Set-StoreSaved $json $bytes.Length $file; return }
        for ($i = 0; $i -lt 4; $i++) {
            try { [IO.File]::Replace($tmp, $file, "$file.bak", $true); Set-StoreSaved $json $bytes.Length $file; return } catch { Start-Sleep -Milliseconds 40 }
        }
        # volumes without ReplaceFile (some network / USB drives); a locked file fails here and stays untouched
        [IO.File]::Copy($file, "$file.bak", $true)
        Move-Item -LiteralPath $tmp -Destination $file -Force
    } catch { Write-Log ERROR "Save failed: $($_.Exception.Message)" }
}
# What Save-Store just wrote (text, size, last write time), to recognise an identical save.
function Set-StoreSaved([string]$Json, [int]$Length, [string]$File) {
    try { $fi = New-Object IO.FileInfo $File; $script:StoreSaved = [pscustomobject]@{ Json = $Json; Length = [long]$Length; Ticks = $fi.LastWriteTimeUtc.Ticks; BakSynced = $false } } catch { $script:StoreSaved = $null }
}

# --- Presets ---
function Get-Presets { @($script:Store.presets) }

function Save-Preset($Profile) {
    $script:Store.presets = @(@($script:Store.presets) | Where-Object { $_.name -ne $Profile.name }) + $Profile
    Save-Store
}

function Remove-Preset([string]$Name) {
    $before = @($script:Store.presets).Count
    $left = @(@($script:Store.presets) | Where-Object { $_.name -ne $Name })
    if ($left.Count -eq 0 -or $left.Count -eq $before) { return $false }   # the last preset stays
    $script:Store.presets = $left
    [void](Update-PresetRefs $Name '')
    Save-Store
    return $true
}

# Everything that names a preset: the game profiles, the Games list, lastPreset and 'Launch with my settings'.
function Get-PresetRefHolders {
    $s = $script:Store.settings
    foreach ($o in @(@($s.gameProfiles) + @($script:Store.games) + @($s.launchWith))) { if ($o -and $o.PSObject.Properties['preset']) { $o } }
}
# A preset was renamed ($New) or deleted ($New = ''). Called by every rename / delete path. $true when something changed.
function Update-PresetRefs([string]$Old, [string]$New = '') {
    if (-not $Old) { return $false }
    $ch = $false; $s = $script:Store.settings
    foreach ($o in @(Get-PresetRefHolders)) { if ([string]$o.preset -eq $Old) { $o.preset = $New; $ch = $true } }
    if ([string]$s.lastPreset -eq $Old) { $s.lastPreset = $New; $ch = $true }
    # a 'Load a preset' macro follows a rename (after a delete it says the preset is gone)
    if ($New -and $script:Store.PSObject.Properties['macros']) { foreach ($m in @($script:Store.macros)) { if ($m -and $m.action -eq 'preset' -and [string]$m.arg -eq $Old) { $m.arg = $New; $ch = $true } } }
    return $ch
}
# The preset list was replaced (backup): names that no longer exist are cleared.
function Repair-PresetRefs {
    $names = @(Get-Presets | ForEach-Object { [string]$_.name }); $s = $script:Store.settings
    foreach ($o in @(Get-PresetRefHolders)) { if ([string]$o.preset -and $names -notcontains [string]$o.preset) { $o.preset = '' } }
    if ([string]$s.lastPreset -and $names -notcontains [string]$s.lastPreset) { $s.lastPreset = '' }
}

function Get-UniquePresetName([string]$Name) {
    $n = $Name; $i = 2
    while (@($script:Store.presets) | Where-Object { $_.name -eq $n }) { $n = "$Name ($i)"; $i++ }
    return $n
}
