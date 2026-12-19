# The PC boost page (the three boost groups of src\core\SplitModules.ps1 as three sections) and the helpers it shares with
# BoostModulePage.ps1: a switch per tweak, its own setting where it has one.

function Get-GroupPageState([string]$Gid) { if ($script:GroupPages) { return $script:GroupPages[$Gid] }; return $null }

# One line: the switch ("FastConfig sets this") with the setting's name. The value control is added by the caller.
function Add-GroupSwitch($Card, $H, [string]$Part, [string]$Title, [int]$Y, [int]$W = 290) {
    $sw = Add-Switch $Card $Title 17 $Y $W
    $sw.Tag = "$($H.Gid)|$Part"
    $sw.Add_CheckedChanged({ if (-not $script:Loading) { $k = ([string]$this.Tag).Split('|'); Invoke-GroupPart $k[0] $k[1] ([bool]$this.Checked) } })
    $H.Switches[$Part] = $sw
    return $sw
}
function Invoke-GroupPart([string]$Gid, [string]$Part, [bool]$On) {
    $r = Set-SplitPartOn $Part $On
    if (-not $r.Ok -and $r.Message) { Show-Toast $r.Message 2 }
    Update-GroupViews $Gid
}
# After a change made on a module page: the page, its header pill, the Home list and the live screen follow.
function Update-GroupViews([string]$Gid) {
    $h = Get-GroupPageState $Gid
    if ($h) { Sync-GroupPage $h.Page }
    if (Test-Path Function:\Sync-ModuleHeaderPill) { Sync-ModuleHeaderPill }
    if (Test-Path Function:\Update-HomeRows) {   # Home is refreshed when it is shown again: a hidden one costs nothing here
        if ($script:UI.HomePage -and -not $script:UI.HomePage.Visible) { $script:HomeDirty = $true } else { try { Update-HomeRows } catch { } }
    }
}
# A click shows its result at once; the rest of the app (Home, presets, header) follows right after.
function Show-GroupChangeNow([string]$Gid) {
    $h = Get-GroupPageState $Gid
    if ($h -and $h.Page -and $h.Page.Visible) { Sync-GroupPage $h.Page; $h.Page.Refresh() }
}
# The quality preset: every level of the list at once.
function Set-GroupQuality([int]$Q) {
    if ($script:Loading -or -not $script:Cur -or (Test-SplitLocked 'gfx')) { return }
    Set-ProfileQuality $script:Cur $Q
    Set-SplitPresetParts (Get-SplitGroup 'gfx') @((Get-SplitGroup 'gfx').Parts | Where-Object { $_ -ne 'gfxresolution' }) $true
    Save-Working
    Show-GroupChangeNow 'gfx'
    if (Test-Path Function:\Sync-UiFromProfile) { Sync-UiFromProfile }
    Update-GroupViews 'gfx'
}

function Add-GroupSegmented($Card, [string[]]$Items, [int]$X, [int]$Y, [int]$W) {
    $sg = New-Object Segmented; $sg.SetBounds($X, $Y, $W, 32); $sg.Font = [Th]::H(8.5)
    foreach ($i in $Items) { [void]$sg.Items.Add($i) }
    $Card.Controls.Add($sg)
    return $sg
}

# ---------- PC boost: one page, three sections ----------
# Fortnite's graphics and performance are on the game page (src\app\GamesPage.ps1), colours on 'Screen and colours'.
function Build-PcBoostPage($pg) {
    Add-PageHeader $pg (Tx 'PC boost')
    $pg.AutoScroll = $true; if ('DarkScroll' -as [type]) { [DarkScroll]::Apply($pg) }
    if (-not $script:GroupPages) { $script:GroupPages = @{} }
    $b = Add-Btn $pg (Tx 'Recommended') 470 26 160 32 -Primary; $b.Add_Click({ Set-BoostRecommended })
    $un = Add-Btn $pg (Tx 'Undo all') 640 26 160 32; $un.Add_Click({ Set-BoostIncluded $false; Sync-PcBoostPage })
    $tag = @{ Boost = @(); State = (Add-Text $pg '' 42 70 758 20 9 'Muted'); Admin = $null }
    $y = 96
    foreach ($gid in $script:BoostGroupIds) {
        $g = Get-SplitGroup $gid
        $h = @{ Gid = $gid; Page = $pg; Switches = @{}; Values = @{}; Dns = $null; Apps = $null }
        $script:GroupPages[$gid] = $h; $tag.Boost += $h
        [void](Add-Caption $pg (Tx ([string]$g.Title)) 42 $y 500)
        $y = Build-BoostGroup $pg $h ($y + 26)
    }
    if (@($script:BoostGroupIds | ForEach-Object { (Get-SplitGroup $_).Parts } | Where-Object { (Get-BoostModuleDef $_).Admin }).Count) {
        $a = Add-Btn $pg (Tx 'Restart as admin') 280 26 180 32
        $a.Add_Click({ if (Test-Path Function:\Invoke-BoostAdminUi) { Invoke-BoostAdminUi } })
        $tag.Admin = $a
    }
    $pg.Tag = $tag
    $pg.Add_VisibleChanged({ if ($this.Visible) { Sync-PcBoostPage } })
    Sync-GroupPage $pg
}
function Sync-PcBoostPage { if ($script:Pages -and $script:Pages.Contains('PcBoost')) { Sync-GroupPage $script:Pages['PcBoost'] } }
function Set-BoostRecommended {
    foreach ($gid in $script:BoostGroupIds) {
        foreach ($part in @((Get-SplitGroup $gid).Default)) {
            if (Test-SplitPartOn $part) { continue }
            $r = Set-SplitPartOn $part $true
            if (-not $r.Ok -and $r.Message) { Show-Toast $r.Message 2 }
        }
    }
    Sync-PcBoostPage
    if (Test-Path Function:\Update-HomeRows) { $script:HomeDirty = $true }
}

# ---------- build and sync ----------
function Sync-GroupPage($pg) {
    $t = $pg.Tag; if ($t -isnot [hashtable] -or -not $t.Boost) { return }
    $was = $script:Loading; $script:Loading = $true
    try {
        foreach ($h in $t.Boost) {
            foreach ($part in @($h.Switches.Keys)) {
                $sw = $h.Switches[$part]
                $sw.Checked = Test-SplitPartOn $part
                $sw.Enabled = -not ((Test-BoostModuleLocked $part) -and -not $sw.Checked)
            }
            Sync-BoostGroup $h
        }
        if ($t.Admin) { $t.Admin.Visible = @($t.Boost | ForEach-Object { (Get-SplitGroup $_.Gid).Parts } | Where-Object { Test-BoostModuleLocked $_ }).Count -gt 0 }
        $n = @(Get-BoostPartsOn).Count
        $t.State.Text = if ($n) { Tx 'On: FastConfig applies the switched-on lines when you press Activate and undoes them afterwards.' } else { Tx 'Off. Nothing is changed.' }
    } finally { $script:Loading = $was }
}
