# Global hotkeys for every module, the "Hotkeys" card of the Settings page, and the module switches shared
# with the in-game quick menu (src\app\QuickMenu.ps1).
#   settings.hotkey / hotkeyEnabled  : Screen & image (kept from the first version)
#   settings.quickMenuKey / quickMenu: quick menu
#   settings.hotkeys                 : { tryhard, crosshair, overlays, perf, session, ovKb, ovWasd, ovMouse, ovPad, ovC1..ovC6 }  ('' = none)
#                                      ov* = one input overlay each, set on the Overlays page (perf = the stats overlay)
#                                      ovD1..ovD12 = one Decor item each, set on the Decor page
# Event handlers are not closures: they read $this.Tag and call script functions.

$script:HotkeyDefs = [ordered]@{
    tryhard   = 'Activate / Back to normal'   # i18n: keys
    screen    = 'Screen'   # i18n: keys
    crosshair = 'Crosshair'   # i18n: keys
    overlays  = 'On-screen keys'   # i18n: keys
    perf      = 'Stats'   # i18n: keys
    session   = 'Session overlay'   # i18n: keys
    quick     = 'Quick menu'   # i18n: keys
    ovKb      = 'Keyboard overlay'   # i18n: keys
    ovWasd    = 'WASD overlay'   # i18n: keys
    ovMouse   = 'Mouse overlay'   # i18n: keys
    ovPad     = 'Controller overlay'   # i18n: keys
}
# custom key overlays c1..c6 (settings.customOverlays): one hotkey each, cleared when the overlay is deleted
foreach ($n in 1..6) { $script:HotkeyDefs["ovC$n"] = "Custom overlay $n" }   # i18n-ok (shown by Get-HotkeyName)
$script:OverHotkeyKinds = @{ ovKb = 'kb'; ovWasd = 'wasd'; ovMouse = 'mouse'; ovPad = 'pad'; ovC1 = 'c1'; ovC2 = 'c2'; ovC3 = 'c3'; ovC4 = 'c4'; ovC5 = 'c5'; ovC6 = 'c6' }
$script:ModuleHotkeyKeys = @('tryhard', 'crosshair', 'overlays', 'perf', 'session', 'ovKb', 'ovWasd', 'ovMouse', 'ovPad', 'ovC1', 'ovC2', 'ovC3', 'ovC4', 'ovC5', 'ovC6')
# Decor items d1..d12 (settings.decorItems, src\app\DecorPage.ps1): one hotkey each (ovD1..ovD12), cleared when the item is deleted
$script:DecorHotkeyIds = @{}
foreach ($n in 1..12) { $script:HotkeyDefs["ovD$n"] = "Decor $n"; $script:DecorHotkeyIds["ovD$n"] = "d$n"; $script:ModuleHotkeyKeys += "ovD$n" }   # i18n-ok (shown by Get-HotkeyName)
# Now playing (src\core\NowPlaying.ps1): show / hide the card, play / pause, next, previous. Held only while the module is Active.
$script:NpHotkeyDefs = [ordered]@{ npToggle = 'Now playing card'; npPlay = 'Play / pause'; npNext = 'Next track'; npPrev = 'Previous track' }   # i18n: keys
foreach ($k in $script:NpHotkeyDefs.Keys) { $script:HotkeyDefs[$k] = $script:NpHotkeyDefs[$k]; $script:ModuleHotkeyKeys += $k }
# Microphone (src\core\MicState.ps1): mute / unmute the Windows default microphone. Held only while the module is Active.
$script:MicHotkeyDefs = [ordered]@{ micToggle = 'Mute microphone' }   # i18n: keys
foreach ($k in $script:MicHotkeyDefs.Keys) { $script:HotkeyDefs[$k] = $script:MicHotkeyDefs[$k]; $script:ModuleHotkeyKeys += $k }
# Capture modules (src\core\Captures.ps1): one shortcut each, set on its page, held only while the module is on.
$script:CaptureHotkeyDefs = [ordered]@{ clipSave = 'Save a clip'; recToggle = 'Start / stop recording'; shot = 'Take a screenshot' }   # i18n: keys
$script:CaptureHotkeyModules = @{ clipSave = 'clips'; recToggle = 'screenrec'; shot = 'screenshot' }
foreach ($k in $script:CaptureHotkeyDefs.Keys) { $script:HotkeyDefs[$k] = $script:CaptureHotkeyDefs[$k]; $script:ModuleHotkeyKeys += $k }
# App volume (src\core\AppVolume.ps1): the program chosen on its page, held only while the module is on.
$script:VolumeHotkeyDefs = [ordered]@{ volDown = 'App quieter'; volUp = 'App louder'; volMute = 'Mute the app' }   # i18n: keys
foreach ($k in $script:VolumeHotkeyDefs.Keys) { $script:HotkeyDefs[$k] = $script:VolumeHotkeyDefs[$k]; $script:ModuleHotkeyKeys += $k }
$script:HK = @{}            # key -> Hotkey
$script:HKSuspended = $false
$script:HKPending = ''      # binding just changed in the card (registration checked when capture ends)
$script:Osd = $null

