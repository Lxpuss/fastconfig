# Module groups (0.9.2.1). 0.9.2 had one module per single setting (24 split modules + 13 PC boost modules): too many
# cards and rows for one thing. Now one module = one screen with every setting of its subject inline:
#   gfx      Fortnite graphics      overall preset + 8 quality items
#   gfxperf  Fortnite performance   frame cap, V-Sync, motion blur, window mode (the renderer: Home / Fortnite page, TryhardService.ps1)
#   colours  Colours                brightness, contrast, gamma, vibrance
#   boostcpu / boostwin / boostnet  the PC boost tweaks (src\core\BoostModules.ps1), grouped
# On-screen keys ('overlays'), Decor ('decor') and Epic accounts ('accounts') are their pages again, one module each.
#
# The persistence is per part and unchanged:
#   graphics / colour parts  preset.gfxParts / preset.colParts (which values Activate writes; $null = all), mGfx / mColors =
#                            "any part". The group must also be on Home (Test-HomeHeart), else Activate leaves its parts alone.
#   PC boost parts           the Activate list (global, per game, per preset), ids = the parts. The parts stay registered as
#                            modules (-PartOf, never shown) so Activate / Back to normal drive them exactly as before.
#
#   Get-SplitGroup $gid / Get-SplitPartGroup $partId
#   Test-SplitPartOn $partId / Set-SplitPartOn $partId $on       one line of a module page
#   Test-SplitGroupOn $gid / Set-SplitGroupOn $gid $on           the module's master switch (and its Home row)
#   Invoke-GroupModulesMigration                                 0.9.2 -> 0.9.2.1 (idempotent)

# ---------- preset parts (graphics, colours): the settings a module page lists ----------
# Edit: level:<preset field> | slider:<field>:<min>:<max>:<unit> | vsync | combo:<mblur|rend|wmode>
$script:SplitDefs = [ordered]@{}
function Add-SplitDef([string]$Id, [string]$Family, [string]$Edit, [string]$Title, [string]$Desc) { $script:SplitDefs[$Id] = @{ Id = $Id; Family = $Family; Edit = $Edit; Title = $Title; Desc = $Desc } }
Add-SplitDef gfxquality    gfx 'level:gq'            'Lighting and landscape' 'Shading, reflections, global light and terrain.'   # i18n: keys
Add-SplitDef gfxview       gfx 'level:gView'         'View distance'    'How far Fortnite draws the world.'   # i18n: keys
Add-SplitDef gfxshadows    gfx 'level:gShadow'       'Shadows'          'Quality of the shadows in Fortnite.'   # i18n: keys
Add-SplitDef gfxaa         gfx 'level:gAA'           'Anti-aliasing'    'Smooths jagged edges.'   # i18n: keys
Add-SplitDef gfxtextures   gfx 'level:gTex'          'Textures'         'Sharpness of surfaces and objects.'   # i18n: keys
Add-SplitDef gfxeffects    gfx 'level:gFx'           'Effects'          'Explosions, smoke and other visual effects.'   # i18n: keys
Add-SplitDef gfxpost       gfx 'level:gPost'         'Post-processing'  'Screen filters such as bloom and depth of field.'   # i18n: keys
Add-SplitDef gfxfoliage    gfx 'level:gFoliage'      'Foliage'          'Grass, bushes and trees.'   # i18n: keys
Add-SplitDef gfxresolution gfx 'slider:g3d:50:100:%' '3D resolution'    'The size Fortnite renders at, from 50 to 100 %.'   # i18n: keys
Add-SplitDef gfxfps        gfx 'slider:gfps:0:360:fps' 'Frame rate cap' 'The most frames per second Fortnite may draw (0 = no cap).'   # i18n: keys
Add-SplitDef gfxvsync      gfx 'vsync'               'V-Sync'           'Syncs frames with your screen to stop tearing.'   # i18n: keys
Add-SplitDef gfxblur       gfx 'combo:mblur'         'Motion blur'      'Turns the Fortnite motion blur on or off.'   # i18n: keys
Add-SplitDef gfxwindow     gfx 'combo:wmode'         'Window mode'      'Fullscreen, windowed fullscreen or windowed.'   # i18n: keys
Add-SplitDef colbright     col 'slider:bri:-30:30:'    'Brightness'       'Brightens or darkens the whole picture on your screen.'   # i18n: keys
Add-SplitDef colcontrast   col 'slider:con:50:200:%'   'Contrast'         'Makes light and dark areas stand out more.'   # i18n: keys
Add-SplitDef colgamma      col 'slider:gam:50:200:%'   'Gamma'            'Lifts the mid tones without changing black and white.'   # i18n: keys
Add-SplitDef colvibrance   col 'slider:vib:50:100:%'   'Digital vibrance' 'More vivid colours (NVIDIA graphics cards only).'   # i18n: keys

