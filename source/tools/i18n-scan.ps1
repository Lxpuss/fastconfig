# i18n scanner (docs\I18N-PLAN.md section 2, rules: docs\I18N-WORKERS.md). Read only: never changes a file.
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\i18n-scan.ps1                summary per package
#   ... -Package I2                  unwrapped user-visible literals of I2's files (file:line: text) = the work list
#   ... -File src\app\Pages.ps1      the same for some files
#   ... -Missing [-Lang fr]          static keys (Tx / Txn / L.T / L.F / L.N literals, "i18n: keys" lines) with no entry
#   ... -Orphans                     entries that no code uses as a static key (warning: dynamic keys show here too)
#   ... -Keys [-Package I2]          the static keys with file:line and kind (text | button | segment)
# Dot-source (. tools\i18n-scan.ps1) to get the functions only (tests\I18nTests.ps1).
# What counts as user-visible (same rule as the plan's inventory): a string literal with 2+ letters and a space, or one
# word starting Xx; minus Verb-Noun names, paths, file names, ids (camelCase, PascalCase, lower_case, CAPS), URLs, regexes,
# registry paths, font names, command-line switches, and anything on a line with Write-Log / Write-Host / throw /
# Debug. / Log( / DllImport, compared with -eq/-match/==, used as a switch / case label, hashtable key, index or
# attribute. Markers at the end of a line: "# i18n-ok" / "/*i18n-ok*/" (not visible, skip the line), "# i18n: keys" /
# "// i18n: keys" (the literals of the line are keys drawn later through Tx / L.T: add them to the key list), optionally
# "# i18n: keys#ctx" (keys with a context).
param([string]$Package = '', [string[]]$File = @(), [switch]$Missing, [switch]$Orphans, [switch]$Keys, [string]$Lang = 'fr')

$script:I18nScanRoot = Split-Path $PSScriptRoot -Parent

