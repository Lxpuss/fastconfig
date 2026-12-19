# Page "PC check" (tool 'pccheck', nav key PcCheck): what slows this PC down, with one-click fixes. Nothing runs in the
# background: a scan when the page opens (the slow part on a background thread), Clean up and Clear shader cache on request.
# Logic: src\core\Boost.ps1 (Get-BoostScanData, Get-BoostChecks, Get-BoostCleanPlan, Invoke-BoostClean) and
# src\core\Performance.ps1 (Clear-ShaderCache). "Close while playing" adds a heavy app to the PC boost list
# (Build-PcBoostPanel, src\app\BoostPage.ps1) and says so. Event handlers are not closures: they read $this.Tag.

$script:BoostScanData = $null
$script:BoostScanRows = @()
$script:BoostHeavy = @()
$script:PcScanJob = $null
$script:PcScanTimer = $null

function Build-PcCheckPage($pg) {
    $u = $script:UI
    Add-PageHeader $pg (Tx 'PC check')
    $pg.Add_VisibleChanged({ if ($this.Visible) { Invoke-BoostScanFirst; Sync-PcCheckUi } })

    # --- heaviest apps
    $a = Add-Card $pg '' 40 88 372 424
    [void](Add-Caption $a (Tx 'Heaviest apps now') 22 20 200)
    $u.BoostScanAt = Add-Text $a '' 200 20 150 18 8.5 'Muted'; $u.BoostScanAt.TextAlign = 'TopRight'
    $u.BoostHeavy = New-Object RichList; $u.BoostHeavy.SetBounds(14, 44, 344, 300); $u.BoostHeavy.ItemH = 50   # two-line rows: 6 whole ones, the rest scrolls
    $u.BoostHeavy.Empty = (Tx 'Not scanned yet.')
    $a.Controls.Add($u.BoostHeavy)
    $u.BoostHeavy.Add_SelectionChangeCommitted({ Sync-BoostHeavyButtons })
    [void](Add-Text $a (Tx 'Adds the app to PC boost, Close while playing.') 22 354 328 16 8.5 'Muted')
    $u.BoostCloseApp = Add-Btn $a (Tx 'Close while playing') 22 378 176 36
    $u.BoostCloseApp.Add_Click({ Invoke-BoostCloseSelected })
    $u.BoostRescan = Add-PrimaryBtn $a (Tx 'Scan again') 210 378 140 36
    $u.BoostRescan.Add_Click({ Invoke-BoostScanUi })

    # --- this PC
    $b = Add-Card $pg '' 428 88 372 424
    [void](Add-Caption $b (Tx 'This PC') 22 20 300)
    $u.BoostRows = @()
    for ($i = 0; $i -lt 9; $i++) {
        $y = 44 + $i * 41
        $row = @{}
        $row.Dot = Add-Text $b '' 18 ($y - 1) 16 20 9 'Muted'
        $row.Label = Add-Text $b '' 36 $y 170 20 9.5 'Text'
        $row.Value = Add-Text $b '' 196 $y 96 20 9.5 'Text' -Bold; $row.Value.TextAlign = 'TopRight'; $row.Value.AutoEllipsis = $true
        $row.Note = Add-Text $b '' 36 ($y + 18) 256 18 8.5 'Muted'; $row.Note.AutoEllipsis = $true
        $row.Fix = Add-Btn $b (Tx 'Fix') 300 ($y + 2) 52 30
        $row.Fix.Add_Click({ Invoke-BoostFixUi ([string]$this.Tag) })
        foreach ($c in $row.Values) { $c.Visible = $false }
        $u.BoostRows += $row
    }
    $u.BoostRowsEmpty = Add-Text $b (Tx 'Scanning...') 22 44 328 20 9 'Muted'

    # --- clean up
    $c = Add-Card $pg '' 40 524 760 104
    [void](Add-Caption $c (Tx 'Clean up') 22 14 300)
    [void](Add-Text $c (Tx 'Old temp files and graphics shader caches.') 22 36 340 18 8.5 'Muted')
    $u.BoostClean = Add-Btn $c (Tx 'Clean up...') 22 58 158 36
    $u.BoostClean.Add_Click({ Invoke-BoostCleanUi })
    $u.BoostCleanNote = Add-Text $c (Tx 'You see the size first.') 192 58 170 36 8.5 'Muted'; $u.BoostCleanNote.TextAlign = 'MiddleLeft'
    [void](Add-Divider $c 380 14 1 76)
    [void](Add-Caption $c (Tx 'Fortnite shader cache') 402 14 300)
    $u.PcShaderNote = Add-Text $c '' 402 36 340 18 8.5 'Muted'
    $u.PfShaders = Add-Btn $c (Tx 'Clear shader cache') 402 58 164 36
    $u.PfShaders.Add_Click({ Invoke-PerfClearShaders })
    Sync-BoostHeavyButtons
    Sync-PcCheckUi
}