function Get-SplitModuleDef([string]$Id) { if ($Id -and $script:SplitDefs.Contains($Id)) { return $script:SplitDefs[$Id] }; return $null }

# ---------- the groups ----------
$script:SplitGroups = [ordered]@{}
$script:SplitGroups['gfx'] = @{ Family = 'gfx'; Page = 'Game'; Icon = 'game'; Section = 'Activate'; Needs = @('graphics'); Rec = $true
    Parts = @('gfxquality', 'gfxview', 'gfxshadows', 'gfxaa', 'gfxtextures', 'gfxeffects', 'gfxpost', 'gfxfoliage', 'gfxresolution')
    Title = 'Fortnite graphics'   # i18n: keys
    Desc = 'Quality preset and every quality setting.'   # i18n: keys
    Changes = 'Only the settings switched on here are written to the Fortnite settings file, when you press Activate.'   # i18n: keys
    Back = 'Your value is saved first. Back to normal writes it back (once Fortnite is closed), also after a crash. With auto-activate on, Fortnite keeps these settings when the game closes.'   # i18n: keys
    Risk = 'Low. Fortnite reads its settings file only when it starts, so the game restarts to use the change (FastConfig asks first).' }   # i18n: keys
$script:SplitGroups['gfxperf'] = @{ Family = 'gfx'; Page = 'Game'; Icon = 'game'; Section = 'Activate'; Needs = @('graphics')
    Parts = @('gfxfps', 'gfxvsync', 'gfxblur', 'gfxwindow')
    Title = 'Fortnite performance'   # i18n: keys
    Desc = 'Frame rate, V-Sync, motion blur, window mode.'   # i18n: keys
    Changes = 'Only the settings switched on here are written to the Fortnite settings file, when you press Activate. Motion blur is only written if the file already has it.'   # i18n: keys
    Back = 'Your value is saved first. Back to normal writes it back (once Fortnite is closed), also after a crash. With auto-activate on, Fortnite keeps these settings when the game closes.'   # i18n: keys
    Risk = 'Low. V-Sync can add input delay.' }   # i18n: keys
$script:SplitGroups['colours'] = @{ Family = 'col'; Page = 'Presets'; Icon = 'screen'; Section = 'Activate'; Needs = @('colours'); Rec = $true
    Parts = @('colbright', 'colcontrast', 'colgamma', 'colvibrance')
    Title = 'Colours'   # i18n: keys
    Desc = 'Brightness, contrast, gamma and vibrance.'   # i18n: keys
    Changes = 'The gamma ramp of your graphics card (the table Windows uses for night light) and, on NVIDIA, the digital vibrance. Nothing inside a game is touched.'   # i18n: keys
    Back = 'Back to normal writes the neutral value back. It also comes back on quit and after a crash, and Settings has a Restore my screen button.'   # i18n: keys
    Risk = 'Low. Windows or the graphics driver can refuse a strong change (HDR on, some laptops): FastConfig says so and leaves the rest applied.' }   # i18n: keys
$script:SplitGroups['boostcpu'] = @{ Family = 'boost'; Page = 'PcBoost'; Icon = 'optimization'; Section = 'PC boost'; Needs = @()
    Parts = @('power', 'cpuclocks', 'cpucores', 'cpupriority', 'usbpower'); Default = @('cpuclocks', 'cpucores')
    Title = 'Power and processor'   # i18n: keys
    Desc = 'Power plan, CPU speed and priority, USB.'   # i18n: keys
    Changes = 'Values of the active Windows power plan (mains power) and the priority of the running game. Only the lines switched on.'   # i18n: keys
    Back = 'Every value is saved first and put back on Back to normal, on quit and after a crash.'   # i18n: keys
    Risk = 'Low. The PC may run warmer and use more power while you play.' }   # i18n: keys
