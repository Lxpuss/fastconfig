# Share buttons of the pages (Presets, Overlays, Decor, Crosshair): file dialogs, import preview, applying the result.
# Everything strict lives in src\core\Share.ps1; this file only asks the player and stores clean data.
# The .fcshare extension is NOT registered in Windows: files are opened with the Import buttons of the app only.

$script:ShareAuto = $null   # tests: $true / $false answers the import preview without a window

function Get-ShareFileStem([string]$Name) {
    $s = ([string]$Name -replace '[^A-Za-z0-9 _.-]', '').Trim()
    if (-not $s) { $s = 'share' }
    if ($s.Length -gt 40) { $s = $s.Substring(0, 40).Trim() }
    return $s
}
function Select-ShareSavePath([string]$Name) {
    $d = New-Object Windows.Forms.SaveFileDialog
    $d.Filter = (Tx 'FastConfig share') + ' (*.fcshare)|*.fcshare'; $d.FileName = "$(Get-ShareFileStem $Name).fcshare"; $d.OverwritePrompt = $true   # i18n-ok
    if ($d.ShowDialog($script:Form) -eq 'OK') { return $d.FileName }
    return $null
}
function Select-ShareOpenPath {
    $d = New-Object Windows.Forms.OpenFileDialog
    $d.Filter = (Tx 'FastConfig share') + ' (*.fcshare)|*.fcshare|' + (Tx 'All files') + '|*.*'; $d.CheckFileExists = $true   # i18n-ok
    if ($d.ShowDialog($script:Form) -eq 'OK') { return $d.FileName }
    return $null
}
# Asks "Import this?" with what the file holds. $true to go on.
function Confirm-ShareImport([string]$Contains, [string[]]$Names) {
    if ($null -ne $script:ShareAuto) { return [bool]$script:ShareAuto }
    $txt = $Contains
    $nm = @($Names | Where-Object { $_ } | Select-Object -First 6)
    if ($nm.Count) { $txt += "`n`n" + ($nm -join "`n") }
    return [Dlg2]::Confirm($script:Form, (Tx 'Import this file?'), $txt, (Tx 'Import'), $false)
}
# Reads a file, keeps the wanted types, shows the preview. Returns the kept raw items (the caller imports them) or $null.
function Open-ShareItems([string]$Path, [string[]]$Types, [string]$What) {
    $r = Read-ShareFile $Path
    if (-not $r.Ok) { Show-Toast $r.Message 2; return $null }
    $keep = @($r.Items | Where-Object { $Types -contains $_.Type })
    if (-not $keep.Count) {
        $none = switch ($What) { 'preset' { Tx 'There is no preset in this file.' } 'crosshair' { Tx 'There is no crosshair in this file.' } default { Tx 'There is no input overlay in this file.' } }
        Show-Toast $none 2; return $null
    }
    $parts = @($keep | ForEach-Object { Get-ShareRawSummary $_.Type $_.Data $_.Images.Count })
    $skipped = @($r.Items).Count - $keep.Count
    $c = Get-ShareContains $parts
    if ($skipped -gt 0) { $c += ' ' + (Txn $skipped '({0} other thing left out)' '({0} other things left out)') }
    if (-not (Confirm-ShareImport $c @($keep | ForEach-Object { $_.Name }))) { return $null }
    return $keep
}
function Get-ClipboardShareCode([string]$Kind) {
    try { $t = [Windows.Forms.Clipboard]::GetText() } catch { return $null }
    if (-not $t -or $t.Length -gt $script:ShareCodeMaxChars) { return $null }
    if ($t.Trim() -notmatch "\AFCS1$Kind\.") { return $null }
    return $t
}

