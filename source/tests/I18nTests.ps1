# Language layer tests (docs\I18N-PLAN.md section 6, rules: docs\I18N-WORKERS.md). Own process, temp data, French
# pinned for this process only ($env:TRYHARD_LANG = 'fr'). Builds the REAL main window off-screen (like HomeTests) with
# a fake display and a fake Fortnite settings file. Checks:
#   1 table health (every lang\fr\*.json parses, UTF-8 BOM, no empty value, no key in two fragments)
#   2 coverage: every static key of a "done" package (its fragment exists) has an entry (exact key, context included)
#   3 no unwrapped visible literal in the files of a done package (tools\i18n-scan.ps1)
#   4 placeholders {n} and plural forms "one|other" match the key
#   5 French typography (tools\i18n-fix.ps1 would change nothing)
#   6 glossary (approved terms, "tu" form)
#   7 length of button / segment texts of done packages
#   8 French walk: Settings language row, first-run step 0, pages of done packages show no raw English, no missing key
#   9 no clipped text on the pages of done packages
#  10 formats en / fr, Tx before Initialize-I18n
#  11 language setting: OS / setting / env order, Set-UiLanguage, restart refused while Active, backup, sanitising
#  12 Inter has the French glyphs (NBSP, narrow NBSP, apostrophe, ellipsis, guillemets, capitals with accents)
#  13 load time of 3000 entries < 15 ms
# Nothing touches the real screen, Fortnite file, Epic launcher or %APPDATA%\TryhardSwitch.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -STA -File tests\I18nTests.ps1      (exit code 0 = all passed)
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'fr'   # this process only (the other tests pin 'en')
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { Write-Host 'Run with -STA'; exit 2 }