$script:SplitGroups['boostwin'] = @{ Family = 'boost'; Page = 'PcBoost'; Icon = 'optimization'; Section = 'PC boost'; Needs = @()
    Parts = @('gamemode', 'bgrecording', 'mouseaccel', 'dnd', 'winupdate', 'searchindex'); Default = @('gamemode', 'bgrecording')
    Title = 'Windows and mouse'   # i18n: keys
    Desc = 'Game Mode, recording, updates, mouse.'   # i18n: keys
    Changes = 'Windows switches of your user account and, for updates and indexing, two Windows services. Only the lines switched on.'   # i18n: keys
    Back = 'Every value is saved first and put back on Back to normal, on quit and after a crash. Stopped services are started again.'   # i18n: keys
    Risk = 'Low. No notification banners and no background recording while you play.' }   # i18n: keys
$script:SplitGroups['boostnet'] = @{ Family = 'boost'; Page = 'PcBoost'; Icon = 'optimization'; Section = 'PC boost'; Needs = @()
    Parts = @('fastdns', 'closeapps'); Default = @('closeapps')
    Title = 'Network and apps'   # i18n: keys
    Desc = 'Fast DNS and apps to close while you play.'   # i18n: keys
    Changes = 'The DNS servers of your network adapters for the session, and the apps on your list are closed.'   # i18n: keys
    Back = 'Your DNS settings are saved first and put back. Closed apps are reopened if you ask for it.'   # i18n: keys
    Risk = 'Medium. A closed app loses unsaved work: keep only apps you do not mind closing in the list.' }   # i18n: keys

foreach ($gid in @($script:SplitGroups.Keys)) {
    $g = $script:SplitGroups[$gid]; $g.Id = $gid
    $rp = @{ Page = $g.Page; Title = $g.Title; Desc = $g.Desc; Icon = $g.Icon; Group = $g.Section; Section = $g.Section; Needs = @($g.Needs) }
    Register-Module $gid @rp -On $true -Master -Rec:([bool]$g.Rec)
}

function Get-SplitGroupIds([string]$Family = '') { @($script:SplitGroups.Keys | Where-Object { -not $Family -or $script:SplitGroups[$_].Family -eq $Family }) }
function Get-SplitGroup([string]$Id) { if ($Id -and $script:SplitGroups.Contains($Id)) { return $script:SplitGroups[$Id] }; return $null }
function Get-SplitPartGroup([string]$Part) { foreach ($gid in $script:SplitGroups.Keys) { if ($script:SplitGroups[$gid].Parts -contains $Part) { return [string]$gid } }; return '' }

# A module id of 0.9.2 that is gone -> the module that holds it now ('' = not one of those).
function Get-SplitNewModuleId([string]$Id) {
    if ($Id -cmatch '\Aover(keys|wasd|mouse|pad)\z') { return 'overlays' }
    if ($Id -cmatch '\Adecor(pics|text)\z') { return 'decor' }
    if ($Id -ceq 'quickswitch' -or $Id -ceq 'launcherrestart') { return 'accounts' }
    return ''
}

