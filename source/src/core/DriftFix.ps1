# Stick drift counter (software, FastConfig only). Pure logic; the maths live in src\ui\DriftFix.cs, the UI in
# src\app\SticksPage.ps1 (Utilities > Stick calibration & drift) and the Controller page "Drift fix" tab.
# Honest scope: it only corrects the right-stick value that FastConfig's OWN stick-follow crosshair uses. The game still
# receives the raw pad: to change that, an external tool is needed (Extra tools: DS4Windows, reWASD, Steam Input).
#   settings.padDriftOn      master switch
#   settings.padDriftIgnore  ignore zone (%) for a controller that was never measured (0..20)
#   settings.padDriftSlots   per controller = XInput slot 0..3 (XInput gives no serial number): { slot, offX, offY, ignore, at }
#                            offX / offY = resting position of the right stick in 1/1000 of full travel, ignore = %

$script:DriftIgnoreMax = 20
$script:DriftOffsetTooBig = 350    # 1/1000: beyond this a dead zone cannot hide the drift (stick needs repair)

function ConvertTo-DriftSlots($Raw) {
    $out = New-Object Collections.ArrayList; $seen = @{}
    foreach ($e in @($Raw | Select-Object -First 16)) {
        if ($null -eq $e -or $e -is [string] -or $e -is [ValueType]) { continue }
        $g = { param($n) if ($e -is [Collections.IDictionary]) { $e[$n] } elseif ($e.PSObject.Properties[$n]) { $e.$n } else { $null } }
        $slot = Limit-Int (& $g 'slot') -9 99 -9
        if ($slot -lt 0 -or $slot -gt 3 -or $seen.ContainsKey($slot)) { continue }
        $seen[$slot] = $true
        $at = [string](& $g 'at'); if ($at.Length -gt 40 -or $at -notmatch '^[0-9T:.\-]*$') { $at = '' }
        [void]$out.Add([pscustomobject]@{ slot = $slot; offX = (Limit-Int (& $g 'offX') -500 500 0); offY = (Limit-Int (& $g 'offY') -500 500 0)
            ignore = (Limit-Int (& $g 'ignore') 0 $script:DriftIgnoreMax 5); at = $at })
    }
    return @($out.ToArray() | Sort-Object slot)
}
function Get-DriftFixOn { $s = $script:Store.settings; [bool]($s.PSObject.Properties['padDriftOn'] -and $s.padDriftOn -eq $true) }
function Get-DriftFixIgnore { $s = $script:Store.settings; if ($s.PSObject.Properties['padDriftIgnore']) { Limit-Int $s.padDriftIgnore 0 $script:DriftIgnoreMax 5 } else { 5 } }
function Get-DriftFixSlots { $s = $script:Store.settings; if ($s.PSObject.Properties['padDriftSlots']) { return @(ConvertTo-DriftSlots $s.padDriftSlots) }; return @() }
function Get-DriftFixSlot([int]$Slot) { @(Get-DriftFixSlots | Where-Object { $_.slot -eq $Slot })[0] }

# From the right-stick samples of a resting pad: where it rests (offset) and how far it still wanders around that spot.
# The ignore zone covers that wander plus 1 point. $null when there are too few samples.
function Get-DriftFixFromSamples($Xs, $Ys) {
    $n = @($Xs).Count
    if ($n -lt 10 -or @($Ys).Count -lt $n) { return $null }
    $mx = 0.0; $my = 0.0
    for ($i = 0; $i -lt $n; $i++) { $mx += $Xs[$i]; $my += $Ys[$i] }
    $mx /= $n; $my /= $n
    $res = 0.0
    for ($i = 0; $i -lt $n; $i++) { $d = [Math]::Sqrt([Math]::Pow($Xs[$i] - $mx, 2) + [Math]::Pow($Ys[$i] - $my, 2)); if ($d -gt $res) { $res = $d } }
    $off = [Math]::Sqrt($mx * $mx + $my * $my)
    $ignore = [Math]::Min($script:DriftIgnoreMax, [int][Math]::Ceiling($res * 100) + 1)
    [pscustomobject]@{ OffX = [int][Math]::Round($mx * 1000); OffY = [int][Math]::Round($my * 1000); OffsetPct = [Math]::Round($off * 100, 1); WanderPct = [Math]::Round($res * 100, 1)
        Ignore = $ignore; Samples = $n; TooBig = (($off * 1000) -ge $script:DriftOffsetTooBig); Moved = ($res -gt 0.06) }
}
# Plain line about a measure (UI).
function Get-DriftFixSummary($M) {
    if (-not $M) { return (Tx 'Not measured yet.') }
    if ($M.Moved) { return (Tx 'The stick moved during the test. Put the controller down flat and measure again.') }
    $dir = Get-DirectionText (Get-DirectionName ($M.OffX / 1000.0) ($M.OffY / 1000.0))
    if ($M.TooBig) { return (Tx 'The stick rests {0}% off centre ({1}). Too far for software: it needs cleaning or repair.' $M.OffsetPct $dir) }
    if ($M.OffsetPct -lt 1 -and $M.WanderPct -lt 2) { return (Tx 'Right stick rests at the centre ({0}% off). Ignore zone {1}% is plenty.' $M.OffsetPct $M.Ignore) }
    Tx 'Right stick rests {0}% {1}. The counter takes that away and ignores up to {2}% around it.' $M.OffsetPct $dir $M.Ignore
}

# Saves the measure for one controller (and the master switch stays as it is).
function Set-DriftFixSlot([int]$Slot, $M, [switch]$NoSave) {
    if ($Slot -lt 0 -or $Slot -gt 3 -or -not $M) { return }
    $list = @(Get-DriftFixSlots | Where-Object { $_.slot -ne $Slot })
    $list += [pscustomobject]@{ slot = $Slot; offX = [int]$M.OffX; offY = [int]$M.OffY; ignore = [int]$M.Ignore; at = (Get-Date).ToString('s') }
    Set-StoreSetting 'padDriftSlots' @(ConvertTo-DriftSlots $list)
    Sync-DriftFix
    if (-not $NoSave) { Save-Store }
}
function Remove-DriftFixSlot([int]$Slot) {
    Set-StoreSetting 'padDriftSlots' @(Get-DriftFixSlots | Where-Object { $_.slot -ne $Slot })
    Sync-DriftFix; Save-Store
}
function Set-DriftFixOn([bool]$On) { Set-StoreSetting 'padDriftOn' $On; Sync-DriftFix; Save-Store }
function Set-DriftFixIgnore([int]$Pct) { Set-StoreSetting 'padDriftIgnore' (Limit-Int $Pct 0 $script:DriftIgnoreMax 5); Sync-DriftFix; Save-Store }

# The settings go to the native side (CrossFollow reads them 60 times a second). Safe before the native code is loaded.
function Sync-DriftFix {
    if (-not ('DriftFix' -as [type])) { return }
    try {
        [DriftFix]::Reset()
        [DriftFix]::On = (Get-DriftFixOn)
        [DriftFix]::DefaultIgnore = [single]((Get-DriftFixIgnore) / 100.0)
        foreach ($e in @(Get-DriftFixSlots)) { [DriftFix]::Set([int]$e.slot, [single]($e.offX / 1000.0), [single]($e.offY / 1000.0), [single]($e.ignore / 100.0)) }
    } catch { Write-Log WARN "Drift fix: $($_.Exception.Message)" }
}
function Get-DriftSlotName([int]$Slot) { if ($Slot -lt 0) { Tx 'No controller' -C slot } else { Tx 'Controller {0}' ($Slot + 1) } }
