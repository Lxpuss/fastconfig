# PC boost, split into one module per tweak (0.9.2). Before, "PC boost" was ONE Home row / Library card bundling a dozen
# changes. Now every change is its own module: its own Library card, Home row, page, switch and plain-English explanation.
#
# The engine is UNCHANGED (src\core\Boost.ps1, Performance.ps1, Optimize.ps1): each tweak is still saved before it is changed
# and restored on Back to normal, on quit and after a crash. A module's switch ("Active") is the tweak's own setting
# (boostCpuMin, perfPower, optDns...), so the old setting keys stay valid and the old PC boost panel (Presets > Boost) shows the
# same state. Armed means: FastConfig applies it while you play (Activate / Tryhard mode) and undoes it afterwards.
#
#   Test-BoostModuleOn $id        armed (the setting is on)
#   Set-BoostModuleOn $id $on     arm / disarm; the live session follows at once. Returns the Set-ModuleActive result
#   Test-PcBoostAny               at least one PC boost module is armed (starts the play session, src\core\Performance.ps1)
#   Invoke-BoostModulesMigration  0.9.0 / 0.9.1 -> 0.9.2: the old PC boost switches become module choices (idempotent)
#
# Page: src\app\BoostModulePage.ps1 (one generic page, one Build-...Page per module).

$script:BoostModuleGroup = 'PC boost'   # i18n-ok (id)
$script:BoostModuleDefs = [ordered]@{}
$script:BoostModuleDefs['power'] = @{ Key = 'perfPower'; Page = 'BoostPower'; Admin = $false
    Title = 'High performance power plan'   # i18n: keys
    Desc = 'Switches Windows to the High performance power plan while you play.'   # i18n: keys
    Changes = 'The active Windows power plan, for the session only. Nothing is edited inside the plans.'   # i18n: keys
    Back = 'Back to normal switches the plan you had back on. It also comes back after a crash or a restart.'   # i18n: keys
    Risk = 'Low. The PC may run warmer and use more power (a laptop drains faster) while it is on.'   # i18n: keys
    Why = 'Power saving plans slow the processor down in a game; this one keeps it at full speed.' }   # i18n: keys
$script:BoostModuleDefs['cpuclocks'] = @{ Key = 'boostCpuMin'; Page = 'BoostCpuClocks'; Admin = $false
    Title = 'Keep CPU clocks up'   # i18n: keys
    Desc = 'Stops the processor from slowing down while you play.'   # i18n: keys
    Changes = 'One value of the active power plan (minimum processor state, mains power): set to 100 %.'   # i18n: keys
    Back = 'The value you had is saved first and put back on Back to normal, on quit and after a crash.'   # i18n: keys
    Risk = 'Low. A little more heat and power use while playing. Nothing is left changed.'   # i18n: keys
    Why = 'A CPU that clocks down between frames causes stutter; this keeps it ready.' }   # i18n: keys
$script:BoostModuleDefs['cpucores'] = @{ Key = 'boostCores'; Page = 'BoostCpuCores'; Admin = $false
    Title = 'Wake all CPU cores'   # i18n: keys
    Desc = 'Keeps every CPU core awake while you play.'   # i18n: keys
    Changes = 'One value of the active power plan (core parking, mains power): set so no core is put to sleep.'   # i18n: keys
    Back = 'The value you had is saved first and put back on Back to normal, on quit and after a crash.'   # i18n: keys
    Risk = 'Low. Slightly higher idle power use while playing.'   # i18n: keys
    Why = 'Waking a sleeping core takes time; keeping them awake avoids small hitches.' }   # i18n: keys
$script:BoostModuleDefs['usbpower'] = @{ Key = 'boostUsb'; Page = 'BoostUsbPower'; Admin = $false
    Title = 'USB power saving off'   # i18n: keys
    Desc = 'Stops Windows from putting USB devices to sleep while you play.'   # i18n: keys
    Changes = 'One value of the active power plan (USB selective suspend, mains power): turned off.'   # i18n: keys
    Back = 'The value you had is saved first and put back on Back to normal, on quit and after a crash.'   # i18n: keys
    Risk = 'Low. USB devices stay powered, which uses a little more power.'   # i18n: keys
    Why = 'A sleeping mouse, keyboard or headset can lag or drop for a moment when it wakes up.' }   # i18n: keys
