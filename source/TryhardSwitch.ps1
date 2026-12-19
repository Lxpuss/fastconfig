# FastConfig: entry point.
#   (sans option)  ouvre l'appli
#   -Reset         remet tout a la normale sans ouvrir de fenetre (bouton de secours)
#   -Shots <dossier>  enregistre une capture de chaque page puis quitte (pour verifier le design)
#   -Lang en|fr       force la langue de l'interface pour ce lancement (captures en francais : -Shots <dossier> -Lang fr)
#   -Silent           avec -Reset : aucune boite de message (desinstallation silencieuse)
param([switch]$Reset, [string]$Shots = '', [switch]$Minimized, [string]$Lang = '', [switch]$Silent)

# WinForms demande un thread STA : on se relance une fois si besoin.
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
    # Start-Process joins the list as is: every path is quoted here (a user name with a space)
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-WindowStyle', 'Hidden', '-File', ('"{0}"' -f $PSCommandPath))
    if ($Reset) { $a += '-Reset' }
    if ($Silent) { $a += '-Silent' }
    if ($Shots) { $a += @('-Shots', ('"{0}"' -f $Shots.TrimEnd('\'))) }
    if ($Minimized) { $a += '-Minimized' }
    if ($Lang) { $a += @('-Lang', $Lang) }
    Start-Process powershell.exe -ArgumentList $a -WindowStyle Hidden
    return
}

$ErrorActionPreference = 'Stop'
if ($Lang) { $env:TRYHARD_LANG = $Lang }   # language pin for this run (src\core\I18n.ps1 Resolve-UiLanguage)
$script:StartSw = [Diagnostics.Stopwatch]::StartNew()   # startup time (written to <Shots>\startup.txt)
$script:Root = $PSScriptRoot
# TRYHARD_PERF=<file>: start-up timings, "<phase> <ms since the process started>" per line (docs\PERF.md). Off otherwise.
$script:PerfT0 = if ($env:TRYHARD_PERF) { [Diagnostics.Process]::GetCurrentProcess().StartTime } else { $null }
function Write-PerfMark([string]$Name) { if ($script:PerfT0) { try { [IO.File]::AppendAllText($env:TRYHARD_PERF, ('{0} {1}{2}' -f $Name, [int]([DateTime]::Now - $script:PerfT0).TotalMilliseconds, "`r`n")) } catch { } } }
Write-PerfMark 'script'
# FastConfig.exe shows a loading cover while this loads (src\host\Host.cs): taken away before any box of ours.
function Close-LoadingCover { $c = [AppDomain]::CurrentDomain.GetData('FastConfig.Cover'); if ($c) { [AppDomain]::CurrentDomain.SetData('FastConfig.Cover', $null); $c.Invoke() } }
# Wave 2 start-up (docs\PERF-092.md): background runspaces PARSE the scripts below while this thread loads the first ones; the main thread
# only runs the (cheap) definitions of each ready ScriptBlock. Same code, same order, same scope. TRYHARD_NOPREPARSE=1 = plain dot-sourcing.
# Any failure (worker, parse error, missing file) falls back to the plain dot-source of that file (Get-PreParsedScript, src\core\Paths.ps1).
# What a dot-source takes: the pre-parsed ScriptBlock of that file, or its path (plain dot-source) when there is none. The file not yet claimed by a
# worker is parsed here; one a worker is parsing is waited for.
function Get-PreParsedScript([string]$Path) {
    $d = $script:PreAst
    if ($null -eq $d) { return $Path }
    try {
        $a = $null
        if ($script:PreClaims.TryAdd($Path, 1)) { $t = $null; $e = $null; $a = [Management.Automation.Language.Parser]::ParseFile($Path, [ref]$t, [ref]$e); if ($e.Count) { return $Path } }
        else {
            $sw = [Diagnostics.Stopwatch]::StartNew()
            while (-not $d.TryGetValue($Path, [ref]$a)) { if ($sw.ElapsedMilliseconds -gt 20000) { return $Path }; [Threading.Thread]::Sleep(1) }
            if ($a -isnot [Management.Automation.Language.ScriptBlockAst]) { return $Path }
        }
        $script:PreHit++; return $a.GetScriptBlock()
    } catch { return $Path }
}
function Stop-PreParse { Write-PerfMark "waited-$($script:PreWait)"; Write-PerfMark "prehits-$($script:PreHit)"; foreach ($w in @($script:PreWorkers)) { try { $w.Ps.Stop(); $w.Ps.Dispose() } catch { } }; $script:PreWorkers = @(); $script:PreAst = $null }
if (-not $env:TRYHARD_NOPREPARSE) {
    try {
        $script:PreWait = 0; $script:PreHit = 0; $script:PreAst = New-Object 'Collections.Concurrent.ConcurrentDictionary[string,object]'; $script:PreClaims = New-Object 'Collections.Concurrent.ConcurrentDictionary[string,int]'
        $pre = New-Object Collections.Generic.List[string]
        foreach ($n in 'core\Paths', 'core\I18n', 'core\Logger', 'core\Profile', 'core\Overlays', 'core\Decor', 'core\NowPlaying', 'core\Captures', 'core\Recap', 'core\AppVolume', 'core\Startup', 'core\Storage', 'core\NetChoice', 'core\Games', 'core\Modules', 'core\IniFile', 'core\FortniteRestore', 'core\ScreenMode', 'core\TryhardService', 'core\CrossLib', 'core\Share', 'core\CrossExtras', 'core\Macros', 'core\Performance', 'core\Optimize', 'core\Boost', 'core\BoostModules', 'core\SplitModules', 'core\Session', 'core\GameProfiles', 'core\History', 'core\Recovery', 'core\PadDrift', 'core\DriftFix', 'core\Backup', 'core\Rainbow', 'core\Sensitivity', 'core\Support', 'app\Product', 'app\UiKit', 'app\Actions', 'app\MainWindow', 'app\Theme', 'app\Pages', 'app\SettingsPage', 'app\BackupPage', 'app\PresetEditorPage', 'app\PcCheckPage', 'app\SensitivityPage', 'app\CrosshairPage', 'app\OverlaysPage', 'app\OverlayEditorPage', 'app\SharePage', 'app\CrossExtrasPage', 'app\DecorPage', 'app\NowPlayingPage', 'app\CapturePages', 'app\RecapPage', 'app\RulesWarning', 'app\NetPage', 'app\MicPage', 'app\NetDiagPage', 'app\MacrosPage', 'app\PerfPage', 'app\StatsPage', 'app\OptimizePage', 'app\BoostPage', 'app\BoostModulePage', 'app\SplitModulePage', 'app\PluginsUi', 'app\ControllerPage', 'app\SticksPage', 'app\ExtraToolsPage', 'app\QuickMenu', 'app\QuickMenuPage', 'app\Hotkeys', 'app\SessionPage', 'app\GamesPage', 'app\HistoryPage', 'app\Streamer', 'app\FirstRun', 'app\Onboarding', 'app\GameSafety', 'app\ModulesPage', 'app\StartupSettings', 'app\LaunchPage', 'app\Updater', 'app\Support') {
            $pre.Add($script:Root + "\src\" + $n + ".ps1")   # a file that does not exist: the worker records a failure, the load falls back to the plain dot-source
        }
        $script:PreWorkers = @(1..2 | ForEach-Object {
                $wi = $_; $ps = [powershell]::Create()
                [void]$ps.AddScript({ param($list, $claims, $done, $warm)
                        # warm-up of what the main thread uses next (first use costs 200+ ms: JSON serializer assembly, JIT), on this thread instead
                        if ($warm) { try { [void](ConvertTo-Json -InputObject (ConvertFrom-Json '{"a":[1,{"b":"c"}]}') -Depth 4 -Compress) } catch { } }
                        foreach ($p in $list) {
                            if (-not $claims.TryAdd($p, 1)) { continue }
                            try { $t = $null; $e = $null; $a = [Management.Automation.Language.Parser]::ParseFile($p, [ref]$t, [ref]$e); $done[$p] = $(if ($e.Count -eq 0) { $a } else { $false }) } catch { $done[$p] = $false }
                        } }).AddArgument($pre.ToArray()).AddArgument($script:PreClaims).AddArgument($script:PreAst).AddArgument($wi -eq 2)
                [pscustomobject]@{ Ps = $ps; Async = $ps.BeginInvoke() }
            })
    } catch { $script:PreAst = $null }
}
Write-PerfMark 'prestart'
foreach ($f in 'Paths', 'Logger', 'Profile', 'Overlays', 'Decor', 'NowPlaying', 'Captures', 'Recap', 'AppVolume', 'Startup', 'Storage', 'NetChoice', 'Games', 'Modules', 'IniFile', 'FortniteRestore', 'ScreenMode', 'TryhardService', 'CrossLib', 'Share', 'CrossExtras', 'Macros', 'Performance', 'Optimize', 'Boost', 'BoostModules', 'SplitModules', 'Session', 'GameProfiles', 'History', 'Recovery', 'PadDrift', 'DriftFix', 'Backup', 'Rainbow') {
    . (Get-PreParsedScript (Join-Path $script:Root "src\core\$f.ps1"))
}
foreach ($p in @(Get-V2Files 'core')) { . $p }   # V2 features (src\v2, not shipped): only with TRYHARD_V2=1, src\core\Paths.ps1
foreach ($f in 'Sensitivity', 'Support') { $p = Join-Path $script:Root "src\core\$f.ps1"; if (Test-Path -LiteralPath $p) { . $p } }   # files of later work packages (docs\REORG-PLAN.md): loaded once they exist
. (Join-Path $script:Root 'src\native\Loader.ps1')
Write-PerfMark 'core'
Import-Native
Write-PerfMark 'dll'
[Th]::LoadFonts((Join-Path $script:Root 'assets\fonts'))
[Th]::LoadBrand((Join-Path $script:Root 'assets\brand'))   # title bar wordmark (tools\Make-Brand.ps1)
Write-PerfMark 'fonts'
# -Reset: a running FastConfig goes first (it would write its state back over the reset), before data.json is read.
$stopped = if ($Reset) { Stop-RunningApp } else { 'none' }
Import-Store
Write-PerfMark 'store'
# Language table (lang\<lang>\*.json) before any text is shown, the MessageBoxes below included. Tx comes with Paths.ps1.
$script:I18nInfo = Initialize-I18n
if ($Shots -and ('L' -as [type])) { [L]::Record = $true }   # -Shots: texts with no translation are listed in <Shots>\i18n-missing.txt

if ($Reset) {
    if ($script:Store.working) { $script:Cur = ConvertTo-Profile $script:Store.working; $script:Store.working = $script:Cur }
    Reset-Screen
    if (Get-Command Reset-RendererChoice -ErrorAction SilentlyContinue) { Reset-RendererChoice }   # the original rendering mode goes back too
    $r = Invoke-Deactivate @{}
    $pr = Stop-PerfSession   # notifications et plan d'alimentation d'origine
    foreach ($m in $pr.Messages) { $r.Messages.Add($m) }
    Set-ModuleSettingList 'alwaysOn' @()   # emergency reset: nothing stays on
    Clear-ActivateMemo   # what Activate had switched on (crosshair, overlays, boost) goes off too
    if ($stopped -eq 'closed' -or $stopped -eq 'stopped') { $r.Messages.Add((Tx 'FastConfig was closed.')) }
    elseif ($stopped -eq 'running') { $r.Messages.Add((Tx 'FastConfig is still running: quit it from its icon near the clock, then run the reset again.')) }
    if ($script:StoreLocked) { $r.Messages.Add((Tx 'Your saved data is locked by another program: run the reset again in a moment.')) }
    Write-Log INFO "Command-line reset (app: $stopped): $($r.Messages -join ' | ')"
    if ($Silent) { return }
    Add-Type -AssemblyName System.Windows.Forms
    [void][Windows.Forms.MessageBox]::Show($(if ($script:FortnitePart) { Tx 'Screen, image and Fortnite graphics are back to normal.' } else { Tx 'Screen and image are back to normal.' }) + "`n`n" + ($r.Messages -join "`n"), 'FastConfig', 'OK', 'Information')
    return
}

Write-PerfMark 'store-i18n'
# Une seule fenetre a la fois
$created = $false
$mutex = New-Object Threading.Mutex($true, "Local\TryhardSwitch.SingleInstance$(if ($env:TRYHARD_DATA) { '.test.' + ($env:TRYHARD_DATA.ToLowerInvariant().GetHashCode() -band 0x7fffffff) })", [ref]$created)   # i18n-ok
if (-not $created -and -not $Shots) {
    if (-not $Minimized -and [ShowSignal]::Ask((Get-ShowSignalName), 15000)) { return }   # the running window comes to the front
    Add-Type -AssemblyName System.Windows.Forms
    [void][Windows.Forms.MessageBox]::Show((Tx 'FastConfig is already running (check the notification area near the clock).'), 'FastConfig', 'OK', 'Information')
    return
}
# data.json held by another program: nothing is started on a copy (changes could not be saved)
while ($script:StoreLocked -and -not $Shots) {
    Add-Type -AssemblyName System.Windows.Forms
    Close-LoadingCover
    $again = [Windows.Forms.MessageBox]::Show((Tx 'Another program is holding your saved FastConfig data. Close it (backup or antivirus scan), then press Retry.'), 'FastConfig', 'RetryCancel', 'Warning')
    if ($again -ne 'Retry') { return }
    Import-Store
}
Sync-NetGate   # the internet choice: closed until here (src\core\NetChoice.ps1)

foreach ($f in 'Product', 'UiKit', 'Actions', 'MainWindow', 'Pages', 'SettingsPage', 'BackupPage', 'PresetEditorPage', 'PcCheckPage', 'SensitivityPage', 'CrosshairPage', 'OverlaysPage', 'OverlayEditorPage', 'SharePage', 'CrossExtrasPage', 'DecorPage', 'NowPlayingPage', 'CapturePages', 'AppVolumePage', 'RecapPage', 'RulesWarning', 'NetPage', 'MicPage', 'NetDiagPage', 'MacrosPage', 'PerfPage', 'StatsPage', 'OptimizePage', 'BoostPage', 'BoostModulePage', 'SplitModulePage', 'PluginsUi', 'ControllerPage', 'SticksPage', 'ExtraToolsPage', 'QuickMenu', 'QuickMenuPage', 'Hotkeys', 'SessionPage', 'GamesPage', 'HistoryPage', 'Streamer', 'FirstRun', 'ModulesPage', 'StartupSettings', 'LaunchPage', 'Updater', 'Support') {
    $p = Join-Path $script:Root "src\app\$f.ps1"
    if (Test-Path -LiteralPath $p) { . (Get-PreParsedScript $p) }
}
foreach ($p in @(Get-V2Files 'app')) { . $p }
Stop-PreParse
[Windows.Forms.Application]::EnableVisualStyles()
Write-PerfMark 'app-scripts'

try {
    Initialize-ProductSettings
    if (Get-Command Sync-DriftFix -ErrorAction SilentlyContinue) { Sync-DriftFix }   # drift counter for the stick-follow crosshair (src\core\DriftFix.ps1)
    Initialize-GameProfiles   # once: the single-game setup becomes the Fortnite profile (src\core\Games.ps1)
    if (-not $Shots) { Initialize-PluginChoices }   # once: a setup that used Fortnite before it was a plugin wants it (src\core\Plugins.ps1)
    # Shipped presets (once): Tryhard (best stretched resolution of the driver), Performance, Balanced.
    Initialize-ShippedPresets $(if ($script:Store.settings.PSObject.Properties['shippedPresets'] -and $script:Store.settings.shippedPresets) { '' } else { Get-BestStretchResolution (Get-StretchCandidates) })   # the mode list (EnumDisplaySettings + sort, about 300 ms) only when presets are still to be made
    if (@(Get-Presets).Count -eq 0) { Save-Preset (Get-DefaultProfile (Get-BestStretchResolution (Get-StretchCandidates))) }
    Initialize-ReorgSettings   # once: old global values copied into the per-game / per-preset keys (src\core\Storage.ps1)
    $script:Cur = if ($script:Store.working) { ConvertTo-Profile $script:Store.working } else { ConvertTo-Profile (@(Get-Presets)[0]) }
    Initialize-KeyboardLayout   # once: an AZERTY PC gets Z Q S D on the WASD overlay

    # Crash recovery: the "running" marker is still there and Tryhard left changes behind -> ask (never automatic).
    $kept = $false
    if (-not $Shots) {
        if (Test-RecoveryNeeded) { Close-LoadingCover; $kept = -not (Invoke-StartupRecovery) }
        Set-RunMarker
    }
    # Nothing is applied on startup. If the "on" state lingered but the screen is already normal, clear it
    # (unless the user just chose to keep Tryhard mode after a crash).
    if (-not $kept) { [void](Repair-ActiveState $script:Cur) }
    # In-game resolution left stretched (restore queued while the game ran, crash, older version): restored now if the
    # game is closed (first tick, after a short settle), otherwise the hidden watcher does it when the game closes.
    try { [void](Resolve-LeftoverGfx) } catch { Write-Log WARN "Startup restore: $($_.Exception.Message)" }
    # Optimiseur de session : si un plantage a laisse des reglages modifies alors que le mode n'est plus actif, on les restaure.
    if ((Test-PerfSnapshot) -and -not $script:Store.state.active) { [void](Stop-PerfSession) }

    # the look: older data (White accent, no lookV1) moves to the lime accent once; then the theme colours, then the accent
    $st0 = $script:Store.settings
    if (-not $st0.PSObject.Properties['lookV1'] -or -not $st0.lookV1) { if ([string]$st0.accent -eq 'White' -or -not $st0.accent) { $st0 | Add-Member -NotePropertyName accent -NotePropertyValue 'Lime' -Force }; $st0 | Add-Member -NotePropertyName lookV1 -NotePropertyValue $true -Force }
    [Th]::ApplyTheme(([string]$st0.theme -eq 'light' -or $env:TRYHARD_THEME -eq 'light'))   # TRYHARD_THEME: screenshots of the light theme
    Set-AppColours
    Set-AppAccent $script:Store.settings.accent
    Initialize-DeferredSave
    [Intro]::SplashFile = Join-Path $script:App.DataDir 'splash.txt'   # colours of the loading cover, next start
    if (-not $Shots -and ('UiWatch' -as [type])) { [UiWatch]::Start($script:App.LogFile) }   # UI stalls and tick exceptions go to app.log (UiWatch.cs)
    $script:Headless = [bool]$Shots   # -Shots: off-screen window, never activated, no tray icon (safe while a game runs)
[ScreenFade]::Enabled = -not $script:Headless   # fade over resolution changes (Settings > Transition)
[Intro]::Enabled = -not $script:Headless   # open / close / first-run animations (src\ui\Intro.cs): the real app only
if (-not $script:Headless) { [ScreenPic]::Allowed = $true }   # previews show the user's screen (memory only); never in screenshots
    Write-PerfMark 'init'
    # The crosshair thumbnail of the Home row (about 0.1 s: JSON key, CrossDoc, drawing) is made right after the window is up (Update-HomePreviews). Not for -Shots.
    $script:DeferHomeCross = -not $script:Headless
    Build-MainWindow          # only Home is built here; the other pages are built when first opened
    Write-PerfMark 'window-built'
    $u = $script:UI
    Refresh-PresetList
    $script:FnWas = Test-FortniteRunning
    if (-not $Shots) { try { [void](Update-SafetyState (Get-RunningProcessNames)) } catch { Write-Log WARN "Game safety at start: $($_.Exception.Message)" } }   # a protected game already running: nothing blocked is ever shown
    Sync-UiFromProfile        # also shows the input overlays that are switched on
    Write-PerfMark 'synced'
    if (-not $Shots -and -not $script:Store.state.active) { [void](Stop-ScreenModules) }   # Normal = nothing on screen; the set comes back with Activate
    if (-not $Shots -and @(Get-AlwaysOnIds).Count) { Sync-AlwaysOn; Update-CrossAuto -Force }   # 'On all the time'
    if ((Test-Feature 'decor') -and (Get-Command Update-DecorWindows -ErrorAction SilentlyContinue)) { Update-DecorWindows }
    if (Test-Path Function:\Update-MicOverlay) { Update-MicOverlay }   # Microphone: monitor + overlay only while the module is Active (src\core\MicState.ps1)
    if (-not $Shots) { Enable-StartupWatcherControl }   # only the real app starts / stops the game watcher
    if (-not $Shots) { Start-EmergencyResetListener }   # "Emergency reset" asks this instance to go back to normal and quit
    if ($script:Store.state.active -and $script:Cur.mCross) { Show-Crosshair }
    # The rest does not change what the window shows when it opens: it runs after the opening animation, one step per timer
    # tick, so the window is there sooner (docs\PERF.md). All at once for -Shots and for a start in the tray.
    $script:LateStart = New-Object 'Collections.Generic.Queue[scriptblock]'
    foreach ($step in @(
            { if (Get-Command Update-NowPlaying -ErrorAction SilentlyContinue) { Update-NowPlaying } }   # Now playing: reader + card only while the module is Active (src\core\NowPlaying.ps1)
            { if (Get-Command Update-Capture -ErrorAction SilentlyContinue) { try { Update-Capture } catch { Write-Log WARN "Capture: $($_.Exception.Message)" } } }   # Clips: the replay buffer runs again when it was left on (src\core\Captures.ps1)
            { if (-not $script:Headless -and (Get-Command Sync-StartupEntry -ErrorAction SilentlyContinue)) { try { [void](Sync-StartupEntry) } catch { Write-Log WARN "Startup entry: $($_.Exception.Message)" } } }   # src\core\Startup.ps1
            { if (-not $script:Headless -and -not (Update-HotkeyRegistration)) { Show-Toast (Tx 'Could not register the hotkey') 2 } }   # -Shots: no global hotkey
            { if ((Test-Feature 'macros') -and (Get-Command Start-Macros -ErrorAction SilentlyContinue)) { $mf = Start-Macros; if (@($mf).Count) { Show-Toast (Tx 'Macros: could not register shortcut ({0})' (@($mf) -join ', ')) 2 }; Update-MacroStatus } }
            { if ((Test-Feature 'perf') -and (Get-Command Update-PerfUi -ErrorAction SilentlyContinue)) { Update-PerfUi } }
            { Initialize-QuickMenu }
            { if (-not $script:Headless -and (Test-Path Function:\Start-PluginAutoInstall)) { try { Start-PluginAutoInstall } catch { Write-Log WARN "Plugin install: $($_.Exception.Message)" } } }   # a plugin the player has is missing or old (after an update): downloaded, src\app\PluginsUi.ps1
            { if (-not $script:Headless -and (Test-Path Function:\Start-UpdateCheck)) { try { Start-UpdateCheck } catch { } } }   # update check at every start: background, silent, installs by itself when safe; inactive without a real URL (src\app\Updater.ps1)
            { if (-not $script:Headless -and (Test-Path Function:\Start-SupportSchedule)) { try { Start-SupportSchedule } catch { Write-Log WARN "Support reminder: $($_.Exception.Message)" } } }   # quiet 'Support FastConfig' reminder: 3rd start, then every 7 days, never in a game or while Active; inactive without a real URL (src/app/Support.ps1)
            { $script:UI.Tick.Start(); $script:UI.Slice.Start(); Write-PerfMark 'started' }
        )) { $script:LateStart.Enqueue($step) }
    if ($Shots -or $Minimized) { while ($script:LateStart.Count) { & $script:LateStart.Dequeue() } }
    if (-not $Shots) { Show-FirstRunIfNeeded }   # "Which games do you play?" once, src\app\FirstRun.ps1

    if ($Shots) {
        New-Item -ItemType Directory -Force -Path $Shots | Out-Null
        $script:Form.Show(); [Windows.Forms.Application]::DoEvents()   # HeadlessForm: off-screen, not activated
        [IO.File]::WriteAllText((Join-Path $Shots 'startup.txt'), [string]$script:StartSw.ElapsedMilliseconds)
        foreach ($n in @(Get-NavPages) + @('ModGfx', 'ModGfxPerf', 'ModColours', 'ModBoostCpu', 'ModBoostWin', 'ModBoostNet', 'Decor', 'Presets', 'Overlays', 'Stats', 'NowPlaying', 'Mic', 'Clips', 'Recording', 'Screenshot', 'AppVolume', 'Recap', 'NetDiag', 'ExtraTools', 'Sticks', 'Launch', 'Optimization', 'Crosshair', 'Controller', 'PcCheck', 'Sensitivity', 'KeyPresets', 'Accounts', 'Sharing', 'Backup' | Where-Object { @(Get-NavPages) -notcontains $_ -and $script:AllPages[$_] -and (Get-Command ([string]$script:AllPages[$_]) -ErrorAction SilentlyContinue) })) {   # i18n-ok
            $sw1 = [Diagnostics.Stopwatch]::StartNew(); Show-Page $n; [Windows.Forms.Application]::DoEvents(); $first = $sw1.ElapsedMilliseconds   # first open = build + show (pages are built lazily)
            Show-Page 'Home'; $sw1.Restart(); Show-Page $n; [Windows.Forms.Application]::DoEvents(); $again = $sw1.ElapsedMilliseconds   # next open = cached page
            Add-Content -Path (Join-Path $Shots 'pagetimes.txt') -Value ('{0,-14} first {1,5} ms   again {2,4} ms' -f $n, $first, $again)   # i18n-ok
            Update-Ui; [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 250; [Windows.Forms.Application]::DoEvents()
            Save-FormShot $Shots $n   # the sidebar floats over the page: drawn again on top (src\app\FirstRun.ps1)
        }
        # the Game page has no tabs any more: its Keys and Accounts pages are shot in the loop above (KeyPresets, Accounts)
        foreach ($fn in 'Save-HomeShots', 'Save-QuickMenuShot', 'Save-SessionShot', 'Save-ColorFxShots', 'Save-StatsShot', 'Save-ControllerShots', 'Save-OptimizeShots', 'Save-GamesShots', 'Save-ModulesShots', 'Save-WaveCShots', 'Save-DecorShots', 'Save-NowPlayingShots', 'Save-MicShots', 'Save-NetDiagShots','Save-CrossShots', 'Save-OverlayEditorShots', 'Save-LaunchShots', 'Save-RecapShots', 'Save-RulesShots', 'Save-NetShots', 'Save-FitShots') { if (Get-Command $fn -ErrorAction SilentlyContinue) { try { & $fn $Shots } catch { Write-Log WARN "$fn : $($_.Exception.Message)" } } }
        # fr shot run (-Shots <dir> -Lang fr): what still shows English (lookups that found no entry)
        if ('L' -as [type]) { [IO.File]::WriteAllLines((Join-Path $Shots 'i18n-missing.txt'), [string[]](@("language $([L]::Lang) ($($script:I18nInfo.Source)), $([L]::Count) entries") + @([L]::MissingKeys())), (New-Object Text.UTF8Encoding $true)) }   # i18n-ok
        $script:Quitting = $true; $u.Tray.Visible = $false; $script:Form.Close()
        return
    }
    if ($Minimized) {   # lancement avec Windows : on demarre dans la zone de notification, sans rien appliquer
        $script:Form.Opacity = 0
        $script:Form.Add_Shown({ $script:Form.Hide(); $script:Form.Opacity = 1 })
    }
    if ($Minimized) { Close-LoadingCover } else { [Intro]::Prepare($script:Form); $script:Form.Add_Shown({ [Intro]::Launch($script:Form) }) }   # the opening animation (docs\looks\animations-choisies.html)
    if (-not $Minimized) {   # the late start work: when the opening is over (a click skips it), 4 s at the latest
        [Intro]::WhenOpened = [Action] { Write-PerfMark 'opened'; Start-LateStart }
        $script:Form.Add_Shown({ $t = New-Object Windows.Forms.Timer; $t.Interval = 4000; $t.Add_Tick({ $this.Dispose(); Start-LateStart }); $t.Start() })
    }
    $script:Form.Add_Shown({ $t = New-Object Windows.Forms.Timer; $t.Interval = 150; $t.Add_Tick({ $this.Dispose(); $script:DeferHomeCross = $false; try { Update-HomePreviews } catch { Write-Log WARN "Home preview: $($_.Exception.Message)" } }); $t.Start() })   # 150 ms after the window is up: the crosshair thumbnail of Home (the first paint comes first)
    $script:Form.Add_Shown({ Start-ShowRequestListener })   # after the handler of -Minimized above: a second launch shows the window
    if (Test-Path Function:\Register-RulesWarning) { Register-RulesWarning }   # the 'use it with care' dialog, when the window is first seen (src\app\RulesWarning.ps1)
    if ($script:PerfT0) {
        Write-PerfMark 'ready'
        # shown = the window handle is on screen; idle = the first time the message loop has nothing left to do (clicks answer)
        $script:Form.Add_Shown({ Write-PerfMark 'shown'; [void]$script:Form.BeginInvoke([Action]{ Write-PerfMark 'first-idle' }) })
    }
    [Windows.Forms.Application]::Run($script:Form)
    [ScreenFade]::Wait()   # quitting while Active: the fade back finishes before the process ends
    Write-PerfMark 'closed'
} catch {
    Write-Log ERROR "Crash: $($_.Exception.ToString())"
    Close-LoadingCover
    Add-Type -AssemblyName System.Windows.Forms
    if (Get-Command Close-AllOverlayWindows -ErrorAction SilentlyContinue) { try { [void](Close-AllOverlayWindows) } catch { } }   # no overlay left behind the error box
    [void][Windows.Forms.MessageBox]::Show((Tx "Error:{0}`n`nDetails in: {1}" $_.Exception.Message $script:App.LogFile), 'FastConfig', 'OK', 'Error')
} finally {
    if ($mutex) { try { $mutex.ReleaseMutex() } catch { }; $mutex.Dispose() }   # gone at once: the emergency reset waits for it
}