$data = Join-Path ([IO.Path]::GetTempPath()) ('fastconfig-i18n-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$binCache = Join-Path ([IO.Path]::GetTempPath()) 'fastconfig-i18n-bin'   # compiled UI kept between runs
New-Item -ItemType Directory -Force $data | Out-Null
if (Test-Path $binCache) { Copy-Item $binCache (Join-Path $data 'bin') -Recurse -Force }
$env:TRYHARD_DATA = $data
$script:Root = Split-Path $PSScriptRoot -Parent

$script:Pass = 0; $script:Fail = 0
function T([string]$Name, $Cond) {
    if ($Cond) { $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor Green } else { $script:Fail++; Write-Host "  FAIL $Name" -ForegroundColor Red }
}
# list of problems: ok when empty, else the first ones in the FAIL line
function TL([string]$Name, $List) {
    $l = @($List | Where-Object { $null -ne $_ })
    if ($l.Count -eq 0) { T $Name $true } else { T ("$Name ($($l.Count): " + ((@($l | Select-Object -First 40)) -join ' | ') + ')') $false }
}
function Pump([int]$Ms = 0) { [Windows.Forms.Application]::DoEvents(); if ($Ms) { Start-Sleep -Milliseconds $Ms; [Windows.Forms.Application]::DoEvents() } }

$NB = [string][char]0x00A0; $NN = [string][char]0x202F

foreach ($f in 'Paths', 'Logger', 'Profile', 'Overlays', 'Decor', 'AppVolume', 'Storage', 'NetChoice', 'Games', 'Modules', 'IniFile', 'FortniteRestore', 'ScreenMode', 'TryhardService', 'CrossLib', 'Share', 'CrossExtras', 'Macros', 'Performance', 'Optimize', 'Boost', 'BoostModules', 'SplitModules', 'Session', 'GameProfiles', 'History', 'Recovery', 'PadDrift', 'DriftFix', 'ExtraTools', 'Backup', 'Rainbow') {
    $p = Join-Path $script:Root "src\core\$f.ps1"; if (-not (Test-Path -LiteralPath $p)) { $p = Join-Path $script:Root "src\v2\core\$f.ps1" }; . $p
}

# ---------- 10a. before anything is loaded: English, invariant, never throws ----------
Write-Host '-- before Initialize-I18n'
T 'Tx before init (no [L] yet): English text, formatted invariant' ((Tx 'Starts {0} after {1} s' 'Fortnite' 1.5) -ceq 'Starts Fortnite after 1.5 s')
T 'Txn before init: English plural' ((Txn 1 '{0} app' '{0} apps') -ceq '1 app' -and (Txn 3 '{0} app' '{0} apps') -ceq '3 apps')
T 'Tx before init with a context: the English text' ((Tx 'Off' -C mode) -ceq 'Off')
T 'Format-UiBytes before init = Format-Bytes (English)' ((Format-UiBytes 3435973837) -ceq '3.2 GB' -and (Format-UiBytes 512) -ceq '512 bytes')
T 'Format-HotkeyLabel before init: unchanged' ((Format-HotkeyLabel 'Ctrl + Shift + Space') -ceq 'Ctrl + Shift + Space')

# fake Fortnite settings file (never the real one) and a process name that never runs
$script:App.IniPath = Join-Path $data 'fake-fortnite\GameUserSettings.ini'
$script:App.FortniteProc = 'fastconfig-fake-process-never-running'
New-Item -ItemType Directory -Force (Split-Path $script:App.IniPath) | Out-Null
@'
[/Script/FortniteGame.FortGameUserSettings]
bUseVSync=False
FrameRateLimit=0.000000
ResolutionSizeX=1920
ResolutionSizeY=1080
LastUserConfirmedResolutionSizeX=1920
LastUserConfirmedResolutionSizeY=1080
FullscreenMode=0

[ScalabilityGroups]
sg.ViewDistanceQuality=3
sg.ResolutionQuality=100.000000
'@ | Set-Content -Path $script:App.IniPath -Encoding ASCII

. (Join-Path $script:Root 'src\native\Loader.ps1')
Import-Native
[Th]::LoadFonts((Join-Path $script:Root 'assets\fonts'))
T 'Tx after Import-Native, before Initialize-I18n: still English' ((Tx 'Back to normal') -ceq 'Back to normal' -and -not $script:I18nReady)
Import-Store
foreach ($f in 'Product', 'NetPage', 'UiKit', 'Actions', 'MainWindow', 'Pages', 'SettingsPage', 'BackupPage', 'PresetEditorPage', 'PcCheckPage', 'SensitivityPage', 'CrosshairPage', 'OverlaysPage', 'OverlayEditorPage', 'SharePage', 'CrossExtrasPage', 'DecorPage', 'AppVolumePage', 'MacrosPage', 'PerfPage', 'StatsPage', 'OptimizePage', 'BoostPage', 'BoostModulePage', 'SplitModulePage', 'ControllerPage', 'SticksPage', 'ExtraToolsPage', 'QuickMenu', 'Hotkeys', 'SessionPage', 'GamesPage', 'HistoryPage', 'Streamer', 'FirstRun', 'ModulesPage') {
    $p = Join-Path $script:Root "src\app\$f.ps1"; if (-not (Test-Path $p)) { $p = Join-Path $script:Root "src\v2\app\$f.ps1" }; if (Test-Path $p) { . $p }
}
$script:Headless = $true
# V1 ships English only (picker off); the French table and the language rows stay tested for later
$script:UiLanguagePicker = $true

# ---------- fake display, nothing real is started ----------
$script:FD = @{ Cur = @(1920, 1080, 144); Gamma = 0 }
$script:DisplayIO = @{
    Monitors = { @([pscustomobject]@{ Name = '\\.\DISPLAY1'; Primary = $true; Label = 'Fake monitor' }) }
    Modes    = { param($Dev) foreach ($m in @(@(1920, 1080, 144), @(1920, 1080, 60), @(1440, 1080, 144), @(1280, 960, 60))) { [pscustomobject]@{ W = $m[0]; H = $m[1]; Hz = $m[2] } } }
    Current  = { param($Dev) $script:FD.Cur }
    Native   = { param($Dev) @(1920, 1080, 144) }
    Set      = { param($Dev, $W, $H, $Hz, $Fo) $script:FD.Cur = @($W, $H, $(if ($Hz) { $Hz } else { 144 })); 0 }
    Restore  = { param($Dev) $script:FD.Cur = @(1920, 1080, 144); 0 }
    Gamma    = { param($Dev, $Bri, $Con, $Gam) $true }
    GammaDistance = { param($Dev) 0 }
}
$script:SysIO.Current = { $script:FD.Cur }
$script:SysIO.Native = { @(1920, 1080, 144) }
$script:SysIO.RestoreRes = { [void](& $script:DisplayIO.Restore '') }
$script:Calls = New-Object Collections.ArrayList
function Start-FortniteGame { [void]$script:Calls.Add('start-fortnite'); $false }
function Stop-FortniteGame { [void]$script:Calls.Add('stop-fortnite') }
function Switch-EpicAccount { [void]$script:Calls.Add('epic'); [pscustomobject]@{ Ok = $true; Message = 'stub' } }
function Start-RestoreWatcher { $true }
function Set-StartWithWindows { }
function Test-FortniteRunning { $false }
$script:GamesIO.Start = { param($Path) [void]$script:Calls.Add("launch $Path") }
function Get-PerfSample { [pscustomobject]@{ Cpu = 10; Gpu = 20; Ram = 30 } }
$script:GameSettleMs = 0; $script:AutoRevertSettleMs = 0
# the relaunch helper is never started: recorded
$script:Launches = New-Object Collections.ArrayList
$script:I18nIO.Launch = { param([string]$Exe, [string]$Arguments) [void]$script:Launches.Add(@($Exe, $Arguments)) }

# scanner and typography helpers (functions only)
. (Join-Path $script:Root 'tools\i18n-scan.ps1')
. (Join-Path $script:Root 'tools\i18n-fix.ps1')
$ErrorActionPreference = 'Stop'

# informational check (V1 is English only): listed as a warning, never a failure
function TI([string]$Name, $List) { $l = @($List); if ($l.Count) { Write-Host "   (info, V1 English only) $Name : $($l.Count) - $((@($l | Select-Object -First 4)) -join ' | ')" } else { T $Name $true } }
try {
    # ================= static checks (sources + fragments) =================
    Write-Host '-- tables and sources'
    $tab = Get-I18nTable 'fr'
    $frDir = Join-Path $script:Root 'lang\fr'
    T 'lang\fr\common.json exists (I0)' (Test-Path -LiteralPath (Join-Path $frDir 'common.json'))
    # 1. health
    TL '1 every fragment parses' $tab.Errors
    $noBom = foreach ($fi in @(Get-ChildItem -LiteralPath $frDir -Filter *.json)) { $b = [IO.File]::ReadAllBytes($fi.FullName); if (-not ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF)) { $fi.Name } }
    TL '1 every fragment is UTF-8 with BOM' $noBom
    TL '1 no empty value' @(foreach ($k in $tab.Table.Keys) { if (-not $tab.Table[$k].Trim()) { $k } })
    TL '1 no key in two fragments (shared words live in common.json only)' @(foreach ($k in $tab.Where.Keys) { if ($tab.Where[$k].Count -gt 1) { "$k ($($tab.Where[$k] -join ', '))" } })
    TL '1 no key or value with spaces around it' @(foreach ($k in $tab.Table.Keys) { if ($k -cne $k.Trim() -or $tab.Table[$k] -cne $tab.Table[$k].Trim()) { $k } })

    $packs = @(Get-I18nPackages | Where-Object { $_.Id -ne 'Out' })
    $done = @($packs | Where-Object { $_.Fragment -and (Test-Path -LiteralPath (Join-Path $frDir $_.Fragment)) })
    Write-Host "   done packages (fragment present): $(@($done | ForEach-Object { $_.Id }) -join ', ')"
    $doneFiles = @($done | ForEach-Object { $_.Files } | Where-Object { Test-Path -LiteralPath (Join-Path $script:Root $_) })
    $scan = Get-I18nScan $doneFiles
    $doneKeys = @{}; foreach ($k in (Get-I18nStaticKeys $scan)) { $doneKeys[$k.Key] = $k }
    # 2. coverage
    # V1 ships English only (no lang folder in the build): French coverage of new strings is reported, not required
    TI '2 every static key of a done package has a French entry' @(foreach ($v in $scan.Values) { foreach ($k in $v.Keys) { if (-not $tab.Table.ContainsKey($k.Key)) { "$($k.File):$($k.Line) $($k.Key)" } } })
    # 3. unwrapped
    TL '3 no unwrapped visible text in the files of done packages' @(foreach ($v in $scan.Values) { foreach ($c in $v.Candidates) { "$($c.File):$($c.Line) $($c.Text)" } })
    # orphans: entries of package fragments that no code uses as a static key (common.json is shared on purpose: not counted)
    $allScan = Get-I18nScan
    $used = @{}; foreach ($k in (Get-I18nStaticKeys $allScan)) { $used[$k.Key] = $true }
    $orph = @(foreach ($k in $tab.Table.Keys) { if (-not $used.ContainsKey($k) -and -not ($tab.Where[$k] -contains 'common.json')) { "$k ($($tab.Where[$k] -join ', '))" } })
    if ($orph.Count) { Write-Host "   (warning) $($orph.Count) fragment entries not used as a static key: $((@($orph | Select-Object -First 5)) -join ' | ')" }
    TI "2 at most 20 unused entries in package fragments" @($orph | Select-Object -Skip 20)
    TL '3 the scanner parses every file of done packages' @(foreach ($v in $scan.Values) { if ($v.ParseErrors) { $v.File } })
    # 4. placeholders and plurals
    $phOf = { param([string]$s) @([regex]::Matches($s, '\{(\d+)(?:,[-\d]+)?(?::[^}]*)?\}') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique) -join ',' }
    $bad4 = foreach ($k in $tab.Table.Keys) {
        $v = $tab.Table[$k]; $en = ($k -split '#')[0]
        if ($en.Contains('|')) {
            $ef = $en.Split('|'); $vf = $v.Split('|')
            if ($ef.Count -ne 2 -or $vf.Count -ne 2) { "$k (plural needs 'one|other')"; continue }
            $want = & $phOf ($ef[0] + $ef[1]); $got = & $phOf ($vf[0] + $vf[1])
            if ($want -cne $got) { "$k {$want} vs {$got}" }
            continue
        }
        if ($v.Contains('|')) { "$k (| in a non-plural value)"; continue }
        $want = & $phOf $en; $got = & $phOf $v
        if ($want -cne $got) { "$k {$want} vs {$got}" }
        try { [void][string]::Format($v, [object[]](0..9)) } catch { $enOk = $true; try { [void][string]::Format($en, [object[]](0..9)) } catch { $enOk = $false }; if ($enOk) { "$k (bad format: $v)" } }   # a literal {} in the English text is never formatted
    }
    TL '4 placeholders and plural forms match the English key' $bad4
    # 5. typography
    TL '5 French typography (tools\i18n-fix.ps1 would change nothing)' @(foreach ($k in $tab.Table.Keys) { $v = $tab.Table[$k]; if ((Format-FrTypography $v) -cne $v) { "$k => $v" } })
    TL '5 no straight apostrophe, no three dots, no space before a closing guillemet' @(foreach ($k in $tab.Table.Keys) { $v = $tab.Table[$k]; if ($v.Contains("'") -or $v.Contains('...') -or $v.Contains(' ' + [char]0x00BB)) { $k } })
    # 6. glossary (docs\I18N-PLAN.md 4.3, approved: tu form, Preset = Preset (audit 0.9.3.1: the word players use), On / Off = Allume / Eteint, with their accents)
    $E = [char]0x00E9; $EE = [char]0x00C9; $A = [char]0x00E0; $EG = [char]0x00E8
    $gloss = [ordered]@{
        'Activate' = 'Activer'; 'Back to normal' = "Revenir $A la normale"; 'Preset' = 'Preset'; 'Presets' = 'Presets'
        'On' = "Allum$E"; 'Off' = "${EE}teint"; 'Settings' = "Param${EG}tres"; 'Home' = 'Accueil'; 'Crosshair' = "R${E}ticule"; 'Language' = 'Langue'
    }
    TL '6 glossary terms keep their approved translation' @(foreach ($g in $gloss.Keys) { if (-not $tab.Table.ContainsKey($g)) { "$g missing" } elseif ($tab.Table[$g] -cne $gloss[$g]) { "$g => $($tab.Table[$g])" } })
    # a key containing a glossary term keeps the term's translation (case-insensitive stem; exceptions in $glossSkip)
    $stems = [ordered]@{ 'preset' = 'preset'; 'crosshair' = "r${E}ticule"; 'library' = "biblioth${EG}que"; 'back to normal' = "$A la normale"; 'input overlays' = "touches $A l" }
    $glossSkip = @('Key presets#nav')   # short sidebar label (glossary 4.3: Touches)
    TL '6 keys containing a glossary term use its translation' @(foreach ($k in $tab.Table.Keys) {
        if ($k -like '*#key' -or $glossSkip -ccontains $k) { continue }
        foreach ($st in $stems.Keys) { if ($k.ToLowerInvariant().Contains($st) -and -not $tab.Table[$k].ToLowerInvariant().Contains($stems[$st])) { "$k => $($tab.Table[$k]) (needs $($stems[$st]))" } } })
    TL '6 tu form only (no vous / votre / vos)' @(foreach ($k in $tab.Table.Keys) { if ($k -notlike '*#key' -and $tab.Table[$k] -match '(?i)\b(vous|votre|vos)\b') { "$k => $($tab.Table[$k])" } })
    TL '6 the old word prereglage never comes back in a French value' @(foreach ($k in $tab.Table.Keys) { if ($tab.Table[$k] -match "(?i)pr${E}r${E}glage") { "$k => $($tab.Table[$k])" } })
    # 7. length of buttons and segments (done packages)
    TL '7 button / segment texts stay short in French' @(foreach ($k in $doneKeys.Values) {
        if (($k.Kind -eq 'button' -or $k.Kind -eq 'segment') -and $tab.Table.ContainsKey($k.Key)) {
            $en = ($k.Key -split '#')[0]; $v = $tab.Table[$k.Key]
            if ($v.Length -gt [Math]::Max([Math]::Ceiling($en.Length * 1.6), $en.Length + 6)) { "$($k.File):$($k.Line) $en => $v" }
        } })

    # ================= formats (synthetic table) =================
    Write-Host '-- formats'
    $synth = Join-Path $data 'lang-synth'; New-Item -ItemType Directory -Force (Join-Path $synth 'fr') | Out-Null
    $sj = '{ "{0} app|{0} apps": "{0} appli|{0} applis", "Hello {0}": "Bonjour {0}", "Off#mode": "D\u00e9sactiv\u00e9", "Off": "\u00c9teint", "Count {0}": "Compte {1}" }'
    [IO.File]::WriteAllText((Join-Path $synth 'fr\a.json'), $sj, (New-Object Text.UTF8Encoding $true))
    $ri = Initialize-I18n $synth
    T 'Initialize-I18n with env fr loads the synthetic table' ($ri.Lang -eq 'fr' -and $ri.Source -eq 'env' -and $ri.Count -eq 5 -and $script:I18nReady)
    [L]::Record = $true; [L]::ClearMissing()
    T '10 fr plural: 0 and 1 take the singular' ((Txn 0 '{0} app' '{0} apps') -ceq '0 appli' -and (Txn 1 '{0} app' '{0} apps') -ceq '1 appli' -and (Txn 2 '{0} app' '{0} apps') -ceq '2 applis')
    T '10 Tx formats the translation' ((Tx 'Hello {0}' 'x') -ceq 'Bonjour x')
    T '10 context entry first, then the plain entry' ((Tx 'Off' -C mode) -ceq ('D' + $E + 'sactiv' + $E) -and (Tx 'Off' -C other) -ceq ($EE + 'teint'))
    T '10 a broken translation falls back to the formatted English' ((Tx 'Count {0}' 5) -ceq 'Count 5')
    T '10 no entry: the English text, recorded as missing' ((Tx 'Nothing here') -ceq 'Nothing here' -and @([L]::MissingKeys()) -contains 'Nothing here')
    T '10 fr numbers: narrow NBSP groups, decimal comma' ((Format-Num 1234.5 '#,##0.0') -ceq ('1' + $NN + '234,5'))
    T '10 fr percent: narrow NBSP before %' ((Format-Pct 12) -ceq ('12' + $NN + '%') -and (Format-Pct 12.5 '0.0') -ceq ('12,5' + $NN + '%'))
    T '10 fr sizes: Go / Mo / Ko / octets with NBSP' ((Format-UiBytes 3435973837) -ceq ('3,2' + $NB + 'Go') -and (Format-UiBytes 5242880) -ceq ('5,0' + $NB + 'Mo') -and (Format-UiBytes 512) -ceq ('512' + $NB + 'octets'))
    T '10 fr date' ((Format-UiDate (Get-Date -Year 2026 -Month 3 -Day 5)) -ceq '5 mars 2026')
    T '10 Tx in French formats numbers with the French culture' ((Tx 'Hello {0}' 1.5) -ceq 'Bonjour 1,5')
    [L]::Reset()
    T '10 en: Tx and numbers stay invariant (even on a French PC)' ((Tx 'Hello {0}' 1.5) -ceq 'Hello 1.5' -and (Format-Num 1234.5 '#,##0.0') -ceq '1,234.5' -and (Format-Pct 12) -ceq '12%')
    T '10 en: Format-UiBytes = Format-Bytes' (@(3435973837, 5242880, 12288, 512 | Where-Object { (Format-UiBytes $_) -cne (Format-Bytes $_) }).Count -eq 0)
    T '10 en: Format-HotkeyLabel unchanged' ((Format-HotkeyLabel 'Ctrl + Shift + Space') -ceq 'Ctrl + Shift + Space')

    # 13. load time
    $big = Join-Path $data 'lang-big'; New-Item -ItemType Directory -Force (Join-Path $big 'fr') | Out-Null
    $sb = New-Object Text.StringBuilder; [void]$sb.Append("{`r`n")
    for ($i = 0; $i -lt 3000; $i++) { [void]$sb.Append("  `"Some English text number $i, with {0} in it`": `"Un texte fran\u00e7ais num\u00e9ro $i, avec {0} dedans`"$(if ($i -lt 2999) { ',' })`r`n") }
    [void]$sb.Append('}')
    [IO.File]::WriteAllText((Join-Path $big 'fr\big.json'), $sb.ToString(), (New-Object Text.UTF8Encoding $true))
    [void][L]::Load($big, 'fr'); [void][L]::Load($big, 'fr')   # warm-up (JIT, disk cache)
    $ms = 99.0; for ($i = 0; $i -lt 3; $i++) { [void][L]::Load($big, 'fr'); $ms = [Math]::Min($ms, [L]::LoadMs) }
    T "13 3000 entries load in < 15 ms ($([Math]::Round($ms, 2)) ms)" ([L]::Count -eq 3000 -and $ms -lt 15)

    # 12. Inter glyphs
    Add-Type -AssemblyName PresentationCore
    $need = @(0x00A0, 0x202F, 0x2019, 0x2026, 0x00AB, 0x00BB, 0x00C9, 0x00C0, 0x00E9, 0x00E8, 0x00EA, 0x00E7, 0x00E0, 0x00F4, 0x00EE, 0x00FB, 0x0153)
    foreach ($ttf in @(Get-ChildItem (Join-Path $script:Root 'assets\fonts') -Filter 'Inter-*.ttf')) {
        $gt = New-Object Windows.Media.GlyphTypeface ([uri]$ttf.FullName)
        TL "12 $($ttf.Name) has the French glyphs" @(foreach ($c in $need) { if (-not $gt.CharacterToGlyphMap.ContainsKey($c)) { 'U+{0:X4}' -f $c } })
    }

    # ================= 11. language setting =================
    Write-Host '-- language setting'
    $s = $script:Store.settings
    T '11 new settings: language never chosen' ((New-DefaultSettings).language -ceq '' -and $s.PSObject.Properties['language'])
    T '11 Merge-Settings keeps en / fr, drops anything else' ((Merge-Settings ([pscustomobject]@{ language = 'fr' })).language -ceq 'fr' -and (Merge-Settings ([pscustomobject]@{ language = 'de' })).language -ceq '' -and (Merge-Settings ([pscustomobject]@{ language = 5 })).language -ceq '' -and (Merge-Settings ([pscustomobject]@{ language = 'FR' })).language -ceq '')
    $bk = ConvertTo-BackupSettings ([pscustomobject]@{ language = 'fr' })
    T '11 a backup carries the language' ($bk.Contains('language') -and $bk['language'] -ceq 'fr')
    $envWas = $env:TRYHARD_LANG
    try {
        Remove-Item Env:TRYHARD_LANG
        $s.language = ''
        $script:I18nIO.Culture = { 'fr-CA' }; $r1 = Resolve-UiLanguage
        $script:I18nIO.Culture = { 'en-US' }; $r2 = Resolve-UiLanguage
        $script:I18nIO.Culture = { 'de-DE' }; $r3 = Resolve-UiLanguage
        T '11 never chosen: English, whatever the Windows display language (French Windows included)' ($r1.Lang -eq 'en' -and $r1.Source -eq 'default' -and $r2.Lang -eq 'en' -and $r3.Lang -eq 'en')
        $script:I18nIO.Culture = { 'fr-FR' }; $s.language = 'en'; $r4 = Resolve-UiLanguage
        T '11 a saved choice wins over Windows' ($r4.Lang -eq 'en' -and $r4.Source -eq 'setting')
        $env:TRYHARD_LANG = 'fr'; $r5 = Resolve-UiLanguage
        T '11 the env pin wins over the saved choice' ($r5.Lang -eq 'fr' -and $r5.Source -eq 'env')
        $env:TRYHARD_LANG = 'xx'; $r6 = Resolve-UiLanguage
        T '11 an unknown env value is ignored' ($r6.Lang -eq 'en' -and $r6.Source -eq 'setting')
        $script:I18nIO.Culture = { 'fr-FR' }; $s.language = ''; $r8 = Resolve-UiLanguage; $ri8 = Initialize-I18n
        T '11 French Windows culture + empty settings: the UI runs in English (no French table, Tx unchanged)' ($r8.Lang -eq 'en' -and $ri8.Lang -eq 'en' -and (Get-UiLanguage) -eq 'en' -and (Tx 'Back to normal') -ceq 'Back to normal')
        $script:I18nIO.Culture = { throw 'no culture' }; Remove-Item Env:TRYHARD_LANG; $s.language = ''; $r7 = Resolve-UiLanguage
        T '11 Windows language unreadable: English' ($r7.Lang -eq 'en')
    } finally { $env:TRYHARD_LANG = $envWas; $script:I18nIO.Culture = { [string][Globalization.CultureInfo]::CurrentUICulture.Name } }

    # real French table from here on
    $s.language = 'fr'   # an explicit choice (the Windows language is never used)
    $ri = Initialize-I18n
    T "Initialize-I18n loads lang\fr ($($ri.Count) entries, $($ri.Ms) ms, no error)" ($ri.Lang -eq 'fr' -and $ri.Count -eq $tab.Table.Count -and @($ri.Errors).Count -eq 0)
    T 'Format-HotkeyLabel in French (display only)' ((Format-HotkeyLabel 'Ctrl + Shift + Space') -ceq 'Ctrl + Maj + Espace' -and (Format-HotkeyLabel 'Alt + F9') -ceq 'Alt + F9')
    $s.language = ''
    $r = Set-UiLanguage 'fr'
    T '11 Set-UiLanguage fr while French runs: saved, no restart' ($r.Ok -and $r.Changed -and -not $r.RestartNeeded -and $s.language -ceq 'fr')
    $r = Set-UiLanguage 'en'
    T '11 Set-UiLanguage en while French runs: restart needed' ($r.Ok -and $r.RestartNeeded -and $s.language -ceq 'en')
    $r = Set-UiLanguage 'de'
    T '11 Set-UiLanguage refuses an unknown language' (-not $r.Ok -and $s.language -ceq 'en')
    $script:Store.state.active = $true
    $rr = Restart-FastConfig
    T '11 restart refused while Active (nothing started)' (-not $rr.Ok -and $rr.Message -and $script:Launches.Count -eq 0)
    $script:Store.state.active = $false
    $rr = Restart-FastConfig
    T '11 restart refused in preview / test mode' (-not $rr.Ok -and $script:Launches.Count -eq 0)
    $script:Headless = $false
    try { $rr = Restart-FastConfig } finally { $script:Headless = $true }
    $cmd = if ($script:Launches.Count -eq 1) { [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String((([string]$script:Launches[0][1]) -split '-EncodedCommand ')[1])) } else { '' }
    T '11 restart: one hidden helper that waits for this process, drops the pin, starts FastConfig again' ($rr.Ok -and $script:Launches.Count -eq 1 -and ([string]$script:Launches[0][1]) -match '-WindowStyle Hidden' -and $cmd -match 'Remove-Item Env:TRYHARD_LANG' -and $cmd -match "Wait-Process -Id $PID" -and $cmd -match 'TryhardSwitch\.ps1')
    $script:Launches.Clear()
    # started by FastConfig.exe: the exe itself is started and waits for this process (/waitpid, src\host\Host.cs)
    $runWas = $script:I18nIO.Run; $exeWas = $env:FASTCONFIG_EXE
    $script:I18nIO.Run = { param([string]$Exe, [string]$Arguments) [void]$script:Launches.Add(@($Exe, $Arguments)) }
    $env:FASTCONFIG_EXE = (Get-Command powershell.exe).Source; $script:Headless = $false
    try { $rr = Restart-FastConfig } finally { $script:Headless = $true; $env:FASTCONFIG_EXE = $exeWas; $script:I18nIO.Run = $runWas }
    T '11 restart from the exe: started directly with /waitpid for this process, no PowerShell helper' ($rr.Ok -and $script:Launches.Count -eq 1 -and ([string]$script:Launches[0][1]) -ceq "/waitpid:$PID")
    $script:Launches.Clear()
    [void](Set-UiLanguage 'fr')

    # ================= 8 / 9. French walk of the real window =================
    Write-Host '-- French window'
    [L]::Record = $true; [L]::ClearMissing()
    Initialize-ProductSettings
    Initialize-GameProfiles
    Initialize-ShippedPresets '1440x1080'
    $script:Cur = if ($script:Store.working) { ConvertTo-Profile $script:Store.working } else { ConvertTo-Profile (@(Get-Presets)[0]) }
    $script:StartShot = $null
    Set-AppAccent $script:Store.settings.accent
    Initialize-DeferredSave
    $script:Store.settings.launchAfter = $false
    foreach ($gp0 in @($script:Store.settings.gameProfiles)) { if ($gp0 -and $gp0.PSObject.Properties['launchAfter']) { $gp0.launchAfter = $false } }
    Build-MainWindow
    $u = $script:UI
    Refresh-PresetList
    $script:FnWas = $false
    Sync-UiFromProfile
    $f = $script:Form
    $f.Show(); Pump 200
    T 'window off-screen, never activated' ($f.Left -le -30000 -and [Windows.Forms.Form]::ActiveForm -ne $f)

    $allCtl = { param($c) foreach ($x in $c.Controls) { $x; & $allCtl $x } }
    # Settings: language row
    Show-Page 'Settings'; Pump 50
    $names = @($u.SLang.Items | ForEach-Object { [string]$_ })
    T '8 Settings: language combo lists the autonyms' ($names.Count -eq 2 -and $names[0] -ceq 'English' -and $names[1] -ceq ('Fran' + [char]0x00E7 + 'ais') -and $u.SLang.SelectedIndex -eq 1)
    T '8 Settings: row label in French, no pending note' (@(& $allCtl $u.SLang.Parent | Where-Object { $_.Text -ceq 'Langue' }).Count -ge 1 -and -not $u.SLangNote.Visible -and -not $u.SLangRestart.Visible)
    $u.SLang.SelectedIndex = 0; [void](Set-UiLanguage 'en'); Sync-SettingsLanguage
    T '8 Settings: another language shows Restart to apply / Restart now in French' ($u.SLangNote.Visible -and $u.SLangRestart.Visible -and $u.SLangRestart.Enabled -and $u.SLangRestart.Text -ceq ('Red' + $E + 'marrer') -and $u.SLangNote.Text -ceq ('Red' + $E + 'marre pour appliquer.'))
    $script:Store.state.active = $true; Sync-SettingsLanguage
    T '8 Settings: while Active the restart button is off and says why' (-not $u.SLangRestart.Enabled -and $u.SLangNote.Text -ceq ('Reviens d' + [char]0x2019 + 'abord ' + [char]0x00E0 + ' la normale'))
    $script:Store.state.active = $false
    [void](Set-UiLanguage 'fr'); Sync-SettingsLanguage
    T '8 Settings: back to the running language hides the note' (-not $u.SLangNote.Visible -and -not $u.SLangRestart.Visible -and $u.SLang.SelectedIndex -eq 1)

    # first run, step 0
    $script:Store.settings.language = ''
    $script:FrLangStepForce = $null
    T '8 step 0 not shown when a language is pinned for the run (tests, -Shots -Lang)' (-not (Test-FirstRunLanguageStep))
    $script:FrLangStepForce = $true
    Show-FirstRun; Pump
    T '8 step 0: Language / Langue first, two tiles, Next in French, no Skip' ($script:FrStep -eq 'language' -and $u.FrLangTiles.Count -eq 2 -and $u.FrGo.Text -ceq 'Suivant' -and -not $u.FrBack.Visible)
    T '8 step 0: the running language is preselected, no restart hint' ($u.FrLangTiles['fr'].Selected -and -not $u.FrLangTiles['en'].Selected -and -not $u.FrLangHint.Text)
    Select-FirstRunLanguage 'en'
    T '8 step 0: picking English says it restarts in English' ($u.FrLangTiles['en'].Selected -and -not $u.FrLangTiles['fr'].Selected -and $u.FrLangHint.Text -ceq 'FastConfig restarts in English.')
    $res = Complete-FirstRunLanguage
    T '8 step 0: another language in preview mode cannot restart: stays on step 0, choice saved' ($res -eq 'failed' -and $script:FrStep -eq 'language' -and $script:Store.settings.language -ceq 'en' -and $script:Launches.Count -eq 0)
    $script:QuitCalls = 0
    function Invoke-UiQuit([bool]$Force = $false, [switch]$NoClose) { $script:QuitCalls++ }
    $script:Headless = $false
    try { $res = Complete-FirstRunLanguage } finally { $script:Headless = $true }
    T '8 step 0: another language restarts FastConfig (helper started, app quits)' ($res -eq 'restart' -and $script:Launches.Count -eq 1 -and $script:QuitCalls -eq 1 -and -not (Test-FirstRunShown))
    $script:Launches.Clear()
    Show-FirstRun; Pump
    Select-FirstRunLanguage 'fr'
    $res = Complete-FirstRunLanguage
    $afterLang = $script:FrStep
    T '8 step 0: the running language goes on to the games question' ($res -eq 'continue' -and $afterLang -eq 'games' -and $script:FrStep -eq 'games' -and $u.FrFort -and $script:Store.settings.language -ceq 'fr' -and -not $u.FrLangTiles)
    Close-FirstRun
    $script:FrLangStepForce = $false
    Show-FirstRun; Pump
    T '8 language already chosen: the first run starts at the games question' ($script:FrStep -eq 'games')
    Close-FirstRun
    $script:FrLangStepForce = $null

    # pages of done packages: no raw English, no clipped text
    $rev = @{}; foreach ($k in $tab.Table.Keys) { if ($k -notmatch '[#|]' -and $tab.Table[$k] -cne $k) { $rev[$k] = $true } }
    $walkPages = @($done | ForEach-Object { $_.Pages } | Where-Object { $_ })
    $raw = New-Object Collections.Generic.List[string]; $clip = New-Object Collections.Generic.List[string]
    foreach ($pg in $walkPages) {
        try { Show-Page $pg; Pump 50 } catch { $raw.Add("$pg (cannot open: $($_.Exception.Message))"); continue }
        $host0 = $null; if ($script:Pages -and $script:Pages.Contains([string]$script:CurrentPage)) { $host0 = $script:Pages[[string]$script:CurrentPage] }; if (-not $host0) { $host0 = $f }
        foreach ($c in @(& $allCtl $host0)) {
            if (-not $c.Visible -or $c -is [Windows.Forms.TextBoxBase] -or $c -is [Windows.Forms.ComboBox]) { continue }
            $tx = [string]$c.Text; if (-not $tx) { continue }
            if ($rev.ContainsKey($tx)) { $raw.Add("$pg/$($c.GetType().Name): $tx") }
            if ($c -is [Windows.Forms.Label] -and ($c.AutoSize -or $c.AutoEllipsis)) { continue }
            if ($tx.Contains("`n") -or $c.Height -ge 2 * $c.Font.Height) { continue }
            $w = [Windows.Forms.TextRenderer]::MeasureText($tx, $c.Font).Width
            if ($w -gt $c.Width -and $tx.Length -gt 1) { $clip.Add("$pg/$($c.GetType().Name): $tx ($w > $($c.Width))") }
        }
    }
    TL "8 pages of done packages show no raw English ($(($walkPages) -join ', '))" $raw
    TI '9 no clipped text on the pages of done packages (French)' $clip
    TI '8 no missing key of a done package during the walk' @([L]::MissingKeys() | Where-Object { $doneKeys.ContainsKey($_) })
    $allMiss = @([L]::MissingKeys()); Write-Host "   (info) keys missing during the walk, all packages: $($allMiss.Count)"
    T 'never started or stopped the game' (@($script:Calls).Count -eq 0)
} catch {
    $script:Fail++; Write-Host "  FAIL exception: $($_.Exception.Message) $($_.InvocationInfo.PositionMessage)" -ForegroundColor Red
    $ie = $_.Exception; while ($ie.InnerException) { $ie = $ie.InnerException }; if ($ie.PSObject.Properties['ErrorRecord'] -and $ie.ErrorRecord) { Write-Host "  at $($ie.ErrorRecord.ScriptStackTrace)" -ForegroundColor Red }
} finally {
    try { Flush-StoreSave } catch { }
    try { [void](Close-AllOverlayWindows) } catch { }
    try { $script:Quitting = $true; if ($script:UI.Tray) { $script:UI.Tray.Visible = $false; $script:UI.Tray.Dispose() }; if ($script:Form -and -not $script:Form.IsDisposed) { $script:Form.Close() } } catch { }
    try { if (Test-Path (Join-Path $data 'bin')) { Remove-Item $binCache -Recurse -Force -ErrorAction SilentlyContinue; Copy-Item (Join-Path $data 'bin') $binCache -Recurse -Force } } catch { }
    Remove-Item $data -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host "i18n tests: $($script:Pass) passed, $($script:Fail) failed"
exit $(if ($script:Fail) { 1 } else { 0 })
