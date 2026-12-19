# Games page: each game executable is mapped to a preset (src\core\GameProfiles.ps1).
# When an enabled game starts, Invoke-Tick calls Start-GameSession: the preset is loaded and Tryhard turns on
# (only the modules switched on in that preset). When it closes, Stop-GameSession reverts if "Revert" is on.

$script:GameSel = ''
$script:GamesRunSig = $null
$script:PreGameProfile = $null   # profile being edited before a game switched it (put back when the game closes)
$script:AutoCross = $false       # crosshair shown by a game session (hidden again when it closes)

function Get-GamePresetLabel($Game) {
    if (-not $Game.preset) { return (Tx 'Current setup') }
    if (@(Get-Presets) | Where-Object { $_.name -eq $Game.preset }) { return (Get-PresetLabel $Game.preset) }
    return (Tx '{0} (missing)' (Get-PresetLabel $Game.preset))
}

function Build-GamesPage($pg) {
    $u = $script:UI
    Add-PageHeader $pg (Tx 'Games')
    $u.GamesOn = Add-HeaderSwitch $pg (Tx 'Auto-switch')
    $u.GamesOn.Checked = (Test-AutoDetectGame)
    Bind-Setting $u.GamesOn 'autoDetectGame' { Sync-GameSwitches }   # a game starts = its preset is activated, it closes = Back to normal

    $l = Add-Card $pg '' 28 72 384 470
    Add-Caption $l (Tx 'Game profiles') 20 16 200 | Out-Null
    $u.GameList = New-Object RichList; $u.GameList.SetBounds(12, 40, 360, 358); $u.GameList.Empty = (Tx 'No games yet. Start one, then add it.')
    $l.Controls.Add($u.GameList)
    $u.GameList.Add_SelectionChangeCommitted({ $i = $script:UI.GameList.SelectedIndex; $g = @(Get-Games); if ($i -ge 0 -and $i -lt $g.Count) { $script:GameSel = $g[$i].exe }; Show-GameDetails })
    [void](Add-Divider $l 20 410 344)
    $add = Add-PrimaryBtn $l (Tx 'Add running game') 20 422 180 36
    $add.Add_Click({ Add-RunningGame })
    $man = Add-Btn $l (Tx 'Add by name') 212 422 152 36
    $man.Add_Click({ Add-GameByName })

    $d = Add-Card $pg '' 424 72 388 278
    Add-Caption $d (Tx 'Selected game') 20 16 200 | Out-Null
    $u.GName = Add-Text $d '' 20 38 348 30 14 'Text' -Bold
    $u.GName.Font = [Th]::H(14); $u.GName.AutoEllipsis = $true
    $u.GExe = Add-Text $d '' 20 68 348 18 9 'Muted'
    $u.GExe.AutoEllipsis = $true
    [void](Add-Divider $d 20 100 348)
    $pl = Add-Text $d (Tx 'Preset') 20 114 80 36 9.5 'Text'; $pl.TextAlign = 'MiddleLeft'
    $u.GPreset = Add-Combo $d @((Tx 'Current setup')) 120 114 248
    $u.GPreset.Add_SelectionChangeCommitted({
        $i = $script:UI.GPreset.SelectedIndex
        $name = if ($i -le 0 -or $i -ge @($script:GPresetNames).Count) { '' } else { [string]$script:GPresetNames[$i] }
        if (Set-GamePreset $script:GameSel $name) { Update-GamesUi }
    })
    $u.GEnable = Add-Switch $d (Tx 'Switch when this game starts') 15 164 350
    $u.GEnable.Add_CheckedChanged({ if (-not $script:Loading -and (Set-GameEnabled $script:GameSel ([bool]$this.Checked))) { Update-GamesUi } })
    $u.GRemove = Add-Btn $d (Tx 'Remove game') 20 222 120 36 -Danger
    $u.GRemove.Add_Click({ Remove-SelectedGame })

    $s = Add-Card $pg '' 424 362 388 180
    Add-Caption $s (Tx 'Status') 20 16 200 | Out-Null
    $u.GStatus = Add-Text $s '' 20 38 348 30 14 'Text' -Bold
    $u.GStatus.Font = [Th]::H(14)
    $u.GStatusSub = Add-Text $s '' 20 68 348 36 9 'Muted'
    [void](Add-Divider $s 20 112 348)
    $u.GRevert = Add-Switch $s (Tx 'Revert when the game closes') 15 128 350
    $u.GRevert.Checked = [bool](Get-GamesPageRevert)
    $u.GRevert.Add_CheckedChanged({ if (-not $script:Loading) { [void](Set-GameSetting (Get-GamesPageGameId) 'autoRevert' ([bool]$this.Checked)); Sync-GameSwitches } })
}

