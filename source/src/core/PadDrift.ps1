# Controller stick drift: statistics of a resting stick, a verdict, a suggested in-game dead zone and a small history.
# Pure logic (no UI, no controller access): the page is src\app\ControllerPage.ps1.
# Honest scope: FastConfig only MEASURES (read-only XInput). It cannot change what the game receives from the pad,
# so the fix it gives is the dead zone value to set in Fortnite's own controller settings.

function Get-DirectionName([double]$X, [double]$Y) {
    if ([Math]::Sqrt($X * $X + $Y * $Y) -lt 0.01) { return 'centred' }
    $a = [Math]::Atan2($Y, $X) * 180.0 / [Math]::PI   # 0 = right, 90 = up
    if ($a -lt 0) { $a += 360 }
    $names = 'right', 'up-right', 'up', 'up-left', 'left', 'down-left', 'down', 'down-right'
    return $names[[int]([Math]::Floor(($a + 22.5) / 45.0)) % 8]
}
# Shown words for a direction id (the id itself stays English: it is saved in the history).
function Get-DirectionText([string]$Dir) {
    switch ($Dir) {
        'right' { return (Tx 'right' -C dir) } 'up-right' { return (Tx 'up-right' -C dir) } 'up' { return (Tx 'up' -C dir) } 'up-left' { return (Tx 'up-left' -C dir) }
        'left' { return (Tx 'left' -C dir) } 'down-left' { return (Tx 'down-left' -C dir) } 'down' { return (Tx 'down' -C dir) } 'down-right' { return (Tx 'down-right' -C dir) }
        'centred' { return (Tx 'centred' -C dir) }
    }
    return $Dir
}
# 'Left' / 'Right' (ids) as the word that goes in a sentence about a stick.
function Get-StickSideText([string]$Side) { if ($Side -eq 'Left') { return (Tx 'Left' -C stick) }; return (Tx 'Right' -C stick) }

# $Xs / $Ys: samples of ONE stick at rest, each from -1 to 1 (y up).
function Get-DriftStats($Xs, $Ys) {
    $n = @($Xs).Count
    if ($n -lt 10) { return $null }
    $mx = 0.0; $my = 0.0
    for ($i = 0; $i -lt $n; $i++) { $mx += $Xs[$i]; $my += $Ys[$i] }
    $mx /= $n; $my /= $n
    $peak = 0.0; $var = 0.0
    for ($i = 0; $i -lt $n; $i++) {
        $m = [Math]::Sqrt($Xs[$i] * $Xs[$i] + $Ys[$i] * $Ys[$i]); if ($m -gt $peak) { $peak = $m }
        $dx = $Xs[$i] - $mx; $dy = $Ys[$i] - $my; $var += $dx * $dx + $dy * $dy
    }
    $mag = [Math]::Sqrt($mx * $mx + $my * $my)
    $pct = [Math]::Round($mag * 100, 1)
    $verdict = if ($pct -lt 3) { 'Healthy' } elseif ($pct -lt 8) { 'Light drift' } elseif ($pct -lt 15) { 'Strong drift' } else { 'Heavy drift' }   # i18n-ok (ids, translated by Get-DriftAdvice)
    $rec = if ($peak -lt 0.03) { 0 } else { [Math]::Min(50, [int][Math]::Ceiling($peak * 100) + 2) }
    [pscustomobject]@{
        Samples = $n; MeanX = $mx; MeanY = $my; Percent = $pct; Direction = (Get-DirectionName $mx $my)
        Noise = [Math]::Round([Math]::Sqrt($var / $n) * 100, 1); PeakPercent = [Math]::Round($peak * 100, 1)
        Verdict = $verdict; DeadZone = $rec
    }
}

