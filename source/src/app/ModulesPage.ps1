# Library (page key 'Modules'): everything the app offers on one page, in three groups: Activate (what the Home list turns
# on, each opening its editor), On screen (modules), Tools.
# The whole card opens it. Top right: 'Add' / 'Added' (0.9.4): an added module is on Home and on its list page (On screen,
# Capture), an added tool sits in 'Your tools' at the top of this page. Nothing is switched on or off here.
# 'New' badge on two cards at most; a tool whose page is not in this build is not shown at all; one that needs another
# game is greyed with the reason. Registry and storage: src\core\Modules.ps1. Cards, buttons, icons: src\ui\ModuleViews.cs.
# Also: the first open of a module (Invoke-ModuleWake) and -Shots.

$script:ModNewShown = @()   # 'New' badges shown during this visit (marked seen when the page opens)
$script:ModNewMax = 2       # when 40 % of the cards say New, nothing is new

# Icons the registry still shares (src\core\Modules.ps1: 'launch' uses the game page's icon, 'sticks' the controller's).
# Each gets its own glyph wherever the registry icon is read (sidebar, Library, Home, quick menu). Hand-off to WP0
# (docs\BACKLOG.md, WP1): set these in Register-Module and drop this block.
if (Test-Path 'function:Get-ModuleCatalog') {
    foreach ($ov in @(@('launch', 'launch'), @('sticks', 'sticks'))) { foreach ($om in @(Get-ModuleCatalog)) { if ($om.Id -eq $ov[0]) { $om.Icon = $ov[1] } } }
}

# A tool registered before its page exists in this build ('Coming soon'): never shown (no placeholder card or row).
# (= Get-ModuleBlockReason says 'Coming soon', without its game check: that part was most of a Library layout)
function Test-ModuleUnreleased([string]$Id) { $m = Get-Module $Id; if (-not $m) { return $false }; return [bool]($m.Soon -or -not (Test-ModulePageReady $m)) }

# The line under a card's name: only for one that does not work with every game.
function Get-ModuleCardGames([string]$Id) {
    $g = [string](Get-ModuleGamesText $Id)
    if (-not $g -or $g -eq (Tx 'Every game')) { return '' }
    return (Tx 'Only for {0}' $g)
}

# Card texts: a few words each (the registry's sentences, src\core\Modules.ps1, are the fallback).
$script:ModShortDesc = @{
    gfx = "Fortnite's quality settings"; gfxperf = 'FPS cap, V-Sync, renderer'; colours = 'Brightness, contrast, vivid colours'   # i18n: keys
    boostcpu = 'Full speed from your processor'; boostwin = 'No pop-ups or updates in game'; boostnet = 'Faster DNS, closes apps'   # i18n: keys
    launch = 'Apply a preset, then start'; pccheck = 'What slows this PC down'; netdiag = 'Ping, loss and jitter'   # i18n: keys
    controller = 'Drift, stick curves, vibration'; sticks = 'Crosshair calibration and drift counter'; sensitivity = 'Same aim in another game'   # i18n: keys
    keypresets = 'Save and restore your keys'; accounts = 'Switch between Epic logins'; sharing = 'Codes and files to share'   # i18n: keys
    backup = 'All your settings in one file'; extratools = 'Helpers for drift, bass, video'   # i18n: keys
    crosshair = 'Your own crosshair over the game'; overlays = 'Your keys, mouse or pad, on screen'; stats = 'FPS, PC load and ping in a corner'   # i18n: keys
    decor = 'Your pictures and text on screen'; nowplaying = "The song you're playing, on screen"; mic = 'Open or muted, at a glance'   # i18n: keys
    clips = 'Saves what just happened, as video'; screenrec = 'Records a video of your game'; screenshot = 'Saves your screen as a picture'; recap = 'How long you played, at game close'; appvolume = 'Lower one app, not your game'   # i18n: keys
    power = 'Full-speed power plan'; cpuclocks = 'No CPU slowing down'; cpucores = 'No sleeping cores'; usbpower = 'USB devices stay awake'   # i18n: keys
    mouseaccel = 'Same aim at any speed'; gamemode = 'Windows Game Mode'; bgrecording = 'Game Bar recording off'; winupdate = 'Updates wait for later'   # i18n: keys
    searchindex = 'No disk indexing'; dnd = 'No banners over the game'; cpupriority = 'Game first on the CPU'; fastdns = 'Faster server lookups'; closeapps = 'Close apps you choose'   # i18n: keys
}

