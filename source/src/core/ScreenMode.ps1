# Screen: stretched resolution, refresh rate, chosen monitor + image settings (brightness / contrast / gamma).
# Tout est temporaire cote Windows : un redemarrage remet l'ecran normal.
# Every display call goes through $script:DisplayIO so the tests can use a fake display.
# Device: Windows name of a monitor ("\\.\DISPLAY2"); '' = the primary monitor.
# Monitors other than the primary one that FastConfig changed are listed in $script:Store.state.screens, so "back to
# normal" (and the emergency reset) put each of them back.

$script:DisplayIO = @{
    Monitors = { foreach ($m in [Display]::Monitors()) { [pscustomobject]@{ Name = [string]$m[0]; Primary = ([string]$m[1] -eq '1'); Label = [string]$m[2] } } }
    Modes    = { param($Dev) foreach ($m in [Display]::Modes([string]$Dev)) { [pscustomobject]@{ W = [int]$m[0]; H = [int]$m[1]; Hz = [int]$m[2] } } }
    Current  = { param($Dev) [Display]::Current([string]$Dev) }
    Native   = { param($Dev) [Display]::Native([string]$Dev) }
    Set      = { param($Dev, $W, $H, $Hz, $Fo) Invoke-FadedModeChange { [Display]::Set([string]$Dev, [int]$W, [int]$H, [int]$Hz, [int]$Fo) } $Dev $W $H $Hz }
    Restore  = { param($Dev) Invoke-FadedModeChange { [Display]::Restore([string]$Dev) } $Dev }
    Gamma    = { param($Dev, $Bri, $Con, $Gam) [Display]::Gamma([string]$Dev, [double]$Bri, [double]$Con, [double]$Gam) }
    GammaDistance = { param($Dev) [Display]::GammaDistance([string]$Dev) }
}
$script:RealGamma = $script:DisplayIO.Gamma

# The black blink of a mode change, hidden behind a soft fade (ScreenFade, src\ui\Intro.cs). Every route (Activate, Back to
# normal, automatic, hotkey, quick menu, preset switch, tests of the transition) ends in DisplayIO.Set / Restore.
# Not covered: a game in exclusive full screen draws over every window and switches the mode itself.
# No -W = back to the mode saved in Windows. Never in the way: any failure just means no fade.
# Reason: 'fade' | 'app' (not the real app, or Windows shutting down) | 'game' (Game safety: no window over that game)
#         | 'off' (Settings > Transition) | 'same' (the mode does not change) | 'error'
function Get-ScreenFadeDecision([string]$Dev, [int]$W = 0, [int]$H = 0, [int]$Hz = 0) {
    $d = [pscustomobject]@{ Reason = 'error'; Speed = 1.0; W = $W; H = $H }
    try {
        if (-not ('ScreenFade' -as [type]) -or -not [ScreenFade]::Enabled) { $d.Reason = 'app'; return $d }
        $st = if ($script:Store) { $script:Store.settings } else { $null }
        $on = -not ($st -and $st.PSObject.Properties['screenFade'] -and -not [bool]$st.screenFade)
        $speed = if ($st -and $st.PSObject.Properties['screenFadeSpeed']) { [string]$st.screenFadeSpeed } else { '' }
        if ($script:FadeTrySpeed) { $on = $true; $speed = $script:FadeTrySpeed }   # "Test it": the speed being tried
        $d.Speed = switch ($speed) { 'fast' { 0.7 } 'slow' { 1.8 } default { 1.0 } }
        $now = & $script:DisplayIO.Current $Dev
        if ($d.W -le 0) { $to = & $script:DisplayIO.Native $Dev; $d.W = [int]$to[0]; $d.H = [int]$to[1]; $Hz = [int]$to[2] }
        if ($now -and [int]$now[0] -eq $d.W -and [int]$now[1] -eq $d.H -and ($Hz -le 0 -or [int]$now[2] -eq $Hz)) { $d.Reason = 'same'; return $d }
        if (-not $on) { $d.Reason = 'off'; return $d }
        if ($script:FadeSuppress) { $d.Reason = 'quiet'; return $d }   # the screen guard's re-apply: never a cover (it would flicker on top of the game's own switch)
        if ((Test-Path Function:\Test-SafetyBlocked) -and (Test-SafetyBlocked 'otherOverlays')) { $d.Reason = 'game'; return $d }   # the fade is a window over the screen
        $d.Reason = 'fade'
    } catch { }
    return $d
}
function Start-ScreenFade([string]$Dev, [int]$W = 0, [int]$H = 0, [int]$Hz = 0) {
    try {
        $d = Get-ScreenFadeDecision $Dev $W $H $Hz
        if ($d.Reason -ne 'fade') {
            if (@('off', 'game') -contains $d.Reason) { Write-Log INFO "Screen fade skipped: $($d.Reason)" }
            return $false
        }
        [ScreenFade]::On = $true
        [ScreenFade]::Speed = $d.Speed
        if ([ScreenFade]::Before($d.W, $d.H, [string]$Dev)) { Write-Log INFO "Screen fade: $($d.W)x$($d.H)" } else { Write-Log WARN 'Screen fade: the cover was not ready, changing without it' }
        return $true
    } catch { Write-Log WARN "Screen fade: $($_.Exception.Message)"; return $false }
}
function Stop-ScreenFade([bool]$Started) { if ($Started) { [ScreenFade]::After() } }
# $Change (the call that switches the mode) runs while the screens are black.
function Invoke-FadedModeChange([scriptblock]$Change, [string]$Dev, [int]$W = 0, [int]$H = 0, [int]$Hz = 0) {
    $fade = Start-ScreenFade $Dev $W $H $Hz
    try { & $Change } finally { Stop-ScreenFade $fade }
}
$script:DisplayIO.GetRamp = { param($Dev) [Display]::GetRamp([string]$Dev) }
$script:DisplayIO.SetRamp = { param($Dev, $Ramp) [Display]::SetRamp([string]$Dev, [uint16[]]$Ramp) }
$script:RealGetRamp = $script:DisplayIO.GetRamp
# Desktop rectangle of one monitor ('' = primary) as @(x, y, w, h), $null when unknown. Tests' fake displays may not have it.
$script:DisplayIO.Bounds = { param($Dev)
    foreach ($s in [Windows.Forms.Screen]::AllScreens) {
        if ((-not $Dev -and $s.Primary) -or ($Dev -and $s.DeviceName -ieq [string]$Dev)) { return @($s.Bounds.X, $s.Bounds.Y, $s.Bounds.Width, $s.Bounds.Height) }
    }
    return $null
}
$script:ImageDevice = $null   # monitor that holds FastConfig's colours ($null = not set yet: the current preset's monitor)

function Get-NativeResolution  { & $script:DisplayIO.Native '' }
function Get-CurrentResolution { & $script:DisplayIO.Current '' }

