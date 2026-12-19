# Utility "Launch with my settings" (module 'launch', nav key Launch, a Tool: nothing runs in the background).
# Pick a game and one of its presets: the preset is applied (screen, colours, game graphics, the modules and PC boost it asks for),
# then the game is started through its launcher (Epic for Fortnite, the picked .exe for other games: Start-GameWithLauncher in
# src\core\Games.ps1, one line per game in $script:GameLaunchers). The page shows a clear result line.
# Everything the activation changed is undone by Back to normal, exactly like a normal Activate.
# Event handlers are not closures: they read $this.Tag / $script:Ln* and call script functions. ASCII only (no BOM needed).

$script:LnGameIds = @()
$script:LnPresetNames = @()
# The three steps of "Launch" can be replaced by the tests (no window, no game).
$script:LaunchIO = @{
    Activate = { Invoke-UiActivate -Quiet }
    Launch   = { param($Id) Start-LaunchGame $Id }
    Running  = { param($Info) Test-GameRunning $Info (Get-RunningProcessNames) }
}

# Applies the preset for the game, then launches the game. Never throws. Returns { Ok, Applied, Launched, Message, Lines }.
function Invoke-LaunchWithSettings([string]$GameId, [string]$PresetName) {
    $r = [pscustomobject]@{ Ok = $false; Applied = $false; Launched = $false; Message = ''; Lines = (New-Object Collections.Generic.List[string]) }
    $info = Get-GameInfo $GameId
    if (-not $info) { $r.Message = (Tx 'Pick a game first.'); return $r }
    $src = @(Get-Presets) | Where-Object { $_.name -eq $PresetName } | Select-Object -First 1
    if (-not $src) { $r.Message = (Tx 'Pick a preset first.'); return $r }
    if ($script:Busy) { $r.Message = (Tx 'FastConfig is busy. Try again in a moment.'); return $r }
    try {
        if (-not $script:Store.state.active -and (Get-ActiveGameId) -ne $GameId) { [void](Switch-ActiveGame $GameId -Quiet) }
        if (Get-Command Flush-StoreSave -ErrorAction SilentlyContinue) { Flush-StoreSave }   # pending edits belong to the preset we leave
        $old = $script:Cur
        $p = ConvertTo-Profile $src
        # crosshair and input overlays are on-screen modules, not preset parts: the ones in use travel along (as Open-Preset does)
        if ($old) { foreach ($f in 'mCross', 'cross', 'mOver', 'over') { if ($old.PSObject.Properties[$f]) { $p.$f = $old.$f } } }
        $script:Cur = $p
        [void](Set-CurPartsFromPreset)   # the parts this preset really changes for this game
        Save-Working
        [void](Set-GameActivePreset $GameId ([string]$p.name))
        if (Get-Command Sync-UiFromProfile -ErrorAction SilentlyContinue) { try { Sync-UiFromProfile; Refresh-PresetList } catch { } }
        $mods = @(Get-ActivateModuleIds $GameId)
        $doIt = (Test-CurPartsOn) -or $mods.Count -gt 0 -or [bool]((Test-PresetHasBoost $script:Cur))
        if ($doIt) {
            & $script:LaunchIO.Activate
            $r.Applied = [bool]$script:Store.state.active
            $r.Lines.Add($(if ($r.Applied) { Tx 'Preset "{0}" applied' (Get-PresetLabel $p.name) } else { Tx 'Couldn''t apply the preset. Details in the log' }))
        } else { $r.Lines.Add((Tx 'Preset "{0}" has nothing to change for {1}' (Get-PresetLabel $p.name) $info.Name)) }
        $running = $false
        try { $running = [bool](& $script:LaunchIO.Running $info) } catch { }
        if ($running) {
            $r.Ok = ($r.Applied -or -not $doIt)
            $r.Lines.Add((Tx '{0} is already running. Settings that need a restart apply the next time it starts.' $info.Name))
        } else {
            $l = & $script:LaunchIO.Launch $GameId
            $r.Launched = [bool]$l.Ok
            $r.Lines.Add([string]$l.Message)
            $r.Ok = ($r.Launched -and ($r.Applied -or -not $doIt))
        }
        $r.Message = ($r.Lines -join '. ')
        if ($r.Ok) { $r.Message += '.' }
        $s = $script:Store.settings
        $lw = [pscustomobject]@{ game = $GameId; preset = [string]$p.name }
        if ($s.PSObject.Properties['launchWith']) { $s.launchWith = $lw } else { $s | Add-Member -NotePropertyName launchWith -NotePropertyValue $lw -Force }
        Save-Store
        Write-Log INFO "Launch with settings: game=$GameId preset='$($p.name)' applied=$($r.Applied) launched=$($r.Launched)"
    } catch {
        Write-Log ERROR "Launch with settings: $($_.Exception.ToString())"
        $r.Ok = $false; $r.Message = (Tx 'Something went wrong (details in the log).')
    }
    return $r
}

