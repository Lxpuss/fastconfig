# Macros : un declencheur (raccourci global) qui lance une action. Logique pure, sans interface.
#   macro = { name, trigger, action, arg, enabled }
# Les actions qui ne pilotent que l'appli ne sont jamais bloquees. L'envoi de touches ('keys') est bloque
# tant qu'un jeu protege par un anti-triche est ouvert, sauf si settings.macroKeysInGames est active (a ses risques).

$script:MacroMaxCount = 30
$script:MacroMaxName = 40

$script:MacroActions = @(
    [pscustomobject]@{ Id = 'activate';       Label = 'Enable Tryhard mode';               NeedsArg = $false }
    [pscustomobject]@{ Id = 'deactivate';     Label = 'Back to normal';                    NeedsArg = $false }
    [pscustomobject]@{ Id = 'toggleScreen';   Label = 'Toggle screen and image';           NeedsArg = $false }
    [pscustomobject]@{ Id = 'toggleCrosshair'; Label = 'Show or hide crosshair';            NeedsArg = $false }
    [pscustomobject]@{ Id = 'preset';         Label = 'Load a preset';                     NeedsArg = $true }
    [pscustomobject]@{ Id = 'launch';         Label = 'Launch a program or link';          NeedsArg = $true }
    [pscustomobject]@{ Id = 'keys';           Label = 'Send key presses';                  NeedsArg = $true }
)

# Jeux proteges par un anti-triche (nom de processus sans .exe). Le processus Fortnite de l'appli est ajoute en plus.
$script:MacroProtectedProcs = @('FortniteClient-Win64-Shipping', 'VALORANT-Win64-Shipping', 'r5apex', 'RainbowSix')

$script:KeyMods = @{ ctrl = 0x11; alt = 0x12; maj = 0x10; shift = 0x10 }
$script:KeyNames = @{
    enter = 0x0D; entree = 0x0D; tab = 0x09; esc = 0x1B; echap = 0x1B; space = 0x20; espace = 0x20
    backspace = 0x08; suppr = 0x2E; delete = 0x2E; insert = 0x2D; home = 0x24; debut = 0x24; end = 0x23; fin = 0x23
    pageup = 0x21; pagedown = 0x22; up = 0x26; haut = 0x26; down = 0x28; bas = 0x28
    left = 0x25; gauche = 0x25; right = 0x27; droite = 0x27
}

function Get-MacroActionById([string]$Id) { $script:MacroActions | Where-Object { $_.Id -eq $Id } | Select-Object -First 1 }

# ---------- Declencheur (meme format que settings.hotkey : "Ctrl + Alt + 1") ----------
function ConvertTo-MacroSpec($Text) {
    if ($Text -isnot [string]) { return $null }
    $t = $Text.Trim()
    if ($t.Length -eq 0 -or $t.Length -gt 40) { return $null }
    $mods = 0; $vk = 0
    foreach ($part in ($t -split '\+')) {
        $p = $part.Trim().ToLowerInvariant()
        if ($p -eq '') { return $null }
        $bit = 0
        switch ($p) { 'alt' { $bit = 1 } 'ctrl' { $bit = 2 } 'maj' { $bit = 4 } 'shift' { $bit = 4 } 'win' { $bit = 8 } }
        if ($bit -ne 0) {
            if (($mods -band $bit) -ne 0) { return $null }
            $mods = $mods -bor $bit
            continue
        }
        if ($vk -ne 0) { return $null }
        if ($p -match '^[a-z0-9]$') { $vk = [int][char]$p.ToUpperInvariant() }
        elseif ($p -match '^f(\d{1,2})$') {
            $n = [int]$Matches[1]
            if ($n -lt 1 -or $n -gt 24) { return $null }
            $vk = 0x6F + $n
        } else { return $null }
    }
    if ($mods -eq 0 -or $vk -eq 0) { return $null }
    $names = New-Object Collections.Generic.List[string]
    if ($mods -band 2) { $names.Add('Ctrl') }
    if ($mods -band 1) { $names.Add('Alt') }
    if ($mods -band 4) { $names.Add('Shift') }
    if ($mods -band 8) { $names.Add('Win') }
    $keyName = if ($vk -ge 0x70 -and $vk -le 0x87) { 'F' + ($vk - 0x6F) } else { [string][char]$vk }
    $names.Add($keyName)
    [pscustomobject]@{ Mods = $mods; Vk = $vk; Text = ($names -join ' + ') }
}