# Connected monitors, primary first: [ { Device, Primary, Label } ]. Label = "Main screen" / "Screen 2 (DELL...)".
function Get-ScreenList {
    $raw = @(try { & $script:DisplayIO.Monitors } catch { @() })
    $out = New-Object Collections.Generic.List[object]
    $n = 1
    foreach ($m in @($raw | Where-Object { $_ } | Sort-Object @{ e = { -not $_.Primary } })) {
        $dev = [string]$m.Name
        if ($dev -notmatch '^\\\\\.\\DISPLAY\d{1,2}$') { continue }
        $prim = [bool]$m.Primary
        $name = (([string]$m.Label) -replace '[\x00-\x1F]', '').Trim()
        if ($name -match '^(Generic|Default|Generic PnP) ?(Non-PnP )?Monitor$|^$') { $name = '' }
        if ($prim) { $label = Tx 'Main screen' } else { $n++; $label = Tx 'Screen {0}' $n }
        if ($name) { $label += " ($name)" }
        $out.Add([pscustomobject]@{ Device = $dev; Primary = $prim; Label = $label; Name = $name })
    }
    return $out.ToArray()
}

# The monitor a preset uses: its saved monitor when it is still connected and not the primary one, else '' (primary).
# $Name = the model name saved with it: Windows can renumber the screens (\\.\DISPLAY2 becomes \\.\DISPLAY3 after a replug, driver update), so when the saved number
# now belongs to another model, or to nothing, the one connected monitor with that model name is used instead.
function Resolve-ScreenDevice([string]$Mon, [string]$Name = '') {
    return (Find-PresetScreen $Mon $Name).Device
}
# { Device ('' = primary), Missing (a saved monitor that is not connected: the primary is used), Moved (found again under
#   another number), Label (what the player calls it) }
function Find-PresetScreen([string]$Mon, [string]$Name = '') {
    $r = [pscustomobject]@{ Device = ''; Missing = $false; Moved = $false; Label = '' }
    if (-not $Mon) { return $r }
    $list = @(Get-ScreenList)
    $name = ([string]$Name).Trim()
    $pick = $null
    $same = @($list | Where-Object { $_.Device -ieq $Mon })[0]
    if ($same -and (-not $name -or -not $same.Name -or $same.Name -ieq $name)) { $pick = $same }   # same number, same model (or no model known)
    elseif ($name) {
        $byName = @($list | Where-Object { $_.Name -ieq $name })
        if ($byName.Count -eq 1) { $pick = $byName[0]; $r.Moved = ($pick.Device -ine $Mon) }   # renumbered; two identical models stay ambiguous = not found
    }
    if (-not $pick) { $r.Missing = $true; $r.Label = if ($name) { $name } else { Tx 'Screen' } ; return $r }
    $r.Label = $pick.Label
    if (-not $pick.Primary) { $r.Device = $pick.Device }
    return $r
}
# Same, for a preset object (old presets have no mon / monName).
function Get-PresetScreen($Profile) {
    if (-not $Profile -or -not $Profile.PSObject.Properties['mon']) { return (Find-PresetScreen '') }
    return (Find-PresetScreen ([string]$Profile.mon) $(if ($Profile.PSObject.Properties['monName']) { [string]$Profile.monName } else { '' }))
}
# "Main screen (1920x1080)" / "Screen 2 (DELL U2720Q, 2560x1440)" for the screen drop-down.
function Get-ScreenChoiceLabel($Screen) {
    $l = [string]$Screen.Label
    $c = Get-ScreenModeNow ([string]$(if ($Screen.Primary) { '' } else { $Screen.Device }))
    if (-not $c -or $c.w -le 0) { return $l }
    $size = '{0}x{1}' -f $c.w, $c.h
    if ($l -match '\)$') { return ($l.Substring(0, $l.Length - 1) + ', ' + $size + ')') }
    return "$l ($size)"
}
# One short line when the preset's own screen is not connected ('' otherwise): the main screen is used instead.
function Get-ScreenFallbackNote($Profile) {
    $s = Get-PresetScreen $Profile
    if ($s.Missing) { return (Tx '{0} is not connected: using the main screen' $(if ($s.Label) { $s.Label } else { Tx 'Screen' })) }
    return ''
}
# Desktop rectangle of a monitor as a Drawing.Rectangle ('' = primary), $null when unknown.
function Get-ScreenBounds([string]$Dev = '') {
    try {
        if (-not $script:DisplayIO.ContainsKey('Bounds')) { return $null }
        $b = @(& $script:DisplayIO.Bounds $Dev)
        if ($b.Count -ge 4 -and [int]$b[2] -gt 0 -and [int]$b[3] -gt 0) { return (New-Object Drawing.Rectangle ([int]$b[0]), ([int]$b[1]), ([int]$b[2]), ([int]$b[3])) }
    } catch { }
    return $null
}

function Get-TouchedScreens {
    $st = if ($script:Store) { $script:Store.state } else { $null }
    if (-not $st -or -not $st.PSObject.Properties['screens']) { return @() }
    @(@($st.screens) | Where-Object { [string]$_ -match '^\\\\\.\\DISPLAY\d{1,2}$' } | ForEach-Object { [string]$_ })
}
function Set-TouchedScreens($List) {
    if (-not $script:Store -or -not $script:Store.state) { return }
    $l = @(@($List) | Where-Object { $_ } | Select-Object -Unique)
    $script:Store.state | Add-Member -NotePropertyName screens -NotePropertyValue $l -Force
    Save-Store
}
function Add-TouchedScreen([string]$Dev) {
    if (-not $Dev) { return }
    $l = @(Get-TouchedScreens)
    if ($l -notcontains $Dev) { Set-TouchedScreens (@($l) + $Dev) }
}

function Test-ScreenModified {
    foreach ($d in @('') + @(Get-TouchedScreens)) {
        try {
            $c = & $script:DisplayIO.Current $d; $n = & $script:DisplayIO.Native $d
            if (($c[0] -ne $n[0]) -or ($c[1] -ne $n[1]) -or ($d -and $c[2] -ne $n[2])) { return $true }
        } catch { }
    }
    return $false
}

function ConvertTo-Resolution([string]$Text) {
    if ($Text -match '^\s*(\d{3,5})\s*[xX]\s*(\d{3,5})\s*$') { return [pscustomobject]@{ W = [int]$Matches[1]; H = [int]$Matches[2] } }
    return $null
}

# Display modes of a monitor, read from the driver at most once per 15 s (a page build asked 4-5 times, ~400 modes each,
# 150-500 ms on the window thread). Derived lists (formats, rates, listed) are kept with the entry ($e.Memo). A new
# $script:DisplayIO.Modes (tests' fake displays) starts a new entry. Clear-DisplayModeCache forgets everything.
$script:ModeCache = @{}
function Clear-DisplayModeCache { $script:ModeCache = @{} }
function Get-DisplayModeEntry([string]$Device = '') {
    $src = $script:DisplayIO.Modes; $now = [Environment]::TickCount
    $e = $script:ModeCache[$Device]
    if ($e -and [object]::ReferenceEquals($e.Src, $src) -and ($now - $e.At) -ge 0 -and ($now - $e.At) -lt 15000) { return $e }
    $m = @(try { & $src $Device } catch { @() })
    $e = @{ Src = $src; At = $now; Modes = $m; Memo = @{} }
    $script:ModeCache[$Device] = $e
    return $e
}

# Resolutions "etirees" (4:3, 5:4...) que le pilote propose reellement, de la plus grande a la plus petite.
function Get-StretchCandidates([string]$Device = '') {
    $e = Get-DisplayModeEntry $Device
    if (-not $e.Memo.ContainsKey('stretch')) {
        $e.Memo['stretch'] = @(@($e.Modes) |
            Where-Object { $_.W -ge 800 -and $_.H -gt 0 -and ($_.W / [double]$_.H) -le 1.4 } |
            Sort-Object @{ e = { $_.W }; Descending = $true }, @{ e = { $_.H }; Descending = $true } |
            ForEach-Object { '{0}x{1}' -f $_.W, $_.H } | Select-Object -Unique)
    }
    @($e.Memo['stretch'])
}