# ---------- Overlays ----------
function Export-OverlaysShare {
    $all = @(Get-OverCustomList)
    if (-not $all.Count) { Show-Toast (Tx 'Make a custom overlay first.') 2; return }
    $sel = if (Test-OverCustomId (Get-OverKind)) { @(Get-OverItem) } else { $all }
    $p = Select-ShareSavePath $(if ($sel.Count -eq 1) { [string]$sel[0].name } else { 'overlays' })
    if (-not $p) { return }
    $err = Export-ShareFile $p @($sel | ForEach-Object { New-ShareOverlayItem $_ })
    if ($err) { Show-Toast $err 2 } else { Show-Toast (Txn $sel.Count 'Exported {0} overlay.' 'Exported {0} overlays.') 1 }
}
function Copy-OverlayShareCode {
    $k = Get-OverKind
    if (-not (Test-OverCustomId $k)) { Show-Toast (Tx 'Select a custom overlay first.') 2; return }
    [Windows.Forms.Clipboard]::SetText((New-ShareOverlayCode (Get-OverItem $k)))
    Show-Toast (Tx 'Code copied. Paste it to a friend.') 1; [Fx]::Copied((Tx 'Copied'))
}
function Add-ImportedOverlays($Clean) {
    $m = Merge-CustomOverlays (Get-OverCustomList) @($Clean)
    if (-not $m.Added) { Show-Toast (Tx 'You have {0} custom overlays already. Delete one first.' $script:CustomOverMax) 2; return 0 }
    Save-OverCustomList $m.List
    $new = @($m.List)[@($m.List).Count - 1]
    $script:OverCustom = $new.id; $script:OverTab = 1
    Show-OverTilePageOf $new.id
    Sync-OverlaysUi
    Show-Toast (Txn $m.Added 'Imported {0} overlay. It starts switched off.' 'Imported {0} overlays. It starts switched off.') 1
    return $m.Added
}
function Import-OverlaysShare([string]$Path = '') {
    $code = if (-not $Path) { Get-ClipboardShareCode 'O' } else { $null }
    if ($code) {
        if ($null -eq $script:ShareAuto -and -not [Dlg2]::Confirm($script:Form, (Tx 'Import the code in the clipboard?'), (Tx 'It holds one input overlay.'), (Tx 'Import'), $false)) { return }
        $r = Read-ShareCode $code
        if (-not $r.Ok) { Show-Toast $r.Message 2; return }
        $it = ConvertFrom-ShareOverlay $r.Data
        if (-not $it) { [Fx]::ShakePressed(); Show-Toast (Tx 'This code holds no usable overlay.') 2; return }
        [void](Add-ImportedOverlays @($it)); return
    }
    if (-not $Path) { $Path = Select-ShareOpenPath }
    if (-not $Path) { return }
    $items = Open-ShareItems $Path @('overlay') 'input overlay'   # i18n-ok (kind id)
    if (-not $items) { return }
    $clean = @($items | ForEach-Object { ConvertFrom-ShareOverlay $_.Data } | Where-Object { $_ })
    if (-not $clean.Count) { Show-Toast (Tx 'No usable overlay in this file.') 2; return }
    [void](Add-ImportedOverlays $clean)
}

# ---------- Decor ----------
function Export-DecorShare {
    $all = @(Get-DecorList)
    if (-not $all.Count) { Show-Toast (Tx 'Add a picture or text first.') 2; return }
    $sel = Get-DecorSelected
    $src = if ($sel) { @($sel) } else { $all }
    $items = @($src | ForEach-Object { New-ShareDecorItem $_ } | Where-Object { $_ })
    if (-not $items.Count) { Show-Toast (Tx 'These items cannot be exported (picture file missing).') 2; return }
    $p = Select-ShareSavePath $(if ($items.Count -eq 1) { [string]$items[0].Name } else { 'decor' })
    if (-not $p) { return }
    $err = Export-ShareFile $p $items
    if ($err) { Show-Toast $err 2 } else { Show-Toast (Txn $items.Count 'Exported {0} Decor item.' 'Exported {0} Decor items.') 1 }
}
function Import-DecorShare([string]$Path = '') {
    if (-not $Path) { $Path = Select-ShareOpenPath }
    if (-not $Path) { return }
    $r = Read-ShareFile $Path
    if (-not $r.Ok) { Show-Toast $r.Message 2; return }
    $keep = @($r.Items | Where-Object { $_.Type -eq 'decor' })
    if (-not $keep.Count) { Show-Toast (Tx 'There is no Decor item in this file.') 2; return }
    $c = Get-ShareContains @($keep | ForEach-Object { Get-ShareRawSummary $_.Type $_.Data $_.Images.Count })
    if (-not (Confirm-ShareImport $c @($keep | ForEach-Object { $_.Name }))) { return }
    $imp = Get-ShareDecorImport ([pscustomobject]@{ Items = $keep })
    if (-not @($imp.Items).Count) { Show-Toast (Tx 'No usable Decor item in this file.') 2; return }
    $before = @(Get-DecorList).Count
    $list = @(Import-DecorBackup $imp.Items $imp.Images $false)
    $added = $list.Count - $before
    if ($added -le 0) { Show-Toast (Tx 'Nothing new to add (12 items at most, or already there).') 2; return }
    Set-DecorList $list
    Sync-DecorTiles; Sync-DecorUi
    Show-Toast (Txn $added 'Imported {0} Decor item.' 'Imported {0} Decor items.') 1
}

