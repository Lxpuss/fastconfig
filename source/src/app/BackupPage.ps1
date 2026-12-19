# Backup tool page: export everything to one .fcbackup file, import it back (Merge / Replace). Owner: WP6 (docs\REORG-PLAN.md).
# Logic (what travels, strict reading, snapshot first, rollback): src\core\Backup.ps1. Never the Epic logins, tokens or app paths.
# Opened from the Library / the menu (tool "Backup") and from Settings > Help.

function Build-BackupPage($pg) {
    $u = $script:UI
    [void](Add-PageHeader $pg (Tx 'Backup'))

    # one card: the two actions, the result line, then what there is to save and the copies made before imports
    $a = Add-Card $pg '' 40 88 760 184
    [void](Add-Text $a (Tx 'Everything in one file. Epic logins are never included.') 22 20 716 20 9.5 'Muted')
    $u.BkExport = Add-PrimaryBtn $a (Tx 'Export everything') 22 52 190 40
    $u.BkExport.Add_Click({ Invoke-UiExportBackup })
    $u.BkImport = Add-Btn $a (Tx 'Import a backup') 224 52 170 40
    $u.BkImport.Add_Click({ Invoke-UiImportBackup })
    $u.BkResult = Add-Text $a '' 22 100 716 20 9 'Muted'; $u.BkResult.AutoEllipsis = $true
    [void](Add-Divider $a 22 128 716)
    $u.BkInfo = Add-Text $a '' 22 142 520 28 9.5 'Muted'; $u.BkInfo.AutoEllipsis = $true; $u.BkInfo.TextAlign = 'MiddleLeft'
    $u.BkFolder = Add-Btn $a (Tx 'Open saved copies') 566 140 172 32
    $u.BkFolder.Add_Click({ Open-BackupCopiesFolder })

    $pg.Add_VisibleChanged({ if ($this.Visible) { Update-BackupPageInfo } })
    Update-BackupPageInfo
}