# Refresh rates the monitor offers for one resolution, highest first (empty for an unknown resolution).
function Get-RefreshRates([string]$Res, [string]$Device = '') {
    $r = ConvertTo-Resolution $Res
    if (-not $r) { return @() }
    $e = Get-DisplayModeEntry $Device; $k = "hz|$($r.W)x$($r.H)"
    if (-not $e.Memo.ContainsKey($k)) {
        $e.Memo[$k] = @(@($e.Modes) | Where-Object { $_.W -eq $r.W -and $_.H -eq $r.H -and $_.Hz -gt 1 } |
            ForEach-Object { [int]$_.Hz } | Sort-Object -Descending -Unique)
    }
    @($e.Memo[$k])
}

# ---------- Formats (Presets > Screen, WP3) ----------
# Aspect ratio name of a resolution: 4:3, 5:4, 16:10, 16:9, 3:2, 21:9, else the reduced W:H ('' for nonsense).
$script:ScreenFormats = @('4:3', '5:4', '16:10', '16:9')
function Get-ResolutionFormat([int]$W, [int]$H) {
    if ($W -le 0 -or $H -le 0) { return '' }
    $r = $W / [double]$H
    foreach ($f in @(@('4:3', (4 / 3.0), 0.012), @('5:4', 1.25, 0.012), @('16:10', 1.6, 0.012), @('16:9', (16 / 9.0), 0.02), @('3:2', 1.5, 0.012), @('21:9', 2.37, 0.07))) {
        if ([Math]::Abs($r - [double]$f[1]) -le [double]$f[2]) { return [string]$f[0] }
    }
    $a = $W; $b = $H
    while ($b -ne 0) { $t = $a % $b; $a = $b; $b = $t }
    return ('{0}:{1}' -f ($W / $a), ($H / $a))
}
function Get-ResFormat([string]$Res) { $r = ConvertTo-Resolution $Res; if (-not $r) { return '' }; return (Get-ResolutionFormat $r.W $r.H) }
# Resolutions of one format the monitor offers, biggest first ('All' or '' = every mode from 640 px wide).
function Get-FormatResolutions([string]$Format, [string]$Device = '') {
    $e = Get-DisplayModeEntry $Device; $k = "fmt|$Format"
    if (-not $e.Memo.ContainsKey($k)) {
        $e.Memo[$k] = @(@($e.Modes) |
            Where-Object { $_ -and $_.W -ge 640 -and $_.H -gt 0 -and (-not $Format -or $Format -eq 'All' -or (Get-ResolutionFormat $_.W $_.H) -eq $Format) } |
            Sort-Object @{ e = { $_.W }; Descending = $true }, @{ e = { $_.H }; Descending = $true } |
            ForEach-Object { '{0}x{1}' -f $_.W, $_.H } | Select-Object -Unique)
    }
    @($e.Memo[$k])
}
# $true when the driver lists this resolution for the monitor (a custom resolution made in the NVIDIA / AMD panel is listed too).
function Test-ResolutionListed([string]$Res, [string]$Device = '') {
    $r = ConvertTo-Resolution $Res
    if (-not $r) { return $false }
    $e = Get-DisplayModeEntry $Device; $m = @($e.Modes)
    if ($m.Count -eq 0) { return $true }   # unknown: do not warn
    $k = "ls|$($r.W)x$($r.H)"
    if (-not $e.Memo.ContainsKey($k)) { $e.Memo[$k] = (@($m | Where-Object { $_ -and $_.W -eq $r.W -and $_.H -eq $r.H }).Count -gt 0) }
    return [bool]$e.Memo[$k]
}

# The three graphics panels, named the same everywhere a hint sends the player to one (Intel laptops included).
# Once the first run knows the graphics card (settings.gpuVendor), only its own panel is named.
$script:GpuPanels = @{ nvidia = 'NVIDIA Control Panel'; amd = 'AMD Software'; intel = 'Intel Graphics Command Center' }   # i18n-ok (product names)
function Get-GpuPanelName([string]$Vendor = '') {
    if (-not $Vendor -and $script:Store) { $Vendor = [string]$script:Store.settings.gpuVendor }
    return [string]$script:GpuPanels[$Vendor]
}
function Get-ScalingPanelNames { $p = Get-GpuPanelName; if ($p) { return $p }; Tx 'your graphics settings (NVIDIA Control Panel, AMD Software, Intel Graphics Command Center)' }
# Name of the graphics card (the NVIDIA / AMD one first on a laptop with two). $env:TRYHARD_GPU: tests. '' = unknown.
function Get-GpuName {
    if ($env:TRYHARD_GPU) { return [string]$env:TRYHARD_GPU }
    $names = @()
    try { $names = @([GpuInfo]::Names()) } catch { }
    foreach ($rx in 'NVIDIA|GeForce|Quadro', 'AMD|Radeon', 'Intel') { $n = @($names | Where-Object { $_ -match $rx })[0]; if ($n) { return ([string]$n).Trim() } }   # i18n-ok
    if ($names.Count) { return ([string]$names[0]).Trim() }
    return ''
}
function Get-GpuVendorOf([string]$Name) {
    if ($Name -match 'NVIDIA|GeForce|Quadro') { return 'nvidia' }
    if ($Name -match 'AMD|Radeon') { return 'amd' }
    if ($Name -match 'Intel') { return 'intel' }
    return ''
}

function Get-BestStretchResolution($Candidates) {
    foreach ($pref in '1440x1080', '1280x960', '1280x1024', '1600x1200') { if ($Candidates -contains $pref) { return $pref } }
    if (@($Candidates).Count -gt 0) { return @($Candidates)[0] }
    return ''
}

