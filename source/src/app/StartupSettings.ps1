# Settings > General: "Start with Windows" = one choice (settings.startMode): Off / At sign-in / When a game starts.
# Logic and the registry / shortcut layer: src\core\Startup.ps1 (the registry-or-Startup-folder choice is automatic there: no switch).
# This file is loaded AFTER MainWindow.ps1 on purpose: it replaces Test-StartupEntry / Set-StartupEntry (the old one-switch versions,
# still called by Pages.ps1 and the uninstall in Actions.ps1) with wrappers over the new mode, so "Remove my data" also removes the
# entry in every mode.

$script:StartupModes = @('off', 'login', 'game')
$script:StartupModeLabels = @('Off', 'At sign-in', 'When a game starts')   # i18n-ok (shown with Tx -C start; entries in common.json)

# The switch "Start with Windows" = start at sign-in (game mode has its own choice)
function Test-StartupEntry { [bool](Get-StartupSettings).Login }
function Set-StartupEntry([bool]$On) {
    $r = Set-StartupOptions @{ startMode = $(if ($On) { 'login' } else { 'off' }) }
    if (-not $r.Ok -and (Get-Command Show-Toast -ErrorAction SilentlyContinue)) { Show-Toast $r.Message 2 }
    if (Get-Command Sync-StartupRows -ErrorAction SilentlyContinue) { Sync-StartupRows }
}

# The mode chosen in Settings (index in $script:StartupModes). Returns the result of Set-StartupOptions.
function Set-StartupModeFromUi([int]$Index) {
    $m = $script:StartupModes[[Math]::Max(0, [Math]::Min(2, $Index))]
    $r = Set-StartupOptions @{ startMode = $m }
    if (-not $r.Ok -and (Get-Command Show-Toast -ErrorAction SilentlyContinue)) { Show-Toast $r.Message 2 }
    return $r
}

# The segmented choice of the General card ($u.SStartMode): Off | At sign-in | When a game starts.
function Add-StartupModeRow($Card, [int]$X, [int]$Y, [int]$W) {
    $u = $script:UI
    $u.SStartMode = New-Object Segmented; $u.SStartMode.SetBounds($X, $Y, $W, 34); $u.SStartMode.Font = [Th]::H(9)
    foreach ($n in $script:StartupModeLabels) { [void]$u.SStartMode.Items.Add((Tx $n -C start)) }
    $Card.Controls.Add($u.SStartMode)
    $u.SStartMode.Add_SelectedChanged({ if (-not $script:Loading -and $script:UI.SStartMode.SelectedIndex -ge 0) { [void](Set-StartupModeFromUi $script:UI.SStartMode.SelectedIndex) } })
    Sync-StartupRows
}
function Sync-StartupRows {
    $u = $script:UI
    $s = Get-StartupSettings; $m = Get-StartupMode $s
    $was = $script:Loading; $script:Loading = $true
    try {
        if ($u.SStartMode) { $u.SStartMode.SetSelectedSilently([Array]::IndexOf($script:StartupModes, $m)) }
        if ($u.SStart) { $u.SStart.Checked = $s.Login }   # the full build's switch
    } finally { $script:Loading = $was }
}
