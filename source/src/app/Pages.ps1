# Home page and the preset tools (New / Rename / Duplicate / Delete / Reset / Share), used by Home, the Presets editor
# (WP3) and the Game page (WP5). Loaded AFTER MainWindow.ps1: a function defined here replaces the one of the same name.
# Layout (0.9.4, docs\AUDIT-LOGIQUE-0.9.3.1.md 2.2): state + the one Activate / Back to normal button, the rendering mode,
# then one list "With Activate" in a fixed order (Fortnite, stretched screen, colours, PC boost, crosshair, on-screen keys,
# added modules, + Add a module), each line with its one setting, its switch and its page; the preset is a chip on the left.

# ---------------- HOME ----------------
function Build-HomePage($pg) {
    $u = $script:UI
    $u.HomePage = $pg
    # Left column (docs\looks\v2.html): Active = solid accent block with a slanted edge, Normal = a thin rule. HeroPanel draws
    # the texts; the labels below stay (hidden) as the source Update-Ui writes into.
    $hero = New-Object HeroPanel; $hero.Dock = 'Left'; $hero.Width = 340; $pg.Controls.Add($hero); $u.HomeHero = $hero
    $hero.Add_PresetClicked({ Show-HomePresetMenu })
    $hero.Add_HintClicked({ Show-Page 'QuickMenu' })   # the line under the button ("F8 opens the quick menu") opens the Quick menu page
    $u.Dot = New-Object StatusDot; $u.Dot.Visible = $false; $hero.Controls.Add($u.Dot)
    $u.StateTitle = Add-Text $hero (Tx 'Normal' -C state) 0 0 10 10 10 'Text'; $u.StateTitle.Visible = $false
    $u.StateSub = Add-Text $hero '' 0 0 10 10 10 'Muted'; $u.StateSub.Visible = $false
    $u.Reason = Add-Text $hero '' 0 0 10 10 10 'Muted'; $u.Reason.Visible = $false
    $u.MainBtn = Add-PrimaryBtn $hero (Tx 'Activate') 32 560 246 56
    $u.MainBtn.Font = [Th]::H(13)
    $u.MainBtn.Add_Click({ Invoke-MainButton })
    $u.LaunchBtn = Add-Btn $hero (Tx 'Launch Fortnite') 32 500 246 42 -NoSnap
    $u.LaunchBtn.Visible = $false
    $u.LaunchBtn.Add_Click({ Invoke-UiLaunchFortnite })
    $hero.Add_Resize({ Set-HeroLayout })
    $u.HeroLine = New-Object DrawLine; $u.HeroLine.Visible = $false; $pg.Controls.Add($u.HeroLine)

    # Right: "On with Activate", N of M, a 2 px rule, then the flat rows
    $right = New-Object Windows.Forms.Panel; $right.Dock = 'Fill'; $right.BackColor = $pg.BackColor; $pg.Controls.Add($right); $right.BringToFront(); $u.HomeRight = $right
    $right.AutoScroll = $true; [DarkScroll]::Apply($right)
    # rendering mode (Fortnite): first thing on the right, visible without opening anything
    $rb = New-Object Windows.Forms.Panel; $rb.BackColor = $pg.BackColor; $rb.SetBounds(30, 20, 400, 100); $right.Controls.Add($rb)
    $u.HomeRend = $null
    if (Test-FortnitePart) { $u.HomeRend = Add-RendererControls $rb 0 0 400; $u.HomeRend | Add-Member -NotePropertyName Box -NotePropertyValue $rb } else { $rb.Visible = $false }
    $rb.Add_Resize({ $r = $script:UI.HomeRend; if ($r) { $r.Seg.Width = $this.ClientSize.Width; $r.Note.Width = $this.ClientSize.Width; $r.Seg.Invalidate() } })
    # Automatic (this game): the one place for "activate when it starts / back to normal when it closes"
    $au = New-Object Windows.Forms.Panel; $au.BackColor = $pg.BackColor; $au.SetBounds(30, 126, 400, 62); $right.Controls.Add($au); $u.HomeAuto = $au
    $script:HomeAutoGame = ''   # a rebuilt page gets its caption again
    $u.HomeAutoCap = Add-Text $au '' 0 0 400 22 9.5 'Text' -Bold
    $u.HomeAutoOn = Add-Switch $au (Tx 'Activate when it starts') 0 28 270
    $u.HomeAutoOn.Add_CheckedChanged({ if (-not $script:Loading) { Set-HomeAuto 'autoActivate' ([bool]$this.Checked) } })
    $u.HomeAutoOff = Add-Switch $au (Tx 'Back to normal when it closes') 280 28 290
    $u.HomeAutoOff.Add_CheckedChanged({ if (-not $script:Loading) { Set-HomeAuto 'autoRevert' ([bool]$this.Checked) } })
    $au.Add_Resize({ $u = $script:UI; if ($u.HomeAutoOff) { $half = [int]($this.ClientSize.Width / 2); $u.HomeAutoCap.Width = $this.ClientSize.Width; $u.HomeAutoOn.Width = $half - 4; $u.HomeAutoOff.Left = $half; $u.HomeAutoOff.Width = $half } })
    $u.HomeHead = New-Object SectionHead; $u.HomeHead.Text = (Tx 'With Activate'); $u.HomeHead.SetBounds(30, 22, 400, 44); $right.Controls.Add($u.HomeHead)
    $u.HomeListCap = $u.HomeHead
    $u.HomePresetChip = New-Object DropChip; $u.HomePresetChip.Label = (Tx 'Preset'); $u.HomePresetChip.Visible = $false; $u.HomePresetChip.SetBounds(0, 0, 160, 30); $right.Controls.Add($u.HomePresetChip)
    $c = New-Object Windows.Forms.Panel; $c.BackColor = $pg.BackColor; $c.SetBounds(30, 70, 400, 400); $right.Controls.Add($c); $u.HomeParts = $c
    $right.Add_Resize({ Set-HomeRightLayout })
    $defs = @(
        @{ k = 'ModGfx'; kind = 'gfx'; icon = 'graphics'; p = '' },
        @{ k = 'ModStretch'; kind = 'stretch'; icon = 'stretch'; p = 'mStretch' },
        @{ k = 'ModColors'; kind = 'colours'; icon = 'colours'; p = '' },
        @{ k = 'HomeBoost'; kind = 'boost'; icon = 'optimization'; p = '' },
        @{ k = 'HomeCross'; kind = 'crosshair'; icon = 'crosshair'; p = '' },
        @{ k = 'HomeOver'; kind = 'overlays'; icon = 'overlays'; p = '' })
    $u.HomeRows = @()
    foreach ($d in $defs) {
        $r = New-Object HomeRow; $r.Icon = $d.icon; $r.AccessibleName = $d.kind; $c.Controls.Add($r)
        $u[$d.k] = $r; $u.HomeRows += $r
        if ($d.p) { Bind-Switch $r $d.p { Sync-ModuleSwitches; Update-HomeRows; Update-Ui; Invoke-HomeLiveApply } }
        else { $r.Add_CheckedChanged({ if (-not $script:Loading) { Set-HomeRowIncluded ([string]$this.AccessibleName) $this.Checked } }) }
        $r.Add_ChipClicked({ param($s, $e) Invoke-HomeChip ([string]$s.AccessibleName) $e.Index $s $e.Bounds })
        $r.Add_OpenRequested({ Open-HomeRow ([string]$this.AccessibleName) })
    }
    # added modules (Decor, Now playing, Clips...), then "+ Add a module"
    $u.HomeExtra = @()
    for ($i = 0; $i -lt 12; $i++) {
        $r = New-Object HomeRow; $r.Visible = $false; $c.Controls.Add($r); $u.HomeExtra += $r
        $r.Add_CheckedChanged({ if (-not $script:Loading -and $this.AccessibleName) { Set-HomeRowIncluded ([string]$this.AccessibleName) $this.Checked } })
        $r.Add_ChipClicked({ param($s, $e) Invoke-HomeChip ([string]$s.AccessibleName) $e.Index $s $e.Bounds })
        $r.Add_OpenRequested({ if ($this.AccessibleName) { Open-HomeRow ([string]$this.AccessibleName) } })
        $r.Add_MouseUp({ param($s, $e) if ($e.Button -eq [Windows.Forms.MouseButtons]::Right -and $s.AccessibleName) { Show-HomeAddMenu $s $e.Location } })
    }
    $u.HomeAdd = New-Object HomeRow; $u.HomeAdd.IsAdd = $true; $u.HomeAdd.Last = $true; $u.HomeAdd.Title = (Tx 'Add a module'); $c.Controls.Add($u.HomeAdd)
    $u.HomeAdd.Add_OpenRequested({ Show-Page 'Modules' })

    # the game chip's first sync asks for a layout (several times): one pass at the end of the build is enough
    $script:HomeRendShown = $true; $script:HeroLaunch = $false
    $script:HomeBuilding = $true
    try { if (Test-Path Function:\Add-HomeGameSelector) { Add-HomeGameSelector $hero } }   # game chip, several games picked
    finally { $script:HomeBuilding = $false }
    $u.HomeTip = New-Object Windows.Forms.ToolTip
    if (Test-Path Function:\Add-UpdateBanner) { Add-UpdateBanner $pg }   # 'Update x available' pill, only when a newer version is known (src\app\Updater.ps1)
    $pg.Add_VisibleChanged({ if ($this.Visible -and $script:HomeDirty) { $script:HomeDirty = $false; Update-HomeLayout } })   # shown again: full refresh
    Update-HomeLayout
}

# Home left column: the button at the bottom, the hint under it (HeroPanel.ButtonTop).
function Set-HeroLayout {
    $u = $script:UI; $h = $u.HomeHero; if (-not $h -or -not $u.MainBtn) { return }
    $k = $h.DeviceDpi / 96.0; if ($k -le 0) { $k = 1 }
    $bh = [int](56 * $k); $top = $h.Height - [int](30 * $k) - [int](28 * $k) - $bh
    $u.MainBtn.SetBounds([int](32 * $k), $top, [int]($h.Width - $h.Slant - 30 * $k - 32 * $k), $bh)
    if ($u.LaunchBtn -and $script:HeroLaunch) {   # above the main button, the hero's texts stop over it
        $lh = [int](42 * $k); $top -= $lh + [int](10 * $k)
        $u.LaunchBtn.SetBounds($u.MainBtn.Left, $top, $u.MainBtn.Width, $lh)
    }
    $h.ButtonTop = $top; $h.Invalidate()
}
# Home right column: head and list as wide as the column (rows re-laid out to the new width).
function Set-HomeRightLayout([switch]$Glide) {
    $u = $script:UI; $r = $u.HomeRight; if (-not $r -or -not $u.HomeParts) { return }
    # a big window (0.9.1, resizable): the list keeps a readable width (960 px at most) and sits in the middle of its column,
    # so the switches never end up two thousand pixels from their labels
    $avail = [Math]::Max(300, $r.ClientSize.Width - 30 - 34)
    $w = [Math]::Min(960, $avail); $x0 = 30 + [int](($avail - $w) / 2)
    $y = 20 + $r.AutoScrollPosition.Y
    if ($u.HomeRend -and $script:HomeRendShown) {
        $u.HomeRend.Box.SetBounds($x0, $y, $w, $u.HomeRend.Box.Height); $y += $u.HomeRend.Box.Height + 6
    }
    if ($u.HomeAuto) { $u.HomeAuto.SetBounds($x0, $y, $w, 62); $y += 68 }
    if ($Glide) {   # one line more or less: the list slides to its new place (src\ui\Fx.cs)
        $u.HomeHead.SetBounds($x0, $u.HomeHead.Top, $w, 44); if ($u.HomeParts.Left -ne $x0) { $u.HomeParts.Left = $x0 }; [Fx]::Glide($u.HomeHead, $y); [Fx]::Glide($u.HomeParts, $y + 40)
    } else {
        [Fx]::Still($u.HomeHead); [Fx]::Still($u.HomeParts)
        $u.HomeHead.SetBounds($x0, $y, $w, 44); $u.HomeParts.Location = New-Object Drawing.Point $x0, ($y + 40)
    }
    if ($u.HomeParts.Width -ne $w) { $u.HomeParts.Width = $w; foreach ($x in $u.HomeParts.Controls) { $x.Width = $w; $x.Invalidate() } }
}
# A flat button kept against its right edge, widened when its (translated) text needs it.
function Set-HomeButtonWidth($Btn, [int]$Right, [int]$Min) {
    $w = [Math]::Max($Min, [Windows.Forms.TextRenderer]::MeasureText([string]$Btn.Text, $Btn.Font).Width + 12)
    $Btn.SetBounds($Right - $w, $Btn.Top, $w, $Btn.Height)
}