# Applique une resolution. $Stretch = demande l'etirement plein ecran au pilote (pas de bandes noires).
# $Hz = refresh rate wanted (0 = the monitor's normal rate); $Device = monitor ('' = primary).
# Tries: wanted rate, then the normal rate, then whatever the driver picks. Every "OK" from Windows is checked against
# the mode the screen really has now (a driver can say OK and keep the old mode), and a failure says WHY in plain words:
#   Listed = the driver offers this mode (a custom resolution made in the NVIDIA / AMD panel shows up in the list)
#   Verified = the screen really is at the asked resolution afterwards
function Set-ScreenResolution([string]$Res, [bool]$Stretch = $true, [int]$Hz = 0, [string]$Device = '') {
    $out = [pscustomobject]@{ Ok = $false; Stretched = $false; StretchRefused = $false; Hz = 0; Message = ''; Listed = $true; Verified = $false; Code = -1 }
    $r = ConvertTo-Resolution $Res
    if (-not $r) { $out.Message = Tx 'invalid resolution (example: 1440x1080)'; return $out }
    $native = [int](& $script:DisplayIO.Native $Device)[2]
    $modes = @(try { & $script:DisplayIO.Modes $Device } catch { @() })
    if ($modes.Count -gt 0) { $out.Listed = (@($modes | Where-Object { $_.W -eq $r.W -and $_.H -eq $r.H }).Count -gt 0) }
    $rates = New-Object Collections.Generic.List[int]
    foreach ($x in @($Hz, $native)) { if ($x -gt 0 -and -not $rates.Contains([int]$x)) { $rates.Add([int]$x) } }
    $rates.Add(0)
    $try = {
        param([int]$Fo, $RateList)
        $c = -1; $u = 0
        foreach ($x in $RateList) {
            $c = [int](& $script:DisplayIO.Set $Device $r.W $r.H $x $Fo)
            if ($c -eq 0) {
                $now = $null; try { $now = & $script:DisplayIO.Current $Device } catch { }
                if ($now -and ([int]$now[0] -ne $r.W -or [int]$now[1] -ne $r.H)) { $c = -99; continue }   # said OK, screen unchanged
                $u = $x; break
            }
        }
        [pscustomobject]@{ Code = $c; Used = $u }
    }
    $fo = if ($Stretch) { 1 } else { 0 }
    $a = & $try $fo $rates
    $code = $a.Code; $used = $a.Used
    if ($code -eq 0) {
        $size = "$($r.W)x$($r.H)"
        $out.Ok = $true; $out.Verified = $true; $out.Stretched = $Stretch; $out.Hz = $used; $out.Code = 0
        $out.Message = if ($Hz -gt 0 -and $used -eq $Hz) { if ($Stretch) { Tx 'screen at {0} at {1} Hz, stretched to full screen' $size $Hz } else { Tx 'screen at {0} at {1} Hz' $size $Hz } }
                       elseif ($Hz -gt 0) { if ($Stretch) { Tx 'screen at {0} ({1} Hz refused, normal rate kept), stretched to full screen' $size $Hz } else { Tx 'screen at {0} ({1} Hz refused, normal rate kept)' $size $Hz } }
                       elseif ($Stretch) { Tx 'screen at {0}, stretched to full screen' $size } else { Tx 'screen at {0}' $size }
        return $out
    }
    if ($Stretch) {
        $a = & $try 0 @(0)
        if ($a.Code -eq 0) {
            # the resolution is on but with black bars: Stretched stays $false and StretchRefused tells the toast to say so
            $out.Ok = $true; $out.Verified = $true; $out.Code = 0; $out.StretchRefused = $true
            $out.Message = Tx 'screen at {0} with black bars (the driver refuses stretching: turn on full-screen scaling in {1})' "$($r.W)x$($r.H)" (Get-ScalingPanelNames)
            Write-Log WARN "Stretch: $($out.Message)"
            return $out
        }
        $code = $a.Code
    }
    $out.Code = $code
    $why = if (-not $out.Listed) { Tx 'your graphics driver does not offer {0}: add it as a custom resolution in {1}, or pick a listed one' "$($r.W)x$($r.H)" (Get-ScalingPanelNames) }
           elseif ($code -eq -99) { Tx 'Windows accepted it but the screen did not change' }
           else { Tx 'Windows refused it (code {0})' $code }
    $out.Message = Tx 'screen NOT changed to {0}: {1}' "$($r.W)x$($r.H)" $why
    Write-Log WARN $out.Message
    return $out
}

# ---------- The colours the screen had BEFORE FastConfig (<data>\gamma-original.json) ----------
# Saved before the first write while Normal, never overwritten (a second Activate keeps the first original), written back
# and forgotten by Back to normal. A test that fakes only Gamma never reaches the real ramp.
function Test-RampIO {
    if (-not $script:DisplayIO.GetRamp) { return $false }
    if (-not [object]::ReferenceEquals($script:DisplayIO.GetRamp, $script:RealGetRamp)) { return $true }
    return ([object]::ReferenceEquals($script:DisplayIO.Gamma, $script:RealGamma) -and [bool]('Display' -as [type]))
}
function Read-OriginalRamps {
    $map = @{}
    if (-not $script:App -or -not $script:App.DataDir) { return $map }
    $p = Join-Path $script:App.DataDir 'gamma-original.json'
    if (-not (Test-Path -LiteralPath $p)) { return $map }
    try {
        $o = Get-Content -Raw -LiteralPath $p | ConvertFrom-Json
        foreach ($x in @($o.ramps)) { $v = [uint16[]]@($x.ramp); if ($v.Length -eq 768) { $map[[string]$x.device] = $v } }
    } catch { Write-Log WARN "Saved colours unreadable: $($_.Exception.Message)" }
    return $map
}
function Write-OriginalRamps($Map) {
    if (-not $script:App -or -not $script:App.DataDir) { return }
    $p = Join-Path $script:App.DataDir 'gamma-original.json'
    try {
        if ($Map.Count -eq 0) { if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force }; return }
        $l = @($Map.Keys | ForEach-Object { [pscustomobject]@{ device = [string]$_; ramp = $Map[$_] } })
        [IO.File]::WriteAllText($p, (ConvertTo-Json -InputObject ([pscustomobject]@{ ramps = $l }) -Depth 4 -Compress))
    } catch { Write-Log WARN "Saved colours: $($_.Exception.Message)" }
}
function Clear-OriginalRamps { Write-OriginalRamps @{} }
function Save-OriginalRamp([string]$Dev) {
    if (-not (Test-RampIO) -or ($script:Store -and $script:Store.state.active)) { return }
    try {
        $map = Read-OriginalRamps
        if ($map.ContainsKey($Dev)) { return }
        $r = & $script:DisplayIO.GetRamp $Dev
        if ($r) { $map[$Dev] = [uint16[]]$r; Write-OriginalRamps $map }
    } catch { Write-Log WARN "Reading the screen colours: $($_.Exception.Message)" }
}
function Test-RealGamma { return ([object]::ReferenceEquals($script:DisplayIO.Gamma, $script:RealGamma) -and [bool]('Display' -as [type])) }
function Start-ImageSettle([int]$Bri, [int]$Con, [int]$Gam) {
    if (-not (Test-RealGamma) -or -not ('GammaWorker' -as [type])) { return }
    $ramps = New-Object 'uint16[][]' 1
    $ramps[0] = [Display]::Ramp($Bri / 100.0, $Con / 100.0, $Gam / 100.0)
    [GammaWorker]::Settle([string[]]@(Get-ImageDevice), $ramps)
}
# Original colours of one monitor back (neutral when none was saved). Returns the ramp written, $null for neutral.
function Restore-OriginalRamp([string]$Dev, [switch]$Keep) {
    $ramp = $null
    if (Test-RampIO) {
        $map = Read-OriginalRamps
        if ($map.ContainsKey($Dev)) {
            $ramp = $map[$Dev]
            if (& $script:DisplayIO.SetRamp $Dev $ramp) { if (-not $Keep) { $map.Remove($Dev); Write-OriginalRamps $map } } else { $ramp = $null }
        }
    }
    if ($null -eq $ramp) { [void](& $script:DisplayIO.Gamma $Dev 0 1 1) }
    return , $ramp
}