# ---------- packages (docs\I18N-PLAN.md section 4; file paths relative to the project folder) ----------
# Enforce: I18nTests check 3 (no unwrapped text) applies to a package once its fragment file exists (lang\fr\<Fragment>).
# Pages: page keys built by the runtime check of I18nTests (raw English, overflow) once the package's fragment exists.
function Get-I18nPackages {
    $p = { param($Id, $Fragment, [string[]]$Files, [string[]]$Pages = @(), [bool]$V1 = $true) [pscustomobject]@{ Id = $Id; Fragment = $Fragment; Files = $Files; Pages = $Pages; V1 = $V1 } }
    @(
        (& $p 'I0' 'common.json' @('TryhardSwitch.ps1', 'src\core\I18n.ps1', 'src\ui\I18n.cs', 'src\core\Modules.ps1', 'src\core\Storage.ps1', 'src\app\Product.ps1', 'src\core\Paths.ps1', 'src\core\IniFile.ps1', 'src\core\Logger.ps1', 'src\native\Loader.ps1', 'src\app\UiKit.ps1',
            'src\native\Display.cs', 'src\native\Vibrance.cs', 'src\native\Hotkey.cs', 'src\native\Keys.cs', 'src\native\Boost.cs', 'src\core\Rainbow.ps1', 'src\core\Session.ps1', 'src\app\FpsHelper.ps1'))
        (& $p 'I1' 'shell.json' @('src\app\MainWindow.ps1', 'src\app\ModulesPage.ps1', 'src\app\PluginsUi.ps1', 'src\core\Plugins.ps1', 'src\core\PluginCatalog.ps1', 'src\core\PluginStubs.ps1', 'src\ui\ModuleViews.cs', 'src\app\QuickMenu.ps1', 'src\ui\QuickMenu.cs', 'src\ui\Controls.cs', 'src\ui\Extras.cs', 'src\ui\UiWatch.cs', 'src\ui\Glass.cs', 'src\ui\Segmented.cs', 'src\ui\RichList.cs') @('Modules'))
        (& $p 'I2' 'home.json' @('src\app\Pages.ps1', 'src\ui\HomeViews.cs', 'src\app\Actions.ps1', 'src\core\TryhardService.ps1', 'plugins\fortnite\core\FortniteService.ps1', 'plugins\fortnite\core\Part.ps1', 'src\core\Recovery.ps1', 'src\app\RestoreWatcher.ps1') @('Home'))
        (& $p 'I3' 'presets.json' @('src\app\PresetEditorPage.ps1', 'src\core\Profile.ps1', 'src\core\FortniteRestore.ps1', 'plugins\fortnite\core\FortniteGfx.ps1', 'plugins\fortnite\app\GraphicsPanel.ps1', 'src\core\ScreenMode.ps1', 'src\core\History.ps1', 'src\ui\ColorFx.cs') @('Presets'))
        (& $p 'I4' 'optim.json' @('src\app\PerfPage.ps1', 'src\app\BoostPage.ps1', 'src\app\OptimizePage.ps1', 'src\app\StatsPage.ps1', 'src\v2\app\PcCheckPage.ps1', 'src\core\Boost.ps1', 'src\core\BoostModules.ps1', 'src\app\BoostModulePage.ps1', 'src\core\Optimize.ps1', 'src\core\Performance.ps1', 'src\ui\Monitor.cs', 'src\native\FpsEtw.cs', 'src\native\PerfSampler.cs', 'src\ui\OptimizeViews.cs') @('Stats', 'PcCheck', 'Optimization'))
        (& $p 'I5' 'game.json' @('src\app\GamesPage.ps1', 'src\app\LaunchPage.ps1', 'plugins\fortnite\app\AccountsPage.ps1', 'plugins\fortnite\app\FortnitePage.ps1', 'src\core\Games.ps1', 'src\core\GameProfiles.ps1', 'plugins\fortnite\core\Accounts.ps1', 'plugins\fortnite\core\FortniteKeys.ps1') @('Game', 'Launch', 'KeyPresets'))
        (& $p 'I6' 'settings.json' @('src\app\SettingsPage.ps1', 'src\app\StartupSettings.ps1', 'src\app\StartupWatcher.ps1', 'src\core\Startup.ps1', 'src\app\Hotkeys.ps1', 'src\app\Streamer.ps1', 'src\app\FirstRun.ps1', 'plugins\fortnite\app\FirstRunSteps.ps1', 'src\app\BackupPage.ps1', 'src\core\Backup.ps1', 'src\ui\CaptureGuard.cs') @('Settings', 'Backup'))
        (& $p 'I7a' 'crosshair.json' @('src\ui\CrossStudio.cs', 'src\app\CrosshairPage.ps1', 'src\app\CrossExtrasPage.ps1', 'src\core\CrossLib.ps1', 'plugins\fortnite\core\FortniteSettings.ps1', 'src\core\CrossExtras.ps1', 'src\ui\CrossLive.cs', 'src\ui\ReticleCal.cs') @('Crosshair'))
        (& $p 'I7b-1' 'overlays.json' @('src\app\OverlaysPage.ps1', 'src\app\OverlayEditorPage.ps1', 'src\core\Overlays.ps1', 'src\ui\InputOverlay.cs', 'src\ui\OverlayEditor.cs', 'src\ui\OverlayHost.cs') @('Overlays'))
        (& $p 'I7b-2' 'modules.json' @('src\app\DecorPage.ps1', 'src\app\NowPlayingPage.ps1', 'src\v2\app\MicPage.ps1', 'src\core\Decor.ps1', 'src\v2\core\MicState.ps1', 'src\core\NowPlaying.ps1', 'src\ui\DecorOverlay.cs', 'src\ui\NowPlayingOverlay.cs', 'src\v2\ui\MicOverlay.cs', 'src\ui\DiscordRpc.cs') @('Decor', 'NowPlaying', 'Mic'))
        (& $p 'I8' 'tools.json' @('src\v2\app\ControllerPage.ps1', 'src\v2\app\SticksPage.ps1', 'src\v2\app\ExtraToolsPage.ps1', 'src\v2\app\NetDiagPage.ps1', 'src\app\SharePage.ps1', 'src\app\SensitivityPage.ps1', 'src\core\Sensitivity.ps1', 'src\core\PadDrift.ps1', 'src\core\DriftFix.ps1', 'src\v2\core\ExtraTools.ps1', 'src\v2\core\NetDiag.ps1', 'src\core\Share.ps1', 'src\v2\ui\NetDiagViews.cs', 'src\ui\PadArt.cs', 'src\ui\PadDrift.cs', 'src\ui\PadCurve.cs', 'src\ui\DriftFix.cs', 'src\ui\ShareTools.cs') @('Controller', 'Sticks', 'ExtraTools', 'NetDiag', 'Sharing', 'Sensitivity'))
        (& $p 'SV' 'statsvol.json' @('src\app\AppVolumePage.ps1', 'src\core\AppVolume.ps1') @('AppVolume'))
        (& $p 'Out' '' @('src\core\Macros.ps1', 'src\app\HistoryPage.ps1', 'src\app\MacrosPage.ps1', 'src\app\SessionPage.ps1', 'src\ui\SessionOverlay.cs', 'src\host\Host.cs') @() $false)
    )
}

# Every scanned file: TryhardSwitch.ps1 + src\**\*.ps1 / *.cs.
function Get-I18nSourceFiles {
    $r = $script:I18nScanRoot
    @('TryhardSwitch.ps1') + @(Get-ChildItem (Join-Path $r 'src'), (Join-Path $r 'plugins') -Recurse -File -Include *.ps1, *.cs | ForEach-Object { $_.FullName.Substring($r.Length + 1) } | Sort-Object)
}
function Get-I18nPackageOf([string]$Rel) { foreach ($p in Get-I18nPackages) { if ($p.Files -contains $Rel) { return $p } }; return $null }