function Invoke-MainButton { if (Test-ToggleTooSoon) { return }; if ($script:Store.state.active) { Invoke-UiDeactivate } else { Invoke-UiActivate } }
function Open-HomeMenuEditor { if (Test-Path Function:\Show-MenuEditor) { Show-MenuEditor } else { Show-Page 'Modules' } }

# The Presets editor, on a tab ('Screen', 'Colours', 'Graphics', 'Boost'; '' = its first) and for a preset ('' = the selected one).
# The editor (WP3) reads the tab with Pop-PendingPageTab 'Presets' and the preset with Pop-PresetEditTarget.
$script:PresetEditTarget = ''
function Open-PresetEditor([string]$Tab = '', [string]$Name = '') {
    if (Test-Path Function:\Show-PresetEditor) { Show-PresetEditor $Name $Tab; return }   # WP3 editor
    $script:PresetEditTarget = $Name
    $script:PendingPageTab = if ($Tab) { [pscustomobject]@{ Page = 'Presets'; Tab = $Tab } } else { $null }
    Show-Page 'Presets'
}
function Pop-PresetEditTarget { $n = [string]$script:PresetEditTarget; $script:PresetEditTarget = ''; return $n }

# ---- modules in the Home list ----
# Included = in the active game's Activate list (Get-ActivateModuleIds). While Active the switch also shows / hides the module
# at once, and Back to normal hides what it showed (modulesMemo.activated). The list is also kept with the preset
# (settings.presetModules), so a preset loads its own list.
function Get-HomeGameId { if (Test-Path Function:\Get-ActiveGameId) { return (Get-ActiveGameId) }; return 'fortnite' }
function Test-HomeModuleIncluded([string]$Id) {
    if ((Test-Path Function:\Get-SplitGroup) -and (Get-SplitGroup $Id)) { return [bool](Test-SplitGroupOn $Id) }   # grouped modules: at least one line on
    return (@(Get-ActivateModuleIds (Get-HomeGameId)) -contains $Id)
}
function Set-HomeModuleIncluded([string]$Id, [bool]$On) {
    if ((Test-Path Function:\Get-SplitGroup) -and (Get-SplitGroup $Id)) {   # a grouped module's switch = all its lines (src\core\SplitModules.ps1)
        $r = Set-SplitGroupOn $Id $On
        if (-not $r.Ok -and $r.Message) { Show-Toast $r.Message 2 }
        if (Test-Path Function:\Sync-ModuleSwitches) { Sync-ModuleSwitches }
        Update-HomeRows; Update-Ui
        return
    }
    $gid = Get-HomeGameId
    $ids = @(Get-ActivateModuleIds $gid | Where-Object { $_ -ne $Id })
    if ($On) { $ids += $Id }
    # switched off, still on the list (the Library's 'Added')
    if (-not $On -and @($script:Store.settings.homeModules) -notcontains $Id -and $script:HomeBuiltinIds -notcontains $Id -and (Get-HomeModuleChoices) -contains $Id) { $script:Store.settings.homeModules = @(@($script:Store.settings.homeModules) + $Id) }
    Set-ActivateModuleIds $ids $gid
    Save-PresetModules
    $memo = Get-ModuleMemo
    if (-not $On) { Set-ModProp $memo 'restore' @(Get-ModuleMemoList 'restore' | Where-Object { $_ -ne $Id }) }   # not brought back by the next Activate
    if ($script:Store.state.active -and -not $script:Busy -and (Test-ModuleHasMaster $Id)) {
        if ($On -and -not (Get-ModuleActive $Id)) {
            $r = Set-ModuleActive $Id $true
            if ($r.Active) { Set-ModProp $memo 'activated' @(@(Get-ModuleMemoList 'activated') + $Id | Select-Object -Unique) }
            elseif ($r.Message) { Show-Toast $r.Message 2 }
        } elseif (-not $On -and -not (Test-AlwaysOn $Id) -and (Get-ModuleActive $Id)) {
            [void](Set-ModuleActive $Id $false)
            Set-ModProp $memo 'activated' @(Get-ModuleMemoList 'activated' | Where-Object { $_ -ne $Id })
        }
        Sync-ModuleWindows @($Id)
        if (Test-Path Function:\Sync-ModuleActiveUi) { try { Sync-ModuleActiveUi } catch { } }
    }
    Save-Store
    Update-HomeRows; Update-Ui
}

# ---------- 'With Activate': one switch per thing (0.9.4) ----------
# A Home row's switch. 'gfx' is Fortnite (graphics and performance lines), 'boost' the whole PC boost list, a module drawn
# on screen also has the mode 'Always' (on in Normal and Active).
function Set-HomeRowIncluded([string]$Id, [bool]$On) {
    switch ($Id) {
        'gfx' { Set-FortniteIncluded $On }
        'boost' { Set-BoostIncluded $On }
        default {
            if ($script:ScreenModuleIds -contains $Id) { Set-ModuleMode $Id $(if (-not $On) { 'off' } elseif (Test-AlwaysOn $Id) { 'always' } else { 'activate' }) -KeepShown }
            else { Set-HomeModuleIncluded $Id $On }
        }
    }
}
function Test-HomeRowIncluded([string]$Id) {
    switch ($Id) {
        'gfx' { return (Test-FortniteIncluded) }
        'boost' { return (Test-BoostIncluded) }
        'stretch' { return [bool]$script:Cur.mStretch }
        default { return [bool]((Test-AlwaysOn $Id) -or (Test-HomeModuleIncluded $Id)) }
    }
}
$script:BoostGroupIds = @('boostcpu', 'boostwin', 'boostnet')
# The tweaks Activate switches on (the list read once: Test-SplitPartOn per tweak cost 30 ms on every refresh of Home).
function Get-BoostPartsOn {
    $inc = @(Get-ActivateModuleIds (Get-HomeGameId))
    foreach ($g in $script:BoostGroupIds) { foreach ($p in (Get-SplitGroup $g).Parts) { if ($inc -contains $p) { $p } } }
}
function Test-BoostIncluded { return [bool](@(Get-BoostPartsOn).Count) }
# Off remembers the tweaks; on puts them back (nothing remembered: the recommended ones).
function Set-BoostIncluded([bool]$On) {
    if ($On) {
        $any = @($script:BoostGroupIds | Where-Object { @(Get-ModuleMemoList $_).Count })
        if (-not $any.Count) { $any = $script:BoostGroupIds }
        foreach ($g in $any) { [void](Set-SplitGroupOn $g $true) }
    } else { foreach ($g in $script:BoostGroupIds) { if (Test-SplitGroupOn $g) { [void](Set-SplitGroupOn $g $false) } } }
    if (Test-Path Function:\Sync-PcBoostPage) { Sync-PcBoostPage }
    Update-HomeRows; Update-Ui
}
# 'always' | 'activate' | 'off' for a module drawn on screen.
function Get-ModuleMode([string]$Id) { if (Test-AlwaysOn $Id) { return 'always' }; if (Test-HomeModuleIncluded $Id) { return 'activate' }; return 'off' }
# -KeepShown: a Home switch off leaves what is shown by hand right now; the mode buttons of a page hide it.
function Set-ModuleMode([string]$Id, [string]$Mode, [switch]$KeepShown) {
    $script:HomeDirty = $true
    $was = Get-ModuleMode $Id
    if ($Mode -eq 'always') { Set-HomeAlways $Id $true; return }
    if ($was -eq 'always') { Set-HomeAlways $Id $false }
    if ($Mode -eq 'activate') { Set-HomeModuleIncluded $Id $true; return }
    Set-HomeModuleIncluded $Id $false
    if (-not $KeepShown -and (Test-ModuleHasMaster $Id) -and (Get-ModuleActive $Id)) { [void](Set-ModuleActive $Id $false); Sync-ModuleWindows @($Id) }
    Update-HomeRows; Update-Ui
}
# Added to Home and its list page (switch on) / removed from everywhere (nothing of it stays on).
function Set-ModuleAdded([string]$Id, [bool]$On) {
    $s = $script:Store.settings
    if ($On) {
        if (@($s.homeModules) -notcontains $Id) { $s.homeModules = @(@($s.homeModules) + $Id) }
        Set-HomeModuleIncluded $Id $true
    } else {
        if (Test-AlwaysOn $Id) { Set-HomeAlways $Id $false }
        if (Test-HomeModuleIncluded $Id) { Set-HomeModuleIncluded $Id $false }
        if ((Test-ModuleHasMaster $Id) -and (Get-ModuleActive $Id)) { [void](Set-ModuleActive $Id $false); Sync-ModuleWindows @($Id) }
        $s.homeModules = @(@($s.homeModules) | Where-Object { $_ -ne $Id })
        [void](Set-ModuleFavorite $Id $false)
        Set-ModuleSettingList 'modulesActive' @(Get-ModuleSettingList 'modulesActive' | Where-Object { $_ -ne $Id })
    }
    Save-Store
    Update-HomeLayout
    if (Test-Path Function:\Update-NavLayout) { Update-NavLayout }
}