function Build-ModulesPage($pg) {
    $u = $script:UI
    [void](Add-PageHeader $pg (Tx 'Library'))
    $u.ModPage = $pg; $u.ModLayoutSig = $null; $u.ModShown = $null; [DarkScroll]::Apply($pg)
    # one page, five areas one under the other (no tabs: nothing hidden behind a second click)
    $u.ModCaps = [ordered]@{}
    $u.ModSearch = New-Object TInput; $u.ModSearch.SetBounds(480, 26, 320, 34); $u.ModSearch.Placeholder = Tx 'Search the library'; $u.ModSearch.AccessibleName = Tx 'Search the library'; $pg.Controls.Add($u.ModSearch)
    $u.ModSearch.Add_TextChanged({ Set-ModulesLayout })
    foreach ($k in @(@('Your tools') + @($script:ModuleAreas))) {   # i18n: keys
        $l = Add-Caption $pg (Tx $k -C group) 42 0 300; $l.Height = 22; $l.ForeColor = [Th]::Muted; $u.ModCaps[$k] = $l
    }
    # the stretched screen: not a module, its card opens its page
    $u.ModPartCards = [ordered]@{}
    foreach ($d in @(
            @{ k = 'stretch'; icon = 'stretch'; t = (Tx 'Stretched screen'); s = (Tx 'A 4:3 picture on your whole screen') })) {
        $c = New-Object ModuleCard
        $c.Tag = $d.k; $c.Icon = $d.icon; $c.Title = $d.t; $c.Desc = $d.s; $c.Games = ''; $c.CanOpen = $true
        $c.Add_Open({ Open-HomeRow ([string]$this.Tag) })
        $c.SetBounds(40, 96, 242, 124); $pg.Controls.Add($c)
        $u.ModPartCards[$d.k] = $c
    }
    $u.ModCards = [ordered]@{}
    foreach ($m in @(Get-StoreModules)) {
        if ($m.Id -eq 'launch') { continue }   # the Fortnite page launches the game itself
        $c = New-Object ModuleCard
        $c.Tag = $m.Id; $c.Icon = [string]$m.Icon; $c.Title = Tx ([string]$m.Title); $c.Desc = Tx $(if ($script:ModShortDesc[[string]$m.Id]) { $script:ModShortDesc[[string]$m.Id] } elseif ($m.Info) { [string]$m.Info } else { [string]$m.Desc }); $c.Games = Get-ModuleCardGames $m.Id
        $c.Add_Open({ Open-Module ([string]$this.Tag) })
        $c.SetBounds(40, 96, 242, 124)
        $pg.Controls.Add($c)
        $hb = $null
        if (Test-ModuleCanAdd $m.Id) {
            $hb = New-Object HeartButton; $hb.Tag = $m.Id
            $hb.Words((Tx 'Added'), (Tx '+ Add'))
            $hb.Add_Click({ if ($this.Enabled -and $this.Visible) { Invoke-ModuleAdd ([string]$this.Tag) } })
            $c.Controls.Add($hb)
            $c.HeartBtn = $hb; $c.PlaceFooter()
        }
        $u.ModCards[$m.Id] = [pscustomobject]@{ Card = $c; Heart = $hb }
    }
    if (Test-Path Function:\Build-PluginBox) { Build-PluginBox $pg }   # optional parts (src\app\PluginsUi.ps1)
    $pg.Add_Resize({ Set-ModulesLayout })
    $script:ModNewShown = @(Get-ModuleNewIds)
    Sync-ModulesPage
    Set-ModulesLayout
}

