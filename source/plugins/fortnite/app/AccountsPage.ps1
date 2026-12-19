# Two tools of the game page family (REORG-PLAN 2.2): Key presets (page key KeyPresets) and Epic accounts (page key Accounts).
# Each is one full-width card: a list with its actions under it, or a short empty state while there is nothing. Logic lives in src\core\Accounts.ps1; this file is UI only.
# Launching the game is NOT here: it is the Game page (Launch section). Nothing here exports a login: the only shared
# file is a key preset (.fckeys = Fortnite's key file), saved Epic logins stay encrypted on this PC and have no export.
# Event handlers are not closures: they read $script:UI and call script functions.

function Format-SavedDate($Value) {
    try { return (Format-UiDate ([datetime]::Parse([string]$Value, [Globalization.CultureInfo]::InvariantCulture)) 'd MMM yyyy') } catch { return '' }   # i18n-ok
}

# ---------------- Shared card layout ----------------
# The card is only as tall as what it holds. Empty: a title, one line, the way in (primary). Filled: the list (2 to 6
# rows), the actions under it (the first one primary) and the footer note.
# Empty: the shared empty state (docs\REVIEW-v1-beauty.md 26), centred: the page icon in a soft circle, a 13 pt title,
# one line, the buttons, then the note.
function New-ListCard($pg, [string]$EmptyTitle, [string]$EmptyHint, [string]$Note, [string]$Icon = 'info') {
    $c = Add-Card $pg '' 40 88 760 148
    $list = New-Object RichList; $list.SetBounds(16, 16, 728, 112); $c.Controls.Add($list)
    $art = New-Object EmptyArt; $art.Icon = $Icon; $art.SetBounds(344, 36, 72, 72); $art.BackColor = $c.BackColor; $c.Controls.Add($art)
    $t = Add-Text $c $EmptyTitle 22 120 716 26 13 'Text' -Bold; $t.Font = [Th]::H(13); $t.TextAlign = 'MiddleCenter'
    $h = Add-Text $c $EmptyHint 22 148 716 20 9.5 'Muted'; $h.TextAlign = 'MiddleCenter'
    $dv = Add-Divider $c 22 140 716
    $n = Add-Text $c $Note 22 200 716 18 8.5 'Muted'
    return @{ Card = $c; List = $list; Title = $t; Hint = $h; Div = $dv; Note = $n; Art = $art }
}
# $Buttons: @{ B = button; W = width; Filled = shown with items; Empty = shown while empty; Main = primary of that state }
function Set-ListCardLayout($V, $Buttons, [int]$Count) {
    $empty = ($Count -eq 0)
    $V.Title.Visible = $empty; $V.Hint.Visible = $empty; if ($V.Art) { $V.Art.Visible = $empty }
    $V.List.Visible = -not $empty; $V.Div.Visible = -not $empty
    $lh = [Math]::Max(2, [Math]::Min(6, $Count)) * $V.List.ItemH
    $by = if ($empty) { 186 } else { 16 + $lh + 24 }
    if (-not $empty) { $V.List.Height = $lh; $V.Div.Top = 16 + $lh + 8; $V.List.Done() }
    $x = 22
    if ($empty) {   # the buttons centred under the empty state
        $tw = 0; foreach ($e in @($Buttons)) { if ($e.Empty) { $tw += $e.W + 12 } }
        $x = [int](($V.Card.Width - ($tw - 12)) / 2)
    }
    foreach ($e in @($Buttons)) {
        $show = if ($empty) { [bool]$e.Empty } else { [bool]$e.Filled }
        $e.B.Visible = $show
        if (-not $show) { continue }
        $e.B.Primary = if ($empty) { [bool]$e.EmptyMain } else { [bool]$e.Main }
        $e.B.SetBounds($x - 6, $by - 6, $e.W + 13, 51)   # KeepPad: the visible button is 6 px inside the control
        $e.B.Invalidate(); $x += $e.W + 12
    }
    $V.Note.Top = $by + 48; $V.Note.TextAlign = if ($empty) { 'MiddleCenter' } else { 'TopLeft' }
    $V.Card.Height = $by + $(if ($empty) { 104 } else { 76 })   # empty: 40 px under the note
    $V.Card.Invalidate()
}