function Get-DriftAdvice($S, [string]$Stick, [string]$Game = (Tx 'your game')) {
    $side = Get-StickSideText $Stick
    if (-not $S) { return (Tx '{0} stick: not enough data.' $side) }
    if ($S.DeadZone -eq 0) { return (Tx '{0} stick is healthy ({1}% off centre). No dead zone needed.' $side $S.Percent) }
    $dir = Get-DirectionText $S.Direction
    if ($S.Percent -ge 35) { return (Tx '{0} stick drifts {1}% {2}. Too strong for a dead zone: the stick needs cleaning, repair or replacement.' $side $S.Percent $dir) }
    $word = switch ($S.Verdict) { 'Light drift' { Tx 'light drift' } 'Strong drift' { Tx 'strong drift' } 'Heavy drift' { Tx 'heavy drift' } default { Tx 'healthy' } }
    return (Tx '{0} stick drifts {1}% {2} ({3}). In the controller settings of {4}, set its Dead Zone to at least {5}%.' $side $S.Percent $dir $word $Game $S.DeadZone)
}

# Plain-word level of one stick: 'none' (no dead zone needed), 'small', 'strong'; '' when not measured.
function Get-DriftLevel($S) {
    if (-not $S) { return '' }
    if ($S.DeadZone -eq 0) { return 'none' }
    if ($S.Percent -lt 8) { return 'small' }
    return 'strong'
}

# The result at a glance, for both sticks: one verdict, which stick, which way, ONE dead zone to type into the game.
# Level: unknown / none / small / strong. Zone: $null (not tested), 0 (nothing to change) or the % to set (worst stick).
function Get-DriftVerdict($Left, $Right) {
    $lv = Get-DriftLevel $Left; $rv = Get-DriftLevel $Right
    if (-not $lv -and -not $rv) {
        return [pscustomobject]@{ Level = 'unknown'; Title = (Tx 'Not tested yet'); Line = (Tx 'Run the test to see if a stick drifts.'); Zone = $null; ZoneFor = ''; Note = ''; Copy = '' }
    }
    $rank = @{ '' = 0; 'none' = 0; 'small' = 1; 'strong' = 2 }
    $level = if ($rank[$lv] -ge $rank[$rv]) { $lv } else { $rv }
    if (-not $level) { $level = 'none' }
    $bad = @(@(@('Left', $Left, $lv), @('Right', $Right, $rv)) | Where-Object { $_[2] -eq 'small' -or $_[2] -eq 'strong' })
    $parts = foreach ($s in @(@('Left', $Left, $lv), @('Right', $Right, $rv))) {
        $side = Get-StickSideText $s[0]
        if (-not $s[2]) { @{ Text = (Tx '{0} stick: no data.' $side); Pulls = $false } }
        elseif ($s[2] -eq 'none') { @{ Text = (Tx '{0} stick is fine.' $side); Pulls = $false } }
        else { @{ Text = (Tx '{0} stick pulls {1}, {2}% off centre.' $side (Get-DirectionText $s[1].Direction) $s[1].Percent); Pulls = $true } }
    }
    if ($level -eq 'none') { $line = if ($lv -and $rv) { Tx 'Both sticks rest at the centre.' } else { @($parts | ForEach-Object { $_.Text }) -join ' ' } }
    else { $line = (@($parts | Sort-Object { $_.Pulls } -Descending | ForEach-Object { $_.Text })) -join ' ' }
    $zone = 0; $for = ''
    if ($bad.Count) {
        $zone = [int](($bad | ForEach-Object { $_[1].DeadZone } | Measure-Object -Maximum).Maximum)
        $for = if ($bad.Count -eq 2) { 'Both sticks' } else { "$($bad[0][0]) stick" }   # i18n-ok (ids, compared by the page)
    }
    $note = if (@($bad | Where-Object { $_[1].Percent -ge 35 }).Count) { Tx 'Too strong for a dead zone alone: the stick needs cleaning or repair.' } else { '' }
    $copy = if ($zone -le 0) { '' } elseif ($bad.Count -eq 2) { Tx 'Left and right stick dead zone: {0}%' $zone } elseif ($bad[0][0] -eq 'Left') { Tx 'Left stick dead zone: {0}%' $zone } else { Tx 'Right stick dead zone: {0}%' $zone }
    $title = switch ($level) { 'small' { Tx 'Drift: small' } 'strong' { Tx 'Drift: strong' } default { Tx 'Drift: none' } }
    [pscustomobject]@{ Level = $level; Title = $title; Line = $line; Zone = $zone; ZoneFor = $for; Note = $note; Copy = $copy }
}