# Card grid of the chosen section: as many columns of at least 232 px as the page width allows (2 to 4), same width and
# height for every card, 40 px side margins, 16 px gaps. Scrolls only if the rows do not fit.
function Set-ModulesLayout {
    $u = $script:UI; $pg = $u.ModPage
    if (-not $pg -or -not $u.ModCards -or $u.ModCards.Count -eq 0) { return }
    $W = $pg.ClientSize.Width; if ($W -lt 400) { $W = 840 }
    $mx = 40; $gap = 12; $minW = 232; $ch = 124; $top = 120
    $cols = [int][Math]::Floor(($W - 2 * $mx + $gap) / ($minW + $gap))
    $cols = [Math]::Max(2, [Math]::Min(4, $cols))
    $cw = [int][Math]::Floor(($W - 2 * $mx - $gap * ($cols - 1)) / $cols)
    $scroll = $pg.AutoScrollPosition.Y
    $q = if ($u.ModSearch) { ([string]$u.ModSearch.Text).Trim().ToLowerInvariant() } else { '' }
    # the same width, height, search and scroll as the last layout: nothing to move (a page open raises Resize several times)
    $mine = @(Get-ModuleSettingList 'modulesFav') -join ','
    $lsig = '{0}|{1}|{2}|{3}|{4}|{5}' -f $W, $pg.ClientSize.Height, $q, $scroll, $u.ModCards.Count, $mine
    if ($lsig -ceq $u.ModLayoutSig) { return }
    $u.ModSearch.Left = $W - $mx - $u.ModSearch.Width
    $match = { param($card) (-not $q) -or ((([string]$card.Title) + ' ' + ([string]$card.Desc)).ToLowerInvariant().Contains($q)) }
    # What each card's group depends on is read ONCE per card (Get-Module, the unreleased and split checks were called for every card
    # by every group: about 1 400 calls and 1.9 s for a Library of 56 cards); the groups then only compare plain values.
    $recs = New-Object Collections.Generic.List[object]
    foreach ($id in @($u.ModCards.Keys)) {
        if (Test-ModuleUnreleased $id) { continue }
        $card = $u.ModCards[$id].Card
        if (-not (& $match $card)) { continue }
        $mm = Get-Module $id
        $area = if ($mm.Kind -ne 'Tool') { Get-ModuleArea $id } elseif (Test-ModuleFavorite $id) { 'Your tools' } else { 'Tools' }   # i18n-ok (ids)
        $recs.Add([pscustomobject]@{ Card = $card; Area = $area })
    }
    # Screen and image starts with the stretched screen card (the part card), then colours and the game's graphics
    $groups = @(foreach ($area in @(@('Your tools') + @($script:ModuleAreas))) {   # i18n-ok
            $cards = @($recs | Where-Object { $_.Area -eq $area } | ForEach-Object { $_.Card })
            if ($area -eq 'Screen and image') { $cards = @(@($u.ModPartCards.Keys | ForEach-Object { $u.ModPartCards[$_] } | Where-Object { & $match $_ }) + $cards) }   # i18n-ok
            @{ cap = $area; cards = $cards }
        })
    $pg.SuspendLayout()
    try {
    $keep = New-Object 'Collections.Generic.HashSet[object]'   # the cards this layout shows: the others are hidden (a card that stays visible is not toggled: 56 handles are slow to re-show)
    foreach ($g in $groups) { foreach ($gcd in $g.cards) { [void]$keep.Add($gcd) } }
    # (what was shown by the last layout is remembered here: Control.Visible reads False while the page itself is hidden)
    $prev = $u.ModShown
    foreach ($cd in @(@($u.ModCards.Keys | ForEach-Object { $u.ModCards[$_].Card }) + @($u.ModPartCards.Keys | ForEach-Object { $u.ModPartCards[$_] }))) {
        if (-not $keep.Contains($cd) -and (-not $prev -or $prev.Contains($cd))) { $cd.Visible = $false }
    }
    $y = $top - 36
    if (Test-Path Function:\Set-PluginBoxLayout) { $y = (Set-PluginBoxLayout ($scroll + $y) $mx ($W - 2 * $mx) (-not $q -or 'plugins fortnite epic'.Contains($q))) - $scroll }   # i18n-ok (search words)
    foreach ($g in $groups) {
        $cap = $u.ModCaps[$g.cap]
        $cap.Visible = $g.cards.Count -gt 0
        if (-not $g.cards.Count) { continue }
        $cap.Top = $scroll + $y; $y += 30
        $gc = $cols; $gw = $cw   # one grid for every group: same card width down the page
        for ($i = 0; $i -lt $g.cards.Count; $i++) {
            [Fx]::Still($g.cards[$i])   # a card still rising is placed here
            $g.cards[$i].SetBounds($mx + ($i % $gc) * ($gw + $gap), $scroll + $y + [Math]::Floor($i / $gc) * ($ch + $gap - 3), $gw, $ch)   # 3 px of the card = room to lift
            if (-not $prev -or -not $prev.Contains($g.cards[$i])) { $g.cards[$i].Visible = $true }
        }
        $y += [Math]::Ceiling($g.cards.Count / $gc) * ($ch + $gap - 3) + 18
    }
    } finally { $pg.ResumeLayout($false) }
    $u.ModShown = $keep
    $pg.AutoScroll = ($y + 8) -gt $pg.ClientSize.Height -and $pg.ClientSize.Height -gt 200
    $u.ModLayoutSig = '{0}|{1}|{2}|{3}|{4}|{5}' -f $W, $pg.ClientSize.Height, $q, $scroll, $u.ModCards.Count, $mine   # after AutoScroll: its scrollbar can change the width, which asks for one more pass
}