# Name of a binding as shown. HotkeyDefs stays English (identity); a Decor item renamed by its page keeps the user's name.
function Get-HotkeyName([string]$Key) {
    $v = [string]$script:HotkeyDefs[$Key]
    # the WASD / ZQSD tile and the player's own overlays are named like their tile (src\app\OverlaysPage.ps1)
    if (($Key -eq 'ovWasd' -or $Key -match '^ovC\d+$') -and (Test-Path Function:\Get-OverLayout)) {
        $kind = $script:OverHotkeyKinds[$Key]
        if ($Key -eq 'ovWasd' -or (Get-CustomOverlay (Get-OverCustomList) $kind)) { return (Get-OverlayOsdTitle $kind) }
    }
    if ($Key -match '^ovC(\d+)$') { return (Tx 'Custom overlay {0}' ([int]$Matches[1])) }
    if ($Key -match '^ovD\d+$') {
        if ($v -match '^Decor (\d+)$') { return (Tx 'Decor {0}' ([int]$Matches[1])) }
        if ($v -match '^(.*) \(Decor\)$') { return (Tx '{0} (Decor)' $Matches[1]) }
        return $v
    }
    return (Tx $v)
}

# ---------- Parsing ----------
# Combos that Windows, text editing or the game itself need: a global hotkey would swallow them everywhere.
# Mods: Alt 1, Ctrl 2, Shift 4, Win 8.
function Test-HotkeyBlocked([int]$Mods, [int]$Vk) {
    if (($Mods -band 8) -and -not ($Mods -band 3)) { return $true }                                   # Win + key (Win + L, Win + D...)
    if (($Mods -eq 0 -or $Mods -eq 4) -and $Vk -in 0x21, 0x22, 0x23, 0x24, 0x2D) { return $true }      # Home / End / PageUp / PageDown / Insert
    if ($Mods -eq 4 -and (($Vk -ge 0x30 -and $Vk -le 0x39) -or ($Vk -ge 0x41 -and $Vk -le 0x5A) -or ($Vk -ge 0x60 -and $Vk -le 0x69))) { return $true }   # typing capitals
    if ($Mods -eq 2 -and (($Vk -ge 0x41 -and $Vk -le 0x5A -and 'ACFNOPSTVWXYZ'.IndexOf([char]$Vk) -ge 0) -or $Vk -eq 0x2D -or $Vk -eq 0x73)) { return $true }   # Ctrl + C / V..., Ctrl + F4
    if ($Mods -eq 1 -and $Vk -eq 0x73) { return $true }                                               # Alt + F4
    return $false
}

# "Ctrl + Shift + K" -> { Mods, Vk, Text } (Text = canonical form), $null if invalid.
# Keys: A-Z, 0-9, F1-F24, Num 0-9, Insert, Home, End, PageUp, PageDown. Letters, digits and numpad keys need a modifier.
# Test-HotkeyBlocked combos are invalid too (so a stored or imported one is never registered).
# Pure function of the text: answers are kept (the Settings page asked ~1600 times per build). Callers only read the result.
$script:BindingSpecMemo = New-Object 'Collections.Generic.Dictionary[string,object]'
function ConvertTo-BindingSpec([string]$Text) {
    if (-not $Text -or $Text.Length -gt 60) { return $null }
    $r = $null
    if ($script:BindingSpecMemo.TryGetValue($Text, [ref]$r)) { return $r }
    $r = ConvertTo-BindingSpecRaw $Text
    if ($script:BindingSpecMemo.Count -ge 512) { $script:BindingSpecMemo.Clear() }
    $script:BindingSpecMemo[$Text] = $r
    return $r
}
function ConvertTo-BindingSpecRaw([string]$Text) {
    if (-not $Text -or $Text.Length -gt 60) { return $null }
    $mods = 0; $vk = 0; $name = ''; $bare = $false; $count = 0
    foreach ($part in ($Text -split '\+')) {
        $p = ($part.Trim() -replace '\s+', ' ')
        if (-not $p) { return $null }
        $bit = 0
        switch -regex ($p) {
            '^(?i)(ctrl|control)$' { $bit = 2 }
            '^(?i)alt$' { $bit = 1 }
            '^(?i)(shift|maj)$' { $bit = 4 }
            '^(?i)win$' { $bit = 8 }
        }
        if ($bit) { if ($mods -band $bit) { return $null }; $mods = $mods -bor $bit; continue }
        $count++
        if ($count -gt 1) { return $null }
        if ($p -match '^[A-Za-z]$') { $vk = [int][char]$p.ToUpper(); $name = $p.ToUpper() }
        elseif ($p -match '^[0-9]$') { $vk = 0x30 + [int]$p; $name = $p }
        elseif ($p -match '^(?i)F(\d{1,2})$' -and [int]$Matches[1] -ge 1 -and [int]$Matches[1] -le 24) { $vk = 0x6F + [int]$Matches[1]; $name = "F$([int]$Matches[1])"; $bare = $true }
        elseif ($p -match '^(?i)num(?:pad)? ?([0-9])$') { $vk = 0x60 + [int]$Matches[1]; $name = "Num $($Matches[1])" }   # i18n-ok (stored key name)
        elseif ($p -match '^(?i)(insert|ins)$') { $vk = 0x2D; $name = 'Insert'; $bare = $true }   # i18n-ok
        elseif ($p -match '^(?i)home$') { $vk = 0x24; $name = 'Home'; $bare = $true }   # i18n-ok
        elseif ($p -match '^(?i)end$') { $vk = 0x23; $name = 'End'; $bare = $true }   # i18n-ok
        elseif ($p -match '^(?i)(pageup|page up|pgup)$') { $vk = 0x21; $name = 'PageUp'; $bare = $true }
        elseif ($p -match '^(?i)(pagedown|page down|pgdn)$') { $vk = 0x22; $name = 'PageDown'; $bare = $true }
        else { return $null }
    }
    if ($vk -eq 0 -or ($mods -eq 0 -and -not $bare)) { return $null }
    if (Test-HotkeyBlocked $mods $vk) { return $null }
    $parts = @()
    if ($mods -band 2) { $parts += 'Ctrl' }; if ($mods -band 1) { $parts += 'Alt' }; if ($mods -band 4) { $parts += 'Shift' }; if ($mods -band 8) { $parts += 'Win' }   # i18n-ok (stored form; shown with Format-HotkeyLabel)
    $parts += $name
    [pscustomobject]@{ Mods = $mods; Vk = $vk; Text = ($parts -join ' + ') }
}