# The list saved with the selected preset.
function Save-PresetModules {
    $s = $script:Store.settings; $n = [string]$script:Cur.name; if (-not $n) { return }
    $l = @(@($s.presetModules) | Where-Object { $_ -and [string]$_.name -ne $n })
    $l += [pscustomobject]@{ name = $n; ids = @(Get-ActivateModuleIds (Get-HomeGameId)) }
    $s.presetModules = @($l)
}
# A preset was loaded (Open-Preset): its saved list becomes the Activate list. A preset never saved with a list keeps the
# current one. While Active, what the new list adds is shown and what it drops is hidden (only what Activate showed).
function Use-PresetModules([string]$Name) {
    $e = @(@($script:Store.settings.presetModules) | Where-Object { $_ -and [string]$_.name -eq $Name }) | Select-Object -First 1
    if (-not $e) {
        # a preset that came with PC boost on (mBoost: a friend's share code, an older backup) and never had a list: the recommended parts
        $np = if (Test-Path Function:\Get-PresetByName) { Get-PresetByName $Name } else { $null }
        if ($np -and (Test-ModTrue (Get-ModProp $np 'mBoost')) -and (Test-Path Function:\Set-PresetBoostIncluded) -and [string]$script:Cur.name -eq $Name) { Set-PresetBoostIncluded $script:Cur $true }
        Save-PresetModules; return
    }
    $want = @(ConvertTo-ActivateModuleList @($e.ids))
    $gid = Get-HomeGameId
    $had = @(Get-ActivateModuleIds $gid)
    if ((($had | Sort-Object) -join ',') -eq (($want | Sort-Object) -join ',')) { return }
    Set-ActivateModuleIds $want $gid
    if ($script:Store.state.active) {
        foreach ($id in @($want | Where-Object { $had -notcontains $_ })) { if ((Test-ModuleAvailable $id) -and (Test-HomeHeart $id $gid) -and -not (Get-ModuleActive $id)) { $r = Set-ModuleActive $id $true; if ($r.Active) { Set-ModProp (Get-ModuleMemo) 'activated' @(@(Get-ModuleMemoList 'activated') + $id | Select-Object -Unique) } } }
        foreach ($id in @($had | Where-Object { $want -notcontains $_ -and -not (Test-AlwaysOn $_) -and @(Get-ModuleMemoList 'activated') -contains $_ })) {
            [void](Set-ModuleActive $id $false); Set-ModProp (Get-ModuleMemo) 'activated' @(Get-ModuleMemoList 'activated' | Where-Object { $_ -ne $id })
        }
        Sync-ModuleWindows
    }
    Save-Store
    Update-HomeRows
}
# Modules that can be added below the built-in lines (settings.homeModules).
function Get-HomeModuleChoices { @(Get-StoreModules | Where-Object { $_.Kind -eq 'Module' -and $_.Master -and @('crosshair', 'overlays', 'colours', 'gfx', 'gfxperf', 'boostcpu', 'boostwin', 'boostnet') -notcontains $_.Id -and -not (Get-BoostModuleDef $_.Id) -and (Test-ModuleAvailable $_.Id) } | ForEach-Object { [string]$_.Id }) }
function Get-HomeModules {
    $ok = @(Get-HomeModuleChoices)
    $first = @(@($script:Store.settings.homeModules) | Where-Object { $_ -is [string] -and $ok -contains $_ })
    return @(@($first) + @($ok | Where-Object { $first -notcontains $_ -and (Test-ModuleAdded $_) }) | Select-Object -Unique)
}
# 'On all the time': on in Normal and Active, kept through Back to normal and a restart.
function Set-HomeAlways([string]$Id, [bool]$On) {
    if ($script:ScreenModuleIds -notcontains $Id) { return }
    $s = $script:Store.settings
    $s.alwaysOn = @(@(Get-AlwaysOnIds | Where-Object { $_ -ne $Id }) + $(if ($On) { $Id }))
    $memo = Get-ModuleMemo
    if ($On) {
        if (-not (Get-ModuleActive $Id)) {
            $r = Set-ModuleActive $Id $true
            if (-not $r.Active) { $s.alwaysOn = @(Get-AlwaysOnIds | Where-Object { $_ -ne $Id }); if ($r.Message) { Show-Toast $r.Message 2 } }
        }
        foreach ($k in 'activated', 'restore') { Set-ModProp $memo $k @(Get-ModuleMemoList $k | Where-Object { $_ -ne $Id }) }
    } elseif ($script:Store.state.active -and (Test-HomeModuleIncluded $Id) -and (Test-HomeHeart $Id)) {
        Set-ModProp $memo 'activated' @(@(Get-ModuleMemoList 'activated') + $Id | Select-Object -Unique)   # Activate keeps it; Back to normal ends it
    } elseif (Get-ModuleActive $Id) { [void](Set-ModuleActive $Id $false) }
    Save-Store
    if (Test-Path Function:\Update-CrossAuto) { Update-CrossAuto -Force }
    if (Test-Path Function:\Update-OverlayWindows) { Update-OverlayWindows }
    Sync-ModuleWindows @($Id)
    Update-HomeRows; Update-Ui
}
function Show-HomeAddMenu($Ctl, $Pt) {
    if ($script:Headless) { return }
    $m = New-Object Windows.Forms.ContextMenuStrip
    $mi = $m.Items.Add((Tx 'Remove from Home')); $mi.Tag = [string]$Ctl.AccessibleName
    $mi.Add_Click({ Set-ModuleAdded ([string]$this.Tag) $false })
    $lib = $m.Items.Add((Tx 'Open the Library')); $lib.Add_Click({ Show-Page 'Modules' })
    $m.Show($Ctl, $Pt)
}

# A row clicked outside its chips and switch: that thing's own page.
function Open-HomeRow([string]$Kind) {
    switch ($Kind) {
        'stretch' { Open-PresetEditor 'Screen' }   # i18n-ok
        'gfx' { Show-Page 'Game' }   # i18n-ok
        'boost' { Show-Page 'PcBoost' }   # i18n-ok
        default { Open-Module $Kind }
    }
}

# Active and something changed: applied again at once. Colours alone: only the colours (no screen change). The rest: the
# preset is applied again (the resolution only moves if it changed, graphics wait for Fortnite when it is open). Never a
# Back to normal: nothing left to apply just means the screen is normal while FastConfig stays Active.
function Invoke-HomeLiveApply([string]$Family = '') {
    if (-not $script:Store.state.active -or $script:Busy -or $script:Loading) { return }
    if ($Family -eq 'colours') {
        $h = Get-HeartedProfile $script:Cur
        $cv = if ($h.mColors) { Get-ColourValues $h } else { [pscustomobject]@{ Bri = 0; Con = 100; Gam = 100; Vib = 0 } }
        [void](Set-ImageAdjust ([int]$cv.Bri) ([int]$cv.Con) ([int]$cv.Gam))
        if (Test-Path Function:\Set-Vibrance) { [void](Set-Vibrance ([int]$cv.Vib)) }
        if (Test-Path Function:\Register-ImageChange) { Register-ImageChange }
        return
    }
    [void](Invoke-UiSwitchPreset -Quiet)
}

# Colour change as ids (English words, never shown as they are).
function Get-ColourIds([int]$Bri, [int]$Con, [int]$Gam) {
    $b = $Bri / 100.0; $c = $Con / 100.0; $g = [Math]::Max(0.1, $Gam / 100.0)
    $d = 0.0; foreach ($x in 0.25, 0.5, 0.75) { $v = [Math]::Pow($x, 1.0 / $g); $v = ($v - 0.5) * $c + 0.5 + $b; $d += ([Math]::Min(1.0, [Math]::Max(0.0, $v)) - $x) / 3 }
    $w = @()
    if ($d -gt 0.012) { $w += 'brighter' } elseif ($d -lt -0.012) { $w += 'darker' }
    if ($c -gt 1.02) { $w += 'punchier' } elseif ($c -lt 0.98) { $w += 'softer' }
    if (-not $w.Count -and ($Bri -ne 0 -or $Con -ne 100 -or $Gam -ne 100)) { $w = @('slightly changed') }   # i18n-ok
    return $w
}
# Colour change in one or two words ('' = none): "Brighter, punchier", "Darker", "Softer"...
function Get-ColourWord([int]$Bri, [int]$Con, [int]$Gam) {
    $words = @('brighter', 'darker', 'punchier', 'softer', 'slightly changed')   # i18n: keys#colour
    $ids = @(Get-ColourIds $Bri $Con $Gam)
    if (-not $ids.Count) { return '' }
    $s = @($ids | ForEach-Object { Tx $_ -C colour }) -join ', '
    return $s.Substring(0, 1).ToUpper() + $s.Substring(1)
}
function Get-ResText([string]$Res) { return ($Res -replace 'x', [string][char]0x00D7) }
# "1440×1080 stretched" / "1440×1080, black bars" (+ " · 240 Hz").
function Get-StretchText($P) {
    if (-not [string]$P.res) { return '' }
    $r = Get-ResText ([string]$P.res)
    $t = if (Test-PresetStretchFill $P) { Tx '{0} stretched' $r } else { Tx '{0}, black bars' $r }
    if ([int]$P.hz -gt 0) { $t += " $([char]0x00B7) $($P.hz) Hz" }   # i18n-ok
    return $t
}
# At most two parts: "Low · 240 fps cap" (the window mode lives in the editor, the rendering mode on Home / the Fortnite page).
function Get-GfxText($P) {
    $q = Tx (Get-QualityName ([int]$P.gq)) -C quality
    $l = @($(if (Test-ProfileCustomQuality $P) { Tx '{0} (custom)' $q } else { $q }))
    if ([int]$P.gfps -gt 0) { $l += (Tx '{0} fps cap' $P.gfps) }
    return ($l -join " $([char]0x00B7) ")
}
# PC boost row value: what the boost list does, in two or three words.
function Get-BoostText {
    $s = $script:Store.settings; $l = @()
    if (Test-ModTrue (Get-ModProp $s 'perfPower')) { $l += (Tx 'Power plan') }
    if (Test-ModTrue (Get-ModProp $s 'perfDnd')) { $l += (Tx 'Do not disturb') }
    if (Test-ModTrue (Get-ModProp $s 'perfPriority')) { $l += (Tx 'Priority' -C boost) }
    if (Test-ModTrue (Get-ModProp $s 'optKill')) { $l += (Tx 'Closes apps') }
    if (-not $l.Count) { return (Tx 'Recommended tweaks') }
    if ($l.Count -gt 3) { $l = @($l[0..2]) }
    return ($l -join ', ')
}
# A preset card's two lines, only what differs from normal: "Stretched 1440×1080" / "Brighter colours · Low graphics".
function Get-PresetPlain($P, [string]$GameId = '') {
    $h = Get-PresetParts $P $GameId
    $l = @()
    $colourText = ''; $short = $false
    if ($h.Stretch) { $r = Get-ResText ([string]$P.res); $l += $(if (Test-PresetStretchFill $P) { Tx 'Stretched {0}' $r } else { Tx 'Black bars {0}' $r }) }
    if ($h.Colors) {
        $id = [string](@(Get-ColourIds ([int]$P.bri) ([int]$P.con) ([int]$P.gam))[0])
        $colourText = switch ($id) {
            'brighter' { Tx 'Brighter colours' }
            'darker' { Tx 'Darker colours' }
            'punchier' { Tx 'Punchier colours' }
            'softer' { Tx 'Softer colours' }
            default { Tx 'Slightly changed colours' }
        }
        $short = $id -ne 'slightly changed'   # i18n-ok
        $l += $colourText
    }
    if ($h.Gfx) { $l += (Get-QualityGraphicsText ([int]$P.gq)) }
    if ((Test-PresetHasBoost $P)) { $l += (Tx 'PC boost') }
    if (-not $l.Count) { return (Tx 'Changes nothing yet') }
    if ($l.Count -eq 1) { return $l[0] }
    # three parts or more: the second line has to fit the card, so colours are said in one word
    if ($l.Count -gt 2 -and $short) { $l = @($l | ForEach-Object { if ($_ -ceq $colourText) { Tx 'Colours' } else { $_ } }) }
    if ($l.Count -gt 3) { $l = @($l[0], $l[1], "$($l[2]) +$($l.Count - 3)") }
    return $l[0] + "`n" + (@($l[1..($l.Count - 1)]) -join " $([char]0x00B7) ")
}
# Presets that change nothing for the active game (screen, colours, its graphics): dimmed on Home.
function Get-PresetsDimmed([string]$GameId) {
    $out = @()
    foreach ($p in @(Get-Presets)) { $h = Get-PresetParts $p $GameId; if (-not ($h.Stretch -or $h.Colors -or $h.Gfx) -and -not ((Test-PresetHasBoost $p))) { $out += [string]$p.name } }
    return $out
}