# The shader cache tool only knows Fortnite's cache: on for the Fortnite page, with the reason when it is off.
function Sync-PcCheckUi {
    $u = $script:UI
    if (-not $u.PfShaders -or $u.PfShaders.IsDisposed) { return }
    $fn = ((Get-PerfTarget).Mode -eq 'fortnite')
    $u.PfShaders.Enabled = $fn
    $u.PcShaderNote.Text = if (-not $fn) { Tx 'Fortnite only.' } elseif (Test-FortniteRunning) { Tx 'Close Fortnite first.' } else { Tx 'Rebuilt on the next launch.' }
}

# ---------- Clean up ----------
function Invoke-BoostCleanUi {
    $u = $script:UI
    if ($script:Busy) { return }   # the clean-up pumps the window: no second run, no activation meanwhile
    $old = $script:Form.Cursor; $script:Form.Cursor = [Windows.Forms.Cursors]::WaitCursor
    $u.BoostCleanNote.Text = (Tx 'Measuring...'); [Windows.Forms.Application]::DoEvents()
    $script:Busy = $true; try { $plan = Get-BoostCleanPlan } finally { $script:Busy = $false; $script:Form.Cursor = $old }
    $total = $plan.TempBytes + $plan.ShaderBytes
    if ($plan.Files -eq 0) {
        $u.BoostCleanNote.Text = $(if ($plan.ShaderSkipped) { Tx 'Nothing to delete now. Shader caches: close the game first.' } else { Tx 'Nothing to delete.' })
        return
    }
    $u.BoostCleanNote.Text = (Tx '{0} can go.' (Format-Bytes $total))
    $msg = if ($plan.ShaderSkipped) { Tx "Temp files older than a day: {0}`nGraphics shader caches: skipped, a game is running`n`nGames rebuild their shader cache: the first minutes of the next game can stutter. Files in use are skipped." (Format-Bytes $plan.TempBytes) } else { Tx "Temp files older than a day: {0}`nGraphics shader caches: {1}`n`nGames rebuild their shader cache: the first minutes of the next game can stutter. Files in use are skipped." (Format-Bytes $plan.TempBytes) (Format-Bytes $plan.ShaderBytes) }
    if (-not (& $script:BoostConfirm (Tx 'Delete {0}?' (Format-Bytes $total)) $msg (Tx 'Delete'))) { return }
    $script:Form.Cursor = [Windows.Forms.Cursors]::WaitCursor
    $script:Busy = $true; try { $r = Invoke-BoostClean $plan } finally { $script:Busy = $false; $script:Form.Cursor = $old }
    $u.BoostCleanNote.Text = $r.Message
    Show-Toast $r.Message 1
    if ($script:BoostScanData) { $script:BoostScanData.Disk = $(try { & $script:BoostIO.Disk } catch { $null }); Show-BoostScan }
}

# ---------- Scan ----------
function Invoke-BoostScanFirst { if (-not $script:BoostScanData -and -not $script:PcScanJob) { Invoke-BoostScanUi } }