# ---------- Sequence de touches : "Ctrl+C" (ensemble) ou "F5,F6" (a la suite) ----------
function ConvertTo-KeySequence($Text) {
    if ($Text -isnot [string]) { return $null }
    $t = $Text.Trim()
    if ($t.Length -eq 0 -or $t.Length -gt 80) { return $null }
    $steps = New-Object Collections.Generic.List[object]
    foreach ($stepText in ($t -split ',')) {
        $mods = New-Object Collections.Generic.List[int]
        $keys = New-Object Collections.Generic.List[int]
        foreach ($tok in ($stepText -split '\+')) {
            $k = $tok.Trim().ToLowerInvariant()
            if ($k -eq '') { return $null }
            if ($script:KeyMods.ContainsKey($k)) { $mods.Add([int]$script:KeyMods[$k]) }
            elseif ($script:KeyNames.ContainsKey($k)) { $keys.Add([int]$script:KeyNames[$k]) }
            elseif ($k -match '^[a-z0-9]$') { $keys.Add([int][char]$k.ToUpperInvariant()) }
            elseif ($k -match '^f(\d{1,2})$' -and [int]$Matches[1] -ge 1 -and [int]$Matches[1] -le 24) { $keys.Add(0x6F + [int]$Matches[1]) }
            else { return $null }
        }
        if ($keys.Count -eq 0 -or ($mods.Count + $keys.Count) -gt 4) { return $null }
        $steps.Add([int[]](@($mods) + @($keys)))
        if ($steps.Count -gt 10) { return $null }
    }
    [pscustomobject]@{ Steps = $steps.ToArray(); Text = $t }
}

# ---------- Validation stricte d'une macro ----------
# Retourne { Macro ; Error } : Macro est la version normalisee (ou $null), Error un message en francais.
function Resolve-Macro($Raw) {
    $fail = { param($m) [pscustomobject]@{ Macro = $null; Error = $m } }
    if ($null -eq $Raw) { return & $fail 'Empty macro.' }
    $name = $Raw.name; $trig = $Raw.trigger; $act = $Raw.action; $arg = $Raw.arg; $en = $Raw.enabled
    if ($name -isnot [string]) { return & $fail 'Give the macro a name.' }
    $name = $name.Trim()
    if ($name.Length -eq 0) { return & $fail 'Give the macro a name.' }
    if ($name.Length -gt $script:MacroMaxName) { return & $fail "Name is too long (max $($script:MacroMaxName) characters)." }
    if ($name -match '[\x00-\x1F\x7F]') { return & $fail 'The name contains a forbidden character.' }
    $spec = ConvertTo-MacroSpec $trig
    if (-not $spec) { return & $fail 'Invalid trigger: use Ctrl, Alt, Shift or Win with a letter, a digit or F1 to F12, for example Ctrl + Alt + 1.' }
    if ($act -isnot [string] -or -not (Get-MacroActionById $act)) { return & $fail 'Unknown action.' }
    if ($null -ne $en -and $en -isnot [bool]) { return & $fail 'Invalid enabled value.' }
    $enabled = if ($null -eq $en) { $true } else { [bool]$en }
    $a = if ($null -eq $arg) { '' } elseif ($arg -is [string]) { $arg.Trim() } else { return & $fail 'Invalid argument.' }
    if ($a -match '[\x00-\x1F\x7F]') { return & $fail 'The argument contains a forbidden character.' }
    switch ($act) {
        'preset' {
            if ($a.Length -eq 0) { return & $fail 'Choose the preset to load.' }
            if ($a.Length -gt 60) { return & $fail 'Preset name is too long.' }
        }
        'launch' {
            if ($a.Length -ge 2 -and $a.StartsWith('"') -and $a.EndsWith('"')) { $a = $a.Substring(1, $a.Length - 2).Trim() }
            if ($a.Length -eq 0) { return & $fail 'Enter the program or link to launch.' }
            if ($a.Length -gt 260) { return & $fail 'Path or link is too long (max 260 characters).' }
            if ($a -match '^https?://') {
                $u = $null
                if (-not [Uri]::TryCreate($a, [UriKind]::Absolute, [ref]$u) -or -not $u.Host -or $a -match '\s') { return & $fail 'Invalid link (http:// or https:// expected, no spaces).' }
            } else {
                $bad = $false
                try { $bad = ($a.IndexOfAny([IO.Path]::GetInvalidPathChars()) -ge 0) -or -not ($a -match '^([A-Za-z]:\\|\\\\)') } catch { $bad = $true }
                if ($bad) { return & $fail 'Invalid path: enter a full path (C:\...) or an http(s) link.' }
            }
        }
        'keys' {
            if (-not (ConvertTo-KeySequence $a)) { return & $fail 'Invalid keys. Examples: Ctrl+C (together) or F5,F6 (in sequence). Max 10 steps and 4 keys per step.' }
        }
        default { $a = '' }
    }
    [pscustomobject]@{ Macro = [pscustomobject]@{ name = $name; trigger = $spec.Text; action = [string]$act; arg = $a; enabled = $enabled }; Error = '' }
}