# ---------- Presets ----------
# The preset the Sharing page sends: the one picked from a preset's menu, else the current one.
function Get-SharePreset {
    if ($script:SharePresetId -and $script:SharePresetId -ne [string]$script:Cur.name -and $script:SharePresetCur -eq [string]$script:Cur.name) {
        $p = Get-PresetByName $script:SharePresetId
        if ($p) { return $p }
    }
    return $script:Cur
}
function Export-PresetShare {
    $it = New-ShareProfileItem (ConvertTo-Profile (Get-SharePreset))
    $p = Select-ShareSavePath ([string]$it.Name)
    if (-not $p) { return }
    $err = Export-ShareFile $p @($it)
    if ($err) { Show-Toast $err 2 } else { Show-Toast (Tx 'File exported (no logins, no file paths).') 1 }
}
function Import-PresetShare([string]$Path = '') {
    if (-not $Path) { $Path = Select-ShareOpenPath }
    if (-not $Path) { return }
    $items = Open-ShareItems $Path @('preset') 'preset'
    if (-not $items) { return }
    $n = 0
    foreach ($it in $items) {
        $p = ConvertFrom-ShareProfile $it.Data
        if (-not $p) { continue }
        $p.name = Get-UniquePresetName $p.name
        Save-Preset $p; $n++
    }
    Refresh-PresetList
    if ($n) { Show-Toast (Txn $n 'Imported {0} preset.' 'Imported {0} presets.') 1 } else { Show-Toast (Tx 'No usable preset in this file.') 2 }
}

# ---------- Crosshair (.fcshare replaces the old .zip; old .zip files still open) ----------
function Export-CrossShare {
    $it = New-ShareCrossItem $script:Cur.cross ([string]$script:Cur.name)
    $p = Select-ShareSavePath ([string]$it.Name)
    if (-not $p) { return }
    $err = Export-ShareFile $p @($it)
    if ($err) { Show-Toast $err 2 } else { Show-Toast (Tx 'Crosshair exported: send the .fcshare file to your friends') 1 }
}
function Import-CrossShare([string]$Path = '') {
    if (-not $Path) {
        $d = New-Object Windows.Forms.OpenFileDialog; $d.Filter = (Tx 'FastConfig share') + ' (*.fcshare)|*.fcshare|' + (Tx 'Old crosshair zip') + ' (*.zip)|*.zip'   # i18n-ok
        if ($d.ShowDialog($script:Form) -ne 'OK') { return }
        $Path = $d.FileName
    }
    if ($Path -like '*.zip') {
        $r = Import-CrossZip $Path
        if (-not $r.Ok) { Show-Toast $r.Message 2; return }
        $script:UI.Studio.ApplyShared((ConvertTo-CrossDoc $r.Cross)); Show-Toast $r.Message 1; return
    }
    $items = Open-ShareItems $Path @('crosshair') 'crosshair'
    if (-not $items) { return }
    $c = Import-ShareCrossItem $items[0]
    if (-not $c) { Show-Toast (Tx 'This crosshair has nothing usable.') 2; return }
    $script:UI.Studio.ApplyShared((ConvertTo-CrossDoc $c))
    Show-Toast (Tx 'Crosshair imported ({0})' $items[0].Name) 1
}