# ---------- a preset's parts ----------
# The parts a preset lists. Flag off = none; flag on with no list (or an empty one) = every part (older presets).
function Get-PresetSplitParts($P, [string]$Family) {
    $all = if ($Family -eq 'gfx') { @($script:GfxPartIds | Where-Object { $_ -ne 'gfxrenderer' }) } else { @($script:ColPartIds) }   # (old presets list it)
    $flag = if ($Family -eq 'gfx') { 'mGfx' } else { 'mColors' }
    $prop = if ($Family -eq 'gfx') { 'gfxParts' } else { 'colParts' }
    if (-not $P -or -not (Test-ModTrue (Get-ModProp $P $flag))) { return @() }
    $l = Get-ModProp $P $prop
    if ($null -eq $l) { return $all }
    $have = @(@($l) | Where-Object { $_ -is [string] })
    if ($have.Count -eq 0) { return $all }
    return @($all | Where-Object { $have -contains $_ })
}
# Sets the list and the preset's include switch together (the switch = at least one part).
function Set-PresetSplitParts($P, [string]$Family, [string[]]$Ids) {
    if (-not $P) { return }
    $all = if ($Family -eq 'gfx') { @($script:GfxPartIds) } else { @($script:ColPartIds) }
    $prop = if ($Family -eq 'gfx') { 'gfxParts' } else { 'colParts' }
    $keep = @($all | Where-Object { @($Ids) -contains $_ })
    # 'gfxrenderer' is no line any more (the rendering mode is its own choice): it stays where the preset had it, so old data reads the same
    if ($Family -eq 'gfx' -and $keep.Count -gt 0 -and $keep -notcontains 'gfxrenderer') {
        $was = Get-ModProp $P $prop
        if ($null -eq $was -or @($was) -contains 'gfxrenderer') { $keep = @($all | Where-Object { $_ -eq 'gfxrenderer' -or $keep -contains $_ }) }
    }
    Set-ModProp $P $prop $keep
    [void](Set-PresetPart $P $(if ($Family -eq 'gfx') { 'graphics' } else { 'colours' }) ($keep.Count -gt 0))
}
# Before 0.9.4: a preset that named a renderer while 'Fortnite performance' was never set up wrote it with its graphics.
# Only the one-time migration of the rendering mode asks this now (Get-LegacyRenderer, TryhardService.ps1).
function Test-RendererImplied($P) {
    if (-not $P -or -not [string](Get-ModProp $P 'rend')) { return $false }
    if (-not (Test-HomeHeart 'gfx') -or -not (Test-HomeHeart 'gfxperf')) { return $false }
    $have = @(Get-PresetSplitParts $P 'gfx')
    if (-not @($have | Where-Object { $script:SplitGroups['gfx'].Parts -contains $_ }).Count) { return $false }
    if (@($have | Where-Object { $script:SplitGroups['gfxperf'].Parts -contains $_ }).Count) { return $false }
    return (@(Get-ModuleMemoList 'gfxperf').Count -eq 0)
}
# A copy of the preset without the parts of a module that is not on Home (what Activate applies); $null when nothing changes.
function Get-SplitHeartedProfile($P) {
    $c = $null
    foreach ($fam in 'gfx', 'col') {
        $armed = @(Get-PresetSplitParts $(if ($c) { $c } else { $P }) $fam)
        if (-not $armed.Count) { continue }
        $hearted = @($armed | Where-Object { Test-HomeHeart (Get-SplitPartGroup $_) })
        if ($hearted.Count -eq $armed.Count) { continue }
        if (-not $c) { $c = $P.PSObject.Copy() }
        Set-PresetSplitParts $c $fam $hearted
    }
    return $c
}

# Module on Home (or off it) without touching what it does.
function Set-SplitHeart([string]$Gid, [bool]$On) {
    $s = $script:Store.settings
    $hm = @(@($s.homeModules) | Where-Object { $_ -is [string] })
    $hh = @(@($s.homeHidden) | Where-Object { $_ -is [string] -and $_ -ne $Gid })
    if ($On) { if ($hm -notcontains $Gid) { $hm += $Gid } } else { $hh += $Gid }
    Set-ModProp $s 'homeModules' @($hm); Set-ModProp $s 'homeHidden' @($hh)
}

# ---------- state ----------
function Test-SplitPartOn([string]$Part) {
    if (-not $script:Store) { return $false }
    $gid = Get-SplitPartGroup $Part; if (-not $gid -or -not (Test-HomeHeart $gid)) { return $false }
    $d = Get-SplitModuleDef $Part
    if ($d) {
        if (-not $script:Cur) { return $false }
        return [bool](@(Get-PresetSplitParts $script:Cur $d.Family) -contains $Part)
    }
    # PC boost: Activate will switch it on, or it is on now
    if (Test-BoostModuleOn $Part) { return $true }
    if (-not (Test-Path Function:\Get-ActivateModuleIds)) { return $false }
    $g = if (Test-Path Function:\Get-HomeGameId) { Get-HomeGameId } else { '' }
    return [bool](@(Get-ActivateModuleIds $g) -contains $Part)
}
function Get-SplitPartsOn([string]$Gid) { $g = Get-SplitGroup $Gid; if (-not $g) { return @() }; @($g.Parts | Where-Object { Test-SplitPartOn $_ }) }
# $true / $false; $null = cannot tell here (no preset loaded: the record of the master switch decides).
function Test-SplitGroupOn([string]$Gid) {
    $g = Get-SplitGroup $Gid; if (-not $g) { return $false }
    if ($g.Family -ne 'boost' -and -not $script:Cur) { return $null }
    return [bool](@(Get-SplitPartsOn $Gid).Count -gt 0)
}