# Scan now. On screen the slow part (CPU sample, memory) runs on a background thread and a 150 ms timer, which exists only
# during the scan, picks the result up. Headless (tests, -Shots) measures right here so the result is there at once.
function Invoke-BoostScanUi {
    $u = $script:UI
    if (-not $u.BoostHeavy -or $script:PcScanJob) { return }
    $u.BoostScanAt.Text = (Tx 'Scanning...'); $u.BoostRescan.Enabled = $false
    if ($script:Headless) {
        try { $script:BoostScanData = Get-BoostScanData } catch { Write-Log WARN "Scan: $($_.Exception.Message)" }
        Complete-BoostScan
        return
    }
    $script:PcScanJob = Start-BoostScanAsync
    if (-not $script:PcScanTimer) {
        $script:PcScanTimer = New-Object Windows.Forms.Timer
        $script:PcScanTimer.Interval = 150
        $script:PcScanTimer.Add_Tick({ Step-BoostScan })
    }
    $script:PcScanTimer.Start()
}

function Step-BoostScan {
    $job = $script:PcScanJob
    if (-not $job) { if ($script:PcScanTimer) { $script:PcScanTimer.Stop() }; return }
    $r = Receive-BoostScanAsync $job
    if ($null -eq $r) { return }
    $script:PcScanTimer.Stop(); $script:PcScanJob = $null
    try { $script:BoostScanData = Get-BoostScanData $r.Procs $r.Memory } catch { Write-Log WARN "Scan: $($_.Exception.Message)" }
    Complete-BoostScan
}

function Complete-BoostScan {
    $u = $script:UI
    if ($u.BoostRescan -and -not $u.BoostRescan.IsDisposed) { $u.BoostRescan.Enabled = $true }
    Show-BoostScan
}

# The power plan in English. Windows names plans in its own language; the built-in GUIDs are already mapped
# (Get-BoostChecks), but a duplicated plan has a new GUID and keeps the localised name: known names are mapped too
# ('.' stands for an accented letter, whatever code page powercfg wrote). Any other name is the maker's own: kept.
$script:PcPlanWords = @('Ultimate performance', 'High performance', 'Balanced', 'Power saver')   # i18n: keys#plan
function Get-PcPlanName([string]$Name) {
    foreach ($m in @(
            @('^(performances? (optimales?|ultimes?)|ultimative leistung|rendimiento m.ximo)$', 'Ultimate performance'),   # i18n-ok
            @('^(performances? .lev.es?|haute performance|h.chstleistung|alto rendimiento)$', 'High performance'),   # i18n-ok
            @('^(utilisation normale|.quilibr.|ausbalanciert|equilibrado)$', 'Balanced'),   # i18n-ok
            @('^(.conomie d.+nergie|.conomiseur d.+nergie|energiesparmodus|economizador)$', 'Power saver'))) {   # i18n-ok
        if ($Name.Trim() -match $m[0]) { return $m[1] }
    }
    return $Name
}