# Line under the Home status (glossary: Active / Normal): "5 things ready to turn on" / "Tryhard is applied".
function Get-HomeStateLine([bool]$Active) {
    $p = Get-HeartedProfile $script:Cur; if (-not $p) { return '' }
    $name = Get-PresetLabel ([string]$p.name)
    if ($Active) {
        # "Tryhard · since 21:04" (the time this window saw it turn on; unknown after a restart)
        if ($script:ActiveSince) { return (Tx '{0} {1} since {2}' $name ([string][char]0x00B7) $script:ActiveSince.ToString('HH:mm')) }
        return (Tx '{0} is applied' $name)
    }
    # graphics Activate will skip (no Fortnite settings file yet) are not counted as ready
    $gfx = [bool]$p.mGfx -and ((-not (Test-Path Function:\Test-GameFeature)) -or (Test-GameFeature 'graphics')) -and -not (Test-GfxSkipped $p)
    $n = @(@($p.mStretch, $p.mColors, $gfx, ((Test-PresetHasBoost $p))) | Where-Object { $_ }).Count
    # a module that has nothing to show yet (Decor without an item) is skipped by Activate: not counted either
    if (Test-Path Function:\Get-ActivateModuleIds) { $n += @(Get-ActivateModuleIds (Get-HomeGameId) | Where-Object { (Test-HomeHeart $_) -and (Test-ModuleHasMaster $_) -and (Test-ModuleAvailable $_) -and -not (Test-HomeTileNeedsSetup $_) }).Count }
    # the preset's name is on the chip right above the list: the line only says how much is ready
    if ($n -eq 0) { return (Tx 'Nothing switched on') }
    return (Txn $n '{0} thing ready to turn on' '{0} things ready to turn on')
}
# Second hero line when the game is launched after Activate (the game page's own setting): "Then starts Fortnite after 5 s".
function Get-HomeLaunchLine {
    $gid = if (Test-Path Function:\Get-ActiveGameId) { Get-ActiveGameId } else { 'fortnite' }
    if (-not (Test-ModTrue (Get-GameSetting $gid 'launchAfter'))) { return '' }
    $ag = if (Test-Path Function:\Get-ActiveGame) { Get-ActiveGame } else { $null }
    if ($ag -and $ag.Custom -and -not $ag.Path) { return '' }
    if (-not ($ag -and $ag.Custom) -and (Test-Path Function:\Test-EpicInstalled) -and -not (Test-EpicInstalled)) { return (Tx 'Epic Games Launcher not found: launch skipped') }
    $n = if ($ag -and $ag.Name) { [string]$ag.Name } else { 'Fortnite' }
    $d = 0; try { $d = [Math]::Max(0, [Math]::Min(30, [int](Get-GameSetting $gid 'launchDelay'))) } catch { }
    if ($d -gt 0) { return (Tx 'Then starts {0} after {1} s' $n $d) }
    if (-not ($ag -and $ag.Custom)) { return '' }   # the button says it
    return (Tx 'Then starts {0}' $n)
}

# Home's two automatic switches (the game shown on Home). The app-wide detection is switched on with them.
function Test-HomeAutoActivate([string]$GameId) { return [bool]((Test-AutoDetectGame) -and (Get-GameAutoOptions $GameId).Activate) }
function Set-HomeAuto([string]$Key, [bool]$On) {
    $gid = Get-HomeGameId
    if ($On -and -not (Test-AutoDetectGame)) {
        if ($Key -ne 'autoActivate') { [void](Set-GameSetting $gid 'autoActivate' $false) }   # it showed off: it stays off
        $script:Store.settings.autoDetectGame = $true; Save-Store
    }
    [void](Set-GameSetting $gid $Key $On)
    Sync-HomeAuto
}
function Sync-HomeAuto {
    $u = $script:UI; if (-not $u.HomeAutoOn) { return }
    $gid = Get-HomeGameId
    # part of every Home refresh: the game's name is looked up once per game, its options read once
    # no Fortnite plugin and no game picked: the default game is not named
    $named = (Test-FortnitePart) -or $gid -ne 'fortnite' -or @(ConvertTo-GameIdList $script:Store.settings.games).Count -gt 0
    if ($script:HomeAutoGame -cne "$gid|$named") {
        $gi = if (Test-Path Function:\Get-GameInfo) { Get-GameInfo $gid } else { $null }
        $name = if ($gi -and $gi.Name) { [string]$gi.Name } else { 'Fortnite' }
        $u.HomeAutoCap.Text = if ($named) { "$(Tx 'Automatic') $([string][char]0x00B7) $name" } else { Tx 'Automatic' }
        $script:HomeAutoGame = "$gid|$named"
    }
    $o = Get-GameAutoOptions $gid
    $on = [bool]($o.Activate -and (Test-AutoDetectGame)); $off = [bool]$o.Revert
    if ($u.HomeAutoOn.Checked -eq $on -and $u.HomeAutoOff.Checked -eq $off) { return }
    $was = $script:Loading; $script:Loading = $true
    try { $u.HomeAutoOn.Checked = $on; $u.HomeAutoOff.Checked = $off }
    finally { $script:Loading = $was }
}
# Back to normal was asked but Fortnite is still open: its own settings can only be written back once it closed.
function Test-HomeWaiting {
    $p = $script:Store.state.PSObject.Properties['pendingRestore']
    return [bool](-not $script:Store.state.active -and $p -and $p.Value)
}
# Shown at once when Activate / Back to normal is pressed: painted before the work starts (it takes a few seconds).
function Show-ModeProgress([bool]$Activating) {
    $u = $script:UI; $h = $u.HomeHero; if (-not $h -or -not $u.MainBtn) { return }
    $t = if ($Activating) { Tx 'Turning on...' } else { Tx 'Going back...' }
    $h.Title = $t; $h.Sub = (Tx 'This takes a few seconds.'); $h.Reason = ''
    $u.MainBtn.Text = $t; $u.MainBtn.Enabled = $false
    $h.Invalidate(); $h.Update(); $u.MainBtn.Update()
}

# The hero after Update-Ui (src\app\MainWindow.ps1) filled it: glossary words, the launch line, the game chip. Cheap.
function Update-HomeHero {
    $u = $script:UI; if (-not $u.StateTitle) { return }
    $active = [bool]$script:Store.state.active
    $t = if ($active) { Tx 'Active' } else { Tx 'Normal' -C state }
    if ($u.StateTitle.Text -ne $t) { $u.StateTitle.Text = $t }
    $r = [string]$u.Reason.Text
    $long = 'Fortnite is open: its graphics change when you restart the game (you will be asked).'   # i18n-ok (set by Update-Ui, translated there)
    if ($r -like 'Fortnite is open: its graphics change*' -or ($r -and $r -ceq (Tx $long))) { $r = Tx 'Fortnite is open: graphics apply after a restart.' }
    if (-not $r -and -not $active -and $u.MainBtn.Enabled -and (Test-GfxSkipped $script:Cur)) { $r = Tx 'Graphics skipped: launch Fortnite once.' }
    if (-not $r -and -not $active -and $u.MainBtn.Enabled) { $r = Get-HomeLaunchLine }
    # Fortnite in exclusive fullscreen with a stretched preset: said before and after Activate, with the exact fix
    $ex = Get-ExclusiveNotice $script:Cur
    if ($ex) { $r = $ex }
    $waiting = Test-HomeWaiting
    if ($waiting) { $r = if (Test-FortniteRunning) { Tx 'Fortnite is still open. Close it: its own settings come back then.' } else { Tx 'Fortnite''s own settings are coming back.' } }
    elseif (-not $active -and (Test-GameKeptFlag)) { $r = Tx 'Screen is back. Fortnite keeps its graphics for next time (automatic).' }
    if ($u.Reason.Text -ne $r) { $u.Reason.Text = $r }
    # the left column: title, since / usual screen, the resolution on two lines, refresh, preset, reason, the quick-menu key
    $sub = if ($active) { Tx 'On until you press Back to normal' } elseif ($waiting) { Tx 'Waiting for Fortnite to close' } else { Tx 'Activate turns on' }
    $res = ''; $hz = 0; $p = $script:Cur
    if ($active -and $p -and $p.mStretch -and [string]$p.res) { $res = [string]$p.res; $hz = [int]$p.hz }
    if (-not $res) { try { $nr = Get-NativeResolution; $nr = @($nr); if ($nr.Count -ge 2 -and [int]$nr[0] -gt 0) { $res = "$($nr[0])x$($nr[1])"; if ($nr.Count -ge 3 -and [int]$nr[2] -gt 1) { $hz = [int]$nr[2] } } } catch { } }
    if (-not $res -and $p -and [string]$p.res) { $res = [string]$p.res }
    $r1 = ''; $r2 = ''
    if ($res -match '^(\d+)\s*x\s*(\d+)') { $r2 = "$($Matches[1]) $([char]0x00D7) $($Matches[2])" }
    $kind = if ($active -and $p -and $p.mStretch) { if (Test-PresetStretchFill $p) { Tx 'Stretched' } else { Tx 'Screen' } } else { Tx 'Native' }
    $detail = if ($hz -gt 0) { "$kind, $hz Hz" } else { $kind }   # i18n-ok
    $pn = if ($p) { Get-PresetLabel ([string]$p.name) } else { '' }
    $r1 = $pn   # the big word: the preset, an outline at rest that Activate fills
    if ($p -and (Test-ShippedPresetEdited $p)) { $pn = Tx '{0} {1} edited' $pn ([string][char]0x00B7) }
    # at rest: the stretched resolution Activate will switch to, small after the current one
    $target = ''
    if (-not $active -and $p -and $r2) {
        $h = Get-HeartedProfile $p
        if ($h.mStretch -and [string]$h.res -match '^(\d+)\s*x\s*(\d+)' -and "$($Matches[1]) $([char]0x00D7) $($Matches[2])" -ne $r2) { $target = "$([char]0x2192) $($Matches[1]) $([char]0x00D7) $($Matches[2])" }
    }
    $u.HomeHero.Target = $target
    $key = Get-HotkeyBinding 'quick'
    $hint = if ($key) { Tx '{0} opens the quick menu' (Format-HotkeyLabel $key) } else { '' }
    $u.HomeHero.SetTexts($t, $sub, $r1, $r2, $detail, (Tx 'Preset'), $pn, $r, $hint)
    # Fortnite only: the rendering mode on the right, and "Launch Fortnite" while Active
    $fn = (Test-FortnitePart) -and (Get-HomeGameId) -eq 'fortnite'
    if ($u.HomeRend -and $script:HomeRendShown -ne $fn) { $script:HomeRendShown = $fn; $u.HomeRend.Box.Visible = $fn; Set-HomeRightLayout }
    Sync-RendererControls
    Sync-HomeAuto
    $launch = $active -and $fn -and (Test-EpicInstalled)
    if ($u.LaunchBtn) {
        if ($launch) {
            $run = [bool]$script:FnWas
            $u.LaunchBtn.Text = $(if ($run) { Tx 'Fortnite is running' } else { Tx 'Launch Fortnite' })
            $u.LaunchBtn.Enabled = -not $run -and -not $script:Busy; $u.LaunchBtn.Invalidate()
        }
        if ($script:HeroLaunch -ne $launch) { $script:HeroLaunch = $launch; $u.LaunchBtn.Visible = $launch; Set-HeroLayout }
    }
    $u.HomeHero.Active = $active
    if (-not $active) {
        $play = $fn -and (Test-ModTrue (Get-GameSetting 'fortnite' 'launchAfter')) -and (Test-EpicInstalled)
        $bt = if ($play) { Tx 'Activate and play Fortnite' } else { Tx 'Activate' }
        if ($u.MainBtn.Text -ne $bt) { $u.MainBtn.Text = $bt; $u.MainBtn.Font = [Th]::H($(if ($play) { 10.5 } else { 13 })); $u.MainBtn.Invalidate() }
    } elseif ($u.MainBtn.Font.Size -lt 12) { $u.MainBtn.Font = [Th]::H(13) }
    if ($u.HomeGame -and $u.HomeGame.Visible) {
        $u.HomeGame.Enabled = -not $active
        if ($u.HomeTip) { $u.HomeTip.SetToolTip($u.HomeGame, $(if ($active) { Tx 'Back to normal first' } else { '' })) }
    }
}
# The Active look of Home and its short sequence (docs\REVIEW-v1-beauty.md B10, G1), called by Update-Ui when the mode
# changes: the dot pulses once, the green line draws in under the hero, each included row's chevron turns into a green
# "On" tag (60 ms apart), excluded rows dim. Back to normal takes it away. Animated only while Home is on screen.
function Invoke-HeroSequence([bool]$Active) {
    $u = $script:UI; if (-not $u.HomeParts) { return }
    $anim = (-not $script:Headless) -and $u.HomePage -and $u.HomePage.Visible -and $script:Form -and $script:Form.Visible

    $i = 0
    foreach ($r in @($u.HomeRows + $u.HomeExtra)) { if ($r -and $r.Visible) { $r.SetLive($Active, $(if ($Active) { 60 * $i } else { 0 }), $anim); $i++ } }
    if ($u.HomeHero -is [HeroPanel]) { $u.HomeHero.SetActive($Active, $anim) }   # the lime sweep (paint only)
    if ($u.MainBtn) { $u.MainBtn.Icon = '';$u.MainBtn.Primary = $true; $u.MainBtn.Dark = $Active; $u.MainBtn.Invalidate() }
}
# Live previews in place of the row icons (HomeRow.SetPreview): the stretched picture, the colour curve, the keys.
function Update-HomePreviews {
    $u = $script:UI; $p = $script:Cur; if (-not $u.ModStretch -or -not $p) { return }
    $w = 4; $h = 3
    if ([string]$p.res -match '^(\d+)x(\d+)$') { $w = [int]$Matches[1]; $h = [int]$Matches[2] }
    $u.ModStretch.SetPreview('aspect', [single[]]@($w, $h))
    $u.ModColors.SetPreview('colours', [single[]]@([int]$p.bri, [int]$p.con, [int]$p.gam))
    if ($u.HomeOver) { $u.HomeOver.SetPreview('keys', [single[]]@()) }
    # the crosshair row shows the real crosshair at 1:1 in a small dark square (CrossBg.Thumb), rebuilt only when it changed
    if ($u.HomeCross -and -not $script:DeferHomeCross) { $d = Get-CrossPreviewDoc; if ($d -and -not [object]::ReferenceEquals($d, $u.HomeCross.PreviewCross)) { $u.HomeCross.SetCrossPreview($d) } }
}
# The working preset's crosshair as a CrossDoc for the small previews (Home row); rebuilt only when it changed.
function Get-CrossPreviewDoc {
    $p = $script:Cur; if (-not $p -or -not $p.cross -or -not (Test-Path Function:\ConvertTo-CrossDoc)) { return $null }
    try {
        $key = $p.cross | ConvertTo-Json -Compress -Depth 8
        if ($key -ne $script:CrossPreviewKey -or -not $script:CrossPreviewDoc) { $script:CrossPreviewDoc = ConvertTo-CrossDoc $p.cross; $script:CrossPreviewKey = $key }
        return $script:CrossPreviewDoc
    } catch { Write-Log WARN "Crosshair preview: $($_.Exception.Message)"; return $null }
}