function ConvertTo-Macro($Raw) { (Resolve-Macro $Raw).Macro }

# Liste lue depuis le fichier : tout ce qui est invalide ou en double (nom ou declencheur) est ecarte.
function ConvertTo-MacroList($Raw) {
    $out = New-Object Collections.Generic.List[object]
    $names = @{}; $trigs = @{}
    foreach ($r in @($Raw)) {
        if ($out.Count -ge $script:MacroMaxCount) { break }
        $m = ConvertTo-Macro $r
        if (-not $m) { continue }
        $nk = $m.name.ToLowerInvariant()
        if ($names.ContainsKey($nk) -or $trigs.ContainsKey($m.trigger)) { continue }
        $names[$nk] = $true; $trigs[$m.trigger] = $true
        $out.Add($m)
    }
    return $out.ToArray()   # l'appelant fait @(...)
}

# ---------- Stockage ----------
function Get-Macros { if ($script:Store -and $script:Store.PSObject.Properties['macros']) { @($script:Store.macros) } else { @() } }

# Message de conflit (ou $null) pour ce declencheur : identique au raccourci principal ou a une autre macro.
function Get-MacroConflict($Macro, [string]$ExceptName = '') {
    $spec = ConvertTo-MacroSpec $Macro.trigger
    if (-not $spec) { return $null }
    $hk = ConvertTo-MacroSpec $script:Store.settings.hotkey
    if ($hk -and $hk.Mods -eq $spec.Mods -and $hk.Vk -eq $spec.Vk) { return "This shortcut is already the main Tryhard shortcut (Settings). Pick another one." }
    foreach ($o in @(Get-Macros)) {
        if ($ExceptName -and $o.name -eq $ExceptName) { continue }
        if ($o.trigger -eq $spec.Text) { return "This shortcut is already used by the macro '$($o.name)'." }
    }
    return $null
}

# Ajoute (OriginalName vide) ou remplace la macro OriginalName. Retourne { Ok ; Message ; Macro }.
function Save-Macro($Raw, [string]$OriginalName = '') {
    $res = [pscustomobject]@{ Ok = $false; Message = ''; Macro = $null }
    $r = Resolve-Macro $Raw
    if (-not $r.Macro) { $res.Message = $r.Error; return $res }
    $m = $r.Macro
    $list = @(Get-Macros)
    $idx = -1
    if ($OriginalName) {
        for ($i = 0; $i -lt $list.Count; $i++) { if ($list[$i].name -eq $OriginalName) { $idx = $i; break } }
        if ($idx -lt 0) { $res.Message = "The macro '$OriginalName' no longer exists."; return $res }
    } elseif ($list.Count -ge $script:MacroMaxCount) {
        $res.Message = "Limit reached: $($script:MacroMaxCount) macros maximum."; return $res
    }
    for ($i = 0; $i -lt $list.Count; $i++) {
        if ($i -ne $idx -and $list[$i].name -ieq $m.name) { $res.Message = "A macro is already named '$($m.name)'."; return $res }
    }
    $except = if ($idx -ge 0) { $list[$idx].name } else { '' }
    $conf = Get-MacroConflict $m $except
    if ($conf) { $res.Message = $conf; return $res }
    if ($idx -ge 0) { $list[$idx] = $m } else { $list = $list + $m }
    $script:Store.macros = @($list)
    Save-Store
    $res.Ok = $true; $res.Macro = $m
    return $res
}

function Remove-Macro([string]$Name) {
    $list = @(Get-Macros)
    $keep = @($list | Where-Object { $_.name -ne $Name })
    $script:Store.macros = @($keep)
    Save-Store
    return ($keep.Count -lt $list.Count)
}

# ---------- Texte affiche dans la liste ----------
function Get-MacroSummary($Macro) {
    switch ($Macro.action) {
        'preset' { return "Load preset $($Macro.arg)" }
        'launch' {
            $a = [string]$Macro.arg
            if ($a -match '^https?://') { try { return "Open $(([Uri]$a).Host)" } catch { return 'Open a link' } }
            return "Launch $([IO.Path]::GetFileName($a.TrimEnd('\')))"
        }
        'keys' { return "Send $($Macro.arg)" }
        default { $a = Get-MacroActionById $Macro.action; if ($a) { return $a.Label } else { return '?' } }
    }
}

