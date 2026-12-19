# Extra tools (Utilities): the external programs FastConfig can use but never ships, downloads or installs.
# One shared table (src\core\ExtraTools.ps1) feeds this page and the prompt
# that opens when a feature needs a tool that is not installed. Nothing here starts a download: the browser opens on the
# page of the tool ONLY when the player clicks 'Open download page'.
# -Shots / tests ($script:Headless): no dialog, no browser; the calls are recorded in $script:ExtraToolsOpened / Prompted.

$script:ExtraToolsPrompted = @()
$script:ExtraToolSel = 'ds4windows'
$script:ExtraToolFilter = 0          # 0 all, 1 Controller, 2 Audio, 3 Video
$script:ExtraToolsGroupsUi = @('All', 'Controller', 'Audio', 'Video')   # i18n: keys#group

# ---------- the prompt: what is needed, what it does, 'Open download page' (steps and risks stay on the page) ----------
function Get-ExtraToolPromptText($T, [string]$Why = '') {
    $head = if ($Why) { "$Why`n`n" } else { '' }
    $one = if ($script:ExtraToolShort -and $script:ExtraToolShort[$T.Id]) { $script:ExtraToolShort[$T.Id] } else { $T.What }
    $head + (Tx $one) + "`n" + (Tx 'Steps and risks: Extra tools page. FastConfig installs nothing.')
}
# Shows the dialog for one tool. Returns $true when the player chose 'Open download page' (and the page was opened).
function Show-ExtraToolPrompt([string]$Id, [string]$Why = '', [string]$Title = '') {
    $t = Get-ExtraTool $Id
    if (-not $t) { return $false }
    $script:ExtraToolsPrompted += $Id
    if ($script:Headless -or -not ('Dlg2' -as [type])) { return $false }   # tests / -Shots: nothing is shown, nothing is opened
    $st = Get-ExtraToolState $Id
    $ttl = if ($Title) { $Title } elseif ($st.State -eq 'Installed') { Tx '{0} (installed)' $t.Name } else { Tx 'Extra tool needed: {0}' $t.Name }
    $pick = [Dlg2]::Choice($script:Form, $ttl, (Get-ExtraToolPromptText $t $Why), [string[]]@((Tx 'Not now'), (Tx 'Open download page')), 1, -1)
    if ($pick -eq 1) {
        if (-not (Open-ExtraToolPage $Id)) { Show-Toast (Tx 'Could not open the page. Address: {0}' $t.Url) 2; return $false }
        return $true
    }
    return $false
}
# Before a feature that needs an external tool: $true when the need is met (or unknown); else the prompt is shown and $false.
# $Need = 'drift' | 'bass' | 'video' (table: $script:ExtraNeeds).
function Invoke-ExtraToolGate([string]$Need, [string]$Why = '') {
    $t = Get-ExtraToolMissing $Need
    if (-not $t) { return $true }
    [void](Show-ExtraToolPrompt $t.Id $Why)
    return $false
}

# ---------- state text ----------
function Get-ExtraToolStateText([string]$Id) {
    $s = Get-ExtraToolState $Id
    if ($s.State -eq 'Installed') { return (Tx 'Installed' -C tool) }
    Tx 'Not found' -C tool
}
function Open-ExtraToolsPage([string]$Id = '') {
    if ($Id -and (Get-ExtraTool $Id)) { $script:ExtraToolSel = $Id }
    if (Get-Command Show-Page -ErrorAction SilentlyContinue) { Show-Page 'ExtraTools' }
    if ($script:UI.ExtraToolsPage) { Sync-ExtraToolsPage }
}

