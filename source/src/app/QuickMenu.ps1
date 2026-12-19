# In-game quick menu v5 (docs\REORG-PLAN.md, WP9): a global hotkey (F8 by default: no modifier, so it never fires while crouching / sprinting on Alt, Ctrl or Shift) shows a transparent list on the left of the screen.
#   Up / Down select, Left / Right switch a module or change a value (Enter works too), Esc (or the hotkey) closes.
#   Page 1 = Activate / Back to normal, Preset, then the modules of the player's menu (On / Off: same state as the Home tiles).
#   Page 2 ("More") = Colours (this session only), crosshair style, overlay kinds. "More" (or Down past the end) opens it.
# The navigation keys are global hotkeys registered ONLY while the menu is open (the game does not get them meanwhile).
# Every change is saved exactly as if it was made in the main window, except Colours: they last until Back to normal.
# Items are hashtables: Kind (QuickMenu constants), Name, Note, Key, Page, and scriptblocks that receive the item:
#   Get -> bool (switch state), Val -> text, Frac -> 0..1 (slider), NameOf -> text, Enter, Adjust (param($it, $dir)).
# Only the items of the page on screen are evaluated (fast to open, nothing heavy runs for the hidden page).

$script:QM = @{ Menu = $null; Keys = @(); Open = $false; Items = @(); Idle = 0; Timer = $null; Opener = $null; Dirty = $false; CrossOpts = @(); MacrosPaused = $false; ColorBase = $null; Stretch = $null }
$script:QuickImage = @{
    bri = @{ Min = -30; Max = 30; Step = 2; Neutral = 0 }
    con = @{ Min = 50; Max = 200; Step = 5; Neutral = 100 }   # same range as the Presets editor slider (WP2)
    gam = @{ Min = 50; Max = 200; Step = 5; Neutral = 100 }
}
# Icon of each quick menu row (UiIcons in HomeViews.cs, else the module icons).
$script:QuickIcons = @{ tryhard = 'bolt'; more = 'more'; preset = 'layers'; xstyle = 'crosshair'; macros = 'keys'; session = 'clock'; over = 'overlays'; back = 'back' }

# ---------- Items ----------
function New-QuickItem([int]$Kind, [string]$Name, [string]$Note = '', [hashtable]$More = @{}) {
    $h = @{ Kind = $Kind; Name = $Name; Note = $Note }
    foreach ($k in $More.Keys) { $h[$k] = $More[$k] }
    return $h
}

# ---------- Quick menu page choices (settings.quickMenu*) ----------
function Test-QuickRow([string]$Id) { return -not (@($script:Store.settings.quickMenuHide) -contains $Id) }
# The module rows in the player's order: what shows over the game and is in use (capture and sound are not switches to
# flip in a match), those placed by hand first.
function Get-QuickModuleIds {
    $all = @($script:ScreenModuleIds | Where-Object { (Test-ModuleAdded $_ -Chosen) -or (Get-ModuleActive $_) })
    $first = @(@($script:Store.settings.quickMenuOrder) | Where-Object { $all -contains $_ })
    return @($first + @($all | Where-Object { $first -notcontains $_ }))
}
# Opacity, size, position, screen and palette of a menu window (the real one and the preview of the page).
function Set-QuickMenuLook($Menu) {
    $s = $script:Store.settings
    $Menu.MenuOpacity = [single]([int]$s.quickMenuOpacity / 100.0)
    $Menu.MenuScale = [single]([int]$s.quickMenuSize / 100.0)
    $Menu.Position = [int]$s.quickMenuPosition
    $Menu.ScreenIndex = [int]$s.quickMenuScreen
    $Menu.Frost = [Th]::GlassTheme
}