# Home rows: values, switches and tiles in step with the working preset and the modules.
function Update-HomeRows {
    if ($script:CurrentPage -eq 'OnScreen' -or $script:CurrentPage -eq 'CaptureList') { if (Test-Path Function:\Sync-ListPages) { Sync-ListPages } }
    $u = $script:UI; $p = $script:Cur; if (-not $u.ModStretch -or -not $p) { return }
    $was = $script:Loading; $script:Loading = $true
    try {
        $u.ModGfx.SetContent((Tx 'Fortnite graphics'), [string[]]@((Get-HomeChipText 'quality')), [bool[]]@($true), '')
        $u.ModStretch.SetContent((Tx 'Stretched screen'), [string[]]@((Get-HomeChipText 'res')), [bool[]]@($true), '')
        $u.ModColors.SetContent((Tx 'Colours'), [string[]]@((Get-HomeChipText 'look')), [bool[]]@($true), '')
        $n = @(Get-BoostPartsOn).Count
        $u.HomeBoost.SetContent((Tx 'PC boost'), $null, $null, $(if ($n) { Txn $n '{0} setting' '{0} settings' } else { '' }))
        $u.HomeCross.SetContent((Tx 'Crosshair'), [string[]]@((Get-HomeChipText 'cross'), (Get-HomeModeText 'crosshair')), [bool[]]@($true, $true), '')
        $u.HomeOver.SetContent((Tx 'On-screen keys'), [string[]]@((Get-HomeChipText 'keys'), (Get-HomeModeText 'overlays')), [bool[]]@($true, $true), '')
        foreach ($k in 'ModGfx', 'ModStretch', 'ModColors', 'HomeBoost', 'HomeCross', 'HomeOver') {
            $on = [bool](Test-HomeRowIncluded ([string]$u[$k].AccessibleName))
            if ($u[$k].Checked -ne $on) { $u[$k].Checked = $on }
        }
        foreach ($r in $u.HomeExtra) {
            if (-not $r.Visible -or -not $r.AccessibleName) { continue }
            $id = [string]$r.AccessibleName
            $title = Tx ([string](Get-Module $id).Title)
            $setup = if (Test-HomeTileNeedsSetup $id) { Tx 'Add an item first' } else { '' }
            if (-not $setup -and $script:ScreenModuleIds -contains $id) { $r.SetContent($title, [string[]]@((Get-HomeModeText $id)), [bool[]]@($true), '') }
            else { $r.SetContent($title, $null, $null, $(if ($setup) { $setup } else { Get-HomeOverValue $id $true })) }
            $r.Checked = [bool](Test-HomeRowIncluded $id)
        }
        Update-HomePreviews
        if ($u.HomeHead) { $vis = @(@($u.HomeRows + $u.HomeExtra) | Where-Object { $_ -and $_.Visible }); $u.HomeHead.SetCount((Tx '{0} of {1}' @($vis | Where-Object { $_.Checked }).Count $vis.Count)) }
        $act = [bool]$script:Store.state.active   # rows shown later (an added module) take the Active look at once
        foreach ($r in @($u.HomeRows + $u.HomeExtra)) { if ($r -and $r.Live -ne $act) { $r.SetLive($act, 0, $false) } }
        if ($u.HomePresetChip) {
            $pn = Get-PresetLabel ([string]$p.name)
            if (Test-ShippedPresetEdited $p) { $pn = Tx '{0} {1} edited' $pn ([string][char]0x00B7) }   # a shipped preset changed from Home: said, Reset is in its menu
            if ($u.HomePresetChip.Text -ne $pn) { $u.HomePresetChip.Text = $pn }
        }
    } finally { $script:Loading = $was }
}
function Get-HomeModeText([string]$Id) { switch (Get-ModuleMode $Id) { 'always' { return (Tx 'Always') } 'activate' { return (Tx 'With Activate') } default { return (Tx 'No' -C mode) } } }

# ---- the one setting of each row: chip text, the menu choices, a choice applied ----
$script:HomeLooks = @(
    @{ id = 'Subtle'; b = 0; c = 105; g = 105 },
    @{ id = 'Vivid'; b = 0; c = 110; g = 110 },
    @{ id = 'Strong'; b = 0; c = 125; g = 120 },
    @{ id = 'Brighter'; b = 8; c = 105; g = 120 })
