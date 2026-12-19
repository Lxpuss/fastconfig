# Language layer, PowerShell side (docs\I18N-PLAN.md; rules for the extraction packages: docs\I18N-WORKERS.md).
# The table lives in the C# class [L] (src\ui\I18n.cs, loaded by Initialize-I18n from lang\<lang>\*.json).
#   Tx 'Back to normal'                 -> translated text (English when no entry, no table or before Initialize-I18n)
#   Tx 'Off' -C mode                    -> looks up "Off#mode"
#   Tx 'Starts {0} after {1} s' $g $s   -> translated, then formatted with the UI culture (invariant in English)
#   Txn $n '{0} app closed' '{0} apps closed' [more args as {1}...]
#   Format-Num / Format-Pct / Format-UiBytes / Format-UiDate / Format-HotkeyLabel: display only (files stay invariant).
# Safe before init: until Initialize-I18n ran (core-only tests, -Reset before the store) everything returns English,
# formatted with the invariant culture, and never throws (even when [L] is not compiled).
# Loaded by src\core\Paths.ps1 (first core file everywhere: app, tests, helpers), so every file can call Tx.
# Language: $env:TRYHARD_LANG (tests, -Shots -Lang) > settings.language (an explicit choice) > English. The Windows display
# language is never used: a French Windows still gets English until the player picks French.
# Switching = saved + restart (pages are built once): Set-UiLanguage, Restart-FastConfig.

$script:I18nReady = $false
$script:I18nInv = [Globalization.CultureInfo]::InvariantCulture
$script:I18nLangDir = Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) 'lang'
$script:UiLanguageIds = @('en', 'fr')
$script:UiLanguagePicker = $false   # V1: English only, the language rows (first run, Settings) are hidden; lang\ is kept for later
# Language names are autonyms, never translated.
$script:UiLanguageNames = @{ en = 'English'; fr = "Fran$([char]0x00E7)ais" }   # i18n-ok
# Hotkey words shown translated (display only; the stored hotkey text never changes). Keys "<word>#key" in common.json.
$script:HotkeyWordKeys = @('Shift', 'Space', 'Enter', 'Esc', 'Escape', 'Del', 'Delete', 'Ins', 'Insert', 'Backspace', 'Home', 'End', 'PageUp', 'PageDown', 'Left', 'Right', 'Up', 'Down', 'Tab', 'Win')   # i18n: keys#key
# Replaceable by tests: Windows display language, and the hidden relaunch helper.
$script:I18nIO = @{
    Culture = { [string][Globalization.CultureInfo]::CurrentUICulture.Name }
    Launch  = { param([string]$Exe, [string]$Arguments) Start-Process -FilePath $Exe -ArgumentList $Arguments -WindowStyle Hidden }
    Run     = { param([string]$Exe, [string]$Arguments) Start-Process -FilePath $Exe -ArgumentList $Arguments }   # FastConfig.exe itself: not hidden
}

function Tx([string]$Key) {
    $ctx = ''; $fa = $args
    if ($fa.Count -ge 2 -and $fa[0] -is [string] -and $fa[0] -ceq '-C') {
        $ctx = [string]$fa[1]
        $fa = if ($fa.Count -gt 2) { $fa[2..($fa.Count - 1)] } else { @() }
    }
    if ($script:I18nReady) {
        $s = if ($ctx) { [L]::T($Key, $ctx) } else { [L]::T($Key) }
        $cul = [L]::Culture
    } else { $s = $Key; $cul = $script:I18nInv }
    if ($fa.Count -eq 0) { return $s }
    $fa = ConvertTo-I18nArgs $fa
    try { return [string]::Format($cul, $s, [object[]]$fa) }
    catch { try { return [string]::Format($script:I18nInv, $Key, [object[]]$fa) } catch { return $Key } }
}

# Format arguments without their PowerShell wrapper: a wrapped number would ignore the UI culture (1.5, not 1,5).
function ConvertTo-I18nArgs($A) {
    $o = New-Object object[] (@($A).Count); $i = 0
    foreach ($x in @($A)) { $o[$i] = $(if ($null -ne $x) { $x.PSObject.BaseObject } else { $null }); $i++ }
    return ,$o
}