# Nothing is locked any more (0.9.4): a graphics change made while Active is written at once when Fortnite is closed,
# else it waits for the next start of the game (pendingGfx, src\core\TryhardService.ps1).
function Test-SplitLocked([string]$Id) { return $false }

# Several preset parts of one module at once.
function Set-SplitPresetParts($G, [string[]]$Parts, [bool]$On) {
    $cur = @(Get-PresetSplitParts $script:Cur $G.Family)
    # a module that was off Home: its listed parts did not apply, so they do not come back with this one
    if (-not (Test-HomeHeart $G.Id)) { if (-not $On) { return }; $cur = @($cur | Where-Object { $G.Parts -notcontains $_ }) }
    $new = if ($On) { @($cur + $Parts | Select-Object -Unique) } else { @($cur | Where-Object { $Parts -notcontains $_ }) }
    Set-PresetSplitParts $script:Cur $G.Family $new
    # the last performance line switched off by hand is a choice: the renderer no longer goes with the graphics by itself
    if (-not $On -and $G.Id -eq 'gfxperf' -and -not @($new | Where-Object { $G.Parts -contains $_ }).Count -and -not @(Get-ModuleMemoList 'gfxperf').Count) { Set-ModProp (Get-ModuleMemo) 'gfxperf' @($Parts) }
    if ($On) { Set-SplitHeart $G.Id $true }
    if (Test-Path Function:\Save-Working) { Save-Working }
    Save-Store
    if ($script:Store.state.active -and (Test-Path Function:\Invoke-HomeLiveApply)) { try { Invoke-HomeLiveApply $(if ($G.Family -eq 'col') { 'colours' } else { '' }) } catch { Write-Log WARN "Live apply: $($_.Exception.Message)" } }
    if (Test-Path Function:\Update-HomeRows) { try { Update-HomeRows } catch { } }
}
# One PC boost tweak in / out of what Activate does (follows at once while Active).
function Set-SplitBoostPart([string]$Part, [bool]$On) {
    if (Test-Path Function:\Set-HomeModuleIncluded) { Set-HomeModuleIncluded $Part $On }
    elseif (Test-Path Function:\Set-ActivateModuleIds) {
        $gm = if (Test-Path Function:\Get-HomeGameId) { Get-HomeGameId } else { '' }
        $ids = @(Get-ActivateModuleIds $gm | Where-Object { $_ -ne $Part }); if ($On) { $ids += $Part }
        Set-ActivateModuleIds $ids $gm
    }
    if (-not $On -and (Test-BoostModuleOn $Part)) { [void](Set-BoostModuleOn $Part $false) }
}

# One line of a module page. Returns the Set-ModuleActive result (Ok, Active, Message).
function Set-SplitPartOn([string]$Part, [bool]$On) {
    $gid = Get-SplitPartGroup $Part; $g = Get-SplitGroup $gid
    if (-not $g) { return (New-ModuleActiveResult $false $false (Tx 'No switch for this module')) }
    if (Test-SplitLocked $gid) { return (New-ModuleActiveResult $false (Test-SplitPartOn $Part) (Tx 'Back to normal to change')) }
    if ($g.Family -eq 'boost') {
        if ($On -and (Test-BoostModuleLocked $Part)) { return (New-ModuleActiveResult $false $false (Tx 'Needs FastConfig started as administrator.')) }
        if ($On) { Set-SplitHeart $gid $true }
        Set-SplitBoostPart $Part $On
        if (-not $On) { Set-SplitHeart $gid $true }   # switched off line by line: the module stays on Home
        Save-Store
    } else {
        if (-not $script:Cur) { return (New-ModuleActiveResult $false $false (Tx 'No preset loaded')) }
        Set-SplitPresetParts $g @($Part) $On
    }
    $act = [bool](Test-SplitPartOn $Part)
    return (New-ModuleActiveResult ($act -eq $On) $act '')
}