function Format-MacroLine($Macro) { "$($Macro.trigger)  →  $(Get-MacroSummary $Macro)" }

# ---------- Protection anti-triche pour l'envoi de touches ----------
function Get-MacroProtectedProcesses { @(@($script:App.FortniteProc) + $script:MacroProtectedProcs | Where-Object { $_ } | Select-Object -Unique) }

# IsRunning : scriptblock { param($nom) } injectable (tests) ; par defaut on regarde les vrais processus.
function Find-ProtectedGameRunning([scriptblock]$IsRunning = $null) {
    foreach ($n in (Get-MacroProtectedProcesses)) {
        $on = if ($IsRunning) { [bool](& $IsRunning $n) } else { @(Get-Process -Name $n -ErrorAction SilentlyContinue).Count -gt 0 }
        if ($on) { return $n }
    }
    return $null
}

function Test-MacroKeysAllowed([scriptblock]$IsRunning = $null) {
    $r = [pscustomobject]@{ Allowed = $true; Reason = ''; Game = $null }
    if ($script:Store.settings.macroKeysInGames) { return $r }
    $g = Find-ProtectedGameRunning $IsRunning
    if ($g) {
        $r.Allowed = $false; $r.Game = $g
        $r.Reason = "Key sending blocked: an anti-cheat protected game is open ($g). You can lift this block on the Macros page, at your own risk."
    }
    return $r
}

# Envoi reel des touches (jamais appele par les tests : ils injectent leur propre fonction).
function Send-KeySequence($Seq) {
    [void][KeySender]::WaitModifiersReleased(1500)
    foreach ($s in $Seq.Steps) { [void][KeySender]::Press([int[]]$s); Start-Sleep -Milliseconds 40 }
}

# ---------- Execution ----------
# Hooks (hashtable de scriptblocks) : Activate, Deactivate, ToggleScreen, ToggleCrosshair {retourne $true si affiche},
# LoadPreset {param($nom)}, Launch {param($cible)}, SendKeys {param($sequence)}. Retourne { Ok ; Message ; Blocked }.
function Invoke-Macro($Macro, [hashtable]$Hooks = @{}) {
    $res = [pscustomobject]@{ Ok = $true; Message = ''; Blocked = $false }
    $r = Resolve-Macro $Macro
    if (-not $r.Macro) { $res.Ok = $false; $res.Message = $r.Error; return $res }
    $m = $r.Macro
    if (-not $script:Store.settings.macrosEnabled) { $res.Ok = $false; $res.Message = 'Macros are disabled.'; return $res }
    if (-not $m.enabled) { $res.Ok = $false; $res.Message = 'This macro is disabled.'; return $res }
    $need = @{ activate = 'Activate'; deactivate = 'Deactivate'; toggleScreen = 'ToggleScreen'; toggleCrosshair = 'ToggleCrosshair'; preset = 'LoadPreset'; launch = 'Launch'; keys = 'SendKeys' }[$m.action]
    if (-not $Hooks[$need]) { $res.Ok = $false; $res.Message = 'Action unavailable.'; return $res }
    try {
        switch ($m.action) {
            'activate'   { & $Hooks.Activate }
            'deactivate' { & $Hooks.Deactivate }
            'toggleScreen' { & $Hooks.ToggleScreen }
            'toggleCrosshair' {
                $shown = & $Hooks.ToggleCrosshair
                $res.Message = if ($shown) { 'Crosshair shown' } else { 'Crosshair hidden' }
            }
            'preset' {
                $p = @(Get-Presets) | Where-Object { $_.name -eq $m.arg } | Select-Object -First 1
                if (-not $p) { $res.Ok = $false; $res.Message = "The preset '$($m.arg)' no longer exists." }
                else { & $Hooks.LoadPreset $m.arg }
            }
            'launch' {
                if ($m.arg -notmatch '^https?://' -and -not (Test-Path -LiteralPath $m.arg)) { $res.Ok = $false; $res.Message = "Not found: $($m.arg)" }
                else { & $Hooks.Launch $m.arg; $res.Message = 'Launched' }
            }
            'keys' {
                $gate = Test-MacroKeysAllowed $Hooks.IsRunning
                if (-not $gate.Allowed) { $res.Ok = $false; $res.Blocked = $true; $res.Message = $gate.Reason }
                else { & $Hooks.SendKeys (ConvertTo-KeySequence $m.arg); $res.Message = "Keys sent: $($m.arg)" }
            }
        }
    } catch {
        Write-Log ERROR "Macro '$($m.name)': $($_.Exception.Message)"
        $res.Ok = $false; $res.Message = "Error: $($_.Exception.Message)"
    }
    return $res
}