# ================= The Sharing page (a Tool, Build-SharingPage; one place for codes and .fcshare files) =================
# Import: paste any FCS1 code or open any .fcshare file, FastConfig sees what it holds and asks once. Send: presets, the
# crosshair, input overlays (code + file) and Decor (file only: pictures are too big for a code). Other pages keep their own
# Share buttons; their "Share..." entry points can call Open-SharingPage -Kind <preset|crosshair|overlay|decor>.
# Codes and files never hold logins or file paths (src\core\Share.ps1). Handlers are not closures.

$script:ShareFocusKind = ''     # row to highlight when the page was opened from a "Share..." entry point
$script:ShareCopied = $null     # tests / -Shots: what Copy code would have put in the clipboard
$script:SharePresetId = ''      # preset asked for by its own 'Share...' (else the current one)
$script:SharePresetCur = ''     # current preset at that moment: switching preset drops the pick
$script:ShareRowKinds = @('preset', 'crosshair', 'overlay', 'decor')

function Open-SharingPage([string]$Kind = '', [string]$Id = '') {
    $script:ShareFocusKind = if ($script:ShareRowKinds -contains $Kind) { $Kind } else { '' }
    $script:SharePresetId = if ($Kind -eq 'preset') { $Id } else { '' }
    $script:SharePresetCur = [string]$script:Cur.name
    if (Get-Command Show-Page -ErrorAction SilentlyContinue) { Show-Page 'Sharing' }
    if ($script:UI.SharePage) { Sync-SharingPage }
}

function Set-ShareClipboard([string]$Text, [string]$Done) {
    if ($script:Headless) { $script:ShareCopied = $Text; Show-Toast $Done 1; return }
    try { [Windows.Forms.Clipboard]::SetText($Text); Show-Toast $Done 1; [Fx]::Copied((Tx 'Copied')) } catch { Show-Toast (Tx 'Could not copy the code.') 2 }
}

function Build-SharingPage($pg) {
    $u = $script:UI
    $u.SharePage = $pg
    [void](Add-PageHeader $pg (Tx 'Sharing') (Tx 'Presets and crosshairs as a code or a file.'))

    $i = Add-Card $pg '' 40 96 760 128
    [void](Add-Caption $i (Tx 'Import') 22 16 200)
    $u.ShareImpCode = Add-PrimaryBtn $i (Tx 'Paste a code') 22 46 200 40
    $u.ShareImpCode.Add_Click({ Import-ShareCodeFromUser })
    $u.ShareImpFile = Add-Btn $i (Tx 'Open a file') 232 46 200 40
    $u.ShareImpFile.Add_Click({ Import-ShareFileFromUser })
    [void](Add-Text $i (Tx 'You see what is inside before anything is added.') 22 96 716 20 9 'Muted')

    $s = Add-Card $pg '' 40 236 760 292
    $u.ShareSendCard = $s
    [void](Add-Caption $s (Tx 'Send') 22 16 200)
    $u.ShareRows = @()
    $names = @((Tx 'Preset'), (Tx 'Crosshair'), (Tx 'Input overlay'), (Tx 'Decor'))
    for ($k = 0; $k -lt 4; $k++) {
        $y = 48 + $k * 58
        if ($k -gt 0) { [void](Add-Divider $s 22 ($y - 6) 716) }
        $row = [pscustomobject]@{
            Div  = $(if ($k -gt 0) { $s.Controls[$s.Controls.Count - 1] } else { $null })
            Kind = $script:ShareRowKinds[$k]
            Name = Add-Text $s $names[$k] 22 $y 300 22 10.5 'Text' -Bold
            Sub  = Add-Text $s '' 22 ($y + 24) 420 18 9 'Muted'
            Copy = Add-Btn $s (Tx 'Copy code') 462 ($y + 2) 134 38
            File = Add-Btn $s (Tx 'Export file') 606 ($y + 2) 132 38
        }
        $row.Copy.Tag = $row.Kind; $row.File.Tag = $row.Kind
        $row.Copy.Add_Click({ Copy-ShareCodeOf ([string]$this.Tag) })
        $row.File.Add_Click({ Export-ShareFileOf ([string]$this.Tag) })
        if ($row.Kind -eq 'decor') { $row.Copy.Visible = $false }
        $u.ShareRows += $row
    }
    $u.ShareNone = Add-Text $s '' 22 0 716 18 9 'Muted'
    $pg.Add_VisibleChanged({ if ($this.Visible) { Sync-SharingPage } })
    Sync-SharingPage
}