# ---------- NVIDIA Digital Vibrance (src\native\Vibrance.cs) ----------
# Preset value `vib`: 0 = leave it as it is, 50..100 = as shown in the NVIDIA Control Panel. Same safety net as the colours:
# the level found before the first change goes into <data>\vibrance-original.json, is never overwritten while it is there,
# and is written back (then forgotten) by Back to normal. No NVIDIA card / monitor = nothing happens.
$script:VibranceIO = @{
    Info       = { param($Dev) if ('Vibrance' -as [type]) { [Vibrance]::Info([string]$Dev) } }   # level, min, max
    Set        = { param($Dev, $Level) [Vibrance]::Set([string]$Dev, [int]$Level) }
    Percent    = { param($Dev) [Vibrance]::Percent([string]$Dev) }
    SetPercent = { param($Dev, $Pct) [Vibrance]::SetPercent([string]$Dev, [int]$Pct) }
}
function Get-VibranceInfo([string]$Dev = '') {
    try { $i = @(& $script:VibranceIO.Info $Dev); if ($i.Count -ge 3 -and [int]$i[2] -gt [int]$i[1]) { return [pscustomobject]@{ Level = [int]$i[0]; Min = [int]$i[1]; Max = [int]$i[2] } } } catch { }
    return $null
}
function Test-VibranceSupported([string]$Dev = '') { return ($null -ne (Get-VibranceInfo $Dev)) }
function ConvertTo-VibranceLevel([int]$Pct, [int]$Min, [int]$Max) { return [int][Math]::Round($Min + ([Math]::Max(50, [Math]::Min(100, $Pct)) - 50) * ($Max - $Min) / 50.0) }
# device -> { level, percent, set }. $null = the file is there but unreadable: nothing may be changed or overwritten then.
function Read-OriginalVibrance {
    if (-not $script:App -or -not $script:App.DataDir) { return $null }
    $map = @{}
    $p = Join-Path $script:App.DataDir 'vibrance-original.json'
    if (-not (Test-Path -LiteralPath $p)) { return $map }
    try {
        $o = Get-Content -Raw -LiteralPath $p | ConvertFrom-Json
        foreach ($x in @($o.screens)) { if ($null -ne $x -and $null -ne $x.level) { $map[[string]$x.device] = [pscustomobject]@{ device = [string]$x.device; level = [int]$x.level; percent = [int]$x.percent; set = [int]$x.set } } }
    } catch { Write-Log WARN "Saved vibrance unreadable: $($_.Exception.Message)"; return $null }
    return $map
}
function Write-OriginalVibrance($Map) {
    if (-not $script:App -or -not $script:App.DataDir) { return $false }
    $p = Join-Path $script:App.DataDir 'vibrance-original.json'
    try {
        if ($Map.Count -eq 0) { if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force }; return $true }
        [IO.File]::WriteAllText("$p.tmp", (ConvertTo-Json -InputObject ([pscustomobject]@{ screens = @($Map.Values) }) -Depth 4 -Compress))
        Move-Item -LiteralPath "$p.tmp" -Destination $p -Force
        return $true
    } catch { Write-Log WARN "Saved vibrance: $($_.Exception.Message)"; return $false }
}
# The preset's vibrance on its monitor (0 = the preset leaves it alone: what an earlier preset changed goes back).
# $false only when it should have changed and could not.
function Set-Vibrance([int]$Pct, $Device = $null) {
    if ($null -eq $Device) { $Device = Get-ImageDevice }
    $dev = [string]$Device
    if ($Pct -lt 50) { return ((Restore-Vibrance $dev) -or $null -eq (Read-OriginalVibrance)) }
    $i = Get-VibranceInfo $dev
    if (-not $i) { return $true }   # not available here (preset made on another PC)
    $map = Read-OriginalVibrance
    if ($null -eq $map) { return $false }
    $level = ConvertTo-VibranceLevel $Pct $i.Min $i.Max
    if (-not $map.ContainsKey($dev)) {
        $was = -1; try { $was = [int](& $script:VibranceIO.Percent $dev) } catch { }
        $map[$dev] = [pscustomobject]@{ device = $dev; level = $i.Level; percent = $was; set = $level }
    } else { $map[$dev].set = $level }
    if (-not (Write-OriginalVibrance $map)) { return $false }   # never change what could not be put back
    try { return [bool](& $script:VibranceIO.Set $dev $level) } catch { Write-Log WARN "Vibrance: $($_.Exception.Message)"; return $false }
}
# One monitor back to the level saved before FastConfig. $true = nothing left to put back.
function Restore-Vibrance([string]$Dev) {
    $map = Read-OriginalVibrance
    if ($null -eq $map) { return $false }
    if (-not $map.ContainsKey($Dev)) { return $true }
    $e = $map[$Dev]
    $ok = $false
    try {
        # under 50 % in the NVIDIA panel: the plain level cannot say it, the percentage can
        if ($e.percent -ge 0 -and $e.percent -lt 50) { $ok = [bool](& $script:VibranceIO.SetPercent $Dev $e.percent) } else { $ok = [bool](& $script:VibranceIO.Set $Dev $e.level) }
    } catch { Write-Log WARN "Vibrance restore: $($_.Exception.Message)" }
    if ($ok) { $map.Remove($Dev); [void](Write-OriginalVibrance $map) } else { Write-Log WARN "Vibrance not put back on '$Dev' (kept for the next time)" }
    return $ok
}
function Restore-AllVibrance { $map = Read-OriginalVibrance; if ($map) { foreach ($d in @($map.Keys)) { [void](Restore-Vibrance $d) } } }
# Vibrance FastConfig set that something put back (driver, wake, game): set again. Returns how many screens were fixed.
function Repair-Vibrance {
    $n = 0
    $map = Read-OriginalVibrance
    if (-not $map) { return $n }
    foreach ($e in @($map.Values)) {
        $i = Get-VibranceInfo $e.device
        if (-not $i -or $i.Level -eq $e.set -or $e.set -lt $i.Min -or $e.set -gt $i.Max) { continue }
        try { if (& $script:VibranceIO.Set $e.device $e.set) { $n++; Write-Log INFO "Vibrance set again on '$($e.device)'" } } catch { Write-Log WARN "Vibrance: $($_.Exception.Message)" }
    }
    return $n
}
# $true while a monitor still shows the vibrance FastConfig set.
function Test-VibranceApplied {
    $map = Read-OriginalVibrance
    if (-not $map) { return $false }
    foreach ($e in @($map.Values)) { $i = Get-VibranceInfo $e.device; if ($i -and $i.Level -eq $e.set -and $e.set -ne $e.level) { return $true } }
    return $false
}

# Colours on the monitor of the preset ($Device omitted = the monitor FastConfig applied the preset to).
function Set-ImageAdjust([int]$Bri, [int]$Con, [int]$Gam, $Device = $null) {
    if ($null -eq $Device) { $Device = Get-ImageDevice }
    Save-OriginalRamp ([string]$Device)
    if ((Test-RealGamma) -and ('GammaWorker' -as [type])) { [GammaWorker]::Cancel() }   # an older queued / settling ramp never wins over this one
    # neutral asked and the original is known: the original is the neutral of this screen
    if ($Bri -eq 0 -and $Con -eq 100 -and $Gam -eq 100 -and (Test-RampIO)) {
        $map = Read-OriginalRamps
        if ($map.ContainsKey([string]$Device)) { return [bool](& $script:DisplayIO.SetRamp ([string]$Device) $map[[string]$Device]) }
    }
    [bool](& $script:DisplayIO.Gamma ([string]$Device) ($Bri / 100.0) ($Con / 100.0) ($Gam / 100.0))
}
function Get-ImageDevice {
    if ($null -ne $script:ImageDevice) { return [string]$script:ImageDevice }
    if ($script:Cur) { return (Get-PresetScreen $script:Cur).Device }
    return ''
}