# ---------------- Key presets ----------------
function Build-KeyPresetsPage($pg) {
    $u = $script:UI
    Add-PageHeader $pg (Tx 'Key presets')
    $v = New-ListCard $pg (Tx 'No key presets yet') (Tx 'Set your keys in Fortnite, close it, then save them.') (Tx 'Close Fortnite before applying a preset.') 'keypresets'
    $u.KeyView = $v; $u.KeyList = $v.List
    $u.KeyList.Add_SelectionChangeCommitted({ Update-KeyPresetsUi })
    $c = $v.Card
    $ap = Add-PrimaryBtn $c (Tx 'Apply') 22 86 120; $ap.Add_Click({ Invoke-KeyApply })
    $sv = Add-PrimaryBtn $c (Tx 'Save current') 22 86 140; $sv.Add_Click({ Invoke-KeySave })
    $im = Add-PrimaryBtn $c (Tx 'Import') 22 86 100; $im.Add_Click({ Invoke-KeyImport })
    $ex = Add-PrimaryBtn $c (Tx 'Export') 22 86 100; $ex.Add_Click({ Invoke-KeyExport })
    $dl = Add-PrimaryBtn $c (Tx 'Delete') 22 86 100; $dl.Add_Click({ Invoke-KeyRemove })
    $u.KeyButtons = @(
        @{ B = $ap; W = 120; Filled = $true; Main = $true }
        @{ B = $sv; W = 140; Filled = $true; Empty = $true; EmptyMain = $true }
        @{ B = $im; W = 100; Filled = $true; Empty = $true }
        @{ B = $ex; W = 100; Filled = $true }
        @{ B = $dl; W = 100; Filled = $true })
    $u.KeyNeedBtns = @($ap, $ex, $dl)   # act on the selected row: greyed while nothing is selected
    $pg.Add_VisibleChanged({ if ($this.Visible) { Update-KeyPresetsUi -Reload } })
    Update-KeyPresetsUi -Reload
}

function Update-KeyPresetsUi([switch]$Reload) {
    $u = $script:UI; if (-not $u.KeyList) { return }
    if ($Reload -or $null -eq $script:KeyIds) {
        $keep = Get-SelectedId $u.KeyList $script:KeyIds
        $script:KeyIds = @(); $u.KeyList.Clear()
        foreach ($k in @(Get-KeyPresets)) {
            $script:KeyIds += [string]$k.id
            $d = Format-SavedDate $k.savedAt
            $u.KeyList.Add([string]$k.name, $(if ($d) { Tx 'Saved {0}' $d } else { '' }), '', '', 0, $false)
        }
        $u.KeyList.Done()
        $i = if ($keep) { [Array]::IndexOf([string[]]$script:KeyIds, $keep) } else { -1 }
        if ($i -lt 0 -and $script:KeyIds.Count -gt 0) { $i = 0 }
        $u.KeyList.SelectedIndex = $i
        Set-ListCardLayout $u.KeyView $u.KeyButtons $script:KeyIds.Count
    }
    $has = ($script:KeyIds.Count -gt 0 -and $u.KeyList.SelectedIndex -ge 0)
    foreach ($b in @($u.KeyNeedBtns)) { if ($b) { $b.Enabled = $has } }   # no button that does nothing
}