$script:HomeLookNames = @('Subtle', 'Vivid', 'Strong', 'Brighter')   # i18n: keys#look
function Get-HomeChipText([string]$Kind) {
    $p = $script:Cur
    switch ($Kind) {
        'res' {
            if (-not [string]$p.res) { return (Tx 'Pick a resolution') }
            $t = Get-ResText ([string]$p.res); if ([int]$p.hz -gt 0) { $t += " $([char]0x00B7) $($p.hz) Hz" }   # i18n-ok
            return $t
        }
        'look' {
            foreach ($l in $script:HomeLooks) { if ([int]$p.bri -eq $l.b -and [int]$p.con -eq $l.c -and [int]$p.gam -eq $l.g) { return (Tx $l.id -C look) } }
            $w = Get-ColourWord ([int]$p.bri) ([int]$p.con) ([int]$p.gam); if ($w) { return $w }
            if ([int]$p.vib -gt 0 -and (Test-VibranceSupported (Get-PresetScreen $p).Device)) { return (Tx 'Vibrance {0}%' ([int]$p.vib)) }
            return (Tx 'Unchanged' -C look)
        }
        'quality' {
            if (-not (Test-FortniteIncluded)) { $q = Tx 'Graphics' } else { $q = Tx (Get-QualityName ([int]$p.gq)) -C quality }
            if (-not (Test-FortniteIncluded)) { return $q }
            if (Test-ProfileCustomQuality $p) { $q = Tx '{0} (custom)' $q }
            return $q
        }
        'cross' {
            $c = $p.cross; if (-not $c) { return (Tx 'Classic' -C cross) }
            if ([string]$c.mode -eq 'draw') {
                # the untouched default design is the ready-made Classic: no "My design" for something the player never drew
                if ($null -eq $script:DefaultCrossLayersJson) { $script:DefaultCrossLayersJson = ConvertTo-Json -InputObject @((New-CrossConfig $null).layers) -Compress -Depth 8 }
                if ((ConvertTo-Json -InputObject @($c.layers) -Compress -Depth 8) -eq $script:DefaultCrossLayersJson) { return (Tx 'Classic' -C cross) }
                return (Tx 'My design')
            }
            if ([string]$c.mode -eq 'image') { return (Tx 'My image') }
            $i = if (Test-Path Function:\Find-ClassicPreset) { Find-ClassicPreset $c.classic } else { -1 }
            if ($i -ge 0) { return (Tx ([ClassicPresets]::Names[$i])) }
            return (Tx 'My classic')
        }
        'keys' {
            $kinds = @(Get-HomeKeysShown)
            $lay = if (Test-Path Function:\Get-OverLayout) { Get-OverLayout } else { 'qwerty' }
            $names = @($kinds | ForEach-Object { Get-HomeKeysTitle $_ $lay })
            if (-not $names.Count) { return (Tx 'Nothing shown') }
            if ($names.Count -gt 2) { return "$($names[0]), $($names[1]) +$($names.Count - 2)" }
            return ($names -join ', ')
        }
    }
    return ''
}
function Get-HomeKeysTitle([string]$Kind, [string]$Lay) {
    if (Test-Path Function:\Get-OverTitle) { try { return (Get-OverTitle $Kind $Lay) } catch { } }
    return @{ wasd = 'WASD'; kb = (Tx 'Keyboard' -C home); mouse = (Tx 'Mouse' -C home); pad = (Tx 'Controller' -C home) }[$Kind]   # i18n-ok
}
# The input overlays the module shows: the ones on while it runs, else the ones it will show when switched on.
function Get-HomeKeysShown {
    $items = @(Get-ModuleOverItems)
    if (Get-ModuleActive 'overlays') { return @($items | Where-Object { Test-ModTrue $_.Item.on } | ForEach-Object { [string]$_.Kind }) }
    $memo = @(Get-ModuleMemoList 'overlays' | Where-Object { $k = $_; @($items | Where-Object { $_.Kind -eq $k }).Count })
    if ($memo.Count) { return $memo }
    return @('wasd')
}
# Menu lines for a chip: Text, Value, Checked ('-' = separator; a Value starting with '>' opens a page).
function Get-HomeDots([string]$S) { return ($S -replace '\.\.\.$', [string][char]0x2026) }
function Get-HomeChoices([string]$Kind, [string]$Module = '') {
    $p = $script:Cur; $out = New-Object Collections.Generic.List[object]
    switch ($Kind) {
        'res' {
            $dev = if (Test-Path Function:\Get-ScreenDeviceOfCur) { Get-ScreenDeviceOfCur } else { '' }
            $list = @(Get-StretchCandidates $dev | Select-Object -First 8)
            if ([string]$p.res -and $list -notcontains [string]$p.res) { $list += [string]$p.res }
            foreach ($r in $list) { $out.Add(@{ Text = (Get-ResText $r); Value = $r; Checked = ([string]$p.res -eq $r) }) }
            $out.Add(@{ Text = '-' }); $out.Add(@{ Text = (Get-HomeDots (Tx 'More screen settings...')); Value = '>stretch' })
        }
        'look' {
            foreach ($l in $script:HomeLooks) { $out.Add(@{ Text = (Tx $l.id -C look); Value = $l.id; Checked = ([int]$p.bri -eq $l.b -and [int]$p.con -eq $l.c -and [int]$p.gam -eq $l.g) }) }
            $out.Add(@{ Text = '-' }); $out.Add(@{ Text = (Get-HomeDots (Tx 'Fine-tune...')); Value = '>colours' })
        }
        'quality' {
            $cust = Test-ProfileCustomQuality $p
            for ($q = 0; $q -lt 4; $q++) { $out.Add(@{ Text = (Tx (Get-QualityName $q) -C quality); Value = $q; Checked = (-not $cust -and [int]$p.gq -eq $q) }) }
            $out.Add(@{ Text = '-' }); $out.Add(@{ Text = (Get-HomeDots (Tx 'All graphics settings...')); Value = '>gfx' })
        }
        'cross' {
            $c = $p.cross; $mode = if ($c) { [string]$c.mode } else { 'classic' }
            $ci = if ($c -and $mode -eq 'classic' -and (Test-Path Function:\Find-ClassicPreset)) { Find-ClassicPreset $c.classic } else { -1 }
            if ($c -and @($c.layers).Count) { $out.Add(@{ Text = (Tx 'My design'); Value = 'draw'; Checked = ($mode -eq 'draw') }) }
            if ($c -and $c.image -and $c.image.path) { $out.Add(@{ Text = (Tx 'My image'); Value = 'image'; Checked = ($mode -eq 'image') }) }
            if ($out.Count) { $out.Add(@{ Text = '-' }) }
            for ($i = 0; $i -lt [ClassicPresets]::Names.Length; $i++) { $out.Add(@{ Text = (Tx ([ClassicPresets]::Names[$i])); Value = $i; Checked = ($mode -eq 'classic' -and $ci -eq $i) }) }
            $out.Add(@{ Text = '-' }); $out.Add(@{ Text = (Get-HomeDots (Tx 'Edit crosshair...')); Value = '>crosshair' })
        }
        'mode' {
            $al = Test-AlwaysOn $Module
            $out.Add(@{ Text = (Tx 'With Activate'); Value = 'activate'; Checked = (-not $al) })
            $out.Add(@{ Text = (Tx 'Always'); Value = 'always'; Checked = $al })
        }
        'keys' {
            $shown = @(Get-HomeKeysShown); $lay = if (Test-Path Function:\Get-OverLayout) { Get-OverLayout } else { 'qwerty' }
            foreach ($k in @(Get-ModuleOverItems | ForEach-Object { [string]$_.Kind } | Select-Object -Unique)) { $out.Add(@{ Text = (Get-HomeKeysTitle $k $lay); Value = $k; Checked = ($shown -contains $k) }) }
            $out.Add(@{ Text = '-' }); $out.Add(@{ Text = (Get-HomeDots (Tx 'Edit overlays...')); Value = '>overlays' })
        }
    }
    return $out.ToArray()
}
# One choice applied to the selected preset (saved at once); while Active it shows on screen / in game at once.
function Set-HomeChoice([string]$Kind, $Value) {
    $p = $script:Cur; if (-not $p) { return }
    if ($Value -is [string] -and $Value.StartsWith('>')) { Open-HomeRow $Value.Substring(1); return }
    $live = [bool]$script:Store.state.active -and -not $script:Busy
    switch ($Kind) {
        'res' {
            $r = [string]$Value; if (-not (ConvertTo-Resolution $r)) { return }
            $p.res = $r
            $dev = if (Test-Path Function:\Get-ScreenDeviceOfCur) { Get-ScreenDeviceOfCur } else { '' }
            if ([int]$p.hz -gt 0 -and (@(Get-RefreshRates $r $dev) -notcontains [int]$p.hz)) { $p.hz = 0 }
            if (-not $p.mStretch) { $p.mStretch = $true; $p.mScreen = $true }   # picking a resolution means using it
            Save-Working; Sync-UiFromProfile; Update-Ui
            if ($live) { Invoke-ScreenManualAfterChange }
        }
        'look' {
            $l = @($script:HomeLooks | Where-Object { $_.id -eq [string]$Value })[0]; if (-not $l) { return }
            $p.bri = $l.b; $p.con = $l.c; $p.gam = $l.g
            if (-not $p.mColors) { $p.mColors = $true; $p.mScreen = $true }
            Save-Working; Sync-UiFromProfile; Update-Ui
            if ($live) { Invoke-HomeLiveApply 'colours' }
        }
        'quality' {
            Set-ProfileQuality $p ([int]$Value)
            if (-not (Test-SplitGroupOn 'gfx')) { Set-SplitPresetParts (Get-SplitGroup 'gfx') (Get-SplitGroup 'gfx').Parts $true }
            Save-Working
            if (Test-Path Function:\Sync-GfxPanelFromCur) { Sync-GfxPanelFromCur }
            Sync-ModuleSwitches; Update-Ui
            if ($live) { Invoke-HomeLiveApply }
        }
        'cross' {
            $c = $p.cross
            if ($Value -is [int]) {
                $c.mode = 'classic'
                if (Test-Path Function:\ConvertFrom-ClassicPreset) { $c.classic = New-CrossClassic (ConvertFrom-ClassicPreset $Value) }
            } elseif (@('draw', 'image') -contains [string]$Value) { $c.mode = [string]$Value }
            $p.cross = New-CrossConfig $c
            Save-Working
            if (Test-Path Function:\Sync-CrossStudio) { Sync-CrossStudio }
            Sync-CrossStyle
            Update-HomeRows
        }
        'keys' {
            $k = [string]$Value; $items = @(Get-ModuleOverItems)
            if (Get-ModuleActive 'overlays') {
                $x = @($items | Where-Object { $_.Kind -eq $k })
                $on = -not (@($x | Where-Object { Test-ModTrue $_.Item.on }).Count -gt 0)
                if (-not $on -and @(Get-HomeKeysShown).Count -le 1) { return }   # the last one stays: the switch hides them all
                foreach ($i in $x) { $i.Item.on = $on }
                Save-Working
                Sync-ModuleWindows @('overlays')
                if (Test-Path Function:\Sync-OverlaysUi) { Sync-OverlaysUi }
            } else {
                $l = @(Get-HomeKeysShown)
                if ($l -contains $k) { if ($l.Count -le 1) { return }; $l = @($l | Where-Object { $_ -ne $k }) } else { $l += $k }
                Set-ModProp (Get-ModuleMemo) 'overlays' @($l)
                Save-Store
            }
            Update-HomeRows
        }
    }
}
# A chip clicked: its menu opens under the chip.
function Invoke-HomeChip([string]$Row, [int]$Index, $Ctl, $Bounds) {
    $kind = switch ($Row) { 'stretch' { 'res' } 'colours' { 'look' } 'gfx' { 'quality' } 'crosshair' { $(if ($Index -eq 1) { 'mode' } else { 'cross' }) } 'overlays' { $(if ($Index -eq 1) { 'mode' } else { 'keys' }) } default { $(if ($script:ScreenModuleIds -contains $Row) { 'mode' } else { '' }) } }
    if (-not $kind -or $script:Headless) { return }
    $m = New-Object Windows.Forms.ContextMenuStrip
    foreach ($ch in @(Get-HomeChoices $kind $Row)) {
        if ($ch.Text -eq '-') { [void]$m.Items.Add((New-Object Windows.Forms.ToolStripSeparator)); continue }
        $mi = New-Object Windows.Forms.ToolStripMenuItem ([string]$ch.Text); $mi.Checked = [bool]$ch.Checked
        $mi.Tag = @{ Kind = $kind; Value = $ch.Value; Row = $Row }
        $mi.Add_Click({ if ([string]$this.Tag.Kind -eq 'mode') { Set-ModuleMode ([string]$this.Tag.Row) ([string]$this.Tag.Value) } else { Set-HomeChoice ([string]$this.Tag.Kind) $this.Tag.Value } })
        [void]$m.Items.Add($mi)
    }
    $m.Show($Ctl, (New-Object Drawing.Point $Bounds.Left, ($Bounds.Bottom + 4)))
}