function Restore-ScreenResolution { [void](& $script:DisplayIO.Restore '') }

# One monitor back to its Windows setting with neutral colours (preset moved to another monitor).
function Reset-ScreenDevice([string]$Dev) {
    if (-not $Dev) { return }
    if ($script:StretchGuard.Expect -and [string]$script:StretchGuard.Expect.Dev -ieq $Dev) { Clear-StretchGuard }
    try { [void](& $script:DisplayIO.Restore $Dev) } catch { Write-Log WARN "Restore $Dev : $($_.Exception.Message)" }
    try { [void](Restore-OriginalRamp $Dev) } catch { }
    try { [void](Restore-Vibrance $Dev) } catch { }
    Set-TouchedScreens @(@(Get-TouchedScreens) | Where-Object { $_ -ine $Dev })
}

# Back to normal: every monitor FastConfig changed goes back to the setting saved in Windows (stretch undone) with a
# neutral gamma ramp, even if the mode never changed.
function Reset-Screen {
    Clear-StretchGuard   # Back to normal is the player's own change: the guard never stretches again behind it
    if ('GammaWorker' -as [type]) { [GammaWorker]::Cancel() }   # a queued colour ramp must not land after the reset
    try { Restore-AllVibrance } catch { Write-Log WARN "Vibrance restore: $($_.Exception.Message)" }
    $done = [ordered]@{}
    foreach ($d in @(Get-TouchedScreens)) {
        try { [void](& $script:DisplayIO.Restore $d) } catch { Write-Log WARN "Restore $d : $($_.Exception.Message)" }
        try { $done[[string]$d] = Restore-OriginalRamp $d } catch { }
    }
    if (@(Get-TouchedScreens).Count) { Set-TouchedScreens @() }
    $script:ImageDevice = $null
    [void](& $script:DisplayIO.Restore '')
    $done[''] = Restore-OriginalRamp ''
    Complete-ScreenRecovery   # screen at its saved mode again: the recovery file is no longer needed
    # a driver can put the old ramp back a moment after a mode change: the same colours are written again shortly after
    if ((Test-RampIO) -and [object]::ReferenceEquals($script:DisplayIO.Gamma, $script:RealGamma) -and ('GammaWorker' -as [type])) {
        $devs = [string[]]@($done.Keys)
        $ramps = New-Object 'uint16[][]' $devs.Length
        for ($i = 0; $i -lt $devs.Length; $i++) { $ramps[$i] = [uint16[]]$done[$devs[$i]] }
        [GammaWorker]::Settle($devs, $ramps)
    }
}

# ---------- Safety net: the display mode BEFORE Activate ----------
# Before the first stretched mode is applied, the mode of every monitor involved goes into <data>\screen-recovery.json
# ({ at, modes: [ { device, w, h, hz } ] }, device '' = primary). It stays until the screen is back at those modes (Reset-Screen),
# so after a crash, a kill or a power cut the next start can offer 'Restore my screen' (Test-RecoveryNeeded in
# src\core\Recovery.ps1, Invoke-StartupRecovery; the exe host keeps its own copy in host-recovery.txt, src\host\Host.cs).
function Get-ScreenRecoveryPath {
    if (-not $script:App -or -not $script:App.DataDir) { return '' }
    return (Join-Path $script:App.DataDir 'screen-recovery.json')
}

# { device, w, h, hz } of a monitor right now, or $null.
function Get-ScreenModeNow([string]$Dev = '') {
    try {
        $c = @(& $script:DisplayIO.Current $Dev)
        if ($c.Count -ge 2) { return [pscustomobject]@{ device = [string]$Dev; w = [int]$c[0]; h = [int]$c[1]; hz = $(if ($c.Count -ge 3) { [int]$c[2] } else { 0 }) } }
    } catch { }
    return $null
}

# The saved modes, validated (a hand-edited or damaged file gives fewer entries, never an exception).
function Read-ScreenRecovery {
    $p = Get-ScreenRecoveryPath
    if (-not $p -or -not (Test-Path -LiteralPath $p)) { return @() }
    try {
        $o = Get-Content -Raw -Encoding UTF8 -LiteralPath $p | ConvertFrom-Json
        $out = New-Object Collections.Generic.List[object]
        foreach ($m in @($o.modes)) {
            if ($null -eq $m) { continue }
            $dev = [string]$m.device
            if ($dev -and $dev -notmatch '^\\\\\.\\DISPLAY\d{1,2}$') { continue }
            $w = Limit-Int $m.w 0 99999 0; $h = Limit-Int $m.h 0 99999 0   # one bad number drops its entry, not the file
            if ($w -lt 200 -or $w -gt 20000 -or $h -lt 200 -or $h -gt 20000) { continue }
            $e = [pscustomobject]@{ device = $dev; w = $w; h = $h; hz = (Limit-Int $m.hz 0 1000 0) }
            if ($m.PSObject.Properties['setW']) { $e | Add-Member -NotePropertyName setW -NotePropertyValue (Limit-Int $m.setW 0 20000 0); $e | Add-Member -NotePropertyName setH -NotePropertyValue (Limit-Int $m.setH 0 20000 0) }
            $out.Add($e)
        }
        return $out.ToArray()
    } catch { return @() }
}

# An empty list removes the file.
function Write-ScreenRecovery($Modes) {
    $p = Get-ScreenRecoveryPath
    if (-not $p) { return }
    $l = @(@($Modes) | Where-Object { $_ })
    try {
        if ($l.Count -eq 0) { if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue }; return }
        $json = ConvertTo-Json -InputObject ([pscustomobject]@{ at = (Get-Date).ToString('o'); modes = $l }) -Depth 4 -Compress
        $tmp = "$p.tmp"
        [IO.File]::WriteAllText($tmp, $json, (New-Object Text.UTF8Encoding $false))
        Move-Item -LiteralPath $tmp -Destination $p -Force
    } catch { Write-Log WARN "Screen recovery file: $($_.Exception.Message)" }
}

# Called BEFORE a mode is changed. A monitor whose saved entry still describes a changed screen keeps that entry (it holds the
# real original); every other monitor is saved as it is now.
function Save-ScreenRecovery([string[]]$Devices = @('')) {
    try {
        $keep = New-Object Collections.Generic.List[object]
        foreach ($m in @(Read-ScreenRecovery)) {
            $now = Get-ScreenModeNow $m.device
            if ($now -and ($now.w -ne $m.w -or $now.h -ne $m.h)) { $keep.Add($m) }
        }
        $have = @{}
        foreach ($m in $keep) { $have[[string]$m.device] = $true }
        foreach ($d in @($Devices | ForEach-Object { [string]$_ } | Select-Object -Unique)) {
            if ($have.ContainsKey($d)) { continue }
            $now = Get-ScreenModeNow $d
            if ($now) { $keep.Add($now) }
        }
        Write-ScreenRecovery $keep.ToArray()
    } catch { Write-Log WARN "Screen recovery save: $($_.Exception.Message)" }
}

