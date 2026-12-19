# Onglet "Macros" : un raccourci global = une action. La logique (validation, stockage, execution) est dans src\core\Macros.ps1.
# Les gestionnaires d'evenements ne sont pas des closures : ils lisent l'etat dans $script:UI (cles Mc*) et dans $this.

$script:MacroFailed = @()   # noms des macros dont le raccourci n'a pas pu etre enregistre

$script:MacroHints = @{
    keys   = "Ctrl+C presses keys together, F5,F6 presses them one after the other. Blocked while a protected game is open."
    launch = "Full path of a program (C:\...\app.exe) or an http(s) link."
}
$script:MacroArgLabels = @{ preset = 'Preset'; launch = 'Program or link'; keys = 'Keys to send' }

# ---------- Global shortcuts ----------
function Stop-Macros {
    $u = $script:UI
    if ($u.MacroHotkeys) { foreach ($h in @($u.MacroHotkeys.Values)) { try { $h.Dispose() } catch { } } }
    $u.MacroHotkeys = @{}
}

# Enregistre un raccourci par macro active (si le module est actif). Retourne la liste des noms en echec.
function Start-Macros {
    Stop-Macros
    $failed = New-Object Collections.Generic.List[string]
    if ($script:Store.settings.macrosEnabled) {
        foreach ($m in @(Get-Macros)) {
            if (-not $m.enabled) { continue }
            $spec = ConvertTo-MacroSpec $m.trigger
            if (-not $spec) { $failed.Add($m.name); continue }
            $h = New-Object Hotkey
            $h.Add_Pressed({ Invoke-MacroHotkey $this })
            if ($h.Register($spec.Mods, $spec.Vk)) { $script:UI.MacroHotkeys[$m.name] = $h }
            else { $h.Dispose(); $failed.Add($m.name) }
        }
    }
    $script:MacroFailed = @($failed)
    return ,$failed
}

function Get-MacroHooks {
    @{
        Activate        = { Invoke-UiActivate }
        Deactivate      = { Invoke-UiDeactivate }
        ToggleScreen    = { Invoke-HotkeyToggle }
        ToggleCrosshair = { if (Test-CrosshairShown) { Hide-Crosshair; $false } else { Show-Crosshair; $true } }
        LoadPreset      = { param($n) Open-Preset $n }
        Launch          = { param($t) Start-Process -FilePath $t }
        SendKeys        = { param($s) Send-KeySequence $s }
    }
}

function Invoke-MacroUi($Macro) {
    $r = Invoke-Macro $Macro (Get-MacroHooks)
    if (-not $r.Ok) { Show-Toast "Macro '$($Macro.name)': $($r.Message)" 2 }
    elseif ($r.Message) { Show-Toast "Macro '$($Macro.name)': $($r.Message)" 1 }
}

function Invoke-MacroHotkey($Sender) {
    try {
        $name = $null
        foreach ($k in @($script:UI.MacroHotkeys.Keys)) { if ([object]::ReferenceEquals($script:UI.MacroHotkeys[$k], $Sender)) { $name = $k; break } }
        if ($null -eq $name) { return }
        $m = @(Get-Macros) | Where-Object { $_.name -eq $name } | Select-Object -First 1
        if ($m) { Invoke-MacroUi $m }
    } catch { Write-Log ERROR "Macro: $($_.Exception.Message)" }
}

# Re-applies the shortcuts after a change (add, edit, delete...).
function Sync-MacroHotkeys {
    $null = Start-Macros
    Update-MacroStatus
}

# ---------- Page ----------
# Shows an error in red under the form, or the list of shortcuts another program already holds. Empty = clear.
function Update-MacroStatus([string]$Err = '') {
    $u = $script:UI; if (-not $u.McStatus) { return }
    $f = @($script:MacroFailed)
    if ($Err) { $u.McStatus.Text = $Err }
    elseif ($f.Count) { $u.McStatus.Text = "Shortcut already taken by another program: '$($f -join "', '")'" }
    else { $u.McStatus.Text = '' }
}

function Refresh-McList([string]$SelectName = '') {
    $u = $script:UI
    $macros = @(Get-Macros)
    $u.McList.Items.Clear()
    foreach ($m in $macros) {
        $line = Format-MacroLine $m
        if (-not $m.enabled) { $line += '  (off)' }
        [void]$u.McList.Items.Add($line)
    }
    $idx = -1
    for ($i = 0; $i -lt $macros.Count; $i++) { if ($macros[$i].name -eq $SelectName) { $idx = $i } }
    $u.McList.SelectedIndex = $idx
    if ($u.McEmpty) { $u.McEmpty.Visible = ($macros.Count -eq 0) }
    $u.McList.Invalidate()
}