# ---------------- Epic accounts ----------------
function Build-AccountsPage($pg) {
    $u = $script:UI
    Add-PageHeader $pg (Tx 'Epic accounts')
    $v = New-ListCard $pg (Tx 'No account saved') (Tx 'Sign in to Epic Games with Remember me on, then save it.') (Tx 'Logins stay encrypted on this PC. Switching restarts Epic Games.') 'accounts'
    $u.AccView = $v; $u.AccList = $v.List
    $u.AccList.Add_SelectionChangeCommitted({ Update-AccountsListUi })
    $c = $v.Card
    $sw = Add-PrimaryBtn $c (Tx 'Switch') 22 86 120; $sw.Add_Click({ Invoke-AccountSwitch })
    $sv = Add-PrimaryBtn $c (Tx 'Save current') 22 86 140; $sv.Add_Click({ Invoke-AccountSave })
    $rm = Add-PrimaryBtn $c (Tx 'Remove') 22 86 100; $rm.Add_Click({ Invoke-AccountRemove })
    $rn = Add-PrimaryBtn $c (Tx 'Rename') 22 86 100; $rn.Add_Click({ Invoke-AccountRename })
    $u.AccButtons = @(
        @{ B = $sw; W = 120; Filled = $true; Main = $true }
        @{ B = $sv; W = 140; Filled = $true; Empty = $true; EmptyMain = $true }
        @{ B = $rn; W = 100; Filled = $true }
        @{ B = $rm; W = 100; Filled = $true })
    $u.AccNeedBtns = @($sw, $rn, $rm)   # greyed while nothing is selected
    # after a switch: the launcher opens again, or stays closed
    $rc = Add-Card $pg '' 40 440 760 80; $u.AccRestartCard = $rc
    [void](Add-Caption $rc (Tx 'Launcher restart') 22 12 300)
    $u.AccReopen = Add-Switch $rc (Tx 'Reopen the Epic launcher after a switch') 17 40 500
    $u.AccReopen.Add_CheckedChanged({ if (-not $script:Loading) { Set-AccountReopenLauncher ([bool]$this.Checked) } })
    $pg.Add_VisibleChanged({ if ($this.Visible) { Update-AccountsListUi -Reload } })
    Update-AccountsListUi -Reload
}

function Update-AccountsListUi([switch]$Reload) {
    $u = $script:UI; if (-not $u.AccList) { return }
    if ($Reload -or $null -eq $script:AccIds) {
        $keep = Get-SelectedId $u.AccList $script:AccIds
        $act = Get-ActiveAccountId
        $script:AccIds = @(); $u.AccList.Clear()
        foreach ($a in @(Get-Accounts)) {
            $script:AccIds += [string]$a.id
            $d = Format-SavedDate $a.savedAt
            $note = (@($(if ($d) { Tx 'Saved {0}' $d }), $(if ($a.hasKeys) { Tx 'with its keys' })) | Where-Object { $_ }) -join (' ' + [char]0x00B7 + ' ')
            $u.AccList.Add([string]$a.name, $note, '', $(if ($a.id -eq $act) { Tx 'Active' } else { '' }), 0, $false)
        }
        $u.AccList.Done()
        $i = if ($keep) { [Array]::IndexOf([string[]]$script:AccIds, $keep) } else { -1 }
        if ($i -lt 0 -and $script:AccIds.Count -gt 0) { $si = [Array]::IndexOf([string[]]$script:AccIds, $act); $i = [Math]::Max(0, $si) }
        $u.AccList.SelectedIndex = $i
        Set-ListCardLayout $u.AccView $u.AccButtons $script:AccIds.Count
    }
    $has = ($script:AccIds.Count -gt 0 -and $u.AccList.SelectedIndex -ge 0)
    foreach ($b in @($u.AccNeedBtns)) { if ($b) { $b.Enabled = $has } }
    if ($u.AccReopen -and -not $u.AccReopen.IsDisposed) {
        $u.AccRestartCard.Top = $u.AccView.Card.Bottom + 16
        $was = $script:Loading; $script:Loading = $true; try { $u.AccReopen.Checked = [bool](Test-AccountReopenLauncher) } finally { $script:Loading = $was }
    }
    if (Get-Command Update-LaunchAccountCombo -ErrorAction SilentlyContinue) { Update-LaunchAccountCombo }
}

# Both lists (kept under this name: Settings closures and the page open hooks call it).
function Update-AccountsUi {
    if ($script:UI.KeyList) { Update-KeyPresetsUi -Reload }
    if ($script:UI.AccList) { Update-AccountsListUi -Reload }
}