function Get-QuickItems {
    $H = [QuickMenu]::Header; $T = [QuickMenu]::Toggle; $A = [QuickMenu]::Action; $S = [QuickMenu]::Slider; $C = [QuickMenu]::Choice; $X = [QuickMenu]::Section; $K = [QuickMenu]::Command
    $l = New-Object Collections.Generic.List[object]
    # ---- page 1: the action, the preset, the modules ----
    $l.Add((New-QuickItem $K (Tx 'Activate') '' @{ Key = 'tryhard'
        NameOf = { if ($script:Store.state.active) { Tx 'Back to normal' } else { Tx 'Activate' } }
        Enter = { Invoke-QuickTryhard } }))
    if ((Test-QuickRow 'preset') -and @(Get-QuickPresetNames).Count -gt 0) {
        $l.Add((New-QuickItem $C (Tx 'Preset') '' @{ Key = 'preset'; Val = { if (Test-Path Function:\Get-ShellPresetLabel) { Get-ShellPresetLabel $script:Cur.name } else { [string]$script:Cur.name } }; Adjust = { param($it, $d) Step-QuickPreset $d }; Enter = { Step-QuickPreset 1 } }))
    }
    # Stretched screen, for this session only: the preset keeps its own switch
    if ((Test-QuickRow 'stretch') -and (Test-GameFeature 'stretch') -and $script:Cur -and [string]$script:Cur.res) {
        $l.Add((New-QuickItem $T (Tx 'Stretched screen') '' @{ Key = 'stretch'; Icon = 'stretch'
            NameOf = { Get-QuickStretchName }
            Get = { Test-QuickStretch }
            Enter = { Switch-QuickStretch } }))
    }
    $all = @(Get-QuickModuleIds)
    $ids = @($all | Where-Object { Test-QuickRow "mod:$_" })
    if ($all.Count -eq 0) { $l.Add((New-QuickItem $X (Tx 'No modules in your menu yet'))) }
    foreach ($id in $ids) {
        $m = Get-Module $id
        if (-not $m) { continue }
        $l.Add((New-QuickItem $T (Tx ([string]$m.Title)) '' @{ Key = "mod:$id"; Icon = [string]$m.Icon; Id = $id
            Get = { param($it) Get-ModuleActive $it.Id }
            Enter = { param($it) Switch-QuickModule $it.Id } }))
    }
    $moreAt = $l.Count
    $l.Add((New-QuickItem $A (Tx 'More') '' @{ Key = 'more'; Enter = { $script:QM.Menu.Jump(1) } }))

    # ---- page 2: the rest ----
    $l.Add((New-QuickItem $H (Tx 'More')))
    if ((Test-QuickRow 'colours') -and (Test-GameFeature 'colours')) {
        $l.Add((New-QuickItem $X (Tx 'Colours, this session')))
        $fmt = @{ bri = { param($v) if ($v -gt 0) { "+$v" } else { "$v" } }; con = { param($v) Format-Pct $v }; gam = { param($v) Format-Num ($v / 100.0) '0.00' } }
        foreach ($f in @(@('bri', (Tx 'Brightness')), @('con', (Tx 'Contrast')), @('gam', (Tx 'Gamma')))) {
            $l.Add((New-QuickItem $S $f[1] '' @{ Key = "img:$($f[0])"; Field = $f[0]; Fmt = $fmt[$f[0]]; Icon = @{ bri = 'colours'; con = 'contrast'; gam = 'gamma' }[$f[0]]
                Val = { param($it) [string](& $it.Fmt ([int]$script:Cur.($it.Field))) }
                Frac = { param($it) $r = $script:QuickImage[$it.Field]; ([double]$script:Cur.($it.Field) - $r.Min) / ($r.Max - $r.Min) }
                Adjust = { param($it, $d) Step-QuickImage $it.Field $d }
                Enter = { param($it) Set-QuickImage $it.Field $script:QuickImage[$it.Field].Neutral } }))
        }
    }
    $xh = (Test-QuickRow 'xstyle') -and (Test-ModuleOn 'crosshair') -and (Test-ModuleAvailable 'crosshair')
    $oh = (Test-QuickRow 'overkinds') -and (Test-ModuleOn 'overlays') -and (Test-ModuleAvailable 'overlays') -and (Get-Command Update-OverlayWindows -ErrorAction SilentlyContinue) -and $script:Cur.over
    $mc = (Test-QuickRow 'macros') -and (Test-Feature 'macros') -and (Get-Command Start-Macros -ErrorAction SilentlyContinue)
    $se = (Test-QuickRow 'session') -and (Test-Feature 'session') -and (Get-Command Switch-SessionOverlay -ErrorAction SilentlyContinue)
    if ($xh -or $oh -or $mc -or $se) { $l.Add((New-QuickItem $X (Tx 'Options'))) }
    if ($xh) { $l.Add((New-QuickItem $C (Tx 'Crosshair style') '' @{ Key = 'xstyle'; Val = { (Get-QuickCrossOption).Name }; Adjust = { param($it, $d) Step-QuickCross $d }; Enter = { Step-QuickCross 1 } })) }
    if ($oh) {
        foreach ($k in $script:OverKinds) {
            $l.Add((New-QuickItem $T (Get-OverTitle $k (Get-OverLayout)) '' @{ Key = "over:$k"; Kind2 = $k
                Get = { param($it) Test-OverKindShown $it.Kind2 }
                Enter = { param($it) Switch-OverKind $it.Kind2 } }))
        }
    }
    if ($mc) { $l.Add((New-QuickItem $T (Tx 'Macros') '' @{ Key = 'macros'; Get = { -not $script:QM.MacrosPaused }; Enter = { Switch-QuickMacros } })) }
    if ($se) { $l.Add((New-QuickItem $T (Tx 'Session overlay') '' @{ Key = 'session'; Get = { Test-SessionOverlayOn }; Enter = { [void](Switch-SessionOverlay) } })) }
    $l.Add((New-QuickItem $A (Tx 'Back') '' @{ Key = 'back'; Val = { [string][char]0x2039 }; Enter = { $script:QM.Menu.Jump(0) } }))
    if ($l.Count -eq $moreAt + 3) { $l.RemoveRange($moreAt, 3) }   # everything on "More" left out: no second page
    $pg = 0
    foreach ($it in $l) {
        if ($it.Kind -eq $H) { $pg++ }
        $it.Page = $pg
        if (-not $it.Icon -and $it.Key) { $it.Icon = $script:QuickIcons[[string]($it.Key -replace ':.*$', '')] }
    }
    return , $l.ToArray()
}