# What each row can send now: name of the current thing, buttons off when there is nothing to send.
function Sync-SharingPage {
    $u = $script:UI; if (-not $u.ShareRows) { return }
    foreach ($r in $u.ShareRows) {
        $sub = ''; $can = $true
        switch ($r.Kind) {
            'preset' {
                $n = try { [string](Get-SharePreset).name } catch { '' }
                $sub = if (-not $n) { Tx 'Current preset' } elseif ($n -eq [string]$script:Cur.name) { Tx 'Current preset: {0}' $n } else { Tx 'Preset: {0}' $n }
            }
            'crosshair' {
                $sub = (Tx 'Your crosshair (picture layers go in a file only)')   # the crosshair is a module, not part of a preset (P3-9)
            }
            'overlay' {
                $c = 0; try { $c = @(Get-OverCustomList).Count } catch { }
                $can = ($c -gt 0)
                $sub = if ($c -gt 0) { Txn $c '{0} custom overlay' '{0} custom overlays' } else { Tx 'Make a custom overlay first' }
            }
            'decor' {
                $c = 0; try { $c = @(Get-DecorList).Count } catch { }
                $can = ($c -gt 0)
                $sub = if ($c -gt 0) { Txn $c '{0} item, file only' '{0} items, file only' } else { Tx 'Add a picture or text first' }
            }
        }
        $r.Sub.Text = $sub
        $r.Copy.Enabled = $can; $r.File.Enabled = $can
        $hot = ($script:ShareFocusKind -eq $r.Kind)
        $r.File.Primary = $hot -and ($r.Kind -eq 'decor'); $r.Copy.Primary = $hot -and ($r.Kind -ne 'decor')
        $r.Copy.Invalidate(); $r.File.Invalidate()
        foreach ($x in $r.Div, $r.Name, $r.Sub, $r.File) { if ($x) { $x.Visible = $can } }
        $r.Copy.Visible = $can -and ($r.Kind -ne 'decor')
    }
    # only what can be sent takes a row; the rest is one quiet line
    $y = 48; $missing = @()
    foreach ($r in $u.ShareRows) {
        $has = $r.File.Enabled
        if (-not $has) { $missing += $r.Kind; continue }
        if ($r.Div) { $r.Div.Top = $y - 6 }
        $r.Name.Top = $y; $r.Sub.Top = $y + 24; $r.Copy.Top = $y + 2; $r.File.Top = $y + 2
        $y += 58
    }
    $u.ShareNone.Visible = [bool]$missing.Count
    if ($missing.Count) {
        $u.ShareNone.Text = if ($missing.Count -gt 1) { Tx 'Make a custom overlay or a Decor item to share it here.' } elseif ($missing[0] -eq 'decor') { Tx 'Make a Decor item to share it here.' } else { Tx 'Make a custom overlay to share it here.' }
        $u.ShareNone.Top = $y; $y += 26
    }
    $u.ShareSendCard.Height = $y + 8; $u.ShareSendCard.Invalidate()
}