function Get-SelectedId($List, $Ids) { $i = $List.SelectedIndex; if ($i -ge 0 -and $i -lt @($Ids).Count) { return [string]@($Ids)[$i] }; return '' }
function Show-Result($r) { Show-Toast $r.Message $(if ($r.Ok) { 1 } else { 2 }) }

function Invoke-AccountSave {
    if (-not (Test-EpicSessionPresent)) {
        if ((Get-Command Test-EpicInstalled -ErrorAction SilentlyContinue) -and -not (Test-EpicInstalled)) { Show-Toast (Tx 'Epic Games Launcher not found on this PC.') 2; return }
        Show-Toast (Tx 'No saved login in Epic Games yet. Sign in with Remember me ticked.') 2; return
    }
    $n = [Dlg]::Prompt($script:Form, (Tx 'Save current account'), (Tx 'Name for the account Epic Games is signed in to'), (Get-UniqueName (Tx 'Account') @(Get-Accounts | ForEach-Object { $_.name })))
    if (-not $n -or -not $n.Trim()) { return }
    if (Test-EpicLauncherRunning) {
        if (-not [Dlg2]::Confirm($script:Form, (Tx 'Close Epic Games?'), (Tx 'It must be closed so its login is written to disk. FastConfig closes it, saves the account and reopens it.'), (Tx 'Continue'), $false)) { return }
        Stop-EpicLauncher
        $r = Save-EpicAccount $n; [void](Start-EpicLauncher)
    } else { $r = Save-EpicAccount $n }
    Show-Result $r; Update-AccountsListUi -Reload
}
function Get-UniqueName([string]$Base, $Existing) { $i = 1; $n = $Base; while (@($Existing) -contains $n) { $i++; $n = "$Base $i" }; return $n }
function Invoke-AccountRemove {
    $id = Get-SelectedId $script:UI.AccList $script:AccIds; if (-not $id) { Show-Toast (Tx 'Select an account first'); return }
    if (-not [Dlg2]::Confirm($script:Form, (Tx 'Remove this account?'), (Tx 'Only the login FastConfig saved is deleted. The account itself is not touched.'), (Tx 'Remove'), $true)) { return }
    $script:UI.AccList.MarkSelected(); [Fx]::DeleteMarked()
    Remove-EpicAccount $id; Update-AccountsListUi -Reload; Show-Toast (Tx 'Account removed')
}
function Invoke-AccountRename {
    $id = Get-SelectedId $script:UI.AccList $script:AccIds; if (-not $id) { Show-Toast (Tx 'Select an account first'); return }
    $cur = @(Get-Accounts | Where-Object { $_.id -eq $id } | ForEach-Object { [string]$_.name }) | Select-Object -First 1
    $n = [Dlg]::Prompt($script:Form, (Tx 'Rename account'), (Tx 'Name'), $cur)
    if (-not $n -or -not $n.Trim()) { return }
    $r = Rename-EpicAccount $id $n; Show-Result $r; Update-AccountsListUi -Reload
}
function Invoke-AccountSwitch {
    $id = Get-SelectedId $script:UI.AccList $script:AccIds; if (-not $id) { Show-Toast (Tx 'Select an account first'); return }
    if (-not [Dlg2]::Confirm($script:Form, (Tx 'Switch account?'), (Tx 'Epic Games closes and reopens on the other account. Keys saved with that account are restored.'), (Tx 'Switch'), $false)) { return }
    $r = Switch-EpicAccount $id $false
    [void](Add-HistoryChange 'account' (Tx 'Account switch: {0}' $r.Message))
    Show-Result $r; Update-AccountsListUi -Reload
}