# ---------- what looks user-visible ----------
$script:I18nFontRx = '^(Segoe UI|Segoe MDL2|Segoe Fluent|Inter|Consolas|Arial|Bahnschrift|Lilita|Courier|Tahoma|Verdana|Microsoft Sans|Cascadia)\b'
# One-word values that are enum names, tones or brands, never shown as words of the UI (same in both languages).
$script:I18nIdWords = @('Stop', 'Continue', 'SilentlyContinue', 'Ignore', 'Inquire', 'Hidden', 'Minimized', 'Maximized', 'Information', 'Warning', 'Error', 'Question', 'Exclamation',
    'Asterisk', 'Fill', 'Top', 'Bottom', 'Left', 'Right', 'Center', 'None', 'Text', 'Muted', 'Bad', 'Good', 'Accent', 'Dim', 'Faint', 'Enabled', 'Bypass', 'Bold', 'Regular', 'Italic',
    'Underline', 'Strikeout', 'Hand', 'Default', 'Primary', 'Fortnite', 'FastConfig', 'Epic', 'Discord', 'Windows', 'Valorant', 'Steam', 'Tryhard', 'Spotify', 'Twitch', 'YouTube',
    'Process', 'Machine', 'User', 'String', 'DWord', 'QWord', 'Binary', 'ExpandString', 'MultiString', 'Unicode', 'Ascii', 'Byte', 'Utf8', 'Png', 'Jpeg', 'Gif', 'Bmp', 'Icon',
    'Value', 'Name', 'Count', 'Length', 'Width', 'Height', 'Visible', 'Checked', 'Tag', 'Items', 'Font', 'Location', 'Size', 'Bounds', 'Parent', 'Controls', 'Handle')
function Test-I18nVisible([string]$Text) {
    if ($null -eq $Text) { return $false }
    $t = $Text.Trim()
    if ($t.Length -lt 2) { return $false }
    if ($script:I18nIdWords -ccontains $t) { return $false }
    $core = $t
    for ($k = 0; $k -lt 4 -and $core -match '\$\('; $k++) { $core = $core -replace '\$\([^()]*\)', '' }   # $( ... ) subexpressions, innermost first
    $core = $core -replace '\{\d+(,[-\d]+)?(:[^}]*)?\}', '' -replace '\$\{?[\w:]+\}?', ''
    if (@([regex]::Matches($core, '\p{L}')).Count -lt 2) { return $false }
    if ($t -match '^(https?|ftp|file|ms-settings|com\.epicgames)[:.]' -or $t -match '^www\.') { return $false }
    if ($t -match '^(HK(LM|CU|CR|U)|Registry::)|\\(Software|SYSTEM|Control Panel)\\') { return $false }
    if ($t -match $script:I18nFontRx) { return $false }
    if ($t -match '^-\w' -or $t -match '^/\w+:') { return $false }   # command-line switches
    if ($t -match '\(\?|\\[dswbDSWB]|\[\^|\[[a-z]-[a-z]|\$\)|^\^|\.\*|\\\.|\.\+') { return $false }   # regex
    if ($t -notmatch '\s') {
        if ($t -cmatch '^[A-Z][a-z]+-[A-Z][A-Za-z]+$') { return $false }   # Verb-Noun
        if ($t -match '[\\/]') { return $false }
        if ($t -match '\.\w{1,5}$' -or $t -match '^\w+(\.\w+)+$') { return $false }   # file names, dotted names
        if ($t -match '-$' -or $t -match '^\w+-\w*\d|\d\w*-\w+$') { return $false }      # name prefixes, process names
        if ($t -cmatch '^[a-z0-9_.:#-]+$') { return $false }
        if ($t -cmatch '^[a-z]+[A-Z0-9][\w.]*$') { return $false }
        if ($t -cmatch '^[A-Z][a-z0-9]+([A-Z][a-z0-9]*)+$') { return $false }
        if ($t -cmatch '^[A-Z0-9_+]+$') { return $false }
        if ($t -cnotmatch '^\p{Lu}\p{Ll}') { return $false }
    }
    return $true
}

# ---------- PowerShell files ----------
$script:I18nPsSkipCmd = @('Write-Log', 'Write-Host', 'Write-Verbose', 'Write-Warning', 'Write-Error', 'Write-Debug', 'Join-Path', 'Test-Path', 'Split-Path', 'Resolve-Path', 'Get-Command',
    'New-Object', 'Add-Member', 'Get-Item', 'Get-ItemProperty', 'Set-ItemProperty', 'New-ItemProperty', 'Remove-ItemProperty', 'New-Item', 'Remove-Item', 'Copy-Item', 'Move-Item', 'Rename-Item',
    'Start-Process', 'Stop-Process', 'Get-Process', 'Wait-Process', 'Get-Variable', 'Set-Variable', 'Get-ChildItem', 'Import-Module', 'Add-Type', 'Select-Object', 'Sort-Object', 'Where-Object',
    'ForEach-Object', 'Group-Object', 'Get-Content', 'Set-Content', 'Add-Content', 'Out-File', 'ConvertFrom-Json', 'ConvertTo-Json', 'Get-WmiObject', 'Get-CimInstance', 'Invoke-Expression',
    'Test-Feature', 'Get-GameSetting', 'Set-GameSetting', 'Set-SettingField', 'Bind-Setting', 'Get-Module', 'Show-Page', 'Open-Tool', 'Test-ModuleAvailable', 'Get-ModuleSettingList',
    'Set-ModuleSettingList', 'Register-ObjectEvent', 'Unregister-Event', 'Get-Date', 'Get-FileHash', 'Compress-Archive', 'Expand-Archive', 'Invoke-WebRequest', 'Invoke-RestMethod', 'Select-String',
    'Get-BackupProp', 'Get-ModProp', 'Set-ModProp', 'Test-ModuleRelevant', 'Get-ModuleActive', 'ConvertTo-ExeName', 'Get-CatalogGame', 'Find-GameProfile', 'Set-AppAccent', 'Get-Service', 'Set-Service',
    'Start-Service', 'Stop-Service', 'powercfg', 'reg', 'schtasks', 'netsh', 'ping', 'Tx', 'Txn')