function Get-PadHistory { if ($script:Store.settings.PSObject.Properties['padHistory']) { return @($script:Store.settings.padHistory) }; return @() }
function Add-PadHistory($Left, $Right) {
    $h = @(Get-PadHistory) + [pscustomobject]@{
        date = (Get-Date).ToString('s')
        l = $(if ($Left) { $Left.Percent } else { $null }); r = $(if ($Right) { $Right.Percent } else { $null })
        ld = $(if ($Left) { $Left.Direction } else { '' }); rd = $(if ($Right) { $Right.Direction } else { '' })
        lz = $(if ($Left) { $Left.DeadZone } else { $null }); rz = $(if ($Right) { $Right.DeadZone } else { $null })
    }
    if ($h.Count -gt 30) { $h = $h[($h.Count - 30)..($h.Count - 1)] }
    if ($null -eq $script:Store.settings.PSObject.Properties['padHistory']) { $script:Store.settings | Add-Member -NotePropertyName padHistory -NotePropertyValue $h -Force } else { $script:Store.settings.padHistory = $h }
    Save-Store
}

# "Right stick drift: 2.1% -> 6.4% since 12 Nov" (needs at least two measures of that stick)
function Get-DriftTrend([string]$Stick) {
    $key = if ($Stick -eq 'Left') { 'l' } else { 'r' }
    $pts = @(Get-PadHistory | Where-Object { $null -ne $_.$key })
    if ($pts.Count -lt 2) { return '' }
    $a = $pts[0]; $b = $pts[$pts.Count - 1]
    $d = Format-UiDate ([datetime]$a.date) 'd MMM'   # i18n-ok
    $word = if ($b.$key -gt $a.$key + 0.5) { Tx 'getting worse' } elseif ($b.$key -lt $a.$key - 0.5) { Tx 'improving' } else { Tx 'stable' }
    return (Tx '{0} stick: {1}% {2} {3}% since {4} ({5})' (Get-StickSideText $Stick) $a.$key ([string][char]0x2192) $b.$key $d $word)
}

# ---------- Response curves (sticks and triggers) ----------
# Stored in settings.padTune (flat, every value clamped on read). The maths live in src\ui\PadCurve.cs.
# What they drive: the crosshair "follow the right stick" loop (when 'cross' is on) and the Controller page views;
# the dead zones are also given as values to type into the game (Get-PadGameSummary). A game never receives them.
$script:PadPresetNames = 'Default', 'Precise aim', 'Fast turn'   # i18n: keys#pad
$script:PadPresets = @{
    'Default'     = @{ lIn = 10; lOut = 100; lCurve = 0; rIn = 10; rOut = 100; rCurve = 0 }
    'Precise aim' = @{ lIn = 10; lOut = 100; lCurve = 0; rIn = 8; rOut = 95; rCurve = 40 }
    'Fast turn'   = @{ lIn = 10; lOut = 100; lCurve = 0; rIn = 8; rOut = 85; rCurve = -40 }
}

function New-PadTune {
    [pscustomobject]@{ lIn = 10; lOut = 100; lCurve = 0; rIn = 10; rOut = 100; rCurve = 0; tDead = 5; tPress = 50; preset = 'Default'; cross = $false }
}

# Clean tune from anything (saved settings, a backup file): unknown keys dropped, numbers clamped, nothing executed.
function ConvertTo-PadTune($O) {
    $t = New-PadTune
    if ($null -eq $O -or $O -is [string] -or $O -is [ValueType]) { return $t }
    $get = { param($k) if ($O.PSObject.Properties[$k]) { $O.$k } else { $null } }
    foreach ($s in 'l', 'r') {
        $in = Limit-Int (& $get "$($s)In") 0 40 10
        $out = Limit-Int (& $get "$($s)Out") 50 100 100
        if ($out -lt $in + 10) { $out = $in + 10 }
        $t."$($s)In" = $in; $t."$($s)Out" = $out; $t."$($s)Curve" = Limit-Int (& $get "$($s)Curve") -100 100 0
    }
    $t.tDead = Limit-Int (& $get 'tDead') 0 40 5
    $t.tPress = Limit-Int (& $get 'tPress') 5 95 50
    if ($t.tPress -lt $t.tDead + 5) { $t.tPress = [Math]::Min(95, $t.tDead + 5) }
    $p = [string](& $get 'preset'); $t.preset = if ($script:PadPresetNames -contains $p) { $p } else { 'Custom' }   # i18n-ok
    $t.cross = ConvertTo-FlagBool (& $get 'cross') $false
    return $t
}

