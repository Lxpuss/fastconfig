# Fortnite plugin: read-only reading of ClientSettings.Sav / GameUserSettings.ini for the crosshair (follow Fortnite, keys).

# ---------- Values Fortnite saved (READ-ONLY) ----------
# ClientSettings.Sav is an Unreal property stream (not encrypted). The file is read once into memory with sharing on
# (the game can keep it open and write it), never written. A value is used only when its name appears exactly once and
# is followed by an exact FloatProperty tag (old or new Unreal layout) holding a number between 0 and 1. Fortnite saves
# its stick dead zones there, but no crosshair-follow distance (there is none to copy).
function Get-FortniteSettingsPath { if ($env:TRYHARD_KEYS_FILE) { $env:TRYHARD_KEYS_FILE } else { Join-Path $env:LOCALAPPDATA 'FortniteGame\Saved\Config\ClientSettings.Sav' } }

function Get-SavFloat([byte[]]$Bytes, [string]$Text, [string]$Name) {
    # FString: int32 length (with the ending zero), the ASCII name, 0
    $needle = $Name + [char]0
    $first = $Text.IndexOf($needle, [StringComparison]::Ordinal)
    if ($first -lt 4) { return $null }
    if ($Text.IndexOf($needle, $first + 1, [StringComparison]::Ordinal) -ge 0) { return $null }   # more than once: not reliable
    if ([BitConverter]::ToInt32($Bytes, $first - 4) -ne $needle.Length) { return $null }
    $i = $first + $needle.Length
    $type = 'FloatProperty' + [char]0
    if ($i + 4 + $type.Length + 13 -gt $Bytes.Length) { return $null }
    if ([BitConverter]::ToInt32($Bytes, $i) -ne $type.Length) { return $null }
    if ($Text.Substring($i + 4, $type.Length) -cne $type) { return $null }
    $i += 4 + $type.Length
    $a = [BitConverter]::ToInt32($Bytes, $i); $b = [BitConverter]::ToInt32($Bytes, $i + 4)
    if (-not (($a -eq 0 -and $b -eq 4) -or ($a -eq 4 -and $b -eq 0))) { return $null }   # new: params 0, size 4 / old: size 4, index 0
    if ($Bytes[$i + 8] -ne 0) { return $null }                                             # no flags / no property guid
    $v = [BitConverter]::ToSingle($Bytes, $i + 9)
    if ([single]::IsNaN($v) -or $v -lt 0 -or $v -gt 1) { return $null }
    return [double]$v
}

# ---- Any scalar Unreal property tag (read-only, in memory) ----
# Tag = FString name, then either the newer layout (type name + parameter count, recursively; int32 size; byte flags:
# 1 array index, 2 guid, 0x10 bool true) or the older one (FString type; int32 size; int32 index; type header; byte
# has-guid). Only scalar types are read; a name is trusted only when exactly ONE complete tag of that name parses.
$script:SavScalarTypes = @('FloatProperty', 'DoubleProperty', 'IntProperty', 'UInt32Property', 'BoolProperty', 'EnumProperty', 'ByteProperty', 'StrProperty', 'NameProperty')

# (PowerShell names are case-insensitive: the [ref] parameter is $Ref, never $p.)
function Read-SavStr([byte[]]$B, [ref]$Ref) {
    $pos = [int]$Ref.Value
    if ($pos -lt 0 -or $pos + 4 -gt $B.Length) { throw 'eof' }
    $n = [BitConverter]::ToInt32($B, $pos); $pos += 4
    if ($n -eq 0) { $Ref.Value = $pos; return '' }
    if ($n -lt 0) {
        $c = - [long]$n; if ($c -gt 1024 -or $pos + $c * 2 -gt $B.Length) { throw 'bad' }
        $s = [Text.Encoding]::Unicode.GetString($B, $pos, [int]$c * 2 - 2); $Ref.Value = $pos + [int]$c * 2; return $s
    }
    if ($n -gt 1024 -or $pos + $n -gt $B.Length -or $B[$pos + $n - 1] -ne 0) { throw 'bad' }
    $s = [Text.Encoding]::GetEncoding(28591).GetString($B, $pos, $n - 1); $Ref.Value = $pos + $n; return $s
}