$script:I18nPsSkipParam = @('Name', 'NotePropertyName', 'Filter', 'Path', 'LiteralPath', 'Pattern', 'TypeName', 'AssemblyName', 'Property', 'Include', 'Exclude', 'ExpandProperty', 'Encoding',
    'ErrorAction', 'WindowStyle', 'Verb', 'Key', 'Id', 'Page', 'Icon', 'Group', 'Nav', 'Needs', 'Tone', 'MemberType', 'Scope', 'Format', 'Tab', 'Kind', 'Mode', 'Type')
$script:I18nPsSkipMember = @('Replace', 'Split', 'Contains', 'StartsWith', 'EndsWith', 'IndexOf', 'LastIndexOf', 'Equals', 'Trim', 'TrimStart', 'TrimEnd', 'Matches', 'Match', 'IsMatch',
    'GetProperty', 'GetMethod', 'GetField', 'GetType', 'ToString', 'Combine', 'GetEnvironmentVariable', 'SetEnvironmentVariable', 'OpenSubKey', 'CreateSubKey', 'GetValue', 'SetValue',
    'DeleteValue', 'Remove', 'ContainsKey', 'Add_Click', 'ParseExact', 'TryParseExact', 'GetFolderPath', 'Exists', 'ReadAllText', 'WriteAllText', 'Load', 'Invoke', 'H', 'F', 'Format')
$script:I18nCmpOps = 'Ieq|Ine|Ceq|Cne|Ilike|Inotlike|Clike|Cnotlike|Imatch|Inotmatch|Cmatch|Cnotmatch|Icontains|Inotcontains|Ccontains|Cnotcontains|Iin|Inotin|Cin|Cnotin|Ireplace|Creplace|Isplit|Csplit|Join|Igt|Ilt|Ige|Ile|Is|IsNot|As'

function Get-I18nMarkers([string[]]$Lines) {
    $ok = @{}; $keys = @{}; $skip = @{}
    for ($i = 0; $i -lt $Lines.Count; $i++) {
        $l = $Lines[$i]
        if ($l -match 'i18n-ok') { $ok[$i + 1] = $true }
        $m = [regex]::Match($l, 'i18n: keys(#(\w+))?')
        if ($m.Success) { $keys[$i + 1] = $(if ($m.Groups[2].Success) { $m.Groups[2].Value } else { '' }) }
        if ($l -match '\b(Write-Log|Write-Host|Write-Verbose|Write-Warning|Write-Error|Write-Debug|Debug\.|Trace\.|DllImport)\b|\bthrow\b|\bLog\(|\bLogLine\(') { $skip[$i + 1] = $true }
    }
    return @{ Ok = $ok; Keys = $keys; Skip = $skip }
}

# Kind of the call site of a Tx / L.T: 'button' (Add-Btn / Add-PrimaryBtn text), 'segment' (.Items.Add) or 'text'.
function Get-I18nPsKind($Ast) {
    $a = $Ast.Parent
    while ($a -and -not ($a -is [Management.Automation.Language.StatementBlockAst])) {
        if ($a -is [Management.Automation.Language.CommandAst]) {
            $n = $a.GetCommandName()
            if ($n -eq 'Add-Btn' -or $n -eq 'Add-PrimaryBtn') { return 'button' }
            if ($n -ne 'Tx' -and $n -ne 'Txn') { return 'text' }
        }
        if ($a -is [Management.Automation.Language.InvokeMemberExpressionAst]) {
            if ($a.Member.Extent.Text -eq 'Add' -and $a.Expression.Extent.Text -match '\.Items$') { return 'segment' }
            return 'text'
        }
        $a = $a.Parent
    }
    return 'text'
}