function Invoke-KeySave {
    $n = [Dlg]::Prompt($script:Form, (Tx 'Save current keys'), (Tx 'Name'), (Get-UniqueName (Tx 'Keys' -C default) @(Get-KeyPresets | ForEach-Object { $_.name })))
    if (-not $n -or -not $n.Trim()) { return }
    $r = Save-KeyPreset $n; Show-Result $r; Update-KeyPresetsUi -Reload; if ($r.Ok) { [Fx]::Saved((Tx 'Saved' -C done)) }
}
function Invoke-KeyApply {
    $id = Get-SelectedId $script:UI.KeyList $script:KeyIds; if (-not $id) { Show-Toast (Tx 'Select a key preset first'); return }
    Show-Result (Restore-KeyPreset $id)
}
function Invoke-KeyRemove {
    $id = Get-SelectedId $script:UI.KeyList $script:KeyIds; if (-not $id) { Show-Toast (Tx 'Select a key preset first'); return }
    if (-not [Dlg2]::Confirm($script:Form, (Tx 'Delete this key preset?'), (Tx 'The saved copy is deleted. Fortnite is not touched.'), (Tx 'Delete'), $true)) { return }
    $script:UI.KeyList.MarkSelected(); [Fx]::DeleteMarked()
    Remove-KeyPreset $id; Update-KeyPresetsUi -Reload; Show-Toast (Tx 'Key preset deleted')
}
function Invoke-KeyExport {
    $id = Get-SelectedId $script:UI.KeyList $script:KeyIds; if (-not $id) { Show-Toast (Tx 'Select a key preset first'); return }
    $d = New-Object Windows.Forms.SaveFileDialog; $d.Filter = (Tx 'FastConfig keys (*.fckeys)') + '|*.fckeys'; $d.FileName = "$id.fckeys"
    if ($d.ShowDialog($script:Form) -eq 'OK') { Show-Result (Export-KeyPreset $id $d.FileName) }
}
function Invoke-KeyImport {
    $d = New-Object Windows.Forms.OpenFileDialog; $d.Filter = (Tx 'FastConfig keys (*.fckeys)') + '|*.fckeys'
    if ($d.ShowDialog($script:Form) -ne 'OK') { return }
    $n = [Dlg]::Prompt($script:Form, (Tx 'Import key preset'), (Tx 'Name'), [IO.Path]::GetFileNameWithoutExtension($d.FileName))
    if (-not $n -or -not $n.Trim()) { return }
    Show-Result (Import-KeyPreset $d.FileName $n); Update-KeyPresetsUi -Reload
}

# "Epic account" choice of the active game (Game page, Home): '' = whatever Epic Games is signed in to now. Per game
# (Get-GameSetting / Set-GameSetting, src\core\Games.ps1); only a game that supports accounts shows the row.
function Update-LaunchAccountCombo {
    $u = $script:UI; $acc = @(Get-Accounts)
    $gid = Get-ActiveGameId; $want = [string](Get-GameSetting $gid 'launchAccount')
    $was = $script:Loading; $script:Loading = $true
    try {
        foreach ($c in @($u.GmAccount, $u.HomeAccount)) {
            if (-not $c) { continue }
            Set-ComboItems $c (@((Tx 'Current account')) + @($acc | ForEach-Object { [string]$_.name }))
            $i = 0; for ($k = 0; $k -lt $acc.Count; $k++) { if ($acc[$k].id -eq $want) { $i = $k + 1 } }
            $c.SelectedIndex = $i
        }
    } finally { $script:Loading = $was }
    $fnOn = -not (Get-Command Test-GameFeature -ErrorAction SilentlyContinue) -or (Test-GameFeature 'accounts')   # active game has Epic accounts (src\core\Games.ps1)
    if ($u.HomeAccountRow) { $u.HomeAccountRow | ForEach-Object { $_.Visible = ($acc.Count -gt 0) -and $fnOn } }
}
function Set-LaunchAccountFromCombo {
    param($Source)
    $u = $script:UI; if ($script:Loading) { return }
    $c = if ($Source) { $Source } else { $u.GmAccount }
    $i = $c.SelectedIndex; $acc = @(Get-Accounts)
    $id = if ($i -ge 1 -and $i -le $acc.Count) { [string]$acc[$i - 1].id } else { '' }
    [void](Set-GameSetting (Get-ActiveGameId) 'launchAccount' $id)
    Update-LaunchAccountCombo
}