function Get-PadTune {
    $s = $script:Store.settings
    if ($s -and $s.PSObject.Properties['padTune']) { return (ConvertTo-PadTune $s.padTune) }
    return (New-PadTune)
}

# $NoSave: the page saves a moment later (slider drags would otherwise rewrite data.json on every tick).
function Set-PadTune($Tune, [switch]$NoSave) {
    $t = ConvertTo-PadTune $Tune
    if ($null -eq $script:Store.settings.PSObject.Properties['padTune']) { $script:Store.settings | Add-Member -NotePropertyName padTune -NotePropertyValue $t -Force } else { $script:Store.settings.padTune = $t }
    Sync-PadTune $t
    if (-not $NoSave) { Save-Store }
    return $t
}

# Pushes the tune to the native side (crosshair follow loop). Safe before the native code is loaded.
function Sync-PadTune($Tune = $null) {
    if (-not ('PadCurve' -as [type])) { return }
    try {
        $t = if ($Tune) { $Tune } else { Get-PadTune }
        [PadCurve]::Left.Set([int]$t.lIn, [int]$t.lOut, [int]$t.lCurve)
        [PadCurve]::Right.Set([int]$t.rIn, [int]$t.rOut, [int]$t.rCurve)
        [PadCurve]::CrossUsesCurve = [bool]$t.cross
    } catch { Write-Log WARN "Pad tune: $($_.Exception.Message)" }
    [PadCurve]::Ready = $true
}

# Last dead zone the drift test advised for a stick ($null when never measured).
function Get-PadDriftZone([string]$Stick) {
    $key = if ($Stick -eq 'Left') { 'lz' } else { 'rz' }
    $h = @(Get-PadHistory | Where-Object { $_.PSObject.Properties[$key] -and $null -ne $_.$key })
    if (-not $h.Count) { return $null }
    return (Limit-Int $h[$h.Count - 1].$key 0 50 0)
}

# A preset applied on top of the current tune; the dead zones never go below what the drift test advised.
function Get-PadPresetTune([string]$Name, $Current = $null) {
    $t = if ($Current) { ConvertTo-PadTune $Current } else { Get-PadTune }
    $p = $script:PadPresets[$Name]; if (-not $p) { return $t }
    foreach ($k in $p.Keys) { $t.$k = $p[$k] }
    $dl = Get-PadDriftZone 'Left'; $dr = Get-PadDriftZone 'Right'
    if ($null -ne $dl -and $dl -gt $t.lIn) { $t.lIn = [Math]::Min(40, $dl) }
    if ($null -ne $dr -and $dr -gt $t.rIn) { $t.rIn = [Math]::Min(40, $dr) }
    $t.preset = $Name
    return (ConvertTo-PadTune $t)
}

function Get-PadCurveName([int]$Curve) {
    if ($Curve -ge 15) { return 'Smooth' }   # i18n: keys#curve
    if ($Curve -le -15) { return 'Aggressive' }   # i18n: keys#curve
    return 'Linear'   # i18n: keys#curve
}
function Format-PadCurve([int]$Curve) {
    if ($Curve -eq 0) { return (Tx 'Linear' -C curve) }
    $n = Get-PadCurveName $Curve; $v = if ($Curve -gt 0) { "+$Curve" } else { "$Curve" }
    if ($n -eq 'Linear') { return $v }
    return "$(Tx $n -C curve) $v"
}