# Cards in step with the settings (no handler runs).
# Signature of what the cards show: the card loop (about 20 ms per card) runs only when it changes (-IfChanged: page opened).
function Get-ModulesSig {
    $s = $script:Store.settings
    $g = if (Test-Path Function:\Get-SelectedGameIds) { (@(Get-SelectedGameIds) -join ',') + '/' + (Get-ActiveGameId) } else { '' }
    return ((@('modulesFav', 'modulesOn', 'modulesOff', 'modulesActive', 'alwaysOn', 'homeModules') | ForEach-Object { (@(Get-ModuleSettingList $_) -join ',') }) -join '|') + (@(Get-ActivateModuleIds (Get-ActiveGameId)) -join ',') + '#' + $g + '#' + (@($script:ModNewShown) -join ',') + '#' + [bool]$script:Store.state.active
}
# Which cards have 'Add': tools, and modules that are not already a fixed line or page (crosshair, keys, colours, graphics, PC boost).
function Test-ModuleCanAdd([string]$Id) {
    $m = Get-Module $Id; if (-not $m) { return $false }
    if (-not $m.Master) { return $true }
    return [bool](@(Get-HomeModuleChoices) -contains $Id)
}
function Sync-ModulesPage([switch]$IfChanged) {
    $u = $script:UI
    if (Test-Path Function:\Sync-PluginBox) { Sync-PluginBox }
    $sig = if ($IfChanged) { Get-ModulesSig } else { '' }
    if ($u.ModCards -and -not ($IfChanged -and $sig -eq $script:ModulesSig)) {
        $script:ModulesSig = Get-ModulesSig
        foreach ($id in @($u.ModCards.Keys)) {
            $m = Get-Module $id; $x = $u.ModCards[$id]
            $why = Get-ModuleBlockReason $id
            $added = (-not $why) -and $(if ($m.Master) { Test-ModuleAdded $id } else { Test-ModuleFavorite $id })
            $x.Card.Dim = [bool]$why; $x.Card.Reason = $(if ($why) { Get-ModuleBlockText $id } else { '' }); $x.Card.CanOpen = (-not $why) -and [bool]$m.Page
            $x.Card.Badge = if (-not $why -and @($script:ModNewShown | Select-Object -First $script:ModNewMax) -contains $id) { 'New' } elseif (-not $why -and $m.Rec) { Tx 'Recommended' } else { $null }   # i18n-ok
            $x.Card.Games = Get-ModuleCardGames $id
            if ($x.Heart) { $x.Heart.Visible = -not $why; $x.Heart.On = $added; $x.Card.Fav = $added }
            $x.Card.Invalidate()
        }
    }
}

# 'Add' / 'Added' on a card. A module joins Home (switch on) and its list page, or leaves both; a tool joins / leaves 'Your tools'.
function Invoke-ModuleAdd([string]$Id) {
    $m = Get-Module $Id; if (-not $m) { return }
    if ($m.Master) { Set-ModuleAdded $Id (-not (Test-ModuleAdded $Id)) }
    else { [void](Switch-ModuleFavorite $Id); Update-NavLayout }
    Sync-ModulesPage
    Set-ModulesLayout
}

# First open of a module that was not in use (from the Modules page, the sidebar or anywhere): it comes into use so its
# page works, but quietly: what it draws on screen starts hidden (crosshair, input overlays, stats overlay), so nothing
# appears just because a page was opened; the page's own switches decide from then on. Modules already in use (all
# the default ones, and anything that was on before) are not touched.
function Invoke-ModuleWake([string]$Id) {
    $m = Get-Module $Id
    if (-not $m -or $m.Core -or (Test-ModuleOn $Id) -or -not (Test-ModuleAvailable $Id)) { return }
    $p = $script:Cur; $s = $script:Store.settings
    try {
        switch ($Id) {
            'crosshair' { if ($p -and $p.PSObject.Properties['mCross'] -and $p.mCross) { $p.mCross = $false; Save-Working; if (Test-Path Function:\Sync-ModuleSwitches) { Sync-ModuleSwitches } } }
            'overlays' {
                if ($p -and $p.over -and (Test-Path Function:\Get-OverAllKinds)) {
                    $ch = $false
                    foreach ($k in @(Get-OverAllKinds)) { $it = Get-OverItem $k; if ($it -and $it.PSObject.Properties['on'] -and $it.on) { $it.on = $false; $ch = $true } }
                    if ($ch) { Save-Working; Save-Store }
                }
            }
            'stats' { foreach ($k in 'perfMonitor', 'perfShowFps') { if ($s.PSObject.Properties[$k] -and $s.$k -eq $true) { $s.$k = $false } } }
            # Optimization: nothing to turn off. Session history keeps its default (on): opening the page used to switch the
            # recording off behind the player's back, and the History tab then said "recording off" the first time.
        }
    } catch { Write-Log WARN "Module $Id first open: $($_.Exception.Message)" }
    if (-not (Set-ModuleEnabled $Id $true)) { return }
    $which = switch ($Id) { 'overlays' { 'overlays' } 'crosshair' { 'crosshair' } { $_ -in 'optimization', 'stats' } { 'perf' } default { '' } }
    if ($which -and (Test-Path Function:\Update-ExtraFeatures)) { Update-ExtraFeatures $which } else { Update-NavLayout }
}
# A page is shown: the module whose own page it is comes into use (Stats shares the Overlays page: Open-Module wakes it).
function Invoke-ModulePageOpened([string]$Page) {
    $m = Get-ModuleByNav $Page
    if ($m -and -not $m.Core -and $m.Page -eq $Page) { Invoke-ModuleWake $m.Id }
}