# The module's master switch: off remembers which lines were on, on puts them back (none remembered: the starter lines).
function Set-SplitGroupOn([string]$Gid, [bool]$On) {
    $g = Get-SplitGroup $Gid
    if (-not $g) { return (New-ModuleActiveResult $false $false (Tx 'No switch for this module')) }
    $title = Tx ([string]$g.Title)
    if (Test-SplitLocked $Gid) { return (New-ModuleActiveResult $false (Test-SplitGroupOn $Gid) (Tx 'Back to normal to change')) }
    if ($g.Family -ne 'boost' -and -not $script:Cur) { return (New-ModuleActiveResult $false $false (Tx 'No preset loaded')) }
    if ($On) {
        if (@(Get-SplitPartsOn $Gid).Count -eq 0) {
            $want = @(Get-ModuleMemoList $Gid | Where-Object { $g.Parts -contains $_ })
            # hidden from Home with its lines still listed in the preset: heart it, they are back
            if (-not $want.Count -and $g.Family -ne 'boost') { $want = @(Get-PresetSplitParts $script:Cur $g.Family | Where-Object { $g.Parts -contains $_ }) }
            if (-not $want.Count) { $want = @(if ($g.Default) { $g.Default } else { $g.Parts }) }
            if ($g.Family -eq 'boost') {
                Set-SplitHeart $Gid $true
                foreach ($p in @($want | Where-Object { -not (Test-BoostModuleLocked $_) })) { Set-SplitBoostPart $p $true }
                Save-Store
            } else { Set-SplitPresetParts $g $want $true }
        }
        Set-SplitHeart $Gid $true; Save-Store
    } else {
        $was = @(Get-SplitPartsOn $Gid)
        if ($was.Count) {
            Set-ModProp (Get-ModuleMemo) $Gid $was
            if ($g.Family -eq 'boost') { Set-SplitHeart $Gid $true; foreach ($p in $was) { Set-SplitBoostPart $p $false }; Save-Store }
            else { Set-SplitPresetParts $g $was $false }
        }
    }
    $act = [bool](Test-SplitGroupOn $Gid)
    return (New-ModuleActiveResult ($act -eq $On) $act $(if ($act) { Tx '{0} on' $title } else { Tx '{0} off' $title }))
}

# The one-line value of a module's Home row.
function Get-SplitValueText([string]$Gid) {
    $g = Get-SplitGroup $Gid; if (-not $g) { return '' }
    $n = @(Get-SplitPartsOn $Gid).Count
    if (-not $n) { return (Tx 'Off') }
    if ($g.Family -eq 'boost' -and @($g.Parts | Where-Object { (Test-SplitPartOn $_) -and (Test-BoostModuleLocked $_) }).Count -eq $n) { return (Tx 'Needs admin') }
    return (Tx '{0} of {1}' $n $g.Parts.Count)
}