# Per-game "Back to normal when it closes" for the game this (full-build) page shows: the selected one, else the active game.
function Get-GamesPageGameId { $id = if ($script:GameSel) { Get-GameIdForExe $script:GameSel } else { '' }; if ($id) { return $id }; return (Get-ActiveGameId) }
function Get-GamesPageRevert { return [bool](Get-GameAutoOptions (Get-GamesPageGameId)).Revert }

# The same settings also have a switch on the Settings page: keep both in step.
function Sync-GameSwitches {
    $u = $script:UI; $s = $script:Store.settings
    $script:Loading = $true
    try {
        foreach ($k in 'GamesOn', 'SAuto') { if ($u[$k]) { $u[$k].Checked = (Test-AutoDetectGame) } }
        foreach ($k in 'GRevert', 'SRevert') { if ($u[$k]) { $u[$k].Checked = [bool](Get-GamesPageRevert) } }
    } finally { $script:Loading = $false }
    Update-GamesStatus
}

function Update-GamesUi {
    $u = $script:UI; if (-not $u.GameList) { return }
    $games = @(Get-Games)
    $set = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($n in @(Get-RunningProcessNames)) { [void]$set.Add([string]$n) }
    $idle = [Th]::N(70, 70, 80).ToArgb()
    $u.GameList.Clear()
    foreach ($g in $games) {
        $dot = if ($set.Contains($g.exe)) { [Th]::Ok.ToArgb() } else { $idle }
        $u.GameList.Add($g.name, "$($g.exe).exe", (Get-GamePresetLabel $g), $(if ($g.enabled) { '' } else { Tx 'Off' -C game }), $dot, (-not $g.enabled))
    }
    $i = -1; for ($k = 0; $k -lt $games.Count; $k++) { if ($games[$k].exe -ieq $script:GameSel) { $i = $k } }
    if ($i -lt 0 -and $games.Count) { $i = 0; $script:GameSel = $games[0].exe }
    if (-not $games.Count) { $script:GameSel = '' }
    $u.GameList.Done(); $u.GameList.SelectedIndex = $i
    $script:GamesRunSig = (@($games | Where-Object { $set.Contains($_.exe) } | ForEach-Object { $_.exe }) -join '|')
    Show-GameDetails
    Update-GamesStatus
}

function Show-GameDetails {
    $u = $script:UI; if (-not $u.GName) { return }
    $g = if ($script:GameSel) { Find-Game $script:GameSel } else { $null }
    $script:Loading = $true
    try {
        foreach ($c in $u.GPreset, $u.GEnable, $u.GRemove) { $c.Enabled = [bool]$g }
        if (-not $g) { $u.GName.Text = (Tx 'No game selected'); $u.GExe.Text = ''; $script:GPresetNames = @(''); Set-ComboItems $u.GPreset @((Tx 'Current setup')); $u.GPreset.SelectedIndex = 0; $u.GEnable.Checked = $false; return }
        $u.GName.Text = $g.name
        $u.GExe.Text = "$($g.exe).exe"
        $items = @('') + @(Get-Presets | ForEach-Object { [string]$_.name })
        $shown = @((Tx 'Current setup')) + @($items | Select-Object -Skip 1 | ForEach-Object { Get-PresetLabel $_ })
        if ($g.preset -and $items -notcontains $g.preset) { $items += [string]$g.preset; $shown += (Get-GamePresetLabel $g) }
        $script:GPresetNames = $items   # raw preset names behind the shown labels
        Set-ComboItems $u.GPreset $shown
        $u.GPreset.SelectedIndex = $(if ($g.preset) { [Math]::Max(0, [Array]::IndexOf([string[]]$items, [string](@($items | Where-Object { $_ -eq $g.preset })[0]))) } else { 0 })
        $u.GEnable.Checked = [bool]$g.enabled
        if ($u.GRevert) { $u.GRevert.Checked = [bool](Get-GamesPageRevert) }   # the selected game's own value
    } finally { $script:Loading = $false }
}

