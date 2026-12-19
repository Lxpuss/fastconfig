# Product scope. 'v1' = the simple product: Home, the game page, the Presets editor, Settings and the Library (page key
# 'Modules', src\core\Modules.ps1: tools and modules). Everything else (Session, Games, History, Macros...) is hidden and
# does not run, but its code stays in the repo: set $script:ProductMode = 'full' to bring every page back.

$script:ProductMode = 'v1'

# Every page of the full build, in sidebar order, with the function that builds it (docs\REORG-PLAN.md 2.2).
# A page whose builder is not loaded yet (a later work package: PcCheck, Sensitivity, KeyPresets, Accounts, Sharing, Backup)
# is 'Coming soon' in the Library (Test-ModulePageReady, src\core\Modules.ps1): defining the function lights it up, no
# change here. Owner of each builder:
#   Presets      Build-PresetEditorPage  src\app\PresetEditorPage.ps1  (WP3)   Game        Build-GamePage      src\app\GamesPage.ps1 (WP5)
#   PcCheck      Build-PcCheckPage       src\app\PcCheckPage.ps1 (WP4)         Stats       Build-StatsPage     src\app\StatsPage.ps1 (WP4)
#   Sensitivity  Build-SensitivityPage   src\app\SensitivityPage.ps1 (WP8)     Sharing     Build-SharingPage   src\app\SharePage.ps1 (WP8)
#   KeyPresets   Build-KeyPresetsPage    src\app\AccountsPage.ps1 (WP5)        Accounts    Build-AccountsPage  src\app\AccountsPage.ps1 (WP5)
#   Backup       Build-BackupPage        src\app\BackupPage.ps1 (WP6)          Settings    Build-SettingsPage  src\app\SettingsPage.ps1 (WP6)
#   Optimization Build-PerfPage          legacy page until WP4 splits it (then 'Optimization' is an alias of Presets -Tab Boost)
$script:AllPages = [ordered]@{
    Home = 'Build-HomePage'; Presets = 'Build-PresetEditorPage'; Game = 'Build-GamePage'; OnScreen = 'Build-OnScreenPage'; PcBoost = 'Build-PcBoostPage'; CaptureList = 'Build-CaptureListPage'; Crosshair = 'Build-CrosshairPage'
    Overlays = 'Build-OverlaysPage'; Stats = 'Build-StatsPage'; Decor = 'Build-DecorPage'; NowPlaying = 'Build-NowPlayingPage'; Mic = 'Build-MicPage'; Clips = 'Build-ClipsPage'; Recording = 'Build-RecordingPage'; Screenshot = 'Build-ScreenshotPage'; AppVolume = 'Build-AppVolumePage';  Recap = 'Build-RecapPage'; Session = 'Build-SessionPage'; Optimization = 'Build-PerfPage'
    Launch = 'Build-LaunchPage'; PcCheck = 'Build-PcCheckPage'; NetDiag = 'Build-NetDiagPage'; Controller = 'Build-ControllerPage'; Sticks = 'Build-SticksPage'; Sensitivity = 'Build-SensitivityPage'
    KeyPresets = 'Build-KeyPresetsPage'; Accounts = 'Build-AccountsPage'; Sharing = 'Build-SharingPage'; Backup = 'Build-BackupPage'; ExtraTools = 'Build-ExtraToolsPage'
    Games = 'Build-GamesPage'; History = 'Build-HistoryPage'; Macros = 'Build-MacrosPage'; QuickMenu = 'Build-QuickMenuPage'; Modules = 'Build-ModulesPage'; Settings = 'Build-SettingsPage'
}