# Master switch clicked (store card or page header): the module turns on / off for real (src\core\Modules.ps1
# Set-ModuleActive), then everything that shows it follows. A refused change (Decor with nothing in it...) says why.
function Invoke-ModuleActiveSwitch([string]$Id) {
    $wasUse = Test-ModuleOn $Id
    if ((Test-AlwaysOn $Id) -and (Get-ModuleActive $Id)) { Set-ModuleSettingList 'alwaysOn' @(Get-AlwaysOnIds | Where-Object { $_ -ne $Id }); Save-Store }   # switched off by hand: no longer 'On all the time'
    $r = Switch-ModuleActive $Id
    if ($wasUse -ne (Test-ModuleOn $Id)) {   # it just came into use: its background part may start (hotkeys, ticks)
        $which = switch ($Id) { 'overlays' { 'overlays' } 'crosshair' { 'crosshair' } { $_ -in 'optimization', 'stats' } { 'perf' } default { '' } }
        if ($which -and (Test-Path Function:\Update-ExtraFeatures)) { Update-ExtraFeatures $which }
    }
    Sync-ModuleActiveUi
    if ($r.Message -and (Test-Path Function:\Show-Toast)) { Show-Toast $r.Message $(if (-not $r.Ok) { 2 } elseif ($r.Active) { 1 } else { 0 }) }
    if (-not $r.Ok -and $Id -eq 'decor' -and $script:CurrentPage -ne 'Decor') { Open-Module 'decor' }   # nothing to show yet: where to add it
    return $r
}
# Every master switch on screen in step with what runs (page header, list rows). Cheap: reads settings only.
function Sync-ModuleActiveUi {
    if (Test-Path Function:\Sync-ListPages) { Sync-ListPages }
    if (Test-Path Function:\Sync-ModuleHeaderPill) { Sync-ModuleHeaderPill }
}