$script:BoostModuleDefs['mouseaccel'] = @{ Key = 'boostPointer'; Page = 'BoostMouseAccel'; Admin = $false
    Title = 'No mouse acceleration'   # i18n: keys
    Desc = 'Turns off Windows mouse acceleration while you play.'   # i18n: keys
    Changes = 'The Windows pointer setting "Enhance pointer precision" (your mouse speed slider is not touched).'   # i18n: keys
    Back = 'Your three pointer values are saved first and put back on Back to normal, on quit and after a crash.'   # i18n: keys
    Risk = 'Low. The mouse feels the same at every speed, which may feel different on the desktop at first.'   # i18n: keys
    Why = 'With acceleration the same hand movement gives different aim distances; off is more consistent.' }   # i18n: keys
$script:BoostModuleDefs['gamemode'] = @{ Key = 'boostGameMode'; Page = 'BoostGameMode'; Admin = $false
    Title = 'Game Mode on'   # i18n: keys
    Desc = 'Turns the Windows Game Mode on while you play.'   # i18n: keys
    Changes = 'The Windows Game Mode switch of your user account (registry).'   # i18n: keys
    Back = 'The value you had is saved first and put back on Back to normal, on quit and after a crash.'   # i18n: keys
    Risk = 'Very low. Game Mode is a normal Windows feature.'   # i18n: keys
    Why = 'It asks Windows to favour the game over background work.' }   # i18n: keys
$script:BoostModuleDefs['bgrecording'] = @{ Key = 'boostCapture'; Page = 'BoostBgRecording'; Admin = $false
    Title = 'Background recording off'   # i18n: keys
    Desc = 'Stops the Windows Game Bar from recording in the background while you play.'   # i18n: keys
    Changes = 'The Game Bar "record in the background" switch of your user account (registry).'   # i18n: keys
    Back = 'The value you had is saved first and put back on Back to normal, on quit and after a crash.'   # i18n: keys
    Risk = 'Low. You lose the Game Bar "record the last moments" feature while it is on.'   # i18n: keys
    Why = 'Background recording uses the GPU and disk all the time, even when you never save a clip.' }   # i18n: keys
$script:BoostModuleDefs['winupdate'] = @{ Key = 'boostUpdates'; Page = 'BoostWinUpdate'; Admin = $true
    Title = 'Pause Windows Update'   # i18n: keys
    Desc = 'Pauses Windows Update downloads while you play.'   # i18n: keys
    Changes = 'Stops the Windows Update and Delivery Optimization services, only the ones that were running.'   # i18n: keys
    Back = 'Exactly those services are started again on Back to normal, on quit and after a crash.'   # i18n: keys
    Risk = 'Low. Updates wait until you are done. Needs FastConfig started as administrator.'   # i18n: keys
    Why = 'An update downloading or installing in the middle of a match eats network and disk.' }   # i18n: keys
$script:BoostModuleDefs['searchindex'] = @{ Key = 'boostIndex'; Page = 'BoostSearchIndex'; Admin = $true
    Title = 'Pause search indexing'   # i18n: keys
    Desc = 'Pauses the Windows file search indexer while you play.'   # i18n: keys
    Changes = 'Stops the Windows Search service if it was running.'   # i18n: keys
    Back = 'The service is started again on Back to normal, on quit and after a crash.'   # i18n: keys
    Risk = 'Low. Searching in Windows may be slower or incomplete until it is back. Needs FastConfig started as administrator.'   # i18n: keys
    Why = 'The indexer reads your disk in the background, which can cause stutter.' }   # i18n: keys
$script:BoostModuleDefs['dnd'] = @{ Key = 'perfDnd'; Page = 'BoostDnd'; Admin = $false
    Title = 'Do not disturb'   # i18n: keys
    Desc = 'Hides Windows notification banners while you play.'   # i18n: keys
    Changes = 'The Windows notification banner switch of your user account. Focus Assist is not changed.'   # i18n: keys
    Back = 'The value you had is saved first and put back on Back to normal, on quit and after a crash.'   # i18n: keys
    Risk = 'Very low. You will not see banners (mail, chat) while you play.'   # i18n: keys
    Why = 'A banner popping over the game can steal focus or minimise it.' }   # i18n: keys