function Txn([long]$N, [string]$One, [string]$Other) {
    if ($script:I18nReady) { $s = [L]::Pick($N, $One, $Other); $cul = [L]::Culture }
    else { $s = if ($N -eq 1) { $One } else { $Other }; $cul = $script:I18nInv }
    $all = New-Object object[] ($args.Count + 1)
    $all[0] = $N; for ($i = 0; $i -lt $args.Count; $i++) { $all[$i + 1] = $args[$i] }
    $all = ConvertTo-I18nArgs $all
    try { return [string]::Format($cul, $s, $all) }
    catch { try { return [string]::Format($script:I18nInv, $(if ($N -eq 1) { $One } else { $Other }), $all) } catch { return $One } }
}

function Format-Num([double]$Value, [string]$Format = '0') {
    if ($script:I18nReady) { return [L]::Num($Value, $Format) }
    return $Value.ToString($Format, $script:I18nInv)
}
function Format-Pct([double]$Value, [string]$Format = '0') {
    if ($script:I18nReady) { return [L]::Pct($Value, $Format) }
    return $Value.ToString($Format, $script:I18nInv) + '%'
}
# Named Format-UiBytes: Format-Bytes (src\core\Performance.ps1) is the existing English one (same English output).
function Format-UiBytes([long]$Bytes) {
    if ($script:I18nReady) { return [L]::Bytes($Bytes) }
    if ($Bytes -ge 1GB) { return ('{0} GB' -f ($Bytes / 1GB).ToString('0.0', $script:I18nInv)) }   # i18n-ok
    if ($Bytes -ge 1MB) { return ('{0} MB' -f ($Bytes / 1MB).ToString('0.0', $script:I18nInv)) }   # i18n-ok
    if ($Bytes -ge 1KB) { return ('{0} KB' -f ($Bytes / 1KB).ToString('0', $script:I18nInv)) }   # i18n-ok
    return "$Bytes bytes"   # i18n-ok
}
function Format-UiDate([datetime]$Date, [string]$Format = 'd MMM yyyy') {   # i18n-ok
    if ($script:I18nReady) { return [L]::Date($Date, $Format) }
    return $Date.ToString($Format, $script:I18nInv)
}
# 'Ctrl + Shift + Space' -> 'Ctrl + Maj + Espace' in French. Display only: never save the result.
function Format-HotkeyLabel([string]$Text) {
    if (-not $Text -or -not $script:I18nReady -or [L]::Lang -eq 'en') { return $Text }
    $parts = $Text -split ' \+ '
    for ($i = 0; $i -lt $parts.Count; $i++) { if ($script:HotkeyWordKeys -ccontains $parts[$i]) { $parts[$i] = [L]::T($parts[$i], 'key') } }
    return ($parts -join ' + ')
}