# ---------- 'On screen' and 'Capture' (0.9.4): what is added, one row each, the same rows as on Home ----------
# On screen: crosshair, on-screen keys, the added modules drawn over the game, sound and recap. Switch = used (With
# Activate or Always, the chip says which); the row opens the module's page. '+ Add' opens the Library.
function Get-ListModuleIds([string]$Page) {
    if ($Page -eq 'CaptureList') { return @($script:CaptureModuleIds | Where-Object { Test-ModuleAdded $_ }) }
    $ids = @('crosshair', 'overlays' | Where-Object { Test-ModuleAvailable $_ })
    return @($ids + @(Get-HomeModules | Where-Object { $script:CaptureModuleIds -notcontains $_ -and $ids -notcontains $_ }))
}
function Build-ListPage($pg, [string]$Page, [string]$Title, [string]$Note) {
    $u = $script:UI
    Add-PageHeader $pg $Title
    $pg.AutoScroll = $true; if ('DarkScroll' -as [type]) { [DarkScroll]::Apply($pg) }
    [void](Add-Text $pg $Note 42 72 758 20 9 'Muted')
    $c = Add-Card $pg '' 40 100 760 120
    $rows = @()
    for ($i = 0; $i -lt 12; $i++) {
        $r = New-Object HomeRow; $r.Visible = $false; $c.Controls.Add($r); $rows += $r
        $r.Add_CheckedChanged({ if (-not $script:Loading -and $this.AccessibleName) { Set-HomeRowIncluded ([string]$this.AccessibleName) $this.Checked; Sync-ListPages } })
        $r.Add_ChipClicked({ param($s, $e) Invoke-HomeChip ([string]$s.AccessibleName) $e.Index $s $e.Bounds })
        $r.Add_OpenRequested({ if ($this.AccessibleName) { Open-HomeRow ([string]$this.AccessibleName) } })
        $r.Add_MouseUp({ param($s, $e) if ($e.Button -eq [Windows.Forms.MouseButtons]::Right -and $s.AccessibleName) { Show-HomeAddMenu $s $e.Location } })
    }
    $add = New-Object HomeRow; $add.IsAdd = $true; $add.Last = $true; $add.Title = (Tx 'Add a module'); $c.Controls.Add($add)
    $add.Add_OpenRequested({ Show-Page 'Modules' })
    if (-not $u.ListPages) { $u.ListPages = @{} }
    $u.ListPages[$Page] = @{ Page = $pg; Card = $c; Rows = $rows; Add = $add }
    $pg.Add_VisibleChanged({ if ($this.Visible) { Sync-ListPages } })
    Sync-ListPages
}
function Build-OnScreenPage($pg) { Build-ListPage $pg 'OnScreen' (Tx 'On screen') (Tx 'What FastConfig shows over your game. With Activate, or always.') }
function Build-CaptureListPage($pg) { Build-ListPage $pg 'CaptureList' (Tx 'Capture') (Tx 'Clips, videos and pictures of your game.') }
function Sync-ListPages {
    $u = $script:UI; if (-not $u.ListPages) { return }
    $was = $script:Loading; $script:Loading = $true
    try {
        foreach ($key in @($u.ListPages.Keys)) {
            $x = $u.ListPages[$key]; $ids = @(Get-ListModuleIds $key); $y = 6; $w = $x.Card.Width
            for ($i = 0; $i -lt $x.Rows.Count; $i++) {
                $r = $x.Rows[$i]
                if ($i -ge $ids.Count) { $r.Visible = $false; $r.AccessibleName = ''; continue }
                $id = [string]$ids[$i]; $m = Get-Module $id
                $r.AccessibleName = $id; $r.Icon = [string]$m.Icon; $r.SetBounds(0, $y, $w, 50); $r.Visible = $true
                $chips = @(); $menus = @()
                if ($id -eq 'crosshair') { $chips += (Get-HomeChipText 'cross'); $menus += $true }
                elseif ($id -eq 'overlays') { $chips += (Get-HomeChipText 'keys'); $menus += $true }
                if ($script:ScreenModuleIds -contains $id) { $chips += (Get-HomeModeText $id); $menus += $true }
                $note = ''
                if (-not $chips.Count) { $note = if (Test-HomeTileNeedsSetup $id) { Tx 'Add an item first' } else { Get-HomeOverValue $id $true } }
                $r.SetContent((Tx ([string]$m.Title)), [string[]]$chips, [bool[]]$menus, $note)
                $r.Checked = [bool](Test-HomeRowIncluded $id)
                $y += 50
            }
            $x.Add.SetBounds(0, $y, $w, 50); $y += 56
            if ($x.Card.Height -ne $y) { $x.Card.Height = $y; $x.Card.Invalidate() }
        }
    } finally { $script:Loading = $was }
}