# Values to type into the game's own controller settings (where it has them).
function Get-PadGameSummary($Tune = $null) {
    $t = if ($Tune) { ConvertTo-PadTune $Tune } else { Get-PadTune }
    $lines = New-Object Collections.Generic.List[string]
    foreach ($s in @(@('Left', 'l'), @('Right', 'r'))) {
        $z = [int]$t."$($s[1])In"; $d = Get-PadDriftZone $s[0]
        $note = ''
        if ($null -ne $d -and $d -gt $z) { $z = $d; $note = 'drift' }
        $line = if ($s[0] -eq 'Left') { Tx 'Left stick dead zone: {0}%' $z } else { Tx 'Right stick dead zone: {0}%' $z }
        if ($note) { $line = Tx '{0} (drift test)' $line }
        $lines.Add($line)
    }
    $cn = Get-PadCurveName ([int]$t.rCurve); $shown = Tx $cn -C curve
    $lines.Add($(switch ($cn) { 'Smooth' { Tx 'Aim curve: {0} (Exponential, if the game offers it)' $shown } 'Aggressive' { Tx 'Aim curve: {0} (Linear + higher sensitivity)' $shown } default { Tx 'Aim curve: {0}' $shown } }))
    $lines.Add((Tx 'Triggers: dead zone {0}%, press at {1}%' $t.tDead $t.tPress))
    return ($lines -join "`n")
}

# Same values as tiles for the Controller page: Label, Value, Sub (small note under the value).
function Get-PadGameValues($Tune = $null) {
    $t = if ($Tune) { ConvertTo-PadTune $Tune } else { Get-PadTune }
    $out = foreach ($s in @(@('Left', 'l'), @('Right', 'r'))) {
        $z = [int]$t."$($s[1])In"; $d = Get-PadDriftZone $s[0]; $sub = ''
        if ($null -ne $d -and $d -gt $z) { $z = $d; $sub = Tx 'from drift test' }
        $label = if ($s[0] -eq 'Left') { Tx 'Left stick dead zone' } else { Tx 'Right stick dead zone' }
        [pscustomobject]@{ Label = $label; Value = (Format-Pct $z); Sub = $sub }
    }
    $cn = Get-PadCurveName ([int]$t.rCurve)
    $hint = switch ($cn) { 'Smooth' { Tx 'Exponential, if offered' } 'Aggressive' { Tx 'Linear + higher sensitivity' } default { '' } }
    @($out) + [pscustomobject]@{ Label = (Tx 'Aim curve'); Value = (Tx $cn -C curve); Sub = $hint } +
        [pscustomobject]@{ Label = (Tx 'Triggers'); Value = "$(Format-Pct $t.tDead) / $(Format-Pct $t.tPress)"; Sub = (Tx 'dead zone / press at') }
}

# Drift history from anything (backup file): at most 30 clean entries, oldest first.
function ConvertTo-PadHistory($Raw) {
    $dirs = @('', 'centred', 'right', 'up-right', 'up', 'up-left', 'left', 'down-left', 'down', 'down-right')
    $out = New-Object Collections.ArrayList
    foreach ($e in @($Raw)) {
        if ($null -eq $e -or $e -is [string] -or $e -is [ValueType]) { continue }
        $dt = [datetime]::MinValue
        if (-not [datetime]::TryParse([string]$e.date, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$dt)) { continue }
        $num = { param($v) if ($null -eq $v) { return $null }; $d = 0.0; if ([double]::TryParse([string]$v, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { [Math]::Round([Math]::Max(0, [Math]::Min(100, $d)), 1) } else { $null } }
        $l = & $num $e.l; $r = & $num $e.r
        if ($null -eq $l -and $null -eq $r) { continue }
        $ld = [string]$e.ld; $rd = [string]$e.rd
        [void]$out.Add([pscustomobject]@{
            date = $dt.ToString('s'); l = $l; r = $r
            ld = $(if ($dirs -contains $ld) { $ld } else { '' }); rd = $(if ($dirs -contains $rd) { $rd } else { '' })
            lz = $(if ($null -ne $e.lz) { Limit-Int $e.lz 0 50 0 } else { $null }); rz = $(if ($null -ne $e.rz) { Limit-Int $e.rz 0 50 0 } else { $null })
        })
    }
    $a = @($out | Sort-Object date)
    if ($a.Count -gt 30) { $a = $a[($a.Count - 30)..($a.Count - 1)] }
    return $a
}