# ---------- Item actions ----------
function Show-QuickFlash([string]$Text, [int]$Kind = 0) { $m = $script:QM.Menu; if ($m -and -not $m.IsDisposed -and $script:QM.Open) { $m.Flash($Text, $Kind) } }

function Invoke-QuickTryhard {
    $on = Switch-TryhardMode
    if ($script:TryhardNothing) { $script:TryhardNothing = $false; Show-QuickFlash (Tx 'This preset changes nothing') 2; return }
    $wait = if ($on -and (Test-Path Function:\Get-PendingStretchText)) { Get-PendingStretchText } else { '' }
    Show-QuickFlash $(if ($wait) { $wait } elseif ($on) { Tx 'Active' } else { Tx 'Back to normal' }) $(if ($on) { 1 } else { 0 })
}

# "Stretched screen" + the size: what the screen is at now while the stretch is on, else the size the preset will set.
function Get-QuickStretchName {
    $name = Tx 'Stretched screen (this session)'
    $p = $script:Cur
    if (-not $p -or -not [string]$p.res) { return $name }
    $size = [string]$p.res
    if ($script:Store.state.active -and (Test-QuickStretch)) {
        $now = Get-ScreenModeNow ([string](Get-PresetScreen $p).Device)
        if ($now -and $now.w -gt 0) { $size = '{0}x{1}' -f $now.w, $now.h }
    }
    return ('{0} {1} {2}' -f $name, [char]0x00B7, ($size -replace 'x', [string][char]0x00D7))
}
# The stretch as it is right now: the preset's switch, or what was chosen here for this session.
function Test-QuickStretch {
    $p = $script:Cur
    if (-not $p) { return $false }
    $o = $script:QM.Stretch
    if ($o -and [string]$o.Name -ceq [string]$p.name) { return [bool]$o.On }
    return [bool]$p.mStretch
}
# Stretched screen on / off for this session: the preset is never edited (F5). Applied at once while Active; in Normal the
# choice is used by the next Activate. Back to normal, another preset or quitting forget it.
function Switch-QuickStretch {
    $p = $script:Cur
    if (-not $p) { return }
    if (-not [string]$p.res) { Show-QuickFlash (Tx 'This preset has no stretched size') 2; return }
    $on = -not (Test-QuickStretch)
    $script:QM.Stretch = @{ Name = [string]$p.name; On = $on }
    if ($script:Store.state.active -and -not $script:Busy -and (Test-Path Function:\Invoke-HomeLiveApply)) { Invoke-HomeLiveApply }
    $flash = if ($on) { Tx 'Stretched screen: On' } else { Tx 'Stretched screen: Off' }
    # Fortnite open while Active: the screen changed now, the game's own size waits for its restart
    $wait = if ($script:Store.state.active -and (Test-Path Function:\Get-PendingStretchText)) { Get-PendingStretchText } else { '' }
    Show-QuickFlash $(if ($wait) { $wait } else { $flash }) $(if ($wait) { 2 } elseif ($on) { 1 } else { 0 })
}