# One short line about what a preset changes for a game.
function Get-LaunchSummary([string]$GameId, $Preset) {
    if (-not $Preset) { return '' }
    $h = Get-PresetParts $Preset $GameId
    $dot = ' ' + [char]0x00B7 + ' '
    $w = New-Object Collections.Generic.List[string]
    if ($h.Stretch) { $w.Add((Tx 'Screen {0}' ([string]$Preset.res -replace 'x', [string][char]0x00D7))) }
    if ($h.Colors) { $w.Add((Tx 'Colours')) }
    if ($h.Gfx) { $w.Add((Tx 'Game graphics')) }
    if ((Test-PresetHasBoost $Preset)) { $w.Add((Tx 'PC boost')) }
    foreach ($id in @(Get-ActivateModuleIds $GameId)) { $m = Get-Module $id; if ($m) { $w.Add((Tx ([string]$m.Title))) } }
    if ($w.Count -eq 0) { return (Tx 'This preset changes nothing.') }
    return (Tx 'Applies: {0}' ($w -join $dot))
}

function Build-LaunchPage($pg) {
    $u = $script:UI
    Add-PageHeader $pg (Tx 'Quick launch')
    $pg.Add_VisibleChanged({ if ($this.Visible) { Sync-LaunchPage } })
    $c = Add-Card $pg '' 40 88 760 176
    [void](Add-Caption $c (Tx 'Game') 22 18 200)
    $u.LnGame = Add-Combo $c @('Fortnite') 22 44 340
    $u.LnGame.Add_SelectionChangeCommitted({ if (-not $script:Loading) { Sync-LaunchPage -KeepGame } })
    [void](Add-Caption $c (Tx 'Preset') 392 18 200)
    $u.LnPreset = Add-Combo $c @('') 392 44 340
    $u.LnPreset.Add_SelectionChangeCommitted({ if (-not $script:Loading) { Sync-LaunchPage -KeepGame -KeepPreset } })
    # one row: what it applies on the left (the result takes its place after a launch), the button on the right
    $u.LnSummary = Add-Text $c '' 22 100 540 22 9 'Muted'
    $u.LnResult = Add-Text $c '' 22 122 540 36 9 'Muted'
    $u.LnGo = Add-PrimaryBtn $c (Tx 'Launch') 578 108 160 40
    $u.LnGo.Add_Click({ Invoke-LaunchFromPage })
    Sync-LaunchPage
}

# Fills the combos. -KeepGame / -KeepPreset keep the current choice (a combo just changed).
function Sync-LaunchPage([switch]$KeepGame, [switch]$KeepPreset) {
    $u = $script:UI
    if (-not $u.LnGame) { return }
    $was = $script:Loading; $script:Loading = $true
    try {
        $ids = @(Get-SelectedGameIds)
        $cur = if ($KeepGame -and $u.LnGame.SelectedIndex -ge 0 -and $u.LnGame.SelectedIndex -lt $script:LnGameIds.Count) { [string]$script:LnGameIds[$u.LnGame.SelectedIndex] } else { '' }
        if (-not $cur) { $lw = $script:Store.settings.launchWith; if ($lw -and $lw.game -and $ids -contains [string]$lw.game) { $cur = [string]$lw.game } else { $cur = Get-ActiveGameId } }
        $script:LnGameIds = $ids
        Set-ComboItems $u.LnGame ([string[]]@($ids | ForEach-Object { [string](Get-GameInfo $_).Name }))
        $gi = [Array]::IndexOf([string[]]$ids, $cur); if ($gi -lt 0) { $gi = 0; $cur = [string]$ids[0] }
        $u.LnGame.SelectedIndex = $gi
        $pres = @(Get-PresetsForGame $cur | ForEach-Object { [string]$_.name })
        $sel = ''
        if ($KeepPreset -and $u.LnPreset.SelectedIndex -ge 0 -and $u.LnPreset.SelectedIndex -lt $script:LnPresetNames.Count) { $sel = [string]$script:LnPresetNames[$u.LnPreset.SelectedIndex] }
        if (-not $sel) {
            $lw = $script:Store.settings.launchWith
            $gp = Find-GameProfile $cur
            if ($lw -and [string]$lw.game -eq $cur -and $pres -contains [string]$lw.preset) { $sel = [string]$lw.preset }
            elseif ($gp -and $gp.preset -and $pres -contains [string]$gp.preset) { $sel = [string]$gp.preset }
            elseif ($pres.Count) { $sel = $pres[0] }
        }
        $script:LnPresetNames = $pres
        Set-ComboItems $u.LnPreset ([string[]]$(if ($pres.Count) { @($pres | ForEach-Object { Get-PresetLabel $_ }) } else { @((Tx 'No preset yet')) }))
        $u.LnPreset.SelectedIndex = $(if ($sel) { [Math]::Max(0, [Array]::IndexOf([string[]]$pres, $sel)) } else { 0 })
        $preset = if ($sel) { @(Get-Presets) | Where-Object { $_.name -eq $sel } | Select-Object -First 1 } else { $null }
        $u.LnSummary.Text = if ($preset) { Get-LaunchSummary $cur $preset } else { Tx 'No preset for this game yet. Add one on Home.' }
        $u.LnGo.Enabled = [bool]$preset
    } finally { $script:Loading = $was }
}