# ---------- Model ----------
# The object it last returned is still settings.hotkeys = already clean: given back as it is (Get-HotkeyBinding asks for
# every key, ~5 ms a call). Writers either replace settings.hotkeys (import, tests) or set one clean value on this object.
$script:HotkeySettingsObj = $null
function Get-HotkeySettings {
    $s = $script:Store.settings
    $cur = if ($s.PSObject.Properties['hotkeys']) { $s.hotkeys } else { $null }
    if ($null -ne $cur -and [object]::ReferenceEquals($cur, $script:HotkeySettingsObj)) { return $cur }
    $o = [ordered]@{}
    foreach ($k in $script:ModuleHotkeyKeys) {
        $v = $null
        if ($null -ne $cur -and $cur -isnot [string] -and $cur -isnot [ValueType]) {
            if ($cur -is [Collections.IDictionary]) { if ($cur.Contains($k)) { $v = $cur[$k] } } elseif ($cur.PSObject.Properties[$k]) { $v = $cur.$k }
        }
        $spec = if ($v -is [string]) { ConvertTo-BindingSpec $v } else { $null }
        $o[$k] = if ($spec) { $spec.Text } else { '' }
    }
    $obj = [pscustomobject]$o
    if ($s.PSObject.Properties['hotkeys']) { $s.hotkeys = $obj } else { $s | Add-Member -NotePropertyName hotkeys -NotePropertyValue $obj -Force }
    $script:HotkeySettingsObj = $obj
    return $obj
}

function Get-HotkeyBinding([string]$Key) {
    $s = $script:Store.settings
    switch ($Key) {
        'screen' { if ($s.hotkeyEnabled) { $sp = ConvertTo-BindingSpec ([string]$s.hotkey); if ($sp) { return $sp.Text } }; return '' }
        'quick' { if ($s.quickMenu) { $sp = ConvertTo-BindingSpec ([string]$s.quickMenuKey); if ($sp) { return $sp.Text } }; return '' }
        default { return [string](Get-HotkeySettings).$Key }
    }
}

# Stores a binding ('' = none) and saves. Does not register anything. A blocked / unreadable combo, or one another binding
# uses, changes nothing.
function Set-HotkeyBinding([string]$Key, [string]$Text) {
    $s = $script:Store.settings
    $sp = if ($Text) { ConvertTo-BindingSpec $Text } else { $null }
    if ($Text -and (-not $sp -or (Find-HotkeyConflict $Key $sp.Text))) { return }
    $t = if ($sp) { $sp.Text } else { '' }
    switch ($Key) {
        'screen' { if ($t) { $s.hotkey = $t; $s.hotkeyEnabled = $true } else { $s.hotkeyEnabled = $false } }
        'quick' { if ($t) { $s.quickMenuKey = $t; $s.quickMenu = $true } else { $s.quickMenu = $false } }
        default { $h = Get-HotkeySettings; $h.$Key = $t }
    }
    Save-Store
}

# Name of what already uses this combo (another binding or a macro), else $null.
function Find-HotkeyConflict([string]$Key, [string]$Text) {
    $sp = ConvertTo-BindingSpec $Text
    if (-not $sp) { return $null }
    foreach ($k in $script:HotkeyDefs.Keys) {
        if ($k -eq $Key) { continue }
        if (-not (Test-HotkeyInProduct $k)) { continue }   # a hidden / unused module never registers its key: it blocks nothing and is not named
        $o = ConvertTo-BindingSpec (Get-HotkeyBinding $k)
        if ($o -and $o.Mods -eq $sp.Mods -and $o.Vk -eq $sp.Vk) { return (Get-HotkeyName $k) }
    }
    if ($script:Store.settings.macrosEnabled -and (Test-Path Function:\Get-Macros)) {
        foreach ($m in @(Get-Macros)) {
            if (-not $m.enabled) { continue }
            $ms = ConvertTo-MacroSpec $m.trigger
            if ($ms -and $ms.Mods -eq $sp.Mods -and $ms.Vk -eq $sp.Vk) { return (Tx 'macro ''{0}''' $m.name) }
        }
    }
    return $null
}

# V1 shows no box for the first version's Activate key (settings.hotkey / hotkeyEnabled): still switched on (older or imported
# data) it was registered with nothing to see or clear. It moves to the Activate shortcut when that one is empty and the combo
# is free, and the old one goes off either way. Called by Update-HotkeyRegistration (start, key capture, backup import).
function Move-LegacyActivateKey {
    $s = $script:Store.settings
    if (-not $s.hotkeyEnabled -or -not (Test-Path Function:\Test-FullProduct) -or (Test-FullProduct)) { return }
    $sp = ConvertTo-BindingSpec ([string]$s.hotkey)
    $s.hotkeyEnabled = $false
    if ($sp -and -not (Get-HotkeyBinding 'tryhard') -and -not (Find-HotkeyConflict 'tryhard' $sp.Text)) { (Get-HotkeySettings).tryhard = $sp.Text }
    Save-Store
}