function Skip-SavTypeName([byte[]]$B, [ref]$Ref, [int]$Depth = 0) {
    if ($Depth -gt 4) { throw 'deep' }
    [void](Read-SavStr $B $Ref)
    if ([int]$Ref.Value + 4 -gt $B.Length) { throw 'eof' }
    $k = [BitConverter]::ToInt32($B, [int]$Ref.Value); $Ref.Value = [int]$Ref.Value + 4
    if ($k -lt 0 -or $k -gt 4) { throw 'params' }
    for ($i = 0; $i -lt $k; $i++) { Skip-SavTypeName $B $Ref ($Depth + 1) }
}

function Get-SavScalar([byte[]]$B, [int]$At, [int]$Size, [string]$Type, [bool]$BoolFlag) {
    $P = $At
    $ci = [Globalization.CultureInfo]::InvariantCulture
    switch ($Type) {
        'BoolProperty' { if ($Size -eq 0) { return $(if ($BoolFlag) { 'true' } else { 'false' }) }; return $null }
        'FloatProperty' { if ($Size -ne 4) { return $null }; $v = [double][BitConverter]::ToSingle($B, $P); if ([double]::IsNaN($v) -or [double]::IsInfinity($v)) { return $null }; return $v.ToString('R', $ci) }
        'DoubleProperty' { if ($Size -ne 8) { return $null }; $v = [BitConverter]::ToDouble($B, $P); if ([double]::IsNaN($v) -or [double]::IsInfinity($v)) { return $null }; return $v.ToString('R', $ci) }
        'IntProperty' { if ($Size -eq 4) { return ([BitConverter]::ToInt32($B, $P)).ToString($ci) }; return $null }
        'UInt32Property' { if ($Size -eq 4) { return ([BitConverter]::ToUInt32($B, $P)).ToString($ci) }; return $null }
        default {
            if ($Type -eq 'ByteProperty' -and $Size -eq 1) { return ([int]$B[$P]).ToString($ci) }
            $q = $P; $s = Read-SavStr $B ([ref]$q)
            if ($q -eq $P + $Size) { return $s }; return $null
        }
    }
}

# Value of the tag whose name length field is at $Pos (invariant text), or $null.
function Get-SavTagValue([byte[]]$B, [int]$Pos) {
    try {
        $p = $Pos; [void](Read-SavStr $B ([ref]$p)); $afterName = $p
        $type = Read-SavStr $B ([ref]$p); $afterType = $p
        if ($script:SavScalarTypes -notcontains $type) { return $null }
        # newer layout
        try {
            $q = $afterName; Skip-SavTypeName $B ([ref]$q)
            if ($q + 5 -le $B.Length) {
                $size = [BitConverter]::ToInt32($B, $q); $fl = $B[$q + 4]; $q += 5
                if ($size -ge 0 -and $size -le 4096 -and ($fl -band (-bnot 0x13)) -eq 0) {
                    if ($fl -band 1) { $q += 4 }; if ($fl -band 2) { $q += 16 }
                    if ($q + $size -le $B.Length) { $v = Get-SavScalar $B $q $size $type (($fl -band 0x10) -ne 0); if ($null -ne $v) { return $v } }
                }
            }
        } catch { }
        # older layout
        $q = $afterType
        if ($q + 8 -gt $B.Length) { return $null }
        $size = [BitConverter]::ToInt32($B, $q); $idx = [BitConverter]::ToInt32($B, $q + 4); $q += 8
        if ($size -lt 0 -or $size -gt 4096 -or $idx -ne 0) { return $null }
        if ($type -eq 'BoolProperty') { if ($q + 2 -gt $B.Length -or $B[$q] -gt 1 -or $B[$q + 1] -ne 0) { return $null }; return $(if ($B[$q] -eq 1) { 'true' } else { 'false' }) }
        if ($type -eq 'EnumProperty' -or $type -eq 'ByteProperty') { [void](Read-SavStr $B ([ref]$q)) }
        if ($q + 1 -gt $B.Length -or $B[$q] -ne 0) { return $null }
        $q += 1
        if ($q + $size -gt $B.Length) { return $null }
        return (Get-SavScalar $B $q $size $type $false)
    } catch { return $null }
}

