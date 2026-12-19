# The player's real Fortnite key bindings, read-only from ClientSettings.Sav (needs src\core\CrossLib.ps1: the shared,
# never-locking read Read-CrossFileBytes, the Unreal tag reader Get-SavTagValue and Get-FortniteSettingsPath).
#
# Where they are (Fortnite 43.x): UserBindingsPerSubGame = map ESubGame -> UserActionBindings, each an array of
# FortActionKeyMapping { ActionName (Name), ActionGroup, SubGameUsedIn, KeyBind1.KeyName, KeyBind2.KeyName,
# InputScale (float: -1 = the other way of an axis, e.g. MoveForward -1 = back), bIsAxisMapping }.
# Map key Invalid = defaults for every mode, Athena = Battle Royale (wins over the defaults for the same action).
# GameUserSettings.ini holds no key bindings. Keys are Unreal key names ('Z', 'SpaceBar', 'LeftShift', 'ThumbMouseButton').
#
# Public:
#   Read-FortniteKeyBindings [path]  -> { Ok, Message, Layout ('azerty'|'qwerty'), Keys (role -> key), Found, Missing, Raw }
#                                       key = { Role, Name (role label), Key (Unreal name), Label, Vk (0 = none), Mouse, Wheel }
#   ConvertFrom-UnrealKey <name> [layout] -> { Key, Label, Vk, Mouse, Wheel, KeysName (WinForms Keys name) } or $null
#   Get-FortniteSlotKeys $r          -> 5 keys (weapon slots 1-5; $null where not bound)
#   Get-FortniteOverlayKeys $r       -> keys for an input overlay (role, label, vk, column, row), only bound ones
#   Get-FortniteKeyLines $r          -> short readable lines for a list ('Forward: Z')

# Roles FastConfig uses: role, label, ActionName, axis sign (0 = any).
$script:FortniteKeyRoles = @(
    @('forward', 'Forward', 'MoveForward', 1), @('back', 'Back', 'MoveForward', -1), @('left', 'Left', 'MoveRight', -1), @('right', 'Right', 'MoveRight', 1),   # i18n-ok
    @('jump', 'Jump', 'Jump', 0), @('crouch', 'Crouch', 'Crouch', 0), @('sprint', 'Sprint', 'Sprint', 0), @('autorun', 'Auto run', 'AutoRun', 0),   # i18n-ok
    @('fire', 'Fire', 'Fire', 0), @('aim', 'Aim', 'Target', 0), @('reload', 'Reload', 'Reload', 0), @('use', 'Use', 'Use', 0),   # i18n-ok
    @('pickaxe', 'Pickaxe', 'TogglePickAxe', 0),   # i18n-ok
    @('slot1', 'Slot 1', 'HotbarKey1', 0), @('slot2', 'Slot 2', 'HotbarKey2', 0), @('slot3', 'Slot 3', 'HotbarKey3', 0), @('slot4', 'Slot 4', 'HotbarKey4', 0), @('slot5', 'Slot 5', 'HotbarKey5', 0),   # i18n-ok
    @('wall', 'Wall', 'HotbarKeyF1', 0), @('floor', 'Floor', 'HotbarKeyF2', 0), @('stairs', 'Stairs', 'HotbarKeyF3', 0), @('roof', 'Roof', 'HotbarKeyF4', 0), @('trap', 'Trap', 'HotbarKeyF5', 0),   # i18n-ok
    @('edit', 'Edit', 'PerformBuildingEditInteraction', 0), @('build', 'Build mode', 'SwitchQuickbar', 0),   # i18n-ok
    @('inventory', 'Inventory', 'ToggleInventory', 0), @('map', 'Map', 'ToggleFullscreenMap', 0), @('emote', 'Emote', 'EmotePicker', 0))   # i18n-ok

# Words shown on screen (the tables above stay English: they are ids and are saved in settings); translated where drawn.
$script:RoleWords = @('Forward', 'Back', 'Left', 'Right', 'Jump', 'Crouch', 'Sprint', 'Auto run', 'Fire', 'Aim', 'Reload', 'Use', 'Pickaxe', 'Slot 1', 'Slot 2', 'Slot 3', 'Slot 4', 'Slot 5', 'Wall', 'Floor', 'Stairs', 'Roof', 'Trap', 'Edit', 'Build mode', 'Inventory', 'Map', 'Emote', 'Emotes', 'Ping', 'Next weapon', 'Previous weapon', 'Edit select', 'Confirm edit', 'Reset edit', 'Material', 'Rotate', 'Repair')   # i18n: keys#role
$script:PadWords = @('Left stick press', 'Right stick press', 'View', 'Menu', 'D-pad up', 'D-pad down', 'D-pad left', 'D-pad right', 'Cross', 'Circle', 'Square', 'Triangle', 'Share', 'Options', 'Minus', 'Plus')   # i18n: keys#pad
function Get-FortniteRoleText([string]$Name) { if ($script:RoleWords -ccontains $Name) { return (Tx $Name -C role) }; return $Name }
function Get-PadButtonText([string]$Id, [string]$Layout) { $l = Get-PadButtonLabel $Id $Layout; if ($script:PadWords -ccontains $l) { return (Tx $l -C pad) }; return $l }