function Get-LaunchGameId { $u = $script:UI; $i = $u.LnGame.SelectedIndex; if ($i -ge 0 -and $i -lt $script:LnGameIds.Count) { return [string]$script:LnGameIds[$i] }; return '' }
function Get-LaunchPresetName { $u = $script:UI; $i = $u.LnPreset.SelectedIndex; if ($i -ge 0 -and $i -lt $script:LnPresetNames.Count) { return [string]$script:LnPresetNames[$i] }; return '' }

# The launch step of the tool: through the game's saved Epic account when it has one, else the plain launcher.
function Start-LaunchGame([string]$GameId) {
    $acct = Get-GameLaunchAccountId $GameId
    if ($acct -and (Get-Command Switch-EpicAccount -ErrorAction SilentlyContinue)) {
        $sw = Switch-EpicAccount $acct $true
        return [pscustomobject]@{ Ok = [bool]$sw.Ok; Message = [string]$sw.Message }
    }
    return (Start-GameWithLauncher $GameId)
}

function Invoke-LaunchFromPage {
    $u = $script:UI
    $u.LnGo.Enabled = $false
    $u.LnResult.ForeColor = [Th]::Muted; $u.LnResult.Text = (Tx 'Applying and launching...')
    try {
        $r = Invoke-LaunchWithSettings (Get-LaunchGameId) (Get-LaunchPresetName)
        $u.LnResult.Text = $r.Message
        $u.LnResult.ForeColor = $(if ($r.Ok) { [Th]::AccLine } else { [Th]::Bad })
        Show-Toast $r.Message $(if ($r.Ok) { 1 } else { 2 })
    } finally { $u.LnGo.Enabled = $true; Update-Ui }
}

# -Shots: Launch, then the Game page (Game-Fortnite, Game-Graphics, Game-Repair) and the same page for a game with no graphics (Game-empty).
# The second game only exists for the shot (temp data): it is removed again.
function Save-LaunchShots([string]$Dir) {
    if (-not (Get-Command Save-FormShot -ErrorAction SilentlyContinue)) { return }
    Show-Page 'Launch'; Sync-LaunchPage
    Save-FormShot $Dir 'Launch'   # i18n-ok
    if (-not $script:Pages.Contains('Game') -and -not (Test-Path 'function:Build-GamePage')) { return }
    Show-Page 'Game'; Sync-GamePage
    Save-FormShot $Dir 'Game-Fortnite'
    Show-GameRepair $true; Save-FormShot $Dir 'Game-Repair'; Show-GameRepair $false
    $s = $script:Store.settings
    $games0 = @($s.games); $prof0 = @($s.gameProfiles); $act0 = [string]$s.activeGame
    try {
        $s.gameProfiles = @($prof0 + (New-GameProfile 'exe:cs2' 'Counter-Strike 2' 'C:\Games\cs2.exe'))   # i18n-ok
        $s.games = @('fortnite', 'exe:cs2')
        [void](Switch-ActiveGame 'exe:cs2' -Quiet)
        Show-Page 'Game'; Sync-GamePage
        Save-FormShot $Dir 'Game-empty'   # i18n-ok
    } finally {
        $s.gameProfiles = $prof0; $s.games = $games0; $s.activeGame = $act0
        [void](Switch-ActiveGame 'fortnite' -Quiet); Show-Page 'Home'
    }
}