function Refresh-McPresets {
    $u = $script:UI
    $cur = $u.McPreset.Text
    $names = @(Get-Presets | ForEach-Object { [string]$_.name })
    Set-ComboItems $u.McPreset $names
    $i = [Array]::IndexOf($names, $cur)
    if ($i -ge 0) { $u.McPreset.SelectedIndex = $i } elseif ($names.Count) { $u.McPreset.SelectedIndex = 0 } else { $u.McPreset.Text = '' }
}

# Shows the right argument field for the chosen action.
function Update-McArgUi {
    $u = $script:UI
    $i = $u.McAction.SelectedIndex; if ($i -lt 0) { $i = 0 }
    $id = $script:MacroActions[$i].Id
    $has = [bool]$script:MacroActions[$i].NeedsArg
    $u.McArgLabel.Visible = $has
    $u.McPreset.Visible = ($id -eq 'preset')
    $u.McArg.Visible = ($has -and $id -ne 'preset')
    if ($has) { $u.McArgLabel.Text = $script:MacroArgLabels[$id] }
    $u.McArg.Placeholder = if ($id -eq 'launch') { 'C:\Path\program.exe or https://...' } elseif ($id -eq 'keys') { 'Ctrl+C   or   F5,F6' } else { '' }
    $u.McHint.Text = if ($script:MacroHints.ContainsKey($id)) { $script:MacroHints[$id] } else { '' }
    $u.McHint.ForeColor = if ($id -eq 'keys') { [Th]::Bad } else { [Th]::Muted }
    if ($id -eq 'preset') { Refresh-McPresets }
}

function Set-McForm($Macro) {
    $u = $script:UI
    if ($Macro) {
        $u.McName.Text = $Macro.name; $u.McTrigger.Text = $Macro.trigger
        $ai = 0; for ($i = 0; $i -lt $script:MacroActions.Count; $i++) { if ($script:MacroActions[$i].Id -eq $Macro.action) { $ai = $i } }
        $u.McAction.SelectedIndex = $ai
        $u.McArg.Text = if ($Macro.action -ne 'preset') { [string]$Macro.arg } else { '' }
        Update-McArgUi
        if ($Macro.action -eq 'preset') { $pi = $u.McPreset.Items.IndexOf([string]$Macro.arg); if ($pi -ge 0) { $u.McPreset.SelectedIndex = $pi } else { $u.McPreset.Text = [string]$Macro.arg } }
        $u.McEnabled.Checked = [bool]$Macro.enabled
    } else {
        $u.McName.Text = ''; $u.McTrigger.Text = ''; $u.McArg.Text = ''
        $u.McAction.SelectedIndex = 0; $u.McEnabled.Checked = $true
        Update-McArgUi
    }
}

function Get-McFormRaw {
    $u = $script:UI
    $i = $u.McAction.SelectedIndex; if ($i -lt 0) { $i = 0 }
    $id = $script:MacroActions[$i].Id
    $arg = if ($id -eq 'preset') { $u.McPreset.Text } elseif ($script:MacroActions[$i].NeedsArg) { $u.McArg.Text } else { '' }
    [pscustomobject]@{ name = $u.McName.Text; trigger = $u.McTrigger.Text; action = $id; arg = $arg; enabled = [bool]$u.McEnabled.Checked }
}

function Get-McSelectedName {
    $i = $script:UI.McList.SelectedIndex
    $macros = @(Get-Macros)
    if ($i -ge 0 -and $i -lt $macros.Count) { return [string]$macros[$i].name }
    return ''
}

function Invoke-McSave([bool]$AsNew) {
    $orig = if ($AsNew) { '' } else { Get-McSelectedName }
    if (-not $AsNew -and -not $orig) { Update-MacroStatus "Pick a macro in the list, or use Add."; Show-Toast 'No macro selected' 2; return }
    $r = Save-Macro (Get-McFormRaw) $orig
    if (-not $r.Ok) { Update-MacroStatus $r.Message; Show-Toast $r.Message 2; return }
    Refresh-McList $r.Macro.name
    Sync-MacroHotkeys
    if (@($script:MacroFailed) -contains $r.Macro.name) { Show-Toast 'Macro saved, but another program already uses this shortcut' 2 }
    else { Show-Toast $(if ($AsNew) { 'Macro added' } else { 'Macro saved' }) 1 }
}

function Invoke-McDelete {
    $n = Get-McSelectedName
    if (-not $n) { Show-Toast 'No macro selected' 2; return }
    if (-not [Dlg2]::Confirm($script:Form, 'Delete this macro?', "'$n' will be deleted permanently.", 'Delete', $true)) { return }
    [void](Remove-Macro $n)
    Refresh-McList ''; Set-McForm $null; Sync-MacroHotkeys
    Show-Toast 'Macro deleted' 1
}