# -Shots: the Home list with modules added and included (Normal state only: nothing is applied).
function Save-HomeShots([string]$Dir) {
    Show-Page 'Home'
    Set-HomeModuleIncluded 'crosshair' $true
    foreach ($id in @(Get-HomeModuleChoices)) { Set-ModuleAdded $id $true }
    [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 250; [Windows.Forms.Application]::DoEvents()
    Save-FormShot $Dir 'Home-modules'   # i18n-ok
    foreach ($id in @(Get-HomeModules)) { Set-ModuleAdded $id $false }
    Set-HomeModuleIncluded 'crosshair' $false
    # the Active look only (nothing is applied: the flag alone is set for the picture, then put back)
    $was = [bool]$script:Store.state.active
    $script:Store.state.active = $true; $script:HeroWasActive = $false; Update-Ui
    [Windows.Forms.Application]::DoEvents(); Save-FormShot $Dir 'Home-active'   # i18n-ok
    $script:Store.state.active = $was; Update-Ui
}

# The preset chip: load another preset, save this list under a new name, rename, edit, delete.
function Show-HomePresetMenu {
    if ($script:Headless) { return }
    $m = New-Object Windows.Forms.ContextMenuStrip
    $cur = [string]$script:Cur.name
    foreach ($n in @(Get-Presets | ForEach-Object { [string]$_.name })) {
        $mi = New-Object Windows.Forms.ToolStripMenuItem (Get-PresetLabel $n); $mi.Checked = $n -eq $cur; $mi.Tag = $n
        $mi.Add_Click({ if ([string]$this.Tag -ne [string]$script:Cur.name) { Open-Preset ([string]$this.Tag) } })
        [void]$m.Items.Add($mi)
    }
    [void]$m.Items.Add((New-Object Windows.Forms.ToolStripSeparator))
    $a = $m.Items.Add(((Tx 'Save as new preset...') -replace '\.\.\.$', [string][char]0x2026)); $a.Add_Click({ New-PresetFromCurrent })
    $b = $m.Items.Add(((Tx 'Rename...') -replace '\.\.\.$', [string][char]0x2026)); $b.Add_Click({ Rename-CurrentPreset })
    $e = $m.Items.Add(((Tx 'Manage presets...') -replace '\.\.\.$', [string][char]0x2026)); $e.Add_Click({ Open-PresetEditor })
    if (Test-ShippedPresetEdited $script:Cur) { $r = $m.Items.Add((Tx 'Reset to shipped values')); $r.Add_Click({ [void](Reset-ShippedPreset) }) }
    if (@(Get-Presets).Count -gt 1) { $d = $m.Items.Add((Tx 'Delete' -C menu)); $d.Add_Click({ Remove-CurrentPreset }) }
    $h = $script:UI.HomeHero; $pr = $h.PresetRect
    $m.Show($h, (New-Object Drawing.Point ([int]$pr.X), ([int]$pr.Bottom + 2)))
}
# A module that cannot be switched on before it has something to show (Decor without an item).
function Test-HomeTileNeedsSetup([string]$Id) { return ($Id -eq 'decor' -and @(Get-ModuleDecorItems).Count -eq 0) }
# A tile's live value: "While playing", "ZQSD, Mouse", "3 items", "FPS and PC load".
function Get-HomeOverValue([string]$Id, $On = $null) {
    switch ($Id) {
        'crosshair' {
            $on = if ($null -ne $On) { [bool]$On } elseif (Test-Path Function:\Get-ModuleActive) { [bool](Get-ModuleActive 'crosshair') } else { $true }
            if (-not $on) { return (Tx 'Off') }
            if ($script:Store.settings.crossOnlyPlaying) { return (Tx 'While playing') } else { return (Tx 'Always on screen') }
        }
        'overlays' {
            $lay = if (Test-Path Function:\Get-OverLayout) { Get-OverLayout } else { 'qwerty' }
            $names = @(Get-ModuleOverItems | Where-Object { Test-ModTrue $_.Item.on } | ForEach-Object {
                    $k = [string]$_.Kind
                    if (Test-Path Function:\Get-OverTitle) { try { Get-OverTitle $k $lay } catch { $k } } else { @{ wasd = 'WASD'; kb = (Tx 'Keyboard' -C home); mouse = (Tx 'Mouse' -C home); pad = (Tx 'Controller' -C home) }[$k] }
                } | Where-Object { $_ } | Select-Object -Unique)
            if ($names.Count -gt 2) { return "$($names[0]), $($names[1]) +$($names.Count - 2)" }
            if ($names.Count) { return ($names -join ', ') }
            return (Tx 'Nothing shown')
        }
        'stats' { return (Tx 'FPS and PC load') }
        'nowplaying' { return (Tx 'Your music, as a card') }
        'mic' { return (Tx 'Mute state on screen') }
        'recap' { return (Tx 'A card when a game closes') }
        'appvolume' { return (Tx 'Your app levels while you play') }
        'clips' { return (Tx 'The last seconds, on a shortcut') }
        'screenrec' { return (Tx 'Video, on a shortcut') }
        'screenshot' { return (Tx 'Picture, on a shortcut') }
        'decor' { $n = @(Get-ModuleDecorItems | Where-Object { Test-ModTrue $_.on }).Count; if ($n -eq 0) { return (Tx 'Nothing shown') } else { return (Txn $n '{0} item' '{0} items') } }
    }
    if ((Test-Path Function:\Get-SplitGroup) -and (Get-SplitGroup $Id)) { return (Get-SplitValueText $Id) }   # grouped modules: '3 of 5'
    if ((Test-Path Function:\Get-BoostModuleDef) -and (Get-BoostModuleDef $Id)) { if (Test-BoostModuleLocked $Id) { return (Tx 'Needs admin') } else { return (Tx 'While you play') } }   # PC boost modules
    return ''
}

# The Home list laid out for the active game: the graphics line only for a game that has it, the added modules, then
# "+ Add a module" (hidden when there is nothing to add). Called when Get-HomeSig changes or by the first-run / game code.
function Update-HomeLayout {
    $u = $script:UI; if (-not $u.HomeParts -or $script:HomeBuilding) { return }
    $gfx = (-not (Test-Path Function:\Test-GameFeature)) -or (Test-GameFeature 'graphics')
    $cross = (-not (Test-Path Function:\Test-ModuleAvailable)) -or (Test-ModuleAvailable 'crosshair')
    $rows = New-Object Collections.Generic.List[object]
    foreach ($r in $u.HomeRows) {
        $show = -not (($r -eq $u.ModGfx -and -not $gfx) -or ($r -eq $u.HomeCross -and -not $cross))
        $r.Visible = $show; if ($show) { $rows.Add($r) }
    }
    $extra = @(Get-HomeModules)
    for ($i = 0; $i -lt $u.HomeExtra.Count; $i++) {
        $r = $u.HomeExtra[$i]
        if ($i -lt $extra.Count) { $m = Get-Module $extra[$i]; $r.AccessibleName = [string]$m.Id; $r.Icon = [string]$m.Icon; $r.Visible = $true; $rows.Add($r) }
        else { $r.Visible = $false; $r.AccessibleName = '' }
    }
    $ids = @($rows | ForEach-Object { [string]$_.AccessibleName })
    if ($null -ne $script:HomeShownIds) { $script:HomeNewIds = @(@($script:HomeNewIds) + @($ids | Where-Object { $script:HomeShownIds -notcontains $_ }) | Where-Object { $_ }) }
    $script:HomeShownIds = $ids
    $nOn = @($rows | Where-Object { $_.Checked }).Count; $nAll = $rows.Count
    $u.HomeHead.SetCount((Tx '{0} of {1}' $nOn $nAll))
    $y = 6; $w = $u.HomeParts.Width
    foreach ($r in $rows) { $r.SetBounds(0, $y, $w, 50); $r.Last = $false; $r.Invalidate(); $y += 50 }
    $u.HomeAdd.Visible = $true; $u.HomeAdd.SetBounds(0, $y, $w, 50); $y += 50
    $u.HomeRight.AutoScrollPosition = New-Object Drawing.Point 0, 0
    $u.HomeParts.Height = $y + 6; $u.HomeParts.Invalidate(); Set-HomeRightLayout
    # game chip in the top block, left of the button (2+ games picked)
    if ($u.HomeGame) {
        $u.HomeGame.SetBounds($u.MainBtn.Left, $u.MainBtn.Top - 48, 200, 32)
        if ($u.HomeGameLbl) { $u.HomeGameLbl.Text = ''; $u.HomeGameLbl.SetBounds($u.HomeGame.Left - 2, 26, 1, 1) }
    }
    $script:HomeSig = Get-HomeSig
    Update-HomeRows
    Update-HomeHero
    Show-HomeAdded
}
# A module just put on Home plays its arrival once Home is on screen (animations-2.html, 8).
function Show-HomeAdded {
    $u = $script:UI; if ($script:Headless -or -not $script:HomeNewIds -or -not $u.HomeParts.Visible) { return }
    foreach ($r in @($u.HomeRows + $u.HomeExtra)) { if ($r.Visible -and $script:HomeNewIds -contains [string]$r.AccessibleName) { $r.Added() } }
    $script:HomeNewIds = @()
}
# Cheap signature of what the Home layout depends on (game, picked games, added modules): re-laid out only when it changes.
function Get-HomeSig {
    $gid = if (Test-Path Function:\Get-ActiveGameId) { Get-ActiveGameId } else { '' }
    $sel = if (Test-Path Function:\Get-SelectedGameIds) { @(Get-SelectedGameIds).Count } else { 1 }
    $st = $script:Store.settings
    return ((@($st.homeModules) -join ',') + '|' + (@($st.modulesFav) -join ',') + '|' + (@($st.alwaysOn) -join ',') + (@($st.modulesActive) -join ',') + (@(Get-ActivateModuleIds $gid) -join ',') + '|' + $gid + '|' + $sel)
}
# Called by Update-Ui (every change) and the 2 s tick: the hero always (cheap), the rest only while Home is on screen
# (a hidden Home is refreshed when it is shown again), the layout only when the signature changed.
function Sync-HomeIfChanged {
    $u = $script:UI; if (-not $u.HomeParts) { return }
    if ($u.HomePage -and (-not $u.HomePage.Visible -or ($script:PageBuilding -and $script:PageBuilding -ne 'Home'))) { $script:HomeDirty = $true; return }   # hidden, or about to be (another page is being built)
    Update-HomeHero
    if ((Get-HomeSig) -ne $script:HomeSig) { Update-HomeLayout } else { Update-HomeRows }
}

# One line saying what Activate will change, e.g. "Stretches to 1440x1080 · Contrast 110% · Fortnite: Low, Performance mode".
function Get-PresetSummary($P) {
    $parts = New-Object Collections.Generic.List[string]
    if ($P.mStretch -or $P.mColors) {
        if ($P.res -and $P.mStretch) {
            $r = Get-ResText $P.res; $fill = Test-PresetStretchFill $P; $hz = [int]$P.hz
            if ($hz -gt 0) { $parts.Add($(if ($fill) { Tx 'Stretches to {0} at {1} Hz' $r $hz } else { Tx 'Screen {0} at {1} Hz' $r $hz })) }
            else { $parts.Add($(if ($fill) { Tx 'Stretches to {0}' $r } else { Tx 'Screen {0}' $r })) }
        }
        if ($P.mColors -and [int]$P.bri -ne 0) { $parts.Add((Tx 'Brightness {0}' "$(if ([int]$P.bri -gt 0) { '+' })$($P.bri)")) }
        if ($P.mColors -and [int]$P.con -ne 100) { $parts.Add((Tx 'Contrast {0}%' ([int]$P.con))) }
        if ($P.mColors -and [int]$P.gam -ne 100) { $parts.Add((Tx 'Gamma {0}' (Format-Num ([int]$P.gam / 100.0) '0.00'))) }
        if ($P.mColors -and [int]$P.vib -gt 0) { $parts.Add((Tx 'Vibrance {0}%' ([int]$P.vib))) }
    }
    if ($P.mGfx -and $script:FortnitePart) {
        $q = Tx (Get-QualityName ([int]$P.gq)) -C quality
        $g = if (Test-ProfileCustomQuality $P) { Tx 'Fortnite: {0} with custom details' $q } else { Tx 'Fortnite: {0}' $q }
        if ([int]$P.gfps -gt 0) { $g += ', ' + (Tx '{0} fps' -C limit ([int]$P.gfps)) }
        if ([string]$P.mblur -eq 'off') { $g += ', ' + (Tx 'motion blur off') } elseif ([string]$P.mblur -eq 'on') { $g += ', ' + (Tx 'motion blur on') }
        $wm = @{ full = (Tx 'fullscreen' -C line); wfull = (Tx 'windowed fullscreen' -C line); win = (Tx 'windowed' -C line) }[(Get-EffectiveWMode $P)]   # 'keep' + stretched = windowed fullscreen
        if ($wm) { $g += ", $wm" }
        $parts.Add($g)
    }
    if ((Test-PresetHasBoost $P)) { $parts.Add((Tx 'PC boost')) }
    if ($parts.Count -eq 0) { return (Tx 'Nothing to change.') }
    return ($parts -join "  $([char]0x00B7)  ")
}

# Why Activate cannot run right now ('' = it can).
function Get-ActivateBlocker {
    $p = Get-HeartedProfile $script:Cur
    $mods = @(Get-ActivateModuleIds (Get-HomeGameId) | Where-Object { (Test-HomeHeart $_) -and (Test-ModuleHasMaster $_) -and (Test-ModuleAvailable $_) -and -not (Test-HomeTileNeedsSetup $_) }).Count -gt 0
    if (-not $p.mScreen -and -not ($p.mGfx -and $script:FortnitePart) -and -not ((Test-PresetHasBoost $p)) -and -not $mods) { return (Tx 'Switch on something in the list below.') }
    # no Fortnite settings file yet (new PC, fresh install): Screen, Colours and PC boost still apply, Graphics is skipped
    # (Invoke-UiActivate, Test-GfxSkipped). Only Graphics alone has nothing to do.
    if ((Test-GfxSkipped $p) -and -not $p.mScreen -and -not ((Test-PresetHasBoost $p)) -and -not $mods) { return (Tx 'Fortnite settings not found. Launch Fortnite once.') }
    return ''
}
# The preset's Graphics part is on but Fortnite has no settings file yet (it was never launched on this PC): Activate skips it.
function Test-GfxSkipped($P) {
    if (-not $P -or -not $P.mGfx) { return $false }
    if ((Test-Path Function:\Test-GameFeature) -and -not (Test-GameFeature 'graphics')) { return $false }
    return (-not (Test-Path -LiteralPath $script:App.IniPath))
}

# ---------------- PRESET TOOLS ----------------
# Home cards, the Presets editor picker (WP3) and the Game page call these by name. $Name = '' means the selected preset.
# Changes to the selected preset are saved automatically (Save-Working).
function Get-PresetByName([string]$Name) { @(Get-Presets) | Where-Object { [string]$_.name -eq $Name } | Select-Object -First 1 }
function Test-ShippedPreset([string]$Name) {
    if (-not $script:ShippedPresetNames) { $script:ShippedPresetNames = @(Get-ShippedPresets | ForEach-Object { [string]$_.name }) }   # built once: New-Profile is not cheap
    return ($script:ShippedPresetNames -contains $Name)
}
# $true when a shipped preset (Tryhard, Performance, Balanced) no longer has its shipped values: Home edits change the
# preset itself, so its chip says "edited" and its menu offers Reset / Save as new right there. The resolution counts only
# when the screen's best stretch is known (it is what Tryhard ships with).
function Test-ShippedPresetEdited($P) {
    if (-not $P -or -not (Test-ShippedPreset ([string]$P.name))) { return $false }
    $best = ''; try { $best = [string](Get-BestStretchResolution (Get-StretchCandidates (Get-PresetScreen $P).Device)) } catch { }
    # Home refreshes call this often: each shipped preset is built once per resolution (New-Profile is not cheap)
    if (-not $script:ShippedPresetCache) { $script:ShippedPresetCache = @{} }
    $key = $best + '|' + ([string]$P.name).ToLowerInvariant()
    if (-not $script:ShippedPresetCache.ContainsKey($key)) { $script:ShippedPresetCache[$key] = New-ShippedPreset ([string]$P.name) $best }
    $fresh = $script:ShippedPresetCache[$key]
    if (-not $fresh) { return $false }
    foreach ($f in 'bri', 'con', 'gam', 'vib', 'gq', 'g3d', 'gfps', 'gvs', 'rend', 'mblur', 'wmode', 'gView', 'gShadow', 'gAA', 'gTex', 'gFx', 'gPost', 'gFoliage') {
        if ($P.PSObject.Properties[$f] -and [string]$P.$f -ne [string]$fresh.$f) { return $true }
    }
    if ($null -ne (Get-ModProp $P 'gfxParts') -and @($P.gfxParts).Count -ne @($script:GfxPartIds).Count) { return $true }   # parts switched off = edited
    if ($null -ne (Get-ModProp $P 'colParts') -and @($P.colParts).Count -ne @($script:ColPartIds).Count) { return $true }
    if ([string]$fresh.res -and [string]$P.res -ne [string]$fresh.res) { return $true }
    return $false
}
function Test-PresetNameFree([string]$Name) {
    if (@(Get-Presets | Where-Object { $_.name -eq $Name }).Count) { Show-Toast (Tx 'Name taken. A preset called "{0}" exists.' $Name) 2; return $false }
    return $true
}
# Everything that loads a preset by name follows a rename / delete (src\core\Storage.ps1).
function Update-GamePresetRefs([string]$Old, [string]$New) { Update-PresetRefs $Old $New }

function New-PresetFromCurrent {
    $n = [Dlg]::Prompt($script:Form, (Tx 'New preset'), (Tx 'Name (starts as a copy of the selected one)'), (Get-UniquePresetName (Tx '{0} copy' ([string]$script:Cur.name))))
    if (-not $n) { return }
    $n = $n.Trim(); if (-not $n -or -not (Test-PresetNameFree $n)) { return }
    Flush-StoreSave
    $p = ConvertTo-Profile $script:Cur; $p.name = $n
    Save-Preset $p
    $script:Cur.name = $n; $script:Store.working = $script:Cur
    if (Test-Path Function:\Save-PresetModules) { Save-PresetModules }   # the new preset keeps the Home list too
    Save-Store
    Refresh-PresetList; Update-Ui
    Show-Toast (Tx 'Preset added. "{0}" is selected.' $n) 1
}
# A copy of a preset, added at the end; the selection does not move.
function Copy-PresetByName([string]$Name = '') {
    if (-not $Name) { $Name = [string]$script:Cur.name }
    Flush-StoreSave
    $src = if ($Name -eq [string]$script:Cur.name) { $script:Cur } else { Get-PresetByName $Name }
    if (-not $src) { return $null }
    $p = ConvertTo-Profile $src; $p.name = Get-UniquePresetName (Tx '{0} copy' $Name)
    Save-Preset $p
    Refresh-PresetList
    Show-Toast (Tx 'Preset added. "{0}"' ([string]$p.name)) 1
    return $p.name
}
function Rename-CurrentPreset([string]$Name = '', [string]$NewName = '') {
    $old = if ($Name) { $Name } else { [string]$script:Cur.name }
    if (-not (Get-PresetByName $old)) { return }
    $n = if ($NewName) { $NewName } else { [Dlg]::Prompt($script:Form, (Tx 'Rename preset'), (Tx 'New name'), $old) }
    if (-not $n) { return }
    $n = $n.Trim(); if (-not $n -or $n -eq $old -or -not (Test-PresetNameFree $n)) { return }
    Flush-StoreSave
    foreach ($p in @($script:Store.presets)) { if ($p.name -eq $old) { $p.name = $n } }
    if ([string]$script:Cur.name -eq $old) { $script:Cur.name = $n; $script:Store.working = $script:Cur }
    [void](Update-GamePresetRefs $old $n)
    foreach ($e in @($script:Store.settings.presetModules)) { if ($e -and [string]$e.name -eq $old) { $e.name = $n } }
    Save-Store
    Refresh-PresetList; Update-Ui
}
function Remove-CurrentPreset([string]$Name = '', [switch]$NoConfirm) {
    $n = if ($Name) { $Name } else { [string]$script:Cur.name }
    $names = @(Get-Presets | ForEach-Object { [string]$_.name })
    if ($names -notcontains $n) { return }
    if ($names.Count -le 1) { Show-Toast (Tx 'Keep one preset. The last one stays.') 2; return }
    $isCur = $n -eq [string]$script:Cur.name
    if ($isCur -and $script:Store.state.active) { Show-Toast (Tx 'Preset in use. Back to normal first.') 2; return }
    if (-not $NoConfirm -and -not [Dlg2]::Confirm($script:Form, (Tx 'Delete this preset?'), (Tx '"{0}" is deleted. This can''t be undone.' (Get-PresetLabel $n)), (Tx 'Delete'), $true)) { return }
    Flush-StoreSave
    [void](Remove-Preset $n)
    [void](Update-GamePresetRefs $n '')
    if ($isCur) {
        $next = @(Get-Presets)[0]
        $old = $script:Cur
        $script:Cur = ConvertTo-Profile $next
        foreach ($f in 'mCross', 'cross', 'mOver', 'over') { if ($old.PSObject.Properties[$f]) { $script:Cur.$f = $old.$f } }   # on-screen modules travel along
        [void](Set-CurPartsFromPreset)
        $script:Store.working = $script:Cur
    }
    Save-Store
    Refresh-PresetList; Sync-UiFromProfile
    Show-Toast (Tx 'Preset deleted.')
}
# A shipped preset (Tryhard, Performance, Balanced) back to its shipped values; its name and place stay.
function Reset-ShippedPreset([string]$Name = '', [switch]$NoConfirm) {
    $n = if ($Name) { $Name } else { [string]$script:Cur.name }
    $old = Get-PresetByName $n
    if (-not $old -or -not (Test-ShippedPreset $n)) { return $false }
    if (-not $NoConfirm -and -not [Dlg2]::Confirm($script:Form, (Tx 'Reset this preset?'), (Tx '"{0}" goes back to its shipped values.' (Get-PresetLabel $n)), (Tx 'Reset'), $false)) { return $false }
    Flush-StoreSave
    $best = if ([string]$old.res) { [string]$old.res } else { '' }
    $fresh = @(Get-ShippedPresets $best | Where-Object { [string]$_.name -eq $n })[0]
    if (-not $fresh) { return $false }
    $fresh = ConvertTo-Profile $fresh
    foreach ($f in 'mCross', 'cross', 'mOver', 'over') { if ($old.PSObject.Properties[$f]) { $fresh.$f = $old.$f } }
    $ps = @($script:Store.presets)
    for ($i = 0; $i -lt $ps.Count; $i++) { if ($ps[$i] -and [string]$ps[$i].name -eq $n) { $ps[$i] = $fresh } }
    $script:Store.presets = $ps
    if ([string]$script:Cur.name -eq $n) {
        $keep = $script:Cur
        $script:Cur = ConvertTo-Profile $fresh
        foreach ($f in 'mCross', 'cross', 'mOver', 'over') { if ($keep.PSObject.Properties[$f]) { $script:Cur.$f = $keep.$f } }
        [void](Set-CurPartsFromPreset)
        $script:Store.working = $script:Cur
        Save-Store
        Sync-UiFromProfile
        [void](Invoke-UiSwitchPreset -Quiet)
    } else { Save-Store }
    Refresh-PresetList
    Show-Toast (Tx 'Preset reset. "{0}" has its shipped values.' (Get-PresetLabel $n)) 1
    return $true
}
# Share a preset: the Sharing page with this preset ready to send (code or file), else a code on the clipboard.
function Send-PresetShare([string]$Name = '') {
    if (-not $Name) { $Name = [string]$script:Cur.name }
    if (Test-Path Function:\Open-SharingPage) { Open-SharingPage -Kind 'preset' -Id $Name; return }
    $p = if ($Name -eq [string]$script:Cur.name) { $script:Cur } else { Get-PresetByName $Name }
    if (-not $p) { return }
    try { [Windows.Forms.Clipboard]::SetText((New-ShareProfileCode (ConvertTo-Profile $p))); Show-Toast (Tx 'Code copied. Paste it to a friend.') 1 }
    catch { Write-Log WARN "Share preset: $($_.Exception.Message)"; Show-Toast (Tx 'Couldn''t copy the code. Details in the log.') 2 }
}
# Paste a share code from the clipboard ("+" card > Paste code); asks for it when the clipboard has none.
function Import-PresetFromClipboard {
    $c = ''
    try { $c = [string][Windows.Forms.Clipboard]::GetText() } catch { }
    if ($c -notmatch '\A\s*(FCS1|TRYHARD1)') { $c = [Dlg]::Prompt($script:Form, (Tx 'Paste code' -C dialog), (Tx 'Preset code'), '') }
    if ($c) { Import-FromCode ($c.Trim()) }
}

# The "..." menu of a preset card (and right-click). Same actions as the Presets editor picker.
function Get-PresetMenuItems([string]$Name) {
    $l = New-Object Collections.Generic.List[object]
    $l.Add(@('Edit', { param($n) Open-PresetEditor '' $n }))   # i18n: keys#menu
    $l.Add(@('Rename', { param($n) Rename-CurrentPreset $n }))   # i18n: keys#menu
    $l.Add(@('Duplicate', { param($n) [void](Copy-PresetByName $n) }))   # i18n: keys#menu
    $l.Add(@("Share$([char]0x2026)", { param($n) Send-PresetShare $n }))   # i18n-ok (translated when drawn)
    if (Test-ShippedPreset $Name) { $l.Add(@('Reset', { param($n) [void](Reset-ShippedPreset $n) })) }   # i18n: keys#menu
    if (@(Get-Presets).Count -gt 1) { $l.Add(@('Delete', { param($n) Remove-CurrentPreset $n })) }   # i18n: keys#menu
    return $l.ToArray()
}
function Show-PresetCardMenu([string]$Name, $Ctl, $Pt) {
    if ($script:Headless -or -not $Name) { return }
    $m = New-Object Windows.Forms.ContextMenuStrip
    foreach ($e in @(Get-PresetMenuItems $Name)) {
        $k = [string]$e[0]
        $label = if ($k -like 'Share*') { (Tx 'Share...') -replace '\.\.\.$', [string][char]0x2026 } else { Tx $k -C menu }
        $mi = $m.Items.Add($label); $act = $e[1]; $nm = $Name
        $mi.Add_Click(({ & $act $nm }).GetNewClosure())
    }
    $m.Show($Ctl, $Pt)
}
function Show-PresetAddMenu($Ctl, $Pt) {
    if ($script:Headless) { return }
    $m = New-Object Windows.Forms.ContextMenuStrip
    $a = $m.Items.Add((Tx 'New preset')); $a.Add_Click({ New-PresetFromCurrent })
    $b = $m.Items.Add((Tx 'Paste code' -C dialog)); $b.Add_Click({ Import-PresetFromClipboard })
    $m.Show($Ctl, $Pt)
}

function Import-FromCode([string]$Code) {
    $sc = Read-ShareCode $Code
    if ($sc.Ok) {
        if ($sc.Kind -ne 'preset') {
            $msg = switch ([string]$sc.Kind) {
                'crosshair' { Tx 'Not a preset code. This one is a crosshair.' }
                'overlay' { Tx 'Not a preset code. This one is an overlay.' }
                default { Tx 'Not a preset code. This one is a {0}.' ([string]$sc.Kind) }
            }
            Show-Toast $msg 2; return
        }
        $p = ConvertFrom-ShareProfile $sc.Data
    } elseif ($Code -match '\AFCS1') { Show-Toast $sc.Message 2; return }
    else { $p = Import-ProfileCode $Code }   # older TRYHARD1: codes still work
    if (-not $p) { [Fx]::ShakePressed(); Show-Toast (Tx 'Invalid code. Check it and paste again.') 2; return }
    $p.name = Get-UniquePresetName $p.name
    Save-Preset $p; Refresh-PresetList
    Show-Toast (Tx 'Preset added. "{0}"' ([string]$p.name)) 1
}