# ---------- the Extra tools page (list left, detail right) ----------
# One line per tool, on the page and in the prompt; steps, limits and risks are folded under 'Steps and risks'.
$script:ExtraToolShort = @{
    ds4windows = 'Sets a dead zone on your pad before the game sees it.'   # i18n: keys
    hidhide = 'Hides the real pad, so the game sees only one.'   # i18n: keys
    rewasd = 'Paid remapper: dead zones, curves, button remapping.'   # i18n: keys
    steaminput = 'Dead zone and curve for your pad, through Steam.'   # i18n: keys
    equalizerapo = 'Equalizer for all sound, for example a bass boost.'   # i18n: keys
    peace = 'Easy sliders for Equalizer APO.'   # i18n: keys
    ffmpeg = 'Lets Decor use short videos.'   # i18n: keys
}
$script:ExtraToolOpenFold = $false

function Build-ExtraToolsPage($pg) {
    $u = $script:UI
    $u.ExtraToolsPage = $pg
    [void](Add-PageHeader $pg (Tx 'Extra tools'))
    $u.XtFilter = New-Object Segmented; $u.XtFilter.SetBounds(440, 26, 360, 36); $u.XtFilter.Font = [Th]::H(9)
    foreach ($n in $script:ExtraToolsGroupsUi) { [void]$u.XtFilter.Items.Add((Tx $n -C group)) }
    $pg.Controls.Add($u.XtFilter)
    $u.XtFilter.SetSelectedSilently(0)
    $u.XtFilter.Add_SelectedChanged({ $i = $script:UI.XtFilter.SelectedIndex; if ($i -ge 0) { $script:ExtraToolFilter = $i; Sync-ExtraToolsPage } })

    $l = Add-Card $pg '' 40 88 250 436
    $u.XtList = @()
    for ($i = 0; $i -lt 8; $i++) {
        $b = Add-Btn $l '' 14 (14 + $i * 48) 222 42
        $b.Font = [Th]::F(9.5, [Drawing.FontStyle]::Regular); $b.KeepPad = $true; $b.Visible = $false
        $b.Add_Click({ if ($this.Tag) { $script:ExtraToolSel = [string]$this.Tag; Sync-ExtraToolsPage } })
        $u.XtList += $b
    }
    $u.XtCheck = Add-Btn $l (Tx 'Check again') 14 386 222 36
    $u.XtCheck.Add_Click({ Sync-ExtraToolsPage })

    $r = Add-Card $pg '' 306 88 494 220
    $u.XtCard = $r
    $u.XtName = Add-Text $r '' 24 16 446 34 15 'Text' -Bold
    $u.XtMeta = Add-Text $r '' 24 50 446 20 9 'Muted'
    $u.XtWhat = Add-Text $r '' 24 80 446 22 9.5 'Text'
    $u.XtOpen = Add-PrimaryBtn $r (Tx 'Open download page') 24 118 220 40
    $u.XtOpen.Add_Click({ Invoke-ExtraToolOpen $script:ExtraToolSel })
    $u.XtFold = Add-Btn $r (Tx 'Steps and risks') 256 118 160 40
    $u.XtFold.Add_Click({ $script:ExtraToolOpenFold = -not $script:ExtraToolOpenFold; Sync-ExtraToolsPage })
    $u.XtNote = Add-Text $r (Tx 'Nothing installs by itself.') 24 176 446 20 9 'Muted'

    $d = New-Object Windows.Forms.Panel; $d.SetBounds(1, 208, 492, 340); $d.BackColor = [Th]::Card; $d.Visible = $false; $r.Controls.Add($d); $u.XtDetail = $d
    [void](Add-Divider $d 23 0 446)
    [void](Add-Caption $d (Tx 'Install' -C tool) 23 10 200)
    $u.XtSteps = Add-Text $d '' 23 32 446 100 9 'Text'
    $u.XtCaveatCap = Add-Caption $d (Tx 'Per device') 23 140 200
    $u.XtCaveat = Add-Text $d '' 23 162 446 40 9 'Muted'
    $u.XtRisksCap = Add-Caption $d (Tx 'Risks') 23 210 200
    $u.XtRisks = Add-Text $d '' 23 232 446 60 9 'Muted'
    Sync-ExtraToolsPage
}
# 'Open download page': a short question comes first (what the tool does); the browser opens only on its button.
function Invoke-ExtraToolOpen([string]$Id) {
    $t = Get-ExtraTool $Id; if (-not $t) { return }
    if (Show-ExtraToolPrompt $Id '' (Tx 'Open the download page of {0}?' $t.Name)) { Show-Toast (Tx 'Download page of {0} opened in your browser.' $t.Name) 1 }
}
function Sync-ExtraToolsPage {
    $u = $script:UI
    if (-not $u.XtList) { return }
    $g = @('', 'Controller', 'Audio', 'Video')[[Math]::Max(0, [Math]::Min(3, $script:ExtraToolFilter))]   # i18n-ok (group ids)
    $tools = @(Get-ExtraTools $g)
    if (-not ($tools | Where-Object { $_.Id -eq $script:ExtraToolSel })) { if ($tools.Count) { $script:ExtraToolSel = $tools[0].Id } }
    for ($i = 0; $i -lt $u.XtList.Count; $i++) {
        $b = $u.XtList[$i]
        if ($i -lt $tools.Count) {
            $t = $tools[$i]; $st = Get-ExtraToolStateText $t.Id
            $b.Text = $(if (Test-ExtraToolInstalled $t.Id) { "$($t.Name)   $([char]0x00B7)   $st" } else { $t.Name }); $b.Tag = $t.Id; $b.Primary = ($t.Id -eq $script:ExtraToolSel); $b.Visible = $true; $b.Invalidate()
        } else { $b.Visible = $false; $b.Tag = $null }
    }
    $t = Get-ExtraTool $script:ExtraToolSel
    if (-not $t) { return }
    $u.XtName.Text = $t.Name
    $u.XtMeta.Text = "$(Tx $t.Price -C price)  $([char]0x00B7)  $(Get-ExtraToolStateText $t.Id)"
    $u.XtWhat.Text = $(if ($script:ExtraToolShort[$t.Id]) { Tx $script:ExtraToolShort[$t.Id] } else { Tx $t.What })
    $n = 0; $u.XtSteps.Text = (@($t.Steps) | ForEach-Object { $n++; "$n. $(Get-ExtraToolStepText $_)" }) -join "`n"
    $u.XtCaveat.Text = (Tx $t.Caveat)
    $u.XtRisks.Text = (Tx $t.Risks)
    $u.XtFold.Text = if ($script:ExtraToolOpenFold) { Tx 'Hide details' } else { Tx 'Steps and risks' }; $u.XtFold.Invalidate()
    # the fold: each block as tall as its own text, the card follows
    $h = { param($l) [Windows.Forms.TextRenderer]::MeasureText($l.Text, $l.Font, (New-Object Drawing.Size 446, 0), [Windows.Forms.TextFormatFlags]::WordBreak).Height + 4 }
    $y = 32
    $u.XtSteps.SetBounds(23, $y, 446, (& $h $u.XtSteps)); $y += $u.XtSteps.Height + 10
    $u.XtCaveatCap.Top = $y; $y += 20
    $u.XtCaveat.SetBounds(23, $y, 446, (& $h $u.XtCaveat)); $y += $u.XtCaveat.Height + 10
    $u.XtRisksCap.Top = $y; $y += 20
    $u.XtRisks.SetBounds(23, $y, 446, (& $h $u.XtRisks)); $y += $u.XtRisks.Height + 8
    $u.XtDetail.Height = $y
    $u.XtDetail.Visible = $script:ExtraToolOpenFold
    $u.XtCard.Height = if ($script:ExtraToolOpenFold) { 208 + $y + 12 } else { 212 }
    $u.XtCard.Invalidate()
    # long steps run past the window: the page scrolls only then
    $pg = $u.ExtraToolsPage
    $pg.AutoScrollPosition = New-Object Drawing.Point 0, 0
    $pg.AutoScroll = $script:ExtraToolOpenFold -and $pg.ClientSize.Height -gt 200 -and (88 + $u.XtCard.Height + 16) -gt $pg.ClientSize.Height
    if ($pg.AutoScroll) { [DarkScroll]::Apply($pg) }
}