# ---------- Registration ----------
# (Re)registers the module hotkeys. Returns the labels that Windows refused (key held by another program).
# Which hotkeys belong to the product right now (hidden features keep their binding but never register / show).
function Test-HotkeyInProduct([string]$Key) {
    if (-not (Test-Path Function:\Test-Feature)) { return $true }
    switch ($Key) {
        'crosshair' { return (Test-Feature 'crosshair') }
        'session'   { return (Test-Feature 'session') }
        { $_ -eq 'overlays' -or $script:OverHotkeyKinds.ContainsKey($_) } { return (Test-Feature 'overlays') }
        { $script:DecorHotkeyIds.ContainsKey($_) } { return (Test-Feature 'decor') }
        { $script:MicHotkeyDefs.Contains($_) } { return ((Test-Feature 'mic') -and (Test-Path Function:\Get-MicConfig) -and [bool](Get-MicConfig).on) }
        { $script:NpHotkeyDefs.Contains($_) } { return ((Test-Feature 'nowplaying') -and (Test-Path Function:\Get-NowPlayingConfig) -and [bool](Get-NowPlayingConfig).on) }
        { $script:VolumeHotkeyDefs.Contains($_) } { return ((Test-Feature 'appvolume') -and (Test-Path Function:\Get-AppVolumeConfig) -and [bool](Get-AppVolumeConfig).on) }
        { $script:CaptureHotkeyDefs.Contains($_) } { $id = $script:CaptureHotkeyModules[$_]; return ((Test-Feature $id) -and (Test-Path Function:\Get-CaptureConfig) -and [bool](Get-CaptureConfig $id).on) }
        'perf'      { return (Test-Feature 'stats') }   # the Stats overlay key (hidden with Stats in V1, src\core\Paths.ps1)
        'screen'    { return (Test-FullProduct) }
        default     { return $true }
    }
}
function Update-ModuleHotkeys {
    if ($script:Headless) { return @() }   # -Shots / tests: never register global hotkeys
    $failed = New-Object Collections.Generic.List[string]
    foreach ($k in $script:ModuleHotkeyKeys) {
        try {
            $h = $script:HK[$k]
            if ($h) { $h.Unregister() }
            if (-not (Test-HotkeyInProduct $k)) { continue }
            $sp = ConvertTo-BindingSpec (Get-HotkeyBinding $k)
            if (-not $sp) { continue }
            if (-not $h) {
                $h = New-Object Hotkey; $h.Tag = $k
                $h.Add_Pressed({ Invoke-ModuleHotkey ([string]$this.Tag) })
                $script:HK[$k] = $h
            }
            if (-not $h.Register($sp.Mods, $sp.Vk)) { $failed.Add("$(Get-HotkeyName $k) ($(Format-HotkeyLabel $sp.Text))") }
        } catch { $failed.Add((Get-HotkeyName $k)); Write-Log WARN "Hotkey $k : $($_.Exception.Message)" }
    }
    return , $failed.ToArray()
}

# Everything that holds a global key, released while the user types a new combo.
function Suspend-AppHotkeys {
    $script:HKSuspended = $true
    try {
        foreach ($h in @($script:HK.Values)) { if ($h) { $h.Unregister() } }
        if ($script:UI.Hotkey) { $script:UI.Hotkey.Unregister() }
        if ($script:QM -and $script:QM.Opener) { $script:QM.Opener.Unregister() }
        if ($script:Store.settings.macrosEnabled -and (Test-Path Function:\Stop-Macros)) { Stop-Macros }
    } catch { Write-Log WARN "Suspend hotkeys: $($_.Exception.Message)" }
}

# Re-registers everything. Returns the labels that failed.
function Resume-AppHotkeys {
    $failed = New-Object Collections.Generic.List[string]
    try {
        if (-not (Update-HotkeyRegistration)) { $failed.Add("$(Get-HotkeyName 'screen') ($(Format-HotkeyLabel (Get-HotkeyBinding 'screen')))") }   # i18n-ok
        if (-not (Update-QuickMenuHotkey)) { $failed.Add("$(Get-HotkeyName 'quick') ($(Format-HotkeyLabel (Get-HotkeyBinding 'quick')))") }   # i18n-ok
        foreach ($f in (Update-ModuleHotkeys)) { $failed.Add($f) }
        if ($script:Store.settings.macrosEnabled -and (Test-Path Function:\Start-Macros)) { $null = Start-Macros; if (Test-Path Function:\Update-MacroStatus) { Update-MacroStatus } }
    } catch { Write-Log WARN "Resume hotkeys: $($_.Exception.Message)" }
    return , $failed.ToArray()
}

function Initialize-ModuleHotkeys {
    $f = Update-ModuleHotkeys
    if ($f.Count) { Show-Toast (Tx 'Shortcut already used by another program: {0}' ($f -join ', ')) 2 }
}

function Stop-ModuleHotkeys {
    foreach ($h in @($script:HK.Values)) { try { $h.Dispose() } catch { } }
    $script:HK = @{}
    if ($script:Osd -and -not $script:Osd.IsDisposed) { try { $script:Osd.Close() } catch { } }
}