# ---------- 0.9.2 -> 0.9.2.1 ----------
# Ids of removed modules in the plain lists, mapped before anything reads (and drops) unknown ids. Safe to run again.
function Convert-SplitModuleLists {
    $s = $script:Store.settings
    foreach ($n in 'modulesOn', 'modulesOff', 'modulesFav', 'modulesSeen', 'modulesActive', 'menuOrder', 'alwaysOn') {
        $p = $s.PSObject.Properties[$n]; if (-not $p) { continue }
        $out = New-Object Collections.Generic.List[string]; $changed = $false
        foreach ($x in @($p.Value)) {
            if ($x -isnot [string]) { continue }
            $id = Get-SplitNewModuleId $x
            if (-not $id) { if (($script:GfxPartIds + $script:ColPartIds) -contains $x -or (Get-BoostModuleDef $x)) { $id = Get-SplitPartGroup $x } }
            if ($id) { $changed = $true } else { $id = $x }
            if (-not $out.Contains($id)) { $out.Add($id) }
        }
        if ($changed) { $p.Value = @($out.ToArray()) }
    }
}
# Home list and, for data written by 0.9.2 ($From -eq 6: a graphics / colour line applied only when it was on Home itself),
# the presets' part lists, so Activate writes exactly what it wrote before. The old lists are kept in settings.groupLegacy.
function Invoke-GroupModulesMigration([int]$From) {
    $st = $script:Store; $s = $st.settings
    if ($null -ne (Get-ModProp $s 'groupLegacy')) { return $false }
    $homeMods = @(@($s.homeModules) | Where-Object { $_ -is [string] })
    $hidden = @(@($s.homeHidden) | Where-Object { $_ -is [string] })
    $keepLists = New-Object Collections.Generic.List[object]
    if ($From -eq 6) {
        $presets = @(@($st.presets) | Where-Object { $_ })
        if ($st.working -and $st.working -isnot [string]) { $presets += $st.working }
        if ($script:Cur -and $presets -notcontains $script:Cur) { $presets += $script:Cur }
        $hearted = @($homeMods | Where-Object { $hidden -notcontains $_ })
        foreach ($p in $presets) {
            $keepLists.Add([pscustomobject]@{ name = [string](Get-ModProp $p 'name'); mGfx = (Get-ModProp $p 'mGfx'); gfxParts = (Get-ModProp $p 'gfxParts'); mColors = (Get-ModProp $p 'mColors'); colParts = (Get-ModProp $p 'colParts') })
            foreach ($fam in 'gfx', 'col') {
                $armed = @(Get-PresetSplitParts $p $fam); if (-not $armed.Count) { continue }
                $keep = @($armed | Where-Object { $hearted -contains $_ })
                if ($keep.Count -ne $armed.Count) { Set-PresetSplitParts $p $fam $keep }
            }
        }
    }
    $newHome = New-Object Collections.Generic.List[string]
    foreach ($x in $homeMods) {
        $id = Get-SplitNewModuleId $x
        if (-not $id) { $gid = Get-SplitPartGroup $x; if ($gid) { if ((Get-SplitGroup $gid).Family -ne 'boost') { continue }; $id = $gid } else { $id = $x } }
        if ($id -ne 'overlays' -and -not $newHome.Contains($id)) { $newHome.Add($id) }   # (input overlays is a built-in row)
    }
    # a module is off Home only when every one of its lines was; a single hidden boost line is simply not switched on
    $newHidden = New-Object Collections.Generic.List[string]
    $oldSets = [ordered]@{ overlays = @('overkeys', 'overwasd', 'overmouse', 'overpad'); decor = @('decorpics', 'decortext') }
    foreach ($gid in Get-SplitGroupIds) { $oldSets[$gid] = @((Get-SplitGroup $gid).Parts) }
    foreach ($k in $oldSets.Keys) { if (@($oldSets[$k] | Where-Object { $hidden -notcontains $_ }).Count -eq 0) { $newHidden.Add($k) } }
    foreach ($x in $hidden) { if (-not (Get-SplitPartGroup $x) -and -not (Get-SplitNewModuleId $x) -and -not $newHidden.Contains($x)) { $newHidden.Add($x) } }
    $offParts = @($hidden | Where-Object { Get-BoostModuleDef $_ })
    # the Activate lists: removed ids become their module; the overlay kinds they named are what the next Activate shows
    $kinds = New-Object Collections.Generic.List[string]
    $kindOf = @{ overkeys = 'kb'; overwasd = 'wasd'; overmouse = 'mouse'; overpad = 'pad' }
    $map = {
        param($ids)
        $out = New-Object Collections.Generic.List[string]
        foreach ($i in @($ids)) {
            if ($i -isnot [string] -or $offParts -contains $i) { continue }
            if ($kindOf.ContainsKey($i) -and -not $kinds.Contains($kindOf[$i])) { $kinds.Add($kindOf[$i]) }
            $n = Get-SplitNewModuleId $i; if (-not $n) { $n = $i }
            if (-not $out.Contains($n)) { $out.Add($n) }
        }
        return @($out.ToArray())
    }
    if ($null -ne (Get-ModProp $s 'activateModules')) { $s.activateModules = @(& $map @($s.activateModules)) }
    foreach ($e in @(@($s.presetModules) | Where-Object { $_ -and $_.PSObject.Properties['ids'] })) { $e.ids = @(& $map @($e.ids)) }
    foreach ($g in @(@($s.gameProfiles) | Where-Object { $_ -and $_.PSObject.Properties['modules'] -and $null -ne $_.modules -and $_.modules -isnot [string] })) { $g.modules = @(& $map @($g.modules)) }
    if ($kinds.Count -and -not @(Get-ModuleMemoList 'overlays').Count) { Set-ModProp (Get-ModuleMemo) 'overlays' @($kinds.ToArray()) }
    Set-ModProp $s 'homeModules' @($newHome.ToArray())
    Set-ModProp $s 'homeHidden' @($newHidden.ToArray())
    Set-ModProp $s 'groupLegacy' ([pscustomobject]@{ homeModules = @($homeMods); homeHidden = @($hidden); presets = @($keepLists.ToArray()) })
    Save-Store
    return $true
}