# ---------- language choice ----------
function ConvertTo-UiLanguageId($Value) {
    if ($Value -isnot [string]) { return '' }
    $v = $Value.Trim().ToLowerInvariant()
    if ($script:UiLanguageIds -ccontains $v) { return $v }
    return ''
}
# Language that is running now ('en' before Initialize-I18n).
function Get-UiLanguage { if ($script:I18nReady) { return [L]::Lang }; return 'en' }
# Saved choice: '' (never chosen) | 'en' | 'fr'.
function Get-UiLanguageSetting {
    $s = $null; if ($script:Store) { $s = $script:Store.settings }
    if (-not $s -or -not $s.PSObject.Properties['language']) { return '' }
    return (ConvertTo-UiLanguageId $s.language)
}
function Get-UiLanguageChoices { foreach ($id in $script:UiLanguageIds) { [pscustomobject]@{ Id = $id; Name = [string]$script:UiLanguageNames[$id] } } }
# env > saved choice > English. Never the Windows language. Source: env | setting | default | v1.
function Resolve-UiLanguage {
    $e = ConvertTo-UiLanguageId ([string]$env:TRYHARD_LANG)
    if ($e) { return [pscustomobject]@{ Lang = $e; Source = 'env' } }
    # V1 (docs\V1-PLAN.md): English only, no picker; a saved choice or a French Windows no longer switches the language
    if (-not $script:UiLanguagePicker) { return [pscustomobject]@{ Lang = 'en'; Source = 'v1' } }
    $s = Get-UiLanguageSetting
    if ($s) { return [pscustomobject]@{ Lang = $s; Source = 'setting' } }
    return [pscustomobject]@{ Lang = 'en'; Source = 'default' }
}
# After Import-Store. Loads the table of the resolved language. Without [L] (not compiled) English stays on.
function Initialize-I18n([string]$Folder = '') {
    if (-not $Folder) { $Folder = $script:I18nLangDir }
    $want = Resolve-UiLanguage
    $r = [pscustomobject]@{ Lang = 'en'; Wanted = $want.Lang; Source = $want.Source; Count = 0; Ms = 0.0; Errors = @() }
    if (-not ('L' -as [type])) { $script:I18nReady = $false; return $r }
    try {
        $r.Count = [L]::Load($Folder, $want.Lang)
        $r.Lang = [L]::Lang; $r.Ms = [Math]::Round([L]::LoadMs, 2); $r.Errors = @([L]::Errors())
        $script:I18nReady = $true
    } catch { $script:I18nReady = $false; $r.Errors = @($_.Exception.Message) }
    if (Test-Path Function:\Write-Log) {
        try {
            Write-Log INFO ("Language {0} ({1}, wanted {2}): {3} entries in {4} ms" -f $r.Lang, $r.Source, $r.Wanted, $r.Count, $r.Ms)
            foreach ($e in @($r.Errors)) { Write-Log WARN "Language file: $e" }
        } catch { }
    }
    return $r
}
# Saves the choice. RestartNeeded: the running language is another one (pages are built once: restart to apply).
function Set-UiLanguage([string]$Lang) {
    $id = ConvertTo-UiLanguageId $Lang
    $r = [pscustomobject]@{ Ok = $false; Lang = $id; Changed = $false; RestartNeeded = $false }
    if (-not $id -or -not $script:Store) { return $r }
    $s = $script:Store.settings
    $r.Changed = ((Get-UiLanguageSetting) -cne $id)
    $s | Add-Member -NotePropertyName language -NotePropertyValue $id -Force
    if ($r.Changed -and (Test-Path Function:\Save-Store)) { Save-Store }
    $r.Ok = $true
    $r.RestartNeeded = ($id -cne (Get-UiLanguage))
    return $r
}
# Closes nothing itself: on Ok the caller quits (Invoke-UiQuit $true). A hidden helper waits for this process to end,
# then starts FastConfig again (FastConfig.exe when started by it, else TryhardSwitch.ps1). Refused while Active, like
# the admin restart (src\core\Boost.ps1 Start-BoostAdminRestart), and in preview / test mode.
function Restart-FastConfig {
    $r = [pscustomobject]@{ Ok = $false; Message = '' }
    if ($script:Store -and $script:Store.state.active) { $r.Message = (Tx 'Go back to normal first, then restart.'); return $r }
    if ($script:Headless) { $r.Message = 'not in preview mode'; return $r }   # i18n-ok
    $q = { param([string]$s) "'" + ($s -replace "'", "''") + "'" }
    $exe = [string]$env:FASTCONFIG_EXE
    if ($exe -and (Test-Path -LiteralPath $exe)) {
        # FastConfig.exe does the waiting itself (/waitpid, src\host\Host.cs, which also drops the language pin): no
        # PowerShell helper to start first
        try {
            & $script:I18nIO.Run $exe "/waitpid:$PID"
            $r.Ok = $true; $r.Message = (Tx 'Restarting FastConfig.')
            if (Test-Path Function:\Write-Log) { Write-Log INFO 'Restart requested (language)' }
        } catch { $r.Message = (Tx 'Couldn''t restart FastConfig. Details in the log.'); if (Test-Path Function:\Write-Log) { Write-Log WARN "Restart: $($_.Exception.Message)" } }
        return $r
    }
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
    if ($script:Root) { $root = $script:Root }
    $arg = "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$(Join-Path $root 'TryhardSwitch.ps1')`""
    $start = "Start-Process -FilePath $(& $q $ps) -ArgumentList $(& $q $arg) -WindowStyle Hidden"   # i18n-ok
    # the saved language applies: a pin of this process (tests, -Lang) is not passed on
    $cmd = "Remove-Item Env:TRYHARD_LANG -ErrorAction SilentlyContinue; try { Wait-Process -Id $PID -Timeout 60 -ErrorAction Stop } catch { }; $start"   # i18n-ok
    $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
    $helper = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    try {
        & $script:I18nIO.Launch $helper "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -EncodedCommand $enc"
        $r.Ok = $true; $r.Message = (Tx 'Restarting FastConfig.')
        if (Test-Path Function:\Write-Log) { Write-Log INFO 'Restart requested (language)' }
    } catch { $r.Message = (Tx 'Couldn''t restart FastConfig. Details in the log.'); if (Test-Path Function:\Write-Log) { Write-Log WARN "Restart: $($_.Exception.Message)" } }
    return $r
}