# ---------- Module switches (hotkeys and quick menu) ----------
# Notice card at the top of the screen (src\ui\QuickMenu.cs QuickOsd): small icon, title, 'On' / 'Off'. Headless (-Shots,
# tests): the card is only prepared, never shown on the real screen ($script:OsdLast = what would show).
function Show-ModuleOsd([string]$Title, [bool]$On, [string]$State = '', [string]$Icon = '') {
    try {
        if (-not $State) { $State = if ($On) { Tx 'On' } else { Tx 'Off' } }
        $script:OsdLast = "$Title|$State"
        if ((Test-Path Function:\Test-SafetyBlocked) -and (Test-SafetyBlocked 'otherOverlays')) { return }   # Game safety: no notice window over the game
        if (-not $script:Osd -or $script:Osd.IsDisposed) { $script:Osd = New-Object QuickOsd; if (-not $script:Headless) { Protect-OverlayWindow $script:Osd } }
        if (-not $Icon) { $Icon = [QuickOsd]::IconFor($Title) }
        $tone = if ($On) { 1 } else { 0 }
        if ($script:Headless) { $script:Osd.Prepare($Icon, $Title, $State, $tone); return }
        $script:Osd.Notify($Icon, $Title, $State, $tone)
    } catch { }
}

# Streamer mode: hide our own overlay windows from capture when that feature exists.
function Protect-OverlayWindow($Form) {
    try { if ('CaptureGuard' -as [type]) { [void]$Form.Handle; [CaptureGuard]::Guard($Form) } } catch { }
}

function Switch-CrosshairModule {
    $on = -not (Test-CrosshairShown)
    if ($on -and (Test-Path Function:\Deny-IfBlocked) -and (Deny-IfBlocked 'crosshair')) { return $false }
    $script:Cur.mCross = $on
    if ($on) { Show-Crosshair } else { Hide-Crosshair }
    Save-Working
    Sync-ModuleSwitches
    return $on
}

function Switch-OverlaysModule {
    if (-not (Test-InputOverlaysShown) -and (Test-Path Function:\Deny-IfBlocked) -and (Deny-IfBlocked 'inputOverlay')) { return $false }
    Switch-InputOverlays
    if (Test-InputOverlaysShown) { $script:Cur.mOver = $true; Save-Working }
    if (Test-Path Function:\Sync-OverlaysUi) { Sync-OverlaysUi }
    return (Test-InputOverlaysShown)
}

function Switch-PerfModule {
    $on = -not (Get-PerfMonitorOn)
    if ($on -and (Test-Path Function:\Deny-IfBlocked) -and (Deny-IfBlocked 'otherOverlays')) { return $false }
    Set-PerfMonitorOn $on
    return $on
}

function Switch-TryhardMode {
    if ($script:Busy -or (Test-ToggleTooSoon)) { return [bool]$script:Store.state.active }
    if ($script:Store.state.active) { Invoke-UiDeactivate -Quiet; return [bool]$script:Store.state.active }
    # from the game (quick menu, hotkey): the selected preset's parts are applied. All three switched off = the ones it changes.
    $script:TryhardNothing = $false
    if (-not (Test-CurPartsOn)) {
        if (-not (Set-CurPartsFromPreset)) { $script:TryhardNothing = $true; return $false }
        Save-Working
        if (Test-Path Function:\Sync-UiFromProfile) { Sync-UiFromProfile }
    }
    Invoke-UiActivate -Quiet
    return [bool]$script:Store.state.active
}

# 'Keyboard overlay', 'ZQSD overlay', '<custom name> overlay': one sentence per built-in kind (French gender).
function Get-OverlayOsdTitle([string]$Kind) {
    switch ($Kind) {
        'kb' { return (Tx 'Keyboard overlay') }
        'mouse' { return (Tx 'Mouse overlay') }
        'pad' { return (Tx 'Controller overlay') }
    }
    return (Tx '{0} overlay' (Get-OverTitle $Kind (Get-OverLayout)))
}

function Invoke-ModuleHotkey([string]$Key) {
    try {
        if ($script:Busy) { return }
        switch ($Key) {
            'tryhard' {
                $on = Switch-TryhardMode
                # the card says where the app is now; a press that did nothing says why
                $state = if ($on) { Tx 'Active' } elseif ($script:TryhardNothing) { Tx 'Nothing to apply. Turn on a part first.' } else { Tx 'Normal' }
                Show-ModuleOsd 'FastConfig' $on $state 'screen'
            }
            'crosshair' { $on = Switch-CrosshairModule; Show-ModuleOsd (Tx 'Crosshair') $on '' 'crosshair' }
            'overlays' { $on = Switch-OverlaysModule; Show-ModuleOsd (Tx 'On-screen keys') $on '' 'overlays' }
            'perf' { $on = Switch-PerfModule; Show-ModuleOsd (Tx 'Stats') $on '' 'stats' }
            'session' { $on = Switch-SessionOverlay; Show-ModuleOsd (Tx 'Session overlay') $on '' 'stats' }
            { $script:OverHotkeyKinds.ContainsKey($_) } { $kd = $script:OverHotkeyKinds[$Key]; $on = Switch-OverlayKind $kd; Show-ModuleOsd (Get-OverlayOsdTitle $kd) $on '' 'overlays' }
            { $script:MicHotkeyDefs.Contains($_) } { Invoke-MicHotkey $Key }
            'clipSave' { [void](Save-Clip) }
            'recToggle' { [void](Switch-Recording) }
            'shot' { [void](Save-Screenshot) }
            { $script:VolumeHotkeyDefs.Contains($_) } { $r = Invoke-AppVolumeKey $Key; Show-ModuleOsd $r.Title $r.Ok $r.State 'appvolume' }
            { $script:NpHotkeyDefs.Contains($_) } { Invoke-NowPlayingHotkey $Key }
            { $script:DecorHotkeyIds.ContainsKey($_) } { $r = Switch-DecorItem $script:DecorHotkeyIds[$Key]; if ($r) { Show-ModuleOsd $r.Name $r.On '' 'decor' } }
        }
        if (Test-Path Function:\Sync-QuickMenuStates) { Sync-QuickMenuStates }
        Update-Ui
    } catch { Write-Log ERROR "Hotkey $Key : $($_.Exception.Message)" }
}