# name -> value text, for each name found as exactly one complete scalar tag.
function Get-SavValues([byte[]]$Bytes, [string]$Text, [string[]]$Names) {
    $res = @{}
    foreach ($name in $Names) {
        if (-not $name) { continue }
        $needle = $name + [char]0; $at = 0; $hits = 0; $val = $null
        while ($true) {
            $i = $Text.IndexOf($needle, $at, [StringComparison]::Ordinal)
            if ($i -lt 0) { break }
            $at = $i + 1
            if ($i -lt 4 -or [BitConverter]::ToInt32($Bytes, $i - 4) -ne $needle.Length) { continue }
            $v = Get-SavTagValue $Bytes ($i - 4)
            if ($null -eq $v) { continue }
            $hits++; $val = $v
            if ($hits -gt 1) { break }
        }
        if ($hits -eq 1) { $res[$name] = $val }
    }
    return $res
}

# Every gamepad value Fortnite saves in ClientSettings.Sav that FastConfig knows (found on a real file, Fortnite 43.x).
$script:FortnitePadNames = @(
    'GamepadLookStickDeadZone', 'GamepadMoveStickDeadZone', 'GamepadLeftTriggerReleaseThreshold', 'GamepadRightTriggerReleaseThreshold',
    'CombatTweakZone', 'BuildingTweakZone', 'TweakZoneOverlap', 'TweakZoneScale', 'bHasChangedTweakZoneSettings',
    'LookSensitivityPreset', 'LookSensitivityPresetAds', 'LookBuildModeMultiplier', 'LookEditModeMultiplier', 'bUseAdvancedOptions',
    'LookHorizontalSpeed', 'LookVerticalSpeed', 'LookHorizontalSpeedAds', 'LookVerticalSpeedAds', 'LookHorizontalBoostSpeed', 'LookVerticalBoostSpeed',
    'LookBoostAccelerationTime', 'LookBoostAccelerationTimeAds', 'LookEaseTime', 'TargetingSlow', 'ScopedSlow', 'BuildingMultiplier', 'EditingMultiplier',
    'ControllerPlatform', 'bForceFeedbackEnabled', 'GyroV2Sensitivity')