# -Shots: the Library (Now playing added, one card hovered), the same page in a wider window, the sidebar collapsed and open,
# and a temporary item.
function Save-ModulesShots([string]$Dir) {
    if (-not (Test-Path Function:\Save-FormShot)) { return }
    $keepFav = @(Get-ModuleSettingList 'modulesFav'); $keepOn = @(Get-ModuleSettingList 'modulesOn'); $keepOff = @(Get-ModuleSettingList 'modulesOff')
    [void](Set-ModuleFavorite 'nowplaying' $true)
    Update-NavLayout; Show-Page 'Modules'; Sync-ModulesPage
    $snap = { foreach ($b in $script:Nav.Values) { $b.FinishSlide() }; foreach ($x in $script:UI.ModCards.Values) { $x.Card.Snap() }; foreach ($c in $script:UI.ModPartCards.Values) { $c.Snap() } }
    & $snap
    $hc = $script:UI.ModCards['crosshair'].Card; $hc.PoseHover($true)
    Save-FormShot $Dir 'Modules-store'   # i18n-ok
    $hc.PoseHover($false)
    $f = $script:Form; $was = $f.ClientSize
    try {
        $f.ClientSize = New-Object Drawing.Size 1300, 760; [Windows.Forms.Application]::DoEvents(); & $snap
        Save-FormShot $Dir 'Modules-wide'   # i18n-ok
    } finally { $f.ClientSize = $was; [Windows.Forms.Application]::DoEvents() }
    # only another game picked: Game greyed with the reason
    $s = $script:Store.settings; $keepG = $s.games; $keepP = $s.gameProfiles
    try {
        if (Test-Path Function:\New-GameProfile) {
            $s.gameProfiles = @(@($s.gameProfiles) + (New-GameProfile 'exe:cs2' 'Counter-Strike 2' 'C:\Games\cs2.exe')); $s.games = @('exe:cs2')   # i18n-ok
            Update-NavLayout; Show-Page 'Modules'; Sync-ModulesPage; & $snap
            Save-FormShot $Dir 'Modules-other-game'   # i18n-ok
        }
    } finally { $s.games = $keepG; $s.gameProfiles = $keepP; Update-NavLayout; Sync-ModulesPage }
    Show-Page 'Home'; & $snap
    Save-FormShot $Dir 'Sidebar'   # i18n-ok
    if ($script:SideRail) {
        Open-Module 'decor'; & $snap   # a page not in the menu: its temporary item, faded, highlighted
        $script:SideRail.Pinned = $true; $script:SideRail.SnapOpen($true); [Windows.Forms.Application]::DoEvents(); & $snap
        Save-FormShot $Dir 'Sidebar-open'   # i18n-ok
        $script:SideRail.Pinned = $false; $script:SideRail.SnapOpen($false)
        Show-Page 'Home'; & $snap
    }
    Set-ModuleSettingList 'modulesFav' $keepFav; Set-ModuleSettingList 'modulesOn' $keepOn; Set-ModuleSettingList 'modulesOff' $keepOff; Save-Store
    Update-NavLayout; Sync-ModulesPage
}
# ---------- Customise menu: one place to show / hide and reorder every tool and module ----------
# A panel over the page area with two lists, Tools then Modules (the sidebar order). Every change is saved and applied at
# once (sidebar, Home, Library hearts); Done closes it. Rows are one line (the name); a tool not in this build is left
# out. Storage: Set-MenuLayout / Reset-MenuLayout (src\core\Modules.ps1).
function Test-MenuEditorShown { [bool]($script:UI.MenuPanel -and -not $script:UI.MenuPanel.IsDisposed) }
function Show-MenuEditor {
    if (Test-MenuEditorShown) { $script:UI.MenuPanel.BringToFront(); return }
    $u = $script:UI
    $p = New-Object Windows.Forms.Panel; $p.Dock = 'Fill'; $p.BackColor = [Th]::Bg
    $script:Content.Controls.Add($p); $p.BringToFront(); $u.MenuPanel = $p
    [void](Add-PageHeader $p (Tx 'Customise sidebar'))
    foreach ($c in @(@('Tools', 40), @('Modules', 428))) { $l = Add-Text $p (Tx $c[0]) $c[1] 92 300 20 9.5 'Muted'; $l.Font = [Th]::Semi(9.5) }   # i18n-ok
    $sc = New-Object Windows.Forms.Panel; $sc.SetBounds(0, 118, 840, 486); $sc.AutoScroll = $true; [DarkScroll]::Apply($sc); $sc.BackColor = [Th]::Bg; $p.Controls.Add($sc)
    $u.MenuTools = New-Object MenuList; $u.MenuTools.SetBounds(40, 0, 372, 44); $sc.Controls.Add($u.MenuTools)
    $u.MenuMods = New-Object MenuList; $u.MenuMods.SetBounds(428, 0, 372, 44); $sc.Controls.Add($u.MenuMods)
    foreach ($l in @($u.MenuTools, $u.MenuMods)) { $l.Add_Changed({ Invoke-MenuEditorChanged }) }
    $u.MenuReset = Add-Btn $p (Tx 'Reset to default') 40 612 160 36 -Flat
    $u.MenuReset.Add_Click({ [void](Reset-MenuLayout); Update-NavLayout; Sync-MenuEditorUi; Sync-AfterMenuChange })
    $u.MenuDone = Add-Btn $p (Tx 'Done') 640 612 160 36 -Primary
    $u.MenuDone.Add_Click({ Close-MenuEditor })
    Sync-MenuEditorUi
}
function Sync-MenuEditorUi {
    $u = $script:UI; if (-not (Test-MenuEditorShown)) { return }
    $was = $script:Loading; $script:Loading = $true
    try {
        foreach ($pair in @(@($u.MenuTools, 'Tool'), @($u.MenuMods, 'Module'))) {   # i18n-ok
            $l = $pair[0]; $l.Clear()
            foreach ($e in @(Get-MenuEntries $pair[1] | Where-Object { $_.Why -ne 'Coming soon' })) { $l.AddRow($e.Id, (Tx $e.Title), '', $e.Icon, $(if ($e.Why) { Get-ModuleBlockText $e.Id } else { '' }), $e.Shown) }
        }
    } finally { $script:Loading = $was }
}
function Invoke-MenuEditorChanged {
    if ($script:Loading) { return }
    $u = $script:UI; if (-not (Test-MenuEditorShown)) { return }
    $order = @(@($u.MenuTools.Ids) + @($u.MenuMods.Ids)); $shown = @(@($u.MenuTools.ShownIds) + @($u.MenuMods.ShownIds))
    [void](Set-MenuLayout $order $shown)
    Update-NavLayout; Sync-AfterMenuChange
}
function Sync-AfterMenuChange {
    if (Test-Path Function:\Sync-ModulesPage) { Sync-ModulesPage }
    if (Test-Path Function:\Sync-HomeIfChanged) { Sync-HomeIfChanged }
}
function Close-MenuEditor {
    $u = $script:UI; if (-not $u.MenuPanel) { return }
    $p = $u.MenuPanel; $u.MenuPanel = $null; $u.MenuMods = $null; $u.MenuTools = $null
    try { $script:Content.Controls.Remove($p); $p.Dispose() } catch { }
}