function Get-I18nPsScan([string]$Path, [string]$Rel) {
    $tok = $null; $err = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tok, [ref]$err)
    $lines = [IO.File]::ReadAllLines($Path)
    $mk = Get-I18nMarkers $lines
    $cands = New-Object Collections.Generic.List[object]; $keys = New-Object Collections.Generic.List[object]
    $L = 'Management.Automation.Language.'
    # static keys
    foreach ($c in $ast.FindAll({ param($n) $n -is [Management.Automation.Language.CommandAst] }, $true)) {
        $name = $c.GetCommandName(); $el = $c.CommandElements
        if ($name -eq 'Tx' -and $el.Count -ge 2 -and $el[1] -is [Management.Automation.Language.StringConstantExpressionAst]) {
            $k = [string]$el[1].Value
            for ($i = 2; $i -lt $el.Count; $i++) {
                if ($el[$i] -is [Management.Automation.Language.CommandParameterAst] -and $el[$i].ParameterName -eq 'C') {
                    $cv = if ($el[$i].Argument) { $el[$i].Argument } elseif ($i + 1 -lt $el.Count) { $el[$i + 1] } else { $null }
                    if ($cv -is [Management.Automation.Language.StringConstantExpressionAst]) { $k = $k + '#' + [string]$cv.Value }
                }
            }
            $keys.Add([pscustomobject]@{ Key = $k; File = $Rel; Line = $el[1].Extent.StartLineNumber; Kind = (Get-I18nPsKind $c) })
        } elseif ($name -eq 'Txn' -and $el.Count -ge 4 -and $el[2] -is [Management.Automation.Language.StringConstantExpressionAst] -and $el[3] -is [Management.Automation.Language.StringConstantExpressionAst]) {
            $keys.Add([pscustomobject]@{ Key = ([string]$el[2].Value + '|' + [string]$el[3].Value); File = $Rel; Line = $el[2].Extent.StartLineNumber; Kind = (Get-I18nPsKind $c) })
        }
    }
    foreach ($c in $ast.FindAll({ param($n) $n -is [Management.Automation.Language.InvokeMemberExpressionAst] -and $n.Static -and $n.Expression.Extent.Text -match '^\[L\]$' }, $true)) {
        $m = $c.Member.Extent.Text; $a = @($c.Arguments)
        $s = { param($x) $x -is [Management.Automation.Language.StringConstantExpressionAst] }
        if (($m -eq 'T' -or $m -eq 'F') -and $a.Count -ge 1 -and (& $s $a[0])) {
            $k = [string]$a[0].Value; if ($m -eq 'T' -and $a.Count -ge 2 -and (& $s $a[1])) { $k += '#' + [string]$a[1].Value }
            $keys.Add([pscustomobject]@{ Key = $k; File = $Rel; Line = $c.Extent.StartLineNumber; Kind = 'text' })
        } elseif (($m -eq 'N' -or $m -eq 'Pick') -and $a.Count -ge 3 -and (& $s $a[1]) -and (& $s $a[2])) {
            $keys.Add([pscustomobject]@{ Key = ([string]$a[1].Value + '|' + [string]$a[2].Value); File = $Rel; Line = $c.Extent.StartLineNumber; Kind = 'text' })
        }
    }
    # literals
    $strs = $ast.FindAll({ param($n) ($n -is [Management.Automation.Language.StringConstantExpressionAst] -and $n.StringConstantType -ne 'BareWord') -or $n -is [Management.Automation.Language.ExpandableStringExpressionAst] }, $true)
    foreach ($s in $strs) {
        $line = $s.Extent.StartLineNumber; $p = $s.Parent
        if ($p -is [Management.Automation.Language.ExpandableStringExpressionAst]) { continue }
        $val = if ($s -is [Management.Automation.Language.ExpandableStringExpressionAst]) { $s.Value } else { [string]$s.Value }
        if ($mk.Keys.ContainsKey($line)) {
            $inTx = ($p -is [Management.Automation.Language.CommandAst]) -and (@('Tx', 'Txn') -contains $p.GetCommandName())
            if (-not $inTx -and $s -is [Management.Automation.Language.StringConstantExpressionAst] -and $val) {
                $ctx = $mk.Keys[$line]
                $keys.Add([pscustomobject]@{ Key = $(if ($ctx) { "$val#$ctx" } else { $val }); File = $Rel; Line = $line; Kind = 'list' })
            }
            continue
        }
        if ($mk.Ok.ContainsKey($line) -or $mk.Skip.ContainsKey($line)) { continue }
        if (-not (Test-I18nVisible $val)) { continue }
        $skip = $false
        if ($p -is [Management.Automation.Language.CommandAst]) {
            $n = $p.GetCommandName()
            $idx = [array]::IndexOf(@($p.CommandElements), $s)
            if ($idx -eq 0 -or ($n -and $script:I18nPsSkipCmd -contains $n)) { $skip = $true }
            elseif ($idx -gt 0 -and $p.CommandElements[$idx - 1] -is [Management.Automation.Language.CommandParameterAst] -and $script:I18nPsSkipParam -contains $p.CommandElements[$idx - 1].ParameterName) { $skip = $true }
        } elseif ($p -is [Management.Automation.Language.CommandParameterAst]) { if ($script:I18nPsSkipParam -contains $p.ParameterName) { $skip = $true } }
        elseif ($p -is [Management.Automation.Language.BinaryExpressionAst]) {
            if ([string]$p.Operator -match "^($script:I18nCmpOps)$") { $skip = $true }
            if ([string]$p.Operator -eq 'Format' -and $p.Right -eq $s) { $skip = $true }
        } elseif ($p -is [Management.Automation.Language.IndexExpressionAst] -and $p.Index -eq $s) { $skip = $true }
        elseif ($p -is [Management.Automation.Language.HashtableAst]) { foreach ($kv in $p.KeyValuePairs) { if ($kv.Item1 -eq $s) { $skip = $true } } }
        elseif ($p -is [Management.Automation.Language.CommandExpressionAst] -and $p.Parent -is [Management.Automation.Language.PipelineAst] -and $p.Parent.Parent -is [Management.Automation.Language.HashtableAst]) {
            foreach ($kv in $p.Parent.Parent.KeyValuePairs) { if ($kv.Item2 -eq $p.Parent -and $script:I18nPsSkipParam -contains [string]$kv.Item1.Extent.Text) { $skip = $true } }   # @{ Page = 'Presets'; Tab = 'Screen' }
        }
        elseif ($p -is [Management.Automation.Language.SwitchStatementAst]) { foreach ($cl in $p.Clauses) { if ($cl.Item1 -eq $s) { $skip = $true } } }
        elseif ($p -is [Management.Automation.Language.AttributeAst] -or $p -is [Management.Automation.Language.NamedAttributeArgumentAst]) { $skip = $true }
        elseif ($p -is [Management.Automation.Language.MemberExpressionAst] -and $p.Member -eq $s) { $skip = $true }
        elseif ($p -is [Management.Automation.Language.ConvertExpressionAst] -and $p.Type.TypeName.Name -match '^(regex|datetime|guid|type|version|ipaddress)$') { $skip = $true }
        elseif ($p -is [Management.Automation.Language.InvokeMemberExpressionAst]) {
            if ($p.Static -and $p.Expression.Extent.Text -match '^\[L\]$') { $skip = $true }
            elseif ($script:I18nPsSkipMember -contains $p.Member.Extent.Text) { $skip = $true }
        }
        if (-not $skip) {   # foreach ($f in 'Paths', 'Logger') { . (Join-Path ...) }: file / function name lists
            $a = $p; $d = 0
            while ($a -and $d -lt 4) {
                if ($a -is [Management.Automation.Language.ForEachStatementAst]) {
                    if ($s.Extent.StartOffset -ge $a.Condition.Extent.StartOffset -and $s.Extent.EndOffset -le $a.Condition.Extent.EndOffset -and $a.Body.Extent.Text -match 'Join-Path|\.ps1|Get-Command|Test-Path Function:|Function:\\') { $skip = $true }
                    break
                }
                $a = $a.Parent; $d++
            }
        }
        if ($skip) { continue }
        $cands.Add([pscustomobject]@{ File = $Rel; Line = $line; Text = $val })
    }
    return [pscustomobject]@{ File = $Rel; Candidates = $cands.ToArray(); Keys = $keys.ToArray(); ParseErrors = @($err).Count }
}