$script:BoostModuleDefs['cpupriority'] = @{ Key = 'perfPriority'; Page = 'BoostCpuPriority'; Admin = $false
    Title = 'High CPU priority for the game'   # i18n: keys
    Desc = 'Gives the running game a higher CPU priority.'   # i18n: keys
    Changes = 'The priority of the game process while it runs. Nothing is saved in Windows.'   # i18n: keys
    Back = 'Each process gets its previous priority back on Back to normal or when FastConfig closes. A closed game needs nothing.'   # i18n: keys
    Risk = 'Low. High priority is a normal Windows level, never Real time.'   # i18n: keys
    Why = 'When the PC is busy, the game gets the processor first.' }   # i18n: keys
$script:BoostModuleDefs['fastdns'] = @{ Key = 'optDns'; Page = 'BoostFastDns'; Admin = $true
    Title = 'Fast DNS'   # i18n: keys
    Desc = 'Uses a fast public DNS (Cloudflare, Google or Quad9) while you play.'   # i18n: keys
    Changes = 'The DNS servers of your active network adapters, for the session only.'   # i18n: keys
    Back = 'Your own DNS settings are saved first and put back on Back to normal, on quit and after a crash.'   # i18n: keys
    Risk = 'Low. If the new DNS is slower for you, switch it off. Needs FastConfig started as administrator.'   # i18n: keys
    Why = 'A faster DNS can shorten the time to find a game server and load menus.' }   # i18n: keys
$script:BoostModuleDefs['closeapps'] = @{ Key = 'optKill'; Page = 'BoostCloseApps'; Admin = $false
    Title = 'Close apps while playing'   # i18n: keys
    Desc = 'Closes the background apps you choose while you play.'   # i18n: keys
    Changes = 'Closes only the apps on your list (never Windows or system programs). Unsaved work in them can be lost.'   # i18n: keys
    Back = 'Optionally reopens them on Back to normal (your choice in the list below).'   # i18n: keys
    Risk = 'Medium. An app with unsaved work is closed, so keep only apps you do not mind closing in the list.'   # i18n: keys
    Why = 'Browsers, launchers and updaters use RAM and CPU the game could use.' }   # i18n: keys

foreach ($bid in @($script:BoostModuleDefs.Keys)) {
    $d = $script:BoostModuleDefs[$bid]
    # never a card of its own: one line of a PC boost module (src\core\SplitModules.ps1); Activate still switches it on by this id
    Register-Module $bid -Title $d.Title -Desc $d.Desc -Icon optimization -Group $script:BoostModuleGroup -On $true -Master -PartOf boost
}

function Get-BoostModuleIds { @($script:BoostModuleDefs.Keys) }
function Get-BoostModuleDef([string]$Id) { if ($Id -and $script:BoostModuleDefs.Contains($Id)) { return $script:BoostModuleDefs[$Id] }; return $null }

# Armed = the tweak's own setting is on (DNS: another value than 'auto').
function Test-BoostModuleOn([string]$Id) {
    $d = Get-BoostModuleDef $Id; if (-not $d -or -not $script:Store) { return $false }
    $v = Get-ModProp $script:Store.settings $d.Key
    if ($d.Key -eq 'optDns') { $t = [string]$v; return [bool]($t -and $t.ToLower() -ne 'auto') }
    return [bool](Test-ModTrue $v)
}
function Test-PcBoostAny { foreach ($id in $script:BoostModuleDefs.Keys) { if (Test-BoostModuleOn $id) { return $true } }; return $false }

# Needs admin and FastConfig is not admin: arming is refused (the engine would only report it every tick).
function Test-BoostModuleLocked([string]$Id) {
    $d = Get-BoostModuleDef $Id; if (-not $d -or -not $d.Admin) { return $false }
    if (Test-Path Function:\Test-BoostAdmin) { return (-not (Test-BoostAdmin)) }
    return $false
}