# -Shots (Wave C): Home, sidebar open (as on hover), Modules, the menu editor, Settings top and bottom (+ Save-SettingsShots), first run steps.
function Save-WaveCShots([string]$Dir) {
    Show-Page 'Home'; Update-Ui; Save-FormShot $Dir 'C-Home'
    if ($script:SideRail) { $script:SideRail.Pinned = $true; $script:SideRail.SnapOpen($true); Save-FormShot $Dir 'C-Home-sidebar-open'; $script:SideRail.Pinned = $false; $script:SideRail.SnapOpen($false) }
    Show-Page 'Modules'; Save-FormShot $Dir 'C-Modules'
    Show-MenuEditor; Save-FormShot $Dir 'C-MenuEditor'; Close-MenuEditor
    Show-Page 'Settings'; Save-FormShot $Dir 'C-Settings-top'
    $pg = Get-Page 'Settings'   # i18n-ok
    if ($pg) { $pg.AutoScrollPosition = New-Object Drawing.Point 0, 420; Save-FormShot $Dir 'C-Settings-mid'; $pg.AutoScrollPosition = New-Object Drawing.Point 0, 5000; Save-FormShot $Dir 'C-Settings-bottom'; $pg.AutoScrollPosition = New-Object Drawing.Point 0, 0 }
    if (Test-Path Function:\Save-SettingsShots) { Save-SettingsShots $Dir }   # the new sections at 1040 x 700 and a big window, the theme creator, What's new, Advanced (src\app\SettingsPage.ps1)
    $script:Store.settings.firstRunDone = $false
    Show-Page 'Home'; Show-FirstRun; Select-FirstRunTile 'fortnite'; Save-FormShot $Dir 'C-FirstRun-1'
    Close-FirstRun; Show-FirstRun -Edit; $script:UI.FrSearch.Text = 'a'; Save-FormShot $Dir 'C-Settings-add-game'; $script:UI.FrSearch.Text = ''; Close-FirstRun; Show-FirstRun
    Set-FirstRunStep 'games'; Save-FormShot $Dir 'C-FirstRun-games'   # Fortnite on, Add a game (.exe), none other yet
    Select-FirstRunTile 'fortnite'; Save-FormShot $Dir 'C-FirstRun-games-none'; Select-FirstRunTile 'fortnite'
    $script:FrPending['exe:mygame'] = [pscustomobject]@{ Name = 'My Game'; Path = 'C:\mygame.exe' }; $script:FrSel.Add('exe:mygame'); $script:FrSel.Add('valorant'); $script:FrSel.Add('cs2'); Update-FirstRunTiles; Save-FormShot $Dir 'C-FirstRun-games-picked'
    $script:FrSel.Clear(); $script:FrSel.Add('fortnite'); $script:FrPending.Clear()
    Set-FirstRunStep 'screen'; Save-FormShot $Dir 'C-FirstRun-2'
    Set-FirstRunStep 'input'; Save-FormShot $Dir 'C-FirstRun-3'
    Set-FirstRunStep 'final'; Save-FormShot $Dir 'C-FirstRun-4'
    Invoke-FirstRunDone; Save-FormShot $Dir 'C-FirstRun-finish'
    Close-FirstRun; Show-Page 'Home'
}