# Returns { Ok, Message, LookDeadZone, MoveDeadZone, TweakOverlap, TweakScale, TweakMode, TweakAimOnly, TweakOff, Values }
# (dead zones / overlap in %, $null when not found; Values = every known gamepad value found, name -> text).
function Read-FortnitePadValues([string]$Path = '') {
    if (-not $Path) { $Path = Get-FortniteSettingsPath }
    $out = [pscustomobject]@{ Ok = $false; Message = ''; LookDeadZone = $null; MoveDeadZone = $null; TweakOverlap = $null; TweakScale = $null; TweakMode = ''; TweakAimOnly = $false; TweakOff = $false; Values = @{} }
    try {
        $bytes = Read-CrossFileBytes $Path 32MB
        if ($null -eq $bytes) { $out.Message = (Tx 'Fortnite settings not found on this PC. Type your value instead.'); return $out }
        $text = [Text.Encoding]::GetEncoding(28591).GetString($bytes)   # one char per byte
        $vals = Get-SavValues $bytes $text $script:FortnitePadNames
        $out.Values = $vals
        $num = { param($k, [double]$Min, [double]$Max) $d = 0.0; if ($vals.ContainsKey($k) -and [double]::TryParse($vals[$k], [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d) -and $d -ge $Min -and $d -le $Max) { return $d }; return $null }
        $look = & $num 'GamepadLookStickDeadZone' 0 1
        $move = & $num 'GamepadMoveStickDeadZone' 0 1
        $ov = & $num 'TweakZoneOverlap' 0 1
        $sc = & $num 'TweakZoneScale' 0 20
        if ($null -ne $look) { $out.LookDeadZone = [int][Math]::Round($look * 100) }
        if ($null -ne $move) { $out.MoveDeadZone = [int][Math]::Round($move * 100) }
        if ($null -ne $ov) { $out.TweakOverlap = [int][Math]::Round($ov * 100) }
        if ($null -ne $sc) { $out.TweakScale = $sc }
        if ($vals.ContainsKey('CombatTweakZone')) {
            $m = ([string]$vals['CombatTweakZone']) -replace '^.*::', ''
            $out.TweakMode = $m
            $out.TweakOff = $m -match '^(None|Off|Disabled|Never)$'
            $out.TweakAimOnly = $m -match '(?i)ads|aim|scope|target'
        }
        if ($null -eq $look) { $out.Message = (Tx 'No look dead zone found in Fortnite''s settings. Type your value instead.'); return $out }
        $out.Ok = $true
        $parts = @(Tx 'dead zone {0} %' $out.LookDeadZone)
        if ($null -ne $out.TweakOverlap) { $parts += Tx 'tweak zone +{0} %' $out.TweakOverlap }
        if ($out.TweakMode) { $parts += Tx 'tweak {0}' $out.TweakMode }
        $out.Message = Tx 'Copied from Fortnite: {0}. Fortnite saves no follow distance in pixels: use Match on screen.' ($parts -join ', ')
    } catch { $out.Ok = $false; $out.Message = (Tx 'Fortnite settings could not be read. Type your values instead.') }
    return $out
}

# The Stick values a Fortnite reading gives (pure): tweak zone = look dead zone + overlap (the reticle floats over the
# dead zone and a bit past it), only while aiming when Fortnite's tweak is set to aiming. Max offset is NOT in the file.
# Returns $null when nothing usable was read. Inferred mapping: Fortnite does not document these values.
function Get-CrossPadFromFortnite($R) {
    if ($null -eq $R -or -not $R.Ok -or $null -eq $R.LookDeadZone) { return $null }
    $zone = [int]$R.LookDeadZone + $(if ($null -ne $R.TweakOverlap) { [int]$R.TweakOverlap } else { 0 })
    [pscustomobject]@{
        Zone = [Math]::Max(5, [Math]::Min(100, $zone))
        Aim  = $(if ($R.TweakAimOnly) { 1 } else { 0 })
        LegacyZone = [Math]::Max(0, [Math]::Min(100, [int]$R.LookDeadZone))
        LegacySens = $(if ($null -ne $R.TweakScale) { [Math]::Max(1, [Math]::Min(30, [int][Math]::Round($R.TweakScale * 10))) } else { $null })
        Off  = [bool]$R.TweakOff
    }
}

# Game size from GameUserSettings.ini (read-only, shared read): { W, H, Mode (0 fullscreen, 1 borderless, 2 windowed) } or $null.
function Read-FortniteGameSize([string]$Path = '') {
    try {
        if (-not $Path) { $Path = $script:App.IniPath }
        $b = Read-CrossFileBytes $Path 4MB
        if ($null -eq $b) { return $null }
        $txt = [Text.Encoding]::UTF8.GetString($b)
        $get = { param($k) $m = [regex]::Match($txt, "(?m)^\s*$k\s*=\s*(-?\d+)"); if ($m.Success) { [int]$m.Groups[1].Value } else { $null } }
        $w = & $get 'ResolutionSizeX'; $h = & $get 'ResolutionSizeY'; $mode = & $get 'FullscreenMode'
        if ($null -eq $w -or $null -eq $h -or $w -lt 320 -or $h -lt 200 -or $w -gt 16384 -or $h -gt 16384) { return $null }
        return [pscustomobject]@{ W = $w; H = $h; Mode = $(if ($null -ne $mode -and $mode -ge 0 -and $mode -le 2) { $mode } else { 0 }) }
    } catch { return $null }
}