# Old page keys that open another page (Show-Page / Get-Page resolve them, src\app\MainWindow.ps1). An alias applies when
# its key is not a page of $script:AllPages, or its builder is not loaded (so 'Optimization' keeps its legacy page until
# WP4 retires Build-PerfPage). Tab = the tab the target page should open on: Pop-PendingPageTab.
$script:PageAliases = [ordered]@{
    Screen       = [pscustomobject]@{ Page = 'Presets'; Tab = 'Screen' }
    ModColours   = [pscustomobject]@{ Page = 'Presets'; Tab = 'Colours' }
    ModGfx       = [pscustomobject]@{ Page = 'Game'; Tab = 'Quality' }
    ModGfxPerf   = [pscustomobject]@{ Page = 'Game'; Tab = 'Images' }
    ModBoostCpu  = [pscustomobject]@{ Page = 'PcBoost'; Tab = 'boostcpu' }
    ModBoostWin  = [pscustomobject]@{ Page = 'PcBoost'; Tab = 'boostwin' }
    ModBoostNet  = [pscustomobject]@{ Page = 'PcBoost'; Tab = 'boostnet' }
    Optimization = [pscustomobject]@{ Page = 'PcBoost'; Tab = '' }
}
# Core pages: always allowed, never hearted (Presets is opened from Home, not from the sidebar).
$script:CorePages = @('Home', 'Settings', 'Modules', 'Presets', 'QuickMenu', 'OnScreen', 'PcBoost', 'CaptureList')   # i18n-ok
$script:PendingPageTab = $null   # @{ Page; Tab } set by Resolve-PageAlias -Remember, read once by the target page

# The page a key opens now: { Page; Tab } (Tab '' = the page's own default).
function Resolve-PageAlias([string]$Name, [switch]$Remember) {
    $r = [pscustomobject]@{ Page = $Name; Tab = '' }
    $a = $script:PageAliases[$Name]
    if ($a) {
        $own = $script:AllPages.Contains($Name) -and (Test-Path ('function:' + [string]$script:AllPages[$Name]))   # not Get-Command: a miss searches the PATH
        if (-not $own) { $r = [pscustomobject]@{ Page = [string]$a.Page; Tab = [string]$a.Tab } }
    }
    if (-not $script:FortnitePart -and @('Game', 'KeyPresets', 'Accounts') -contains $r.Page) { $r = [pscustomobject]@{ Page = 'Home'; Tab = '' } }   # i18n-ok (ids: pages of the Fortnite plugin)
    if ($Remember) { $script:PendingPageTab = if ($r.Tab) { [pscustomobject]@{ Page = $r.Page; Tab = $r.Tab } } else { $null } }
    return $r
}
# The tab an alias asked $Page to open on ('' = none); asked once, then forgotten.
function Pop-PendingPageTab([string]$Page) {
    $t = $script:PendingPageTab
    if (-not $t -or $t.Page -ne $Page) { return '' }
    $script:PendingPageTab = $null
    return [string]$t.Tab
}

function Test-FullProduct { $script:ProductMode -eq 'full' }

# Is a feature part of the product right now? (hidden features never run: no window, no timer, no hotkey)
function Test-Feature([string]$Name) {
    $s = if ($script:Store) { $script:Store.settings } else { $null }
    if (Test-V2Hidden $Name) { return $false }   # V1 scope: hidden V2 features never run (src\core\Paths.ps1)
    switch ($Name) {
        # modules (src\core\Modules.ps1, Modules page): a module in use (opened at least once, or on from before) may run
        # its background features, each behind its page's own switch; the sidebar heart plays no part.
        # 'perf' = Optimization or Stats (the stats overlay and the monitor live in the perf code): code that only needs
        # one of them can ask for 'optimization' or 'stats'.
        # Registry v4 (docs\REORG-PLAN.md): the 'optimization' and 'screen' modules are retired. The PC boost list is global
        # (each part runs only behind its own switch, idle cost zero) and the screen part belongs to every preset: both
        # features are always part of the product, so 'perf' is too.
        'overlays' { return ((Test-FullProduct) -or (Test-ModuleOnSafe 'overlays' 'extraOverlays')) }
        'crosshair' { return ((Test-FullProduct) -or (Test-ModuleOnSafe 'crosshair' 'extraCrosshair')) }
        'optimization' { return $true }
        'stats'    { return ((Test-FullProduct) -or (Test-ModuleOnSafe 'stats' 'extraPerf')) }
        'perf'     { return $true }
        'screen'   { return $true }
        'controller' { return ((Test-FullProduct) -or (Test-ModuleOnSafe 'controller' '')) }
        'decor'    { return ((Test-FullProduct) -or (Test-ModuleOnSafe 'decor' '')) }
        'mic'      { return ((Test-FullProduct) -or (Test-ModuleOnSafe 'mic' '')) }
        'nowplaying' { return ((Test-FullProduct) -or (Test-ModuleOnSafe 'nowplaying' '')) }
        'recap'    { return ((Test-FullProduct) -or (Test-ModuleOnSafe 'recap' '')) }
        'appvolume' { return ((Test-FullProduct) -or (Test-ModuleOnSafe 'appvolume' '')) }
        { $_ -in 'clips', 'screenrec', 'screenshot' } { return ((Test-FullProduct) -or (Test-ModuleOnSafe $Name '')) }
        'macros'   { return ((Test-FullProduct) -and $s -and [bool]$s.macrosEnabled) }
        { $_ -in 'session', 'games', 'history', 'presets', 'streamer', 'autodetect' } { return (Test-FullProduct) }
        default    { return $true }
    }
}