# Unreal key name -> label, virtual-key code (0 = not a key GetAsyncKeyState can watch), WinForms Keys name.
$script:UnrealKeyTable = @{
    SpaceBar = @('Space', 0x20, 'Space'); LeftShift = @('L-Shift', 0xA0, 'LShiftKey'); RightShift = @('R-Shift', 0xA1, 'RShiftKey')   # i18n-ok
    LeftControl = @('L-Ctrl', 0xA2, 'LControlKey'); RightControl = @('R-Ctrl', 0xA3, 'RControlKey'); LeftAlt = @('L-Alt', 0xA4, 'LMenu'); RightAlt = @('R-Alt', 0xA5, 'RMenu')   # i18n-ok
    Tab = @('Tab', 0x09, 'Tab'); CapsLock = @('Caps', 0x14, 'CapsLock'); Escape = @('Esc', 0x1B, 'Escape'); Enter = @('Enter', 0x0D, 'Enter'); BackSpace = @('Backspace', 0x08, 'Back')   # i18n-ok
    Up = @('Up', 0x26, 'Up'); Down = @('Down', 0x28, 'Down'); Left = @('Left', 0x25, 'Left'); Right = @('Right', 0x27, 'Right')   # i18n-ok
    Insert = @('Ins', 0x2D, 'Insert'); Delete = @('Del', 0x2E, 'Delete'); Home = @('Home', 0x24, 'Home'); End = @('End', 0x23, 'End'); PageUp = @('PgUp', 0x21, 'PageUp'); PageDown = @('PgDn', 0x22, 'Next')   # i18n-ok
    NumLock = @('NumLock', 0x90, 'NumLock'); Equals = @('=', 0xBB, 'Oemplus'); Hyphen = @('-', 0xBD, 'OemMinus'); Comma = @(',', 0xBC, 'Oemcomma'); Period = @('.', 0xBE, 'OemPeriod')   # i18n-ok
    Slash = @('/', 0xBF, 'OemQuestion'); Semicolon = @(';', 0xBA, 'OemSemicolon'); Tilde = @('~', 0xC0, 'Oemtilde'); Apostrophe = @("'", 0xDE, 'OemQuotes')   # i18n-ok
    LeftBracket = @('[', 0xDB, 'OemOpenBrackets'); RightBracket = @(']', 0xDD, 'OemCloseBrackets'); Backslash = @('\', 0xDC, 'OemPipe')   # i18n-ok
    One = @('1', 0x31, 'D1'); Two = @('2', 0x32, 'D2'); Three = @('3', 0x33, 'D3'); Four = @('4', 0x34, 'D4'); Five = @('5', 0x35, 'D5')   # i18n-ok
    Six = @('6', 0x36, 'D6'); Seven = @('7', 0x37, 'D7'); Eight = @('8', 0x38, 'D8'); Nine = @('9', 0x39, 'D9'); Zero = @('0', 0x30, 'D0')   # i18n-ok
    LeftMouseButton = @('Mouse L', 0x01, 'LButton'); RightMouseButton = @('Mouse R', 0x02, 'RButton'); MiddleMouseButton = @('Mouse M', 0x04, 'MButton')   # i18n-ok
    ThumbMouseButton = @('Mouse 4', 0x05, 'XButton1'); ThumbMouseButton2 = @('Mouse 5', 0x06, 'XButton2')   # i18n-ok
    MouseScrollUp = @('Wheel up', 0, ''); MouseScrollDown = @('Wheel down', 0, '')   # i18n-ok
    # French (AZERTY) number row as Fortnite names it: the keys still send VK 1-0
    Ampersand = @('1 (&)', 0x31, 'D1'); E_AccentAigu = @('2 (é)', 0x32, 'D2'); Quote = @('3 (")', 0x33, 'D3'); LeftParantheses = @('5 (()', 0x35, 'D5')   # i18n-ok
    E_AccentGrave = @('7 (è)', 0x37, 'D7'); Underscore = @('8 (_)', 0x38, 'D8'); C_Cedille = @('9 (ç)', 0x39, 'D9'); A_AccentGrave = @('0 (à)', 0x30, 'D0')   # i18n-ok
    RightParantheses = @(')', 0xDB, 'OemOpenBrackets'); Dollar = @('$', 0xBA, 'OemSemicolon'); Asterix = @('*', 0xDC, 'OemPipe'); Colon = @(':', 0xBF, 'OemQuestion')   # i18n-ok
    Exclamation = @('!', 0xDF, 'Oem8'); U_AccentGrave = @('ù', 0xC0, 'Oemtilde'); Caret = @('^', 0xDD, 'OemCloseBrackets'); Section = @('²', 0xDE, 'OemQuotes')   # i18n-ok
}
function ConvertFrom-UnrealKey([string]$Name, [string]$Layout = 'qwerty') {
    if (-not $Name -or $Name -eq 'None' -or $Name.Length -gt 40 -or $Name -match '^Gamepad_|^Gamepad|^MotionController|^Android|^Steam') { return $null }
    $mk = { param($l, $v, $k, [bool]$m, [bool]$w) [pscustomobject]@{ Key = $Name; Label = $l; Vk = $v; KeysName = $k; Mouse = $m; Wheel = $w } }
    if ($Name -cmatch '^[A-Z]$') { return (& $mk $Name ([int][char]$Name) $Name $false $false) }
    if ($Name -match '^F([1-9]|1[0-2])$') { return (& $mk $Name (0x6F + [int]$Matches[1]) $Name $false $false) }
    if ($Name -match '^NumPad(Zero|One|Two|Three|Four|Five|Six|Seven|Eight|Nine)$') {
        $i = [array]::IndexOf(@('Zero', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine'), $Matches[1])   # i18n-ok
        return (& $mk "Num $i" (0x60 + $i) "NumPad$i" $false $false)   # i18n-ok
    }
    if ($Layout -eq 'azerty' -and $Name -eq 'Hyphen') { return (& $mk '6 (-)' 0x36 'D6' $false $false) }   # AZERTY: '-' is on key 6   # i18n-ok
    if ($Layout -eq 'azerty' -and $Name -eq 'Apostrophe') { return (& $mk "4 (')" 0x34 'D4' $false $false) }   # AZERTY: ''' is on key 4   # i18n-ok
    $t = $script:UnrealKeyTable[$Name]
    if ($t) { return (& $mk $t[0] $t[1] $t[2] ($Name -match 'Mouse') ($Name -match 'Scroll')) }
    $clean = ($Name -replace '[^A-Za-z0-9_]', ''); if ($clean.Length -gt 16) { $clean = $clean.Substring(0, 16) }
    return (& $mk $clean 0 '' $false $false)   # unknown key name: shown, not watched
}

# Value of a NameProperty tag whose name text starts at $At (name length $NameLen incl. the 0): fast path for the newer
# layout (type 'NameProperty', 0 params, size, flags 0, FString), else the generic reader. $null when not a whole tag.
function Get-FortniteNameAt([byte[]]$Bytes, [int]$At, [int]$NameLen) {
    $p = $At + $NameLen
    if ($p + 31 -lt $Bytes.Length -and [BitConverter]::ToInt32($Bytes, $p) -eq 13 -and $Bytes[$p + 4] -eq 78 -and $Bytes[$p + 16] -eq 0 -and [BitConverter]::ToInt32($Bytes, $p + 17) -eq 0 -and $Bytes[$p + 25] -eq 0) {
        $size = [BitConverter]::ToInt32($Bytes, $p + 21); $q = $p + 26
        $n = [BitConverter]::ToInt32($Bytes, $q)
        if ($n -gt 0 -and $n -le 128 -and $size -eq $n + 4 -and $q + 4 + $n -le $Bytes.Length -and $Bytes[$q + 3 + $n] -eq 0) { return [Text.Encoding]::ASCII.GetString($Bytes, $q + 4, $n - 1) }
    }
    return (Get-SavTagValue $Bytes ($At - 4))
}

# Every FortActionKeyMapping record: { Action, Scale, Key1, Key2, Section ('Invalid' / 'Athena' / ...) }.
# -Gamepad: also the records after the keyboard map (the player's custom controller list, then the controller settings
# template), Section 'CustomGamepad' / 'ControllerSettings'; without it they are left out (keyboard keys only).
function Get-FortniteKeyRecords([byte[]]$Bytes, [switch]$Gamepad) {
    $text = [Text.Encoding]::GetEncoding(28591).GetString($Bytes)
    $sections = @([regex]::Matches($text, 'ESubGame::(\w{1,40})\x00.{0,16}UserActionBindings') | ForEach-Object { [pscustomobject]@{ At = $_.Index; Name = $_.Groups[1].Value } })
    $mapEnd = -1; $mi = $text.IndexOf("CustomGamepadActionBindings`0", [StringComparison]::Ordinal); if ($mi -ge 0) { $mapEnd = $mi }
    $ctlAt = $text.IndexOf("ControllerSettings`0", [StringComparison]::Ordinal)
    $hits = New-Object Collections.Generic.List[int]
    $needle = "ActionName`0"; $at = 0   # i18n-ok
    while (($i = $text.IndexOf($needle, $at, [StringComparison]::Ordinal)) -ge 0) {   # i18n-ok
        $at = $i + 1
        if ($i -ge 4 -and [BitConverter]::ToInt32($Bytes, $i - 4) -eq $needle.Length) { $hits.Add($i) }
    }
    $out = New-Object Collections.Generic.List[object]
    for ($h = 0; $h -lt $hits.Count; $h++) {
        $i = $hits[$h]
        if (-not $Gamepad -and $mapEnd -ge 0 -and $i -ge $mapEnd) { break }   # the custom gamepad list after the map: gamepad only
        $end = if ($h + 1 -lt $hits.Count) { $hits[$h + 1] } else { [Math]::Min($text.Length, $i + 3000) }
        if ($end - $i -gt 3000) { $end = $i + 3000 }
        $action = Get-FortniteNameAt $Bytes $i 11
        if (-not $action -or $action -notmatch '^[A-Za-z0-9_]{1,80}$') { continue }
        $keys = New-Object Collections.Generic.List[string]; $scale = 1.0
        $p = $i
        while ($keys.Count -lt 2) {
            $p = $text.IndexOf("KeyName`0", $p + 1, $end - $p - 1, [StringComparison]::Ordinal)
            if ($p -lt 0) { break }
            if ([BitConverter]::ToInt32($Bytes, $p - 4) -ne 8) { continue }
            # FName value right after the tag header (newer layout: 'NameProperty' + 0 params + size + flags)
            $v = Get-FortniteNameAt $Bytes $p 8; if ($null -ne $v) { $keys.Add($v) }
        }
        $si = $text.IndexOf("InputScale`0", $i, $end - $i, [StringComparison]::Ordinal)
        if ($si -ge 0 -and $si + 40 -lt $Bytes.Length) {
            # float value: 'InputScale' name, 'FloatProperty' type, 0 params, size 4, flags -> value at the end of the header
            $q = $si + 11 + 4 + 14 + 4 + 4 + 1
            if ([BitConverter]::ToInt32($Bytes, $si + 11) -eq 14 -and [BitConverter]::ToInt32($Bytes, $q - 5) -eq 4 -and $Bytes[$q - 1] -eq 0) { $scale = [double][BitConverter]::ToSingle($Bytes, $q) }
            else { $v = Get-SavTagValue $Bytes ($si - 4); $d = 0.0; if ($null -ne $v -and [double]::TryParse($v, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { $scale = $d } }
        }
        $sec = 'Invalid'; foreach ($s in $sections) { if ($s.At -lt $i) { $sec = $s.Name } }   # i18n-ok
        if ($mapEnd -ge 0 -and $i -ge $mapEnd) { $sec = if ($ctlAt -ge 0 -and $i -ge $ctlAt) { 'ControllerSettings' } else { 'CustomGamepad' } }
        $out.Add([pscustomobject]@{ Action = $action; Scale = $scale; Key1 = $(if ($keys.Count -gt 0) { $keys[0] } else { 'None' }); Key2 = $(if ($keys.Count -gt 1) { $keys[1] } else { 'None' }); Section = $sec })
    }
    return $out.ToArray()
}

function Read-FortniteKeyBindings([string]$Path = '') {
    if (-not $Path) { $Path = Get-FortniteSettingsPath }
    $res = [pscustomobject]@{ Ok = $false; Message = ''; Layout = 'qwerty'; Keys = @{}; Found = @(); Missing = @(); Raw = @() }
    try {
        $bytes = Read-CrossFileBytes $Path 32MB
        if ($null -eq $bytes) { $res.Message = (Tx 'Fortnite settings not found on this PC.'); $res.Missing = @($script:FortniteKeyRoles | ForEach-Object { $_[1] }); return $res }
        $recs = @(Get-FortniteKeyRecords $bytes)
        $res.Raw = $recs
        # one keyboard binding per role: Battle Royale (Athena) wins over the defaults; Key1, else Key2
        $by = @{}; foreach ($rc in $recs) { if (-not $by.ContainsKey($rc.Action)) { $by[$rc.Action] = New-Object Collections.ArrayList }; [void]$by[$rc.Action].Add($rc) }
        $pick = {
            param($action, [int]$sign)
            if (-not $by.ContainsKey($action)) { return $null }
            $cands = @($by[$action] | Where-Object { $sign -eq 0 -or [Math]::Sign($_.Scale) -eq $sign })
            # an Athena record with no keyboard key (None) does not override: the default (Invalid) one is used then
            foreach ($c in @($cands | Where-Object { $_.Section -eq 'Athena' }) + @($cands | Where-Object { $_.Section -ne 'Athena' })) {
                foreach ($k in $c.Key1, $c.Key2) { if ($k -and $k -ne 'None' -and $k -notmatch '^Gamepad') { return $k } }
            }
            return $null
        }
        $fw = & $pick 'MoveForward' 1; $lf = & $pick 'MoveRight' -1
        if ($fw -eq 'Z' -and $lf -eq 'Q') { $res.Layout = 'azerty' }
        $found = @(); $missing = @()
        foreach ($r in $script:FortniteKeyRoles) {
            $k = & $pick $r[2] ([int]$r[3])
            $u = if ($k) { ConvertFrom-UnrealKey $k $res.Layout } else { $null }
            if ($u) {
                $res.Keys[$r[0]] = [pscustomobject]@{ Role = $r[0]; Name = $r[1]; Key = $u.Key; Label = $u.Label; Vk = $u.Vk; KeysName = $u.KeysName; Mouse = $u.Mouse; Wheel = $u.Wheel }
                $found += $r[1]
            } else { $missing += $r[1] }
        }
        $res.Found = $found; $res.Missing = $missing
        $res.Ok = $found.Count -gt 0
        $res.Message = if (-not $res.Ok) { Tx 'No key bindings found in Fortnite''s settings.' } elseif ($missing.Count) { Tx 'Found {0} of {1} keys. Not found: {2}.' $found.Count $script:FortniteKeyRoles.Count (@($missing | ForEach-Object { Get-FortniteRoleText $_ }) -join ', ') } else { Tx 'Found {0} of {1} keys.' $found.Count $script:FortniteKeyRoles.Count }
    } catch { $res.Ok = $false; $res.Message = (Tx 'Fortnite key bindings could not be read.') }
    return $res
}

function Get-FortniteSlotKeys($R) {
    $out = @()
    foreach ($i in 1..5) { $out += $(if ($R -and $R.Keys.ContainsKey("slot$i")) { $R.Keys["slot$i"] } else { $null }) }
    return , $out
}

# Keys for a custom input overlay, laid out like a hand on the keyboard (column / row in key units):
# row 0 = slots, row 1-3 = movement block, extra actions to the right. Only bound, watchable keys.
function Get-FortniteOverlayKeys($R) {
    $place = [ordered]@{
        slot1 = @(1, 0); slot2 = @(2, 0); slot3 = @(3, 0); slot4 = @(4, 0); slot5 = @(5, 0)
        forward = @(2, 1); left = @(1, 2); back = @(2, 2); right = @(3, 2)
        reload = @(4, 1); use = @(5, 1); edit = @(4, 2); build = @(5, 2)
        sprint = @(0, 2); crouch = @(0, 3); jump = @(2, 3)
        wall = @(6, 0); floor = @(6, 1); stairs = @(6, 2); roof = @(6, 3); pickaxe = @(0, 0)
    }
    $out = @()
    foreach ($k in $place.Keys) {
        if (-not $R -or -not $R.Keys.ContainsKey($k)) { continue }
        $b = $R.Keys[$k]; if ($b.Vk -le 0) { continue }
        $out += [pscustomobject]@{ Role = $k; Name = $b.Name; Label = $b.Label; Vk = $b.Vk; Col = $place[$k][0]; Row = $place[$k][1]; Mouse = $b.Mouse }
    }
    return , $out
}

function Get-FortniteKeyLines($R) {
    if (-not $R -or -not $R.Ok) { return , @() }
    return , @($script:FortniteKeyRoles | Where-Object { $R.Keys.ContainsKey($_[0]) } | ForEach-Object { Tx '{0}: {1}' (Get-FortniteRoleText $_[1]) $R.Keys[$_[0]].Label })
}

# ---------- Controller buttons (read-only, the same ClientSettings.Sav) ----------
# Where: the player's own list CustomGamepadActionBindings (FortActionKeyMapping records, key names 'Gamepad_FaceButton_Bottom'...)
# wins; an action that has no custom record falls back to the default gamepad key of the keyboard map. An action the
# player cleared (a custom record with no key) stays cleared. The file does not say which pad you own, so the labels come
# from a layout the player picks: Xbox, PlayStation (PS4 / PS5) or Switch.
#   Read-FortniteGamepadBindings [path] -> { Ok, Message, Preset, Found, Buttons (id -> { Combat, Build }), Actions (list) }
#   Get-PadButtonLabel <id> <layout>    -> 'A' | 'Cross' | 'B'
#   New-PadButtonMap <result> <layout>  -> the record stored in settings.padButtonMap { layout, at, combat { id = text }, build { id = text } }
#   Copy-FortnitePadButtons [layout]    -> reads, stores in settings.padButtonMap (needs the Store), returns { Ok, Message, Map, Lines }
$script:PadButtonIds = @('A', 'B', 'X', 'Y', 'LB', 'RB', 'LT', 'RT', 'L3', 'R3', 'View', 'Menu', 'Up', 'Down', 'Left', 'Right')   # i18n-ok
$script:PadKeyToId = @{
    Gamepad_FaceButton_Bottom = 'A'; Gamepad_FaceButton_Right = 'B'; Gamepad_FaceButton_Left = 'X'; Gamepad_FaceButton_Top = 'Y'
    Gamepad_LeftShoulder = 'LB'; Gamepad_RightShoulder = 'RB'; Gamepad_LeftTrigger = 'LT'; Gamepad_RightTrigger = 'RT'
    Gamepad_LeftThumbstick = 'L3'; Gamepad_RightThumbstick = 'R3'; Gamepad_Special_Left = 'View'; Gamepad_Special_Right = 'Menu'   # i18n-ok
    Gamepad_DPad_Up = 'Up'; Gamepad_DPad_Down = 'Down'; Gamepad_DPad_Left = 'Left'; Gamepad_DPad_Right = 'Right'   # i18n-ok
}
$script:PadLayoutIds = @('xbox', 'playstation', 'switch')
$script:PadLayoutNames = @('Xbox', 'PlayStation', 'Switch')   # i18n-ok
$script:PadLabels = @{
    xbox        = @('A', 'B', 'X', 'Y', 'LB', 'RB', 'LT', 'RT', 'Left stick press', 'Right stick press', 'View', 'Menu', 'D-pad up', 'D-pad down', 'D-pad left', 'D-pad right')   # i18n-ok
    playstation = @('Cross', 'Circle', 'Square', 'Triangle', 'L1', 'R1', 'L2', 'R2', 'L3', 'R3', 'Share', 'Options', 'D-pad up', 'D-pad down', 'D-pad left', 'D-pad right')   # i18n-ok
    switch      = @('B', 'A', 'Y', 'X', 'L', 'R', 'ZL', 'ZR', 'Left stick press', 'Right stick press', 'Minus', 'Plus', 'D-pad up', 'D-pad down', 'D-pad left', 'D-pad right')   # i18n-ok
}
# Fortnite action name -> what the player calls it; Combat = on foot, Build = building / editing.
$script:PadActionNames = @{
    Fire = @('Combat', 'Fire'); Target = @('Combat', 'Aim'); Reload = @('Combat', 'Reload'); UseOrReload = @('Combat', 'Reload'); Use = @('Combat', 'Use')   # i18n-ok
    GamepadJump = @('Combat', 'Jump'); GamepadSprint = @('Combat', 'Sprint'); Crouch = @('Combat', 'Crouch'); CrouchOrRepair = @('Combat', 'Crouch')   # i18n-ok
    GamepadSelectNextWeapon = @('Combat', 'Next weapon'); GamepadSelectPreviousWeapon = @('Combat', 'Previous weapon')   # i18n-ok
    GamepadToggleFullScreenMap = @('Combat', 'Map'); GamepadToggleInventory = @('Combat', 'Inventory')   # i18n-ok
    GamepadEmotePicker = @('Combat', 'Emotes'); GamepadEmotePickerOrReplayLastEmoteHold = @('Combat', 'Emotes'); PlaceMapMarkerInWorld = @('Combat', 'Ping')   # i18n-ok
    GamepadSwitchMode = @('Combat', 'Build mode'); GamepadToggleHarvestWeaponOrAltInteract = @('Combat', 'Pickaxe')   # i18n-ok
    GamepadBuildingSlot1 = @('Build', 'Wall'); GamepadBuildingSlot2 = @('Build', 'Floor'); GamepadBuildingSlot3 = @('Build', 'Stairs'); GamepadBuildingSlot4 = @('Build', 'Roof')   # i18n-ok
    EditSelect = @('Build', 'Edit select'); PerformBuildingEditInteraction = @('Build', 'Edit'); CompleteBuildingEditInteraction = @('Build', 'Confirm edit')   # i18n-ok
    BuildingEditReset = @('Build', 'Reset edit'); ChangeMaterial = @('Build', 'Material'); RotatePrimitiveClockwise = @('Build', 'Rotate')   # i18n-ok
    PerformBuildingImprovementInteraction = @('Build', 'Repair')   # i18n-ok
}
function Get-PadButtonLabel([string]$Id, [string]$Layout = 'xbox') {
    $i = [array]::IndexOf($script:PadButtonIds, $Id); if ($i -lt 0) { return $Id }
    $l = if ($script:PadLabels.ContainsKey($Layout)) { $Layout } else { 'xbox' }
    return $script:PadLabels[$l][$i]
}
function Read-FortniteGamepadBindings([string]$Path = '') {
    if (-not $Path) { $Path = Get-FortniteSettingsPath }
    $res = [pscustomobject]@{ Ok = $false; Message = ''; Preset = ''; Found = 0; Buttons = [ordered]@{}; Actions = @() }
    try {
        $bytes = Read-CrossFileBytes $Path 32MB
        if ($null -eq $bytes) { $res.Message = (Tx 'Fortnite settings not found on this PC.'); return $res }
        $recs = @(Get-FortniteKeyRecords $bytes -Gamepad)
        $text = [Text.Encoding]::GetEncoding(28591).GetString($bytes)
        $pi = $text.IndexOf("SelectedGeneralControllerPreset`0", [StringComparison]::Ordinal)
        if ($pi -ge 0) { $m = [regex]::Match($text.Substring($pi, [Math]::Min(200, $text.Length - $pi)), 'ConfigCustom_\w+|Config\w+_\w+'); if ($m.Success) { $res.Preset = $m.Value } }
        $rank = @{ CustomGamepad = 0; Athena = 1; Invalid = 2; ControllerSettings = 3 }
        $acts = @()
        foreach ($g in @($recs | Where-Object { $script:PadActionNames.ContainsKey($_.Action) } | Group-Object Action)) {
            $set = @($g.Group)
            $custom = @($set | Where-Object { $_.Section -eq 'CustomGamepad' -and ($_.Key1 -match '^Gamepad_' -or $_.Key2 -match '^Gamepad_' -or ($_.Key1 -eq 'None' -and $_.Action -match '^Gamepad|Crouch|Use|Reload')) })
            $pool = if ($custom.Count) { $custom } else { @($set | Where-Object { $_.Section -ne 'CustomGamepad' -and ($_.Key1 -match '^Gamepad_' -or $_.Key2 -match '^Gamepad_') } | Sort-Object { $rank[$_.Section] }) }
            foreach ($r in $pool) {
                foreach ($k in $r.Key1, $r.Key2) {
                    if ($k -and $script:PadKeyToId.ContainsKey($k)) {
                        $n = $script:PadActionNames[$r.Action]
                        $acts += [pscustomobject]@{ Action = $r.Action; Mode = $n[0]; Name = $n[1]; Button = $script:PadKeyToId[$k]; Source = $r.Section }
                    }
                }
                if ($custom.Count) { break }   # the player's own record, first one
            }
        }
        $acts = @($acts | Sort-Object Mode, Name, Button -Unique)
        # Use / reload twice (Reload + UseOrReload on the same button) is one entry
        foreach ($id in $script:PadButtonIds) {
            $c = @($acts | Where-Object { $_.Button -eq $id -and $_.Mode -eq 'Combat' } | ForEach-Object { $_.Name } | Select-Object -Unique)
            $b = @($acts | Where-Object { $_.Button -eq $id -and $_.Mode -eq 'Build' } | ForEach-Object { $_.Name } | Select-Object -Unique)
            if ($c.Count -or $b.Count) { $res.Buttons[$id] = [pscustomobject]@{ Combat = $c; Build = $b } }
        }
        $res.Actions = $acts; $res.Found = @($acts | ForEach-Object { "$($_.Mode)|$($_.Name)" } | Select-Object -Unique).Count
        $res.Ok = $res.Buttons.Count -gt 0
        $res.Message = if (-not $res.Ok) { Tx 'No controller bindings found in Fortnite''s settings.' } elseif ($res.Preset -and $res.Preset -notmatch 'Custom') { Tx 'Found {0} controller actions on {1} buttons. Your controller preset is {2}; its defaults are used.' $res.Found $res.Buttons.Count $res.Preset } else { Tx 'Found {0} controller actions on {1} buttons.' $res.Found $res.Buttons.Count }
    } catch { $res.Ok = $false; $res.Message = (Tx 'Fortnite controller buttons could not be read.') }
    return $res
}
# Short readable lines for a list: 'A / Cross: Crouch' (combat) + ' | Build: ...'.
function Get-FortniteGamepadLines($R, [string]$Layout = 'xbox') {
    if (-not $R -or -not $R.Ok) { return @() }
    $o = @(foreach ($id in $script:PadButtonIds) {
        if (-not $R.Buttons.Contains($id)) { continue }
        $e = $R.Buttons[$id]; $t = @()
        if (@($e.Combat).Count) { $t += (@($e.Combat | ForEach-Object { Get-FortniteRoleText $_ }) -join ', ') }
        if (@($e.Build).Count) { $t += (Tx 'build: {0}' (@($e.Build | ForEach-Object { Get-FortniteRoleText $_ }) -join ', ')) }
        Tx '{0}: {1}' (Get-PadButtonText $id $Layout) ($t -join '; ')
    })
    return $o
}
function ConvertTo-PadMapText($V) {
    if ($V -isnot [string]) { return '' }
    $t = ($V -replace '[\x00-\x1F\x7F]', ' ').Trim(); if ($t.Length -gt 60) { $t = $t.Substring(0, 60) }
    if ($t -notmatch '^[A-Za-z0-9 ,;:/+().''-]*$') { return '' }
    return $t
}
function ConvertTo-PadButtonMap($Raw) {
    if ($null -eq $Raw -or $Raw -is [string] -or $Raw -is [ValueType]) { return $null }
    $g = { param($o, $n) if ($null -eq $o -or $o -is [string] -or $o -is [ValueType]) { $null } elseif ($o -is [Collections.IDictionary]) { $o[$n] } elseif ($o.PSObject.Properties[$n]) { $o.$n } else { $null } }
    $lay = [string](& $g $Raw 'layout'); if ($script:PadLayoutIds -notcontains $lay) { $lay = 'xbox' }
    $at = [string](& $g $Raw 'at'); if ($at.Length -gt 40 -or $at -notmatch '^[0-9T:.\-]*$') { $at = '' }
    $mk = {
        param($src)
        $o = [ordered]@{}
        foreach ($id in $script:PadButtonIds) { $t = ConvertTo-PadMapText (& $g $src $id); if ($t) { $o[$id] = $t } }
        [pscustomobject]$o
    }
    $c = & $mk (& $g $Raw 'combat'); $b = & $mk (& $g $Raw 'build')
    if (-not @($c.PSObject.Properties).Count -and -not @($b.PSObject.Properties).Count) { return $null }
    [pscustomobject]@{ layout = $lay; at = $at; combat = $c; build = $b }
}
function New-PadButtonMap($R, [string]$Layout = 'xbox') {
    $c = [ordered]@{}; $b = [ordered]@{}
    if ($R -and $R.Ok) { foreach ($id in $R.Buttons.Keys) { $e = $R.Buttons[$id]; if (@($e.Combat).Count) { $c[$id] = (@($e.Combat) -join ', ') }; if (@($e.Build).Count) { $b[$id] = (@($e.Build) -join ', ') } } }
    ConvertTo-PadButtonMap ([pscustomobject]@{ layout = $Layout; at = (Get-Date).ToString('s'); combat = [pscustomobject]$c; build = [pscustomobject]$b })
}
function Get-PadButtonMap { $s = $script:Store.settings; if ($s.PSObject.Properties['padButtonMap'] -and $null -ne $s.padButtonMap) { return (ConvertTo-PadButtonMap $s.padButtonMap) }; return $null }
function Set-PadButtonLayout([string]$Layout) {
    $m = Get-PadButtonMap; if (-not $m) { return $null }
    if ($script:PadLayoutIds -notcontains $Layout) { return $m }
    $m.layout = $Layout; Set-StoreSetting 'padButtonMap' $m; Save-Store; return $m
}
# Lines of the stored map in the chosen layout (for the Keys tab and the overlay editor).
function Get-PadButtonMapLines($Map = $null) {
    if (-not $Map) { $Map = Get-PadButtonMap }
    if (-not $Map) { return @() }
    $o = @(foreach ($id in $script:PadButtonIds) {
        $c = $Map.combat.PSObject.Properties[$id]; $b = $Map.build.PSObject.Properties[$id]
        if (-not $c -and -not $b) { continue }
        $words = { param($v) @(([string]$v) -split ', ' | ForEach-Object { Get-FortniteRoleText $_ }) -join ', ' }   # stored in English
        $t = @(); if ($c) { $t += (& $words $c.Value) }; if ($b) { $t += (Tx 'build: {0}' (& $words $b.Value)) }
        Tx '{0}: {1}' (Get-PadButtonText $id $Map.layout) ($t -join '; ')
    })
    return $o
}
function Copy-FortnitePadButtons([string]$Layout = '', [string]$Path = '') {
    $r = Read-FortniteGamepadBindings $Path
    $out = [pscustomobject]@{ Ok = $r.Ok; Message = $r.Message; Map = $null; Lines = @(); Result = $r }
    if (-not $r.Ok) { return $out }
    if (-not $Layout) { $old = Get-PadButtonMap; $Layout = if ($old) { $old.layout } else { 'xbox' } }
    $m = New-PadButtonMap $r $Layout
    Set-StoreSetting 'padButtonMap' $m; Save-Store
    $out.Map = $m; $out.Lines = @(Get-PadButtonMapLines $m)
    return $out
}
# The Pad overlay style that goes with a layout (the overlay draws an Xbox or a PlayStation pad): 1 = PlayStation, else 0.
function Get-PadOverlayOpt([string]$Layout) { if ($Layout -eq 'playstation') { 1 } else { 0 } }

# Fortnite actions a FastConfig hotkey would get in the way of: its key, or one of its modifiers (Alt + Q with Crouch on
# Left Alt: crouch-strafing would open the menu). Spec = { Mods (1 Alt, 2 Ctrl, 4 Shift, 8 Win), Vk }. Keyboard bindings
# only (defaults + Battle Royale); action names as Fortnite saves them ('Crouch', 'MoveRight'). Empty = no clash / unread.
function Find-FortniteKeyClash($Spec, $R = $null) {
    if (-not $Spec -or -not $Spec.Vk) { return @() }
    if (-not $R) { $R = Read-FortniteKeyBindings }
    if (-not $R -or -not $R.Ok) { return @() }
    $vks = @([int]$Spec.Vk)
    if ($Spec.Mods -band 1) { $vks += 0xA4, 0xA5 }; if ($Spec.Mods -band 2) { $vks += 0xA2, 0xA3 }; if ($Spec.Mods -band 4) { $vks += 0xA0, 0xA1 }
    $out = New-Object Collections.Generic.List[string]
    foreach ($rc in @($R.Raw)) {
        if ($rc.Section -ne 'Invalid' -and $rc.Section -ne 'Athena') { continue }   # i18n-ok
        foreach ($k in $rc.Key1, $rc.Key2) {
            $u = ConvertFrom-UnrealKey ([string]$k) $R.Layout
            if ($u -and $u.Vk -and $vks -contains [int]$u.Vk -and -not $out.Contains($rc.Action)) { $out.Add($rc.Action) }
        }
    }
    return $out.ToArray()
}