function Set-MacroGamesSetting {
    if ($script:Loading) { return }
    $u = $script:UI
    if ($u.McGames.Checked) {
        $msg = "EasyAntiCheat (Fortnite) and Vanguard (Valorant) can treat automatic key presses as cheating and ban your account, even if the macro gives you no advantage. FastConfig cannot protect you from that.`nIf you continue, the risk is entirely yours."
        if (-not [Dlg2]::Confirm($script:Form, 'Allow key sending in games?', $msg, 'I accept the risk', $true)) {
            $script:Loading = $true
            try { $u.McGames.Checked = $false } finally { $script:Loading = $false }
            return
        }
    }
    Set-SettingField 'macroKeysInGames' ([bool]$u.McGames.Checked)
    Show-Toast $(if ($u.McGames.Checked) { 'Key sending allowed in games (at your own risk)' } else { 'Key sending blocked while a protected game is open' }) $(if ($u.McGames.Checked) { 2 } else { 1 })
}

function Build-MacrosPage($pg) {
    $u = $script:UI
    if (-not $u.MacroHotkeys) { $u.MacroHotkeys = @{} }
    Add-PageHeader $pg 'Macros'

    $l = Add-Card $pg '' 28 72 360 376
    Add-Caption $l 'My macros' 20 16 | Out-Null
    $u.McList = New-Object TList; $u.McList.SetBounds(12, 40, 336, 268); $l.Controls.Add($u.McList)
    $u.McEmpty = Add-Text $u.McList 'No macros yet. Fill in the form, then Add.' 8 12 320 36 9 'Muted'
    $u.McEmpty.BackColor = [Th]::Card
    $u.McList.Add_SelectionChangeCommitted({ $i = $script:UI.McList.SelectedIndex; $m = @(Get-Macros); if ($i -ge 0 -and $i -lt $m.Count) { Set-McForm $m[$i]; Update-MacroStatus } })
    [void](Add-Divider $l 20 320 320)
    $nw = Add-Btn $l 'New macro' 20 328 320 36 -Flat
    $nw.Add_Click({ $script:UI.McList.SelectedIndex = -1; Set-McForm $null; Update-MacroStatus })

    $r = Add-Card $pg '' 400 72 412 376
    Add-Caption $r 'Name' 20 16 | Out-Null
    $u.McName = New-Object TInput; $u.McName.SetBounds(20, 38, 180, 36); $u.McName.Placeholder = 'My macro'; $r.Controls.Add($u.McName)
    Add-Caption $r 'Trigger' 212 16 | Out-Null
    $u.McTrigger = New-Object TInput; $u.McTrigger.SetBounds(212, 38, 180, 36); $u.McTrigger.Placeholder = 'Ctrl + Alt + 1'; $r.Controls.Add($u.McTrigger)
    Add-Caption $r 'Action' 20 88 | Out-Null
    $u.McAction = Add-Combo $r @($script:MacroActions | ForEach-Object { $_.Label }) 20 110 372
    $u.McAction.Add_SelectionChangeCommitted({ Update-McArgUi })
    $u.McArgLabel = Add-Caption $r 'Preset' 20 160 250
    $u.McArg = New-Object TInput; $u.McArg.SetBounds(20, 182, 372, 36); $r.Controls.Add($u.McArg)
    $u.McPreset = Add-Combo $r @() 20 182 372
    $u.McHint = Add-Text $r '' 20 224 372 34 8.5 'Muted'
    $u.McStatus = Add-Text $r '' 20 258 372 34 8.5 'Bad'
    [void](Add-Divider $r 20 304 372)
    $u.McEnabled = Add-Switch $r 'Enabled' 15 324 110
    $add = Add-PrimaryBtn $r 'Add' 140 320 76 36
    $add.Add_Click({ Invoke-McSave $true })
    $sv = Add-Btn $r 'Save' 228 320 76 36
    $sv.Add_Click({ Invoke-McSave $false })
    $del = Add-Btn $r 'Delete' 316 320 76 36 -Danger
    $del.Add_Click({ Invoke-McDelete })

    $w = Add-Card $pg '' 28 460 784 104
    [void](Add-Caption $w 'Key sending in games' 20 16 300)
    [void](Add-Text $w 'Anti-cheats can ban automatic key presses, so sending keys is blocked while a protected game runs.' 20 38 744 18 8.5 'Muted')
    $u.McGames = Add-Switch $w 'Allow it anyway, at my own risk' 15 62 600
    $u.McGames.Checked = [bool]$script:Store.settings.macroKeysInGames
    $u.McGames.Add_CheckedChanged({ Set-MacroGamesSetting })

    $pg.Add_VisibleChanged({ if ($this.Visible) { Refresh-McPresets; Update-McArgUi } })
    Refresh-McList ''
    Set-McForm $null
    Update-MacroStatus
}