# After FastConfig changed a monitor: the mode it set is noted, so a later start can tell a left-over from a user's own change.
function Set-ScreenRecoveryApplied([string]$Dev = '') {
    try {
        $now = Get-ScreenModeNow $Dev
        if (-not $now) { return }
        $l = @(Read-ScreenRecovery)
        foreach ($m in $l) { if ([string]$m.device -eq $Dev) { $m | Add-Member -NotePropertyName setW -NotePropertyValue $now.w -Force; $m | Add-Member -NotePropertyName setH -NotePropertyValue $now.h -Force } }
        if ($l.Count) { Write-ScreenRecovery $l }
    } catch { Write-Log WARN "Screen recovery note: $($_.Exception.Message)" }
}
# Startup only (after a crash): a monitor that is neither at its saved mode nor at the one FastConfig set was changed by the
# user in Windows since. Its entry is dropped: that choice is never overridden.
function Remove-UserChangedScreenRecovery {
    try {
        $l = @(Read-ScreenRecovery)
        if (-not $l.Count) { return }
        $keep = @($l | Where-Object {
            if (-not $_.PSObject.Properties['setW'] -or $_.setW -le 0) { return $true }
            $now = Get-ScreenModeNow $_.device
            (-not $now) -or ($now.w -eq $_.w -and $now.h -eq $_.h) -or ($now.w -eq $_.setW -and $now.h -eq $_.setH)
        })
        if ($keep.Count -ne $l.Count) { Write-ScreenRecovery $keep; Write-Log INFO 'Screen recovery: resolution changed in Windows since, left as it is' }
    } catch { }
}

# Saved monitors whose screen is NOT at the saved mode now: [ { device, w, h, hz, nowW, nowH } ].
function Get-ScreenRecoveryDiff {
    $out = New-Object Collections.Generic.List[object]
    foreach ($m in @(Read-ScreenRecovery)) {
        $now = Get-ScreenModeNow $m.device
        if (-not $now) { continue }
        if ($now.w -ne $m.w -or $now.h -ne $m.h) { $out.Add([pscustomobject]@{ device = $m.device; w = $m.w; h = $m.h; hz = $m.hz; nowW = $now.w; nowH = $now.h }) }
    }
    return $out.ToArray()
}
function Test-ScreenRecoveryNeeded { return (@(Get-ScreenRecoveryDiff).Count -gt 0) }
# 'screen 1920x1080' style text of the first monitor to put back ('' = nothing).
function Get-ScreenRecoveryText {
    $d = @(Get-ScreenRecoveryDiff)
    if ($d.Count -eq 0) { return '' }
    return ('{0}x{1}' -f $d[0].w, $d[0].h)
}

# 'Restore my screen': each saved monitor goes back to its saved mode (Windows' own setting first, then the exact mode if it
# still differs), colours neutral. The file is removed once everything is back. { Ok, Restored, Message }
function Restore-ScreenFromRecovery {
    $r = [pscustomobject]@{ Ok = $true; Restored = 0; Message = '' }
    try {
        foreach ($m in @(Read-ScreenRecovery)) {
            $now = Get-ScreenModeNow $m.device
            if ($now -and $now.w -eq $m.w -and $now.h -eq $m.h) { continue }
            try { [void](& $script:DisplayIO.Restore $m.device) } catch { }
            $now = Get-ScreenModeNow $m.device
            if ($now -and ($now.w -ne $m.w -or $now.h -ne $m.h)) {
                $code = -1
                try { $code = [int](& $script:DisplayIO.Set $m.device $m.w $m.h $m.hz 0) } catch { }
                $now = Get-ScreenModeNow $m.device
                if (-not $now -or $now.w -ne $m.w -or $now.h -ne $m.h) { $r.Ok = $false; $r.Message = Tx 'screen not put back to {0} (Windows code {1})' "$($m.w)x$($m.h)" $code; continue }
            }
            try { [void](Restore-OriginalRamp ([string]$m.device) -Keep) } catch { }
            $r.Restored++
        }
        if ($r.Ok) { Write-ScreenRecovery @(); if ($r.Restored) { $r.Message = Tx 'screen put back as it was' } }
    } catch { $r.Ok = $false; $r.Message = Tx 'screen restore failed: {0}' $_.Exception.Message; Write-Log WARN $r.Message }
    if ($r.Message) { Write-Log INFO "Restore my screen: $($r.Message)" }
    return $r
}

# After Reset-Screen: at the saved modes = file gone; still different (the Windows setting differs from the mode before) = try the saved mode.
function Complete-ScreenRecovery {
    try {
        if (-not (Test-Path -LiteralPath (Get-ScreenRecoveryPath))) { return }
        if (Test-ScreenRecoveryNeeded) { [void](Restore-ScreenFromRecovery) } else { Write-ScreenRecovery @() }
    } catch { }
}

# $true = a gamma ramp is not neutral (FastConfig colours still applied), $false = neutral, $null = unknown.
function Test-ImageModified {
    $known = $false
    foreach ($d in @('') + @(Get-TouchedScreens)) {
        try {
            $x = [int](& $script:DisplayIO.GammaDistance $d)
            if ($x -lt 0) { continue }
            $known = $true
            if ($x -gt 1500) { return $true }   # tolerance: drivers / night light round the ramp a little
        } catch { }
    }
    if ($known) { return $false }
    return $null
}