# A module's On / Off, exactly as the Home tile and the Library card do it (Set-ModuleActive); a refusal says why, and never
# opens the main window over the game.
function Switch-QuickModule([string]$Id) {
    $was = Test-ModuleOn $Id
    $r = Switch-ModuleActive $Id
    if ($was -ne (Test-ModuleOn $Id)) {
        $which = switch ($Id) { 'overlays' { 'overlays' } 'crosshair' { 'crosshair' } 'stats' { 'perf' } default { '' } }
        if ($which -and (Get-Command Update-ExtraFeatures -ErrorAction SilentlyContinue)) { Update-ExtraFeatures $which }
    }
    if (Get-Command Sync-ModuleActiveUi -ErrorAction SilentlyContinue) { Sync-ModuleActiveUi }
    $m = Get-Module $Id
    $on = [bool](Get-ModuleActive $Id)
    if ($r.Ok) { Show-QuickFlash $(if ($on) { Tx '{0}: On' (Tx $m.Title) } else { Tx '{0}: Off' (Tx $m.Title) }) $(if ($on) { 1 } else { 0 }) }
    elseif ($r.Message) { Show-QuickFlash ([string]$r.Message) 2 }
}

function Get-QuickPresetNames {
    $gid = ''; try { $gid = [string](Get-ActiveGameId) } catch { }
    return @(Get-PresetsForGame $gid | ForEach-Object { [string]$_.name })
}
function Step-QuickPreset([int]$Dir) {
    $names = @(Get-QuickPresetNames)
    if ($names.Count -eq 0) { return }
    $i = [Array]::IndexOf($names, [string]$script:Cur.name)
    $n = if ($i -lt 0) { if ($Dir -gt 0) { 0 } else { $names.Count - 1 } } else { (($i + $Dir) % $names.Count + $names.Count) % $names.Count }
    Restore-QuickColours   # the session colours belong to the preset that was loaded
    Open-Preset $names[$n] -Quiet
    $script:QM.CrossOpts = @()
}

# ---------- Colours: this session only ----------
# The tweak lives in the loaded preset's brightness / contrast / gamma (so the gamma re-apply of the tick keeps it) and the
# original values are kept here: Back to normal, a preset change or the next menu open while Normal puts them back.
function Restore-QuickColours {
    $script:QM.Stretch = $null   # the session stretch ends with the session colours
    $b = $script:QM.ColorBase
    if (-not $b) { return }
    $script:QM.ColorBase = $null
    if (-not $script:Cur -or ($b.cur -and -not [object]::ReferenceEquals($b.cur, $script:Cur))) { return }   # another preset since
    $script:Cur.bri = $b.bri; $script:Cur.con = $b.con; $script:Cur.gam = $b.gam
    try { Save-Working } catch { }
    $u = $script:UI
    $was = $script:Loading; $script:Loading = $true
    try {
        if ($u -and $u.Bri) { Set-SliderRow $u.Bri $script:Cur.bri; Set-SliderRow $u.Con $script:Cur.con; Set-SliderRow $u.Gam $script:Cur.gam }
        if ($u -and $u.Preview) { $u.Preview.SetValues($script:Cur.bri, $script:Cur.con, $script:Cur.gam) }
    } catch { } finally { $script:Loading = $was }
}
function Set-QuickImage([string]$Field, [int]$Value) {
    if (-not $script:Store.state.active) { Show-QuickFlash (Tx 'Activate first') 2; return }
    if (-not (Test-ColoursWithActivate)) { Show-QuickFlash (Tx 'Colours are off in this preset') 2; return }
    if (-not $script:QM.ColorBase -or ($script:QM.ColorBase.cur -and -not [object]::ReferenceEquals($script:QM.ColorBase.cur, $script:Cur))) { $script:QM.ColorBase = @{ cur = $script:Cur; bri = [int]$script:Cur.bri; con = [int]$script:Cur.con; gam = [int]$script:Cur.gam } }
    $r = $script:QuickImage[$Field]
    $script:Cur.$Field = [Math]::Max($r.Min, [Math]::Min($r.Max, $Value))
    [void](Set-ImageAdjust $script:Cur.bri $script:Cur.con $script:Cur.gam)
    $u = $script:UI
    $was = $script:Loading; $script:Loading = $true
    try {
        if ($u.Bri) { Set-SliderRow $u.Bri $script:Cur.bri; Set-SliderRow $u.Con $script:Cur.con; Set-SliderRow $u.Gam $script:Cur.gam }
        if ($u.Preview) { $u.Preview.SetValues($script:Cur.bri, $script:Cur.con, $script:Cur.gam) }
    } finally { $script:Loading = $was }
}
function Step-QuickImage([string]$Field, [int]$Dir) {
    $r = $script:QuickImage[$Field]
    $v = [int]$script:Cur.$Field
    $n = [int]([Math]::Round(($v + $Dir * $r.Step) / $r.Step) * $r.Step)   # snap to the grid
    if ($Field -eq 'bri' -and ($n % 2)) { $n += $Dir }
    Set-QuickImage $Field $n
}