function Set-BoostModuleOn([string]$Id, [bool]$On) {
    $d = Get-BoostModuleDef $Id
    if (-not $d) { return (New-ModuleActiveResult $false $false (Tx 'No switch for this module')) }
    $title = Tx ([string](Get-Module $Id).Title)
    if ($On -and (Test-BoostModuleLocked $Id)) { return (New-ModuleActiveResult $false (Test-BoostModuleOn $Id) (Tx 'Needs FastConfig started as administrator.')) }
    $s = $script:Store.settings
    if ($d.Key -eq 'optDns') {
        $cur = [string](Get-ModProp $s 'optDns')
        if ($On) { $last = [string](Get-ModProp $s 'optDnsLast'); if (@('cloudflare', 'google', 'quad9') -notcontains $last) { $last = 'cloudflare' }; if (-not $cur -or $cur -eq 'auto') { Set-ModProp $s 'optDns' $last } }
        else { if ($cur -and $cur -ne 'auto') { Set-ModProp $s 'optDnsLast' $cur }; Set-ModProp $s 'optDns' 'auto' }
    } else { Set-ModProp $s $d.Key ([bool]$On) }
    Save-Store
    # a play session is on: the change applies / is undone now (the same calls the PC boost panel makes)
    if (-not $script:Headless) {
        try {
            if ((Test-Path Function:\Test-PerfSessionActive) -and (Test-PerfSessionActive)) { [void](Sync-PerfSession) }
            if (Test-Path Function:\Update-BoostNow) { [void](Update-BoostNow) }
        } catch { Write-Log WARN "PC boost module $Id : $($_.Exception.Message)" }
    }
    $act = Test-BoostModuleOn $Id
    return (New-ModuleActiveResult ($act -eq $On) $act $(if ($act) { Tx '{0} on' $title } else { Tx '{0} off' $title }))
}

# Does this preset's module list hold a PC boost module? (settings.presetModules; a preset never saved with a list uses the
# Activate list of the active game.) Replaces the old preset flag mBoost, which stays only for older builds.
function Test-PresetHasBoost($P) {
    if (-not $P -or -not $script:Store) { return $false }
    $n = [string](Get-ModProp $P 'name')
    $e = @(@($script:Store.settings.presetModules) | Where-Object { $_ -and [string]$_.name -eq $n }) | Select-Object -First 1
    $ids = if ($e) { @($e.ids) } elseif (Test-Path Function:\Get-ActivateModuleIds) { @(Get-ActivateModuleIds) } else { @() }
    foreach ($i in $ids) { if ($script:BoostModuleDefs.Contains([string]$i)) { return $true } }
    return $false
}

# The recommended set (what 'PC boost' switched on in 0.9.1) and the Presets > Boost "Use in Activate" switch: adds / removes the
# PC boost modules of ONE preset's list (the loaded preset: also the Activate list of the active game).
$script:BoostRecommendedIds = @('cpuclocks', 'cpucores', 'gamemode', 'bgrecording')
function Set-PresetBoostIncluded($P, [bool]$On) {
    if (-not $P -or -not $script:Store) { return }
    $all = @(Get-BoostModuleIds); $n = [string](Get-ModProp $P 'name'); $s = $script:Store.settings
    $edit = { param($ids) @(@(@($ids) | Where-Object { $_ -is [string] -and $all -notcontains $_ }) + $(if ($On) { $script:BoostRecommendedIds })) | Select-Object -Unique }
    if ($script:Cur -and [string]$script:Cur.name -eq $n -and (Test-Path Function:\Set-ActivateModuleIds)) {
        $gid = if (Test-Path Function:\Get-HomeGameId) { Get-HomeGameId } else { '' }
        Set-ActivateModuleIds @(& $edit @(Get-ActivateModuleIds $gid)) $gid
        if (Test-Path Function:\Save-PresetModules) { Save-PresetModules }
    } else {
        $l = @(@($s.presetModules) | Where-Object { $_ -and [string]$_.name -ne $n })
        $e = @(@($s.presetModules) | Where-Object { $_ -and [string]$_.name -eq $n }) | Select-Object -First 1
        $l += [pscustomobject]@{ name = $n; ids = @(& $edit $(if ($e) { @($e.ids) } else { @(Get-ActivateModuleIds) })) }
        $s.presetModules = @($l)
    }
    Save-Store
    if (Test-Path Function:\Update-HomeRows) { try { Update-HomeRows } catch { } }
}