# ---------- send ----------
function Copy-ShareCodeOf([string]$Kind) {
    switch ($Kind) {
        'preset' { Set-ShareClipboard (New-ShareProfileCode (ConvertTo-Profile (Get-SharePreset))) (Tx 'Code copied. Paste it to a friend.') }
        'crosshair' {
            $extra = if ($script:Cur.cross.mode -eq 'draw' -and @($script:Cur.cross.layers | Where-Object { $_.type -eq 'image' }).Count) { Tx 'Code copied. Picture layers are not included.' } else { Tx 'Code copied.' }
            Set-ShareClipboard (New-ShareCrossCode $script:Cur.cross) $extra
        }
        'overlay' {
            $all = @(Get-OverCustomList)
            if (-not $all.Count) { Show-Toast (Tx 'Make a custom overlay first.') 2; return }
            $it = if (Test-OverCustomId (Get-OverKind)) { Get-OverItem (Get-OverKind) } else { $all[0] }
            Set-ShareClipboard (New-ShareOverlayCode $it) (Tx 'Code of the overlay {0} copied.' $it.name)
        }
    }
}
function Export-ShareFileOf([string]$Kind) {
    switch ($Kind) {
        'preset' { Export-PresetShare }
        'crosshair' { Export-CrossShare }
        'overlay' { Export-OverlaysShare }
        'decor' { Export-DecorShare }
    }
}

# ---------- import ----------
# The page a thing is applied through must exist (Crosshair studio, Overlays, Decor): built on first use.
function Initialize-SharePageFor([string]$Kind) {
    $pgName = @{ crosshair = 'Crosshair'; overlay = 'Overlays'; decor = 'Decor' }[$Kind]   # i18n-ok
    if ($pgName -and (Get-Command Get-Page -ErrorAction SilentlyContinue)) { try { [void](Get-Page $pgName) } catch { Write-Log WARN "Sharing: page $pgName : $($_.Exception.Message)" } }
    if ($Kind -eq 'crosshair' -and -not $script:UI.Studio) { Show-Toast (Tx 'Open the Crosshair page once, then import again.') 2; return $false }
    return $true
}

function Import-PresetShareCode($Data) {
    $p = ConvertFrom-ShareProfile $Data
    if (-not $p) { [Fx]::ShakePressed(); Show-Toast (Tx 'This code holds no usable preset.') 2; return }
    $p.name = Get-UniquePresetName $p.name
    Save-Preset $p
    if (Get-Command Refresh-PresetList -ErrorAction SilentlyContinue) { try { Refresh-PresetList } catch { } }
    Show-Toast (Tx 'Preset {0} imported.' $p.name) 1
}
function Import-CrossShareCode($Clean) {
    if (-not $Clean) { [Fx]::ShakePressed(); Show-Toast (Tx 'This code holds no usable crosshair.') 2; return }
    if (-not (Initialize-SharePageFor 'crosshair')) { return }
    $script:UI.Studio.ApplyShared((ConvertTo-CrossDoc $Clean))
    Show-Toast (Tx 'Crosshair imported.') 1
}