# Pages shown in the sidebar, in order.
function Get-NavPages {
    if (Test-FullProduct) {
        return @($script:AllPages.Keys | Where-Object { $_ -ne 'Macros' -or (Test-Feature 'macros') })
    }
    if (Test-Path Function:\Get-ModuleNavKeys) { return @(Get-ModuleNavKeys) }   # Home, game page, hearted tools, hearted modules, Library, Settings
    $p = @('Home')   # i18n-ok
    if (-not (Test-Path Function:\Test-GamePageWanted) -or (Test-GamePageWanted)) { $p += 'Game' }   # Fortnite only (src\core\Games.ps1)   # i18n-ok
    $p += 'Controller'   # i18n-ok
    if (Test-Feature 'crosshair') { $p += 'Crosshair' }   # i18n-ok
    if (Test-Feature 'overlays') { $p += 'Overlays' }   # i18n-ok
    return @($p + 'Settings')   # i18n-ok
}

# Module features with the old settings key as fallback (Modules.ps1 not loaded).
function Test-ModuleOnSafe([string]$Id, [string]$LegacyKey) {
    if (Test-Path Function:\Test-ModuleOn) { return [bool](Test-ModuleOn $Id) }
    if (-not $LegacyKey) { return $true }
    $s = if ($script:Store) { $script:Store.settings } else { $null }
    return [bool]($s -and [bool]$s.$LegacyKey)
}

# Can this page be open now? Core pages, legacy pages still built (Optimization until WP4), and pages of modules that can
# be opened (hearted or not, in use or not). An alias key answers for the page it opens.
function Test-PageAllowed([string]$Name) {
    if (Test-FullProduct) { return $true }
    $Name = (Resolve-PageAlias $Name).Page
    if ($script:CorePages -contains $Name) { return $true }
    if ($script:PageAliases.Contains($Name) -and $script:AllPages.Contains($Name)) { return $true }   # legacy page, its builder is loaded (else the alias answered)
    if (-not (Test-Path Function:\Get-ModuleCatalog)) { return (@(Get-NavPages) -contains $Name) }
    foreach ($m in @(Get-ModuleCatalog)) { if ($m.Page -eq $Name -and (Test-ModuleAvailable $m.Id)) { return $true } }
    return $false
}

