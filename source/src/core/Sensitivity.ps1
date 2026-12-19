# Sensitivity converter maths (WP8). Pure functions: no UI, no file, no setting is touched.
# Every game turns "sensitivity x mouse counts" into a turn angle with its own constant (degrees of yaw per count at
# sensitivity 1). Same turn per cm of mouse travel = same feel, so:
#     cm per 360 = 360 / (Yaw * sens * DPI) * 2.54
#     new sens   = sens * (Yaw_from * DPI_from) / (Yaw_to * DPI_to)
# Yaw constants (degrees per count at sens 1, the values the usual community converters use):
#   Valorant 0.07 | CS2 / Source / Apex Legends 0.022 | Overwatch 2 0.0066 | Rainbow Six Siege 0.00573 | Fortnite 0.005555 (sens in %)
# Scope: base (hip-fire) sensitivity only, no ADS / scope / FOV multipliers. Rainbow Six: the horizontal mouse
# sensitivity value with its 0.00573 yaw. Fortnite: the X sensitivity as shown in the menu (percent).

$script:SensGames = @(
    [pscustomobject]@{ Id = 'fortnite'; Name = 'Fortnite';          Yaw = 0.005555
        Note = 'X sensitivity in percent, as shown in the menu' }   # i18n: keys
    [pscustomobject]@{ Id = 'cs2';      Name = 'Counter-Strike 2';  Yaw = 0.022;    Note = 'sensitivity' }
    [pscustomobject]@{ Id = 'valorant'; Name = 'Valorant';          Yaw = 0.07;     Note = 'sensitivity' }
    [pscustomobject]@{ Id = 'apex';     Name = 'Apex Legends';      Yaw = 0.022
        Note = 'mouse sensitivity' }   # i18n: keys
    [pscustomobject]@{ Id = 'ow2';      Name = 'Overwatch 2';       Yaw = 0.0066;   Note = 'sensitivity' }
    [pscustomobject]@{ Id = 'r6';       Name = 'Rainbow Six Siege'; Yaw = 0.00573
        Note = 'horizontal mouse sensitivity' }   # i18n: keys
    [pscustomobject]@{ Id = 'custom'; Yaw = 0.0
        Name = 'Custom yaw'   # i18n: keys
        Note = 'degrees per count at sensitivity 1' }   # i18n: keys
)
$script:SensYawMax = 10.0
$script:SensDpiMax = 100000

function Get-SensGames { @($script:SensGames) }
# Game names are brands; only the custom entry is translated.
function Get-SensGameName($G) { if ($G.Id -eq 'custom') { return (Tx $G.Name) }; return [string]$G.Name }
function Get-SensGame([string]$Id) { @($script:SensGames | Where-Object { $_.Id -eq $Id })[0] }

# Parses what a player types: 1.27, 1,27, " 800 ". Returns a finite double above 0, else $null.
function ConvertTo-SensNumber($Text) {
    if ($null -eq $Text) { return $null }
    if ($Text -is [double] -or $Text -is [int] -or $Text -is [single] -or $Text -is [decimal]) { $d = [double]$Text }
    else {
        $s = ([string]$Text).Trim().Replace(',', '.')
        if ($s -eq '' -or $s -eq '.' -or $s -notmatch '\A\d{0,9}(\.\d{0,9})?\z') { return $null }
        $d = [double]::Parse($s, [Globalization.CultureInfo]::InvariantCulture)
    }
    if ([double]::IsNaN($d) -or [double]::IsInfinity($d) -or $d -le 0) { return $null }
    return $d
}

# Yaw of a game id; the custom game uses $CustomYaw. $null when unknown or not usable.
function Get-SensYaw([string]$Id, $CustomYaw = $null) {
    $g = Get-SensGame $Id
    if (-not $g) { return $null }
    if ($Id -eq 'custom') {
        $y = ConvertTo-SensNumber $CustomYaw
        if ($null -eq $y -or $y -gt $script:SensYawMax) { return $null }
        return $y
    }
    return [double]$g.Yaw
}