# ---------- Settings card ----------
function Build-HotkeysCard($Card) {
    $u = $script:UI
    Add-Caption $Card (Tx 'Shortcuts') 20 16 200 | Out-Null
    $y = 46; $bx = $Card.Width - 22 - 170
    foreach ($k in $script:HotkeyDefs.Keys) {
        if (-not (Test-HotkeyInProduct $k) -or (-not (Test-FullProduct) -and @('overlays', 'perf') -contains $k)) { continue }
        if ($script:OverHotkeyKinds.ContainsKey($k) -or $script:DecorHotkeyIds.ContainsKey($k) -or $script:NpHotkeyDefs.Contains($k) -or $script:MicHotkeyDefs.Contains($k) -or $script:CaptureHotkeyDefs.Contains($k) -or $script:VolumeHotkeyDefs.Contains($k)) { continue }   # set on the Overlays / Decor page
        $hl = Add-Text $Card (Get-HotkeyName $k) 22 $y ($bx - 30) 30 9.5 'Text'; $hl.TextAlign = 'MiddleLeft'
        $b = New-Object HotkeyBox; $b.SetBounds($bx, $y, 170, 30); $b.Tag = $k
        $b.Add_Committed({ Set-HotkeyFromBox $this })
        $b.Add_CaptureChanged({ if ($this.Capturing) { Suspend-AppHotkeys } else { Complete-HotkeyCapture } })
        $Card.Controls.Add($b)
        $u["HkBox_$k"] = $b
        $y += 40
    }
    [void](Add-Text $Card (Tx 'Click a box, then press the keys. Backspace clears.') 22 ($y + 6) ($Card.Width - 44) 18 8.5 'Muted')
}

function Sync-HotkeysCard {
    foreach ($k in $script:HotkeyDefs.Keys) { $b = $script:UI["HkBox_$k"]; if ($b) { $b.Value = Get-HotkeyBinding $k } }
    if ($script:UI.SkCard -and (Test-Path Function:\Sync-ShortcutsList)) { Sync-ShortcutsList }
}

# ---------- Settings > Shortcuts (v1) ----------
# Edited here: Activate / Back to normal, Quick menu, Crosshair on / off, all input overlays on / off. Every other hotkey (overlay tiles,
# Decor items, Now playing, Microphone) is set on its own page: it is listed here, grouped by module, and a click opens that page on
# that item. A combo that two modules use at once is marked "Conflict" (only modules in use count, like Find-HotkeyConflict).
$script:ShortcutEdit = [ordered]@{ tryhard = 'Activate / Back to normal'; quick = 'Quick menu'; crosshair = 'Crosshair on / off'; overlays = 'On-screen keys on / off' }   # i18n: keys
$script:ShortcutGroups = @(
    @{ Title = 'On-screen keys'; Page = 'Overlays'; Keys = @('ovKb', 'ovWasd', 'ovMouse', 'ovPad', 'ovC1', 'ovC2', 'ovC3', 'ovC4', 'ovC5', 'ovC6') }   # i18n-ok (titles shown with Tx; entries in common.json)
    @{ Title = 'Decor'; Page = 'Decor'; Keys = @(1..12 | ForEach-Object { "ovD$_" }) }   # i18n-ok
    @{ Title = 'Now playing'; Page = 'NowPlaying'; Keys = @('npToggle', 'npPlay', 'npNext', 'npPrev') }   # i18n-ok
    @{ Title = 'Microphone'; Page = 'Mic'; Keys = @('micToggle') }   # i18n-ok
    @{ Title = 'Clips'; Page = 'Clips'; Keys = @('clipSave') }   # i18n-ok
    @{ Title = 'Screen recording'; Page = 'Recording'; Keys = @('recToggle') }   # i18n-ok
    @{ Title = 'Screenshot'; Page = 'Screenshot'; Keys = @('shot') }   # i18n-ok
    @{ Title = 'App volume'; Page = 'AppVolume'; Keys = @('volDown', 'volUp', 'volMute') }   # i18n-ok
)

# Test-HotkeyInProduct for every key, asked once per group of keys that share the answer (all overlay keys, all Decor
# keys...): one Settings refresh asked it ~120 times, each a module lookup.
function Get-HotkeyProductMap {
    $m = @{}; $cat = @{}
    foreach ($k in $script:HotkeyDefs.Keys) {
        $c = if ($k -eq 'crosshair' -or $k -eq 'session') { $k }
             elseif ($k -eq 'overlays' -or $script:OverHotkeyKinds.ContainsKey($k)) { '#overlays' }
             elseif ($script:DecorHotkeyIds.ContainsKey($k)) { '#decor' }
             elseif ($script:MicHotkeyDefs.Contains($k)) { '#mic' }
             elseif ($script:NpHotkeyDefs.Contains($k)) { '#np' }
             else { $k }
        if (-not $cat.ContainsKey($c)) { $cat[$c] = [bool](Test-HotkeyInProduct $k) }
        $m[$k] = $cat[$c]
    }
    return $m
}