# ---------- 0.9.0 / 0.9.1 -> 0.9.2 ----------
# One PC boost row (preset flag mBoost + the global switches) became thirteen modules. Each preset that had PC boost keeps
# exactly the parts that were switched on: they join its module list (settings.presetModules); the working preset's list
# (settings.activateModules and the active game's list) too. The old global switches are then cleared, so nothing starts
# running by itself, and kept in settings.boostLegacy. mBoost stays on the presets as a flag older builds understand.
# Idempotent: boostLegacy set = done. Never loses a value.
function Get-BoostLegacyIds([hashtable]$Opt) {
    $map = [ordered]@{ perfPower = 'power'; boostCpuMin = 'cpuclocks'; boostCores = 'cpucores'; boostUsb = 'usbpower'; boostPointer = 'mouseaccel'; boostGameMode = 'gamemode'
        boostCapture = 'bgrecording'; boostUpdates = 'winupdate'; boostIndex = 'searchindex'; perfDnd = 'dnd'; perfPriority = 'cpupriority'; optKill = 'closeapps' }
    $ids = New-Object Collections.Generic.List[string]
    foreach ($k in $map.Keys) { if ($Opt[$k] -eq $true) { $ids.Add($map[$k]) } }
    if ($Opt['optDns'] -and $Opt['optDns'] -ne 'auto') { $ids.Add('fastdns') }
    return $ids.ToArray()
}
function Invoke-BoostModulesMigration {
    $s = $script:Store.settings
    if ($null -ne (Get-ModProp $s 'boostLegacy')) { return $false }
    $opt = Get-ModuleOptState
    $ids = @(Get-BoostLegacyIds $opt)
    $all = @(Get-BoostModuleIds)
    $st = $script:Store
    $presets = @(@($st.presets) | Where-Object { $_ })
    if ($st.working -and $st.working -isnot [string]) { $presets += $st.working }
    $hadBoost = $false
    $lists = @(@($s.presetModules) | Where-Object { $_ -and $_.PSObject.Properties['name'] })
    $global = @(@($s.activateModules) | Where-Object { $_ -is [string] })
    foreach ($p in $presets) {
        if (-not (Test-ModTrue (Get-ModProp $p 'mBoost'))) { continue }
        $hadBoost = $true
        $n = [string](Get-ModProp $p 'name'); if (-not $n) { continue }
        $e = @($lists | Where-Object { [string]$_.name -eq $n }) | Select-Object -First 1
        if ($e) { $e.ids = @(@(@($e.ids) | Where-Object { $_ -is [string] }) + @($ids | Where-Object { @($e.ids) -notcontains $_ }) | Select-Object -Unique) }
        else { $lists += [pscustomobject]@{ name = $n; ids = @(@($global) + @($ids) | Select-Object -Unique) } }
    }
    if ($hadBoost) {
        # the other presets keep the list they had (no list = "use the current one", which now holds the PC boost modules)
        foreach ($p in $presets) {
            if (Test-ModTrue (Get-ModProp $p 'mBoost')) { continue }
            $n = [string](Get-ModProp $p 'name'); if (-not $n) { continue }
            if (-not @($lists | Where-Object { [string]$_.name -eq $n })) { $lists += [pscustomobject]@{ name = $n; ids = @($global) } }
        }
        $s.presetModules = @($lists)
        $s.activateModules = @(@($global) + @($ids | Where-Object { $global -notcontains $_ }) | Select-Object -Unique)
        $gp = @(@($s.gameProfiles) | Where-Object { $_ -and $_.PSObject.Properties['modules'] })
        foreach ($g in $gp) { $g.modules = @(@(@($g.modules) | Where-Object { $_ -is [string] }) + @($ids | Where-Object { @($g.modules) -notcontains $_ }) | Select-Object -Unique) }
    }
    if ($hadBoost -eq $false) { $ids = @() }
    # 'PC boost' un-hearted on Home: its parts stay un-hearted
    if (@($s.homeHidden) -contains 'boost') { $s.homeHidden = @(@($s.homeHidden | Where-Object { $_ -ne 'boost' }) + $all | Select-Object -Unique) }
    # keep the old values, then clear the armed globals (the modules arm them again when Activate switches them on)
    $keep = [ordered]@{}; foreach ($k in @($opt.Keys)) { $keep[$k] = $opt[$k] }
    $s.boostLegacy = [pscustomobject]$keep
    foreach ($k in @($opt.Keys)) {
        if ($k -in 'optHistory', 'alertsOn') { continue }
        if ($k -eq 'optDns') { if ($opt[$k] -and $opt[$k] -ne 'auto') { Set-ModProp $s 'optDnsLast' ([string]$opt[$k]) }; Set-ModProp $s 'optDns' 'auto' }
        else { Set-ModProp $s $k $false }
    }
    Save-Store
    return $true
}