# Called by the tick while the page is open: refreshes the running dots only when something changed.
function Update-GamesStatus($Names = $null) {
    $u = $script:UI; if (-not $u.GStatus) { return }
    if ($null -eq $Names) { $Names = Get-RunningProcessNames }
    $set = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($n in @($Names)) { [void]$set.Add([string]$n) }
    $sig = (@(Get-Games | Where-Object { $set.Contains($_.exe) } | ForEach-Object { $_.exe }) -join '|')
    if ($null -ne $script:GamesRunSig -and $sig -ne $script:GamesRunSig) { $script:GamesRunSig = $sig; Update-GamesUi; return }
    $s = $script:Store.settings
    $g = Find-RunningGame $Names
    $u.GStatus.Text = if ($g) { Tx '{0} running' $g.name } else { Tx 'No game running' }
    $u.GStatus.ForeColor = if ($g) { [Th]::AccLine } else { [Th]::Text }
    $n = @(Get-Games | Where-Object { $_.enabled }).Count
    $u.GStatusSub.Text = if (-not (Test-AutoDetectGame)) { Tx 'Auto-switch is off.' }
        elseif ($g -and $script:AutoActive) { if (Get-GamesPageRevert) { Tx 'Switched to {0}. Back to normal when it closes.' (Get-PresetLabel $script:Cur.name) } else { Tx 'Switched to {0}.' (Get-PresetLabel $script:Cur.name) } }
        elseif ($g) { Tx 'Running since before FastConfig opened, or Tryhard was already on.' }
        else { Txn $n 'Watching {0} game.' 'Watching {0} games.' }
}

function Add-RunningGame {
    $rows = @(Get-PickableProcesses)
    $i = [Picker]::Pick($script:Form, (Tx 'Add a running game'), (Tx 'Pick the game window. Its preset loads every time it starts.'),
        [string[]]@($rows | ForEach-Object { $_.Name }), [string[]]@($rows | ForEach-Object { "$($_.Exe).exe" }),
        [string[]]@($rows | ForEach-Object { if ($_.Known) { Tx 'Game' } else { '' } }), (Tx 'Add game'), (Tx 'No other app window is open right now.'))
    if ($i -lt 0 -or $i -ge $rows.Count) { return }
    $e = Add-Game $rows[$i].Exe
    if (-not $e) { Show-Toast (Tx 'That game could not be added') 2; return }
    $script:GameSel = $e.exe; Update-GamesUi
    Show-Toast (Tx '{0} added' $e.name) 1
}

function Add-GameByName {
    $v = [Dlg]::Prompt($script:Form, (Tx 'Add a game'), (Tx 'Process name, e.g. cs2 or VALORANT-Win64-Shipping'), '')
    if (-not $v) { return }
    $exe = ConvertTo-GameExe $v
    if (-not $exe) { Show-Toast (Tx 'Invalid process name') 2; return }
    if (Find-Game $exe) { $script:GameSel = (Find-Game $exe).exe; Update-GamesUi; Show-Toast (Tx 'Already in the list'); return }
    $e = Add-Game $exe
    if (-not $e) { Show-Toast (Tx 'The list is full') 2; return }
    $script:GameSel = $e.exe; Update-GamesUi
    Show-Toast (Tx '{0} added' $e.name) 1
}