# "3 presets, 2 crosshairs, ..." for what is in the app now (cheap counts: nothing is built or written).
function Get-BackupDataText {
    $s = $script:Store.settings
    $parts = @((Txn @($script:Store.presets | Where-Object { $_ }).Count '{0} preset' '{0} presets'))
    $x = @(Get-BackupProp $s 'crossLibrary' | Where-Object { $null -ne $_ }).Count; if ($x) { $parts += (Txn $x '{0} crosshair' '{0} crosshairs') }
    if (Get-Command Get-KeyPresets -ErrorAction SilentlyContinue) { $k = @(Get-KeyPresets).Count; if ($k) { $parts += (Txn $k '{0} key preset' '{0} key presets') } }
    $o = @(Get-BackupProp $s 'customOverlays' | Where-Object { $null -ne $_ }).Count; if ($o) { $parts += (Txn $o '{0} custom overlay' '{0} custom overlays') }
    $d = @(Get-BackupProp $s 'decorItems' | Where-Object { $null -ne $_ }).Count; if ($d) { $parts += ((Txn $d '{0} decor item' '{0} decor items') -creplace ' decor item', ' Decor item') }   # i18n-ok (one table key: keys differing only by case clash)
    return ($parts -join ', ')
}
function Update-BackupPageInfo {
    $u = $script:UI; if (-not $u.BkInfo) { return }
    $u.BkInfo.Text = Get-BackupDataText
}
function Open-BackupCopiesFolder {
    $dir = Join-Path $script:App.DataDir 'backups'
    if (-not (Test-Path -LiteralPath $dir)) { Show-Toast (Tx 'No copies yet. One is saved before each import.') 0; return }
    Start-Process explorer.exe "`"$dir`""
}

# Export everything (logic: src\core\Backup.ps1). $Path: tests only (no file dialog).
function Invoke-UiExportBackup([string]$Path = '') {
    if (-not $Path) {
        if ($script:Headless) { return }
        $d = New-Object Windows.Forms.SaveFileDialog; $d.Filter = (Tx 'FastConfig backup (*.fcbackup)') + '|*.fcbackup'
        $d.FileName = "FastConfig-backup-$((Get-Date).ToString('yyyy-MM-dd')).fcbackup"   # i18n-ok
        if ($d.ShowDialog($script:Form) -ne 'OK') { return }
        $Path = $d.FileName
    }
    $r = Export-AppBackup $Path
    Show-Toast $r.Message $(if ($r.Ok) { 1 } else { 2 })
    if ($script:UI.BkResult) { $script:UI.BkResult.Text = $r.Message }
}

# Import a backup. $Path / $Mode: tests only (no dialogs). Merge adds to your data; Replace swaps it (refused while Active).
function Invoke-UiImportBackup([string]$Path = '', [string]$Mode = '') {
    if (-not $Path) {
        if ($script:Headless) { return }
        $d = New-Object Windows.Forms.OpenFileDialog; $d.Filter = (Tx 'FastConfig backup (*.fcbackup)') + '|*.fcbackup'
        if ($d.ShowDialog($script:Form) -ne 'OK') { return }
        $Path = $d.FileName
    }
    $r = Read-AppBackup $Path
    if (-not $r.Ok) { Show-Toast $r.Message 2; return }
    if (-not $Mode) {
        $msg = Tx "This file has {0}.`n`nMerge adds them to yours. Replace swaps your presets, crosshairs, drift tests, settings and hotkeys for the file's. Key presets are always added.`n`nA copy of your current data is saved first." $r.Summary
        $c = [Dlg2]::Choice($script:Form, (Tx 'Import this backup?'), $msg, [string[]]@((Tx 'Cancel'), (Tx 'Replace'), (Tx 'Merge')), 2, 1)
        if ($c -lt 1) { return }
        $Mode = if ($c -eq 1) { 'replace' } else { 'merge' }
    }
    if ($Mode -eq 'replace' -and $script:Store.state.active) {
        Show-Toast (Tx 'Back to normal first, then replace your data.') 2; return
    }
    Flush-StoreSave   # pending edits belong to the data we are about to snapshot
    $res = Import-AppBackup $r.Backup $Mode
    Show-Toast $res.Message $(if ($res.Ok) { 1 } else { 2 })
    if ($script:UI.BkResult) { $script:UI.BkResult.Text = $res.Message }
    if ($res.Ok -and $res.Reload) {
        # the import wrote straight to the store: drop any deferred save, then reload the working profile from the new presets
        $script:SaveDirty = $false; if ($script:SaveTimer) { $script:SaveTimer.Stop() }
        if ($Mode -eq 'replace' -or -not $script:Cur) {
            $names = @(Get-Presets | ForEach-Object { [string]$_.name })
            $keep = if ($script:Cur -and ($names -contains [string]$script:Cur.name)) { [string]$script:Cur.name } elseif ($names.Count) { $names[0] } else { '' }
            $p = @(Get-Presets) | Where-Object { [string]$_.name -eq $keep } | Select-Object -First 1
            if ($p) { $script:Cur = ConvertTo-Profile $p; [void](Set-CurPartsFromPreset); $script:Store.working = $script:Cur; Save-Store }
        }
    }
    # refresh what is on screen (decor tiles + windows, overlays, crosshair, stats, hotkeys, accent, streaming, nav)
    $steps = [ordered]@{
        'Refresh-PresetList' = @(); 'Sync-UiFromProfile' = @(); 'Update-NavLayout' = @(); 'Resume-AppHotkeys' = @()
        'Update-DecorWindows' = @(); 'Sync-DecorUi' = @(); 'Update-NowPlaying' = @(); 'Sync-NowPlayingPage' = @(); 'Sync-OverlaysUi' = @(); 'Update-OverlayWindows' = @()
        'Sync-CrossStyle' = @(); 'Sync-CrossLibrary' = @(); 'Sync-CrossKeys' = @(); 'Update-StatsUi' = @()
        'Initialize-SettingsValues' = @(); 'Sync-SettingsThemes' = @(); 'Update-CaptureGuard' = @(); 'Sync-ResponseUi' = @(); 'Update-DriftHistoryUi' = @(); 'Update-AccountsUi' = @(); 'Update-BackupPageInfo' = @(); 'Update-Ui' = @()
    }
    foreach ($fn in $steps.Keys) {
        if (Get-Command $fn -ErrorAction SilentlyContinue) { try { & $fn } catch { Write-Log WARN "$fn after import: $($_.Exception.Message)" } }
    }
    if ($res.Ok) {
        try { Set-AppAccent ([string]$script:Store.settings.accent) } catch { }
        try { if (Get-Command Update-CrossAuto -ErrorAction SilentlyContinue) { Update-CrossAuto -Force } } catch { }
    }
}