# Centimetres of mouse travel for a full turn. $null if an input is unusable.
function Get-SensCm360([double]$Yaw, $Sens, $Dpi) {
    $s = ConvertTo-SensNumber $Sens; $d = ConvertTo-SensNumber $Dpi
    if ($null -eq $s -or $null -eq $d -or $Yaw -le 0 -or $d -gt $script:SensDpiMax) { return $null }
    return 360.0 / ($Yaw * $s * $d) * 2.54
}

# The conversion. Returns { Ok; Message; Sens (new, full precision); Text (rounded); Cm360; In360; FromYaw; ToYaw }.
function Convert-Sensitivity([string]$FromId, $Sens, $DpiFrom, [string]$ToId, $DpiTo, $CustomYaw = $null) {
    $r = [pscustomobject]@{ Ok = $false; Message = ''; Sens = 0.0; Text = ''; Cm360 = 0.0; In360 = 0.0; FromYaw = 0.0; ToYaw = 0.0 }
    $yf = Get-SensYaw $FromId $CustomYaw; $yt = Get-SensYaw $ToId $CustomYaw
    if ($null -eq $yf -or $null -eq $yt) {
        $r.Message = if ((Get-SensGame $FromId) -and (Get-SensGame $ToId)) { Tx 'Enter a custom yaw above 0 (for example 0.022).' } else { Tx 'Pick a game on both sides.' }
        return $r
    }
    $s = ConvertTo-SensNumber $Sens
    if ($null -eq $s) { $r.Message = (Tx 'Enter your sensitivity (a number above 0).'); return $r }
    $df = ConvertTo-SensNumber $DpiFrom; $dt = ConvertTo-SensNumber $DpiTo
    if ($null -eq $df -or $null -eq $dt -or $df -gt $script:SensDpiMax -or $dt -gt $script:SensDpiMax) { $r.Message = (Tx 'Enter both mouse DPI values (for example 800).'); return $r }
    $cm = Get-SensCm360 $yf $s $df
    $new = $s * ($yf * $df) / ($yt * $dt)
    $r.Ok = $true; $r.Sens = $new; $r.Text = Format-SensValue $new
    $r.Cm360 = $cm; $r.In360 = $cm / 2.54; $r.FromYaw = $yf; $r.ToYaw = $yt
    return $r
}

# 3 decimals (4 below 0.1), trailing zeros removed: 1.273, 0.4, 12.5.
function Format-SensValue([double]$V) {
    $dec = if ($V -lt 0.1) { 4 } else { 3 }
    $t = ([Math]::Round($V, $dec)).ToString('0.' + ('0' * $dec), [Globalization.CultureInfo]::InvariantCulture).TrimEnd('0').TrimEnd('.')
    if ($t -eq '' -or $t -eq '0') { return ([Math]::Round($V, 8)).ToString('0.########', [Globalization.CultureInfo]::InvariantCulture) }
    return $t
}
function Format-SensDistance([double]$Cm) { ([Math]::Round($Cm, 1)).ToString('0.0', [Globalization.CultureInfo]::InvariantCulture) }

# One line to paste into a chat or a note ('' when the inputs are not usable).
function Get-SensSummary([string]$FromId, $Sens, $DpiFrom, [string]$ToId, $DpiTo, $CustomYaw = $null) {
    $r = Convert-Sensitivity $FromId $Sens $DpiFrom $ToId $DpiTo $CustomYaw
    if (-not $r.Ok) { return '' }
    $a = Get-SensGame $FromId; $b = Get-SensGame $ToId
    $ci = [Globalization.CultureInfo]::InvariantCulture
    return (Tx '{0} {1} @ {2} DPI = {3} {4} @ {5} DPI ({6} cm per 360)' (Get-SensGameName $a) (Format-SensValue (ConvertTo-SensNumber $Sens)) ((ConvertTo-SensNumber $DpiFrom).ToString('0.##', $ci)) (Get-SensGameName $b) $r.Text ((ConvertTo-SensNumber $DpiTo).ToString('0.##', $ci)) (Format-Num ([Math]::Round($r.Cm360, 1)) '0.0'))
}