# Keys that hold a combo another key in use also holds.
function Get-ShortcutConflicts($InProduct = $null) {
    if ($null -eq $InProduct) { $InProduct = Get-HotkeyProductMap }
    $by = @{}
    foreach ($k in $script:HotkeyDefs.Keys) {
        if (-not $InProduct[$k]) { continue }
        $sp = ConvertTo-BindingSpec (Get-HotkeyBinding $k); if (-not $sp) { continue }
        $id = "$($sp.Mods):$($sp.Vk)"; if (-not $by.ContainsKey($id)) { $by[$id] = New-Object Collections.Generic.List[string] }; $by[$id].Add($k)
    }
    $out = @{}
    foreach ($l in $by.Values) { if ($l.Count -gt 1) { foreach ($k in $l) { $out[$k] = $true } } }
    return $out
}

function Build-ShortcutsCard($Card) {
    $u = $script:UI
    [void](Add-Caption $Card (Tx 'Shortcuts') 22 14 200)
    $y = 40; $bx = $Card.Width - 22 - 170
    foreach ($k in $script:ShortcutEdit.Keys) {
        if (-not (Test-HotkeyInProduct $k)) { continue }
        $hl = Add-Text $Card (Tx $script:ShortcutEdit[$k]) 22 $y ($bx - 120) 30 10 'Text'; $hl.TextAlign = 'MiddleLeft'
        $cf = Add-Text $Card (Tx 'Conflict') ($bx - 100) $y 92 30 9 'Bad'; $cf.TextAlign = 'MiddleRight'; $cf.ForeColor = [Th]::Bad; $cf.Visible = $false
        $b = New-Object HotkeyBox; $b.SetBounds($bx, $y, 170, 30); $b.Tag = $k
        $b.Add_Committed({ Set-HotkeyFromBox $this })
        $b.Add_CaptureChanged({ if ($this.Capturing) { Suspend-AppHotkeys } else { Complete-HotkeyCapture } })
        $Card.Controls.Add($b)
        $u["HkBox_$k"] = $b; $u["HkConf_$k"] = $cf
        $y += 40
    }
    $u.SkBaseY = $y; $u.SkCard = $Card; $u.SkDyn = New-Object Collections.ArrayList
    Sync-ShortcutsList
}

# The read-only part (hotkeys set on module pages), the note and the card height; also the conflict marks of the edited rows.
function Sync-ShortcutsList {
    $u = $script:UI; $card = $u.SkCard; if (-not $card -or $card.IsDisposed) { return }
    $inp = Get-HotkeyProductMap
    $conf = Get-ShortcutConflicts $inp
    foreach ($k in @($script:ShortcutEdit.Keys)) { $cf = $u["HkConf_$k"]; if ($cf) { $cf.Visible = [bool]$conf[$k] } }
    # the rows (and their conflict marks) as text: the list is only rebuilt when it would look different (it took ~0.5 s
    # and ran on every Settings show, and twice on the first build)
    $want = New-Object Collections.Generic.List[object]; $sig = New-Object Text.StringBuilder
    [void]$sig.Append($card.Width).Append('|').Append($u.SkBaseY)
    foreach ($g in $script:ShortcutGroups) {
        $rows = @(foreach ($k in $g.Keys) { if ($inp[$k]) { $b = [string](Get-HotkeyBinding $k); if ($b) { $k } } })
        $want.Add(@($g, $rows))
        foreach ($k in $rows) { [void]$sig.Append('|').Append($k).Append('=').Append([string](Get-HotkeyBinding $k)).Append($(if ($conf[$k]) { '!' } else { '' })) }
    }
    $sig = $sig.ToString()
    if ($u.SkDyn.Count -and $u.SkSig -ceq $sig) { return }
    $u.SkSig = $sig
    foreach ($c in @($u.SkDyn)) { try { $card.Controls.Remove($c); $c.Dispose() } catch { } }
    $u.SkDyn.Clear()
    $y = [int]$u.SkBaseY; $bx = $card.Width - 22 - 170
    foreach ($w in $want) {
        $g = $w[0]; $rows = @($w[1])
        if (-not $rows.Count) { continue }
        [void]$u.SkDyn.Add((Add-Divider $card 22 ($y + 2) ($card.Width - 44)))
        $cap = Add-Caption $card (Tx $g.Title) 22 ($y + 12) 300; [void]$u.SkDyn.Add($cap); $y += 34
        foreach ($k in $rows) {
            $nm = [string]$script:HotkeyDefs[$k] -replace ' \(Decor\)$', ''   # in the Decor group a renamed item shows its own name
            if ($nm -ceq [string]$script:HotkeyDefs[$k]) { $nm = Get-HotkeyName $k }
            $lb = Add-Text $card $nm 22 $y ($bx - 120) 28 10 'Text'; $lb.TextAlign = 'MiddleLeft'; $lb.AutoEllipsis = $true
            $vb = Add-Text $card (Format-HotkeyLabel ([string](Get-HotkeyBinding $k))) $bx $y 170 28 9.5 'Muted'; $vb.TextAlign = 'MiddleRight'
            if ($conf[$k]) { $vb.ForeColor = [Th]::Bad; $vb.Text = Tx 'Conflict  {0}' $vb.Text }
            foreach ($c in @($lb, $vb)) { $c.Tag = [string]$k; $c.Cursor = [Windows.Forms.Cursors]::Hand; $c.Add_Click({ Open-ShortcutPlace ([string]$this.Tag) }); [void]$u.SkDyn.Add($c) }
            $y += 28
        }
    }
    $n = Add-Text $card (Tx 'Click a box, then press the keys. Backspace clears.') 22 ($y + 10) ($card.Width - 44) 18 9 'Muted'; [void]$u.SkDyn.Add($n)
    $n2 = Add-Text $card (Tx 'Shortcuts for one overlay, Decor item or the music card are set on their pages. Weapon keys are on Crosshair.') 22 ($y + 30) ($card.Width - 44) 18 9 'Muted'; [void]$u.SkDyn.Add($n2)
    $card.Height = $y + 30 + 18 + 16
    if (Test-Path Function:\Update-SettingsLayout) { Update-SettingsLayout }
}