function Switch-QuickMacros {
    $qm = $script:QM
    if ($qm.MacrosPaused) { $null = Start-Macros; $qm.MacrosPaused = $false } else { Stop-Macros; $qm.MacrosPaused = $true }
    if (Get-Command Update-MacroStatus -ErrorAction SilentlyContinue) { Update-MacroStatus }
}

# ---------- On-screen keys, one type at a time ----------
function Test-OverKindShown([string]$Kind) {
    $w = $script:OverWins[$Kind]
    return [bool]($w -and -not $w.IsDisposed -and $w.Visible -and -not $w.EditMode)
}
function Switch-OverKind([string]$Kind) {
    $it = $script:Cur.over.$Kind
    if (Test-OverKindShown $Kind) { $it.on = $false }
    elseif ((Test-Path Function:\Test-SafetyBlocked) -and (Test-SafetyBlocked 'inputOverlay')) { Show-QuickFlash (Get-SafetyReason 'inputOverlay') 2; return }
    else {
        $it.on = $true; $script:Cur.mOver = $true; $script:OverHidden = $false
        if (-not $script:Store.state.active) { $script:OverForced = $true }
    }
    Save-Working
    if (Get-Command Sync-OverlaysUi -ErrorAction SilentlyContinue) { Sync-OverlaysUi } else { Update-OverlayWindows }
}