function Remove-SelectedGame {
    $g = Find-Game $script:GameSel; if (-not $g) { return }
    if (-not [Dlg2]::Confirm($script:Form, (Tx 'Remove this game?'), (Tx 'FastConfig will stop switching presets when {0} starts.' $g.name), (Tx 'Remove'), $true)) { return }
    $script:UI.GameList.MarkSelected(); [Fx]::DeleteMarked()
    [void](Remove-Game $g.exe); $script:GameSel = ''
    Update-GamesUi
    Show-Toast (Tx '{0} removed' $g.name)
}

# ---------- Game sessions (called by Invoke-Tick) ----------
function Start-GameSession($Game) {
    $before = Get-SystemState -WithProfile
    $preset = Get-GamePresetProfile $Game
    $script:PreGameProfile = $null
    if ($preset) {
        $script:PreGameProfile = ConvertTo-Profile $script:Cur
        $script:Cur = $preset
        Save-Working; Sync-UiFromProfile; Refresh-PresetList
    }
    $did = @()
    if ($script:Cur.mScreen) { [void](Invoke-ScreenActivate $script:Cur ([bool]$script:Store.settings.stretch)); $did += (Tx 'screen & image') }
    $script:AutoCross = $false
    if ($script:Cur.mCross -and -not (Test-CrosshairShown)) { Show-Crosshair; $script:AutoCross = $true; $did += (Tx 'crosshair') }
    if (-not $preset -and $did.Count -eq 0) { return }
    $script:AutoActive = $true
    $what = if ($did.Count) { $did -join ' + ' } else { Tx 'no module on' }
    [void](Add-HistoryChange 'game' (Tx '{0} started {1} {2} ({3})' $Game.name ([string][char]0x00B7) (Get-PresetLabel $script:Cur.name) $what) $before)
    Show-Toast (Tx '{0} detected: {1} loaded, {2}' $Game.name (Get-PresetLabel $script:Cur.name) $what) 1
    Update-Ui
}

function Stop-GameSession([string]$Exe) {
    $g = Find-Game $Exe
    $name = if ($g) { $g.name } else { Get-GameDisplayName $Exe }
    $before = Get-SystemState -WithProfile
    if ($script:Store.state.active) { $null = Invoke-ScreenDeactivate }
    if ($script:AutoCross) { Hide-Crosshair; $script:AutoCross = $false }
    if ($script:PreGameProfile) {
        $script:Cur = $script:PreGameProfile; $script:PreGameProfile = $null
        Save-Working; Sync-UiFromProfile; Refresh-PresetList
    }
    $script:AutoActive = $false
    [void](Add-HistoryChange 'deactivate' (Tx '{0} closed {1} back to normal' $name ([string][char]0x00B7)) $before)
    Show-Toast (Tx '{0} closed: back to normal' $name) 0
    Update-Ui
}

# ---------------- GAME PAGE (v1, page key 'Game', titled with the game name, also in the sidebar) ----------------
# One page for the ACTIVE game's own profile (docs\REORG-PLAN.md 2.2): the preset it loads, what happens when it starts / closes,
# how it is launched, the modules turned on with it, and Repair. Each option is a per-game setting (Get-GameSetting /
# Set-GameSetting, src\core\Games.ps1): changing it for one game never moves another. Key presets and Epic accounts are tools
# (src\app\AccountsPage.ps1) linked from here. Graphics are edited in the Presets editor only ('Edit graphics' opens its Graphics tab).
# Event handlers are not closures: they read $script:UI / $script:Gm* and call script functions. ASCII only.
$script:GmDelaySteps = @(0, 3, 5, 10, 15, 30)
$script:GmDelayNames = @('Right away', 'After 3 s', 'After 5 s', 'After 10 s', 'After 15 s', 'After 30 s')   # i18n: keys
$script:GmModules = @(@('crosshair', 'Crosshair'), @('overlays', 'On-screen keys'), @('stats', 'Stats'), @('decor', 'Decor'), @('nowplaying', 'Now playing'), @('mic', 'Microphone'), @('clips', 'Clips'), @('screenrec', 'Screen recording'), @('screenshot', 'Screenshot'))   # i18n-ok
$script:GmPresetNames = @()
$script:GmRepairOpen = $false
