# Plugins in the app: the "Plugins" block at the top of the Library (Install / Installed / Remove, progress, errors, Install
# from file) and the automatic install of a plugin the player has (after an update, after the first run). The files and the
# checks are in src\core\Plugins.ps1. Event handlers read $script:UI and .Tag.

$script:PluginNote = @{}        # id -> @{ Text; Bad } : the last answer, shown on the card
$script:PluginTimer = $null
$script:PluginAutoRun = $false  # the running download was started by the app, not by a click
$script:PluginRestart = $false  # something changed on disk: the next start uses it
$script:PluginNextTry = [DateTime]::MaxValue
$script:PluginRetryMinutes = 5

# What the card says: 'downloading' | 'installed' | 'restart' | 'stale' | 'none'
function Get-PluginViewState([string]$Id) {
    if ($script:PluginJob -and $script:PluginJob.Id -eq $Id) { return 'downloading' }
    $disk = Get-PluginState $Id
    $loaded = ($Id -eq 'fortnite' -and (Test-FortnitePart))
    if (($disk -eq 'installed') -ne $loaded) { return 'restart' }
    return $disk
}
function Get-PluginStatusText([string]$Id) {
    switch (Get-PluginViewState $Id) {
        'downloading' {
            $s = $script:PluginJob.State
            if ($s.Total -gt 0) { return (Tx 'Downloading... {0}%' ([int][Math]::Min(100, 100 * $s.Done / $s.Total))) }
            return (Tx 'Downloading...')
        }
        'installed' { return (Tx 'Installed') }
        'restart' { return (Tx 'Restart FastConfig to finish.') }
        'stale' { return (Tx 'This version of FastConfig needs the new version of the plugin.') }
    }
    if (-not (Test-NetAllowed)) { return (Tx 'Internet is off for FastConfig: use "Install from file".') }
    return (Tx 'Not installed')
}

function Build-PluginBox($pg) {
    $u = $script:UI
    $u.PluginCap = Add-Caption $pg (Tx 'Plugins') 42 0 300; $u.PluginCap.Height = 22; $u.PluginCap.ForeColor = [Th]::Muted
    $u.PluginCards = [ordered]@{}
    foreach ($e in @($script:PluginCatalog)) {
        $c = Add-Card $pg '' 40 96 760 108
        $x = @{ Card = $c }
        $x.Title = Add-Text $c (Get-PluginName $e) 20 12 300 22 11 'Text' -Bold
        $x.Desc = Add-Text $c (Get-PluginText $e) 20 36 440 36 8.5 'Muted'
        $x.Status = Add-Text $c '' 20 78 440 20 9 'Muted'; $x.Status.AutoEllipsis = $true
        $x.Main = Add-Btn $c (Tx 'Install') 480 16 260 34 -NoSnap; $x.Main.Tag = $e.Id
        $x.Main.Add_Click({ Invoke-PluginButton ([string]$this.Tag) })
        $x.File = Add-Btn $c (Tx 'Install from file') 480 58 260 32 -NoSnap; $x.File.Tag = $e.Id
        $x.File.Add_Click({ Invoke-PluginFromFile ([string]$this.Tag) })
        $u.PluginCards[$e.Id] = $x
    }
    Sync-PluginBox
}
# Places the block at $Y, $Width wide; returns the y under it. $Show = $false hides it (a search that does not match).
function Set-PluginBoxLayout([int]$Y, [int]$Left, [int]$Width, [bool]$Show) {
    $u = $script:UI
    if (-not $u.PluginCards) { return $Y }
    $u.PluginCap.Visible = $Show
    if ($Show) { $u.PluginCap.Top = $Y; $Y += 26 }
    foreach ($id in @($u.PluginCards.Keys)) {
        $x = $u.PluginCards[$id]; $x.Card.Visible = $Show
        if (-not $Show) { continue }
        $x.Card.SetBounds($Left, $Y, $Width, 108)
        $x.Main.Left = $Width - 280; $x.File.Left = $Width - 280
        $x.Desc.Width = [Math]::Max(200, $Width - 320); $x.Status.Width = $x.Desc.Width
        $Y += 120
    }
    return $Y
}
function Sync-PluginBox {
    $u = $script:UI; if (-not $u.PluginCards) { return }
    foreach ($id in @($u.PluginCards.Keys)) {
        $x = $u.PluginCards[$id]
        $view = Get-PluginViewState $id
        $note = $script:PluginNote[$id]
        $status = Get-PluginStatusText $id
        if ($note -and $view -ne 'downloading') { $status = [string]$note.Text }
        $x.Status.Text = $status
        $x.Status.ForeColor = if ($note -and $note.Bad -and $view -ne 'downloading') { [Th]::Bad } elseif ($view -eq 'installed') { [Th]::AccLine } else { [Th]::Muted }
        $x.Main.Text = switch ($view) { 'downloading' { Tx 'Cancel' } 'installed' { Tx 'Remove' } 'restart' { Tx 'Restart now' } default { Tx 'Install' } }
        # the download button needs the network; the explanation is on the status line
        $x.Main.Enabled = ($view -ne 'none' -and $view -ne 'stale') -or (Test-NetAllowed)
        $x.File.Visible = ($view -eq 'none' -or $view -eq 'stale')
        $x.Main.Invalidate()
    }
}
function Set-PluginNote([string]$Id, [string]$Text, [bool]$Bad = $false) { $script:PluginNote[$Id] = @{ Text = $Text; Bad = $Bad } }