# ---------- Crosshair style: my design / my image / my classic, then the classic library ----------
function ConvertFrom-ClassicPreset([int]$Index) {
    $v = [ClassicPresets]::Values[$Index]
    @{ shape = $v[0]; arm = $v[1]; thick = $v[2]; gap = $v[3]; dot = $v[4]; ring = $v[5]; outline = ($v[6] -eq 1); opacity = 100; color = ('#{0:X6}' -f $v[7]) }
}
function Find-ClassicPreset($Classic) {
    for ($i = 0; $i -lt [ClassicPresets]::Names.Length; $i++) {
        $p = ConvertFrom-ClassicPreset $i; $same = $true
        foreach ($k in 'shape', 'arm', 'thick', 'gap', 'dot', 'ring', 'opacity', 'color') { if ([string]$Classic.$k -ne [string]$p[$k]) { $same = $false; break } }
        if ($same -and [bool]$Classic.outline -eq $p.outline) { return $i }
    }
    return -1
}
function Reset-QuickCrossOptions {
    $c = $script:Cur.cross
    $opts = New-Object Collections.Generic.List[object]
    if (@($c.layers).Count) { $opts.Add(@{ Name = (Tx 'My design'); Mode = 'draw'; Classic = $null }) }
    if ($c.image -and $c.image.path) { $opts.Add(@{ Name = (Tx 'My image'); Mode = 'image'; Classic = $null }) }
    if ((Find-ClassicPreset $c.classic) -lt 0) { $opts.Add(@{ Name = (Tx 'My classic'); Mode = 'classic'; Classic = ($c.classic | Select-Object *) }) }
    for ($i = 0; $i -lt [ClassicPresets]::Names.Length; $i++) { $opts.Add(@{ Name = (Tx ([ClassicPresets]::Names[$i])); Mode = 'classic'; Classic = (ConvertFrom-ClassicPreset $i) }) }
    $script:QM.CrossOpts = $opts.ToArray()
}
function Get-QuickCrossIndex {
    $c = $script:Cur.cross; $o = @($script:QM.CrossOpts)
    for ($i = 0; $i -lt $o.Count; $i++) {
        if ($o[$i].Mode -ne $c.mode) { continue }
        if ($c.mode -ne 'classic') { return $i }
        $p = $o[$i].Classic; $same = $true
        foreach ($k in 'shape', 'arm', 'thick', 'gap', 'dot', 'ring', 'opacity', 'color') { if ([string]$c.classic.$k -ne [string]$p.$k) { $same = $false; break } }
        if ($same -and [bool]$c.classic.outline -eq [bool]$p.outline) { return $i }
    }
    return -1
}
function Get-QuickCrossOption {
    if (@($script:QM.CrossOpts).Count -eq 0) { Reset-QuickCrossOptions }
    $i = Get-QuickCrossIndex
    if ($i -lt 0) { return @{ Name = (Tx 'Custom') } }
    return $script:QM.CrossOpts[$i]
}
function Step-QuickCross([int]$Dir) {
    if (@($script:QM.CrossOpts).Count -eq 0) { Reset-QuickCrossOptions }
    $o = @($script:QM.CrossOpts); $i = Get-QuickCrossIndex
    $n = (($i + $Dir) % $o.Count + $o.Count) % $o.Count
    $c = $script:Cur.cross
    $c.mode = $o[$n].Mode
    if ($o[$n].Classic) { $c.classic = New-CrossClassic $o[$n].Classic }
    $script:Cur.cross = New-CrossConfig $c
    Save-Working
    if (Get-Command Sync-CrossStudio -ErrorAction SilentlyContinue) { Sync-CrossStudio }
    Sync-CrossStyle
}

# ---------- Menu ----------
# Switch states and values of one page of a menu (the real one, or the preview of the Quick menu page).
function Set-QuickItemStates($Menu, $Items, [int]$Page) {
    for ($i = 0; $i -lt $Items.Count; $i++) {
        $it = $Items[$i]
        if ($it.Page -ne $Page) { continue }   # the other page is not on screen: nothing is evaluated for it
        try {
            if ($it.NameOf) { $Menu.SetName($i, [string](& $it.NameOf $it)) }
            $on = if ($it.Get) { [bool](& $it.Get $it) } else { $false }
            $v = if ($it.Val) { [string](& $it.Val $it) } else { '' }
            $f = if ($it.Frac) { [single](& $it.Frac $it) } else { [single]-1 }
            $Menu.SetItem($i, $on, $v, $f)
            if ($it.NoteOf) { $Menu.SetNote($i, [string](& $it.NoteOf $it)) }
        } catch { Write-Log WARN "Quick menu item $($it.Name): $($_.Exception.Message)" }
    }
    $Menu.StatusOn = [bool]$script:Store.state.active
}
function Sync-QuickMenuStates {
    $qm = $script:QM
    if (-not $qm.Menu -or $qm.Menu.IsDisposed -or -not $qm.Items) { return }
    if ($qm.ColorBase -and -not $script:Store.state.active) { Restore-QuickColours }   # Back to normal from anywhere: the session colours go
    Set-QuickItemStates $qm.Menu $qm.Items $qm.Menu.Page
    $qm.Menu.Render()
}