function Show-BoostScan {
    $u = $script:UI
    $d = $script:BoostScanData
    if (-not $d -or -not $u.BoostHeavy -or $u.BoostHeavy.IsDisposed) { return }
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $dot = [string][char]0x00B7
    $u.BoostScanAt.Text = (Tx 'Scanned {0}' (([datetime]$d.At).ToString('HH:mm', $inv)))
    # heaviest apps
    $script:BoostHeavy = @(Get-BoostProcRows $d.Procs 8)
    $u.BoostHeavy.Clear()
    foreach ($e in $script:BoostHeavy) {
        $prot = Get-OptProtection $e.Name
        $badge = switch ($prot) { 'system' { 'Windows' } 'game' { Tx 'Game' } 'anticheat' { Tx 'Anti-cheat' } 'launcher' { Tx 'Launcher' } default { '' } }
        $cpu = if ($e.Cpu -ge 1) { Tx 'CPU {0}%' ([Math]::Round($e.Cpu)) } else { Tx 'CPU {0}%' 0 }
        $title = if ($e.Count -gt 1) { "$($e.Name)  $([char]0x00D7)$($e.Count)" } else { $e.Name }
        $u.BoostHeavy.Add($title, "$cpu  $dot  $(Format-BoostGb $e.Ram)", '', $badge, 0, $false)   # one colour: the badge says what is protected
    }
    $u.BoostHeavy.Empty = (Tx 'No app to show.')
    $u.BoostHeavy.Done()
    # checks
    $script:BoostScanRows = @(Get-BoostChecks $d)
    $u.BoostRowsEmpty.Visible = $false
    for ($i = 0; $i -lt $u.BoostRows.Count; $i++) {
        $row = $u.BoostRows[$i]
        $c = if ($i -lt $script:BoostScanRows.Count) { $script:BoostScanRows[$i] } else { $null }
        foreach ($x in $row.Values) { $x.Visible = [bool]$c }
        if (-not $c) { continue }
        $row.Dot.Text = [string][char]0x25CF
        $row.Dot.ForeColor = switch ($c.Level) { 'good' { [Th]::Ok } 'warn' { $script:BoostAmber } default { [Th]::Muted } }
        $row.Label.Text = $c.Label
        $row.Value.Text = if ($c.Key -eq 'power') { Tx (Get-PcPlanName $c.Value) -C plan } else { $c.Value }
        $row.Note.Text = $c.Note -replace '(\d) %', '$1%'; $row.Note.Visible = [bool]$c.Note   # an empty note would cover the centred label
        $row.Fix.Visible = [bool]$c.Fix
        $row.Fix.Text = $c.FixText; $row.Fix.Tag = $c.Fix
        # value: right-aligned, from the end of the label to the button (or the card edge)
        $y = 44 + $i * 41 + $(if ($c.Note) { 0 } else { 9 })
        $lw = [Windows.Forms.TextRenderer]::MeasureText($c.Label, $row.Label.Font).Width + 12
        $right = 292   # the button column is kept free on every row: values line up
        $row.Label.SetBounds(36, $y, $lw, 20); $row.Dot.Top = $y - 1
        $row.Value.SetBounds(36 + $lw, $y, [Math]::Max(40, $right - 36 - $lw), 20)
    }
    Sync-BoostHeavyButtons
}

function Sync-BoostHeavyButtons {
    $u = $script:UI
    if (-not $u.BoostCloseApp) { return }
    $i = $u.BoostHeavy.SelectedIndex
    $ok = $false
    if ($i -ge 0 -and $i -lt $script:BoostHeavy.Count) {
        $n = $script:BoostHeavy[$i].Name
        $ok = -not (Test-OptNeverClose $n) -and -not (@(Get-OptKillList) | Where-Object { $_ -ieq $n })
    }
    $u.BoostCloseApp.Enabled = $ok
}

# "Close while playing": the app joins the PC boost list; the toast names where it went.
function Invoke-BoostCloseSelected {
    $u = $script:UI
    $i = $u.BoostHeavy.SelectedIndex
    if ($i -lt 0 -or $i -ge $script:BoostHeavy.Count) { return }
    $r = Add-BoostCloseApp $script:BoostHeavy[$i].Name
    Show-Toast $r.Message $(if ($r.Ok) { 1 } else { 2 })
    if (Get-Command Sync-BoostUi -ErrorAction SilentlyContinue) { Sync-BoostUi }
    Sync-BoostHeavyButtons
}

function Invoke-BoostFixUi([string]$Action) {
    if (-not $Action) { return }
    if ($Action -eq 'clean') { Invoke-BoostCleanUi; return }
    $m = Invoke-BoostFix $Action
    if ($m) { Show-Toast $m 1 }
    if (Get-Command Sync-BoostUi -ErrorAction SilentlyContinue) { Sync-BoostUi }   # the PC boost panel, when it is built
    Show-BoostScan
}
