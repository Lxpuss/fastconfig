# History of changes applied to the system, with a safe one-step-at-a-time undo.
#   store.history = [ { id, t (ISO time), kind, text, undone, undo } ]   oldest first, capped at 100
#   undo = system state BEFORE the change (see Get-SystemState), kept only for the most recent entries.
# Undo only targets the newest change: if that change cannot be undone, nothing older is touched.
# Screen and gamma calls go through $script:SysIO so the tests never touch the real display.

$script:HistoryMax = 100
$script:HistoryUndoDepth = 12
$script:HistoryKinds = @('activate', 'deactivate', 'preset', 'game', 'image', 'graphics', 'undo', 'recover')
$script:ImageShadow = $null   # image values last applied by FastConfig (@{bri,con,gam}), $null = neutral

$script:SysIO = @{
    Current    = { [Display]::Current() }
    Native     = { [Display]::Native() }
    SetRes     = { param($Res, $Stretch) Set-ScreenResolution $Res $Stretch }
    RestoreRes = { Restore-ScreenResolution }
    Gamma      = { param($Bri, $Con, $Gam) Set-ImageAdjust $Bri $Con $Gam }
}

function ConvertTo-HistoryList($List) {
    $out = New-Object Collections.Generic.List[object]
    foreach ($e in @($List)) {
        if ($null -eq $e -or $e -is [string] -or $e -is [ValueType]) { continue }
        $kind = [string]$e.kind
        if ($script:HistoryKinds -notcontains $kind) { continue }
        $t = [datetime]::MinValue
        if (-not [datetime]::TryParse([string]$e.t, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind, [ref]$t)) { continue }
        $text = (([string]$e.text) -replace '[\x00-\x1F\x7F]', ' ').Trim()
        if ($text.Length -gt 160) { $text = $text.Substring(0, 160) }
        $out.Add([pscustomobject][ordered]@{
            id = ([string]$e.id -replace '[^0-9a-f]', ''); t = $t.ToString('o'); kind = $kind; text = $text
            undone = ($e.undone -is [bool] -and $e.undone); undo = $e.undo
        })
    }
    $a = $out.ToArray()
    if ($a.Count -gt $script:HistoryMax) { $a = $a[($a.Count - $script:HistoryMax)..($a.Count - 1)] }
    return $a   # callers wrap in @()
}

function Get-History { @($script:Store.history | Where-Object { $_ }) }

function Copy-GfxValues($List) {
    if ($null -eq $List) { return $null }
    @(@($List) | Where-Object { $_ } | ForEach-Object { [pscustomobject]@{ section = [string]$_.section; key = [string]$_.key; value = $(if ($null -ne $_.value) { [string]$_.value } else { $null }) } })
}

# What FastConfig has applied right now. -WithProfile also keeps the profile being edited (preset / game changes);
# -NoGfx skips the Fortnite file (changes that never touch it, e.g. image sliders).
function Get-SystemState([switch]$WithProfile, [switch]$NoGfx) {
    $s = $script:Store
    $res = ''
    try {
        $c = & $script:SysIO.Current; $n = & $script:SysIO.Native
        if ($c[0] -ne $n[0] -or $c[1] -ne $n[1]) { $res = "$($c[0])x$($c[1])" }
    } catch { }
    $active = [bool]$s.state.active
    $img = $null
    if ($active -and $script:Cur) { $img = [pscustomobject]@{ bri = [int]$script:Cur.bri; con = [int]$script:Cur.con; gam = [int]$script:Cur.gam } }
    $gfx = $null
    if (-not $NoGfx -and $script:FortnitePart -and $script:App.IniPath -and (Test-Path -LiteralPath $script:App.IniPath)) {
        try {
            $keys = @{}; $changes = New-Object Collections.Generic.List[object]
            $src = @()
            if ($script:Cur) { $src += @(Build-GfxChanges $script:Cur) }
            if ($s.snapshot) { $src += @($s.snapshot) }
            foreach ($c in $src) { $k = "$($c.section)|$($c.key)"; if (-not $keys.ContainsKey($k)) { $keys[$k] = $true; $changes.Add($c) } }
            if ($changes.Count) { $gfx = Copy-GfxValues (Get-GfxSnapshot $changes.ToArray()) }
        } catch { $gfx = $null }
    }
    $cross = $false
    if (Get-Command Test-CrosshairShown -ErrorAction SilentlyContinue) { try { $cross = [bool](Test-CrosshairShown) } catch { } }
    [pscustomobject][ordered]@{
        active   = $active
        res      = $res
        stretch  = $(if ($script:Cur -and (Test-Path Function:Get-PresetStretch)) { [bool](Get-PresetStretch $script:Cur ([bool]$s.settings.stretch)) } else { [bool]$s.settings.stretch })   # WP3: the preset's stretchMode
        image    = $img
        snapshot = Copy-GfxValues $s.snapshot
        pending  = [bool]$s.state.pendingRestore
        kept     = [bool]($s.state.PSObject.Properties['gameKept'] -and $s.state.gameKept)
        gfx      = $gfx
        cross    = $cross
        perf     = [bool]$script:PerfSessionOn
        working  = $(if ($WithProfile -and $script:Cur) { ConvertTo-Profile $script:Cur } else { $null })
    }
}