# ---------- C# files ----------
function ConvertFrom-I18nCsString([string]$Raw) {
    $sb = New-Object Text.StringBuilder; $i = 0
    while ($i -lt $Raw.Length) {
        $c = $Raw[$i]
        if ($c -ne [char]92 -or $i + 1 -ge $Raw.Length) { [void]$sb.Append($c); $i++; continue }
        $e = $Raw[$i + 1]; $i += 2
        switch -CaseSensitive ([string]$e) {
            'n' { [void]$sb.Append("`n") } 'r' { [void]$sb.Append("`r") } 't' { [void]$sb.Append("`t") } '0' { [void]$sb.Append([char]0) }
            'u' { if ($i + 4 -le $Raw.Length) { [void]$sb.Append([char][Convert]::ToInt32($Raw.Substring($i, 4), 16)); $i += 4 } }
            default { [void]$sb.Append($e) }
        }
    }
    return $sb.ToString()
}

function Get-I18nCsScan([string]$Path, [string]$Rel) {
    $src = [IO.File]::ReadAllText($Path)
    $lines = $src -split "`r?`n"
    $mk = Get-I18nMarkers $lines
    $cands = New-Object Collections.Generic.List[object]; $keys = New-Object Collections.Generic.List[object]
    $n = $src.Length; $i = 0; $line = 1
    $stack = New-Object Collections.Generic.List[object]   # open parens: @{ Name; Arg; First (key of an L call) }
    $lastTok = ''   # last code token before a literal ('==', 'case', ...)
    $q = [char]34; $bs = [char]92
    while ($i -lt $n) {
        $c = $src[$i]
        if ($c -eq "`n") { $line++; $i++; continue }
        if ($c -eq '/' -and $i + 1 -lt $n -and $src[$i + 1] -eq '/') { while ($i -lt $n -and $src[$i] -ne "`n") { $i++ }; continue }
        if ($c -eq '/' -and $i + 1 -lt $n -and $src[$i + 1] -eq '*') { $i += 2; while ($i + 1 -lt $n -and -not ($src[$i] -eq '*' -and $src[$i + 1] -eq '/')) { if ($src[$i] -eq "`n") { $line++ }; $i++ }; $i += 2; continue }
        if ($c -eq "'") { $i++; while ($i -lt $n -and $src[$i] -ne "'") { if ($src[$i] -eq $bs) { $i++ }; $i++ }; $i++; $lastTok = 'char'; continue }
        if ($c -eq $q -or ($c -eq '@' -and $i + 1 -lt $n -and $src[$i + 1] -eq $q)) {
            $verb = ($c -eq '@'); if ($verb) { $i++ }
            $start = $line; $i++; $sb = New-Object Text.StringBuilder
            while ($i -lt $n) {
                $ch = $src[$i]
                if ($verb) { if ($ch -eq $q) { if ($i + 1 -lt $n -and $src[$i + 1] -eq $q) { [void]$sb.Append($q); $i += 2; continue }; break } }
                else { if ($ch -eq $bs) { [void]$sb.Append($ch); [void]$sb.Append($src[$i + 1]); $i += 2; continue }; if ($ch -eq $q) { break } }
                if ($ch -eq "`n") { $line++ }
                [void]$sb.Append($ch); $i++
            }
            $i++
            $val = if ($verb) { $sb.ToString() } else { ConvertFrom-I18nCsString $sb.ToString() }
            $top = if ($stack.Count) { $stack[$stack.Count - 1] } else { $null }
            $inL = $false; foreach ($f in $stack) { if ($f.IsL) { $inL = $true } }
            if ($top -and $top.IsL) {
                if (($top.Name -match 'L\.[TF]$') -and $top.Arg -eq 0) { $top.First = $val; $top.Key = [pscustomobject]@{ Key = $val; File = $Rel; Line = $start; Kind = $(if ($stack.Count -ge 2 -and $stack[$stack.Count - 2].Name -match 'Items\.Add$') { 'segment' } else { 'text' }) }; $keys.Add($top.Key) }
                elseif ($top.Name -match 'L\.T$' -and $top.Arg -eq 1 -and $top.Key) { $top.Key.Key = $top.First + '#' + $val }
                elseif ($top.Name -match 'L\.(N|Pick)$' -and $top.Arg -eq 1) { $top.First = $val }
                elseif ($top.Name -match 'L\.(N|Pick)$' -and $top.Arg -eq 2 -and $null -ne $top.First) { $keys.Add([pscustomobject]@{ Key = ($top.First + '|' + $val); File = $Rel; Line = $start; Kind = 'text' }) }
            }
            if ($mk.Keys.ContainsKey($start) -and -not $inL) {
                $ctx = $mk.Keys[$start]; if ($val) { $keys.Add([pscustomobject]@{ Key = $(if ($ctx) { "$val#$ctx" } else { $val }); File = $Rel; Line = $start; Kind = 'list' }) }
            } elseif (-not $inL -and -not $mk.Ok.ContainsKey($start) -and -not $mk.Skip.ContainsKey($start) -and $lastTok -notmatch '^(==|!=|case)$' -and (Test-I18nVisible $val)) {
                $topName = if ($top) { $top.Name } else { '' }
                if ($topName -notmatch '(^|\.)(Equals|StartsWith|EndsWith|Contains|IndexOf|Replace|Split|GetProperty|GetMethod|GetField|GetType|ToString|Combine|GetValue|SetValue|OpenSubKey|CreateSubKey|DllImport|Exception|ContainsKey|TryGetValue|Format|ParseExact|Font|FontFamily)$') {
                    $cands.Add([pscustomobject]@{ File = $Rel; Line = $start; Text = $val })
                }
            }
            $lastTok = 'str'; continue
        }
        if ($c -eq '(') {
            $j = $i - 1; while ($j -ge 0 -and [char]::IsWhiteSpace($src[$j])) { $j-- }
            $e = $j; while ($j -ge 0 -and ($src[$j] -match '[\w.:]')) { $j-- }
            $name = if ($e -gt $j) { $src.Substring($j + 1, $e - $j) } else { '' }
            $isL = $name -match '(^|[^\w.])(global::)?L\.(T|F|N|Pick)$' -or $name -match '^(global::)?L\.(T|F|N|Pick)$'
            $stack.Add([pscustomobject]@{ Name = $name; Arg = 0; IsL = $isL; First = $null; Key = $null }); $i++; $lastTok = '('; continue
        }
        if ($c -eq ')') { if ($stack.Count) { $stack.RemoveAt($stack.Count - 1) }; $i++; $lastTok = ')'; continue }
        if ($c -eq ',') { if ($stack.Count) { $stack[$stack.Count - 1].Arg++ }; $i++; $lastTok = ','; continue }
        if ($c -eq ';' -or $c -eq '{' -or $c -eq '}') { $stack.Clear(); $i++; $lastTok = [string]$c; continue }
        if (($c -eq '=' -or $c -eq '!') -and $i + 1 -lt $n -and $src[$i + 1] -eq '=') { $lastTok = '=='; $i += 2; continue }
        if ([char]::IsLetter($c)) { $j = $i; while ($j -lt $n -and ([char]::IsLetterOrDigit($src[$j]) -or $src[$j] -eq '_')) { $j++ }; $lastTok = $src.Substring($i, $j - $i); $i = $j; continue }
        if (-not [char]::IsWhiteSpace($c)) { $lastTok = [string]$c }
        $i++
    }
    return [pscustomobject]@{ File = $Rel; Candidates = $cands.ToArray(); Keys = $keys.ToArray(); ParseErrors = 0 }
}