function Invoke-PluginButton([string]$Id) {
    switch (Get-PluginViewState $Id) {
        'downloading' { Stop-PluginDownload }
        'installed' { Invoke-PluginRemove $Id }
        'restart' { [void](Invoke-PluginRestart) }
        default { [void](Start-PluginInstall $Id) }
    }
}
function Start-PluginTimer {
    if (-not $script:PluginTimer) {
        $script:PluginTimer = New-Object Windows.Forms.Timer
        $script:PluginTimer.Interval = 300
        $script:PluginTimer.Add_Tick({ try { Step-PluginUi } catch { Write-Log WARN "Plugins: $($_.Exception.Message)" } })
    }
    $script:PluginTimer.Start()
}
# Download from the pinned address. -Auto: the app's own install (quiet, retried later, restarts by itself when safe).
function Start-PluginInstall([string]$Id, [switch]$Auto) {
    $r = Start-PluginDownload $Id
    if (-not $r.Ok) { Set-PluginNote $Id $r.Message $true; Sync-PluginBox; if (-not $Auto) { Show-Toast $r.Message 2 }; return $false }
    $script:PluginNote.Remove($Id); $script:PluginAutoRun = [bool]$Auto
    Start-PluginTimer
    Sync-PluginBox
    return $true
}
# Timer: progress while downloading, the result when done, the next automatic try.
function Step-PluginUi {
    $done = Step-PluginDownload
    if ($done) { Complete-PluginInstall $done.Id $done.Ok $done.Message }
    elseif ($script:PluginJob) { Sync-PluginBox }
    elseif ([DateTime]::Now -ge $script:PluginNextTry) { $script:PluginNextTry = [DateTime]::MaxValue; Start-PluginAutoInstall -Retry }
    elseif ($script:PluginNextTry -eq [DateTime]::MaxValue -and $script:PluginTimer) { $script:PluginTimer.Stop() }
}
function Complete-PluginInstall([string]$Id, [bool]$Ok, [string]$Message) {
    $auto = $script:PluginAutoRun; $script:PluginAutoRun = $false
    $name = Get-PluginName (Get-PluginEntry $Id)
    if (-not $Ok) {
        Set-PluginNote $Id $Message $true; Sync-PluginBox
        if ($auto) {
            $script:PluginNextTry = [DateTime]::Now.AddMinutes($script:PluginRetryMinutes)
            Show-Toast (Tx 'The {0} plugin could not be downloaded. FastConfig tries again; see Library > Plugins.' $name) 2
        } else { Show-Toast $Message 2 }
        return
    }
    $script:PluginRestart = $true
    $script:PluginNote.Remove($Id); Sync-PluginBox
    if (Test-PluginRestartSafe) {
        Show-Toast (Tx 'The {0} plugin is installed. FastConfig restarts.' $name) 1
        [void](Invoke-PluginRestart)
    } else { Show-Toast (Tx 'The {0} plugin is installed. Restart FastConfig to use it.' $name) 1 }
}
# A restart by itself only when it cannot bother anyone: nothing applied, no game, no first run, nothing in progress.
function Test-PluginRestartSafe {
    if ($script:Headless -or $script:Busy) { return $false }
    if ($script:Store.state.active -or -not (ConvertTo-FlagBool $script:Store.settings.firstRunDone $false)) { return $false }
    if ((Get-Command Test-FirstRunShown -ErrorAction SilentlyContinue) -and (Test-FirstRunShown)) { return $false }
    if ((Get-Command Test-FortniteRunning -ErrorAction SilentlyContinue) -and (Test-FortniteRunning)) { return $false }
    return (-not $script:ActiveGameRunning)
}
function Invoke-PluginRestart {
    if ($script:Store.state.active) { Show-Toast (Tx 'Back to normal first') 2; return $false }
    $r = Restart-FastConfig
    if (-not $r.Ok) { Show-Toast $r.Message 2; return $false }
    Invoke-UiQuit $true
    return $true
}
function Invoke-PluginFromFile([string]$Id, [string]$Path = '') {
    if (-not $Path) {
        $d = New-Object Windows.Forms.OpenFileDialog
        $kind = Tx 'FastConfig plugin'; $d.Title = Tx 'Install from file'
        $d.Filter = "$kind (*.zip)|*.zip"   # i18n-ok
        try { if ($d.ShowDialog($script:Form) -ne 'OK') { return }; $Path = $d.FileName } finally { $d.Dispose() }
    }
    $r = Install-PluginZip $Id $Path
    if ($r.Ok) { Complete-PluginInstall $Id $true $r.Message }
    else { Set-PluginNote $Id $r.Message $true; Sync-PluginBox; Show-Toast $r.Message 2 }
}
function Invoke-PluginRemove([string]$Id, [switch]$Confirmed) {
    if ($script:Busy) { return }
    $name = Get-PluginName (Get-PluginEntry $Id)
    if (-not $Confirmed -and -not [Dlg2]::Confirm($script:Form, (Tx 'Remove the {0} plugin?' $name), (Tx 'Fortnite''s own settings are put back first, then FastConfig restarts. Your presets, accounts and key presets stay on this PC.'), (Tx 'Remove'), $true)) { return }
    if (Test-FortniteRunning) { Set-PluginNote $Id (Tx 'Close Fortnite first: its own settings are put back before the plugin is removed.') $true; Sync-PluginBox; return }
    if ($script:Store.state.active) { Invoke-UiDeactivate -Quiet }   # screen, colours, modules, then Fortnite's file
    $r = Uninstall-Plugin $Id
    if (-not $r.Ok) { Set-PluginNote $Id $r.Message $true; Sync-PluginBox; Show-Toast $r.Message 2; return }
    $script:PluginRestart = $true
    Sync-PluginBox
    Show-Toast $r.Message 1
    [void](Invoke-PluginRestart)
}
# A plugin the player has is missing or from another version (first start after an update): installed by itself.
function Start-PluginAutoInstall([switch]$Retry) {
    if ($script:Headless -or $script:PluginJob) { return }
    $missing = @(Get-PluginsMissing)
    if (-not $missing.Count) { return }
    $id = [string]$missing[0]; $name = Get-PluginName (Get-PluginEntry $id)
    if (-not (Test-NetAllowed)) {
        if (-not $Retry -and (ConvertTo-FlagBool $script:Store.settings.firstRunDone $false)) { Show-Toast (Tx 'The {0} features are now a plugin. Internet is off: install it from a file in the Library.' $name) 2 }
        return
    }
    if (-not $Retry) { Show-Toast (Tx 'The {0} features are now a plugin: FastConfig is downloading it.' $name) }
    if (-not (Start-PluginInstall $id -Auto)) { $script:PluginNextTry = [DateTime]::Now.AddMinutes($script:PluginRetryMinutes); Start-PluginTimer }
}