function Update-ImageShadow {
    $script:ImageShadow = if ($script:Store.state.active -and $script:Cur) { [pscustomobject]@{ bri = [int]$script:Cur.bri; con = [int]$script:Cur.con; gam = [int]$script:Cur.gam } } else { $null }
}

# Adds an entry (newest last). -Coalesce: a change of the same kind within 20 s updates the last entry
# instead (slider drags), keeping the state from before the first change.
function Add-HistoryEntry([string]$Kind, [string]$Text, $Before = $null, [switch]$Coalesce) {
    if ($script:HistoryKinds -notcontains $Kind) { return $null }
    $list = @(Get-History)
    $now = Get-Date
    if ($Coalesce -and $list.Count) {
        $last = $list[$list.Count - 1]
        $lt = [datetime]::MinValue
        if ($last.kind -eq $Kind -and -not $last.undone -and [datetime]::TryParse([string]$last.t, [ref]$lt) -and ($now - $lt).TotalSeconds -lt 20) {
            $last.text = $Text; $last.t = $now.ToString('o')
            Save-Store; Update-ImageShadow
            if (Get-Command Update-HistoryUi -ErrorAction SilentlyContinue) { Update-HistoryUi }
            return $last
        }
    }
    $e = [pscustomobject][ordered]@{ id = [guid]::NewGuid().ToString('N').Substring(0, 12); t = $now.ToString('o'); kind = $Kind; text = $Text; undone = $false; undo = $Before }
    $list += $e
    if ($list.Count -gt $script:HistoryMax) { $list = $list[($list.Count - $script:HistoryMax)..($list.Count - 1)] }
    # only the most recent entries keep their (large) undo state
    $kept = 0
    for ($i = $list.Count - 1; $i -ge 0; $i--) {
        if ($null -ne $list[$i].undo) { $kept++; if ($kept -gt $script:HistoryUndoDepth) { $list[$i].undo = $null } }
    }
    $script:Store.history = $list
    Save-Store
    Update-ImageShadow
    Write-Log INFO "History: [$Kind] $Text"
    if (Get-Command Update-HistoryUi -ErrorAction SilentlyContinue) { Update-HistoryUi }
    return $e
}

# Never lets a history problem break the action that was just done.
function Add-HistoryChange([string]$Kind, [string]$Text, $Before = $null, [switch]$Coalesce) {
    try { return (Add-HistoryEntry $Kind $Text $Before -Coalesce:$Coalesce) } catch { Write-Log WARN "History: $($_.Exception.Message)"; return $null }
}

# The newest change that is not an undo; returned only if it can be undone.
function Get-UndoTarget {
    $list = @(Get-History)
    for ($i = $list.Count - 1; $i -ge 0; $i--) {
        $e = $list[$i]
        if ($e.kind -eq 'undo' -or $e.undone) { continue }
        if ($null -ne $e.undo -and $e.kind -ne 'recover' -and $e.kind -ne 'graphics') { return $e }
        return $null
    }
    return $null
}

function Clear-History { $script:Store.history = @(); Save-Store; if (Get-Command Update-HistoryUi -ErrorAction SilentlyContinue) { Update-HistoryUi } }