function New-QuickMenuWindow {
    $qm = $script:QM
    if (-not $qm.Menu -or $qm.Menu.IsDisposed) { $qm.Menu = New-Object QuickMenu; Protect-OverlayWindow $qm.Menu }
    [TextFx]::SoftShadow = [bool]$script:Store.settings.overlaySoftShadow   # crisp 1 px outline unless the soft shadow is on
    Set-QuickMenuLook $qm.Menu
    $keep = ''
    if ($qm.Items -and $qm.Menu.Selected -ge 0 -and $qm.Menu.Selected -lt $qm.Items.Count) { $keep = [string]$qm.Items[$qm.Menu.Selected].Key }
    $qm.Items = Get-QuickItems
    $qm.Menu.SetItems([int[]]@($qm.Items | ForEach-Object { $_.Kind }), [string[]]@($qm.Items | ForEach-Object { $_.Name }), [string[]]@($qm.Items | ForEach-Object { $_.Note }))
    $qm.Menu.SetIcons([string[]]@($qm.Items | ForEach-Object { [string]$_.Icon }))
    if ($keep) { for ($i = 0; $i -lt $qm.Items.Count; $i++) { if ($qm.Items[$i].Key -eq $keep) { $qm.Menu.Selected = $i; break } } }
    Sync-QuickMenuStates
}

function Open-QuickMenu {
    $qm = $script:QM
    if ($qm.Open -or $script:Busy) { return }
    if ((Test-Path Function:\Deny-IfBlocked) -and (Deny-IfBlocked 'quickMenu')) { return }
    $qm.CrossOpts = @()   # rebuilt only if the crosshair style row is shown
    New-QuickMenuWindow
    $qm.Menu.Open()
    # navigation keys: held only while the menu is open
    foreach ($k in $qm.Keys) { try { [void]$k.Obj.Register(0, $k.Vk) } catch { } }
    $qm.Open = $true; $qm.Idle = 0
    $qm.Timer.Start()
}

function Close-QuickMenu {
    $qm = $script:QM
    if (-not $qm.Open) { return }
    $qm.Open = $false
    foreach ($k in $qm.Keys) { try { $k.Obj.Unregister() } catch { } }
    $qm.Timer.Stop()
    Save-QuickMenuChanges
    if ($qm.Menu -and -not $qm.Menu.IsDisposed) { $qm.Menu.CloseMenu() }
}

function Save-QuickMenuChanges { if ($script:QM.Dirty) { $script:QM.Dirty = $false; Save-Working } }

function Invoke-QuickKey([string]$Name) {
    $qm = $script:QM
    if (-not $qm.Open) { return }
    $qm.Idle = 0
    try {
        switch ($Name) {
            'Up' { $pg = $qm.Menu.Page; $qm.Menu.Step(-1); if ($qm.Menu.Page -ne $pg) { Sync-QuickMenuStates } }
            'Down' { $pg = $qm.Menu.Page; $qm.Menu.Step(1); if ($qm.Menu.Page -ne $pg) { Sync-QuickMenuStates } }
            'Esc' { Close-QuickMenu; return }
            default {
                $sel = $qm.Menu.Selected
                if ($sel -lt 0 -or $sel -ge $qm.Items.Count) { return }
                $it = $qm.Items[$sel]
                if ($Name -eq 'Enter') { if ($it.Enter) { & $it.Enter $it } }
                else {
                    $d = if ($Name -eq 'Left') { -1 } else { 1 }
                    if ($it.Adjust) { & $it.Adjust $it $d; $qm.Menu.Nudge($d) }
                    elseif ($it.Enter) { & $it.Enter $it }      # switches flip, More / Back change page
                }
                if ($qm.Open) { if ($it.Key -eq 'preset') { New-QuickMenuWindow } else { Sync-QuickMenuStates } }
                Update-Ui
            }
        }
    } catch { Write-Log WARN "Quick menu: $($_.Exception.Message)"; Show-QuickFlash (Tx 'Something went wrong. Details in the log.') 2 }
}