# Settings added by the v1 product (older data files do not have them).
function Initialize-ProductSettings {
    $s = $script:Store.settings
    foreach ($k in @(@('extraOverlays', $true), @('extraCrosshair', $true), @('extraPerf', $false), @('uiRevision2', $false), @('overOnlyTryhard', $false), @('kbLayoutDone', $false))) {
        if ($null -eq $s.PSObject.Properties[$k[0]] -or $s.($k[0]) -isnot [bool]) { $s | Add-Member -NotePropertyName $k[0] -NotePropertyValue $k[1] -Force }
    }
    # one-time: the crosshair and the overlays come back as normal pages (older data had them switched off)
    if (-not $s.uiRevision2) { $s.extraOverlays = $true; $s.extraCrosshair = $true; $s.uiRevision2 = $true }
    # "Back to normal when the game closes" used to be switched off here once (autoSwitchV1). It is now on by default so an
    # automatic Activate never outlives the game (docs\REVIEW-usability-final.md P1-1, Initialize-AutoFollow in Games.ps1):
    # the flag is only recorded, the value is left alone.
    if (-not ($s.PSObject.Properties['autoSwitchV1'] -and $s.autoSwitchV1 -eq $true)) {
        $s | Add-Member -NotePropertyName autoSwitchV1 -NotePropertyValue $true -Force
    }
    if (Test-Path Function:\Initialize-Modules) { Initialize-Modules }   # once: Extra features -> modules (src\core\Modules.ps1)
}

# Keyboard layout of this PC (for the WASD overlay labels): 'azerty' (French / Belgian), 'qwertz' (German / Swiss...) or 'qwerty'.
function Get-PcKeyboardLayout {
    try {
        $l = [Windows.Forms.InputLanguage]::CurrentInputLanguage
        $n = "$($l.LayoutName) $($l.Culture.Name)"
        if ($n -match 'French|Fran|Belg|AZERTY|^fr-|\sfr-') { return 'azerty' }
        if ($n -match 'German|Deutsch|Swiss|Czech|Hungar|QWERTZ|\sde-|\scs-|\shu-') { return 'qwertz' }
    } catch { }
    return 'qwerty'
}

# Once: the overlays follow the PC's keyboard (an AZERTY PC shows Z Q S D, not W A S D).
function Initialize-KeyboardLayout {
    $s = $script:Store.settings
    if ($s.kbLayoutDone) { return }
    $lay = Get-PcKeyboardLayout
    if ($lay -ne 'qwerty') {
        foreach ($p in @($script:Cur) + @(Get-Presets)) { if ($p -and $p.over -and $p.over.layout -eq 'qwerty') { $p.over.layout = $lay } }
    }
    $s.kbLayoutDone = $true
    Save-Store
}

# The two presets shipped next to "Tryhard" (added once if missing; the user can rename / delete them).
$script:ShippedPresetNames = @('Tryhard', 'Performance', 'Balanced')   # i18n-ok: stored names (no preset built just to ask)
function New-ShippedPreset([string]$Name, [string]$BestRes = '') {   # one of them: building all three costs three presets
    switch ($Name) {
        'Tryhard' { return (Get-DefaultProfile $BestRes) }
        'Performance' { return (New-Profile -Name 'Performance' -Res '' -Bri 0 -Con 100 -Gam 100 -Gq 0 -G3d 100 -Gfps 0 -Gvs $false -Rend 'es31') }
        'Balanced' { return (New-Profile -Name 'Balanced' -Res '' -Bri 0 -Con 100 -Gam 100 -Gq 2 -G3d 100 -Gfps 0 -Gvs $false -Rend 'sm6') }
    }
}
function Get-ShippedPresets([string]$BestRes = '') {
    @($script:ShippedPresetNames | ForEach-Object { New-ShippedPreset $_ $BestRes })
}
function Initialize-ShippedPresets([string]$BestRes = '') {
    $s = $script:Store.settings
    if ($s.PSObject.Properties['shippedPresets'] -and $s.shippedPresets) { return }
    $have = @(Get-Presets | ForEach-Object { [string]$_.name })
    $add = @(Get-ShippedPresets $BestRes | Where-Object { $have -notcontains $_.name })
    $add = @($add | Where-Object { $_.name -ne 'Balanced' -or $have.Count -gt 0 })   # i18n-ok: a new install gets no filler preset
    if ($have.Count -gt 0) { $add = @($add | Where-Object { $_.name -ne 'Tryhard' }) }   # never re-create a Tryhard the user removed / renamed
    if ($add.Count) { $script:Store.presets = @(@($script:Store.presets) + $add) }
    $s | Add-Member -NotePropertyName shippedPresets -NotePropertyValue $true -Force
    Save-Store
}