function Format-HistoryTime([string]$T, [datetime]$Now = [datetime]::MinValue) {
    $d = [datetime]::MinValue
    if (-not [datetime]::TryParse($T, [ref]$d)) { return '' }
    if ($Now -eq [datetime]::MinValue) { $Now = Get-Date }
    $inv = [Globalization.CultureInfo]::InvariantCulture
    if ($d.Date -eq $Now.Date) { return $d.ToString('HH:mm', $inv) }
    if ($d.Date -eq $Now.Date.AddDays(-1)) { return (Tx 'Yesterday {0}' ($d.ToString('HH:mm', $inv))) }
    return (Format-UiDate $d 'd MMM HH:mm')   # i18n-ok
}

# Puts the system back the way it was before the target change: screen mode, gamma, Fortnite graphics.
# The working profile and the crosshair are restored by the caller (they belong to the window).
#   $ConfirmRestart: asked only if Fortnite is open AND its graphics really have to change.
function Invoke-HistoryUndo([scriptblock]$ConfirmRestart = $null) {
    $out = [pscustomobject]@{ Ok = $true; Messages = (New-Object Collections.Generic.List[string]); Entry = $null }
    $e = Get-UndoTarget
    if (-not $e) { $out.Ok = $false; $out.Messages.Add((Tx 'nothing to undo')); return $out }
    $b = $e.undo
    $out.Entry = $e
    # screen mode
    try {
        $c = & $script:SysIO.Current; $n = & $script:SysIO.Native
        $curRes = if ($c[0] -ne $n[0] -or $c[1] -ne $n[1]) { "$($c[0])x$($c[1])" } else { '' }
        $want = [string]$b.res
        if ($want -notmatch '^\d{3,5}x\d{3,5}$') { $want = '' }
        if ($want -ne $curRes) {
            if ($want) {
                $r = & $script:SysIO.SetRes $want ([bool]$b.stretch)
                $out.Messages.Add($r.Message); if (-not $r.Ok) { $out.Ok = $false }
            } else { & $script:SysIO.RestoreRes; $out.Messages.Add((Tx 'normal resolution restored')) }
        }
    } catch { $out.Ok = $false; $out.Messages.Add((Tx 'screen not restored: {0}' $_.Exception.Message)) }
    # gamma
    try {
        if ($b.image) {
            $ok = & $script:SysIO.Gamma (Limit-Int $b.image.bri -30 30 0) (Limit-Int $b.image.con 50 200 100) (Limit-Int $b.image.gam 50 200 100)
            $out.Messages.Add((Tx 'image restored')); if ($ok -eq $false) { $out.Ok = $false }
        } else { [void](& $script:SysIO.Gamma 0 100 100); $out.Messages.Add((Tx 'image back to neutral')) }
    } catch { $out.Ok = $false; $out.Messages.Add((Tx 'image not restored: {0}' $_.Exception.Message)) }
    $script:Store.state.active = [bool]$b.active
    $script:Store.state | Add-Member -NotePropertyName pendingRestore -NotePropertyValue ([bool]$b.pending) -Force
    $script:Store.state | Add-Member -NotePropertyName gameKept -NotePropertyValue ([bool]($b.PSObject.Properties['kept'] -and $b.kept)) -Force
    # Fortnite graphics (only values that existed before are written back)
    $gfxOk = $true
    if ($b.gfx -and (Test-Path -LiteralPath $script:App.IniPath)) {
        $ch = @(Get-GfxRestoreChanges $b.gfx -All)
        if ($ch.Count) {
            $g = Invoke-GfxApply $ch $ConfirmRestart
            if ($g.Changed -or -not $g.Ok) { $out.Messages.Add($g.Message) }
            if (-not $g.Ok) { $out.Ok = $false; $gfxOk = $false }
        }
    }
    if ($gfxOk) { $script:Store.snapshot = $(if ($b.snapshot) { @(Copy-GfxValues $b.snapshot) } else { $null }) }
    $e.undone = $true
    Save-Store
    [void](Add-HistoryChange 'undo' (Tx 'Undid: {0}' $e.text))
    Write-Log INFO "Undo '$($e.text)': $($out.Messages -join ' | ')"
    return $out
}