# ---------- whole project ----------
function Get-I18nScan([string[]]$Files = @()) {
    if (-not $Files -or $Files.Count -eq 0) { $Files = Get-I18nSourceFiles }
    $out = [ordered]@{}
    foreach ($rel in $Files) {
        $full = Join-Path $script:I18nScanRoot $rel
        if (-not (Test-Path -LiteralPath $full)) { continue }
        $out[$rel] = if ($rel -like '*.cs') { Get-I18nCsScan $full $rel } else { Get-I18nPsScan $full $rel }
    }
    return $out
}

# Fragments of one language: @{ Table = key -> value (first wins); Where = key -> fragment names; Errors; Files }.
function Get-I18nTable([string]$Lang = 'fr') {
    if (-not ('L' -as [type])) { Add-Type -LiteralPath (Join-Path $script:I18nScanRoot 'src\ui\I18n.cs') -ErrorAction Stop }
    $dir = Join-Path (Join-Path $script:I18nScanRoot 'lang') $Lang
    $r = [pscustomobject]@{ Table = New-Object 'Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal); Where = New-Object 'Collections.Generic.Dictionary[string,System.Collections.Generic.List[string]]' ([StringComparer]::Ordinal); Errors = New-Object Collections.Generic.List[string]; Files = [ordered]@{} }
    if (-not (Test-Path -LiteralPath $dir)) { return $r }
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -Filter *.json | Sort-Object Name)) {
        $err = $null
        $d = [L]::ParseFlat([IO.File]::ReadAllText($f.FullName, [Text.Encoding]::UTF8), [ref]$err)
        if ($null -eq $d) { $r.Errors.Add("$($f.Name): $err"); continue }
        $r.Files[$f.Name] = $d
        foreach ($k in $d.Keys) {
            if (-not $r.Where.ContainsKey($k)) { $r.Where[$k] = New-Object Collections.Generic.List[string] }
            $r.Where[$k].Add($f.Name)
            if (-not $r.Table.ContainsKey($k)) { $r.Table[$k] = $d[$k] }
        }
    }
    return $r
}