function Initialize-QuickMenu {
    $qm = $script:QM
    if (-not $qm.Keys.Count) {
        $defs = @(@{ N = 'Up'; Vk = 0x26; R = $true }, @{ N = 'Down'; Vk = 0x28; R = $true }, @{ N = 'Left'; Vk = 0x25; R = $true }, @{ N = 'Right'; Vk = 0x27; R = $true },   # i18n-ok
            @{ N = 'Enter'; Vk = 0x0D; R = $false }, @{ N = 'Esc'; Vk = 0x1B; R = $false })   # i18n-ok
        $list = @()
        foreach ($d in $defs) {
            $h = New-Object Hotkey; $h.Tag = $d.N
            if ($h.PSObject.Properties['Repeat']) { $h.Repeat = $d.R }
            $h.Add_Pressed({ Invoke-QuickKey ([string]$this.Tag) })
            $list += @{ Obj = $h; Vk = $d.Vk }
        }
        $qm.Keys = $list
        $qm.Timer = New-Object Windows.Forms.Timer; $qm.Timer.Interval = 500
        $qm.Timer.Add_Tick({
            $q = $script:QM; $q.Idle += 500
            if ($q.Dirty -and $q.Idle -ge 1000) { Save-QuickMenuChanges }
            if ($q.Idle -ge 10000) { Close-QuickMenu }
        })
    }
    if (-not $script:Headless -and -not (Update-QuickMenuHotkey)) { Show-Toast (Tx 'Quick menu key is taken. Pick another in Settings.') 2 }
    if (Get-Command Initialize-ModuleHotkeys -ErrorAction SilentlyContinue) { Initialize-ModuleHotkeys }
}

# (Re)registers the opening hotkey from the settings.
function Update-QuickMenuHotkey {
    $qm = $script:QM
    if ($qm.Opener) { $qm.Opener.Unregister() }
    $s = $script:Store.settings
    if (-not $s.quickMenu) { return $true }
    $spec = ConvertTo-HotkeySpec $s.quickMenuKey
    if (-not $spec) { return $false }
    if (-not $qm.Opener) {
        $qm.Opener = New-Object Hotkey
        $qm.Opener.Add_Pressed({ if ($script:QM.Open) { Close-QuickMenu } else { Open-QuickMenu } })
    }
    return [bool]$qm.Opener.Register($spec.Mods, $spec.Vk)
}

function Stop-QuickMenu {
    Close-QuickMenu
    Restore-QuickColours
    $qm = $script:QM
    if ($qm.Opener) { $qm.Opener.Dispose() }
    foreach ($k in $qm.Keys) { $k.Obj.Dispose() }
    if ($qm.Menu -and -not $qm.Menu.IsDisposed) { $qm.Menu.Close() }
    if (Get-Command Stop-ModuleHotkeys -ErrorAction SilentlyContinue) { Stop-ModuleHotkeys }
}

# Design check (-Shots): the menu (page 1, a value being changed, page 2, a message), alone and over test pictures.
function Save-QuickMenuShot([string]$Dir) {
    $qm = $script:QM
    $qm.CrossOpts = @()
    New-QuickMenuWindow
    $save = { param($n) $b = $qm.Menu.Snapshot(); if (Get-Command Save-OverlayShots -ErrorAction SilentlyContinue) { Save-OverlayShots $b $Dir $n } else { $b.Save((Join-Path $Dir "$n.png")) }; $b.Dispose() }
    foreach ($p in @(@('quickmenu-top', 'tryhard'), @('quickmenu-image', 'img:con'), @('quickmenu-more', 'xstyle'))) {
        for ($i = 0; $i -lt $qm.Items.Count; $i++) { if ($qm.Items[$i].Key -eq $p[1]) { $qm.Menu.Selected = $i; break } }
        Sync-QuickMenuStates
        if ($p[0] -eq 'quickmenu-image') { $qm.Menu.Nudge(1) }
        & $save $p[0]
    }
    $b = $qm.Menu.SnapshotAt(0.45); $b.Save((Join-Path $Dir 'quickmenu-opening.png'), [Drawing.Imaging.ImageFormat]::Png); $b.Dispose()   # open animation, part-way
    $qm.Menu.Flash((Tx '{0}: On' (Tx 'Crosshair')), 1)
    & $save 'quickmenu-flash'
    # notices (never shown on the real screen): one card, then a stack of three
    $o = New-Object QuickOsd; $o.Prepare((Tx 'Crosshair'), (Tx 'On'), $true); $o.SaveSnapshot((Join-Path $Dir 'osd.png'))
    $o.Prepare('decor', 'Logo', (Tx 'Off'), 0); $o.Prepare((Tx 'On-screen keys'), (Tx 'On'), $true);   # i18n-ok (sample decor name)
    $o.SaveSnapshot((Join-Path $Dir 'osd-stack.png')); $o.Dispose()
}