# Any code: FCS1 (preset / crosshair / overlay), and the older XHAIR1 and TRYHARD1 ones. $true when something was imported.
function Import-ShareAnyCode([string]$Text) {
    $t = ([string]$Text).Trim()
    if (-not $t) { Show-Toast (Tx 'Nothing to import.') 2; return $false }
    $sc = Read-ShareCode $t
    if ($sc.Ok) {
        switch ($sc.Kind) {
            'preset' {
                $p = ConvertFrom-ShareProfile $sc.Data
                if (-not $p) { [Fx]::ShakePressed(); Show-Toast (Tx 'This code holds no usable preset.') 2; return $false }
                if (-not (Confirm-ShareImport (Tx 'This code holds one preset.') @($p.name))) { return $false }
                Import-PresetShareCode $sc.Data; return $true
            }
            'crosshair' {
                $c = ConvertFrom-ShareCross $sc.Data
                if (-not $c) { [Fx]::ShakePressed(); Show-Toast (Tx 'This code holds no usable crosshair.') 2; return $false }
                if (-not (Confirm-ShareImport (Get-ShareContains @(Get-ShareItemSummary 'crosshair' $c)) @())) { return $false }
                if (-not (Initialize-SharePageFor 'crosshair')) { return $false }
                Import-CrossShareCode $c; return $true
            }
            'overlay' {
                $o = ConvertFrom-ShareOverlay $sc.Data
                if (-not $o) { [Fx]::ShakePressed(); Show-Toast (Tx 'This code holds no usable overlay.') 2; return $false }
                if (-not (Confirm-ShareImport (Get-ShareContains @(Get-ShareItemSummary 'overlay' $o)) @())) { return $false }
                [void](Initialize-SharePageFor 'overlay')
                $added = @(Add-ImportedOverlays @($o))
                return ($added.Count -gt 0 -and [int]$added[$added.Count - 1] -gt 0)
            }
        }
        return $false
    }
    if ($t -match '\AFCS1') { Show-Toast $sc.Message 2; return $false }
    if ($t -match '\AXHAIR1:') {
        $c = Import-CrossCode $t
        if (-not $c) { Show-Toast (Tx 'This crosshair code is not valid.') 2; return $false }
        if (-not (Initialize-SharePageFor 'crosshair')) { return $false }
        Import-CrossShareCode $c; return $true
    }
    if ($t -match '\ATRYHARD1') {
        $p = Import-ProfileCode $t
        if (-not $p) { Show-Toast (Tx 'This preset code is not valid.') 2; return $false }
        $p.name = Get-UniquePresetName $p.name
        Save-Preset $p
        if (Get-Command Refresh-PresetList -ErrorAction SilentlyContinue) { try { Refresh-PresetList } catch { } }
        Show-Toast (Tx 'Preset {0} imported.' $p.name) 1; return $true
    }
    Show-Toast (Tx 'This is not a share code.') 2
    return $false
}
function Import-ShareCodeFromUser {
    $t = ''
    try { $t = [Windows.Forms.Clipboard]::GetText() } catch { }
    if ($t -notmatch '\A\s*(FCS1[PXO]\.|XHAIR1:|TRYHARD1)' -or $t.Length -gt $script:ShareCodeMaxChars) {
        $t = [Dlg]::Prompt($script:Form, (Tx 'Paste a code'), (Tx 'Code (starts with FCS1)'), '')
    }
    if ($t) { [void](Import-ShareAnyCode $t) }
}

# A file: .fcshare (any mix of presets, crosshairs, overlays, Decor), the old crosshair .zip, or an old preset file.
function Import-ShareAnyFile([string]$Path) {
    if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { Show-Toast (Tx 'This file does not exist.') 2; return $false }
    if ($Path -like '*.zip') { if (-not (Initialize-SharePageFor 'crosshair')) { return $false }; Import-CrossShare $Path; return $true }
    if ($Path -notlike '*.fcshare') {
        $fi = Get-Item -LiteralPath $Path
        if ($fi.Length -gt $script:ShareCodeMaxChars) { Show-Toast (Tx 'This file is too big to be a share code.') 2; return $false }
        return (Import-ShareAnyCode ([IO.File]::ReadAllText($Path)))
    }
    $r = Read-ShareFile $Path
    if (-not $r.Ok) { Show-Toast $r.Message 2; return $false }
    $items = @($r.Items)
    if (-not $items.Count) { Show-Toast (Tx 'There is nothing in this file.') 2; return $false }
    $c = Get-ShareContains @($items | ForEach-Object { Get-ShareRawSummary $_.Type $_.Data $_.Images.Count })
    if (-not (Confirm-ShareImport $c @($items | ForEach-Object { $_.Name }))) { return $false }
    # one question for the whole file: the per-type importers below do not ask again
    $was = $script:ShareAuto; $script:ShareAuto = $true; $did = $false
    try {
        foreach ($type in 'preset', 'crosshair', 'overlay', 'decor') {
            if (-not @($items | Where-Object { $_.Type -eq $type }).Count) { continue }
            [void](Initialize-SharePageFor $type)
            switch ($type) {
                'preset' { Import-PresetShare $Path }
                'crosshair' { Import-CrossShare $Path }
                'overlay' { Import-OverlaysShare $Path }
                'decor' { Import-DecorShare $Path }
            }
            $did = $true
        }
    } finally { $script:ShareAuto = $was }
    return $did
}
function Import-ShareFileFromUser {
    $p = Select-ShareOpenPath
    if ($p) { [void](Import-ShareAnyFile $p) }
}