function Get-I18nStaticKeys($Scan) { foreach ($v in $Scan.Values) { foreach ($k in $v.Keys) { $k } } }

# ---------- command line ----------
if ($MyInvocation.InvocationName -ne '.') {
    $packs = Get-I18nPackages
    $files = @()
    if ($File) { $files = @($File | ForEach-Object { $_.TrimStart('.', '\') }) }
    elseif ($Package) { $pk = $packs | Where-Object { $_.Id -eq $Package }; if (-not $pk) { Write-Host "Unknown package $Package. Known: $(@($packs | ForEach-Object { $_.Id }) -join ', ')"; exit 2 }; $files = $pk.Files }
    $scan = Get-I18nScan $files
    $tab = Get-I18nTable $Lang
    if ($Keys) {
        foreach ($v in $scan.Values) { foreach ($k in $v.Keys) { '{0}:{1}  [{2}]  {3}' -f $k.File, $k.Line, $k.Kind, $k.Key } }
        exit 0
    }
    if ($Missing) {
        $n = 0
        foreach ($v in $scan.Values) { foreach ($k in $v.Keys) { if (-not $tab.Table.ContainsKey($k.Key)) { '{0}:{1}  {2}' -f $k.File, $k.Line, $k.Key; $n++ } } }
        Write-Host "$n missing in lang\$Lang"
        exit $(if ($n) { 1 } else { 0 })
    }
    if ($Orphans) {
        $all = Get-I18nScan
        $used = @{}; foreach ($k in (Get-I18nStaticKeys $all)) { $used[$k.Key] = $true }
        $n = 0
        foreach ($k in $tab.Table.Keys) { if (-not $used.ContainsKey($k)) { '{0}  ({1})' -f $k, ($tab.Where[$k] -join ', '); $n++ } }
        Write-Host "$n entries not used as a static key (dynamic keys such as Tx `$m.Title show here too)"
        exit 0
    }
    if ($files.Count) {
        $n = 0
        foreach ($v in $scan.Values) { foreach ($c in $v.Candidates) { '{0}:{1}: {2}' -f $c.File, $c.Line, ($c.Text -replace "`r?`n", '\n'); $n++ } }
        $miss = 0; foreach ($v in $scan.Values) { foreach ($k in $v.Keys) { if (-not $tab.Table.ContainsKey($k.Key)) { $miss++ } } }
        Write-Host "$n unwrapped, $miss keys missing in lang\$Lang"
        exit 0
    }
    # summary
    $assigned = @{}; foreach ($p in $packs) { foreach ($f in $p.Files) { $assigned[$f] = $p.Id } }
    '{0,-7} {1,-15} {2,6} {3,10} {4,6} {5,8}' -f 'Package', 'Fragment', 'Files', 'Unwrapped', 'Keys', 'Missing'
    foreach ($p in $packs) {
        $u = 0; $k = 0; $m = 0
        foreach ($f in $p.Files) { if ($scan.Contains($f)) { $u += $scan[$f].Candidates.Count; foreach ($x in $scan[$f].Keys) { $k++; if (-not $tab.Table.ContainsKey($x.Key)) { $m++ } } } }
        $frag = if ($p.Fragment) { $p.Fragment + $(if (Test-Path (Join-Path $script:I18nScanRoot "lang\$Lang\$($p.Fragment)")) { '' } else { ' (none)' }) } else { '-' }
        '{0,-7} {1,-15} {2,6} {3,10} {4,6} {5,8}' -f $p.Id, $frag, $p.Files.Count, $u, $k, $m
    }
    $un = @($scan.Keys | Where-Object { -not $assigned.ContainsKey($_) })
    if ($un.Count) { "Files with no package: $($un -join ', ')" }
    foreach ($e in $tab.Errors) { "Table error: $e" }
}