# A row of the list: the page where that key is set, with the overlay / Decor item / tab it belongs to already selected.
function Open-ShortcutPlace([string]$Key) {
    if ($script:OverHotkeyKinds.ContainsKey($Key)) { Show-Page 'Overlays'; Select-OverKind $script:OverHotkeyKinds[$Key] }
    elseif ($script:DecorHotkeyIds.ContainsKey($Key)) { Show-Page 'Decor'; Select-DecorItem $script:DecorHotkeyIds[$Key] }
    elseif ($script:NpHotkeyDefs.Contains($Key)) {
        $c = Get-NowPlayingConfig; $c.advanced = $true; $script:NpAdvTab = 6   # Advanced > Games and keys
        Show-Page 'NowPlaying'; Sync-NowPlayingPage; Show-NpLevel
    }
    elseif ($script:MicHotkeyDefs.Contains($Key)) { Show-Page 'Mic' }
    elseif ($script:CaptureHotkeyDefs.Contains($Key)) { Show-Page $(switch ($Key) { 'clipSave' { 'Clips' } 'recToggle' { 'Recording' } default { 'Screenshot' } }) }   # i18n-ok (page ids)
    elseif ($script:VolumeHotkeyDefs.Contains($Key)) { Show-Page 'AppVolume' }
}

function Set-HotkeyFromBox($Box) {
    $k = [string]$Box.Tag; $t = [string]$Box.Value
    if ($t) {
        $sp = ConvertTo-BindingSpec $t
        if (-not $sp) { $Box.Value = Get-HotkeyBinding $k; $Box.ShowError((Tx 'That combo can''t be used')); return }
        $c = Find-HotkeyConflict $k $sp.Text
        if ($c) { $Box.Value = Get-HotkeyBinding $k; $Box.ShowError((Tx 'Used by {0}' $c)); Show-Toast (Tx '{0} is already used by {1}' (Format-HotkeyLabel $sp.Text) $c) 2; return }
        $t = $sp.Text
    }
    Set-HotkeyBinding $k $t
    $Box.Value = Get-HotkeyBinding $k
    if ($t) { $fn = Get-HotkeyFortniteNote $t; if ($fn) { Show-Toast $fn 4 } }   # kept, but the player is told
    # a Decor item's note names its hotkey: refresh it here, whatever called (box Committed, tests, a future caller)
    if ($script:DecorHotkeyIds.ContainsKey($k) -and (Test-Path Function:\Sync-DecorShowNote)) { Sync-DecorShowNote }
    $script:HKPending = $k
    if (-not $script:HKSuspended) { Complete-HotkeyCapture }    # cleared with the x button: no capture to end
}

# The combo is also a key (or holds a modifier) of the player's own Fortnite bindings: a warning text, else ''.
function Get-HotkeyFortniteNote([string]$Text) {
    if (-not (Test-Path Function:\Find-FortniteKeyClash)) { return '' }
    $sp = ConvertTo-BindingSpec $Text; if (-not $sp) { return '' }
    $hit = @(); try { $hit = @(Find-FortniteKeyClash $sp) } catch { }
    if ($hit.Count -eq 0) { return '' }
    return (Tx 'In Fortnite, {0} is also used by: {1}. Pick another key if it gets in the way.' (Format-HotkeyLabel $sp.Text) ((@($hit) | Select-Object -First 4) -join ', '))
}
function Complete-HotkeyCapture {
    $script:HKSuspended = $false
    $f = Resume-AppHotkeys
    $k = $script:HKPending; $script:HKPending = ''
    if ($k) {
        $label = Get-HotkeyName $k; $t = Get-HotkeyBinding $k; $shown = Format-HotkeyLabel $t
        $mine = @($f | Where-Object { $_ -ceq "$label ($shown)" -or $_ -ceq $label })   # exact: "Decor 1" is not blamed for "Decor 10"
        if ($mine.Count) { Show-Toast (Tx '{0} could not be registered: another program already uses it' $shown) 2; $b = $script:UI["HkBox_$k"]; if ($b) { $b.ShowError((Tx 'Taken by another program')) } }
        elseif ($t) { Show-Toast (Tx '{0} : {1}' $label $shown) 1 }
        elseif ($k -eq 'quick') { Show-Toast (Tx 'Quick menu off: it has no key') 0 }   # clearing its key switches it off
        else { Show-Toast (Tx '{0} : no shortcut' $label) 0 }
    } elseif ($f.Count) { Show-Toast (Tx 'Shortcut already used by another program: {0}' ($f -join ', ')) 2 }
    if ($script:UI.SkCard -and (Test-Path Function:\Sync-ShortcutsList)) { Sync-ShortcutsList }
    Update-Ui
}