# ---------- Stretch guard: the screen goes back by itself while Active ----------
# A mode set with ChangeDisplaySettings flags 0 (src\native\Display.cs) is temporary: a game in exclusive full screen that was
# already open when Activate ran puts the Windows mode back when it regains or loses focus (Alt+Tab, a notification, EAC), and no
# FastConfig code path is involved (nothing in the tick, the restore watcher or the fade restores a mode while Active).
# The guard sees it: while Active, a game is running, and the screen is back at the Windows mode (the signature of that revert),
# the stretched mode is set again. It never fights anyone:
#   - Back to normal / Reset-Screen clear it first; a preset without a stretched size clears it; Busy (an Activate / Back to normal
#     in progress) or a click just done pauses it;
#   - a change made in Windows (the saved mode itself differs), or a screen at some third size, is left alone;
#   - a mismatch must be seen twice in a row (about 4 s) before anything happens;
#   - silent re-applies (no fade cover), spaced out more each time (0, 5, 15, then every 60 s): never a flicker loop, and it never
#     gives up for the session; only with the game in front (never on a focus change). A re-apply that fails three times pauses it
#     for 5 minutes (one calm line on Home), then it tries again;
#   - no game running (display change, wake, the game closed after a manual Activate): stretched again after about 5 s.
$script:StretchGuard = @{ Expect = $null; Times = (New-Object Collections.Generic.List[double]); Fails = 0; GaveUp = $false; Why = ''; PauseUntil = 0.0; Seen = 0; LastAt = -1000000.0; NoGameLogged = $false; Count = 0; GameName = '' }
$script:FadeSuppress = $false
$script:GuardBackoff = @(0, 5, 15, 60)   # seconds between re-applies, by how many happened in the last 5 minutes
$script:GuardPauseSec = 300              # after three failed re-applies
$script:GuardNoGameLooks = 3             # no game: looks in a row (2 s apart) before stretching again
function Get-GuardClock { return ([Diagnostics.Stopwatch]::GetTimestamp() / [double][Diagnostics.Stopwatch]::Frequency) }
function Clear-StretchGuard {
    $g = $script:StretchGuard
    $g.Expect = $null; $g.Times.Clear(); $g.Fails = 0; $g.GaveUp = $false; $g.Why = ''; $g.PauseUntil = 0.0; $g.Seen = 0; $g.LastAt = -1000000.0; $g.NoGameLogged = $false; $g.Count = 0
}
# After the stretched mode was set on purpose (Activate, a preset switch, the Screen page). Native = the Windows saved mode of that
# monitor; a size equal to it is not stretched, so nothing is held.
function Set-StretchGuardExpect([string]$Dev, [int]$W, [int]$H, [int]$Hz = 0, [bool]$Stretch = $true) {
    Clear-StretchGuard
    try {
        $n = @(& $script:DisplayIO.Native $Dev)
        if ($n.Count -lt 2 -or ([int]$n[0] -eq $W -and [int]$n[1] -eq $H) -or $W -le 0 -or $H -le 0) { return }
        $script:StretchGuard.Expect = [pscustomobject]@{ Dev = [string]$Dev; W = $W; H = $H; Hz = $Hz; NW = [int]$n[0]; NH = [int]$n[1]; Stretch = $Stretch }
    } catch { }
}
function Get-ForegroundProcessName {
    try { if ('FpsEtw' -as [type]) { $id = [FpsEtw]::ForegroundPid(); if ($id -gt 0) { return [string](Get-Process -Id $id -ErrorAction Stop).ProcessName } } } catch { }
    return ''
}
# $true when the running game's window is the foreground one. $script:GameFocusProbe (tests) replaces the real look.
# Unknown = $false: when in doubt the guard does nothing.
function Test-GameInFront {
    try {
        if ($script:GameFocusProbe) { return [bool](& $script:GameFocusProbe) }
        $fg = Get-ForegroundProcessName
        if (-not $fg) { return $false }
        $names = @([string]$script:App.FortniteProc, [string]$script:GameWas) | Where-Object { $_ } | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_) }
        return [bool]($names -contains $fg)
    } catch { return $false }
}
# One look. Returns { Action; Message }: idle (nothing to hold), ok, blocked, background (game not in front: never touched), wait, nogame, user, other, reapplied, failed, giveup, gaveup.
function Step-StretchGuard([bool]$GameRunning, [bool]$Active, [bool]$Blocked = $false, $Now = $null, [bool]$GameForeground = $true) {
    $g = $script:StretchGuard
    $out = [pscustomobject]@{ Action = 'idle'; Message = '' }
    $e = $g.Expect
    if (-not $e -or -not $Active) { $g.Seen = 0; return $out }
    if ($null -eq $Now) { $Now = Get-GuardClock }
    if ($g.GaveUp) {
        if ($Now -lt $g.PauseUntil) { $out.Action = 'gaveup'; return $out }
        $g.GaveUp = $false; $g.Why = ''; $g.Fails = 0; $g.Seen = 0   # the pause is over: watched again
    }
    if ($Blocked) { $g.Seen = 0; $out.Action = 'blocked'; return $out }
    $cur = Get-ScreenModeNow $e.Dev
    if (-not $cur) { return $out }
    if ($cur.w -eq $e.W -and $cur.h -eq $e.H) { $g.Seen = 0; $g.NoGameLogged = $false; $out.Action = 'ok'; return $out }
    # the screen is not at the stretched size: who changed it?
    $nat = $null
    try { $n = @(& $script:DisplayIO.Native $e.Dev); if ($n.Count -ge 2) { $nat = @([int]$n[0], [int]$n[1]) } } catch { }
    if ($nat -and ($nat[0] -ne $e.NW -or $nat[1] -ne $e.NH)) {
        Write-Log INFO "Screen guard: the resolution was changed in Windows ($($nat[0])x$($nat[1])): left as it is"
        Clear-StretchGuard; $out.Action = 'user'; return $out
    }
    if ($cur.w -ne $e.NW -or $cur.h -ne $e.NH) {
        # another size for now (a game's own mode, a display change): not touched, still watched
        if (-not $g.NoGameLogged) { $g.NoGameLogged = $true; Write-Log INFO "Screen guard: the screen is at $($cur.w)x$($cur.h), neither the stretched size nor the Windows one: left as it is" }
        $g.Seen = 0; $out.Action = 'other'; return $out
    }
    # Leaving the game (Alt+Tab, another window, a notification): the screen going back to the Windows mode is the GAME's own
    # doing and what the player wants on the desktop. Never touched; only when the game is in front again and the screen
    # is still at the Windows mode is it a real revert.
    if ($GameRunning -and -not $GameForeground) { $g.Seen = 0; $out.Action = 'background'; return $out }
    # Exclusive fullscreen Fortnite sets its own size and puts it back at once: re-applying only makes the screen flip
    # back and forth (seen on the owner's PC, 2026-12-12). Never fought; it opens stretched at its next start.
    if ($GameRunning -and [string]$g.GameName -eq 'Fortnite' -and (Get-Command Get-GameWindowKind -ErrorAction SilentlyContinue) -and $(($kind = Get-GameWindowKind) -eq 'exclusive' -or ($kind -eq 'unknown' -and (Get-IniWindowMode) -eq '0'))) {
        if (-not $g.NoGameLogged) { $g.NoGameLogged = $true; Write-Log INFO 'Screen guard: Fortnite is in exclusive fullscreen: it keeps its own size, left as it is' }
        $g.Seen = 0; $out.Action = 'exclusive'; return $out
    }
    $g.Seen++
    if ($g.Seen -lt $(if ($GameRunning) { 2 } else { $script:GuardNoGameLooks })) { $out.Action = $(if ($GameRunning) { 'wait' } else { 'nogame' }); return $out }   # seen twice in a row before acting
    for ($i = $g.Times.Count - 1; $i -ge 0; $i--) { if (($Now - $g.Times[$i]) -ge $script:GuardPauseSec) { $g.Times.RemoveAt($i) } }
    $recent = $g.Times.Count
    $gap = $script:GuardBackoff[[Math]::Min($recent, $script:GuardBackoff.Count - 1)]
    if ($recent -gt 0 -and ($Now - $g.LastAt) -lt $gap) { $out.Action = 'wait'; return $out }
    $fg = Get-ForegroundProcessName
    $g.Count++
    Write-Log INFO "Screen guard: the screen went back to $($cur.w)x$($cur.h) (game running: $GameRunning, foreground: $(if ($fg) { $fg } else { 'unknown' })): stretching again to $($e.W)x$($e.H), $($recent + 1) in 5 minutes"
    $script:FadeSuppress = $true
    try { $r = Set-ScreenResolution "$($e.W)x$($e.H)" $e.Stretch $e.Hz $e.Dev } finally { $script:FadeSuppress = $false }
    $g.Times.Add($Now); $g.LastAt = $Now; $g.Seen = 0
    if ($r.Ok) { $g.Fails = 0; $out.Action = 'reapplied'; $out.Message = [string]$r.Message; return $out }
    $g.Fails++
    $out.Action = 'failed'; $out.Message = [string]$r.Message
    if ($g.Fails -ge 3) { $g.GaveUp = $true; $g.Why = 'fails'; $g.PauseUntil = $Now + $script:GuardPauseSec; Write-Log WARN "Screen guard: paused (the re-apply failed three times), tried again later"; $out.Action = 'giveup' }
    return $out
}
# One calm line for Home while the guard pauses ('' otherwise).
function Get-StretchGuardNote {
    $g = $script:StretchGuard
    if (-not $g.GaveUp -or -not $g.Expect) { return '' }
    $name = if ($g.GameName) { [string]$g.GameName } else { 'Fortnite' }
    return (Tx '{0} changed your resolution and it could not be set again. FastConfig tries again in a few minutes.' $name)
}
